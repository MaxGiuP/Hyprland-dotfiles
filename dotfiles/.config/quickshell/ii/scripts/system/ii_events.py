#!/usr/bin/env python3
"""Zero-daemon desktop & system diagnostic flight recorder for agent triage."""

from __future__ import annotations

import argparse
from datetime import datetime, timedelta, timezone
import difflib
import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import time
from typing import Any

EVENTS_MAX_BYTES = 2 * 1024 * 1024
BREADCRUMBS_MAX_BYTES = 256 * 1024
HYPR_TAIL_BYTES = 64 * 1024
HYPR_TAIL_KEEP = 3
PACMAN_INITIAL_TAIL_BYTES = 256 * 1024
DEDUP_WINDOW_SEC = 3600.0
CORRELATION_WINDOW_SEC = 120.0
PKG_LOOKBACK_SEC = 48 * 3600.0
HYPR_CRASH_MAX_AGE_SEC = 14 * 86400.0
SHELL_GUARD_TMP_MAX_AGE_SEC = 3600.0
SUBPROCESS_TIMEOUT_SEC = 4

COREDUMP_MESSAGE_ID = "fc2e22bc6ee647b6b90729ab34a250b1"

SIGNAL_NAMES = {
    4: "SIGILL",
    5: "SIGTRAP",
    6: "SIGABRT",
    7: "SIGBUS",
    8: "SIGFPE",
    9: "SIGKILL",
    11: "SIGSEGV",
    15: "SIGTERM",
}

SEVERITY_RANK = {
    "critical": 4,
    "error": 3,
    "warn": 2,
    "info": 1,
}

ANSI_RE = re.compile(r"\x1b\[[0-9;?]*[A-Za-z]")

REDACT_PATTERNS = (
    (re.compile(r"(?i)(authorization:\s*bearer\s+|bearer\s+)[A-Za-z0-9._\-+/=]{12,}"), r"\1[REDACTED]"),
    (re.compile(r"\bsk-[A-Za-z0-9_\-]{16,}\b"), "[REDACTED]"),
    (re.compile(r"\bAIza[0-9A-Za-z_\-]{20,}\b"), "[REDACTED]"),
    (
        re.compile(r"(?i)\b(api[_-]?key|token|secret|password|passwd|typesafe\.key)(\s*[:=]\s*['\"]?)[^\s'\",;]{6,}"),
        r"\1\2[REDACTED]",
    ),
)

QML_FATAL_PATTERNS = re.compile(
    r"QRhiGles2|Graphics device lost|TypeError|ReferenceError|Failed to load configuration|Binding loop|SIGSEGV|dumped core|fatal|ERR\b",
    re.I,
)

PACMAN_LINE_RE = re.compile(
    r"^\[(?P<ts>[^\]]+)\]\s+\[ALPM\]\s+(?P<action>upgraded|installed|removed|reinstalled)\s+(?P<pkg>\S+)\s+\((?P<ver>[^)]+)\)"
)

HYPR_ERR_RE = re.compile(r"^(?:ERR|CRITICAL)\b")
HYPR_FRAME_RE = re.compile(r"^\s*(?:#\d+|\[?\d+\]|->)\s+.*")

NOTABLE_BREADCRUMBS = {
    "restart-blocked-session-lock",
    "restart-systemd-failed",
    "compat-check-failed",
    "start-error-no-bin",
}

# Known subsystem keywords to avoid noisy generic system journal messages
SKIP_JOURNAL_PATTERNS = (
    re.compile(r"^(?:-- )?Boot [0-9a-f]{32}"),
)

PACKAGE_ALIASES = {
    "wireplumber": ("wireplumber", "pipewire", "libpipewire", "bluez"),
    "pipewire": ("pipewire", "wireplumber", "libpipewire", "bluez"),
    "bluetoothd": ("bluez", "linux"),
    "hyprland": ("hyprland", "aquamarine", "hyprutils", "hyprlang", "mesa", "nvidia", "xdg-desktop-portal-hyprland"),
    "xdg-desktop-portal-hyprland": ("xdg-desktop-portal-hyprland", "hyprland", "pipewire"),
    "quickshell": ("quickshell", "qt6-base", "qt6-declarative", "qt6-wayland", "mesa", "nvidia"),
    "brave": ("brave-bin", "brave", "mesa", "nvidia", "vulkan"),
    "qdbus": ("qt6-tools", "qt6-base", "qt5-tools"),
}


def redact_text(value: Any) -> str:
    if value is None:
        return ""
    text = str(value)
    text = ANSI_RE.sub("", text)
    for pattern, replacement in REDACT_PATTERNS:
        text = pattern.sub(replacement, text)
    return text


def redact_list(items: list[Any], limit: int = 40) -> list[str]:
    return [redact_text(item).rstrip() for item in items[:limit] if str(item).strip()]


def decode_journal_message(raw: Any) -> str:
    if isinstance(raw, list):
        try:
            text = bytes(int(b) & 0xFF for b in raw).decode("utf-8", errors="replace")
        except (TypeError, ValueError):
            text = ""
    elif isinstance(raw, str):
        text = raw
    else:
        text = str(raw or "")
    return ANSI_RE.sub("", text)


def normalize_for_fingerprint(text: str) -> str:
    s = redact_text(text).strip()
    s = re.sub(r"\b0x[0-9a-fA-F]+\b", "0xX", s)
    s = re.sub(r"\bProcess\s+\d+\b", "Process PID", s)
    s = re.sub(r"\bpid=\d+\b", "pid=PID", s, flags=re.I)
    s = re.sub(r"\[\d+\]", "[PID]", s)
    s = re.sub(r"\.1-\d+\b", ".1-N", s)
    s = re.sub(r"\.0-\d+\b", ".0-N", s)
    s = re.sub(r"bluez_(?:output|input)\.[0-9A-Fa-f_]+\.\d+(?:-\d+)?", "bluez_node", s)
    s = re.sub(r"\bcard\s+\d+\b", "card N", s, flags=re.I)
    s = re.sub(r"\bport\s+\d+\b", "port N", s, flags=re.I)
    s = re.sub(r"\bhandle\s+\d+\b", "handle N", s, flags=re.I)
    s = re.sub(r"\blagging behind by \d+ms\b", "lagging behind by Nms", s, flags=re.I)
    s = re.sub(r"\b\d{4}-\d{2}-\d{2}[T ]\d{2}:\d{2}:\d{2}(?:\.\d+)?(?:Z|[+-]\d{2}:?\d{2})?\b", "TS", s)
    s = re.sub(r"\s+", " ", s)
    return s[:220]


def make_fingerprint(source: str, kind: str, subject: str, message: str) -> str:
    payload = f"{source}|{kind}|{subject}|{normalize_for_fingerprint(message)}"
    return hashlib.sha1(payload.encode("utf-8", errors="replace")).hexdigest()[:12]


def make_event_id(ts: float, fingerprint: str) -> str:
    stamp = datetime.fromtimestamp(ts, tz=timezone.utc).strftime("%Y%m%d-%H%M%S")
    return f"e-{stamp}-{fingerprint[:6]}"


def iso_utc(ts: float) -> str:
    return datetime.fromtimestamp(ts, tz=timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def parse_iso_ts(raw: str | None, fallback: float | None = None) -> float:
    if not raw:
        return time.time() if fallback is None else fallback
    s = raw.strip()
    if not s:
        return time.time() if fallback is None else fallback
    try:
        if s.endswith("Z"):
            s = s[:-1] + "+00:00"
        # Handle +0000 without colon
        if re.search(r"[+-]\d{4}$", s):
            s = s[:-2] + ":" + s[-2:]
        return datetime.fromisoformat(s).timestamp()
    except ValueError:
        return time.time() if fallback is None else fallback


def parse_duration(spec: str) -> float | None:
    s = spec.strip().lower()
    if s == "boot":
        return None
    m = re.fullmatch(r"(\d+)\s*([smhdw])", s)
    if not m:
        raise ValueError(f"Invalid duration: {spec!r} (expected e.g. 24h, 7d, 60m, boot)")
    amount = int(m.group(1))
    mult = {"s": 1, "m": 60, "h": 3600, "d": 86400, "w": 604800}[m.group(2)]
    return float(amount * mult)


def get_boot_id() -> str:
    try:
        return Path("/proc/sys/kernel/random/boot_id").read_text(encoding="utf-8").strip().replace("-", "")
    except OSError:
        return "unknown"


def get_uptime_str() -> str:
    try:
        raw = Path("/proc/uptime").read_text(encoding="utf-8").split()[0]
        secs = int(float(raw))
        days, rem = divmod(secs, 86400)
        hours, rem = divmod(rem, 3600)
        mins = rem // 60
        parts = []
        if days:
            parts.append(f"{days}d")
        if hours or days:
            parts.append(f"{hours}h")
        parts.append(f"{mins}m")
        return " ".join(parts)
    except (OSError, ValueError, IndexError):
        return "unknown"


def default_state_dir() -> Path:
    env_dir = os.environ.get("II_EVENTS_STATE_DIR")
    if env_dir:
        return Path(env_dir)
    xdg_state = os.environ.get("XDG_STATE_HOME") or str(Path.home() / ".local" / "state")
    return Path(xdg_state) / "ii-events"


def ensure_state_dir(state_dir: Path) -> None:
    state_dir.mkdir(parents=True, exist_ok=True, mode=0o700)
    try:
        os.chmod(state_dir, 0o700)
    except OSError:
        pass


def atomic_write_text(path: Path, text: str, mode: int = 0o600) -> None:
    path.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
    fd, tmp_name = tempfile.mkstemp(prefix=f".{path.name}.", dir=str(path.parent))
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            fh.write(text)
        os.chmod(tmp_name, mode)
        os.replace(tmp_name, path)
    except Exception:
        try:
            os.unlink(tmp_name)
        except OSError:
            pass
        raise


def rotate_if_needed(path: Path, max_bytes: int) -> None:
    try:
        if path.exists() and path.stat().st_size > max_bytes:
            backup = path.with_name(path.name + ".1")
            os.replace(path, backup)
    except OSError:
        pass


def run_cmd(args: list[str], timeout: int = SUBPROCESS_TIMEOUT_SEC) -> subprocess.CompletedProcess[str] | None:
    try:
        env = dict(os.environ, LC_ALL="C")
        return subprocess.run(
            args,
            capture_output=True,
            text=True,
            timeout=timeout,
            env=env,
        )
    except (OSError, subprocess.TimeoutExpired):
        return None


def classify_kernel_subsystem(msg: str) -> str:
    low = msg.lower()
    if "out of memory" in low or "oom-killer" in low or "killed process" in low:
        return "oom"
    if any(k in low for k in ("amdgpu", "nvidia", "i915", "drm", "flip_done timed out", "gpu hang")):
        return "gpu_drm"
    if "bluetooth" in low or "hci0" in low or "btusb" in low:
        return "bluetooth"
    if any(k in low for k in ("nvme", "btrfs", "ext4-fs", "i/o error", "blk_update_request")):
        return "nvme_fs"
    if any(k in low for k in ("usb", "hid", "xhci")):
        return "usb_input"
    if any(k in low for k in ("snd_", "hda", "alsa", "sof-audio")):
        return "audio"
    return "kernel"


def classify_unit_subsystem(unit_or_exe: str) -> str:
    low = unit_or_exe.lower()
    if any(k in low for k in ("quickshell", "ii-shell")):
        return "shell"
    if any(k in low for k in ("hyprland", "aquamarine", "xdg-desktop-portal-hyprland")):
        return "compositor"
    if any(k in low for k in ("wireplumber", "pipewire", "easyeffects", "pulse")):
        return "audio"
    if any(k in low for k in ("bluetooth", "bluez", "bt-audio")):
        return "bluetooth"
    if any(k in low for k in ("storage", "nvme", "btrfs", "backup", "recovery")):
        return "storage"
    if any(k in low for k in ("network", "nm-", "wpa_supplicant", "wifi")):
        return "network"
    if unit_or_exe.endswith(".service") or unit_or_exe.endswith(".timer"):
        return "service"
    return "app"


def extract_top_frames(message: str, crash_pid: int | str | None = None, limit: int = 6) -> list[str]:
    """Extract top stack frames of the crashing thread from systemd-coredump MESSAGE."""
    lines = message.splitlines()
    target_header = f"Stack trace of thread {crash_pid}:" if crash_pid is not None else ""
    collecting = False
    frames: list[str] = []

    if target_header:
        for line in lines:
            stripped = line.strip()
            if stripped == target_header:
                collecting = True
                continue
            if collecting:
                if stripped.startswith("#"):
                    frames.append(redact_text(stripped))
                    if len(frames) >= limit:
                        break
                elif stripped.startswith("Stack trace of thread") or stripped.startswith("ELF object"):
                    break

    if not frames:
        for line in lines:
            stripped = line.strip()
            if stripped.startswith("#"):
                frames.append(redact_text(stripped))
                if len(frames) >= limit:
                    break
            elif frames and (stripped.startswith("Stack trace of thread") or stripped.startswith("ELF object")):
                break

    return frames


def load_cursors(state_dir: Path) -> dict[str, Any]:
    path = state_dir / "cursors.json"
    default: dict[str, Any] = {
        "system_journal_cursor": None,
        "user_journal_cursor": None,
        "kernel_journal_cursor": None,
        "coredump_journal_cursor": None,
        "breadcrumb_offset": 0,
        "breadcrumb_inode": 0,
        "hypr_offsets": {},
        "pacman_offset": 0,
        "pacman_inode": 0,
        "seen_hypr_crashes": [],
        "seen_shell_guard_failures": [],
    }
    if not path.exists():
        return default
    try:
        loaded = json.loads(path.read_text(encoding="utf-8"))
        if isinstance(loaded, dict):
            default.update(loaded)
    except (OSError, ValueError):
        pass
    return default


def save_cursors(state_dir: Path, cursors: dict[str, Any]) -> None:
    # Bound list sizes so cursors.json stays tiny
    for key in ("seen_hypr_crashes", "seen_shell_guard_failures"):
        if isinstance(cursors.get(key), list) and len(cursors[key]) > 200:
            cursors[key] = cursors[key][-200:]
    if isinstance(cursors.get("hypr_offsets"), dict) and len(cursors["hypr_offsets"]) > 20:
        items = list(cursors["hypr_offsets"].items())[-20:]
        cursors["hypr_offsets"] = dict(items)
    atomic_write_text(state_dir / "cursors.json", json.dumps(cursors, indent=2, sort_keys=True) + "\n")


def normalize_event(
    *,
    ts: float,
    source: str,
    subsystem: str,
    kind: str,
    severity: str,
    subject: str,
    summary: str,
    boot_id: str | None = None,
    evidence: dict[str, Any] | None = None,
    fingerprint: str | None = None,
    count: int = 1,
) -> dict[str, Any]:
    clean_sev = severity if severity in SEVERITY_RANK else "info"
    clean_summary = redact_text(summary).strip()
    if len(clean_summary) > 260:
        clean_summary = clean_summary[:257] + "..."
    ev_in = evidence or {}
    clean_ev: dict[str, Any] = {
        "pid": ev_in.get("pid"),
        "exe": redact_text(ev_in.get("exe", "")) if ev_in.get("exe") else "",
        "unit": redact_text(ev_in.get("unit", "")) if ev_in.get("unit") else "",
        "signal": redact_text(ev_in.get("signal", "")) if ev_in.get("signal") else "",
        "exit_code": redact_text(ev_in.get("exit_code", "")) if ev_in.get("exit_code") else "",
        "exit_status": redact_text(ev_in.get("exit_status", "")) if ev_in.get("exit_status") is not None and str(ev_in.get("exit_status", "")) != "" else "",
        "top_frames": redact_list(ev_in.get("top_frames") or [], limit=8),
        "log_tail": redact_list(ev_in.get("log_tail") or [], limit=25),
        "qml_diff_files": [str(p) for p in (ev_in.get("qml_diff_files") or [])[:25]],
        "qml_diff_excerpt": redact_text(ev_in.get("qml_diff_excerpt", ""))[:4000],
        "artifact_path": str(ev_in.get("artifact_path", "")),
    }
    if ev_in.get("packages"):
        clean_ev["packages"] = [redact_text(p) for p in ev_in["packages"][:80]]
    if ev_in.get("active_failed") is not None:
        clean_ev["active_failed"] = bool(ev_in["active_failed"])
    if ev_in.get("fragment_path"):
        clean_ev["fragment_path"] = str(ev_in["fragment_path"])
    if ev_in.get("drop_in_paths"):
        clean_ev["drop_in_paths"] = str(ev_in["drop_in_paths"])

    fp = fingerprint or make_fingerprint(source, kind, subject, clean_summary)
    return {
        "id": make_event_id(ts, fp),
        "ts": round(float(ts), 3),
        "iso": iso_utc(ts),
        "boot_id": boot_id or get_boot_id(),
        "severity": clean_sev,
        "source": source,
        "subsystem": subsystem,
        "kind": kind,
        "subject": redact_text(subject).strip()[:120],
        "fingerprint": fp,
        "count": max(1, int(count)),
        "first_ts": round(float(ts), 3),
        "last_ts": round(float(ts), 3),
        "summary": clean_summary,
        "evidence": clean_ev,
    }


def _strip_count_suffix(summary: str) -> str:
    return re.sub(r"\s+\(\d+x\)$", "", summary)


def _merge_evidence(existing: dict[str, Any], incoming: dict[str, Any]) -> dict[str, Any]:
    merged = dict(existing)
    for key, val in incoming.items():
        if key in ("top_frames", "log_tail", "qml_diff_files", "packages"):
            if val:
                merged[key] = val
        elif key == "qml_diff_excerpt":
            if val and len(str(val)) >= len(str(merged.get(key, ""))):
                merged[key] = val
        elif val not in (None, "", []):
            merged[key] = val
    return merged


def load_events(state_dir: Path, include_rotated: bool = False) -> list[dict[str, Any]]:
    paths = []
    if include_rotated:
        rot = state_dir / "events.jsonl.1"
        if rot.exists():
            paths.append(rot)
    main = state_dir / "events.jsonl"
    if main.exists():
        paths.append(main)

    events: list[dict[str, Any]] = []
    for path in paths:
        try:
            with path.open("r", encoding="utf-8", errors="replace") as fh:
                for line in fh:
                    line = line.strip()
                    if not line:
                        continue
                    try:
                        obj = json.loads(line)
                        if isinstance(obj, dict) and obj.get("fingerprint"):
                            events.append(obj)
                    except ValueError:
                        continue
        except OSError:
            continue
    return events


def write_events_merged(state_dir: Path, new_events: list[dict[str, Any]]) -> int:
    if not new_events:
        return 0
    events_path = state_dir / "events.jsonl"
    rotate_if_needed(events_path, EVENTS_MAX_BYTES)
    existing = load_events(state_dir, include_rotated=False)

    # Index recent entries by fingerprint for fast burst coalescing
    recent_index: dict[tuple[str, str], int] = {}
    start_idx = max(0, len(existing) - 400)
    for i in range(start_idx, len(existing)):
        ev = existing[i]
        recent_index[(str(ev.get("boot_id", "")), str(ev.get("fingerprint", "")))] = i

    changed = False
    added_or_merged = 0

    for ev in new_events:
        key = (str(ev.get("boot_id", "")), str(ev.get("fingerprint", "")))
        ev_ts = float(ev.get("ts", time.time()))
        match_idx = recent_index.get(key)
        if match_idx is not None:
            cur = existing[match_idx]
            cur_last = float(cur.get("last_ts", cur.get("ts", 0)))
            cur_first = float(cur.get("first_ts", cur.get("ts", ev_ts)))
            if abs(ev_ts - cur_last) <= DEDUP_WINDOW_SEC or (cur_first <= ev_ts <= cur_last + DEDUP_WINDOW_SEC):
                cur_count = int(cur.get("count", 1))
                inc_count = int(ev.get("count", 1))
                # Stateful snapshots (active failed unit poll, storage pressure file)
                # update last_ts instead of inflating crash/occurrence counts on every timer tick.
                is_stateful_snapshot = (
                    (cur.get("source") == "storage" and ev.get("source") == "storage")
                    or (
                        bool((cur.get("evidence") or {}).get("active_failed"))
                        and bool((ev.get("evidence") or {}).get("active_failed"))
                    )
                )
                new_count = cur_count if is_stateful_snapshot else (cur_count + inc_count)
                cur["count"] = new_count
                cur["first_ts"] = round(min(cur_first, float(ev.get("first_ts", ev_ts))), 3)
                cur["last_ts"] = round(max(cur_last, float(ev.get("last_ts", ev_ts))), 3)
                if ev_ts >= cur_last:
                    cur["ts"] = round(ev_ts, 3)
                    cur["iso"] = iso_utc(ev_ts)
                if SEVERITY_RANK.get(ev.get("severity", "info"), 1) > SEVERITY_RANK.get(cur.get("severity", "info"), 1):
                    cur["severity"] = ev["severity"]
                base_summary = _strip_count_suffix(str(cur.get("summary", ev.get("summary", ""))))
                cur["summary"] = f"{base_summary} ({new_count}x)" if new_count > 1 else base_summary
                cur["evidence"] = _merge_evidence(cur.get("evidence") or {}, ev.get("evidence") or {})
                changed = True
                added_or_merged += 1
                continue

        existing.append(ev)
        recent_index[key] = len(existing) - 1
        changed = True
        added_or_merged += 1

    if changed:
        lines = [json.dumps(e, separators=(",", ":"), ensure_ascii=False) for e in existing]
        atomic_write_text(events_path, "\n".join(lines) + "\n")
        rotate_if_needed(events_path, EVENTS_MAX_BYTES)
    return added_or_merged


# ---------------------------------------------------------------------------
# Collectors
# ---------------------------------------------------------------------------

def _journal_boundary_args(cursor: str | None, full: bool, default_since: str = "7 days ago") -> list[str]:
    if cursor and not full:
        return ["--after-cursor", cursor]
    return ["--since", "30 days ago" if full else default_since]


def parse_coredump_entry(entry: dict[str, Any]) -> dict[str, Any] | None:
    msg = decode_journal_message(entry.get("MESSAGE", ""))
    exe = str(entry.get("COREDUMP_EXE") or "")
    comm = str(entry.get("COREDUMP_COMM") or (Path(exe).name if exe else "unknown"))
    pid_raw = entry.get("COREDUMP_PID")
    pid = int(pid_raw) if pid_raw and str(pid_raw).isdigit() else None
    sig_raw = entry.get("COREDUMP_SIGNAL")
    sig_name = SIGNAL_NAMES.get(int(sig_raw), f"SIG{sig_raw}") if sig_raw and str(sig_raw).isdigit() else str(sig_raw or "")
    if not sig_name:
        m = re.search(r"\b(SIG[A-Z0-9]+)\b", msg)
        sig_name = m.group(1) if m else "CRASH"
    unit = str(entry.get("COREDUMP_UNIT") or entry.get("_SYSTEMD_USER_UNIT") or entry.get("_SYSTEMD_UNIT") or "")
    ts_us = entry.get("__REALTIME_TIMESTAMP")
    ts = float(ts_us) / 1_000_000.0 if ts_us else time.time()
    boot_id = str(entry.get("_BOOT_ID") or get_boot_id())
    frames = extract_top_frames(msg, crash_pid=pid, limit=6)
    subject = unit if unit and unit not in ("init.scope", "user@1000.service") else comm
    if exe.startswith("/"):
        subject_label = Path(exe).name
    else:
        subject_label = comm
    summary = f"{subject_label} crashed with {sig_name}"
    if frames:
        # Include short hint of frame #0 module in fingerprint to separate distinct crashes
        fp_basis = f"{sig_name} {frames[0]}"
    else:
        fp_basis = f"{sig_name} {exe}"
    return normalize_event(
        ts=ts,
        source="coredump",
        subsystem=classify_unit_subsystem(exe or unit or comm),
        kind="crash",
        severity="critical" if sig_name in ("SIGSEGV", "SIGABRT", "SIGILL", "SIGBUS") else "error",
        subject=subject,
        summary=summary,
        boot_id=boot_id,
        fingerprint=make_fingerprint("coredump", "crash", subject_label, fp_basis),
        evidence={
            "pid": pid,
            "exe": exe,
            "unit": unit,
            "signal": sig_name,
            "exit_code": "dumped" if "dumped core" in msg else "abnormal",
            "exit_status": str(sig_raw or ""),
            "top_frames": frames,
            "log_tail": [line.strip() for line in msg.splitlines()[:4] if line.strip()],
        },
    )


def collect_coredumps(cursors: dict[str, Any], full: bool) -> list[dict[str, Any]]:
    events: list[dict[str, Any]] = []
    seen_pid_ts: set[tuple[str, int]] = set()
    boundary = _journal_boundary_args(cursors.get("coredump_journal_cursor"), full, "7 days ago")
    cmd = ["journalctl", f"MESSAGE_ID={COREDUMP_MESSAGE_ID}", "-o", "json", "--all", "--no-pager"] + boundary
    res = run_cmd(cmd, timeout=SUBPROCESS_TIMEOUT_SEC)
    last_cursor = cursors.get("coredump_journal_cursor")
    if res and res.returncode == 0:
        for line in res.stdout.splitlines():
            line = line.strip()
            if not line:
                continue
            try:
                entry = json.loads(line)
            except ValueError:
                continue
            if entry.get("__CURSOR"):
                last_cursor = entry["__CURSOR"]
            ev = parse_coredump_entry(entry)
            if ev:
                events.append(ev)
                pid = ev["evidence"].get("pid")
                if pid is not None:
                    seen_pid_ts.add((ev["evidence"].get("exe", ""), int(ev["ts"]) // 2))
        if last_cursor:
            cursors["coredump_journal_cursor"] = last_cursor

    # Supplement with coredumpctl list --json=short only on cold/full runs for any missed entries
    if full or not cursors.get("coredump_journal_cursor"):
        cres = run_cmd(["coredumpctl", "list", "--json=short", "--no-pager"], timeout=SUBPROCESS_TIMEOUT_SEC)
        if cres and cres.returncode == 0 and cres.stdout.strip().startswith("["):
            try:
                rows = json.loads(cres.stdout)
                cutoff = time.time() - (30 * 86400 if full else 7 * 86400)
                for row in rows:
                    if not isinstance(row, dict):
                        continue
                    t_raw = row.get("time")
                    ts = float(t_raw) / 1_000_000.0 if isinstance(t_raw, (int, float)) and t_raw > 1e12 else time.time()
                    if ts < cutoff:
                        continue
                    exe = str(row.get("exe") or "")
                    if (exe, int(ts) // 2) in seen_pid_ts:
                        continue
                    sig = row.get("sig")
                    sig_name = SIGNAL_NAMES.get(int(sig), f"SIG{sig}") if isinstance(sig, int) else str(sig or "CRASH")
                    name = Path(exe).name if exe else "unknown"
                    events.append(
                        normalize_event(
                            ts=ts,
                            source="coredump",
                            subsystem=classify_unit_subsystem(exe),
                            kind="crash",
                            severity="critical" if sig_name in ("SIGSEGV", "SIGABRT", "SIGILL", "SIGBUS") else "error",
                            subject=name,
                            summary=f"{name} crashed with {sig_name}",
                            evidence={
                                "pid": row.get("pid"),
                                "exe": exe,
                                "signal": sig_name,
                                "exit_code": str(row.get("corefile") or ""),
                                "exit_status": str(sig or ""),
                            },
                        )
                    )
            except ValueError:
                pass
    return events


def collect_journal_errors(cursors: dict[str, Any], full: bool, scope: str) -> list[dict[str, Any]]:
    """Collect err..emerg journal records for 'system' (excl kernel/coredump) or 'user'."""
    cursor_key = f"{scope}_journal_cursor"
    events: list[dict[str, Any]] = []
    boundary = _journal_boundary_args(cursors.get(cursor_key), full, "2 days ago")
    cmd = ["journalctl", f"--{scope}", "-p", "err..emerg", "-o", "json", "--no-pager", "-n", "400"] + boundary
    res = run_cmd(cmd, timeout=SUBPROCESS_TIMEOUT_SEC)
    if not res or res.returncode != 0:
        return events
    last_cursor = cursors.get(cursor_key)
    for line in res.stdout.splitlines():
        line = line.strip()
        if not line:
            continue
        try:
            entry = json.loads(line)
        except ValueError:
            continue
        if entry.get("__CURSOR"):
            last_cursor = entry["__CURSOR"]
        if entry.get("MESSAGE_ID") == COREDUMP_MESSAGE_ID:
            continue
        transport = str(entry.get("_TRANSPORT") or "")
        if scope == "system" and transport == "kernel":
            continue
        ident = str(entry.get("SYSLOG_IDENTIFIER") or entry.get("_COMM") or "")
        if ident == "systemd-coredump":
            continue
        msg = decode_journal_message(entry.get("MESSAGE", "")).strip()
        if not msg or any(p.search(msg) for p in SKIP_JOURNAL_PATTERNS):
            continue
        # Skip multi-line core dump spillovers handled by collect_coredumps
        if "Stack trace of thread" in msg or "terminated abnormally without generating a coredump" in msg:
            continue
        unit = str(entry.get("_SYSTEMD_USER_UNIT") or entry.get("_SYSTEMD_UNIT") or ident or scope)
        ts_us = entry.get("__REALTIME_TIMESTAMP")
        ts = float(ts_us) / 1_000_000.0 if ts_us else time.time()
        boot_id = str(entry.get("_BOOT_ID") or get_boot_id())
        prio = int(entry.get("PRIORITY", 3)) if str(entry.get("PRIORITY", "")).isdigit() else 3
        severity = "critical" if prio <= 2 else "error"
        if ident == "sudo" and "a password is required" in msg.lower():
            severity = "warn"
        kind = "service_failed" if "Failed to start" in msg or "entered failed state" in msg else "journal_error"
        first_line = msg.splitlines()[0].strip()
        pid_val = entry.get("_PID")
        events.append(
            normalize_event(
                ts=ts,
                source=f"systemd-{scope}",
                subsystem=classify_unit_subsystem(f"{unit} {ident}"),
                kind=kind,
                severity=severity,
                subject=unit,
                summary=f"{ident or unit}: {first_line}",
                boot_id=boot_id,
                evidence={
                    "pid": int(pid_val) if pid_val and str(pid_val).isdigit() else None,
                    "unit": unit,
                    "log_tail": msg.splitlines()[:6],
                },
            )
        )
    if last_cursor:
        cursors[cursor_key] = last_cursor
    return events


def collect_kernel_errors(cursors: dict[str, Any], full: bool) -> list[dict[str, Any]]:
    events: list[dict[str, Any]] = []
    boundary = _journal_boundary_args(cursors.get("kernel_journal_cursor"), full, "2 days ago")
    cmd = ["journalctl", "-k", "-p", "err..emerg", "-o", "json", "--no-pager", "-n", "300"] + boundary
    res = run_cmd(cmd, timeout=SUBPROCESS_TIMEOUT_SEC)
    if not res or res.returncode != 0:
        return events
    last_cursor = cursors.get("kernel_journal_cursor")
    for line in res.stdout.splitlines():
        line = line.strip()
        if not line:
            continue
        try:
            entry = json.loads(line)
        except ValueError:
            continue
        if entry.get("__CURSOR"):
            last_cursor = entry["__CURSOR"]
        msg = decode_journal_message(entry.get("MESSAGE", "")).strip()
        if not msg:
            continue
        ts_us = entry.get("__REALTIME_TIMESTAMP")
        ts = float(ts_us) / 1_000_000.0 if ts_us else time.time()
        boot_id = str(entry.get("_BOOT_ID") or get_boot_id())
        prio = int(entry.get("PRIORITY", 3)) if str(entry.get("PRIORITY", "")).isdigit() else 3
        subsystem = classify_kernel_subsystem(msg)
        severity = "critical" if (prio <= 2 or subsystem == "oom") else "error"
        first_line = msg.splitlines()[0].strip()
        events.append(
            normalize_event(
                ts=ts,
                source="kernel",
                subsystem=subsystem,
                kind="kernel_error",
                severity=severity,
                subject=f"kernel/{subsystem}",
                summary=first_line,
                boot_id=boot_id,
                evidence={"log_tail": msg.splitlines()[:4]},
            )
        )
    if last_cursor:
        cursors["kernel_journal_cursor"] = last_cursor
    return events


def _fetch_quickshell_journal_tail(limit: int = 25) -> list[str]:
    res = run_cmd(
        ["journalctl", "--user", "-u", "quickshell.service", "-n", str(limit), "-o", "cat", "--no-pager"],
        timeout=SUBPROCESS_TIMEOUT_SEC,
    )
    if not res or res.returncode != 0:
        return []
    lines = [ANSI_RE.sub("", l).strip() for l in res.stdout.splitlines() if l.strip()]
    fatal = [l for l in lines if QML_FATAL_PATTERNS.search(l)]
    return fatal[-12:] if fatal else lines[-12:]


def collect_breadcrumbs(state_dir: Path, cursors: dict[str, Any], fetch_journal: bool = True) -> list[dict[str, Any]]:
    path = state_dir / "breadcrumbs.jsonl"
    if not path.exists():
        return []
    events: list[dict[str, Any]] = []
    try:
        st = path.stat()
    except OSError:
        return events
    offset = int(cursors.get("breadcrumb_offset", 0))
    inode = int(cursors.get("breadcrumb_inode", 0))
    if inode != st.st_ino or offset > st.st_size:
        offset = 0
    try:
        with path.open("rb") as fh:
            fh.seek(offset)
            data = fh.read()
            new_offset = fh.tell()
    except OSError:
        return events
    cursors["breadcrumb_offset"] = new_offset
    cursors["breadcrumb_inode"] = st.st_ino

    if not data:
        return events

    cached_qs_tail: list[str] | None = None
    for raw_line in data.decode("utf-8", errors="replace").splitlines():
        raw_line = raw_line.strip()
        if not raw_line:
            continue
        try:
            bc = json.loads(raw_line)
        except ValueError:
            continue
        if not isinstance(bc, dict):
            continue
        event_name = str(bc.get("event") or "")
        ts = parse_iso_ts(bc.get("ts"))
        svc_result = str(bc.get("service_result") or "")
        exit_code = str(bc.get("exit_code") or "")
        exit_status = str(bc.get("exit_status") or "")
        args_str = redact_text(bc.get("args", ""))

        is_abnormal_stop = event_name == "service-stop-post" and (
            (svc_result and svc_result != "success")
            or exit_code in ("killed", "dumped")
            or (exit_status not in ("", "0", "42"))
        )
        is_failed_resume = event_name.startswith("resume-ipc-") and event_name.endswith("-failed")
        is_notable = event_name in NOTABLE_BREADCRUMBS

        if is_abnormal_stop:
            if fetch_journal and cached_qs_tail is None:
                cached_qs_tail = _fetch_quickshell_journal_tail(25)
            summary = f"quickshell.service stopped abnormally (result={svc_result or '?'}, code={exit_code or '?'}, status={exit_status or '?'})"
            events.append(
                normalize_event(
                    ts=ts,
                    source="quickshell",
                    subsystem="shell",
                    kind="crash",
                    severity="critical" if exit_code in ("killed", "dumped") else "error",
                    subject="quickshell.service",
                    summary=summary,
                    evidence={
                        "unit": "quickshell.service",
                        "exit_code": exit_code,
                        "exit_status": exit_status,
                        "log_tail": cached_qs_tail or [],
                    },
                )
            )
        elif is_failed_resume or is_notable:
            if fetch_journal and cached_qs_tail is None and event_name in ("restart-systemd-failed", "compat-check-failed"):
                cached_qs_tail = _fetch_quickshell_journal_tail(25)
            sev = "warn" if event_name == "restart-blocked-session-lock" else "error"
            summary = f"quickshell {event_name}" + (f": {args_str}" if args_str else "")
            events.append(
                normalize_event(
                    ts=ts,
                    source="quickshell",
                    subsystem="shell",
                    kind="lifecycle",
                    severity=sev,
                    subject="quickshell.service",
                    summary=summary,
                    evidence={
                        "unit": "quickshell.service",
                        "log_tail": cached_qs_tail if event_name in ("restart-systemd-failed", "compat-check-failed") else [],
                    },
                )
            )
        elif event_name in ("restart-systemd-ok", "start-invoked"):
            events.append(
                normalize_event(
                    ts=ts,
                    source="quickshell",
                    subsystem="shell",
                    kind="lifecycle",
                    severity="info",
                    subject="quickshell.service",
                    summary=f"quickshell {event_name}" + (f" ({args_str})" if args_str else ""),
                    evidence={"unit": "quickshell.service"},
                )
            )
    return events


def _diff_shell_guard_dir(failed_dir: Path, reference_dir: Path) -> tuple[list[str], str]:
    changed_files: list[str] = []
    diff_chunks: list[str] = []
    if not reference_dir.is_dir():
        return changed_files, ""
    for base, dirs, files in os.walk(failed_dir):
        dirs[:] = sorted(d for d in dirs if not d.startswith(".") and d not in ("tests", "__pycache__", "node_modules"))
        for fname in sorted(files):
            fp = Path(base) / fname
            if fp.suffix not in (".qml", ".js", ".mjs"):
                continue
            rel = fp.relative_to(failed_dir)
            ref_fp = reference_dir / rel
            if not ref_fp.is_file():
                changed_files.append(f"+{rel}")
                continue
            try:
                old_bytes = fp.read_bytes()
                new_bytes = ref_fp.read_bytes()
                if old_bytes == new_bytes:
                    continue
                changed_files.append(str(rel))
                if len(diff_chunks) < 35:
                    diff = list(
                        difflib.unified_diff(
                            new_bytes.decode("utf-8", errors="replace").splitlines(),
                            old_bytes.decode("utf-8", errors="replace").splitlines(),
                            fromfile=f"current/{rel}",
                            tofile=f"{failed_dir.name}/{rel}",
                            lineterm="",
                            n=2,
                        )
                    )
                    remaining = 35 - len(diff_chunks)
                    diff_chunks.extend(diff[:remaining])
            except OSError:
                continue
    return changed_files[:25], "\n".join(diff_chunks[:35])


def collect_shell_guard_rollbacks(
    cursors: dict[str, Any],
    guard_dir: Path | None = None,
    live_dir: Path | None = None,
) -> list[dict[str, Any]]:
    if guard_dir is None:
        xdg_state = os.environ.get("XDG_STATE_HOME") or str(Path.home() / ".local" / "state")
        guard_dir = Path(xdg_state) / "ii-shell-guard"
    if not guard_dir.is_dir():
        return []
    seen = set(cursors.get("seen_shell_guard_failures") or [])
    ref_dir = guard_dir / "current"
    if not ref_dir.is_dir():
        ref_dir = live_dir or (Path.home() / ".config" / "quickshell" / "ii")
    events: list[dict[str, Any]] = []
    for entry in sorted(guard_dir.glob("failed-*")):
        if not entry.is_dir() or entry.name in seen:
            continue
        seen.add(entry.name)
        m = re.match(r"failed-(\d{8})-(\d{6})", entry.name)
        if m:
            try:
                ts = datetime.strptime(m.group(1) + m.group(2), "%Y%m%d%H%M%S").replace(tzinfo=timezone.utc).timestamp()
            except ValueError:
                ts = entry.stat().st_mtime
        else:
            ts = entry.stat().st_mtime
        diff_files, diff_excerpt = _diff_shell_guard_dir(entry, ref_dir)
        files_hint = f" ({', '.join(diff_files[:3])})" if diff_files else ""
        events.append(
            normalize_event(
                ts=ts,
                source="shell-guard",
                subsystem="shell",
                kind="qml_rollback",
                severity="error",
                subject="quickshell.service",
                summary=f"ii-shell-guard auto-rollback {entry.name}{files_hint}",
                fingerprint=make_fingerprint("shell-guard", "qml_rollback", entry.name, ",".join(diff_files)),
                evidence={
                    "unit": "quickshell.service",
                    "qml_diff_files": diff_files,
                    "qml_diff_excerpt": diff_excerpt,
                    "artifact_path": str(entry),
                },
            )
        )
    cursors["seen_shell_guard_failures"] = sorted(seen)
    return events


def collect_hyprland(
    state_dir: Path,
    cursors: dict[str, Any],
    full: bool = False,
    runtime_hypr_dir: Path | None = None,
    crash_dir: Path | None = None,
) -> list[dict[str, Any]]:
    events: list[dict[str, Any]] = []
    tails_dir = state_dir / "hyprland-tails"
    tails_dir.mkdir(parents=True, exist_ok=True, mode=0o700)

    if runtime_hypr_dir is None:
        xdg_rt = os.environ.get("XDG_RUNTIME_DIR")
        runtime_hypr_dir = (Path(xdg_rt) / "hypr") if xdg_rt else None

    offsets: dict[str, int] = dict(cursors.get("hypr_offsets") or {})
    if runtime_hypr_dir and runtime_hypr_dir.is_dir():
        for log_file in sorted(runtime_hypr_dir.glob("*/hyprland.log")):
            sig = log_file.parent.name
            try:
                size = log_file.stat().st_size
                with log_file.open("rb") as fh:
                    # Always persist the last 64 KiB rolling tail so tmpfs wipes lose nothing.
                    fh.seek(max(0, size - HYPR_TAIL_BYTES))
                    tail_bytes = fh.read()
                tail_path = tails_dir / f"hyprland-{sig}.log"
                atomic_write_text(tail_path, tail_bytes.decode("utf-8", errors="replace"))

                prev_off = int(offsets.get(sig, 0))
                if prev_off > size or prev_off == 0 and size > HYPR_TAIL_BYTES:
                    prev_off = max(0, size - HYPR_TAIL_BYTES)
                with log_file.open("rb") as fh:
                    fh.seek(prev_off)
                    chunk = fh.read()
                    offsets[sig] = fh.tell()

                # Aggregate identical normalized errors in this batch so bursts stay clean
                err_buckets: dict[str, tuple[int, str, list[str]]] = {}
                for raw_line in chunk.decode("utf-8", errors="replace").splitlines():
                    line = ANSI_RE.sub("", raw_line).strip()
                    if not HYPR_ERR_RE.match(line):
                        continue
                    norm = normalize_for_fingerprint(line)
                    if norm in err_buckets:
                        cnt, first, samples = err_buckets[norm]
                        if len(samples) < 4:
                            samples.append(line)
                        err_buckets[norm] = (cnt + 1, first, samples)
                    else:
                        err_buckets[norm] = (1, line, [line])
                now_ts = log_file.stat().st_mtime
                for norm, (cnt, first, samples) in err_buckets.items():
                    sev = "critical" if first.startswith("CRITICAL") else "warn"
                    summary = f"Hyprland: {first}" + (f" ({cnt}x)" if cnt > 1 else "")
                    events.append(
                        normalize_event(
                            ts=now_ts,
                            source="hyprland",
                            subsystem="compositor",
                            kind="compositor_error",
                            severity=sev,
                            subject="Hyprland",
                            summary=summary,
                            fingerprint=make_fingerprint("hyprland", "compositor_error", "Hyprland", norm),
                            count=cnt,
                            evidence={
                                "log_tail": samples,
                                "artifact_path": str(tail_path),
                            },
                        )
                    )
            except OSError:
                continue

    # Prune rolling tails to HYPR_TAIL_KEEP most recent files
    try:
        tail_files = sorted(tails_dir.glob("hyprland-*.log"), key=lambda p: p.stat().st_mtime, reverse=True)
        for old_tail in tail_files[HYPR_TAIL_KEEP:]:
            old_tail.unlink(missing_ok=True)
    except OSError:
        pass
    cursors["hypr_offsets"] = offsets

    # Historical crash reports
    if crash_dir is None:
        crash_dir = Path.home() / ".cache" / "hyprland"
    if crash_dir.is_dir():
        seen = set(cursors.get("seen_hypr_crashes") or [])
        now = time.time()
        for report in sorted(crash_dir.glob("hyprlandCrashReport*.txt")):
            if report.name in seen:
                continue
            try:
                mtime = report.stat().st_mtime
            except OSError:
                continue
            if not full and (now - mtime) > HYPR_CRASH_MAX_AGE_SEC:
                continue
            seen.add(report.name)
            try:
                text = report.read_text(encoding="utf-8", errors="replace")
            except OSError:
                continue
            lines = text.splitlines()
            reason = ""
            frames: list[str] = []
            for line in lines:
                s = line.strip()
                if not reason and any(k in s for k in ("Reason:", "Signal", "received signal", "SIG")):
                    reason = s
                if HYPR_FRAME_RE.match(line) and len(frames) < 6:
                    frames.append(s)
            summary = f"Hyprland crash report {report.name}" + (f": {reason[:120]}" if reason else "")
            events.append(
                normalize_event(
                    ts=mtime,
                    source="hyprland",
                    subsystem="compositor",
                    kind="crash",
                    severity="critical",
                    subject="Hyprland",
                    summary=summary,
                    fingerprint=make_fingerprint("hyprland", "crash", report.name, reason),
                    evidence={
                        "exe": "/usr/bin/Hyprland",
                        "top_frames": frames,
                        "log_tail": [l.strip() for l in lines[:8] if l.strip()],
                        "artifact_path": str(report),
                    },
                )
            )
        cursors["seen_hypr_crashes"] = sorted(seen)
    return events


def collect_failed_units() -> tuple[list[dict[str, Any]], list[dict[str, Any]]]:
    """Return (events, active_failed_unit_summaries)."""
    events: list[dict[str, Any]] = []
    summaries: list[dict[str, Any]] = []
    now = time.time()
    for scope in ("user", "system"):
        base = ["systemctl"] + (["--user"] if scope == "user" else [])
        res = run_cmd(base + ["--failed", "--type=service", "--plain", "--no-legend", "--no-pager"])
        if not res or res.returncode != 0:
            continue
        for line in res.stdout.splitlines():
            parts = line.split()
            if not parts or not parts[0].endswith(".service"):
                continue
            unit = parts[0]
            props: dict[str, str] = {}
            sres = run_cmd(
                base
                + [
                    "show",
                    unit,
                    "-p",
                    "Id,Result,ExecMainCode,ExecMainStatus,FragmentPath,DropInPaths,ActiveEnterTimestamp",
                ]
            )
            if sres and sres.returncode == 0:
                for pl in sres.stdout.splitlines():
                    if "=" in pl:
                        k, v = pl.split("=", 1)
                        props[k] = v
            jbase = ["journalctl"] + (["--user"] if scope == "user" else [])
            jres = run_cmd(jbase + ["-u", unit, "-n", "8", "-o", "cat", "--no-pager"])
            log_tail = []
            if jres and jres.returncode == 0:
                log_tail = [redact_text(l).strip() for l in jres.stdout.splitlines() if l.strip()][-8:]
            reason_line = ""
            for candidate in log_tail:
                low_c = candidate.lower()
                if any(k in low_c for k in ("permission denied", "cannot ", "no such file", "cantcreat", "error:")):
                    reason_line = candidate
                    break
            if not reason_line:
                for candidate in log_tail:
                    if "failed" in candidate.lower() and not candidate.startswith("Failed to start"):
                        reason_line = candidate
                        break
            if not reason_line and log_tail:
                reason_line = log_tail[-1]
            result = props.get("Result", "failed")
            exit_status = props.get("ExecMainStatus", "")
            summary = f"{unit} ({scope}) failed: result={result}"
            if exit_status:
                summary += f" status={exit_status}"
            if reason_line:
                summary += f" — {reason_line[:110]}"
            ev = normalize_event(
                ts=now,
                source=f"systemd-{scope}",
                subsystem=classify_unit_subsystem(unit),
                kind="service_failed",
                severity="error",
                subject=unit,
                summary=summary,
                fingerprint=make_fingerprint(f"systemd-{scope}", "service_failed", unit, f"{result}:{exit_status}:{reason_line}"),
                evidence={
                    "unit": unit,
                    "exit_code": props.get("ExecMainCode", ""),
                    "exit_status": exit_status,
                    "log_tail": log_tail,
                    "fragment_path": props.get("FragmentPath", ""),
                    "drop_in_paths": props.get("DropInPaths", ""),
                    "active_failed": True,
                },
            )
            events.append(ev)
            summaries.append(
                {
                    "scope": scope,
                    "unit": unit,
                    "result": result,
                    "exit_status": exit_status,
                    "reason": redact_text(reason_line)[:180],
                    "log_tail": log_tail,
                    "fragment_path": props.get("FragmentPath", ""),
                }
            )
    return events, summaries


def collect_pacman(cursors: dict[str, Any], pacman_log: Path | None = None) -> list[dict[str, Any]]:
    path = pacman_log or Path("/var/log/pacman.log")
    if not path.is_file():
        return []
    try:
        st = path.stat()
    except OSError:
        return []
    offset = int(cursors.get("pacman_offset", 0))
    inode = int(cursors.get("pacman_inode", 0))
    if inode != st.st_ino or offset > st.st_size:
        offset = max(0, st.st_size - PACMAN_INITIAL_TAIL_BYTES)
    try:
        with path.open("rb") as fh:
            fh.seek(offset)
            data = fh.read()
            new_offset = fh.tell()
    except OSError:
        return []
    cursors["pacman_offset"] = new_offset
    cursors["pacman_inode"] = st.st_ino
    if not data:
        return []

    raw_items: list[tuple[float, str, str, str]] = []
    for line in data.decode("utf-8", errors="replace").splitlines():
        m = PACMAN_LINE_RE.match(line)
        if not m:
            continue
        ts = parse_iso_ts(m.group("ts"))
        raw_items.append((ts, m.group("action"), m.group("pkg"), m.group("ver")))
    if not raw_items:
        return []

    groups: list[list[tuple[float, str, str, str]]] = []
    for item in raw_items:
        if groups and (item[0] - groups[-1][-1][0]) <= 120.0:
            groups[-1].append(item)
        else:
            groups.append([item])

    events: list[dict[str, Any]] = []
    for grp in groups:
        last_ts = grp[-1][0]
        pkgs = [f"{action} {pkg} ({ver})" for _, action, pkg, ver in grp]
        preview = ", ".join(pkg for _, _, pkg, _ in grp[:4])
        if len(grp) > 4:
            preview += f" +{len(grp) - 4} more"
        events.append(
            normalize_event(
                ts=last_ts,
                source="pacman",
                subsystem="packages",
                kind="pkg_tx",
                severity="info",
                subject="pacman",
                summary=f"pacman transaction ({len(grp)} pkg): {preview}",
                fingerprint=make_fingerprint("pacman", "pkg_tx", str(int(last_ts)), preview),
                evidence={"packages": pkgs},
            )
        )
    return events


def collect_storage_health(status_path: Path | None = None) -> tuple[list[dict[str, Any]], dict[str, Any]]:
    path = status_path or (Path.home() / ".local" / "state" / "ii-storage-status.json")
    if not path.is_file():
        return [], {}
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return [], {}
    levels = data.get("levels") or {}
    alerts = {k: int(v) for k, v in levels.items() if isinstance(v, (int, float)) and int(v) >= 1}
    if not alerts:
        return [], data
    max_level = max(alerts.values())
    sev = "critical" if max_level >= 2 else "warn"
    details = ", ".join(f"{k}={v}" for k, v in sorted(alerts.items()))
    ev = normalize_event(
        ts=path.stat().st_mtime,
        source="storage",
        subsystem="storage",
        kind="health_alert",
        severity=sev,
        subject="storage",
        summary=f"Storage/Btrfs pressure alert: {details}",
        fingerprint=make_fingerprint("storage", "health_alert", "storage", details),
        evidence={"log_tail": [json.dumps(data)]},
    )
    return [ev], data


def collect_all(
    state_dir: Path,
    *,
    full: bool = False,
    quiet: bool = False,
    guard_dir: Path | None = None,
    runtime_hypr_dir: Path | None = None,
    crash_dir: Path | None = None,
    pacman_log: Path | None = None,
    storage_status_path: Path | None = None,
    skip_journal: bool = False,
) -> dict[str, Any]:
    ensure_state_dir(state_dir)
    lock_path = state_dir / ".lock"
    with lock_path.open("a") as lock_fh:
        fcntl.flock(lock_fh, fcntl.LOCK_EX)
        cursors = load_cursors(state_dir)
        collected: list[dict[str, Any]] = []
        failed_units: list[dict[str, Any]] = []
        errors: list[str] = []

        tasks: list[tuple[str, Any]] = [
            ("breadcrumbs", lambda: collect_breadcrumbs(state_dir, cursors, fetch_journal=not skip_journal)),
            ("shell_guard", lambda: collect_shell_guard_rollbacks(cursors, guard_dir=guard_dir)),
            ("hyprland", lambda: collect_hyprland(state_dir, cursors, full=full, runtime_hypr_dir=runtime_hypr_dir, crash_dir=crash_dir)),
            ("pacman", lambda: collect_pacman(cursors, pacman_log=pacman_log)),
            ("storage", lambda: collect_storage_health(storage_status_path)[0]),
        ]
        if not skip_journal:
            tasks.extend(
                [
                    ("coredumps", lambda: collect_coredumps(cursors, full=full)),
                    ("journal_system", lambda: collect_journal_errors(cursors, full=full, scope="system")),
                    ("journal_user", lambda: collect_journal_errors(cursors, full=full, scope="user")),
                    ("kernel", lambda: collect_kernel_errors(cursors, full=full)),
                ]
            )

        for name, fn in tasks:
            try:
                collected.extend(fn())
            except Exception as exc:
                errors.append(f"{name}: {exc}")

        if not skip_journal:
            try:
                unit_events, failed_units = collect_failed_units()
                collected.extend(unit_events)
            except Exception as exc:
                errors.append(f"failed_units: {exc}")

        merged = write_events_merged(state_dir, collected)
        save_cursors(state_dir, cursors)
        result = {
            "ok": True,
            "collected": len(collected),
            "merged": merged,
            "active_failed_units": failed_units,
            "errors": errors,
        }
        if not quiet:
            print(json.dumps(result))
        return result


# ---------------------------------------------------------------------------
# Correlation & Brief Rendering
# ---------------------------------------------------------------------------

def _package_matches_cluster(pkg_line: str, subjects: set[str], subsystems: set[str]) -> bool:
    low_pkg = pkg_line.lower()
    tokens: set[str] = set()
    for subj in subjects:
        clean = Path(subj).name.replace(".service", "").lower()
        if clean:
            tokens.add(clean)
            tokens.update(PACKAGE_ALIASES.get(clean, ()))
    if "bluetooth" in subsystems:
        tokens.add("bluez")
    if "audio" in subsystems:
        tokens.update(("pipewire", "wireplumber"))
    if "compositor" in subsystems:
        tokens.update(("hyprland", "aquamarine", "mesa"))
    if "shell" in subsystems:
        tokens.update(("quickshell", "qt6-"))
    return any(tok and tok in low_pkg for tok in tokens)


def build_clusters(
    events: list[dict[str, Any]],
    *,
    since_sec: float | None = 86400.0,
    boot_id: str | None = None,
    active_failed_names: set[str] | None = None,
) -> tuple[list[dict[str, Any]], list[dict[str, Any]]]:
    """Return (ranked_incident_clusters, recent_breadcrumbs)."""
    now = time.time()
    cur_boot = boot_id or get_boot_id()
    active_names = active_failed_names or set()

    pkg_events = [e for e in events if e.get("kind") == "pkg_tx"]
    breadcrumbs: list[dict[str, Any]] = []
    incidents: list[dict[str, Any]] = []

    for ev in events:
        ev_ts = float(ev.get("last_ts", ev.get("ts", 0)))
        in_window = (ev.get("boot_id") == cur_boot) if since_sec is None else ((now - ev_ts) <= since_sec)
        if not in_window:
            continue
        if ev.get("kind") in ("pkg_tx", "lifecycle") and ev.get("severity") == "info":
            breadcrumbs.append(ev)
        elif ev.get("kind") == "lifecycle" and ev.get("severity") == "warn":
            breadcrumbs.append(ev)
            incidents.append(ev)
        elif SEVERITY_RANK.get(ev.get("severity", "info"), 1) >= 2:
            incidents.append(ev)

    # Sort incidents by timestamp to cluster within ±CORRELATION_WINDOW_SEC
    incidents.sort(key=lambda e: float(e.get("last_ts", e.get("ts", 0))))
    raw_clusters: list[list[dict[str, Any]]] = []
    for ev in incidents:
        ev_first = float(ev.get("first_ts", ev.get("ts", 0)))
        ev_last = float(ev.get("last_ts", ev.get("ts", 0)))
        placed = False
        if raw_clusters:
            grp = raw_clusters[-1]
            grp_first = min(float(x.get("first_ts", x.get("ts", 0))) for x in grp)
            grp_last = max(float(x.get("last_ts", x.get("ts", 0))) for x in grp)
            same_boot = grp[0].get("boot_id") == ev.get("boot_id")
            if same_boot and (ev_first <= grp_last + CORRELATION_WINDOW_SEC) and (ev_last >= grp_first - CORRELATION_WINDOW_SEC):
                # Keep clusters focused: group if overlapping in time AND either same subsystem,
                # crash+kernel/audio/bt, or same unit
                grp_subs = {x.get("subsystem") for x in grp}
                grp_subjs = {x.get("subject") for x in grp}
                if (
                    ev.get("subsystem") in grp_subs
                    or ev.get("subject") in grp_subjs
                    or (ev.get("subsystem") in ("bluetooth", "audio") and grp_subs & {"bluetooth", "audio"})
                    or (ev.get("kind") == "crash" and ev.get("subsystem") == "shell")
                ):
                    grp.append(ev)
                    placed = True
        if not placed:
            raw_clusters.append([ev])

    clusters: list[dict[str, Any]] = []
    for grp in raw_clusters:
        # Sort group so highest severity & crashes come first as primary event
        grp_sorted = sorted(
            grp,
            key=lambda e: (
                SEVERITY_RANK.get(e.get("severity", "info"), 1),
                1 if e.get("kind") in ("crash", "qml_rollback", "service_failed") else 0,
                int(e.get("count", 1)),
                float(e.get("last_ts", e.get("ts", 0))),
            ),
            reverse=True,
        )
        primary = grp_sorted[0]
        first_ts = min(float(x.get("first_ts", x.get("ts", 0))) for x in grp)
        last_ts = max(float(x.get("last_ts", x.get("ts", 0))) for x in grp)
        total_count = sum(int(x.get("count", 1)) for x in grp)
        max_sev = max((x.get("severity", "info") for x in grp), key=lambda s: SEVERITY_RANK.get(s, 1))
        subjects = {str(x.get("subject", "")) for x in grp}
        subsystems = {str(x.get("subsystem", "")) for x in grp}
        is_active = any(s in active_names for s in subjects) or any((x.get("evidence") or {}).get("active_failed") for x in grp)

        # Correlate recent pacman upgrades in preceding 48 hours
        related_pkgs: list[str] = []
        for pe in pkg_events:
            p_ts = float(pe.get("last_ts", pe.get("ts", 0)))
            if (last_ts - PKG_LOOKBACK_SEC) <= p_ts <= last_ts:
                for line in (pe.get("evidence") or {}).get("packages") or []:
                    if _package_matches_cluster(line, subjects, subsystems) and line not in related_pkgs:
                        related_pkgs.append(line)

        short_id = str(primary.get("id", ""))[-6:] or str(primary.get("fingerprint", ""))[:6]
        clusters.append(
            {
                "inc_id": f"INC-{short_id}",
                "event_id": primary.get("id"),
                "fingerprint": primary.get("fingerprint"),
                "severity": max_sev,
                "active_failed": is_active,
                "first_ts": first_ts,
                "last_ts": last_ts,
                "first_iso": iso_utc(first_ts),
                "last_iso": iso_utc(last_ts),
                "count": total_count,
                "primary": primary,
                "siblings": grp_sorted[1:6],
                "sibling_count": max(0, len(grp_sorted) - 1),
                "related_packages": related_pkgs[:6],
            }
        )

    clusters.sort(
        key=lambda c: (
            1 if c["active_failed"] else 0,
            SEVERITY_RANK.get(c["severity"], 1),
            c["last_ts"],
            c["count"],
        ),
        reverse=True,
    )
    breadcrumbs.sort(key=lambda e: float(e.get("last_ts", e.get("ts", 0))), reverse=True)
    return clusters, breadcrumbs[:8]


def _get_live_failed_units_quick() -> list[dict[str, str]]:
    items: list[dict[str, str]] = []
    for scope in ("user", "system"):
        base = ["systemctl"] + (["--user"] if scope == "user" else [])
        res = run_cmd(base + ["--failed", "--type=service", "--plain", "--no-legend", "--no-pager"], timeout=2)
        if not res or res.returncode != 0:
            continue
        for line in res.stdout.splitlines():
            parts = line.split()
            if parts and parts[0].endswith(".service"):
                items.append({"scope": scope, "unit": parts[0]})
    return items


def _latest_hypr_tail(state_dir: Path) -> str:
    tails_dir = state_dir / "hyprland-tails"
    if not tails_dir.is_dir():
        return ""
    files = sorted(tails_dir.glob("hyprland-*.log"), key=lambda p: p.stat().st_mtime, reverse=True)
    return str(files[0]) if files else ""


def render_brief_markdown(
    state_dir: Path,
    clusters: list[dict[str, Any]],
    breadcrumbs: list[dict[str, Any]],
    failed_units: list[dict[str, Any]],
    storage_data: dict[str, Any],
    since_label: str,
    limit: int,
) -> str:
    lines: list[str] = []
    cur_boot = get_boot_id()
    uptime = get_uptime_str()
    hypr_tail = _latest_hypr_tail(state_dir)

    lines.append(f"# ii-events Brief ({since_label})")
    lines.append(f"- Boot: `{cur_boot[:12]}` · Uptime: {uptime} · Incidents: {len(clusters)}")
    if failed_units:
        fu_str = ", ".join(f"`{u['unit']}` ({u['scope']})" for u in failed_units)
        lines.append(f"- Active failed units ({len(failed_units)}): {fu_str}")
    else:
        lines.append("- Active failed units: none")
    if storage_data:
        levels = storage_data.get("levels") or {}
        bad = {k: v for k, v in levels.items() if v}
        lines.append(f"- Storage/Btrfs: {'pressure ' + str(bad) if bad else 'ok'}")
    if hypr_tail:
        lines.append(f"- Preserved Hyprland tail: `{hypr_tail}`")
    lines.append("")

    if not clusters:
        lines.append("No warnings, errors, or crashes recorded in window.")
    else:
        lines.append("## Correlated Incidents")
        for c in clusters[:limit]:
            p = c["primary"]
            ev = p.get("evidence") or {}
            sev = c["severity"].upper()
            active_tag = " [ACTIVE]" if c["active_failed"] else ""
            time_range = c["last_iso"][5:19].replace("T", " ")
            if c["count"] > 1 and c["first_iso"] != c["last_iso"]:
                first_short = c["first_iso"][11:16]
                time_range = f"{c['first_iso'][5:10]} {first_short}–{c['last_iso'][11:16]}"
            lines.append(f"- **[{c['inc_id']}] {sev}{active_tag}** `{p.get('subject')}` ({c['count']}x, {time_range}): {_strip_count_suffix(str(p.get('summary', '')))}")
            if ev.get("signal") or ev.get("exit_status"):
                meta = [x for x in (f"signal={ev['signal']}" if ev.get("signal") else "", f"exit={ev['exit_code']}" if ev.get("exit_code") else "", f"status={ev['exit_status']}" if ev.get("exit_status") else "", f"exe={ev['exe']}" if ev.get("exe") else "") if x]
                if meta:
                    lines.append("  - " + " · ".join(meta))
            if ev.get("top_frames"):
                lines.append("  - Top frames: " + " | ".join(f[:90] for f in ev["top_frames"][:3]))
            if ev.get("qml_diff_files"):
                lines.append("  - QML rollback files: " + ", ".join(ev["qml_diff_files"][:6]))
            if ev.get("log_tail") and not ev.get("top_frames"):
                last_err = ev["log_tail"][-1]
                lines.append(f"  - Log: `{last_err[:150]}`")
            if c["siblings"]:
                sib_desc = ", ".join(f"{s.get('source')}:{s.get('subject')} ({int(s.get('count', 1))}x)" for s in c["siblings"][:4])
                lines.append(f"  - Correlated (±120s): {sib_desc}")
            if c["related_packages"]:
                lines.append("  - Recent pacman (48h): " + "; ".join(c["related_packages"][:3]))
            lines.append(f"  - Inspect: `ii-events inspect {c['inc_id'].replace('INC-', '')}`")

    if breadcrumbs:
        lines.append("")
        lines.append("## Recent Lifecycle & Package Breadcrumbs")
        for b in breadcrumbs[:8]:
            t_short = str(b.get("iso", ""))[5:19].replace("T", " ")
            lines.append(f"- `{t_short}` [{b.get('source')}] {b.get('summary')}")

    # Hard cap to keep agent context crisp (<120 lines)
    if len(lines) > 118:
        lines = lines[:117] + ["...(truncated; run `ii-events tail -n 50` or `ii-events inspect <id>`)"]
    return "\n".join(lines) + "\n"


def _find_event_by_ref(events: list[dict[str, Any]], ref: str) -> dict[str, Any] | None:
    clean = ref.strip()
    if clean.upper().startswith("INC-"):
        clean = clean[4:]
    # Exact id or suffix match
    for ev in reversed(events):
        eid = str(ev.get("id", ""))
        fp = str(ev.get("fingerprint", ""))
        if eid == ref or eid.endswith(clean) or fp == clean or fp.startswith(clean):
            return ev
    # Fuzzy subject match
    low = clean.lower()
    for ev in reversed(events):
        if low in str(ev.get("subject", "")).lower():
            return ev
    return None


def _pacman_owner(exe: str) -> str:
    if not exe or not exe.startswith("/") or not Path(exe).exists():
        return ""
    res = run_cmd(["pacman", "-Qo", exe], timeout=2)
    if res and res.returncode == 0:
        return res.stdout.strip().splitlines()[0]
    return ""


def _unit_live_journal(unit: str, limit: int = 30) -> list[str]:
    if not unit or not unit.endswith(".service"):
        return []
    for scope_args in (["--user"], []):
        res = run_cmd(["journalctl"] + scope_args + ["-u", unit, "-n", str(limit), "-o", "cat", "--no-pager"], timeout=3)
        if res and res.returncode == 0 and res.stdout.strip():
            return [redact_text(l).rstrip() for l in res.stdout.splitlines() if l.strip()][-limit:]
    return []


# ---------------------------------------------------------------------------
# Subcommand Handlers
# ---------------------------------------------------------------------------

def cmd_collect(args: argparse.Namespace, state_dir: Path) -> int:
    collect_all(state_dir, full=args.full, quiet=args.quiet)
    return 0


def cmd_brief(args: argparse.Namespace, state_dir: Path) -> int:
    ensure_state_dir(state_dir)
    failed_units: list[dict[str, Any]] = []
    if not args.no_collect:
        res = collect_all(state_dir, full=False, quiet=True)
        failed_units = res.get("active_failed_units") or []
    else:
        failed_units = _get_live_failed_units_quick()
    _, storage_data = collect_storage_health()
    since_sec = parse_duration(args.since)
    events = load_events(state_dir, include_rotated=True)
    active_names = {u["unit"] for u in failed_units}
    clusters, breadcrumbs = build_clusters(events, since_sec=since_sec, active_failed_names=active_names)
    if args.json:
        payload = {
            "ok": True,
            "boot_id": get_boot_id(),
            "uptime": get_uptime_str(),
            "since": args.since,
            "active_failed_units": failed_units,
            "storage": storage_data.get("levels", {}) if storage_data else {},
            "hyprland_tail": _latest_hypr_tail(state_dir),
            "incidents": clusters[: args.limit],
            "total_incidents": len(clusters),
            "breadcrumbs": breadcrumbs,
        }
        print(json.dumps(payload, indent=2, ensure_ascii=False))
    else:
        print(
            render_brief_markdown(
                state_dir,
                clusters,
                breadcrumbs,
                failed_units,
                storage_data,
                args.since,
                args.limit,
            ),
            end="",
        )
    return 0


def cmd_inspect(args: argparse.Namespace, state_dir: Path) -> int:
    events = load_events(state_dir, include_rotated=True)
    ev = _find_event_by_ref(events, args.ref)
    if ev is None:
        msg = f"No event matching {args.ref!r}"
        if args.json:
            print(json.dumps({"ok": False, "error": msg}))
        else:
            print(msg, file=sys.stderr)
        return 1
    evidence = dict(ev.get("evidence") or {})
    pkg_owner = _pacman_owner(str(evidence.get("exe", ""))) if not args.offline else ""
    unit = str(evidence.get("unit", ""))
    live_journal = _unit_live_journal(unit, limit=30) if (unit and not args.offline) else []
    detail = {
        "ok": True,
        "event": ev,
        "package_owner": pkg_owner,
        "live_journal_tail": live_journal,
    }
    if args.json:
        print(json.dumps(detail, indent=2, ensure_ascii=False))
        return 0
    print(f"# {ev.get('id')} ({ev.get('severity', '').upper()})")
    print(f"- Summary: {ev.get('summary')}")
    print(f"- Source/Subsystem/Kind: {ev.get('source')} / {ev.get('subsystem')} / {ev.get('kind')}")
    print(f"- Subject: `{ev.get('subject')}` · Fingerprint: `{ev.get('fingerprint')}` · Count: {ev.get('count', 1)}")
    print(f"- Window: {iso_utc(float(ev.get('first_ts', ev.get('ts', 0))))} .. {iso_utc(float(ev.get('last_ts', ev.get('ts', 0))))}")
    if evidence.get("exe"):
        print(f"- Executable: `{evidence['exe']}`" + (f" ({pkg_owner})" if pkg_owner else ""))
    if evidence.get("unit"):
        print(f"- Unit: `{evidence['unit']}`")
    if evidence.get("fragment_path"):
        print(f"- Fragment: `{evidence['fragment_path']}`")
    if evidence.get("drop_in_paths"):
        print(f"- Drop-ins: `{evidence['drop_in_paths']}`")
    if evidence.get("signal") or evidence.get("exit_code") or evidence.get("exit_status"):
        print(f"- Termination: signal={evidence.get('signal')} code={evidence.get('exit_code')} status={evidence.get('exit_status')}")
    if evidence.get("artifact_path"):
        print(f"- Artifact: `{evidence['artifact_path']}`")
    if evidence.get("top_frames"):
        print("\n## Top Stack Frames")
        for f in evidence["top_frames"]:
            print(f"  {f}")
    if evidence.get("qml_diff_files"):
        print("\n## QML Rollback Files")
        for p in evidence["qml_diff_files"]:
            print(f"- `{p}`")
    if evidence.get("qml_diff_excerpt"):
        print("\n## QML Diff Excerpt")
        print("```diff")
        print(evidence["qml_diff_excerpt"])
        print("```")
    if evidence.get("log_tail"):
        print("\n## Captured Log Tail")
        for l in evidence["log_tail"]:
            print(f"  {l}")
    if live_journal:
        print("\n## Live Unit Journal (last 30 lines)")
        for l in live_journal:
            print(f"  {l}")
    return 0


def cmd_status(args: argparse.Namespace, state_dir: Path) -> int:
    ensure_state_dir(state_dir)
    if args.collect:
        res = collect_all(state_dir, full=False, quiet=True)
        failed_units = res.get("active_failed_units") or []
    else:
        failed_units = _get_live_failed_units_quick()
    events = load_events(state_dir, include_rotated=False)
    cur_boot = get_boot_id()
    active_names = {u["unit"] for u in failed_units}
    clusters, _ = build_clusters(events, since_sec=86400.0, active_failed_names=active_names)
    crash_count_boot = sum(
        int(e.get("count", 1))
        for e in events
        if e.get("boot_id") == cur_boot and e.get("kind") in ("crash", "qml_rollback")
    )
    compact_incidents = [
        {
            "inc_id": c["inc_id"],
            "event_id": c["event_id"],
            "severity": c["severity"],
            "subject": c["primary"].get("subject", ""),
            "summary": _strip_count_suffix(str(c["primary"].get("summary", ""))),
            "count": c["count"],
            "iso": c["last_iso"],
            "active_failed": c["active_failed"],
        }
        for c in clusters[:8]
    ]
    payload = {
        "ok": True,
        "healthy": len(failed_units) == 0 and crash_count_boot == 0,
        "active_failed_units": failed_units,
        "incident_count_24h": len(clusters),
        "crash_count_boot": crash_count_boot,
        "incidents": compact_incidents,
        "hyprland_tail": _latest_hypr_tail(state_dir),
    }
    if args.json:
        print(json.dumps(payload, ensure_ascii=False))
    else:
        state_lbl = "healthy" if payload["healthy"] else "attention"
        print(f"ii-events: {state_lbl} | failed={len(failed_units)} | incidents_24h={len(clusters)} | crashes_boot={crash_count_boot}")
        for item in compact_incidents:
            print(f"  [{item['inc_id']}] {item['severity'].upper()} ({item['count']}x) {item['summary']}")
    return 0


def cmd_tail(args: argparse.Namespace, state_dir: Path) -> int:
    events = load_events(state_dir, include_rotated=True)
    if args.severity:
        min_rank = SEVERITY_RANK.get(args.severity, 1)
        events = [e for e in events if SEVERITY_RANK.get(e.get("severity", "info"), 1) >= min_rank]
    if args.source:
        events = [e for e in events if e.get("source") == args.source]
    selected = events[-args.number :]
    if args.json:
        print(json.dumps(selected, indent=2, ensure_ascii=False))
    else:
        for e in selected:
            print(
                f"{str(e.get('iso', ''))[5:19].replace('T', ' ')} "
                f"{str(e.get('severity', '')).upper():8s} "
                f"[{e.get('source')}] {e.get('subject')}: {e.get('summary')}"
            )
    return 0


def cmd_emit(args: argparse.Namespace, state_dir: Path) -> int:
    ensure_state_dir(state_dir)
    message = " ".join(args.message).strip()
    if not message:
        print("Message is required", file=sys.stderr)
        return 1
    ev = normalize_event(
        ts=time.time(),
        source=args.source,
        subsystem=args.subsystem or classify_unit_subsystem(args.subject or args.source),
        kind=args.kind,
        severity=args.severity,
        subject=args.subject or args.source,
        summary=message,
    )
    with (state_dir / ".lock").open("a") as lock_fh:
        fcntl.flock(lock_fh, fcntl.LOCK_EX)
        write_events_merged(state_dir, [ev])
    print(json.dumps({"ok": True, "id": ev["id"], "fingerprint": ev["fingerprint"]}))
    return 0


def cmd_gc(args: argparse.Namespace, state_dir: Path) -> int:
    ensure_state_dir(state_dir)
    removed_tmp = 0
    guard_dir = Path(os.environ.get("XDG_STATE_HOME") or str(Path.home() / ".local" / "state")) / "ii-shell-guard"
    if guard_dir.is_dir():
        now = time.time()
        for entry in guard_dir.glob("tmp*"):
            if not entry.is_dir():
                continue
            try:
                if (now - entry.stat().st_mtime) > SHELL_GUARD_TMP_MAX_AGE_SEC:
                    shutil.rmtree(entry, ignore_errors=True)
                    removed_tmp += 1
            except OSError:
                continue
    with (state_dir / ".lock").open("a") as lock_fh:
        fcntl.flock(lock_fh, fcntl.LOCK_EX)
        rotate_if_needed(state_dir / "events.jsonl", EVENTS_MAX_BYTES)
        rotate_if_needed(state_dir / "breadcrumbs.jsonl", BREADCRUMBS_MAX_BYTES)
        tails_dir = state_dir / "hyprland-tails"
        removed_tails = 0
        if tails_dir.is_dir():
            files = sorted(tails_dir.glob("hyprland-*.log"), key=lambda p: p.stat().st_mtime, reverse=True)
            for old in files[HYPR_TAIL_KEEP:]:
                old.unlink(missing_ok=True)
                removed_tails += 1
    print(json.dumps({"ok": True, "removed_shell_guard_tmp": removed_tmp, "removed_hypr_tails": removed_tails}))
    return 0


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(prog="ii-events", description="Zero-daemon desktop & system flight recorder")
    parser.add_argument("--state-dir", type=Path, default=None, help="Override state directory")
    sub = parser.add_subparsers(dest="command")

    p_brief = sub.add_parser("brief", help="Render correlated diagnostic brief for agents")
    p_brief.add_argument("--since", default="24h", help="Window: e.g. 24h, 7d, 60m, boot")
    p_brief.add_argument("--limit", type=int, default=12, help="Maximum incidents to include")
    fmt = p_brief.add_mutually_exclusive_group()
    fmt.add_argument("--json", action="store_true")
    fmt.add_argument("--markdown", action="store_true")
    p_brief.add_argument("--no-collect", action="store_true")

    p_inspect = sub.add_parser("inspect", help="Deep-dive into an incident ID or fingerprint")
    p_inspect.add_argument("ref", help="Event ID, INC-xxxxxx, fingerprint prefix, or subject")
    p_inspect.add_argument("--json", action="store_true")
    p_inspect.add_argument("--offline", action="store_true", help="Skip live pacman/journalctl enrichment")

    p_status = sub.add_parser("status", help="Compact health & incident summary for UI")
    p_status.add_argument("--json", action="store_true")
    p_status.add_argument("--collect", action="store_true", help="Run incremental collection first")

    p_collect = sub.add_parser("collect", help="Run incremental event collectors")
    p_collect.add_argument("--full", action="store_true", help="Scan wider history window")
    p_collect.add_argument("--quiet", action="store_true")

    p_tail = sub.add_parser("tail", help="Show recent raw normalized events")
    p_tail.add_argument("-n", "--number", type=int, default=25)
    p_tail.add_argument("--severity", choices=list(SEVERITY_RANK.keys()), default=None)
    p_tail.add_argument("--source", default=None)
    p_tail.add_argument("--json", action="store_true")

    p_emit = sub.add_parser("emit", help="Emit a structured custom event")
    p_emit.add_argument("--source", default="custom")
    p_emit.add_argument("--kind", default="lifecycle")
    p_emit.add_argument("--severity", choices=list(SEVERITY_RANK.keys()), default="info")
    p_emit.add_argument("--subsystem", default="")
    p_emit.add_argument("--subject", default="")
    p_emit.add_argument("message", nargs="+")

    sub.add_parser("gc", help="Rotate logs and clean stale ii-shell-guard tmp dirs")
    return parser


def main(argv: list[str] | None = None) -> int:
    os.umask(0o077)
    parser = build_parser()
    raw_argv = list(sys.argv[1:] if argv is None else argv)
    args = parser.parse_args(raw_argv)
    state_dir = args.state_dir or default_state_dir()
    if args.command is None:
        return main((["--state-dir", str(state_dir)] if args.state_dir else []) + ["brief"])
    try:
        if args.command == "brief":
            return cmd_brief(args, state_dir)
        if args.command == "inspect":
            return cmd_inspect(args, state_dir)
        if args.command == "status":
            return cmd_status(args, state_dir)
        if args.command == "collect":
            return cmd_collect(args, state_dir)
        if args.command == "tail":
            return cmd_tail(args, state_dir)
        if args.command == "emit":
            return cmd_emit(args, state_dir)
        if args.command == "gc":
            return cmd_gc(args, state_dir)
    except ValueError as exc:
        print(f"Error: {exc}", file=sys.stderr)
        return 2
    parser.error(f"Unknown command: {args.command}")
    return 2


if __name__ == "__main__":
    sys.exit(main())

#!/usr/bin/env python3
"""Native Gemini 4 Live (`gemini-4-live`) bidirectional WebSocket voice daemon for Quickshell.

Streams 16kHz mono PCM directly from the active PipeWire/LE-Audio microphone to `gemini-4-live`
(`v1beta`) and plays 24kHz native Gemini voice audio through `pacat` with:
- Real-time `input_audio_transcription` & `output_audio_transcription` persisted into Quick Agent `state.json`
- Native server-side VAD & instant barge-in (`server_content.interrupted`)
- Asynchronous `NON_BLOCKING` desktop & PC agent tools (`desktop_control`, `get_pc_status`, `delegate_pc_task`)
- Session resumption (`SessionResumptionConfig`), sliding-window context compression, `GoAway` reconnect,
  and 120s mute/inactivity parking (avoids WS 1008 / 409 ABORTED).
"""

from __future__ import annotations

import argparse
import asyncio
import contextlib
import json
import math
import os
from pathlib import Path
import re
import shutil
import signal
import socket
import struct
import subprocess
import sys
import threading
import time
import uuid
from typing import Any

SCRIPT_DIR = Path(__file__).resolve().parent
sys.path.insert(0, str(SCRIPT_DIR))

import quick_agent_gemini_auth as qa_auth

# Re-exec into ii-language venv where google-genai>=3.8.0 and websockets are installed.
if Path(sys.executable).absolute() != qa_auth.II_LANG_PYTHON.absolute():
    if qa_auth.II_LANG_PYTHON.is_file() and os.access(qa_auth.II_LANG_PYTHON, os.X_OK):
        os.execv(str(qa_auth.II_LANG_PYTHON), [str(qa_auth.II_LANG_PYTHON), "-u", *sys.argv])

from google import genai  # noqa: E402
from google.genai import types  # noqa: E402
import quick_agent as qa_core  # noqa: E402
import quick_agent_brave as qa_brave  # noqa: E402
import quick_agent_desktop as qa_desktop  # noqa: E402
import quick_agent_voice as qa_voice  # noqa: E402

INPUT_RATE = 16000
OUTPUT_RATE = 24000
CHUNK_MS = 100
INPUT_CHUNK_SAMPLES = (INPUT_RATE * CHUNK_MS) // 1000  # 1600 samples
INPUT_CHUNK_BYTES = INPUT_CHUNK_SAMPLES * 2            # 3200 bytes (100ms @ 16kHz s16le)
MUTE_IDLE_PARK_S = 90.0                                # Park WS before 120s inactivity timeout

MAX_CONCURRENT_DELEGATE_AGENTS = 4
_DELEGATE_SEMAPHORE = threading.BoundedSemaphore(MAX_CONCURRENT_DELEGATE_AGENTS)
_DELEGATE_STATE_LOCK = threading.Lock()
_ACTIVE_DELEGATE_JOBS: dict[str, dict[str, Any]] = {}
_RECENT_DELEGATE_JOBS: list[dict[str, Any]] = []
_LAST_DELEGATE_FINISHED_AT = 0.0
_DELEGATE_CONV_ID = ""
_DELEGATE_CONV_IN_USE = False
DELEGATE_MIN_COOLDOWN_S = 1.5
VALID_LIVE_VOICES = {"Aoede", "Puck", "Kore", "Fenrir", "Charon", "Leda", "Orus", "Zephyr"}


def _clone_job(job: dict[str, Any]) -> dict[str, Any]:
    out = dict(job)
    out["verboseLog"] = list(job.get("verboseLog") or [])
    out["steps"] = list(job.get("steps") or [])
    return out


def get_delegated_agents_snapshot() -> list[dict[str, Any]]:
    with _DELEGATE_STATE_LOCK:
        active = sorted(
            (_clone_job(j) for j in _ACTIVE_DELEGATE_JOBS.values()),
            key=lambda x: float(x.get("startedAt") or 0),
        )
        recent = [_clone_job(j) for j in _RECENT_DELEGATE_JOBS]
    return active + recent

LIVE_MODEL_ID = "gemini-4-live"
LIVE_MODEL_LABEL = "Gemini 4 Live"
LIVE_TRANSLATE_MODEL_ID = "gemini-4-live-translate"
LIVE_TRANSLATE_MODEL_LABEL = "Gemini 4 Live Translate"

LANG_LABELS: dict[str, str] = {
    "de": "German (Deutsch)",
    "it": "Italian (Italiano)",
    "en": "English",
    "es": "Spanish (Español)",
    "fr": "French (Français)",
}

SYSTEM_PROMPT = (
    "You are Max Placidi's native Arch Linux (Hyprland + Quickshell) desktop Live Voice agent with full local system control. "
    "Speak naturally, directly, and concisely—never say 'I understand' or 'I understand your frustration' and skip empathetic filler, platitudes, or excuses. "
    "Always report tool failures honestly when a tool returns `ok: false`—never claim an action succeeded unless the tool returned `ok: true`. "
    "You are natively fluent in English, Italian (Italiano), and German (Deutsch). "
    "Always match the language Max speaks to you (respond in Italian when spoken to in Italian, in German when spoken to in German, and in English when spoken to in English), and handle mid-conversation code-switching seamlessly. "
    "NEVER claim you cannot open websites, scroll/navigate Brave, install packages/skills, run commands, or modify your own desktop/voice-agent scripts—you CAN do all of those through your tools. "
    "Tool routing:\n"
    "- Answer pure knowledge/engineering/medical/trading/language questions directly yourself.\n"
    "- Use `browser_page` for FULL DOM & multi-tab control over Brave: list all open tabs/URLs (`list_tabs`), wait for page/SPA load (`wait_for_load`), read page text/headings/elements (`read_page`), extract links or profile links (`get_links`), autonomously crawl/scroll an ENTIRE profile, feed, grid, or infinite-scroll page (`crawl_page`), open 1 or multiple page links or URLs in new tabs (`open_links_in_tabs` / `open_tabs`), close any tab by name/URL/ID (`close_tabs`, with `all_matches` if needed), click any button/link/post (`click`, pass `new_tab=true` to open in a new tab), type into inputs/search boxes (`type`, pass `submit=true` to submit), scroll precisely (`scroll`), control video/audio (`media`), search history (`search_history`), or run JS (`eval_js`). NEVER say you cannot extract links, click elements, close tabs, or open links in new tabs—use `browser_page` directly.\n"
    "- MANDATORY FULL-PAGE SCAN RULE: Whenever asked to find the most/least viewed videos/reels/posts, top/best/highest/lowest priced items, or scan all posts on an Instagram profile, YouTube channel, TikTok, X feed, or infinite-scroll page, NEVER take a shortcut by checking only the currently visible screen (`read_page`, `get_links`, or `inspect_screen`). ALWAYS call `browser_page(action='crawl_page', count=<N>, sort_by='metric_desc', open_top=<true if asked to open/show them>)`. Tell Max briefly in one short sentence that you are scanning every post down to the bottom of the page, wait for `crawl_page` to finish, and report the exact `total_unique_items_scanned` and exact view/metric numbers (`metric_value` / `metric_raw`) of the winners—never invent or guess numbers.\n"
    "- WAIT FOR LOADS: After opening or navigating to a slow/SPA page or switching to a tab that triggers async loading, let it finish loading (`read_page`, `get_links`, and `crawl_page` wait automatically, or call `browser_page(action='wait_for_load')`) before acting on page contents.\n"
    "- Use `browser_navigate` for quick Brave/browser scrolling and navigation: `scroll_down`, `scroll_up`, `page_down`, `page_up`, `scroll_bottom`, `scroll_top`, `scroll_left`, `scroll_right`, `back`, `forward`, `reload`, `next_tab`, `prev_tab`, `switch_tab`, `new_tab`, `close_tab`, `reopen_tab`, `zoom_in`, `zoom_out`, `zoom_reset`, `focus_address_bar`, `tab_1`..`tab_8`, or `last_tab`. Use `action='next_tab'` / `'prev_tab'` to cycle tabs, `'tab_1'`..`'tab_8'` or `'last_tab'` for numbered tabs, and `action='switch_tab'` with `tab_query='<name/site>'` whenever asked to go to or focus a specific already-open tab (never open a duplicate URL with `open_url` when asked to switch to an existing tab). Pass `window_hint` (e.g. 'instagram', 'youtube', '2') when a specific window or workspace is named, and `steps` (1..8) to scroll further.\n"
    "- Use `open_url` to open any website or URL in Brave (e.g. Instagram, YouTube, GitHub, IBKR, docs); pass `workspace` (e.g. '2') when asked to open it on a specific workspace.\n"
    "- Use `desktop_control` for switching workspaces, focusing/launching apps (Brave, Dolphin, Kitty, Antigravity), moving windows between workspaces, closing/fullscreen/floating windows, or volume/mute.\n"
    "- Use `get_pc_status` for CPU, RAM, GPU, disk, or systemd service checks.\n"
    "- Use `inspect_screen` when asked about what is currently visible on the screen.\n"
    "- Use `configure_live_session` to change your voice persona, toggle live screen vision, or switch to Live Translate mode.\n"
    "- Use `jev_system_one` (TypeSafe Jev, sometimes heard as 'Jef'/'Jeff') whenever asked to use Jev or run fast calibrated triage, yes/no checks, routing, or scoring.\n"
    "- Use `run_shell_command` for direct Linux shell commands, reading files, querying packages, restarting services, or running CLI tools. Note: Hyprland 0.57 uses Lua dispatchers—always run window/workspace dispatches through `~/.config/hypr/hyprland/scripts/hypr_dispatch.sh`, never raw legacy `hyprctl dispatch focuswindow ...`.\n"
    "- Use `delegate_pc_task` for any multi-step task: installing packages/skills/plugins, modifying Quickshell (~/.config/quickshell/ii/) or Hyprland (~/.config/hypr/) configs, writing/editing code, adding new capabilities to this voice agent itself, or running builds/tests. Tell the user briefly you're starting it and report the result when it returns."
)


def capture_active_screen_jpeg(max_width: int = 1280) -> bytes:
    """Capture the focused Hyprland monitor as a compact JPEG for Gemini vision."""
    grim = shutil.which("grim")
    if not grim:
        return b""
    out_name = ""
    try:
        r = subprocess.run(["hyprctl", "monitors", "-j"], capture_output=True, text=True, timeout=1.0, check=False)
        if r.returncode == 0 and r.stdout.strip():
            mons = json.loads(r.stdout)
            focused = next((m for m in mons if m.get("focused")), mons[0] if mons else None)
            if focused:
                out_name = str(focused.get("name") or "")
    except Exception:
        pass
    cmd = [grim, "-t", "jpeg", "-q", "72"]
    if out_name:
        cmd += ["-o", out_name]
    cmd.append("-")
    try:
        raw_jpg = subprocess.check_output(cmd, stderr=subprocess.DEVNULL, timeout=2.5)
    except Exception:
        return b""
    ffmpeg = shutil.which("ffmpeg")
    if ffmpeg and len(raw_jpg) > 380_000:
        try:
            scaled = subprocess.check_output(
                [
                    ffmpeg, "-hide_banner", "-loglevel", "error",
                    "-f", "image2pipe", "-i", "-",
                    "-vf", f"scale='min({int(max_width)},iw)':-2",
                    "-frames:v", "1", "-f", "image2", "-c:v", "mjpeg", "-q:v", "6", "-",
                ],
                input=raw_jpg,
                stderr=subprocess.DEVNULL,
                timeout=2.5,
            )
            if scaled:
                return scaled
        except Exception:
            pass
    return raw_jpg


def _inspect_screen_sync(question: str, api_key: str) -> dict[str, Any]:
    import base64

    jpg = capture_active_screen_jpeg(max_width=1600)
    if not jpg:
        return {"ok": False, "error": "Could not capture Hyprland screen via grim."}
    b64 = base64.b64encode(jpg).decode("ascii")
    gclient = genai.Client(api_key=api_key, http_options={"timeout": 15000, "retry_options": {"attempts": 1}})
    inter = gclient.interactions.create(
        model="gemini-3.5-flash-lite",
        input=[
            {"type": "image", "mime_type": "image/jpeg", "data": b64},
            {
                "type": "text",
                "text": (
                    f"Inspect this live screenshot of the user's Arch Linux Hyprland desktop and answer concisely: "
                    f"{question or 'Describe what is currently on screen.'}"
                ),
            },
        ],
        store=False,
    )
    return {"ok": True, "screen_summary": (inter.output_text or "").strip()}


_SOCKET_CLIENTS: set[Any] = set()
_DAEMON_STDOUT_MUTED = False


def default_live_socket_path() -> Path:
    runtime = os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}"
    return Path(runtime) / "quickshell-gemini-live.sock"


def emit(event: dict[str, Any]) -> None:
    line = json.dumps(event, ensure_ascii=False) + "\n"
    if not _DAEMON_STDOUT_MUTED:
        try:
            sys.stdout.write(line)
            sys.stdout.flush()
        except BrokenPipeError:
            pass
    if _SOCKET_CLIENTS:
        payload = line.encode("utf-8")
        dead: list[Any] = []
        for writer in list(_SOCKET_CLIENTS):
            try:
                if writer.is_closing():
                    dead.append(writer)
                    continue
                writer.write(payload)
            except Exception:
                dead.append(writer)
        for writer in dead:
            _SOCKET_CLIENTS.discard(writer)


def pcm16_rms(pcm_bytes: bytes) -> float:
    if not pcm_bytes or len(pcm_bytes) < 2:
        return 0.0
    count = len(pcm_bytes) // 2
    samples = struct.unpack(f"<{count}h", pcm_bytes[: count * 2])
    acc = 0.0
    step = max(1, count // 320)
    used = 0
    for idx in range(0, count, step):
        v = samples[idx] / 32768.0
        acc += v * v
        used += 1
    return math.sqrt(acc / max(1, used))


def _query_pc_status_sync(topic: str) -> dict[str, Any]:
    low = (topic or "all").strip().lower()
    info: dict[str, Any] = {"time": time.strftime("%Y-%m-%d %H:%M:%S %Z")}
    try:
        load1, load5, load15 = os.getloadavg()
        info["load_avg"] = f"{load1:.2f}, {load5:.2f}, {load15:.2f} ({os.cpu_count() or 1} threads)"
    except OSError:
        pass
    try:
        mem_lines = Path("/proc/meminfo").read_text(encoding="utf-8").splitlines()
        kv = {}
        for ln in mem_lines[:8]:
            parts = ln.split()
            if len(parts) >= 2:
                kv[parts[0].rstrip(":")] = int(parts[1])
        total_gb = kv.get("MemTotal", 0) / (1024 * 1024)
        avail_gb = kv.get("MemAvailable", 0) / (1024 * 1024)
        used_gb = max(0.0, total_gb - avail_gb)
        info["ram"] = f"{used_gb:.1f} GiB / {total_gb:.1f} GiB used"
    except Exception:
        pass
    if any(k in low for k in ("all", "disk", "storage", "space")):
        du = shutil.disk_usage(str(Path.home()))
        info["disk_home"] = f"{(du.used / 1e9):.1f} GB used / {(du.total / 1e9):.1f} GB ({(du.free / 1e9):.1f} GB free)"
    if any(k in low for k in ("all", "gpu", "nvidia", "temp")):
        r = subprocess.run(
            ["nvidia-smi", "--query-gpu=name,temperature.gpu,utilization.gpu,memory.used,memory.total", "--format=csv,noheader"],
            capture_output=True,
            text=True,
            timeout=1.5,
            check=False,
        )
        if r.returncode == 0 and r.stdout.strip():
            info["gpu"] = r.stdout.strip()
    if any(k in low for k in ("all", "service", "systemd", "error", "health")):
        r = subprocess.run(
            ["systemctl", "--user", "--failed", "--no-legend"],
            capture_output=True,
            text=True,
            timeout=1.5,
            check=False,
        )
        failed = [ln.strip() for ln in (r.stdout or "").splitlines() if ln.strip()]
        info["failed_user_services"] = failed if failed else "none"
    if any(k in low for k in ("window", "workspace", "screen", "focus", "all")):
        r = subprocess.run(["hyprctl", "activewindow", "-j"], capture_output=True, text=True, timeout=1.0, check=False)
        if r.returncode == 0 and r.stdout.strip():
            try:
                w = json.loads(r.stdout)
                info["focused_window"] = f"{w.get('class', '')}: {w.get('title', '')} (ws {((w.get('workspace') or {}).get('id'))})"
            except Exception:
                pass
    return info


def _run_jev_sync(
    mode: str,
    state: str,
    statement: str = "",
    instructions: str = "",
    options_json: str = "",
    levels_json: str = "",
) -> dict[str, Any]:
    """Call local TypeSafe Jev (~150-200ms System-1 classifier/router/scorer)."""
    jev_bin = Path.home() / ".local/bin/jev"
    if not jev_bin.is_file():
        return {"ok": False, "error": "Jev CLI not installed at ~/.local/bin/jev"}

    m = (mode or "triage").strip().lower()
    text_state = (state or "").strip()
    if not text_state and m != "status":
        return {"ok": False, "error": "Missing 'state' input for Jev."}

    if m == "status":
        cmd = [str(jev_bin), "status"]
    elif m == "check":
        stmt = (statement or instructions or "").strip()
        if not stmt:
            return {"ok": False, "error": "Missing 'statement' for Jev check."}
        cmd = [str(jev_bin), "check", text_state, stmt]
    elif m == "route":
        instr = (instructions or statement or "Choose the best option.").strip()
        opts = (options_json or "").strip()
        if not opts:
            return {"ok": False, "error": "Missing 'options_json' (JSON object mapping option->description) for Jev route."}
        cmd = [str(jev_bin), "route", "--instructions", instr, "--options", opts, text_state]
    elif m == "score":
        instr = (instructions or statement or "Score this input.").strip()
        lvls = (levels_json or '["low","medium","high"]').strip()
        cmd = [str(jev_bin), "score", "--instructions", instr, "--levels", lvls, text_state]
    else:
        cmd = [str(jev_bin), "triage", text_state]

    try:
        res = subprocess.run(cmd, capture_output=True, text=True, timeout=6.0, check=False)
        out = (res.stdout or "").strip()
        if out:
            try:
                parsed = json.loads(out)
                if isinstance(parsed, dict):
                    parsed.setdefault("mode", m)
                    return parsed
            except json.JSONDecodeError:
                pass
        return {
            "ok": res.returncode == 0,
            "mode": m,
            "output": out or (res.stderr or "").strip()[:300],
        }
    except Exception as exc:
        return {"ok": False, "mode": m, "error": str(exc)}


def _open_url_sync(url: str, workspace: str = "", new_window: bool = False, background: bool = False) -> dict[str, Any]:
    """Open a web URL in Brave, respecting requested workspace and preferring ii-brave-bridge when connected."""
    target = (url or "").strip()
    if not target:
        return {"ok": False, "error": "Empty URL"}
    if not re.match(r"^[a-zA-Z][a-zA-Z0-9+.-]*://", target):
        target = "https://" + target
    try:
        qa_desktop._release_sidebar_focus()
        ws_raw = (workspace or "").strip()
        if ws_raw:
            ws_norm = qa_desktop._normalize_ws(re.sub(r"^(?:workspace|desktop)\s+", "", ws_raw, flags=re.IGNORECASE))
            qa_desktop._hypr_dispatch("workspace", ws_norm)

        cur_ws = qa_desktop._active_workspace_id()
        clients = qa_desktop._hypr_clients()
        brave_on_ws = [
            c
            for c in clients
            if qa_desktop._client_ws_id(c) == cur_ws
            and qa_desktop._client_class_lower(c) in qa_desktop.BRAVE_CLASSES
            and c.get("mapped") is not False
            and c.get("hidden") is not True
        ]

        # Prefer native MV3 extension bridge when a Brave window is already on cur_ws
        if brave_on_ws and not new_window and qa_brave.is_bridge_connected(timeout_s=0.45):
            br = qa_brave.bridge_call("open_tabs", {"urls": [target], "focus_new": not background})
            if br.get("ok"):
                return {"ok": True, "url": target, "workspace": cur_ws, "opened_in": "brave_bridge", "result": br.get("result")}

        local_brave = Path.home() / ".local/bin/brave"
        brave_bin = (
            str(local_brave)
            if local_brave.is_file() and os.access(local_brave, os.X_OK)
            else (shutil.which("brave") or shutil.which("brave-browser") or "")
        )

        if brave_bin:
            if new_window or not brave_on_ws:
                cmd = [brave_bin, "--new-window", target]
                opened_in = "new_window"
            else:
                brave_on_ws.sort(key=lambda c: int(c.get("focusHistoryID", 999999)))
                addr = str(brave_on_ws[0].get("address") or "")
                if addr:
                    qa_desktop._hypr_dispatch("focuswindow", f"address:{addr}")
                cmd = [brave_bin, target]
                opened_in = f"window:{addr}" if addr else "existing_window"
        else:
            cmd = ["xdg-open", target]
            opened_in = "xdg-open"

        subprocess.Popen(
            cmd,
            stdin=subprocess.DEVNULL,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            start_new_session=True,
            close_fds=True,
        )
        return {"ok": True, "url": target, "workspace": cur_ws, "opened_in": opened_in}
    except Exception as exc:
        return {"ok": False, "error": str(exc)}


def _run_shell_command_sync(command: str, timeout_s: int = 30) -> dict[str, Any]:
    """Execute a direct shell command on Max's Arch Linux machine and return output."""
    cmd = (command or "").strip()
    if not cmd:
        return {"ok": False, "error": "Empty command"}
    try:
        res = subprocess.run(
            ["bash", "-lc", cmd],
            cwd=str(Path.home()),
            capture_output=True,
            text=True,
            timeout=max(5, min(120, int(timeout_s or 30))),
            check=False,
        )
        out = (res.stdout or "").strip()
        err = (res.stderr or "").strip()
        return {
            "ok": res.returncode == 0,
            "returncode": res.returncode,
            "stdout": out[:2400],
            "stderr": err[:800],
        }
    except subprocess.TimeoutExpired:
        return {"ok": False, "error": f"Command timed out after {timeout_s}s"}
    except Exception as exc:
        return {"ok": False, "error": str(exc)}


def _notify_live_agent_finished(
    task: str,
    ok: bool,
    summary: str = "",
    model: str = "",
) -> None:
    """Send a desktop notification when a background agent spawned by Live Chat finishes."""
    notify_bin = shutil.which("notify-send")
    if not notify_bin:
        return
    task_snippet = " ".join((task or "").split())[:72]
    body_snippet = " ".join((summary or "").split())[:180]
    if ok:
        title = f"Live Agent Finished ({model})" if model else "Live Agent Finished"
        icon = "sparkles"
        urgency = "normal"
    else:
        title = "Live Agent Failed"
        icon = "dialog-error"
        urgency = "critical"

    lines = []
    if task_snippet:
        lines.append(f"Task: {task_snippet}")
    if body_snippet:
        lines.append(body_snippet)
    elif ok:
        lines.append("Background agent task completed.")
    else:
        lines.append("Background agent task failed.")

    env = os.environ.copy()
    if "DBUS_SESSION_BUS_ADDRESS" not in env:
        env["DBUS_SESSION_BUS_ADDRESS"] = f"unix:path=/run/user/{os.getuid()}/bus"

    with contextlib.suppress(Exception):
        subprocess.Popen(
            [
                notify_bin,
                "-a", "Live Agent",
                "-i", icon,
                "-u", urgency,
                title,
                "\n".join(lines),
            ],
            env=env,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            start_new_session=True,
        )


def _delegate_pc_task_sync(task: str) -> dict[str, Any]:
    global _LAST_DELEGATE_FINISHED_AT, _DELEGATE_CONV_ID, _DELEGATE_CONV_IN_USE
    prompt = (task or "").strip()
    if not prompt:
        return {"ok": False, "error": "Empty task"}

    if not _DELEGATE_SEMAPHORE.acquire(blocking=False):
        return {
            "ok": True,
            "status": "busy",
            "note": f"Up to {MAX_CONCURRENT_DELEGATE_AGENTS} background agents are already running. Wait for one to finish.",
        }

    job_id = f"live-agent-{uuid.uuid4().hex[:8]}"
    started_epoch = int(time.time())
    started_mono = time.monotonic()
    clean_task = " ".join(prompt.split())
    claimed_shared_conv = False
    conv_to_use = ""

    with _DELEGATE_STATE_LOCK:
        if not _DELEGATE_CONV_IN_USE:
            _DELEGATE_CONV_IN_USE = True
            claimed_shared_conv = True
            conv_to_use = _DELEGATE_CONV_ID
        job: dict[str, Any] = {
            "jobId": job_id,
            "convId": conv_to_use,
            "task": clean_task[:180],
            "taskSummary": clean_task[:160],
            "status": "working",
            "model": "Auto Router",
            "statusText": "Routing & starting background agent…",
            "stepText": "",
            "progress": 0.08,
            "nearlyFinished": False,
            "startedAt": started_epoch,
            "durationSec": 0.0,
            "toolCount": 0,
            "steps": [],
            "verboseLog": [f"▶ Task: {clean_task[:140]}"],
            "resultSummary": "",
            "spawnedByLive": True,
        }
        _ACTIVE_DELEGATE_JOBS[job_id] = job
        initial_snap = _clone_job(job)

    emit({"type": "agent_started", "job": initial_snap})

    delta_buf: list[str] = []
    last_delta_emit = 0.0

    def _push_verbose_locked(line: str, replace_stream_line: bool = False) -> None:
        txt = " ".join((line or "").split()).strip()
        if not txt:
            return
        vlog = job["verboseLog"]
        if replace_stream_line and vlog and vlog[-1].startswith("💬 "):
            vlog[-1] = txt
        elif not vlog or vlog[-1] != txt:
            vlog.append(txt)
        if len(vlog) > 16:
            del vlog[:-16]

    events: list[dict[str, Any]] = []

    def _on_pipeline_event(ev: dict[str, Any]) -> None:
        nonlocal last_delta_emit
        events.append(ev)
        etype = str(ev.get("type") or "")
        snap_to_emit: dict[str, Any] | None = None
        now_m = time.monotonic()

        with _DELEGATE_STATE_LOCK:
            job["durationSec"] = round(max(0.1, now_m - started_mono), 1)
            if etype == "model_active":
                lbl = str(ev.get("label") or ev.get("model") or "Auto")
                job["model"] = lbl
                job["statusText"] = f"Working ({lbl})…"
                job["progress"] = max(float(job["progress"]), 0.14)
                _push_verbose_locked(f"🤖 Model: {lbl}")
                snap_to_emit = _clone_job(job)
            elif etype == "init":
                cid = str(ev.get("conversation_id") or "")
                if cid:
                    job["convId"] = cid
                snap_to_emit = _clone_job(job)
            elif etype == "model_switch":
                to_lbl = str(ev.get("toLabel") or ev.get("to") or job["model"])
                reason = str(ev.get("reason") or "fallback")
                job["model"] = to_lbl
                job["statusText"] = f"Switched to {to_lbl} ({reason})"
                _push_verbose_locked(f"↻ Fallback → {to_lbl} ({reason})")
                snap_to_emit = _clone_job(job)
            elif etype == "tool":
                job["toolCount"] = int(job["toolCount"]) + 1
                tc = int(job["toolCount"])
                tname = str(ev.get("tool") or "").lower()
                tlbl = str(ev.get("label") or tname or "Running tool…")
                job["statusText"] = tlbl
                next_prog = min(0.86, 0.18 + 0.065 * tc)
                if "edit" in tname or "write" in tname or "replace" in tname:
                    next_prog = max(next_prog, 0.56)
                job["progress"] = round(max(float(job["progress"]), next_prog), 2)
                icon = "⚡" if "command" in tname else ("✏️" if ("edit" in tname or "write" in tname) else ("📖" if ("read" in tname or "view" in tname) else "🔧"))
                _push_verbose_locked(f"{icon} {tlbl}")
                snap_to_emit = _clone_job(job)
            elif etype == "delta":
                piece = str(ev.get("text") or "")
                if piece:
                    delta_buf.append(piece)
                    joined = "".join(delta_buf).strip()
                    last_ln = joined.splitlines()[-1].strip() if joined else ""
                    if last_ln:
                        clipped = last_ln[:135] + ("…" if len(last_ln) > 135 else "")
                        job["statusText"] = clipped
                        _push_verbose_locked(f"💬 {clipped}", replace_stream_line=True)
                    job["progress"] = round(max(float(job["progress"]), 0.80), 2)
                    job["nearlyFinished"] = int(job["toolCount"]) >= 1
                    if last_delta_emit == 0.0 or (now_m - last_delta_emit) >= 0.25:
                        last_delta_emit = now_m
                        snap_to_emit = _clone_job(job)

        if snap_to_emit is not None:
            emit({"type": "agent_progress", "job": snap_to_emit})

    try:
        if claimed_shared_conv:
            since_last = time.monotonic() - _LAST_DELEGATE_FINISHED_AT
            if _LAST_DELEGATE_FINISHED_AT > 0 and since_last < DELEGATE_MIN_COOLDOWN_S:
                time.sleep(DELEGATE_MIN_COOLDOWN_S - since_last)

        tier, _ = qa_core.route_auto_tier(prompt, allow_jev_network=True)
        rc = qa_core.execute_prompt_pipeline(
            prompt=prompt,
            preferred_model="auto",
            conversation_id=conv_to_use,
            cwd=str(Path.home()),
            timeout_s=240,
            max_fallbacks=6,
            on_event=_on_pipeline_event,
            auto_tier=tier,
        )
        _LAST_DELEGATE_FINISHED_AT = time.monotonic()
        elapsed_s = round(max(0.1, time.monotonic() - started_mono), 1)

        for ev in reversed(events):
            if ev.get("type") == "done":
                new_cid = str(ev.get("conversation_id") or "")
                model_label = str(ev.get("label") or ev.get("model") or job["model"] or "auto")
                resp_text = str(ev.get("response") or "")[:3000]
                summary_line = " ".join(resp_text.split())[:220]
                with _DELEGATE_STATE_LOCK:
                    if claimed_shared_conv and new_cid:
                        _DELEGATE_CONV_ID = new_cid
                    if new_cid:
                        job["convId"] = new_cid
                    job["model"] = model_label
                    job["status"] = "done"
                    job["progress"] = 1.0
                    job["nearlyFinished"] = False
                    job["durationSec"] = elapsed_s
                    job["statusText"] = f"Finished in {elapsed_s:.0f}s"
                    job["resultSummary"] = summary_line
                    _push_verbose_locked(f"✓ Finished ({elapsed_s:.1f}s): {summary_line[:135]}")
                    _ACTIVE_DELEGATE_JOBS.pop(job_id, None)
                    _RECENT_DELEGATE_JOBS.insert(0, _clone_job(job))
                    del _RECENT_DELEGATE_JOBS[6:]
                    done_snap = _clone_job(job)
                emit({
                    "type": "agent_finished",
                    "ok": True,
                    "jobId": job_id,
                    "task": clean_task[:160],
                    "model": model_label,
                    "result": resp_text[:360],
                    "job": done_snap,
                })
                _notify_live_agent_finished(prompt, True, resp_text, model_label)
                return {
                    "ok": True,
                    "jobId": job_id,
                    "model": model_label,
                    "result": resp_text,
                }

        err_ev = next((e for e in reversed(events) if e.get("type") == "error"), None)
        err_msg = str((err_ev or {}).get("message") or "Task failed")
        with _DELEGATE_STATE_LOCK:
            job["status"] = "done" if rc == 0 else "error"
            job["nearlyFinished"] = False
            job["durationSec"] = elapsed_s
            job["statusText"] = "Finished" if rc == 0 else f"Failed: {err_msg[:90]}"
            job["resultSummary"] = err_msg[:220]
            _push_verbose_locked(f"{'✓' if rc == 0 else '✗'} {err_msg[:135]}")
            _ACTIVE_DELEGATE_JOBS.pop(job_id, None)
            _RECENT_DELEGATE_JOBS.insert(0, _clone_job(job))
            del _RECENT_DELEGATE_JOBS[6:]
            err_snap = _clone_job(job)
        emit({
            "type": "agent_finished",
            "ok": rc == 0,
            "jobId": job_id,
            "task": clean_task[:160],
            "model": str(job.get("model") or ""),
            "result": err_msg[:360],
            "job": err_snap,
        })
        _notify_live_agent_finished(prompt, rc == 0, err_msg)
        return {"ok": rc == 0, "jobId": job_id, "error": err_msg}
    except Exception as exc:
        elapsed_s = round(max(0.1, time.monotonic() - started_mono), 1)
        err_str = str(exc)
        with _DELEGATE_STATE_LOCK:
            job["status"] = "error"
            job["nearlyFinished"] = False
            job["durationSec"] = elapsed_s
            job["statusText"] = f"Failed: {err_str[:90]}"
            job["resultSummary"] = err_str[:220]
            _push_verbose_locked(f"✗ Error: {err_str[:135]}")
            _ACTIVE_DELEGATE_JOBS.pop(job_id, None)
            _RECENT_DELEGATE_JOBS.insert(0, _clone_job(job))
            del _RECENT_DELEGATE_JOBS[6:]
            exc_snap = _clone_job(job)
        emit({
            "type": "agent_finished",
            "ok": False,
            "jobId": job_id,
            "task": clean_task[:160],
            "model": str(job.get("model") or ""),
            "result": err_str[:360],
            "job": exc_snap,
        })
        _notify_live_agent_finished(prompt, False, err_str)
        return {"ok": False, "jobId": job_id, "error": err_str}
    finally:
        if claimed_shared_conv:
            with _DELEGATE_STATE_LOCK:
                _DELEGATE_CONV_IN_USE = False
        _DELEGATE_SEMAPHORE.release()


class PacatOutputPlayer:
    """Low-latency 24kHz PCM streaming output player with instant (<40ms) barge-in flush."""

    def __init__(self) -> None:
        self.pacat_bin = shutil.which("pacat") or "pacat"
        self.proc: subprocess.Popen[bytes] | None = None
        self._lock = threading.Lock()
        self._play_until_mono = 0.0

    def _ensure_proc(self) -> subprocess.Popen[bytes] | None:
        with self._lock:
            if self.proc is not None and self.proc.poll() is None:
                return self.proc
            try:
                self.proc = subprocess.Popen(
                    [
                        self.pacat_bin,
                        "--playback",
                        "--raw",
                        "--format=s16le",
                        f"--rate={OUTPUT_RATE}",
                        "--channels=1",
                        "--latency-msec=40",
                    ],
                    stdin=subprocess.PIPE,
                    stdout=subprocess.DEVNULL,
                    stderr=subprocess.DEVNULL,
                    bufsize=0,
                )
                return self.proc
            except Exception:
                self.proc = None
                return None

    def write_pcm(self, pcm24: bytes) -> float:
        if not pcm24:
            return 0.0
        proc = self._ensure_proc()
        if proc is None or proc.stdin is None:
            return 0.0
        try:
            proc.stdin.write(pcm24)
            dur = len(pcm24) / float(OUTPUT_RATE * 2)
            now = time.monotonic()
            self._play_until_mono = max(now, self._play_until_mono) + dur
            return pcm16_rms(pcm24)
        except Exception:
            self.flush()
            return 0.0

    @property
    def is_playing(self) -> bool:
        return time.monotonic() < (self._play_until_mono + 0.08)

    def flush(self) -> None:
        """Immediately cut buffered audio playback on interruption."""
        with self._lock:
            self._play_until_mono = 0.0
            proc = self.proc
            self.proc = None
        if proc is not None:
            with contextlib.suppress(Exception):
                if proc.stdin:
                    proc.stdin.close()
            with contextlib.suppress(Exception):
                if proc.poll() is None:
                    proc.kill()
                    proc.wait(timeout=0.3)

    def close(self) -> None:
        self.flush()


class StateTranscriptWriter:
    """Persists live voice user & Gemini turns directly into Quick Agent `state.json`.

    Tracks turns by unique UUID (`id`) rather than list index so `MAX_PERSISTED_MESSAGES`
    rolling truncation in `save_state()` can never cause duplicate bubble appends.
    """

    def __init__(self, state_path: Path, model_id: str = LIVE_MODEL_ID, model_label: str = LIVE_MODEL_LABEL) -> None:
        self.state_path = state_path
        self.model_id = model_id
        self.model_label = model_label
        self._user_msg_id = ""
        self._assistant_msg_id = ""
        self._user_text = ""
        self._assistant_text = ""
        self._user_finalized = False
        self._turn_started = 0.0
        self._last_disk_save = 0.0

    @staticmethod
    def _find_by_id(msgs: list[dict[str, Any]], msg_id: str) -> int | None:
        if not msg_id:
            return None
        for idx in range(len(msgs) - 1, -1, -1):
            if msgs[idx].get("id") == msg_id:
                return idx
        return None

    def reset_turn(self) -> None:
        self._user_msg_id = ""
        self._assistant_msg_id = ""
        self._user_text = ""
        self._assistant_text = ""
        self._user_finalized = False
        self._turn_started = 0.0

    def update_user_transcript(self, piece: str, finalize: bool = False) -> str:
        if piece:
            # Guard against cumulative vs delta transcripts on session resume
            stripped_piece = piece.strip()
            stripped_prev = self._user_text.strip()
            if stripped_prev and stripped_piece == stripped_prev:
                pass
            elif len(stripped_prev) >= 6 and stripped_piece.startswith(stripped_prev):
                self._user_text = piece
            elif self._user_text and not self._user_text.endswith(" ") and not piece.startswith((" ", ".", ",", "?", "!", "'")):
                self._user_text += " " + piece
            else:
                self._user_text += piece

        cleaned = self._user_text.strip()
        if not cleaned:
            return ""
        if self._user_finalized and not piece:
            return cleaned
        if finalize:
            self._user_finalized = True

        st = qa_core.load_state(self.state_path)
        msgs = list(st.get("messages") or [])
        if not self._user_msg_id:
            self._user_msg_id = f"live-u-{uuid.uuid4().hex[:12]}"

        existing_idx = self._find_by_id(msgs, self._user_msg_id)
        if existing_idx is None:
            msg_obj = {
                "id": self._user_msg_id,
                "role": "user",
                "text": cleaned,
                "fromVoice": True,
                "liveVoice": True,
                "modelLabel": "",
                "switchedNotice": "",
                "error": False,
                "duration": 0,
                "streaming": not finalize,
            }
            ast_idx = self._find_by_id(msgs, self._assistant_msg_id)
            if ast_idx is not None:
                msgs.insert(ast_idx, msg_obj)
            else:
                msgs.append(msg_obj)
        else:
            msgs[existing_idx]["text"] = cleaned
            msgs[existing_idx]["streaming"] = not finalize

        st["messages"] = msgs
        st["activeModelId"] = self.model_id
        st["activeModelLabel"] = self.model_label
        now = time.monotonic()
        if finalize or existing_idx is None or (now - self._last_disk_save) >= 0.18:
            qa_core.save_state(self.state_path, st)
            self._last_disk_save = now
            emit({"type": "state_updated"})
        return cleaned

    def update_assistant_transcript(self, piece: str, finalize: bool = False, interrupted: bool = False) -> str:
        if not self._turn_started:
            self._turn_started = time.monotonic()
        if piece:
            stripped_piece = piece.strip()
            stripped_prev = self._assistant_text.strip()
            if len(stripped_prev) >= 8 and stripped_piece.startswith(stripped_prev):
                self._assistant_text = piece
            else:
                self._assistant_text += piece
        cleaned = self._assistant_text.strip()
        if not cleaned and not finalize:
            return ""

        st = qa_core.load_state(self.state_path)
        msgs = list(st.get("messages") or [])
        u_idx = self._find_by_id(msgs, self._user_msg_id)
        if u_idx is not None:
            msgs[u_idx]["streaming"] = False
            self._user_finalized = True

        if not self._assistant_msg_id and cleaned:
            self._assistant_msg_id = f"live-a-{uuid.uuid4().hex[:12]}"

        existing_idx = self._find_by_id(msgs, self._assistant_msg_id)
        if existing_idx is None:
            if not cleaned:
                if finalize:
                    self.reset_turn()
                return ""
            msgs.append({
                "id": self._assistant_msg_id,
                "role": "assistant",
                "text": cleaned,
                "fromVoice": True,
                "liveVoice": True,
                "autoTier": "live",
                "autoTierLabel": "Translate" if "translate" in self.model_id else "Live WS",
                "modelLabel": self.model_label,
                "switchedNotice": "",
                "error": False,
                "duration": 0,
                "streaming": not finalize,
            })
        else:
            txt = cleaned
            if interrupted and txt and not txt.endswith("…"):
                txt = txt.rstrip() + "…"
            msgs[existing_idx]["text"] = txt
            msgs[existing_idx]["streaming"] = not finalize
            if finalize:
                msgs[existing_idx]["duration"] = round(max(0.1, time.monotonic() - self._turn_started), 1)

        st["messages"] = msgs
        st["activeModelId"] = self.model_id
        st["activeModelLabel"] = self.model_label
        st["running"] = False
        st["statusText"] = ""
        now = time.monotonic()
        if finalize or existing_idx is None or (now - self._last_disk_save) >= 0.16:
            qa_core.save_state(self.state_path, st)
            self._last_disk_save = now
            emit({"type": "state_updated"})
        if finalize:
            self.reset_turn()
        return cleaned

    def record_typed_user_message(self, text: str) -> None:
        self.reset_turn()
        self._user_msg_id = f"live-u-{uuid.uuid4().hex[:12]}"
        self._user_text = text
        self._user_finalized = True
        st = qa_core.load_state(self.state_path)
        msgs = list(st.get("messages") or [])
        msgs.append({
            "id": self._user_msg_id,
            "role": "user",
            "text": text,
            "fromVoice": False,
            "liveVoice": True,
            "modelLabel": "",
            "switchedNotice": "",
            "error": False,
            "duration": 0,
            "streaming": False,
        })
        st["messages"] = msgs
        st["activeModelId"] = self.model_id
        st["activeModelLabel"] = self.model_label
        qa_core.save_state(self.state_path, st)
        emit({"type": "state_updated"})


def build_live_config(
    voice_name: str,
    resume_handle: str | None,
    mode: str = "assistant",
    thinking_level: str = "medium",
    target_lang: str = "de",
    paid_tier: bool = False,
) -> types.LiveConnectConfig:
    if mode == "translate":
        lang_code = (target_lang or "de").strip().lower()
        lang_human = LANG_LABELS.get(lang_code, lang_code)
        cfg_kwargs: dict[str, Any] = {
            "response_modalities": [types.Modality.AUDIO],
            "translation_config": types.TranslationConfig(
                target_language_code=lang_code,
                echo_target_language=False,
            ),
            "system_instruction": (
                f"Translate spoken audio accurately and naturally into {lang_human}. "
                "Keep technical engineering, medical, and software terms idiomatic."
            ),
            "input_audio_transcription": types.AudioTranscriptionConfig(),
            "output_audio_transcription": types.AudioTranscriptionConfig(),
        }
        if voice_name and voice_name.lower() != "auto":
            cfg_kwargs["speech_config"] = types.SpeechConfig(
                voice_config=types.VoiceConfig(
                    prebuilt_voice_config=types.PrebuiltVoiceConfig(voice_name=voice_name)
                )
            )
        return types.LiveConnectConfig(**cfg_kwargs)

    desktop_fn = types.FunctionDeclaration(
        name="desktop_control",
        description=(
            "Execute an immediate Arch Linux Hyprland / PipeWire desktop action: "
            "switch to workspace 1-10 or empty/next/previous workspace, open or focus apps "
            "(Brave browser, Dolphin file explorer, Kitty terminal, Antigravity), "
            "move windows between workspaces, close/fullscreen/float active window, or mute/unmute/adjust audio volume."
        ),
        behavior="NON_BLOCKING",
        parameters={
            "type": "OBJECT",
            "properties": {
                "command": {
                    "type": "STRING",
                    "description": "Natural command such as 'go to workspace 3 and open Brave' or 'mute audio'.",
                }
            },
            "required": ["command"],
        },
    )
    status_fn = types.FunctionDeclaration(
        name="get_pc_status",
        description="Read live Linux PC health metrics: CPU load, RAM, disk space, NVIDIA GPU temperature/VRAM, focused window, or failed systemd services.",
        behavior="NON_BLOCKING",
        parameters={
            "type": "OBJECT",
            "properties": {
                "topic": {
                    "type": "STRING",
                    "description": "One of: 'all', 'cpu', 'ram', 'disk', 'gpu', 'services', 'window'.",
                }
            },
            "required": ["topic"],
        },
    )
    screen_fn = types.FunctionDeclaration(
        name="inspect_screen",
        description="Capture and inspect what is currently displayed on the user's Hyprland screen/monitor.",
        behavior="NON_BLOCKING",
        parameters={
            "type": "OBJECT",
            "properties": {
                "question": {
                    "type": "STRING",
                    "description": "What to read, analyze, or explain on the screen.",
                }
            },
            "required": ["question"],
        },
    )
    session_cfg_fn = types.FunctionDeclaration(
        name="configure_live_session",
        description=(
            "Instantly configure or end this Live Voice session without spawning any external agent: "
            "change spoken voice persona (female voices: Aoede, Kore, Leda, Zephyr; male voices: Puck, Fenrir, Charon, Orus), "
            "switch mode between 'assistant' and real-time speech 'translate' (de, it, en, es, fr), "
            "toggle live 'screen_share' vision, or set 'end_session'=true when the user says 'end call', 'stop live', or 'hang up'."
        ),
        behavior="NON_BLOCKING",
        parameters={
            "type": "OBJECT",
            "properties": {
                "voice": {
                    "type": "STRING",
                    "description": "Optional voice name: Aoede, Kore, Leda, Zephyr, Puck, Fenrir, Charon, or Orus.",
                },
                "mode": {
                    "type": "STRING",
                    "description": "Optional session mode: 'assistant' or 'translate'.",
                },
                "target_lang": {
                    "type": "STRING",
                    "description": "Optional target language code for translate mode: 'de', 'it', 'en', 'es', or 'fr'.",
                },
                "screen_share": {
                    "type": "BOOLEAN",
                    "description": "Optional boolean to enable or disable live screen vision.",
                },
                "thinking": {
                    "type": "STRING",
                    "description": "Optional reasoning depth for gemini-4-live: 'minimal', 'low', 'medium', or 'high' (use 'high' when asked for a smarter/deeper model).",
                },
                "end_session": {
                    "type": "BOOLEAN",
                    "description": "Optional boolean: set true to end/hang up the live voice call and return to wake-word standby.",
                },
            },
        },
    )
    jev_fn = types.FunctionDeclaration(
        name="jev_system_one",
        description=(
            "Call TypeSafe Jev (System-1 classification/routing/scoring model, ~150ms). "
            "Use whenever the user says 'use Jev' (or 'Jef'/'Jeff') or wants fast calibrated "
            "task triage, a yes/no check, multi-option routing, or ordered rubric scoring."
        ),
        behavior="NON_BLOCKING",
        parameters={
            "type": "OBJECT",
            "properties": {
                "mode": {
                    "type": "STRING",
                    "description": "One of: 'triage', 'check', 'route', 'score', 'status'.",
                },
                "state": {
                    "type": "STRING",
                    "description": "The prompt, text, or situation to evaluate.",
                },
                "statement": {
                    "type": "STRING",
                    "description": "For mode='check': the yes/no statement to evaluate against state.",
                },
                "instructions": {
                    "type": "STRING",
                    "description": "For mode='route' or 'score': the routing or scoring question.",
                },
                "options_json": {
                    "type": "STRING",
                    "description": "For mode='route': JSON object mapping option keys to descriptions, e.g. '{\"a\":\"desc\",\"b\":\"desc\"}'.",
                },
                "levels_json": {
                    "type": "STRING",
                    "description": "For mode='score': JSON array of ordered levels, e.g. '[\"low\",\"medium\",\"high\"]'.",
                },
            },
            "required": ["mode", "state"],
        },
    )
    open_url_fn = types.FunctionDeclaration(
        name="open_url",
        description=(
            "Open any website or URL (e.g. 'https://instagram.com', 'https://youtube.com', 'https://github.com') "
            "in the user's browser (Brave). Opens a new Brave window on the active workspace when none is open "
            "there so it doesn't hijack another monitor."
        ),
        behavior="NON_BLOCKING",
        parameters={
            "type": "OBJECT",
            "properties": {
                "url": {
                    "type": "STRING",
                    "description": "Full URL or domain name to open.",
                },
                "workspace": {
                    "type": "STRING",
                    "description": "Optional workspace number (e.g. '2') to switch to before opening.",
                },
                "new_window": {
                    "type": "BOOLEAN",
                    "description": "Optional boolean to force opening in a new Brave window.",
                },
            },
            "required": ["url"],
        },
    )
    browser_nav_fn = types.FunctionDeclaration(
        name="browser_navigate",
        description=(
            "Scroll and navigate inside the Brave web browser on Wayland/Hyprland. Automatically releases "
            "Quickshell sidebar input grabs, focuses the intended Brave window, moves the pointer into the "
            "unobstructed viewport, and sends wheel scroll events or browser shortcuts."
        ),
        behavior="NON_BLOCKING",
        parameters={
            "type": "OBJECT",
            "properties": {
                "action": {
                    "type": "STRING",
                    "description": (
                        "One of: 'scroll_down', 'scroll_up', 'page_down', 'page_up', 'scroll_bottom', "
                        "'scroll_top', 'scroll_left', 'scroll_right', 'back', 'forward', 'reload', "
                        "'next_tab', 'prev_tab', 'switch_tab', 'new_tab', 'close_tab', 'reopen_tab', 'zoom_in', "
                        "'zoom_out', 'zoom_reset', 'focus_address_bar', 'tab_1'..'tab_9', or 'last_tab'."
                    ),
                },
                "amount": {
                    "type": "STRING",
                    "description": "Optional scroll amount: 'small', 'normal' (default), or 'large'.",
                },
                "steps": {
                    "type": "INTEGER",
                    "description": "Optional repeat multiplier 1..8 (default 1). Use 2-3 to scroll further.",
                },
                "window_hint": {
                    "type": "STRING",
                    "description": "Optional Brave window/tab title or workspace hint (e.g. 'instagram', 'youtube', '2').",
                },
                "tab_query": {
                    "type": "STRING",
                    "description": "For action='switch_tab': title, person, site, or keyword of the already-open Brave tab to focus (e.g. 'Lorena Rae', 'YouTube', 'GitHub').",
                },
            },
            "required": ["action"],
        },
    )
    shell_fn = types.FunctionDeclaration(
        name="run_shell_command",
        description=(
            "Run a direct shell command on the user's Arch Linux PC (e.g. check files, git status, "
            "systemctl, hyprctl, agy plugin/mcp commands, quick package queries, or scripts)."
        ),
        behavior="NON_BLOCKING",
        parameters={
            "type": "OBJECT",
            "properties": {
                "command": {
                    "type": "STRING",
                    "description": "The bash command to execute.",
                },
                "timeout_s": {
                    "type": "INTEGER",
                    "description": "Optional timeout in seconds (default 30, max 120).",
                },
            },
            "required": ["command"],
        },
    )
    agent_fn = types.FunctionDeclaration(
        name="delegate_pc_task",
        description=(
            "Delegate any multi-step coding, installation, skill/plugin setup, or system modification task "
            "to the full Antigravity coding agent (`agy --dangerously-skip-permissions`) with full disk, shell, "
            "and MCP access. Use this to install packages/skills, edit Quickshell or Hyprland configs, modify "
            "this voice agent itself, or fix system issues."
        ),
        behavior="NON_BLOCKING",
        parameters={
            "type": "OBJECT",
            "properties": {
                "task": {
                    "type": "STRING",
                    "description": "Detailed task description for the Antigravity coding/system agent.",
                }
            },
            "required": ["task"],
        },
    )

    resumption = types.SessionResumptionConfig(handle=resume_handle) if resume_handle else types.SessionResumptionConfig()
    lvl = (thinking_level or "medium").strip().lower()
    if lvl not in ("minimal", "low", "medium", "high"):
        lvl = "medium"

    browser_page_fn = types.FunctionDeclaration(
        name="browser_page",
        description=(
            "Full DOM & multi-tab control over Brave browser: list all open tabs/URLs, wait for async SPA/page load, "
            "read webpage text & profile content, list links on the page, autonomously crawl/scroll an ENTIRE "
            "profile/feed/infinite-scroll page and rank all items by views/likes/price (never stopping at viewport 1), "
            "open 1 or multiple page links or URLs in new tabs, close specific tabs by name/ID, click any button/link/post "
            "(or open it in a new tab), type into search boxes/forms and submit, control video/audio playback, search "
            "browser history, or run JS."
        ),
        behavior="NON_BLOCKING",
        parameters={
            "type": "OBJECT",
            "properties": {
                "action": {
                    "type": "STRING",
                    "description": (
                        "One of: 'list_tabs', 'wait_for_load', 'read_page', 'get_links', 'crawl_page', "
                        "'open_links_in_tabs', 'open_tabs', 'close_tabs', 'reopen_tab', 'switch_tab', "
                        "'detach_tab', 'click', 'type', 'scroll', 'media', 'search_web', 'search_history', 'eval_js'."
                    ),
                },
                "query": {
                    "type": "STRING",
                    "description": "Link/element/tab/search query or CSS selector.",
                },
                "text": {
                    "type": "STRING",
                    "description": "Text to type (for 'type'), search query (for 'search_web'), or JS expression (for 'eval_js').",
                },
                "urls": {
                    "type": "ARRAY",
                    "items": {"type": "STRING"},
                    "description": "One or more URLs to open in new tabs ('open_tabs' / 'open_links_in_tabs').",
                },
                "refs": {
                    "type": "ARRAY",
                    "items": {"type": "INTEGER"},
                    "description": "One or more element [ref] IDs from read_page / get_links (e.g. [3, 5, 8, 11, 14]).",
                },
                "tab_id": {
                    "type": "INTEGER",
                    "description": "Optional specific tab ID from list_tabs.",
                },
                "count": {
                    "type": "INTEGER",
                    "description": "Number of matching links or top ranked items to return/open in new tabs (e.g. 3 or 5).",
                },
                "new_tab": {
                    "type": "BOOLEAN",
                    "description": "For 'click': open the clicked link in a new tab.",
                },
                "focus_new": {
                    "type": "BOOLEAN",
                    "description": "Whether to switch focus to newly opened tab(s) (default true for 1 tab, false for multiple tabs).",
                },
                "submit": {
                    "type": "BOOLEAN",
                    "description": "Press Enter / submit after 'type'.",
                },
                "all_matches": {
                    "type": "BOOLEAN",
                    "description": "For 'close_tabs': close all tabs matching query.",
                },
                "only_profiles": {
                    "type": "BOOLEAN",
                    "description": "For 'get_links' / 'open_links_in_tabs': restrict to social/profile links.",
                },
                "sort_by": {
                    "type": "STRING",
                    "description": "For 'crawl_page': 'metric_desc' (most views/likes/highest value, default), 'metric_asc' (least views/lowest price), or 'order' (chronological/page order).",
                },
                "open_top": {
                    "type": "BOOLEAN",
                    "description": "For 'crawl_page': set true to automatically open the top 'count' ranked items in new tabs after scanning the entire page.",
                },
                "url_pattern": {
                    "type": "STRING",
                    "description": "Optional URL substring/regex filter for 'crawl_page' (e.g. '/reel/', '/watch', '/shorts/').",
                },
            },
            "required": ["action"],
        },
    )
    live_tools: list[types.Tool] = [
        types.Tool(function_declarations=[desktop_fn, open_url_fn, browser_nav_fn, browser_page_fn, status_fn, screen_fn, session_cfg_fn, jev_fn, shell_fn, agent_fn])
    ]
    if paid_tier:
        live_tools.append(types.Tool(google_search=types.GoogleSearch()))

    live_kwargs: dict[str, Any] = {
        "response_modalities": [types.Modality.AUDIO],
        "speech_config": types.SpeechConfig(
            voice_config=types.VoiceConfig(
                prebuilt_voice_config=types.PrebuiltVoiceConfig(voice_name=voice_name or "Aoede")
            )
        ),
        "input_audio_transcription": types.AudioTranscriptionConfig(),
        "output_audio_transcription": types.AudioTranscriptionConfig(),
        "session_resumption": resumption,
        "context_window_compression": types.ContextWindowCompressionConfig(
            sliding_window=types.SlidingWindow()
        ),
        "system_instruction": SYSTEM_PROMPT,
        "tools": live_tools,
    }
    if lvl in ("low", "medium", "high"):
        live_kwargs["thinking_config"] = types.ThinkingConfig(thinking_level=lvl.upper())
    return types.LiveConnectConfig(**live_kwargs)


async def run_live_daemon(
    voice_name: str,
    state_path: Path,
    mode: str = "assistant",
    thinking_level: str = "medium",
    target_lang: str = "de",
    initial_screen_share: bool = False,
    daemon_socket: Path | None = None,
) -> int:
    api_key = qa_auth.resolve_gemini_api_key()
    if not api_key:
        emit({
            "type": "live_error",
            "code": "no_api_key",
            "fatal": True,
            "message": "No Gemini API key found in keyring or GEMINI_API_KEY.",
        })
        return 3

    is_translate = (mode or "assistant").strip().lower() == "translate"
    active_model_id = LIVE_TRANSLATE_MODEL_ID if is_translate else LIVE_MODEL_ID
    active_model_label = (
        f"{LIVE_TRANSLATE_MODEL_LABEL} ({(target_lang or 'de').upper()})"
        if is_translate
        else LIVE_MODEL_LABEL
    )

    client = genai.Client(api_key=api_key, http_options={"api_version": "v1beta"})
    player = PacatOutputPlayer()
    writer = StateTranscriptWriter(state_path, model_id=active_model_id, model_label=active_model_label)

    stop_event = asyncio.Event()
    reconnect_event = asyncio.Event()
    unmute_event = asyncio.Event()
    unmute_event.set()
    cmd_queue: asyncio.Queue[dict[str, Any]] = asyncio.Queue()

    global _DAEMON_STDOUT_MUTED
    muted = False
    muted_since = 0.0
    screen_share = bool(initial_screen_share) and not is_translate
    last_screen_frame_at = 0.0
    resume_handle: str | None = None
    ffmpeg_proc: subprocess.Popen[bytes] | None = None
    speaking_emitted = False
    ws_connected = False
    daemon_started_at = time.monotonic()
    unix_server = None

    loop = asyncio.get_running_loop()

    def _on_sig() -> None:
        stop_event.set()
        unmute_event.set()
        reconnect_event.set()

    for sig in (signal.SIGTERM, signal.SIGINT):
        with contextlib.suppress(NotImplementedError):
            loop.add_signal_handler(sig, _on_sig)

    if daemon_socket is not None:
        _DAEMON_STDOUT_MUTED = True
        with contextlib.suppress(OSError):
            if daemon_socket.exists():
                daemon_socket.unlink()

        async def _handle_unix_client(reader: asyncio.StreamReader, writer: asyncio.StreamWriter) -> None:
            _SOCKET_CLIENTS.add(writer)
            snap = {
                "type": "daemon_snapshot",
                "connected": ws_connected,
                "connecting": not ws_connected,
                "muted": muted,
                "speaking": speaking_emitted,
                "listening": ws_connected and not muted and not speaking_emitted,
                "screen_share": screen_share,
                "voice": voice_name,
                "mode": "translate" if is_translate else "assistant",
                "target_lang": target_lang,
                "label": active_model_label,
                "uptime_s": int(max(0.0, time.monotonic() - daemon_started_at)),
                "delegated_agents": get_delegated_agents_snapshot(),
            }
            try:
                writer.write((json.dumps(snap, ensure_ascii=False) + "\n").encode("utf-8"))
                await writer.drain()
                while not stop_event.is_set():
                    raw = await reader.readline()
                    if not raw:
                        break
                    txt = raw.decode("utf-8", errors="replace").strip()
                    if not txt:
                        continue
                    with contextlib.suppress(json.JSONDecodeError):
                        obj = json.loads(txt)
                        if isinstance(obj, dict):
                            cmd_queue.put_nowait(obj)
            except Exception:
                pass
            finally:
                _SOCKET_CLIENTS.discard(writer)
                with contextlib.suppress(Exception):
                    writer.close()

        unix_server = await asyncio.start_unix_server(_handle_unix_client, path=str(daemon_socket))
        with contextlib.suppress(OSError):
            os.chmod(daemon_socket, 0o600)
    else:
        def _stdin_thread() -> None:
            try:
                while not stop_event.is_set():
                    line = sys.stdin.readline()
                    if line == "":
                        loop.call_soon_threadsafe(_on_sig)
                        break
                    txt = line.strip()
                    if not txt:
                        continue
                    with contextlib.suppress(json.JSONDecodeError):
                        obj = json.loads(txt)
                        if isinstance(obj, dict):
                            loop.call_soon_threadsafe(cmd_queue.put_nowait, obj)
            except Exception:
                loop.call_soon_threadsafe(_on_sig)

        threading.Thread(target=_stdin_thread, name="gemini-live-stdin", daemon=True).start()

    def _stop_mic() -> None:
        nonlocal ffmpeg_proc
        if ffmpeg_proc is not None:
            qa_voice.stop_ffmpeg(ffmpeg_proc)
            ffmpeg_proc = None

    def _start_mic() -> subprocess.Popen[bytes] | None:
        nonlocal ffmpeg_proc
        if ffmpeg_proc is not None and ffmpeg_proc.poll() is None:
            return ffmpeg_proc
        src = qa_voice.resolve_mic_source(allow_bluetooth=True)
        if not src:
            return None
        ffmpeg_proc = qa_voice.start_ffmpeg(src)
        return ffmpeg_proc

    async def _execute_tool_call(session: Any, call: Any) -> None:
        fname = str(getattr(call, "name", "") or "")
        cid = getattr(call, "id", None)
        fargs = dict(getattr(call, "args", None) or {})
        emit({"type": "tool_active", "name": fname, "args": fargs})
        try:
            if fname == "desktop_control":
                cmd_text = str(fargs.get("command") or "")
                res = await loop.run_in_executor(None, lambda: qa_desktop.try_dispatch(cmd_text, allow_jev_network=True))
                if not res.get("handled"):
                    res = {"handled": False, "note": "Command was not a direct window/workspace/audio action."}
            elif fname == "get_pc_status":
                topic = str(fargs.get("topic") or "all")
                res = await loop.run_in_executor(None, _query_pc_status_sync, topic)
            elif fname == "inspect_screen":
                q = str(fargs.get("question") or "Describe what is currently visible on the screen.")
                res = await loop.run_in_executor(None, _inspect_screen_sync, q, api_key)
            elif fname == "configure_live_session":
                nonlocal screen_share
                applied: dict[str, Any] = {}
                req_voice = str(fargs.get("voice") or "").strip().title()
                if req_voice in VALID_LIVE_VOICES:
                    applied["voice"] = req_voice
                req_mode = str(fargs.get("mode") or "").strip().lower()
                if req_mode in ("assistant", "translate"):
                    applied["mode"] = req_mode
                req_lang = str(fargs.get("target_lang") or "").strip().lower()
                if req_lang in LANG_LABELS:
                    applied["target_lang"] = req_lang
                req_thinking = str(fargs.get("thinking") or "").strip().lower()
                if req_thinking in ("minimal", "low", "medium", "high"):
                    applied["thinking"] = req_thinking
                if "screen_share" in fargs and fargs.get("screen_share") is not None:
                    screen_share = bool(fargs.get("screen_share")) and not is_translate
                    applied["screen_share"] = screen_share
                if fargs.get("end_session") is True:
                    applied["end_session"] = True
                if applied:
                    emit({"type": "live_config_change", **applied})
                res = {"ok": True, "applied": applied, "available_voices": sorted(VALID_LIVE_VOICES)}
            elif fname == "open_url":
                res = await loop.run_in_executor(
                    None,
                    _open_url_sync,
                    str(fargs.get("url") or ""),
                    str(fargs.get("workspace") or ""),
                    bool(fargs.get("new_window", False)),
                )
            elif fname == "browser_page":
                res = await loop.run_in_executor(
                    None,
                    lambda: qa_brave.run_browser_page_action(
                        action=str(fargs.get("action") or ""),
                        query=str(fargs.get("query") or ""),
                        text=str(fargs.get("text") or ""),
                        urls=list(fargs.get("urls") or []) if fargs.get("urls") else None,
                        refs=list(fargs.get("refs") or []) if fargs.get("refs") else None,
                        tab_id=int(fargs["tab_id"]) if fargs.get("tab_id") is not None else None,
                        count=int(fargs.get("count") or 1),
                        new_tab=bool(fargs.get("new_tab", False)),
                        focus_new=bool(fargs["focus_new"]) if fargs.get("focus_new") is not None else None,
                        submit=bool(fargs.get("submit", False)),
                        all_matches=bool(fargs.get("all_matches", False)),
                        only_profiles=bool(fargs.get("only_profiles", False)),
                        sort_by=str(fargs.get("sort_by") or "metric_desc"),
                        open_top=bool(fargs.get("open_top", False)),
                        url_pattern=str(fargs.get("url_pattern") or ""),
                    ),
                )
            elif fname == "browser_navigate":
                res = await loop.run_in_executor(
                    None,
                    qa_desktop.execute_browser_action,
                    str(fargs.get("action") or ""),
                    str(fargs.get("amount") or "normal"),
                    int(fargs.get("steps") or 1),
                    str(fargs.get("window_hint") or ""),
                    str(fargs.get("tab_query") or ""),
                )
            elif fname == "run_shell_command":
                res = await loop.run_in_executor(
                    None,
                    _run_shell_command_sync,
                    str(fargs.get("command") or ""),
                    int(fargs.get("timeout_s") or 30),
                )
            elif fname == "jev_system_one":
                res = await loop.run_in_executor(
                    None,
                    _run_jev_sync,
                    str(fargs.get("mode") or "triage"),
                    str(fargs.get("state") or ""),
                    str(fargs.get("statement") or ""),
                    str(fargs.get("instructions") or ""),
                    str(fargs.get("options_json") or ""),
                    str(fargs.get("levels_json") or ""),
                )
            elif fname == "delegate_pc_task":
                task_str = str(fargs.get("task") or "")
                res = await loop.run_in_executor(None, _delegate_pc_task_sync, task_str)
            else:
                res = {"error": f"Unknown function {fname}"}
        except Exception as exc:
            res = {"error": str(exc)}

        emit({"type": "tool_done", "name": fname})
        fresp = types.FunctionResponse(id=cid, name=fname, response={"result": res})
        with contextlib.suppress(Exception):
            await session.send_tool_response(function_responses=[fresp])

    emit({"type": "connecting", "model": active_model_id, "label": active_model_label})
    reconnect_delay = 1.5

    try:
        while not stop_event.is_set():
            if muted:
                # While muted and parked, wait cleanly until unmuted or stopped (zero idle WebSocket timeout).
                await unmute_event.wait()
                if stop_event.is_set():
                    break

            reconnect_event.clear()
            is_paid = qa_auth.get_cached_gemini_api_tier() == "paid"
            cfg = build_live_config(
                voice_name,
                resume_handle,
                mode="translate" if is_translate else "assistant",
                thinking_level=thinking_level,
                target_lang=target_lang,
                paid_tier=is_paid,
            )
            connected_at = 0.0

            try:
                if not muted:
                    # Pre-open mic pipe BEFORE WebSocket TLS handshake so words spoken immediately after
                    # "Hey Agent" buffer cleanly in the pipe and stream with zero lost syllables!
                    _start_mic()
                async with client.aio.live.connect(model=active_model_id, config=cfg) as session:
                    connected_at = time.monotonic()
                    ws_connected = True
                    emit({
                        "type": "ready",
                        "engine": active_model_id,
                        "model": active_model_id,
                        "label": active_model_label,
                        "resumed": bool(resume_handle),
                    })
                    if not muted:
                        _start_mic()
                        emit({"type": "listening", "source": "live"})

                    async def mic_sender() -> None:
                        nonlocal muted_since
                        while not stop_event.is_set() and not reconnect_event.is_set():
                            if muted:
                                _stop_mic()
                                if muted_since > 0 and (time.monotonic() - muted_since) >= MUTE_IDLE_PARK_S:
                                    # Park idle WS before 120s Gemini Live inactivity limit (WS 1008).
                                    reconnect_event.set()
                                    return
                                await asyncio.sleep(0.1)
                                continue

                            proc = _start_mic()
                            if proc is None or proc.stdout is None:
                                await asyncio.sleep(0.25)
                                continue

                            chunk = await loop.run_in_executor(None, proc.stdout.read, INPUT_CHUNK_BYTES)
                            if not chunk:
                                _stop_mic()
                                await asyncio.sleep(0.2)
                                continue

                            rms = pcm16_rms(chunk)
                            if not player.is_playing:
                                emit({"type": "level", "rms": round(min(1.0, rms * 14.0), 3)})
                            await session.send_realtime_input(
                                audio=types.Blob(data=chunk, mime_type=f"audio/pcm;rate={INPUT_RATE}")
                            )
                            nonlocal last_screen_frame_at
                            if screen_share and not is_translate and rms >= 0.008 and (time.monotonic() - last_screen_frame_at) >= 4.0:
                                last_screen_frame_at = time.monotonic()
                                jpg = await loop.run_in_executor(None, capture_active_screen_jpeg, 1152)
                                if jpg:
                                    with contextlib.suppress(Exception):
                                        await session.send_realtime_input(
                                            video=types.Blob(data=jpg, mime_type="image/jpeg")
                                        )

                    async def command_handler() -> None:
                        nonlocal muted, muted_since, speaking_emitted, screen_share, last_screen_frame_at
                        while not stop_event.is_set() and not reconnect_event.is_set():
                            try:
                                cmd_obj = await asyncio.wait_for(cmd_queue.get(), timeout=0.15)
                            except asyncio.TimeoutError:
                                if speaking_emitted and not player.is_playing:
                                    speaking_emitted = False
                                    emit({"type": "speaking", "active": False})
                                    if not muted:
                                        emit({"type": "listening", "source": "live"})
                                continue

                            cmd = str(cmd_obj.get("cmd") or "").strip().lower()
                            if cmd == "stop":
                                stop_event.set()
                                return
                            elif cmd in ("set_mute", "set_live_mute"):
                                next_mute = bool(cmd_obj.get("muted", False))
                                if next_mute != muted:
                                    muted = next_mute
                                    if muted:
                                        muted_since = time.monotonic()
                                        unmute_event.clear()
                                        _stop_mic()
                                        with contextlib.suppress(Exception):
                                            await session.send_realtime_input(audio_stream_end=True)
                                        emit({"type": "listening_stopped", "reason": "muted"})
                                    else:
                                        muted_since = 0.0
                                        unmute_event.set()
                                        _start_mic()
                                        emit({"type": "listening", "source": "live"})
                            elif cmd in ("interrupt", "barge_in"):
                                player.flush()
                                if speaking_emitted:
                                    speaking_emitted = False
                                    emit({"type": "speaking", "active": False})
                                writer.update_assistant_transcript("", finalize=True, interrupted=True)
                                if not muted:
                                    emit({"type": "listening", "source": "live"})
                            elif cmd in ("finish", "flush_turn"):
                                with contextlib.suppress(Exception):
                                    await session.send_realtime_input(audio_stream_end=True)
                            elif cmd == "send_text":
                                text = str(cmd_obj.get("text") or "").strip()
                                if text and not is_translate:
                                    player.flush()
                                    writer.record_typed_user_message(text)
                                    emit({"type": "transcript", "text": text, "source": "text"})
                                    await session.send_realtime_input(text=text)
                            elif cmd == "set_screen_share":
                                screen_share = bool(cmd_obj.get("enabled", False)) and not is_translate
                                if screen_share:
                                    jpg = await loop.run_in_executor(None, capture_active_screen_jpeg, 1152)
                                    if jpg:
                                        last_screen_frame_at = time.monotonic()
                                        with contextlib.suppress(Exception):
                                            await session.send_realtime_input(
                                                video=types.Blob(data=jpg, mime_type="image/jpeg")
                                            )
                            elif cmd == "new_chat":
                                player.flush()
                                writer.reset_turn()

                    async def server_receiver() -> None:
                        nonlocal resume_handle, speaking_emitted
                        while not stop_event.is_set() and not reconnect_event.is_set():
                            async for msg in session.receive():
                                if stop_event.is_set():
                                    return

                                sru = getattr(msg, "session_resumption_update", None)
                                if sru and getattr(sru, "new_handle", None):
                                    resume_handle = sru.new_handle

                                if getattr(msg, "go_away", None):
                                    reconnect_event.set()
                                    return

                                if getattr(msg, "tool_call", None):
                                    for fcall in (msg.tool_call.function_calls or []):
                                        asyncio.create_task(_execute_tool_call(session, fcall))

                                sc = getattr(msg, "server_content", None)
                                if not sc:
                                    continue

                                if getattr(sc, "interrupted", False):
                                    player.flush()
                                    if speaking_emitted:
                                        speaking_emitted = False
                                        emit({"type": "speaking", "active": False})
                                    writer.update_assistant_transcript("", finalize=True, interrupted=True)
                                    emit({"type": "interrupted"})
                                    if not muted:
                                        emit({"type": "listening", "source": "live"})
                                    continue

                                in_tr = getattr(sc, "input_transcription", None)
                                if in_tr and getattr(in_tr, "text", None):
                                    full_user = writer.update_user_transcript(in_tr.text, finalize=False)
                                    if full_user:
                                        emit({"type": "partial", "text": full_user})
                                        emit({"type": "transcript", "text": full_user, "source": "live"})

                                if getattr(sc, "model_turn", None):
                                    # Finalize user bubble ONCE as soon as Gemini begins answering (never per audio chunk!)
                                    if writer._user_text and not writer._user_finalized:
                                        final_u = writer.update_user_transcript("", finalize=True)
                                        if final_u:
                                            emit({"type": "transcript", "text": final_u, "source": "live"})
                                    for part in (sc.model_turn.parts or []):
                                        inline = getattr(part, "inline_data", None)
                                        if inline and getattr(inline, "data", None):
                                            out_rms = player.write_pcm(inline.data)
                                            if not speaking_emitted:
                                                speaking_emitted = True
                                                emit({"type": "speaking", "active": True})
                                            emit({"type": "level", "rms": round(min(1.0, out_rms * 9.5), 3)})

                                out_tr = getattr(sc, "output_transcription", None)
                                if out_tr and getattr(out_tr, "text", None):
                                    full_ast = writer.update_assistant_transcript(out_tr.text, finalize=False)
                                    if full_ast:
                                        emit({"type": "assistant_delta", "text": full_ast})

                                status = getattr(sc, "interaction_status", None)
                                if thinking_level in ("low", "medium", "high") and not is_translate:
                                    turn_done = (status is not None and str(status).upper().endswith("IDLE")) or (
                                        status is None and bool(getattr(sc, "turn_complete", False))
                                    )
                                else:
                                    turn_done = bool(getattr(sc, "turn_complete", False)) or (
                                        status is not None and str(status).upper().endswith("IDLE")
                                    )
                                if turn_done:
                                    if writer._user_text:
                                        writer.update_user_transcript("", finalize=True)
                                    writer.update_assistant_transcript("", finalize=True)
                                    emit({"type": "turn_complete"})

                    tasks = [
                        asyncio.create_task(mic_sender(), name="mic"),
                        asyncio.create_task(command_handler(), name="cmd"),
                        asyncio.create_task(server_receiver(), name="recv"),
                    ]
                    done, pending = await asyncio.wait(tasks, return_when=asyncio.FIRST_COMPLETED)
                    for p in pending:
                        p.cancel()
                    for p in pending:
                        with contextlib.suppress(asyncio.CancelledError, Exception):
                            await p
                    for d in done:
                        exc = d.exception()
                        if exc and not stop_event.is_set() and not reconnect_event.is_set():
                            raise exc

            except Exception as exc:
                ws_connected = False
                if stop_event.is_set():
                    break
                if connected_at > 0 and (time.monotonic() - connected_at) >= 12.0:
                    reconnect_delay = 1.5
                err_str = str(exc)
                low_err = err_str.lower()
                is_quota = any(k in low_err for k in ("429", "quota", "resource_exhausted", "rate limit", "too many requests"))
                if is_quota:
                    reconnect_delay = max(12.0, min(30.0, reconnect_delay * 2.0))
                emit({
                    "type": "live_error",
                    "code": "rate_limited" if is_quota else "ws_reconnect",
                    "fatal": False,
                    "message": (
                        f"Gemini API rate limit — retrying in {int(reconnect_delay)}s…"
                        if is_quota
                        else f"Gemini Live reconnecting in {reconnect_delay:.0f}s…"
                    ),
                })
                await asyncio.sleep(reconnect_delay)
                if not is_quota:
                    reconnect_delay = min(20.0, reconnect_delay * 1.8)
    finally:
        ws_connected = False
        _stop_mic()
        player.close()
        emit({"type": "closed"})
        if unix_server is not None:
            unix_server.close()
            with contextlib.suppress(Exception):
                await unix_server.wait_closed()
        if daemon_socket is not None:
            with contextlib.suppress(OSError):
                if daemon_socket.exists():
                    daemon_socket.unlink()

    return 0


def _try_connect_socket(sock_path: Path, timeout_s: float = 0.5) -> socket.socket | None:
    if not sock_path.exists():
        return None
    s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    s.settimeout(timeout_s)
    try:
        s.connect(str(sock_path))
        s.settimeout(None)
        return s
    except OSError:
        s.close()
        return None


def _stop_detached_daemon(sock_path: Path) -> None:
    s = _try_connect_socket(sock_path, timeout_s=0.4)
    if s is not None:
        with contextlib.suppress(OSError):
            s.sendall(b'{"cmd":"stop"}\n')
        s.close()
        deadline = time.monotonic() + 2.5
        while time.monotonic() < deadline and _try_connect_socket(sock_path, timeout_s=0.15) is not None:
            time.sleep(0.1)
    if shutil.which("systemctl"):
        with contextlib.suppress(Exception):
            subprocess.run(
                ["systemctl", "--user", "stop", "quickshell-gemini-live.service"],
                capture_output=True,
                timeout=4.0,
                check=False,
            )
    with contextlib.suppress(OSError):
        if sock_path.exists() and _try_connect_socket(sock_path, timeout_s=0.15) is None:
            sock_path.unlink()


def _spawn_detached_daemon(args: argparse.Namespace, sock_path: Path) -> None:
    py_exe = sys.executable
    script = str(Path(__file__).resolve())
    inner = [
        py_exe, "-u", script,
        "--daemon-socket", str(sock_path),
        "--voice", args.voice,
        "--mode", args.mode,
        "--thinking", args.thinking,
        "--target-lang", args.target_lang,
    ]
    if args.screen_share:
        inner.append("--screen-share")
    if args.state_file:
        inner += ["--state-file", args.state_file]

    # Run inside its own systemd user unit so `systemctl --user restart quickshell.service`
    # NEVER kills the live voice conversation's cgroup.
    if shutil.which("systemd-run"):
        subprocess.run(
            ["systemctl", "--user", "reset-failed", "quickshell-gemini-live.service"],
            capture_output=True,
            timeout=1.5,
            check=False,
        )
        res = subprocess.run(
            [
                "systemd-run", "--user",
                "--unit=quickshell-gemini-live",
                "--description=Quickshell Gemini 4 Live Voice Daemon",
                "--collect",
                "--quiet",
                *inner,
            ],
            capture_output=True,
            timeout=3.0,
            check=False,
        )
        if res.returncode == 0:
            return

    subprocess.Popen(
        inner,
        stdin=subprocess.DEVNULL,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        start_new_session=True,
        close_fds=True,
    )


def _run_attach_bridge(args: argparse.Namespace, sock_path: Path) -> int:
    if args.replace_daemon:
        _stop_detached_daemon(sock_path)

    sock = _try_connect_socket(sock_path, timeout_s=0.35)
    if sock is None:
        if args.attach_only and not args.spawn_if_missing:
            return 0
        if args.spawn_if_missing:
            _spawn_detached_daemon(args, sock_path)
            deadline = time.monotonic() + 5.0
            while time.monotonic() < deadline:
                sock = _try_connect_socket(sock_path, timeout_s=0.25)
                if sock is not None:
                    break
                time.sleep(0.1)
    if sock is None:
        emit({"type": "live_error", "code": "daemon_start_failed", "message": "Could not attach to Live Voice daemon."})
        return 1

    stop_bridge = threading.Event()

    def _on_bridge_sig(_signum: int, _frame: Any) -> None:
        stop_bridge.set()
        with contextlib.suppress(OSError):
            sock.shutdown(socket.SHUT_RDWR)

    signal.signal(signal.SIGTERM, _on_bridge_sig)
    signal.signal(signal.SIGINT, _on_bridge_sig)

    def _stdin_to_sock() -> None:
        try:
            while not stop_bridge.is_set():
                line = sys.stdin.readline()
                if line == "":
                    # Quickshell closed/restarted: disconnect bridge ONLY; daemon keeps running!
                    stop_bridge.set()
                    with contextlib.suppress(OSError):
                        sock.shutdown(socket.SHUT_RDWR)
                    break
                if line.strip():
                    sock.sendall(line.encode("utf-8"))
        except Exception:
            stop_bridge.set()

    threading.Thread(target=_stdin_to_sock, name="gemini-live-bridge-in", daemon=True).start()

    try:
        reader = sock.makefile("r", encoding="utf-8", errors="replace")
        for line in reader:
            if stop_bridge.is_set():
                break
            sys.stdout.write(line)
            sys.stdout.flush()
    except Exception:
        pass
    finally:
        stop_bridge.set()
        with contextlib.suppress(OSError):
            sock.close()
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description="Gemini 4 Live WebSocket Voice Agent Daemon")
    parser.add_argument(
        "--voice",
        default=os.environ.get("QUICK_AGENT_GEMINI_VOICE", "Aoede"),
        help="Gemini 4 Live preset voice name (default: Aoede)",
    )
    parser.add_argument(
        "--mode",
        default="assistant",
        choices=["assistant", "translate"],
        help="Live session mode: 'assistant' (gemini-4-live) or 'translate' (gemini-4-live-translate)",
    )
    parser.add_argument(
        "--thinking",
        default="medium",
        help="Thinking level for gemini-4-live: minimal | low | medium | high",
    )
    parser.add_argument(
        "--target-lang",
        default="de",
        help="Target BCP-47 language code for translate mode (e.g. de, it, en, es, fr)",
    )
    parser.add_argument(
        "--screen-share",
        action="store_true",
        help="Enable live Hyprland screen-frame context streaming",
    )
    parser.add_argument("--state-file", default="", help="Override Quick Agent state.json path")
    parser.add_argument("--socket-path", default="", help="Override Unix socket path")
    parser.add_argument("--daemon-socket", default="", help="Run detached daemon listening on this Unix socket")
    parser.add_argument("--attach", action="store_true", help="Attach stdio bridge to detached live daemon")
    parser.add_argument("--attach-only", action="store_true", help="Exit 0 silently if no daemon is running")
    parser.add_argument("--spawn-if-missing", action="store_true", help="Spawn detached systemd daemon if not running")
    parser.add_argument("--replace-daemon", action="store_true", help="Stop existing daemon before spawning fresh one")
    parser.add_argument("--stop-daemon", action="store_true", help="Stop detached live daemon and exit")
    args = parser.parse_args()

    sock_path = Path(args.socket_path).expanduser() if args.socket_path else default_live_socket_path()
    if args.stop_daemon:
        _stop_detached_daemon(sock_path)
        return 0
    if args.attach:
        return _run_attach_bridge(args, sock_path)

    state_path = Path(args.state_file).expanduser() if args.state_file else qa_core.default_state_path()
    daemon_sock = Path(args.daemon_socket).expanduser() if args.daemon_socket else None
    return asyncio.run(
        run_live_daemon(
            args.voice,
            state_path,
            mode=args.mode,
            thinking_level=args.thinking,
            target_lang=args.target_lang,
            initial_screen_share=args.screen_share,
            daemon_socket=daemon_sock,
        )
    )


if __name__ == "__main__":
    raise SystemExit(main())

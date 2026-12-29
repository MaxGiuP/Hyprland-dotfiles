#!/usr/bin/env python3
"""Fast, zero-dependency live telemetry for running AI agents & active processes.

Discovers:
1. Live Antigravity (`agy` CLI & Desktop IDE) agent sessions and subagents via
   /proc/<pid>/fd presence locks + brain transcript.jsonl tails (run state,
   active tool/step, exact turn & session runtime, checklist progress %, and
   whether each agent is nearly finished).
2. Live Quickshell Gemini 4 Live / QuickAgent workers and CLI coding agents
   (Claude Code, Codex, Hermes, Gemini CLI, OpenCode, Aider) + XDG agent-desk
   cooperative registrations.
3. User process counts (total, CPU-active / running workloads, agent-spawned
   child commands) with CPU%, RSS memory, elapsed runtime, status, and
   completion-stage hints.
"""

from __future__ import annotations

from datetime import datetime, timezone
import json
import os
from pathlib import Path
import re
import select
import sys
import time
from typing import Any

# Persistent in-memory caches for --watch streaming mode (avoiding disk I/O & re-parsing).
_MEM_CPU_STATE: tuple[float, dict[str, int]] | None = None
_STATIC_PROC_CACHE: dict[tuple[int, int], tuple[list[str], str, str]] = {}
_TRANSCRIPT_RAW_CACHE: dict[str, tuple[int, int, list[dict[str, Any]], float | None]] = {}
_OTHER_UID_PIDS: set[int] = set()
_STALE_BRAIN_CACHE: dict[str, tuple[float, float | None]] = {}

CONV_ID_RE = re.compile(r"([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})", re.I)
CLI_PROVIDERS = {
    "claude": "Claude Code",
    "codex": "Codex",
    "hermes": "Hermes",
    "gemini": "Gemini CLI",
    "opencode": "OpenCode",
    "aider": "Aider",
}
FINAL_STAGE_WORDS = (
    "push",
    "commit",
    "reload",
    "restart_quickshell",
    "verify",
    "screenshot",
    "ship",
    "finish",
    "final",
    "cleanup",
    "wrap",
)
TEST_CMD_WORDS = ("pytest", "cargo test", "npm test", "vitest", "jest", "unittest", "ctest")
BUILD_CMD_WORDS = ("cargo build", "cargo check", "npm run build", "make", "ninja", "cmake", "makepkg", "tsc")
PUSH_CMD_WORDS = ("git push", "git commit", "restart_quickshell.sh")
USER_REQUEST_RE = re.compile(r"<USER_REQUEST>\s*(.*?)\s*</USER_REQUEST>", re.S | re.I)
STRIP_XML_BLOCKS_RE = re.compile(
    r"<(ADDITIONAL_METADATA|USER_SETTINGS_CHANGE|SYSTEM_MESSAGE)>.*?</\1>",
    re.S | re.I,
)


def extract_user_task_summary(raw_content: str | None) -> str:
    if not raw_content or not isinstance(raw_content, str):
        return ""
    m = USER_REQUEST_RE.search(raw_content)
    body = m.group(1) if m else STRIP_XML_BLOCKS_RE.sub(" ", raw_content)
    body = re.sub(r"\[Attached screenshot file:[^\]]*\]", " ", body)
    cleaned = " ".join(body.split()).strip()
    if len(cleaned) > 160:
        return cleaned[:159].rstrip() + "…"
    return cleaned


def is_spawned_by_live(ancestors: list[int], live_pids: set[int]) -> bool:
    if not ancestors or not live_pids:
        return False
    return any(pid in live_pids for pid in ancestors)


def parse_iso_epoch(raw: str | None) -> float | None:
    if not raw or not isinstance(raw, str):
        return None
    s = raw.strip()
    if not s:
        return None
    try:
        if s.endswith("Z"):
            s = s[:-1] + "+00:00"
        return datetime.fromisoformat(s).timestamp()
    except Exception:
        return None


def compact_model_name(raw: str | None) -> str:
    if not raw:
        return ""
    s = raw.strip()
    s = re.sub(r"^models/", "", s)
    s = re.sub(r"^gemini-4-", "", s, flags=re.I)
    s = re.sub(r"^gemini-", "Gemini ", s, flags=re.I)
    parts = [p.capitalize() for p in s.replace("_", "-").split("-") if p]
    return " ".join(parts)


def read_tail_lines(path: Path, max_bytes: int = 262144) -> list[str]:
    try:
        size = path.stat().st_size
        with path.open("rb") as fh:
            if size > max_bytes:
                fh.seek(size - max_bytes)
                chunk = fh.read()
                nl = chunk.find(b"\n")
                if nl != -1:
                    chunk = chunk[nl + 1 :]
            else:
                chunk = fh.read()
        return chunk.decode("utf-8", errors="ignore").splitlines()
    except Exception:
        return []


def find_turn_start_epoch(path: Path, tail_objs: list[dict[str, Any]], fallback_epoch: float) -> float:
    for obj in reversed(tail_objs):
        if obj.get("type") == "USER_INPUT":
            ts = parse_iso_epoch(obj.get("created_at"))
            if ts is not None:
                return ts
    # If the turn is larger than 256 KiB, scan backwards up to 2 MiB for USER_INPUT
    for line in reversed(read_tail_lines(path, max_bytes=2 * 1024 * 1024)):
        if '"USER_INPUT"' in line:
            try:
                obj = json.loads(line)
                if obj.get("type") == "USER_INPUT":
                    ts = parse_iso_epoch(obj.get("created_at"))
                    if ts is not None:
                        return ts
            except Exception:
                continue
    if tail_objs:
        ts = parse_iso_epoch(tail_objs[0].get("created_at"))
        if ts is not None:
            return ts
    return fallback_epoch


def summarize_tool_call(tc: dict[str, Any]) -> tuple[str, str]:
    """Return (short_status_kind, human_detail) for a transcript tool call."""
    name = str(tc.get("name") or tc.get("tool_name") or "").strip()
    args = tc.get("args")
    if isinstance(args, str):
        try:
            args = json.loads(args)
        except Exception:
            args = {}
    if not isinstance(args, dict):
        args = {}

    def clean_arg(key: str) -> str:
        val = str(args.get(key) or "").strip()
        if len(val) >= 2 and val[0] == val[-1] and val[0] in ('"', "'"):
            val = val[1:-1].strip()
        return val.strip('"')

    if name == "run_command":
        summary = clean_arg("toolSummary")
        raw_cmd = clean_arg("CommandLine")
        cmd = raw_cmd.splitlines()[0].strip() if raw_cmd else ""
        label = summary or (cmd[:48] + ("…" if len(cmd) > 48 else "")) or "shell command"
        return ("command", f"Running: {label}")
    if name in ("edit_file", "write_file"):
        target = Path(clean_arg("Path")).name or "file"
        verb = "Writing" if name == "write_file" else "Editing"
        return ("editing", f"{verb} {target}")
    if name == "read_file":
        target = Path(clean_arg("Path")).name or "file"
        return ("reading", f"Reading {target}")
    if name == "invoke_subagent":
        role = clean_arg("Role") or "subagent"
        return ("subagent", f"Subagent: {role}")
    if name == "search_web":
        q = clean_arg("query")
        return ("searching", f"Searching: {q[:36]}" if q else "Web search")
    if name == "update_steps":
        return ("planning", "Updating checklist")
    if name:
        clean = name.replace("mcp_", "").replace("_", " ")
        return ("tool", f"Tool: {clean[:38]}")
    return ("thinking", "Thinking…")


def analyze_brain_transcript(
    conv_id: str,
    transcript_path: Path,
    now_epoch: float,
    has_live_owner: bool,
) -> dict[str, Any] | None:
    try:
        st = transcript_path.stat()
    except Exception:
        return None
    mtime = st.st_mtime
    mtime_age = max(0.0, now_epoch - mtime)

    tr_key = str(transcript_path)
    cached_tr = _TRANSCRIPT_RAW_CACHE.get(tr_key)
    if cached_tr and cached_tr[0] == st.st_mtime_ns and cached_tr[1] == st.st_size:
        objs = cached_tr[2]
        cached_turn_start = cached_tr[3]
    else:
        lines = read_tail_lines(transcript_path, max_bytes=262144)
        if not lines:
            return None
        objs = []
        for ln in lines:
            try:
                o = json.loads(ln)
                if isinstance(o, dict):
                    objs.append(o)
            except Exception:
                continue
        if not objs:
            return None
        cached_turn_start = None
        _TRANSCRIPT_RAW_CACHE[tr_key] = (st.st_mtime_ns, st.st_size, objs, None)

    last = objs[-1]
    last_type = str(last.get("type") or "")
    last_status = str(last.get("status") or "")
    last_tcs = [tc for tc in (last.get("tool_calls") or []) if isinstance(tc, dict)]

    # Determine where the latest user turn begins within objs
    turn_start_idx = 0
    for idx in range(len(objs) - 1, -1, -1):
        if objs[idx].get("type") == "USER_INPUT":
            turn_start_idx = idx
            break
    turn_objs = objs[turn_start_idx:]
    if cached_turn_start is not None:
        turn_started_at = cached_turn_start
    else:
        turn_started_at = find_turn_start_epoch(transcript_path, objs, mtime)
        _TRANSCRIPT_RAW_CACHE[tr_key] = (st.st_mtime_ns, st.st_size, objs, turn_started_at)

    # Extract latest model & user prompt snippet
    model_label = ""
    for o in reversed(objs):
        if o.get("model"):
            model_label = compact_model_name(str(o.get("model")))
            break

    task_summary = ""
    for o in reversed(turn_objs):
        if o.get("type") == "USER_INPUT" and o.get("content"):
            task_summary = extract_user_task_summary(str(o.get("content")))
            if task_summary:
                break
    if not task_summary:
        for o in reversed(objs):
            if o.get("type") == "USER_INPUT" and o.get("content"):
                task_summary = extract_user_task_summary(str(o.get("content")))
                if task_summary:
                    break

    # Determine whether this conversation is actively working right now
    is_finished_turn = (
        last_type == "PLANNER_RESPONSE"
        and len(last_tcs) == 0
        and last_status == "DONE"
    )
    is_canceled = last_status == "CANCELED"

    # Orphaned transcripts without a live lock owner expire after 120s of silence
    if not has_live_owner and (is_finished_turn or is_canceled or mtime_age > 120.0):
        return None

    # Even with a live lock owner, if a tool/thinking step hasn't written for >20 min, treat as idle
    if not is_finished_turn and not is_canceled and mtime_age < 1200.0:
        state = "working"
    else:
        state = "waiting"

    # Parse latest update_steps checklist in this turn (or recent tail if multi-turn plan)
    latest_steps: list[dict[str, Any]] | None = None
    for o in reversed(turn_objs):
        for tc in reversed(o.get("tool_calls") or []):
            if isinstance(tc, dict) and tc.get("name") == "update_steps":
                args = tc.get("args") or {}
                if isinstance(args, str):
                    try:
                        args = json.loads(args)
                    except Exception:
                        args = {}
                raw_steps = args.get("steps") if isinstance(args, dict) else None
                if isinstance(raw_steps, str):
                    try:
                        raw_steps = json.loads(raw_steps)
                    except Exception:
                        raw_steps = None
                if isinstance(raw_steps, list) and raw_steps:
                    latest_steps = [s for s in raw_steps if isinstance(s, dict)]
                    break
        if latest_steps is not None:
            break

    tools_used_in_turn: list[str] = []
    commands_in_turn: list[str] = []
    verbose_log: list[str] = []
    kind_icons = {
        "command": "⚡",
        "editing": "✏️",
        "reading": "📖",
        "subagent": "🤖",
        "searching": "🔍",
        "planning": "📋",
    }

    def _append_verbose(entry: str) -> None:
        txt = " ".join((entry or "").split()).strip()
        if txt and (not verbose_log or verbose_log[-1] != txt):
            verbose_log.append(txt)

    for o in turn_objs:
        otype = str(o.get("type") or "")
        if otype == "PLANNER_RESPONSE":
            thought = str(o.get("thinking") or "").strip()
            if thought:
                first_line = thought.splitlines()[0].strip()
                if len(first_line) > 125:
                    first_line = first_line[:124].rstrip() + "…"
                _append_verbose(f"💭 {first_line}")
        for tc in (o.get("tool_calls") or []):
            if not isinstance(tc, dict):
                continue
            tname = str(tc.get("name") or "")
            if tname:
                tools_used_in_turn.append(tname)
            if tname == "run_command":
                targs = tc.get("args") or {}
                if isinstance(targs, dict):
                    commands_in_turn.append(
                        (str(targs.get("toolSummary") or "") + " " + str(targs.get("CommandLine") or "")).lower()
                    )
            if tname and tname != "update_steps":
                kind, detail = summarize_tool_call(tc)
                prefix = kind_icons.get(kind, "🔧")
                _append_verbose(f"{prefix} {detail}")
        if otype == "PLANNER_RESPONSE" and not (o.get("tool_calls") or []):
            final_txt = str(o.get("response") or o.get("content") or "").strip()
            if final_txt:
                first_final = final_txt.splitlines()[0].strip()
                if len(first_final) > 135:
                    first_final = first_final[:134].rstrip() + "…"
                _append_verbose(f"✓ {first_final}")

    verbose_log = verbose_log[-14:]
    clean_steps: list[dict[str, str]] = []
    if latest_steps:
        for s in latest_steps[:10]:
            st_title = str(s.get("title") or "").strip()
            if st_title:
                clean_steps.append({
                    "status": str(s.get("status") or "pending").strip(),
                    "title": st_title,
                })

    progress = 0.0
    step_text = ""
    step_title = ""
    nearly_finished = False
    stage_label = ""

    if latest_steps:
        total = len(latest_steps)
        done = sum(1 for s in latest_steps if s.get("status") in ("done", "skipped"))
        in_prog = [s for s in latest_steps if s.get("status") == "in_progress"]
        step_text = f"{done}/{total}"
        if in_prog:
            step_title = str(in_prog[0].get("title") or "").strip()
        elif done >= total and total > 0:
            step_title = str(latest_steps[-1].get("title") or "").strip()

        if state == "working":
            raw_frac = (done + 0.55 * max(1 if done < total else 0, len(in_prog))) / max(1, total)
            progress = round(min(0.96, max(0.08, raw_frac)), 2)
            nearly_finished = (
                (total >= 2 and done >= total - 1)
                or progress >= 0.75
                or any(w in step_title.lower() for w in FINAL_STAGE_WORDS)
            )
            stage_label = step_title or f"Step {min(total, done + 1)} of {total}"
        else:
            progress = 1.0 if not is_canceled else round(done / max(1, total), 2)
            stage_label = "Canceled" if is_canceled else "Completed"
    else:
        if state == "working":
            has_edits = any(t in ("edit_file", "write_file") for t in tools_used_in_turn)
            has_push = any(any(w in c for w in PUSH_CMD_WORDS) for c in commands_in_turn[-2:])
            has_tests = any(any(w in c for w in TEST_CMD_WORDS) for c in commands_in_turn[-2:])
            tcount = len(tools_used_in_turn)
            if has_push:
                progress = 0.90
                nearly_finished = True
                stage_label = "Wrapping up & pushing"
            elif has_edits and has_tests:
                progress = 0.82
                nearly_finished = True
                stage_label = "Verifying tests"
            elif has_edits:
                progress = round(min(0.74, 0.48 + 0.03 * tcount), 2)
                stage_label = "Editing & building"
            elif tcount >= 3:
                progress = round(min(0.46, 0.24 + 0.035 * tcount), 2)
                stage_label = "Analyzing workspace"
            elif tcount >= 1:
                progress = round(min(0.26, 0.14 + 0.04 * tcount), 2)
                stage_label = "Inspecting context"
            else:
                progress = 0.12
                stage_label = "Starting task"
        else:
            progress = 0.0 if is_canceled else 1.0
            stage_label = "Canceled" if is_canceled else "Idle · Ready"

    # Human activity status string
    activity_kind = "idle"
    if state == "working":
        meaningful_tcs = [tc for tc in last_tcs if tc.get("name") != "update_steps"]
        if last_type == "PLANNER_RESPONSE" and meaningful_tcs:
            activity_kind, status_detail = summarize_tool_call(meaningful_tcs[-1])
        elif last_type == "PLANNER_RESPONSE" and last_tcs:
            activity_kind = "planning"
            status_detail = f"Working: {step_title}" if step_title else "Planning steps…"
        else:
            activity_kind = "thinking"
            status_detail = f"Thinking · {step_title}" if step_title else "Thinking…"
    else:
        status_detail = "Canceled" if is_canceled else "Waiting for prompt"

    turn_elapsed = max(0, int(now_epoch - turn_started_at)) if state == "working" else 0
    last_active_age = max(0, int(mtime_age))

    return {
        "convId": conv_id,
        "shortId": conv_id[:8],
        "model": model_label,
        "state": state,
        "activityKind": activity_kind,
        "statusText": status_detail,
        "stageLabel": stage_label,
        "stepText": step_text,
        "progress": progress,
        "nearlyFinished": bool(state == "working" and nearly_finished),
        "turnStartedAt": int(turn_started_at) if state == "working" else 0,
        "turnElapsedSec": turn_elapsed,
        "lastUpdateAgeSec": last_active_age,
        "taskSummary": task_summary,
        "toolCount": len(tools_used_in_turn),
        "steps": clean_steps,
        "verboseLog": verbose_log,
    }


def load_cpu_cache(cache_path: Path) -> tuple[float, dict[str, int]]:
    try:
        data = json.loads(cache_path.read_text(encoding="utf-8"))
        return float(data.get("ts", 0.0)), {str(k): int(v) for k, v in (data.get("procs") or {}).items()}
    except Exception:
        return 0.0, {}


def save_cpu_cache(cache_path: Path, ts: float, procs: dict[str, int]) -> None:
    try:
        cache_path.parent.mkdir(parents=True, exist_ok=True)
        tmp = cache_path.with_suffix(".tmp")
        fd = os.open(str(tmp), os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            json.dump({"ts": ts, "procs": procs}, fh)
        tmp.replace(cache_path)
    except Exception:
        pass


def detect_cli_provider(exe_name: str, args: list[str]) -> str | None:
    if exe_name in CLI_PROVIDERS:
        return CLI_PROVIDERS[exe_name]
    script = args[1] if len(args) > 1 else ""
    if exe_name.startswith("python"):
        base = Path(script).name
        if script.endswith("/hermes_cli/main.py") or base == "hermes":
            return "Hermes"
        if base == "aider" or (script == "-m" and len(args) > 2 and args[2] == "aider"):
            return "Aider"
    if exe_name == "node":
        for marker, label in (
            ("/@openai/codex/", "Codex"),
            ("/@anthropic-ai/claude-code/", "Claude Code"),
            ("/@google/gemini-cli/", "Gemini CLI"),
            ("/opencode-ai/", "OpenCode"),
        ):
            if marker in script:
                return label
    return None


def classify_child_command(comm: str, cmdline: str, cpu_pct: float, parent_nearly_done: bool) -> tuple[str, str, bool] | None:
    """Return (clean_name, status_label, nearly_finished) for interesting agent child commands."""
    low = cmdline.lower()
    # Skip idle MCP servers and shell wrappers that are merely waiting on children
    if "launch_mcp.mjs" in low or "gemcad_mcp" in low or "jev --mcp" in low:
        if cpu_pct < 1.0:
            return None
    if comm in ("sh", "bash", "zsh", "fish") and ("-c" in args_tokens(cmdline) or "-lc" in args_tokens(cmdline)):
        # If it's a shell wrapper, only show if it's running a recognizable compound pipeline without a clearer leaf
        pass

    if "agent_process_telemetry.py" in low:
        return None

    nearly = parent_nearly_done
    if any(w in low for w in PUSH_CMD_WORDS):
        return ("git / deploy", "Wrapping up & pushing", True)
    if any(w in low for w in TEST_CMD_WORDS):
        # Extract test target basename if possible
        m = re.search(r"([\w.-]+_test\.py|test_[\w.-]+\.py)", cmdline)
        detail = f"Testing {m.group(1)}" if m else "Running test suite"
        return ("pytest" if "pytest" in low else comm, detail, True)
    if any(w in low for w in BUILD_CMD_WORDS):
        return (comm, "Compiling / building", parent_nearly_done)
    if "quickshell" in low or comm == "qs":
        return ("quickshell", "UI verification / IPC", parent_nearly_done)
    if "agenkit" in low:
        return ("agenkit", "Indexing codebase memory", parent_nearly_done)
    if comm.startswith("python"):
        m = re.search(r"([\w.-]+\.py)", cmdline)
        label = m.group(1) if m else "python3 script"
        return (label, "Executing script", nearly)
    if comm in ("git", "rg", "grep", "find", "curl", "ffmpeg", "node", "cargo", "rustc", "pacman"):
        return (comm, f"Running {comm}", nearly)
    return None


def args_tokens(cmdline: str) -> list[str]:
    return cmdline.split()


def collect(*, use_disk_cache: bool = True) -> dict[str, Any]:
    global _MEM_CPU_STATE
    uid = os.getuid()
    self_pid = os.getpid()
    now_mono = time.time()
    clk_tck = int(os.sysconf("SC_CLK_TCK"))
    page_size = int(os.sysconf("SC_PAGE_SIZE"))

    try:
        uptime_sec = float(Path("/proc/uptime").read_text().split()[0])
    except Exception:
        uptime_sec = 0.0

    runtime_dir = Path(os.environ.get("XDG_RUNTIME_DIR") or f"/tmp/ii-runtime-{uid}")
    cache_path = runtime_dir / "ii-agent-process-telemetry.json"
    if use_disk_cache:
        prev_ts, prev_cpu = load_cpu_cache(cache_path)
    elif _MEM_CPU_STATE is not None:
        prev_ts, prev_cpu = _MEM_CPU_STATE
    else:
        prev_ts, prev_cpu = 0.0, {}
    dt = max(0.25, now_mono - prev_ts) if prev_ts > 0 else 0.0

    procs: dict[int, dict[str, Any]] = {}
    new_cpu: dict[str, int] = {}
    seen_static_keys: set[tuple[int, int]] = set()
    live_pids: set[int] = set()

    proc_root = Path("/proc")
    for entry in os.listdir(proc_root):
        if not entry.isdigit():
            continue
        pid = int(entry)
        live_pids.add(pid)
        if pid == self_pid:
            continue
        if not use_disk_cache and pid in _OTHER_UID_PIDS:
            continue
        pdir = proc_root / entry
        try:
            if pdir.stat().st_uid != uid:
                if not use_disk_cache:
                    _OTHER_UID_PIDS.add(pid)
                continue
            stat_raw = (pdir / "stat").read_text(encoding="utf-8", errors="ignore")
            rparen = stat_raw.rfind(")")
            if rparen == -1:
                continue
            comm = stat_raw[stat_raw.find("(") + 1 : rparen]
            fields = stat_raw[rparen + 2 :].split()
            state = fields[0]
            if state in ("Z", "X"):
                continue
            ppid = int(fields[1])
            utime = int(fields[11])
            stime = int(fields[12])
            start_ticks = int(fields[19])
            rss_pages = int(fields[21]) if len(fields) > 21 else 0
        except Exception:
            continue

        total_ticks = utime + stime
        key = f"{pid}:{start_ticks}"
        new_cpu[key] = total_ticks
        cpu_pct = 0.0
        if dt > 0 and key in prev_cpu:
            delta_ticks = max(0, total_ticks - prev_cpu[key])
            cpu_pct = round((delta_ticks / clk_tck / dt) * 100.0, 1)

        elapsed_sec = max(0, int(uptime_sec - (start_ticks / clk_tck))) if uptime_sec > 0 else 0
        started_at = int(now_mono - elapsed_sec)
        mem_mb = round((rss_pages * page_size) / (1024 * 1024), 1)

        static_key = (pid, start_ticks)
        seen_static_keys.add(static_key)
        cached_static = _STATIC_PROC_CACHE.get(static_key)
        if cached_static is not None and not use_disk_cache:
            args, cmdline, exe_name = cached_static
        else:
            try:
                raw_cmd = (pdir / "cmdline").read_bytes()
                args = [a.decode("utf-8", errors="ignore") for a in raw_cmd.split(b"\0") if a]
            except Exception:
                args = []
            cmdline = " ".join(args).strip()

            try:
                exe_name = Path(os.readlink(pdir / "exe")).name
            except Exception:
                exe_name = comm
            if not use_disk_cache:
                _STATIC_PROC_CACHE[static_key] = (args, cmdline, exe_name)

        procs[pid] = {
            "pid": pid,
            "ppid": ppid,
            "comm": comm,
            "exe": exe_name,
            "args": args,
            "cmdline": cmdline,
            "state": state,
            "cpuPct": cpu_pct,
            "memMb": mem_mb,
            "startTicks": start_ticks,
            "elapsedSec": elapsed_sec,
            "startedAt": started_at,
        }

    if use_disk_cache:
        save_cpu_cache(cache_path, now_mono, new_cpu)
    else:
        _MEM_CPU_STATE = (now_mono, new_cpu)
        _OTHER_UID_PIDS.intersection_update(live_pids)
        for stale_key in list(_STATIC_PROC_CACHE.keys()):
            if stale_key not in seen_static_keys:
                del _STATIC_PROC_CACHE[stale_key]
        if len(_TRANSCRIPT_RAW_CACHE) > 64:
            for tr_k in list(_TRANSCRIPT_RAW_CACHE.keys())[:-32]:
                del _TRANSCRIPT_RAW_CACHE[tr_k]

    def ancestors_of(pid: int) -> list[int]:
        chain = [pid]
        cur = procs.get(pid, {}).get("ppid", 0)
        for _ in range(24):
            if not cur or cur in chain:
                break
            chain.append(cur)
            if cur not in procs:
                break
            cur = procs[cur]["ppid"]
        return chain

    children_map: dict[int, list[int]] = {}
    for pid, info in procs.items():
        children_map.setdefault(info["ppid"], []).append(pid)

    def descendants_of(root_pid: int) -> list[int]:
        out: list[int] = []
        stack = list(children_map.get(root_pid, []))
        seen = {root_pid}
        while stack:
            c = stack.pop()
            if c in seen:
                continue
            seen.add(c)
            out.append(c)
            stack.extend(children_map.get(c, []))
        return out

    # 1. Discover live Agents (excluding voice-call transport bridges so only real task/coding agents count)
    agents: list[dict[str, Any]] = []
    claimed_convs: set[str] = set()
    agent_root_pids: dict[int, dict[str, Any]] = {}
    live_daemon_pids: set[int] = {
        pid for pid, info in procs.items() if "quick_agent_gemini_live.py" in info["cmdline"]
    }

    home = Path.home()
    cli_brain_dir = home / ".gemini/antigravity-cli/brain"
    ide_brain_dir = home / ".gemini/antigravity/brain"

    for pid, info in sorted(procs.items()):
        exe = info["exe"]
        cmd = info["cmdline"]

        # A) Antigravity CLI (`agy`)
        if exe == "agy":
            conv_id = ""
            pdir_fd = proc_root / str(pid) / "fd"
            try:
                for fd_entry in os.listdir(pdir_fd):
                    try:
                        target = os.readlink(pdir_fd / fd_entry)
                    except Exception:
                        continue
                    if "/presence/" in target and target.endswith(".lock"):
                        m = CONV_ID_RE.search(Path(target).name)
                        if m:
                            conv_id = m.group(1)
                            break
                    elif not conv_id and "/conversations/" in target and ".db" in target:
                        m = CONV_ID_RE.search(Path(target).name)
                        if m:
                            conv_id = m.group(1)
            except Exception:
                pass

            meta = None
            if conv_id:
                claimed_convs.add(conv_id)
                tr_path = cli_brain_dir / conv_id / ".system_generated/logs/transcript.jsonl"
                if tr_path.exists():
                    meta = analyze_brain_transcript(conv_id, tr_path, now_mono, has_live_owner=True)

            ancs = ancestors_of(pid)
            from_live = is_spawned_by_live(ancs, live_daemon_pids)
            desc = descendants_of(pid)
            tree_cpu = round(info["cpuPct"] + sum(procs[d]["cpuPct"] for d in desc if d in procs), 1)
            state = meta["state"] if meta else ("working" if tree_cpu >= 0.8 else "waiting")
            started_at = meta["turnStartedAt"] if (meta and meta["turnStartedAt"] > 0) else info["startedAt"]
            elapsed = meta["turnElapsedSec"] if (meta and state == "working") else info["elapsedSec"]

            agent_obj = {
                "id": f"agy:{pid}",
                "provider": "Live System Agent" if from_live else "Antigravity CLI",
                "shortProvider": "Live Agent" if from_live else "agy",
                "icon": "engineering" if from_live else "auto_awesome",
                "pid": pid,
                "ancestors": ancs,
                "spawnedByLive": from_live,
                "convId": conv_id,
                "model": (meta["model"] if meta and meta["model"] else "Gemini"),
                "state": state,
                "statusText": meta["statusText"] if meta else ("Working" if state == "working" else "Waiting for prompt"),
                "stageLabel": meta["stageLabel"] if meta else "",
                "stepText": meta["stepText"] if meta else "",
                "progress": meta["progress"] if meta else (0.35 if state == "working" else 1.0),
                "nearlyFinished": bool(meta["nearlyFinished"]) if meta else False,
                "startedAt": started_at,
                "elapsedSec": elapsed,
                "sessionStartedAt": info["startedAt"],
                "sessionElapsedSec": info["elapsedSec"],
                "cpuPct": tree_cpu,
                "taskSummary": meta["taskSummary"] if meta else "",
                "toolCount": meta["toolCount"] if meta else 0,
                "steps": meta["steps"] if meta else [],
                "verboseLog": meta["verboseLog"] if meta else [],
            }
            agents.append(agent_obj)
            agent_root_pids[pid] = agent_obj
            continue

        # B) Skip Live Voice transport processes (`quick_agent_gemini_live.py` daemon & `--attach` bridge);
        #    Live Voice already has its own stage card, and only delegated/sidebar task workers should count as agents.
        if "quick_agent_gemini_live.py" in cmd:
            continue

        if "quick_agent.py" in cmd and "quick_agent_voice.py" not in cmd and "quick_agent_gemini_live.py" not in cmd:
            if "--list-models" not in cmd and "--gemini-key-status" not in cmd and "--state-read" not in cmd:
                ancs = ancestors_of(pid)
                from_live = is_spawned_by_live(ancs, live_daemon_pids)
                agent_obj = {
                    "id": f"quick-agent:{pid}",
                    "provider": "Live System Agent" if from_live else "Sidebar Agent",
                    "shortProvider": "Live Agent" if from_live else "Sidebar",
                    "icon": "engineering" if from_live else "smart_toy",
                    "pid": pid,
                    "ancestors": ancs,
                    "spawnedByLive": from_live,
                    "convId": "",
                    "model": "Auto Router",
                    "state": "working",
                    "statusText": "Answering sidebar request…",
                    "stageLabel": "Generating reply",
                    "stepText": "",
                    "progress": 0.65,
                    "nearlyFinished": info["elapsedSec"] >= 8,
                    "startedAt": info["startedAt"],
                    "elapsedSec": info["elapsedSec"],
                    "sessionStartedAt": info["startedAt"],
                    "sessionElapsedSec": info["elapsedSec"],
                    "cpuPct": info["cpuPct"],
                    "taskSummary": "",
                    "toolCount": 0,
                    "steps": [],
                    "verboseLog": [],
                }
                agents.append(agent_obj)
                agent_root_pids[pid] = agent_obj
                continue

        # C) Other CLI Coding Agents (Claude Code, Codex, Hermes, Gemini CLI, OpenCode, Aider)
        cli_prov = detect_cli_provider(exe, info["args"])
        if cli_prov:
            ancs = ancestors_of(pid)
            from_live = is_spawned_by_live(ancs, live_daemon_pids)
            desc = descendants_of(pid)
            tree_cpu = round(info["cpuPct"] + sum(procs[d]["cpuPct"] for d in desc if d in procs), 1)
            has_active_child = any(
                procs[d]["comm"] not in ("node", "sh") or procs[d]["cpuPct"] >= 0.8
                for d in desc
                if d in procs
            )
            is_working = tree_cpu >= 0.6 or has_active_child
            # Check if any child is running tests or git push
            child_cmds = " ".join(procs[d]["cmdline"].lower() for d in desc if d in procs)
            nearly = is_working and (
                any(w in child_cmds for w in PUSH_CMD_WORDS)
                or any(w in child_cmds for w in TEST_CMD_WORDS)
            )
            agent_obj = {
                "id": f"cli:{pid}",
                "provider": cli_prov,
                "shortProvider": cli_prov.split()[0],
                "icon": "terminal",
                "pid": pid,
                "ancestors": ancs,
                "spawnedByLive": from_live,
                "convId": "",
                "model": cli_prov,
                "state": "working" if is_working else "waiting",
                "statusText": (
                    "Verifying & wrapping up"
                    if nearly
                    else ("Working" if is_working else "Waiting for prompt")
                ),
                "stageLabel": "Final checks" if nearly else ("Active session" if is_working else "Idle"),
                "stepText": "",
                "progress": 0.85 if nearly else (0.45 if is_working else 1.0),
                "nearlyFinished": nearly,
                "startedAt": info["startedAt"],
                "elapsedSec": info["elapsedSec"],
                "sessionStartedAt": info["startedAt"],
                "sessionElapsedSec": info["elapsedSec"],
                "cpuPct": tree_cpu,
                "taskSummary": "",
                "toolCount": 0,
                "steps": [],
                "verboseLog": [],
            }
            agents.append(agent_obj)
            agent_root_pids[pid] = agent_obj

    # D) Check recently active unclaimed brain transcripts (spawned Subagents & Desktop Antigravity IDE runs!)
    ide_pids = [p["pid"] for p in procs.values() if p["exe"] in ("antigravity", "language_server")]
    ide_ancestors = ancestors_of(ide_pids[0]) if ide_pids else []
    for brain_root, label, icon in (
        (cli_brain_dir, "Subagent", "account_tree"),
        (ide_brain_dir, "Antigravity IDE", "deployed_code"),
    ):
        if not brain_root.is_dir():
            continue
        try:
            candidates = []
            for d in brain_root.iterdir():
                if not d.is_dir() or d.name in claimed_convs:
                    continue
                tr = d / ".system_generated/logs/transcript.jsonl"
                tr_key = str(tr)
                if not use_disk_cache:
                    stale_entry = _STALE_BRAIN_CACHE.get(tr_key)
                    if stale_entry is not None:
                        checked_at, prev_mtime = stale_entry
                        if (now_mono - checked_at) < 30.0 and (
                            prev_mtime is None or (now_mono - prev_mtime) > 600.0
                        ):
                            continue
                try:
                    st = tr.stat()
                except Exception:
                    if not use_disk_cache:
                        _STALE_BRAIN_CACHE[tr_key] = (now_mono, None)
                    continue
                if not use_disk_cache:
                    if (now_mono - st.st_mtime) > 600.0:
                        _STALE_BRAIN_CACHE[tr_key] = (now_mono, st.st_mtime)
                    else:
                        _STALE_BRAIN_CACHE.pop(tr_key, None)
                if (now_mono - st.st_mtime) <= 180.0:
                    candidates.append((st.st_mtime, d.name, tr))
            candidates.sort(reverse=True)
        except Exception:
            candidates = []

        for _, cid, tr in candidates[:6]:
            meta = analyze_brain_transcript(cid, tr, now_mono, has_live_owner=False)
            if meta and meta["state"] == "working":
                claimed_convs.add(cid)
                agents.append(
                    {
                        "id": f"brain:{cid[:8]}",
                        "provider": label,
                        "shortProvider": label.split()[0],
                        "icon": icon,
                        "pid": ide_pids[0] if (label == "Antigravity IDE" and ide_pids) else 0,
                        "ancestors": ide_ancestors if label == "Antigravity IDE" else [],
                        "convId": cid,
                        "model": meta["model"] or "Gemini",
                        "state": "working",
                        "statusText": meta["statusText"],
                        "stageLabel": meta["stageLabel"],
                        "stepText": meta["stepText"],
                        "progress": meta["progress"],
                        "nearlyFinished": meta["nearlyFinished"],
                        "startedAt": meta["turnStartedAt"],
                        "elapsedSec": meta["turnElapsedSec"],
                        "sessionStartedAt": meta["turnStartedAt"],
                        "sessionElapsedSec": meta["turnElapsedSec"],
                        "cpuPct": 0.0,
                        "spawnedByLive": False,
                        "taskSummary": meta["taskSummary"],
                        "toolCount": meta["toolCount"],
                        "steps": meta["steps"],
                        "verboseLog": meta["verboseLog"],
                    }
                )

    # Sort agents: working first (nearlyFinished highlighted at top of working or ordered by activity), then waiting
    agents.sort(
        key=lambda a: (
            0 if a["state"] == "working" else 1,
            0 if a["nearlyFinished"] else 1,
            -a["cpuPct"],
            a["elapsedSec"],
        )
    )

    # 2. Discover Running Processes & Active Agent Sub-Processes
    total_user_procs = len(procs)
    running_r_procs = sum(1 for p in procs.values() if p["state"] in ("R", "D"))
    cpu_active_procs = sum(1 for p in procs.values() if p["cpuPct"] >= 0.5 or p["state"] in ("R", "D"))
    total_user_cpu = round(sum(p["cpuPct"] for p in procs.values()), 1)

    process_rows: list[dict[str, Any]] = []
    seen_proc_pids: set[int] = set()

    # Priority A: Active child tasks spawned by live agents
    for root_pid, ag in agent_root_pids.items():
        for dpid in descendants_of(root_pid):
            p = procs.get(dpid)
            if not p or dpid in seen_proc_pids or dpid in agent_root_pids:
                continue
            # Prefer leaf commands over intermediate "/bin/bash -c" wrappers if the bash wrapper has children
            if p["comm"] in ("bash", "sh", "zsh", "fish") and children_map.get(dpid):
                continue
            classified = classify_child_command(p["comm"], p["cmdline"], p["cpuPct"], ag["nearlyFinished"])
            if not classified:
                continue
            clean_name, status_label, nearly = classified
            seen_proc_pids.add(dpid)
            process_rows.append(
                {
                    "pid": dpid,
                    "name": clean_name,
                    "detail": f"↳ {ag['shortProvider']} · {status_label}",
                    "status": "nearly_finished" if nearly else "working",
                    "statusText": status_label,
                    "agentChild": True,
                    "parentAgent": ag["shortProvider"],
                    "cpuPct": p["cpuPct"],
                    "memMb": p["memMb"],
                    "startedAt": p["startedAt"],
                    "elapsedSec": p["elapsedSec"],
                    "nearlyFinished": nearly,
                }
            )

    # Priority B: Top active user workloads (deduplicate Electron/browser helper swarms by grouping or skipping --type=renderer if idle)
    workload_candidates = sorted(
        procs.values(),
        key=lambda p: (
            1 if (p["state"] in ("R", "D") or p["cpuPct"] >= 0.5) else 0,
            p["cpuPct"],
            p["memMb"],
        ),
        reverse=True,
    )

    grouped_apps: set[str] = set()
    for p in workload_candidates:
        pid = p["pid"]
        if pid in seen_proc_pids or pid in agent_root_pids:
            continue
        cmd = p["cmdline"]
        low = cmd.lower()
        if "agent_process_telemetry.py" in low:
            continue
        # Collapse Chromium/Electron helper processes unless individually burning high CPU
        is_helper = "--type=renderer" in low or "--type=zygote" in low or "--type=utility" in low or "--type=gpu-process" in low
        if is_helper and p["cpuPct"] < 3.0:
            continue

        app_name = p["comm"]
        status_text = "Running"
        nearly = False

        if "quick_agent_voice.py" in low:
            app_name = "Wake-Word Daemon"
            status_text = "Listening (LE Audio)"
        elif "ffmpeg" in low and "bluez_input" in low:
            app_name = "Bluetooth Mic Stream"
            status_text = "Streaming 32 kHz mono"
        elif any(w in low for w in TEST_CMD_WORDS):
            app_name = "pytest"
            status_text = "Running tests"
            nearly = True
        elif any(w in low for w in BUILD_CMD_WORDS):
            status_text = "Building"
        elif any(w in low for w in PUSH_CMD_WORDS):
            status_text = "Pushing / reloading"
            nearly = True
        elif p["exe"] in ("quickshell", "qs"):
            app_name = "Quickshell UI" if "settings.qml" not in low else "Quickshell Settings"
            status_text = "Active" if p["cpuPct"] >= 1.0 else "Running"
        elif p["exe"] == "antigravity":
            app_name = "Antigravity" + (" Renderer" if is_helper else "")
            status_text = "Active" if p["cpuPct"] >= 1.5 else "Running"
        elif "brave" in low:
            app_name = "Brave Browser"
            status_text = "Active" if p["cpuPct"] >= 1.5 else "Running"
        else:
            status_text = "Active CPU" if (p["cpuPct"] >= 1.0 or p["state"] == "R") else "Running"

        if app_name in grouped_apps and p["cpuPct"] < 5.0:
            continue
        grouped_apps.add(app_name)
        seen_proc_pids.add(pid)

        process_rows.append(
            {
                "pid": pid,
                "name": app_name,
                "detail": f"PID {pid} · {p['memMb']:.0f} MB",
                "status": "nearly_finished" if nearly else ("working" if (p["cpuPct"] >= 0.8 or p["state"] == "R") else "running"),
                "statusText": status_text,
                "agentChild": False,
                "parentAgent": "",
                "cpuPct": p["cpuPct"],
                "memMb": p["memMb"],
                "startedAt": p["startedAt"],
                "elapsedSec": p["elapsedSec"],
                "nearlyFinished": nearly,
            }
        )
        if len(process_rows) >= 8:
            break

    working_agents = sum(1 for a in agents if a["state"] == "working")
    nearly_done_agents = sum(1 for a in agents if a["state"] == "working" and a["nearlyFinished"])
    agent_child_tasks = sum(1 for pr in process_rows if pr["agentChild"])
    active_workloads = max(cpu_active_procs, agent_child_tasks)

    return {
        "timestamp": int(now_mono),
        "summary": {
            "workingAgents": working_agents,
            "totalAgents": len(agents),
            "nearlyFinishedAgents": nearly_done_agents,
            "activeProcesses": active_workloads,
            "runningKernelProcesses": running_r_procs,
            "totalProcesses": total_user_procs,
            "agentSubprocesses": agent_child_tasks,
            "totalCpuPct": total_user_cpu,
        },
        "agents": agents,
        "processes": process_rows,
    }


def run_watch() -> int:
    last_canonical = ""
    force_emit = True
    last_working = 0
    ui_open = False
    stdin_fd = sys.stdin.fileno()
    buf = b""

    while True:
        snap = collect(use_disk_cache=False)
        last_working = int(snap.get("summary", {}).get("workingAgents", 0))
        canon_payload = {
            "summary": snap.get("summary"),
            "agents": snap.get("agents"),
            "processes": snap.get("processes"),
        }
        canonical = json.dumps(canon_payload, ensure_ascii=False, sort_keys=True, separators=(",", ":"))
        if force_emit or canonical != last_canonical:
            last_canonical = canonical
            force_emit = False
            print(json.dumps(snap, ensure_ascii=False), flush=True)

        sleep_sec = (2.0 if ui_open else 4.0) if last_working > 0 else (5.0 if ui_open else 8.0)
        try:
            ready, _, _ = select.select([stdin_fd], [], [], sleep_sec)
        except Exception:
            break
        if ready:
            try:
                chunk = os.read(stdin_fd, 4096)
            except OSError:
                break
            if not chunk:
                break
            buf += chunk
            if b"\n" in buf:
                lines = buf.split(b"\n")
                buf = lines[-1]
                for ln in lines[:-1]:
                    cmd = ln.decode("utf-8", errors="ignore").strip().lower()
                    if cmd == "quit":
                        return 0
                    if cmd == "ui_open":
                        if not ui_open:
                            ui_open = True
                            force_emit = True
                    elif cmd == "ui_closed":
                        ui_open = False
                    else:
                        force_emit = True
    return 0


if __name__ == "__main__":
    if "--watch" in sys.argv[1:]:
        raise SystemExit(run_watch())
    print(json.dumps(collect(), ensure_ascii=False))

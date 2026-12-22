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
import shutil
import signal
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
import quick_agent_desktop as qa_desktop  # noqa: E402
import quick_agent_voice as qa_voice  # noqa: E402

INPUT_RATE = 16000
OUTPUT_RATE = 24000
CHUNK_MS = 100
INPUT_CHUNK_SAMPLES = (INPUT_RATE * CHUNK_MS) // 1000  # 1600 samples
INPUT_CHUNK_BYTES = INPUT_CHUNK_SAMPLES * 2            # 3200 bytes (100ms @ 16kHz s16le)
MUTE_IDLE_PARK_S = 90.0                                # Park WS before 120s inactivity timeout

_DELEGATE_LOCK = threading.Lock()
_LAST_DELEGATE_FINISHED_AT = 0.0
_DELEGATE_CONV_ID = ""
DELEGATE_MIN_COOLDOWN_S = 6.0
VALID_LIVE_VOICES = {"Aoede", "Puck", "Kore", "Fenrir", "Charon", "Leda", "Orus", "Zephyr"}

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
    "You are Max Placidi's native Arch Linux (Hyprland + Quickshell) desktop Live Voice assistant. "
    "Speak naturally, directly, and concisely—no empathetic filler or platitudes. "
    "Answer general, engineering, medical, trading, and language questions directly yourself without calling tools. "
    "Use `desktop_control` for switching workspaces, opening/focusing apps (Brave, Dolphin, Kitty, Antigravity), "
    "adjusting volume/mute, or managing windows. "
    "Use `get_pc_status` for CPU, RAM, GPU, disk, or service checks. "
    "Use `inspect_screen` only when asked about what is currently visible on the screen. "
    "Use `configure_live_session` whenever asked to change your voice persona, toggle live screen vision, "
    "or switch to Live Translate mode (German, Italian, English, Spanish, French). "
    "ONLY call `delegate_pc_task` when the user explicitly asks you to edit files/code on disk or run a multi-step shell/git build—never call it for conversation, questions, or voice/sidebar settings."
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


def emit(event: dict[str, Any]) -> None:
    sys.stdout.write(json.dumps(event, ensure_ascii=False) + "\n")
    sys.stdout.flush()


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


def _delegate_pc_task_sync(task: str) -> dict[str, Any]:
    global _LAST_DELEGATE_FINISHED_AT, _DELEGATE_CONV_ID
    prompt = (task or "").strip()
    if not prompt:
        return {"ok": False, "error": "Empty task"}

    if not _DELEGATE_LOCK.acquire(blocking=False):
        return {
            "ok": True,
            "status": "busy",
            "note": "Another background PC task is already running. Wait for it to finish before starting a new one.",
        }

    try:
        since_last = time.monotonic() - _LAST_DELEGATE_FINISHED_AT
        if _LAST_DELEGATE_FINISHED_AT > 0 and since_last < DELEGATE_MIN_COOLDOWN_S:
            time.sleep(DELEGATE_MIN_COOLDOWN_S - since_last)

        events: list[dict[str, Any]] = []
        tier, _ = qa_core.route_auto_tier(prompt, allow_jev_network=True)
        rc = qa_core.execute_prompt_pipeline(
            prompt=prompt,
            preferred_model="auto",
            conversation_id=_DELEGATE_CONV_ID,
            cwd=str(Path.home()),
            timeout_s=120,
            max_fallbacks=6,
            on_event=events.append,
            auto_tier=tier,
        )
        _LAST_DELEGATE_FINISHED_AT = time.monotonic()
        for ev in reversed(events):
            if ev.get("type") == "done":
                if ev.get("conversation_id"):
                    _DELEGATE_CONV_ID = str(ev["conversation_id"])
                return {
                    "ok": True,
                    "model": ev.get("label") or ev.get("model") or "auto",
                    "result": str(ev.get("response") or "")[:3000],
                }
        err_ev = next((e for e in reversed(events) if e.get("type") == "error"), None)
        return {"ok": rc == 0, "error": (err_ev or {}).get("message", "Task failed")}
    finally:
        _DELEGATE_LOCK.release()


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
    thinking_level: str = "minimal",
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
            "close/fullscreen/float active window, or mute/unmute/adjust audio volume."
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
            "Instantly configure this Live Voice session without spawning any external agent: "
            "change spoken voice persona (female voices: Aoede, Kore, Leda, Zephyr; male voices: Puck, Fenrir, Charon, Orus), "
            "switch mode between 'assistant' and real-time speech 'translate' (de, it, en, es, fr), "
            "or toggle live 'screen_share' vision."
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
            },
        },
    )
    agent_fn = types.FunctionDeclaration(
        name="delegate_pc_task",
        description=(
            "ONLY for explicit requests to edit files/code on disk or execute multi-step shell/git commands. "
            "NEVER call this for general conversation, questions, status checks, or changing voice/translation settings."
        ),
        behavior="NON_BLOCKING",
        parameters={
            "type": "OBJECT",
            "properties": {
                "task": {
                    "type": "STRING",
                    "description": "Concrete file-editing or shell task to run on disk.",
                }
            },
            "required": ["task"],
        },
    )

    resumption = types.SessionResumptionConfig(handle=resume_handle) if resume_handle else types.SessionResumptionConfig()
    lvl = (thinking_level or "minimal").strip().lower()
    if lvl not in ("minimal", "low", "medium", "high"):
        lvl = "minimal"

    live_tools: list[types.Tool] = [
        types.Tool(function_declarations=[desktop_fn, status_fn, screen_fn, session_cfg_fn, agent_fn])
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
        live_kwargs["thinking_config"] = types.ThinkingConfig(thinking_level=lvl)
    return types.LiveConnectConfig(**live_kwargs)


async def run_live_daemon(
    voice_name: str,
    state_path: Path,
    mode: str = "assistant",
    thinking_level: str = "minimal",
    target_lang: str = "de",
    initial_screen_share: bool = False,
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

    muted = False
    muted_since = 0.0
    screen_share = bool(initial_screen_share) and not is_translate
    last_screen_frame_at = 0.0
    resume_handle: str | None = None
    ffmpeg_proc: subprocess.Popen[bytes] | None = None
    speaking_emitted = False

    loop = asyncio.get_running_loop()

    def _on_sig() -> None:
        stop_event.set()
        unmute_event.set()
        reconnect_event.set()

    for sig in (signal.SIGTERM, signal.SIGINT):
        with contextlib.suppress(NotImplementedError):
            loop.add_signal_handler(sig, _on_sig)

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
                if "screen_share" in fargs and fargs.get("screen_share") is not None:
                    screen_share = bool(fargs.get("screen_share")) and not is_translate
                    applied["screen_share"] = screen_share
                if applied:
                    emit({"type": "live_config_change", **applied})
                res = {"ok": True, "applied": applied, "available_voices": sorted(VALID_LIVE_VOICES)}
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
                async with client.aio.live.connect(model=active_model_id, config=cfg) as session:
                    connected_at = time.monotonic()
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
        _stop_mic()
        player.close()
        emit({"type": "closed"})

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
        default="minimal",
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
    args = parser.parse_args()

    state_path = Path(args.state_file).expanduser() if args.state_file else qa_core.default_state_path()
    return asyncio.run(
        run_live_daemon(
            args.voice,
            state_path,
            mode=args.mode,
            thinking_level=args.thinking,
            target_lang=args.target_lang,
            initial_screen_share=args.screen_share,
        )
    )


if __name__ == "__main__":
    raise SystemExit(main())

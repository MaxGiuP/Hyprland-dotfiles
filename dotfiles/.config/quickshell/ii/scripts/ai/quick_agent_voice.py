#!/usr/bin/env python3
"""Local wake-word detection, voice transcription, and UI control daemon for Quick Agent.

Uses streaming Vosk EN for low-CPU wake-word detection ("Hey Agent", "Okay Agent",
"Hey Antigravity", "Quick Agent") and local Faster-Whisper (base int8) for accurate
command transcription. Communicates over line-delimited JSON on stdin/stdout.
"""

from __future__ import annotations

import argparse
from collections import deque
import ctypes
import json
import os
from pathlib import Path
import queue
import re
import select
import signal
import subprocess
import sys
import threading
import time
from typing import Any

sys.path.insert(0, str(Path(__file__).resolve().parent))
import quick_agent_memory as qa_memory

SAMPLE_RATE = 16000
CHUNK_SAMPLES = 1600  # 100ms at 16kHz
CHUNK_BYTES = CHUNK_SAMPLES * 2  # s16le mono

WAKE_REGEX = re.compile(
    r"^\s*(?:please\s+)?(?:(?:hey|hi|okay|ok|yo)\s+(?:quick\s+)?(?:agent|aged|ages|gemini|antigravity|anti\s+gravity|assistant)|quick\s+agent)\b[\s,.:;!?-]*",
    re.IGNORECASE,
)
WAKE_ANYWHERE_REGEX = re.compile(
    r"\b(?:(?:hey|hi|okay|ok|yo)\s+(?:quick\s+)?(?:agent|aged|ages|gemini|antigravity|anti\s+gravity|assistant)|quick\s+agent)\b",
    re.IGNORECASE,
)

SILENCE_HALLUCINATIONS = {
    "you",
    "thank you",
    "thanks for watching",
    "bye",
    "subtitles by the amara.org community",
}

EXACT_CONTROLS: dict[str, set[str]] = {
    "stop": {
        "stop",
        "cancel",
        "abort",
        "stop generating",
        "stop talking",
        "stop speaking",
        "be quiet",
        "shut up",
        "quiet",
    },
    "close": {
        "close",
        "close box",
        "close panel",
        "close window",
        "close agent",
        "close quick agent",
        "hide",
        "dismiss",
        "never mind",
        "nevermind",
    },
    "open": {
        "open",
        "open box",
        "open panel",
        "open agent",
        "open quick agent",
        "show agent",
    },
    "new_chat": {
        "new chat",
        "new conversation",
        "clear chat",
        "clear conversation",
        "reset chat",
        "start over",
    },
    "copy": {
        "copy",
        "copy that",
        "copy answer",
        "copy response",
        "copy last answer",
    },
    "speak_last": {
        "read that",
        "read it",
        "read answer",
        "speak that",
        "say that again",
        "repeat that",
    },
    "open_terminal": {
        "open in terminal",
        "continue in terminal",
        "open terminal",
        "launch terminal",
    },
    "disable_wake": {
        "stop listening",
        "pause listening",
        "disable wake word",
        "pause wake word",
        "turn off voice activation",
    },
    "live_on": {
        "live",
        "go live",
        "live mode",
        "live voice",
        "start live",
        "start live mode",
        "start live voice",
        "enable live mode",
        "start conversation",
        "start the conversation",
        "start live conversation",
        "start the live conversation",
        "start a live conversation",
        "conversation mode",
        "hands free",
        "hands free mode",
    },
    "live_off": {
        "end call",
        "end live mode",
        "stop live mode",
        "exit live mode",
        "hang up",
        "bye",
        "goodbye",
    },
}

SWITCH_MODEL_RE = re.compile(
    r"^(?:switch|change|set)\s+(?:model\s+)?to\s+((?:auto|neon|carbon|helium|hydrogen|claude|sonnet|opus|ollama)(?:\s+(?:low|medium|high|xhigh))?)$"
    r"|^use\s+((?:auto|neon|carbon|helium|hydrogen|claude|sonnet|opus|ollama)(?:\s+(?:low|medium|high|xhigh))?)(?:\s+model)?$"
)
LIVE_MODE_INTENT_RE = re.compile(
    r"^(?:please\s+)?(?:start|open|launch|begin|enter|turn\s+on|enable|switch\s+to)\s+"
    r"(?:a\s+|the\s+)?(?:gemini\s+)?(?:live\s+(?:voice|chat|mode|conversation|call|session)|voice\s+conversation|hands[-\s]?free\s+mode)$"
)

NON_WORD_RE = re.compile(r"[^\w\s]")
MULTI_SPACE_RE = re.compile(r"\s+")

LIVE_CAPTIONS_DIR = Path.home() / ".local/state/quickshell/user/live-captions"
VENV_PYTHON = LIVE_CAPTIONS_DIR / "venv/bin/python"
VOSK_MODEL_DIR = LIVE_CAPTIONS_DIR / "models/vosk/en"
WHISPER_TURBO_DIR = LIVE_CAPTIONS_DIR / "models/large-v3-turbo"
WHISPER_DISTIL_DIR = LIVE_CAPTIONS_DIR / "models/distil-large-v3"
WHISPER_SMALL_DIR = LIVE_CAPTIONS_DIR / "models/small"
WHISPER_BASE_DIR = LIVE_CAPTIONS_DIR / "models/base"
WHISPER_TINY_DIR = LIVE_CAPTIONS_DIR / "models/tiny"
WHISPER_HF_SMALL_GLOB = Path.home() / ".cache/huggingface/hub/models--Systran--faster-whisper-small/snapshots"

WHISPER_INITIAL_PROMPT = (
    "Hey Agent, Quick Agent, Antigravity, Jev, Hyprland, Quickshell, Brave, "
    "terminal, settings, workspace, YouTube, Spotify, volume, mute, open, close."
)


def _is_valid_whisper_dir(path: Path | None) -> bool:
    return path is not None and path.is_dir() and (path / "model.bin").is_file()


def resolve_whisper_model_path() -> Path | None:
    """Return the highest-quality locally installed Faster-Whisper model directory."""
    candidates: list[Path | None] = [
        WHISPER_TURBO_DIR,
        WHISPER_DISTIL_DIR,
        WHISPER_SMALL_DIR,
    ]
    if WHISPER_HF_SMALL_GLOB.is_dir():
        candidates.extend(sorted(WHISPER_HF_SMALL_GLOB.glob("*")))
    candidates.extend([WHISPER_BASE_DIR, WHISPER_TINY_DIR])
    for cand in candidates:
        if _is_valid_whisper_dir(cand):
            return cand
    return None


def preload_cuda_libs() -> bool:
    """Preload venv-bundled cuBLAS/cuDNN shared libraries so CTranslate2 can use CUDA."""
    venv_lib = LIVE_CAPTIONS_DIR / "venv/lib"
    if not venv_lib.is_dir():
        return False
    loaded_any = False
    for lib_dir in sorted(venv_lib.glob("python*/site-packages/nvidia/*/lib")):
        for lib_name in ("libcublasLt.so.12", "libcublas.so.12", "libcudnn.so.9"):
            lib_path = lib_dir / lib_name
            if lib_path.is_file():
                try:
                    ctypes.CDLL(str(lib_path), mode=ctypes.RTLD_GLOBAL)
                    loaded_any = True
                except OSError:
                    pass
    return loaded_any


def preprocess_audio(audio_f32: Any) -> Any:
    """Remove DC offset and gently peak-normalize quiet mic audio for Whisper."""
    import numpy as np

    if audio_f32 is None or len(audio_f32) == 0:
        return audio_f32
    centered = audio_f32 - float(np.mean(audio_f32))
    peak = float(np.max(np.abs(centered)))
    if 0.005 <= peak < 0.65:
        gain = min(8.0, 0.75 / peak)
        centered = np.clip(centered * gain, -1.0, 1.0)
    return centered.astype(np.float32, copy=False)


def detect_wake_phrase(text: str) -> bool:
    return bool(WAKE_ANYWHERE_REGEX.search(text or ""))


def strip_wake_phrase(text: str) -> str:
    raw = text or ""
    match = WAKE_ANYWHERE_REGEX.search(raw)
    if not match:
        return raw.strip()
    remainder = raw[match.end():].lstrip(" \t\r\n,.:;!?-")
    return remainder.strip()


def is_whisper_hallucination(text: str, peak_rms: float) -> bool:
    cleaned = (text or "").strip()
    if not cleaned:
        return True
    norm = MULTI_SPACE_RE.sub(" ", NON_WORD_RE.sub("", cleaned.lower())).strip()
    if not norm:
        return True
    if peak_rms < 0.015 and norm in SILENCE_HALLUCINATIONS:
        return True
    return False


def classify_voice_action(text: str) -> dict[str, str]:
    raw = (text or "").strip()
    norm = MULTI_SPACE_RE.sub(" ", NON_WORD_RE.sub("", raw.lower())).strip()
    for action, phrases in EXACT_CONTROLS.items():
        if norm in phrases:
            return {"kind": "control", "action": action, "arg": ""}
    if LIVE_MODE_INTENT_RE.match(norm):
        return {"kind": "control", "action": "live_on", "arg": ""}
    match = SWITCH_MODEL_RE.match(norm)
    if match:
        target = match.group(1) or match.group(2) or ""
        return {"kind": "control", "action": "switch_model", "arg": target}
    return {"kind": "utterance", "text": raw}


def emit(event: dict[str, Any]) -> None:
    sys.stdout.write(json.dumps(event, ensure_ascii=False) + "\n")
    sys.stdout.flush()


ANTIGRAVITY_BINARIES = {"antigravity", "antigravity-cli", "agy"}
ANTIGRAVITY_APP_NAMES = {"antigravity", "antigravity cli"}


def is_antigravity_window_focused(activewindow_json: str) -> bool:
    """Return True if the focused Hyprland window is Antigravity App or CLI."""
    raw = (activewindow_json or "").strip()
    if not raw:
        return False
    try:
        win = json.loads(raw)
    except Exception:
        return False
    if not isinstance(win, dict):
        return False
    for key in ("class", "initialClass"):
        cls = str(win.get(key) or "").strip().lower()
        if cls == "antigravity" or cls.startswith("antigravity-") or cls.endswith(".antigravity"):
            return True
    title = str(win.get("title") or "").strip().lower()
    if title.startswith("antigravity cli"):
        return True
    return False


def has_active_antigravity_mic_stream(pactl_output: str) -> bool:
    """Return True if Antigravity currently holds an uncorked mic capture stream."""
    raw = pactl_output or ""
    if not raw.strip():
        return False
    for block in re.split(r"(?m)^Source Output #\d+", raw):
        if not block.strip():
            continue
        corked_match = re.search(r"(?m)^\s*Corked:\s*(\w+)", block)
        if corked_match and corked_match.group(1).strip().lower() == "yes":
            continue
        if re.search(r'pulse\.corked\s*=\s*"true"', block, re.IGNORECASE):
            continue
        bin_match = re.search(r'application\.process\.binary\s*=\s*"([^"]+)"', block)
        app_match = re.search(r'application\.name\s*=\s*"([^"]+)"', block)
        node_match = re.search(r'node\.name\s*=\s*"([^"]+)"', block)
        binary = (bin_match.group(1).strip().lower() if bin_match else "")
        app_name = (app_match.group(1).strip().lower() if app_match else "")
        node_name = (node_match.group(1).strip().lower() if node_match else "")
        if (
            Path(binary).name in ANTIGRAVITY_BINARIES
            or app_name in ANTIGRAVITY_APP_NAMES
            or node_name in ANTIGRAVITY_APP_NAMES
        ):
            return True
    return False


def is_antigravity_in_use() -> bool:
    """Return True only when Antigravity actively holds an uncorked microphone stream.

    Focusing an Antigravity IDE or `agy` terminal window without active mic capture
    must never suppress hands-free "Hey Agent" wake-word activation.
    """
    try:
        res = subprocess.run(
            ["pactl", "list", "source-outputs"],
            capture_output=True,
            text=True,
            timeout=0.5,
            check=False,
        )
        if res.returncode == 0 and has_active_antigravity_mic_stream(res.stdout):
            return True
    except Exception:
        pass

    return False


def is_bluetooth_source(source_name: str) -> bool:
    low = (source_name or "").strip().lower()
    return low.startswith("bluez_input.") or low.startswith("bluez_capture") or "bluez" in low


def is_headset_source(source_name: str) -> bool:
    """Return True if the capture source is a headset/headphone mic with negligible speaker bleed."""
    low = (source_name or "").strip().lower()
    if is_bluetooth_source(low):
        return True
    return any(tok in low for tok in ("headset", "headphone", "earbud", "airpods", "wh-1000", "xm5", "xm6"))


BARGE_IN_STOP_WORDS = {
    "stop",
    "wait",
    "hold on",
    "hang on",
    "pause",
    "cancel",
    "quiet",
    "enough",
    "actually",
    "hey agent",
    "okay agent",
}


def should_trigger_barge_in(
    *,
    is_headset: bool,
    rms: float,
    noise_floor: float,
    consecutive_voice_chunks: int,
    partial_text: str = "",
) -> bool:
    """Decide whether user speech during TTS playback should interrupt the assistant.

    Only enabled on headsets (e.g. LE Audio WH-1000XM6) where closed-back earcups
    prevent speaker-to-mic acoustic self-interruption.
    """
    if not is_headset:
        return False
    norm = MULTI_SPACE_RE.sub(" ", NON_WORD_RE.sub("", (partial_text or "").lower())).strip()
    if norm and (norm in BARGE_IN_STOP_WORDS or len(norm.split()) >= 2):
        thresh = max(0.018, min(0.045, noise_floor * 2.6))
        if rms >= thresh or consecutive_voice_chunks >= 2:
            return True
    voice_thresh = max(0.028, min(0.065, noise_floor * 3.6))
    return consecutive_voice_chunks >= 3 and rms >= voice_thresh


def parse_wpctl_volume(output: str) -> tuple[float, bool] | None:
    """Parse `wpctl get-volume @DEFAULT_AUDIO_SINK@` output into (volume, muted)."""
    raw = (output or "").strip()
    match = re.search(r"Volume:\s*([0-9]+(?:\.[0-9]+)?)", raw)
    if not match:
        return None
    try:
        vol = float(match.group(1))
    except ValueError:
        return None
    muted = "[MUTED]" in raw.upper()
    return (max(0.0, min(1.5, vol)), muted)


def snapshot_sink_audio() -> tuple[float, bool] | None:
    try:
        res = subprocess.run(
            ["wpctl", "get-volume", "@DEFAULT_AUDIO_SINK@"],
            capture_output=True,
            text=True,
            timeout=1.5,
            check=False,
        )
        if res.returncode == 0:
            return parse_wpctl_volume(res.stdout)
    except Exception:
        pass
    return None


def apply_sink_audio(volume: float, muted: bool) -> None:
    clamped = max(0.0, min(1.5, float(volume)))
    try:
        subprocess.run(
            ["wpctl", "set-volume", "@DEFAULT_AUDIO_SINK@", f"{clamped:.4f}"],
            capture_output=True,
            timeout=1.5,
            check=False,
        )
        subprocess.run(
            ["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "1" if muted else "0"],
            capture_output=True,
            timeout=1.5,
            check=False,
        )
    except Exception:
        pass


def bluetooth_mac_underscored(source_name: str) -> str:
    match = re.search(r"([0-9a-fA-F]{2}[:_]){5}[0-9a-fA-F]{2}", source_name or "")
    return match.group(0).replace(":", "_") if match else ""


def bluetooth_card_name(source_name: str) -> str:
    mac = bluetooth_mac_underscored(source_name)
    return f"bluez_card.{mac}" if mac else ""


def find_bluetooth_sink(source_name: str) -> str:
    mac = bluetooth_mac_underscored(source_name).lower()
    if not mac:
        return ""
    try:
        res = subprocess.run(
            ["pactl", "list", "short", "sinks"],
            capture_output=True,
            text=True,
            timeout=1.5,
            check=False,
        )
        if res.returncode == 0:
            for line in (res.stdout or "").splitlines():
                parts = line.split("\t")
                if len(parts) >= 2:
                    sink = parts[1].strip()
                    if sink.lower().startswith(f"bluez_output.{mac}"):
                        return sink
    except Exception:
        pass
    return ""


def get_default_sink_name() -> str:
    try:
        res = subprocess.run(
            ["pactl", "get-default-sink"],
            capture_output=True,
            text=True,
            timeout=1.5,
            check=False,
        )
        if res.returncode == 0:
            return (res.stdout or "").strip()
    except Exception:
        pass
    return ""


def apply_bluetooth_sink_audio(
    source_name: str,
    volume: float,
    muted: bool,
    restore_default_and_streams: bool = False,
) -> bool:
    sink = find_bluetooth_sink(source_name)
    if not sink:
        return False
    clamped = max(0.0, min(1.5, float(volume)))
    pct = f"{int(round(clamped * 100))}%"
    try:
        subprocess.run(["pactl", "set-sink-mute", sink, "1" if muted else "0"], capture_output=True, timeout=1.5, check=False)
        subprocess.run(["pactl", "set-sink-volume", sink, pct], capture_output=True, timeout=1.5, check=False)
        if restore_default_and_streams:
            subprocess.run(["pactl", "set-default-sink", sink], capture_output=True, timeout=1.5, check=False)
            res = subprocess.run(["pactl", "list", "short", "sink-inputs"], capture_output=True, text=True, timeout=1.5, check=False)
            if res.returncode == 0:
                for line in (res.stdout or "").splitlines():
                    parts = line.split("\t")
                    if len(parts) >= 1 and parts[0].strip().isdigit():
                        idx = parts[0].strip()
                        # Skip PipeWire combine-sink internal outputs.
                        if "CombinedStereo" in line or "combine-stream" in line:
                            continue
                        subprocess.run(["pactl", "move-sink-input", idx, sink], capture_output=True, timeout=1.0, check=False)
        return True
    except Exception:
        return False


def get_bluetooth_card_active_profile(pactl_cards_output: str, source_name: str = "") -> str:
    """Return the lowercase Active Profile name for the matching Bluetooth card, or ''."""
    raw = pactl_cards_output or ""
    if not raw.strip():
        return ""
    mac_match = re.search(r"([0-9a-fA-F]{2}[:_]){5}[0-9a-fA-F]{2}", source_name or "")
    target_mac = mac_match.group(0).replace(":", "_").lower() if mac_match else ""
    for block in re.split(r"(?m)^Card #\d+", raw):
        if "bluez_card." not in block:
            continue
        if target_mac and target_mac not in block.lower():
            continue
        prof_match = re.search(r"(?m)^\s*Active Profile:\s*(\S+)", block)
        if prof_match:
            return prof_match.group(1).strip().lower()
    return ""


def is_bluetooth_card_le_audio_active(pactl_cards_output: str, source_name: str = "") -> bool:
    """Return True if the matching Bluetooth card is using LE Audio (BAP/LC3) or A2DP duplex,
    which supports simultaneous stereo playback + mic without HFP mono compression."""
    prof = get_bluetooth_card_active_profile(pactl_cards_output, source_name)
    return prof.startswith("bap") or "duplex" in prof


def is_bluetooth_card_a2dp_active(pactl_cards_output: str, source_name: str = "") -> bool:
    """Return True if the matching Bluetooth card's Active Profile is A2DP or LE Audio (BAP)."""
    prof = get_bluetooth_card_active_profile(pactl_cards_output, source_name)
    return prof.startswith("a2dp") or prof.startswith("bap")


def activate_bap_duplex_source() -> str:
    """Ensure an LE Audio card is in permanent 48kHz+32kHz Hi-Fi bap-duplex mode
    and return its bluez_input source without profile switching when already active."""
    try:
        cards_res = subprocess.run(
            ["pactl", "-f", "json", "list", "cards"],
            capture_output=True,
            text=True,
            timeout=1.5,
            check=False,
        )
        if cards_res.returncode != 0 or not cards_res.stdout.strip():
            return ""
        for card in json.loads(cards_res.stdout):
            cname = str(card.get("name") or "")
            if not cname.startswith("bluez_card."):
                continue
            profiles = card.get("profiles") or {}
            if "bap-duplex" not in profiles:
                continue
            mac = cname[len("bluez_card."):].lower()
            if str(card.get("active_profile") or "") != "bap-duplex":
                subprocess.run(
                    ["pactl", "set-card-profile", cname, "bap-duplex"],
                    capture_output=True,
                    timeout=2.0,
                    check=False,
                )
            for _ in range(15):
                src_res = subprocess.run(
                    ["pactl", "list", "short", "sources"],
                    capture_output=True,
                    text=True,
                    timeout=1.0,
                    check=False,
                )
                if src_res.returncode == 0:
                    for line in (src_res.stdout or "").splitlines():
                        parts = line.split("\t")
                        if len(parts) >= 2:
                            s = parts[1].strip()
                            if not s.endswith(".monitor") and mac in s.replace(":", "_").lower():
                                return s
                time.sleep(0.08)
    except Exception:
        pass
    return ""


def restore_bap_sink_if_supported(source_name: str) -> None:
    """Return an LE Audio card from 32kHz bap-duplex back to 48kHz 250kbps Hi-Fi bap-sink."""
    card = bluetooth_card_name(source_name)
    if not card:
        return
    time.sleep(0.25)
    try:
        cards_res = subprocess.run(
            ["pactl", "-f", "json", "list", "cards"],
            capture_output=True,
            text=True,
            timeout=1.5,
            check=False,
        )
        if cards_res.returncode == 0 and cards_res.stdout.strip():
            for c in json.loads(cards_res.stdout):
                if c.get("name") == card and "bap-sink" in (c.get("profiles") or {}):
                    if c.get("active_profile") == "bap-duplex":
                        subprocess.run(
                            ["pactl", "set-card-profile", card, "bap-sink"],
                            capture_output=True,
                            timeout=2.0,
                            check=False,
                        )
                    return
    except Exception:
        pass


def find_active_le_audio_source(bt_sources: list[str]) -> str:
    """Return an active LE Audio (bap-duplex / bap-source) bluez_input source without switching profiles.

    Unlike Classic Bluetooth (which drops A2DP -> 16 kHz HFP when bluez_input opens),
    an already-active BAP LE Audio duplex profile streams 48 kHz stereo + 32 kHz mic
    simultaneously with zero compression and zero profile transitions.
    """
    if not bt_sources:
        return ""
    try:
        cards_res = subprocess.run(
            ["pactl", "-f", "json", "list", "cards"],
            capture_output=True,
            text=True,
            timeout=1.5,
            check=False,
        )
        if cards_res.returncode != 0 or not cards_res.stdout.strip():
            return ""
        for card in json.loads(cards_res.stdout):
            cname = str(card.get("name") or "")
            if not cname.startswith("bluez_card."):
                continue
            active_prof = str(card.get("active_profile") or "").strip().lower()
            if not active_prof.startswith("bap"):
                continue
            mac = cname[len("bluez_card."):].replace(":", "_").lower()
            for src in bt_sources:
                if mac in src.replace(":", "_").lower():
                    return src
    except Exception:
        pass
    return ""


def resolve_mic_source(allow_bluetooth: bool = True) -> str:
    """Resolve input source. Never pick a Bluetooth headset mic when allow_bluetooth=False,
    because opening bluez_input forces Bluetooth headphones out of A2DP stereo into compressed
    16kHz mono HSP/HFP, changes sink volume, and pauses browser video playback."""
    default_src = ""
    try:
        res = subprocess.run(
            ["pactl", "get-default-source"],
            capture_output=True,
            text=True,
            timeout=2.0,
            check=False,
        )
        candidate = (res.stdout or "").strip()
        if candidate and not candidate.startswith("@") and not candidate.endswith(".monitor"):
            default_src = candidate
    except Exception:
        pass

    # Prefer a non-Bluetooth physical ALSA/USB source whenever available so WH-1000XM6 stays in A2DP stereo.
    non_bt_sources: list[str] = []
    bt_sources: list[str] = []
    try:
        res = subprocess.run(
            ["pactl", "list", "short", "sources"],
            capture_output=True,
            text=True,
            timeout=2.0,
            check=False,
        )
        for line in (res.stdout or "").splitlines():
            parts = line.split("\t")
            if len(parts) >= 2:
                src = parts[1].strip()
                if not src or src.endswith(".monitor"):
                    continue
                if is_bluetooth_source(src):
                    bt_sources.append(src)
                else:
                    non_bt_sources.append(src)
    except Exception:
        pass

    if default_src and not is_bluetooth_source(default_src) and default_src in non_bt_sources:
        return default_src

    # Check if any physical non-Bluetooth mic port is actually plugged in (not 'not available').
    if non_bt_sources:
        try:
            cards_json = subprocess.run(
                ["pactl", "-f", "json", "list", "cards"],
                capture_output=True,
                text=True,
                timeout=2.0,
                check=False,
            )
            if cards_json.returncode == 0 and cards_json.stdout.strip():
                for card in json.loads(cards_json.stdout):
                    for port in (card.get("ports") or {}).values():
                        if (
                            port.get("direction") == "Input"
                            and port.get("availability") == "available"
                            and not str(card.get("name") or "").startswith("bluez_")
                        ):
                            return non_bt_sources[0]
        except Exception:
            pass

    if not allow_bluetooth:
        # Never grab Classic Bluetooth mics during idle wake-word listening (which would force
        # A2DP -> 16 kHz mono HFP). However, if an LE Audio card is already in Hi-Fi bap-duplex,
        # its bluez_input runs simultaneously alongside 48 kHz stereo output with zero compression.
        return find_active_le_audio_source(bt_sources)

    bap_src = activate_bap_duplex_source()
    if bap_src:
        return bap_src

    if default_src and (default_src in bt_sources or default_src in non_bt_sources):
        return default_src
    if bt_sources:
        return bt_sources[0]
    if non_bt_sources:
        return non_bt_sources[0]
    return "@DEFAULT_SOURCE@"


def stop_ffmpeg(proc: subprocess.Popen[bytes] | None) -> None:
    if proc is None:
        return
    try:
        if proc.poll() is None:
            proc.terminate()
            try:
                proc.wait(timeout=0.5)
            except subprocess.TimeoutExpired:
                proc.kill()
                proc.wait(timeout=1.0)
    except Exception:
        pass
    try:
        if proc.stdout is not None:
            proc.stdout.close()
    except Exception:
        pass


def boost_chunk_for_vosk(samples_f32: Any, rms: float, prev_gain: float) -> tuple[bytes, float]:
    """Smoothly boost quiet headset speech toward -21 dBFS (0.085 RMS) for Kaldi/Vosk."""
    import numpy as np

    if rms >= 0.0014:
        target = min(7.0, max(1.0, 0.085 / max(rms, 1e-4)))
        gain = 0.55 * prev_gain + 0.45 * target
    else:
        gain = max(1.0, prev_gain * 0.92)
    boosted = np.clip(samples_f32 * gain, -0.98, 0.98)
    return (boosted * 32767.0).astype(np.int16).tobytes(), gain


def start_ffmpeg(source: str) -> subprocess.Popen[bytes]:
    return subprocess.Popen(
        [
            "ffmpeg",
            "-nostdin",
            "-hide_banner",
            "-loglevel",
            "error",
            "-f",
            "pulse",
            "-channels",
            "1",
            "-i",
            source,
            "-af",
            "highpass=f=80,lowpass=f=7600",
            "-ac",
            "1",
            "-ar",
            str(SAMPLE_RATE),
            "-f",
            "s16le",
            "-",
        ],
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
        bufsize=0,
    )


def _parse_bool(value: str) -> bool:
    return str(value).strip().lower() in {"1", "true", "yes", "on"}


def _ensure_venv_if_needed() -> None:
    try:
        import vosk  # noqa: F401
        import faster_whisper  # noqa: F401
        import numpy  # noqa: F401
        return
    except Exception:
        pass

    if VENV_PYTHON.is_file() and os.access(VENV_PYTHON, os.X_OK):
        if Path(sys.executable).absolute() != VENV_PYTHON.absolute():
            os.execv(str(VENV_PYTHON), [str(VENV_PYTHON), "-u", *sys.argv])


def run_daemon(initial_wake_enabled: bool) -> int:
    _ensure_venv_if_needed()

    import numpy as np

    running = True

    def _on_signal(_signum: int, _frame: Any) -> None:
        nonlocal running
        running = False

    signal.signal(signal.SIGTERM, _on_signal)
    signal.signal(signal.SIGINT, _on_signal)

    cmd_queue: queue.Queue[dict[str, Any] | None] = queue.Queue()

    def stdin_reader() -> None:
        nonlocal running
        try:
            while running:
                line = sys.stdin.readline()
                if line == "":
                    # Parent process closed stdin (e.g. Quickshell reload/exit).
                    cmd_queue.put(None)
                    running = False
                    break
                text = line.strip()
                if not text:
                    continue
                try:
                    payload = json.loads(text)
                except json.JSONDecodeError:
                    continue
                if isinstance(payload, dict):
                    cmd_queue.put(payload)
        except Exception:
            cmd_queue.put(None)
            running = False

    reader_thread = threading.Thread(target=stdin_reader, name="qa-voice-stdin", daemon=True)
    reader_thread.start()

    vosk_model = None
    vosk_rec = None
    whisper_model = None
    whisper_device = "cpu"
    whisper_model_name = ""
    whisper_lock = threading.Lock()

    def load_vosk() -> bool:
        nonlocal vosk_model, vosk_rec
        if vosk_model is not None:
            return True
        if not VOSK_MODEL_DIR.is_dir():
            return False
        try:
            from vosk import KaldiRecognizer, Model, SetLogLevel

            SetLogLevel(-1)
            vosk_model = Model(str(VOSK_MODEL_DIR))
            vosk_rec = KaldiRecognizer(vosk_model, SAMPLE_RATE)
            return True
        except Exception as exc:
            emit({"type": "voice_error", "message": f"Failed to load Vosk EN: {exc}"})
            return False

    def load_whisper() -> bool:
        nonlocal whisper_model, whisper_device, whisper_model_name
        with whisper_lock:
            if whisper_model is not None:
                return True
            model_path = resolve_whisper_model_path()
            if model_path is None:
                return False
            whisper_model_name = model_path.name
            try:
                preload_cuda_libs()
                import ctranslate2
                from faster_whisper import WhisperModel

                if ctranslate2.get_cuda_device_count() > 0:
                    try:
                        whisper_model = WhisperModel(
                            str(model_path),
                            device="cuda",
                            compute_type="int8_float16",
                        )
                        whisper_device = "cuda"
                        return True
                    except Exception:
                        pass

                whisper_model = WhisperModel(
                    str(model_path),
                    device="cpu",
                    compute_type="int8",
                    cpu_threads=min(8, os.cpu_count() or 4),
                )
                whisper_device = "cpu"
                return True
            except Exception as exc:
                emit({"type": "voice_error", "message": f"Failed to load Whisper: {exc}"})
                return False

    def reset_vosk() -> None:
        if vosk_rec is not None:
            try:
                vosk_rec.Reset()
            except Exception:
                pass

    # Load Vosk immediately (~0.25s) so "Hey Agent" wake-word capture starts right away;
    # warm up heavy Faster-Whisper (large-v3-turbo CUDA) asynchronously in the background.
    vosk_ready = load_vosk()
    whisper_path_preview = resolve_whisper_model_path()
    whisper_ready = whisper_path_preview is not None
    if whisper_path_preview is not None:
        whisper_model_name = whisper_path_preview.name
        threading.Thread(target=load_whisper, name="qa-whisper-warmup", daemon=True).start()

    profile_path = qa_memory.default_profile_path()
    voice_profile = qa_memory.load_profile(profile_path)
    profile_mtime = profile_path.stat().st_mtime if profile_path.is_file() else 0.0
    last_emitted_text = ""
    last_emitted_at = 0.0

    def refresh_profile_if_changed() -> dict[str, Any]:
        nonlocal voice_profile, profile_mtime
        try:
            if profile_path.is_file():
                mt = profile_path.stat().st_mtime
                if mt != profile_mtime:
                    voice_profile = qa_memory.load_profile(profile_path)
                    profile_mtime = mt
        except OSError:
            pass
        return voice_profile

    def persist_profile() -> None:
        nonlocal profile_mtime
        try:
            qa_memory.save_profile(voice_profile, profile_path)
            if profile_path.is_file():
                profile_mtime = profile_path.stat().st_mtime
        except Exception:
            pass

    wake_enabled = initial_wake_enabled
    wake_muted = False
    live_mode = False
    live_muted = False
    tts_active = False
    barge_in_chunks = 0
    mode = "idle"  # "idle" | "recording"
    record_source = "manual"
    record_chunks: list[bytes] = []
    preroll: deque[bytes] = deque(maxlen=18)
    speech_detected = False
    speech_onset_chunks = 0
    silence_chunks = 0
    noise_floor = 0.004
    post_wake_chunks = 0
    idle_hangover = 0
    vosk_agc_gain = 1.0
    vosk_has_Pending = False
    peak_rms = 0.0
    last_partial = ""
    finish_requested = False
    ffmpeg_proc: subprocess.Popen[bytes] | None = None
    pcm_buffer = bytearray()
    consecutive_ffmpeg_failures = 0
    next_ffmpeg_retry = 0.0
    next_idle_source_probe = 0.0
    cached_idle_source = ""
    mic_source = resolve_mic_source(allow_bluetooth=False)
    bt_capture_active = False
    bt_audio_gen = 0

    def _ensure_a2dp_restored(prev_source: str, expected_gen: int) -> None:
        # Volume and stream routing are preserved by WirePlumber across the HFP round-trip,
        # so never touch volume/default sink here. Only make sure the headset returns to
        # A2DP stereo promptly if WirePlumber's autoswitch-restore stalls.
        deadline = time.monotonic() + 1.5
        while running and bt_audio_gen == expected_gen and time.monotonic() < deadline:
            time.sleep(0.2)
            try:
                res = subprocess.run(["pactl", "list", "cards"], capture_output=True, text=True, timeout=1.5, check=False)
                if res.returncode == 0 and is_bluetooth_card_a2dp_active(res.stdout, prev_source):
                    return
            except Exception:
                pass
        if not running or bt_audio_gen != expected_gen or bt_capture_active:
            return
        card = bluetooth_card_name(prev_source)
        if card:
            try:
                subprocess.run(["pactl", "set-card-profile", card, "a2dp-sink"], capture_output=True, timeout=2.0, check=False)
            except Exception:
                pass

    def ensure_audio_state() -> None:
        nonlocal ffmpeg_proc, pcm_buffer, mic_source, next_ffmpeg_retry
        nonlocal next_idle_source_probe, cached_idle_source
        nonlocal bt_capture_active, bt_audio_gen
        # Keep the mic stream continuously hot during active Live Voice sessions (0ms turn-taking + barge-in)
        # and explicit recording; never grab a Bluetooth mic during background idle wake-word listening.
        if (live_mode and not live_muted) or mode == "recording":
            if ffmpeg_proc is not None and ffmpeg_proc.poll() is None and mic_source:
                desired_source = mic_source
            else:
                desired_source = resolve_mic_source(allow_bluetooth=True)
            need_mic = bool(desired_source)
        elif wake_enabled and not wake_muted and not live_mode:
            now_mono = time.monotonic()
            if ffmpeg_proc is not None and ffmpeg_proc.poll() is None and cached_idle_source:
                desired_source = cached_idle_source
            elif now_mono >= next_idle_source_probe:
                next_idle_source_probe = now_mono + 3.0
                cached_idle_source = resolve_mic_source(allow_bluetooth=False)
                desired_source = cached_idle_source
            else:
                desired_source = cached_idle_source
            need_mic = bool(desired_source)
        else:
            desired_source = ""
            need_mic = False

        if need_mic:
            if ffmpeg_proc is None or ffmpeg_proc.poll() is not None or desired_source != mic_source:
                if time.monotonic() < next_ffmpeg_retry:
                    return
                stop_ffmpeg(ffmpeg_proc)
                pcm_buffer.clear()
                mic_source = desired_source
                if is_bluetooth_source(mic_source):
                    bt_audio_gen += 1
                    bt_capture_active = True
                try:
                    ffmpeg_proc = start_ffmpeg(mic_source)
                except Exception as exc:
                    ffmpeg_proc = None
                    next_ffmpeg_retry = time.monotonic() + 2.0
                    emit({"type": "voice_error", "message": f"Microphone capture failed: {exc}"})
        else:
            if ffmpeg_proc is not None:
                stop_ffmpeg(ffmpeg_proc)
                ffmpeg_proc = None
                pcm_buffer.clear()
                preroll.clear()
                idle_hangover = 0
                if bt_capture_active:
                    # Keep LE Audio in permanent 48kHz+32kHz bap-duplex (zero profile switching or connection drop).
                    bt_capture_active = False
                    bt_audio_gen += 1

    def finalize_recording() -> None:
        nonlocal mode, record_chunks, speech_detected, speech_onset_chunks, silence_chunks
        nonlocal noise_floor, post_wake_chunks, peak_rms, last_partial, finish_requested
        nonlocal last_emitted_text, last_emitted_at

        emit({"type": "transcribing"})
        raw_audio = b"".join(record_chunks)
        cur_source = record_source
        cur_peak = peak_rms
        cur_noise = noise_floor
        cur_mic = mic_source
        prof = refresh_profile_if_changed()
        dynamic_prompt = qa_memory.build_whisper_prompt(prof)

        # Extract Vosk fallback text before resetting.
        vosk_fallback = ""
        if vosk_rec is not None:
            try:
                final_obj = json.loads(vosk_rec.FinalResult() or "{}")
                vosk_fallback = str(final_obj.get("text") or "").strip()
            except Exception:
                vosk_fallback = ""
            reset_vosk()

        record_chunks = []
        mode = "idle"
        speech_detected = False
        speech_onset_chunks = 0
        silence_chunks = 0
        noise_floor = 0.004
        post_wake_chunks = 0
        peak_rms = 0.0
        last_partial = ""
        finish_requested = False

        preroll.clear()
        reset_vosk()
        ensure_audio_state()

        transcript = ""
        audio_f32 = None
        if raw_audio and len(raw_audio) >= CHUNK_BYTES * 2:
            pcm_int16 = np.frombuffer(raw_audio, dtype=np.int16)
            audio_f32 = preprocess_audio(pcm_int16.astype(np.float32) / 32768.0)
            load_whisper()
            if whisper_model is not None:
                beam = 5 if whisper_device == "cuda" else 3
                try:
                    segments, _ = whisper_model.transcribe(
                        audio_f32,
                        beam_size=beam,
                        best_of=beam,
                        temperature=(0.0, 0.2),
                        vad_filter=True,
                        vad_parameters={
                            "threshold": 0.35,
                            "min_speech_duration_ms": 120,
                            "min_silence_duration_ms": 400,
                            "speech_pad_ms": 300,
                        },
                        condition_on_previous_text=False,
                        no_speech_threshold=0.65,
                        initial_prompt=dynamic_prompt,
                        language="en",
                    )
                    transcript = " ".join(seg.text.strip() for seg in segments if seg.text.strip()).strip()
                    # If gentle VAD filtered out a soft/Bluetooth utterance with clear audio energy, retry once without VAD.
                    if not transcript and cur_peak >= 0.015 and len(audio_f32) >= int(SAMPLE_RATE * 0.4):
                        segments, _ = whisper_model.transcribe(
                            audio_f32,
                            beam_size=beam,
                            temperature=(0.0, 0.2),
                            vad_filter=False,
                            condition_on_previous_text=False,
                            no_speech_threshold=0.65,
                            initial_prompt=dynamic_prompt,
                            language="en",
                        )
                        transcript = " ".join(seg.text.strip() for seg in segments if seg.text.strip()).strip()
                except Exception:
                    transcript = vosk_fallback
            else:
                transcript = vosk_fallback
        else:
            transcript = vosk_fallback

        # Always strip wake phrase if present, then apply learned user corrections.
        cleaned = strip_wake_phrase(transcript) if (cur_source == "wake" or detect_wake_phrase(transcript)) else transcript.strip()
        cleaned = qa_memory.apply_corrections(cleaned, prof)

        if is_whisper_hallucination(cleaned, cur_peak):
            if live_mode and not live_muted and not tts_active:
                mode = "recording"
                record_source = "live"
                record_chunks = []
                speech_detected = False
                speech_onset_chunks = 0
                silence_chunks = 0
                peak_rms = 0.0
                last_partial = ""
                emit({"type": "listening", "source": "live"})
            else:
                emit({"type": "listening_stopped", "reason": "empty"})
            ensure_audio_state()
            return

        # Reject ultra-quiet distant non-speaker hallucinations once speaker profile is enrolled.
        sim = qa_memory.speaker_similarity(audio_f32, prof) if audio_f32 is not None else None
        if sim is not None and sim < 0.42 and cur_peak < 0.022 and cur_source == "wake":
            emit({"type": "listening_stopped", "reason": "empty"})
            ensure_audio_state()
            return

        emit({"type": "transcript", "text": cleaned, "source": cur_source})

        # Learn per-mic acoustics + speaker timbre from confirmed speech.
        qa_memory.record_mic_sample(cur_mic, cur_noise, cur_peak, prof)
        if audio_f32 is not None and cur_peak >= 0.015:
            qa_memory.update_speaker_profile(audio_f32, prof)

        # Spoken self-correction ("No, I meant open Dolphin") teaches the profile automatically.
        spoken_fix = qa_memory.extract_spoken_correction(cleaned)
        if spoken_fix and last_emitted_text and (time.monotonic() - last_emitted_at) <= 60.0:
            learned = qa_memory.learn_correction(last_emitted_text, spoken_fix, prof)
            persist_profile()
            cleaned = qa_memory.apply_corrections(spoken_fix, prof)
            if learned:
                wrong_s, right_s = learned[0]
                emit({"type": "learned", "message": f'Learned: "{wrong_s}" → "{right_s}"'})
        else:
            qa_memory.record_vocabulary(cleaned, prof, weight=1)
            persist_profile()

        classified = classify_voice_action(cleaned)
        if classified["kind"] == "control":
            emit({
                "type": "control",
                "action": classified["action"],
                "arg": classified.get("arg", ""),
                "transcript": cleaned,
            })
        else:
            last_emitted_text = classified["text"]
            last_emitted_at = time.monotonic()
            emit({
                "type": "utterance",
                "text": classified["text"],
                "source": cur_source,
            })
        ensure_audio_state()

    def handle_command(cmd_obj: dict[str, Any]) -> None:
        nonlocal wake_enabled, wake_muted, live_mode, live_muted, tts_active, barge_in_chunks
        nonlocal mode, record_source, record_chunks
        nonlocal speech_detected, speech_onset_chunks, silence_chunks, noise_floor
        nonlocal post_wake_chunks, peak_rms, last_partial, finish_requested

        cmd = str(cmd_obj.get("cmd") or "").strip().lower()
        if cmd == "listen":
            if live_mode and live_muted:
                return
            reset_vosk()
            mode = "recording"
            record_source = str(cmd_obj.get("source") or ("live" if live_mode else "manual"))
            record_chunks = list(preroll)[-6:] if live_mode else []
            speech_detected = False
            speech_onset_chunks = 0
            silence_chunks = 0
            noise_floor = 0.004
            post_wake_chunks = 0
            peak_rms = 0.0
            last_partial = ""
            finish_requested = False
            barge_in_chunks = 0
            ensure_audio_state()
            emit({"type": "listening", "source": record_source})
        elif cmd == "set_live":
            next_live = bool(cmd_obj.get("enabled", False))
            live_mode = next_live
            barge_in_chunks = 0
            if not live_mode:
                live_muted = False
                tts_active = False
                if mode == "recording" and record_source == "live":
                    mode = "idle"
                    record_chunks = []
                    speech_detected = False
                    speech_onset_chunks = 0
                    silence_chunks = 0
                    peak_rms = 0.0
                    last_partial = ""
                    finish_requested = False
                    reset_vosk()
                    emit({"type": "listening_stopped", "reason": "live_ended"})
            ensure_audio_state()
        elif cmd == "set_live_mute":
            live_muted = bool(cmd_obj.get("muted", False))
            barge_in_chunks = 0
            if live_muted and mode == "recording":
                mode = "idle"
                record_chunks = []
                speech_detected = False
                speech_onset_chunks = 0
                silence_chunks = 0
                peak_rms = 0.0
                last_partial = ""
                finish_requested = False
                reset_vosk()
                emit({"type": "listening_stopped", "reason": "muted"})
            ensure_audio_state()
        elif cmd == "set_tts_active":
            tts_active = bool(cmd_obj.get("active", False))
            barge_in_chunks = 0
            if tts_active:
                reset_vosk()
                preroll.clear()
        elif cmd == "finish":
            if mode == "recording":
                finish_requested = True
        elif cmd == "cancel":
            if mode == "recording":
                mode = "idle"
                record_chunks = []
                speech_detected = False
                speech_onset_chunks = 0
                silence_chunks = 0
                noise_floor = 0.004
                post_wake_chunks = 0
                peak_rms = 0.0
                last_partial = ""
                finish_requested = False
                reset_vosk()
                emit({"type": "listening_stopped", "reason": "cancelled"})
                ensure_audio_state()
        elif cmd == "set_wake":
            wake_enabled = bool(cmd_obj.get("enabled", False))
            if not wake_enabled and mode == "idle":
                reset_vosk()
            ensure_audio_state()
        elif cmd == "mute_wake":
            wake_muted = bool(cmd_obj.get("muted", False))
            if wake_muted and mode == "idle":
                reset_vosk()
            ensure_audio_state()

    emit({
        "type": "ready",
        "wake_enabled": wake_enabled,
        "vosk_ready": vosk_ready,
        "whisper_ready": whisper_ready,
        "whisper_model": whisper_model_name,
        "whisper_device": whisper_device,
    })
    ensure_audio_state()

    try:
        while running:
            # Drain all pending control commands first.
            while True:
                try:
                    item = cmd_queue.get_nowait()
                except queue.Empty:
                    break
                if item is None:
                    running = False
                    break
                handle_command(item)

            if not running:
                break

            if mode == "recording" and finish_requested:
                finalize_recording()
                continue

            ensure_audio_state()

            if ffmpeg_proc is None or ffmpeg_proc.stdout is None:
                time.sleep(0.08)
                continue

            if ffmpeg_proc.poll() is not None:
                stop_ffmpeg(ffmpeg_proc)
                ffmpeg_proc = None
                consecutive_ffmpeg_failures += 1
                next_ffmpeg_retry = time.monotonic() + min(5.0, 0.5 * consecutive_ffmpeg_failures)
                if consecutive_ffmpeg_failures in (3, 10):
                    emit({"type": "voice_error", "message": "Microphone stream dropped; retrying…"})
                continue

            try:
                ready, _, _ = select.select([ffmpeg_proc.stdout], [], [], 0.1)
            except Exception:
                stop_ffmpeg(ffmpeg_proc)
                ffmpeg_proc = None
                continue

            if not ready:
                continue

            data = os.read(ffmpeg_proc.stdout.fileno(), CHUNK_BYTES * 2)
            if not data:
                stop_ffmpeg(ffmpeg_proc)
                ffmpeg_proc = None
                consecutive_ffmpeg_failures += 1
                next_ffmpeg_retry = time.monotonic() + 1.0
                continue

            consecutive_ffmpeg_failures = 0
            pcm_buffer.extend(data)

            while len(pcm_buffer) >= CHUNK_BYTES and running:
                chunk = bytes(pcm_buffer[:CHUNK_BYTES])
                del pcm_buffer[:CHUNK_BYTES]

                samples = np.frombuffer(chunk, dtype=np.int16).astype(np.float32) / 32768.0
                rms = float(np.sqrt(np.mean(samples * samples)))

                if mode == "idle":
                    preroll.append(chunk)
                    if live_mode and not live_muted and tts_active:
                        # Headset barge-in: allow natural spoken interruption while AI is speaking.
                        emit({"type": "level", "rms": round(min(1.0, rms * 14.0), 3)})
                        barge_thresh = max(0.018, min(0.05, noise_floor * 2.5))
                        barge_txt = ""
                        if rms >= barge_thresh:
                            barge_in_chunks += 1
                            if vosk_rec is not None:
                                if vosk_rec.AcceptWaveform(chunk):
                                    obj = json.loads(vosk_rec.Result() or "{}")
                                    barge_txt = str(obj.get("text") or "").strip()
                                else:
                                    obj = json.loads(vosk_rec.PartialResult() or "{}")
                                    barge_txt = str(obj.get("partial") or "").strip()
                        else:
                            barge_in_chunks = 0
                            noise_floor = noise_floor * 0.92 + rms * 0.08

                        if should_trigger_barge_in(
                            is_headset=is_headset_source(mic_source),
                            rms=rms,
                            noise_floor=noise_floor,
                            consecutive_voice_chunks=barge_in_chunks,
                            partial_text=barge_txt,
                        ):
                            tts_active = False
                            barge_in_chunks = 0
                            mode = "recording"
                            record_source = "live"
                            record_chunks = list(preroll)
                            speech_detected = True
                            speech_onset_chunks = 2
                            silence_chunks = 0
                            peak_rms = rms
                            last_partial = barge_txt
                            finish_requested = False
                            emit({"type": "barge_in"})
                            emit({"type": "listening", "source": "live"})
                            if barge_txt:
                                emit({"type": "partial", "text": barge_txt})
                        continue

                    if not (wake_enabled and not wake_muted and not live_mode):
                        break
                    if vosk_rec is None:
                        continue

                    # Adaptive low-threshold gate (0.0014 handles quiet boomless headset mics like WH-1000XM6)
                    # followed by 18 chunks (1.8s) of real trailing silence fed into Kaldi so right-context
                    # lookahead decodes the end of "Agent", then FinalResult() + Reset() so stale background
                    # words can NEVER corrupt the next wake phrase!
                    if rms >= 0.0014:
                        idle_hangover = 18
                        vosk_has_Pending = True
                        vosk_chunk, vosk_agc_gain = boost_chunk_for_vosk(samples, rms, vosk_agc_gain)
                    elif idle_hangover > 0:
                        idle_hangover -= 1
                        vosk_agc_gain = max(1.0, vosk_agc_gain * 0.92)
                        vosk_chunk = b"\x00\x00" * CHUNK_SAMPLES
                    else:
                        if vosk_has_Pending:
                            vosk_has_Pending = False
                            vosk_agc_gain = 1.0
                            try:
                                f_obj = json.loads(vosk_rec.FinalResult() or "{}")
                                f_txt = str(f_obj.get("text") or "").strip()
                            except Exception:
                                f_txt = ""
                            reset_vosk()
                            if f_txt and detect_wake_phrase(f_txt) and not is_antigravity_in_use():
                                remainder = strip_wake_phrase(f_txt)
                                mode = "recording"
                                record_source = "wake"
                                record_chunks = list(preroll) if remainder else list(preroll)[-6:]
                                speech_detected = bool(remainder)
                                speech_onset_chunks = 0
                                noise_floor = max(0.002, min(0.025, rms * 0.8))
                                post_wake_chunks = 0
                                silence_chunks = 0
                                peak_rms = rms if remainder else 0.0
                                last_partial = remainder
                                finish_requested = False
                                emit({"type": "listening", "source": "wake"})
                                if remainder:
                                    emit({"type": "partial", "text": remainder})
                        continue

                    accepted = vosk_rec.AcceptWaveform(vosk_chunk)
                    if accepted:
                        obj = json.loads(vosk_rec.Result() or "{}")
                        txt = str(obj.get("text") or "").strip()
                        if idle_hangover == 0:
                            vosk_has_Pending = False
                            reset_vosk()
                    else:
                        obj = json.loads(vosk_rec.PartialResult() or "{}")
                        txt = str(obj.get("partial") or "").strip()
                        if idle_hangover == 0 and vosk_has_Pending:
                            vosk_has_Pending = False
                            try:
                                f_obj = json.loads(vosk_rec.FinalResult() or "{}")
                                f_txt = str(f_obj.get("text") or "").strip()
                                if f_txt:
                                    txt = f_txt
                            except Exception:
                                pass
                            reset_vosk()

                    if txt and detect_wake_phrase(txt):
                        if is_antigravity_in_use():
                            vosk_has_Pending = False
                            reset_vosk()
                            preroll.clear()
                            continue
                        remainder = strip_wake_phrase(txt)
                        vosk_has_Pending = False
                        vosk_agc_gain = 1.0
                        reset_vosk()
                        mode = "recording"
                        record_source = "wake"
                        record_chunks = list(preroll) if remainder else list(preroll)[-6:]
                        speech_detected = bool(remainder)
                        speech_onset_chunks = 0
                        noise_floor = max(0.004, min(0.025, rms * 0.65))
                        post_wake_chunks = 0
                        silence_chunks = 0
                        peak_rms = rms if remainder else 0.0
                        last_partial = remainder
                        finish_requested = False
                        emit({"type": "listening", "source": "wake"})
                        if remainder:
                            emit({"type": "partial", "text": remainder})
                else:
                    preroll.append(chunk)
                    is_live_turn = live_mode or record_source == "live"
                    if is_live_turn and not speech_detected and speech_onset_chunks == 0 and not last_partial:
                        # Keep a rolling 1.2s pre-speech window during Live Voice idle wait so
                        # pausing to think never accumulates dead silence or hits the 22s cap.
                        record_chunks.append(chunk)
                        if len(record_chunks) > 12:
                            del record_chunks[:-12]
                    else:
                        record_chunks.append(chunk)
                    if rms > peak_rms:
                        peak_rms = rms
                    emit({"type": "level", "rms": round(min(1.0, rms * 14.0), 3)})

                    if vosk_rec is not None:
                        rec_chunk, vosk_agc_gain = boost_chunk_for_vosk(samples, rms, vosk_agc_gain)
                        accepted = vosk_rec.AcceptWaveform(rec_chunk)
                        if accepted:
                            obj = json.loads(vosk_rec.Result() or "{}")
                            p_txt = str(obj.get("text") or "").strip()
                        else:
                            obj = json.loads(vosk_rec.PartialResult() or "{}")
                            p_txt = str(obj.get("partial") or "").strip()
                        cleaned_partial = (
                            strip_wake_phrase(p_txt)
                            if (record_source == "wake" or detect_wake_phrase(p_txt))
                            else p_txt
                        )
                        if cleaned_partial and cleaned_partial != last_partial:
                            last_partial = cleaned_partial
                            emit({"type": "partial", "text": cleaned_partial})

                    if record_source == "wake":
                        post_wake_chunks += 1
                        if last_partial:
                            speech_detected = True
                    mic_tuning = qa_memory.get_mic_tuning(mic_source, voice_profile)
                    if record_source in ("manual", "live") or post_wake_chunks >= 6:
                        speech_thresh = max(mic_tuning["onset_threshold"], min(0.035, noise_floor * 2.4))
                        if rms >= speech_thresh:
                            speech_onset_chunks += 1
                            if speech_onset_chunks >= 2 or rms >= max(0.03, speech_thresh * 2.0):
                                speech_detected = True
                            silence_chunks = 0
                        else:
                            speech_onset_chunks = 0
                            if not speech_detected:
                                noise_floor = noise_floor * 0.85 + rms * 0.15
                            silence_chunks += 1

                    # Drain finish/cancel mid-buffer immediately.
                    try:
                        pending = cmd_queue.get_nowait()
                        if pending is None:
                            running = False
                            break
                        handle_command(pending)
                    except queue.Empty:
                        pass

                    if mode != "recording":
                        break

                    max_chunks = 340 if is_live_turn else 220
                    base_silence = max(7, int(mic_tuning["silence_chunks"]))
                    silence_limit = max(11, base_silence) if record_source == "wake" else base_silence
                    if finish_requested or (speech_detected and silence_chunks >= silence_limit) or (speech_detected and len(record_chunks) >= max_chunks) or (not is_live_turn and len(record_chunks) >= max_chunks):
                        finalize_recording()
                        break

                    if not is_live_turn and not speech_detected and len(record_chunks) >= 75:
                        mode = "idle"
                        record_chunks = []
                        speech_onset_chunks = 0
                        noise_floor = 0.004
                        peak_rms = 0.0
                        last_partial = ""
                        reset_vosk()
                        emit({"type": "listening_stopped", "reason": "timeout"})
                        ensure_audio_state()
                        break
    finally:
        stop_ffmpeg(ffmpeg_proc)
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description="Quick Agent local voice daemon")
    parser.add_argument("--daemon", action="store_true", help="Run persistent JSONL voice daemon")
    parser.add_argument("--wake-enabled", default="true", help="Initial wake-word state (true/false)")
    args = parser.parse_args()

    if not args.daemon:
        parser.error("Use --daemon to start the voice daemon.")
    return run_daemon(_parse_bool(args.wake_enabled))


if __name__ == "__main__":
    raise SystemExit(main())

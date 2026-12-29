#!/usr/bin/env python3
"""Local wake-word detection, voice transcription, and UI control daemon for Quick Agent.

Uses streaming Vosk (EN/DE/IT) for low-CPU native wake-word detection ("Hey Agent",
"Hello Assistant", "Okay Agent", "Hallo Agent", "Hallo Assistent", "Servus Agent",
"Moin Agent", "Guten Tag Agent", "Ciao Agente", "Ehi Agente", "Salve Agente",
"Ciao Assistente", "Ciao Gemini", "Hallo Gemini", "Hey Antigravity", "Ciao Antigravity")
and local Faster-Whisper (large-v3-turbo multilingual) for fluent English, Italian,
and German transcription. Communicates over line-delimited JSON on stdin/stdout.
"""

from __future__ import annotations

import argparse
from collections import deque
import ctypes
import gc
import importlib.util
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

_WAKE_GREETING = (
    # EN + IT (ehi/ei/ciao/salve/buongiorno/ok) + DE (hallo/hei/ey/servus/moin/na/guten tag) incl. common
    # Vosk spellings of "hey" in each language model.
    r"(?:hey+|hay|hei|heya|hi|hello|ehi|ehy|ei|ey|hai|aye|ay|ciao|salve|buongiorno|buonasera|hallo|hallöchen|"
    r"servus|moin|guten\s+(?:tag|morgen|abend)|okay|okey|ok|yo)"
)
_WAKE_TARGET = (
    # Agent: EN "agent", IT "agente" (a-GEN-te), DE "Agent"/"Ägent"/"Agenten", plus common Vosk mis-hearings.
    r"(?:agent|agente|agenten|ägent|agend|agent[ei]|aged|ages|aging|ancient|eigent|egent|ajent|adgent|a\s+gente|a\s+gent|"
    # Gemini: EN "jemini"/"jiminy"/"germany", IT "gemini/geminai", DE "gemini".
    r"gemini|geminai|jemini|jiminy|jimini|germany|gemin[iy]|gi\s*mini|gè\s*mini|ge\s+mini|gem\s+in\s+i|"
    # Antigravity: IT "antigravità", DE "Antigravitation".
    r"antigravity|anti\s*gravity|antigravit[àa]|anti\s*gravit[àa]|antigravitation|anti\s*gravitation|"
    r"assistant|assistent|assistente|assistenten|jarvis|computer|rechner)"
)
WAKE_GREETING_PREFIX_RE = re.compile(
    rf"\b{_WAKE_GREETING}\b",
    re.IGNORECASE,
)

WAKE_HANGOVER_CHUNKS = 4           # 400ms trailing silence before FinalResult() flush
WAKE_GREETING_HANGOVER_CHUNKS = 3  # 300ms pause tolerance after greeting so "Ciao … Agente" / "Hallo … Agent" isn't split
WAKE_MAX_ACTIVE_CHUNKS = 45        # 4.5s max continuous non-wake speech before lattice reset
WAKE_PREROLL_ONSET_CHUNKS = 4      # 400ms pre-onset audio fed to Vosk so leading "H"/"Ci"/"Ha" isn't clipped
WAKE_VERIFY_RING_CHUNKS = 28       # 2.8s audio ring buffer for fast Stage-2 CUDA Whisper verification
WAKE_VERIFY_COOLDOWN_S = 0.35      # Cooldown after a rejected final grammar candidate to avoid redundant GPU checks
WAKE_PARTIAL_VERIFY_INTERVAL_S = 0.20  # Throttle partial Stage-2 re-checks without wiping preroll
STREAM_STALL_TIMEOUT_S = 2.0       # Restart ffmpeg & re-probe mic if PipeWire unlinks stream (0 bytes for >=2.0s)
WAKE_GRAMMAR_MIN_WORD_CONF = 0.38
WAKE_GRAMMAR_MIN_AVG_CONF = 0.55
WAKE_GRAMMAR_FALLBACK_AVG_CONF = 0.72
WAKE_VERIFY_PROMPT = (
    "Hey Agent, Okay Agent, OK Agent, Quick Agent, Hey Gemini, Okay Gemini, "
    "Hey Antigravity, Hey Assistant, Hallo Agent, Hallo Assistent, Servus Agent, "
    "Moin Agent, Guten Tag Agent, Hallo Gemini, Ciao Agente, Ehi Agente, "
    "Salve Agente, Ciao Assistente, Ciao Gemini, Ciao Antigravity."
)
WAKE_VERIFY_PROMPTS_BY_LANG: dict[str, str] = {
    "en": "Hey Agent, Okay Agent, OK Agent, Quick Agent, Hey Gemini, Okay Gemini, Hey Antigravity, Hey Assistant.",
    "de": "Hallo Agent, Hey Agent, Servus Agent, Moin Agent, Guten Tag Agent, Hallo Assistent, Hallo Gemini, Okay Agent.",
    "it": "Ciao Agente, Ehi Agente, Salve Agente, Buongiorno Agente, Ok Agente, Ciao Assistente, Ciao Gemini, Ciao Antigravity.",
}
WAKE_GRAMMAR_PHRASES: dict[str, tuple[str, ...]] = {
    "en": (
        "hey agent",
        "hay agent",
        "hi agent",
        "hello agent",
        "okay agent",
        "ok agent",
        "quick agent",
        "hey gemini",
        "hi gemini",
        "hello gemini",
        "okay gemini",
        "ok gemini",
        "hey anti gravity",
        "okay anti gravity",
        "hey assistant",
        "hello assistant",
        "okay assistant",
        "ok assistant",
        "hey jarvis",
        "hey computer",
        "agent",
        "[unk]",
    ),
    "de": (
        "hallo agent",
        "hey agent",
        "hei agent",
        "servus agent",
        "moin agent",
        "guten tag agent",
        "guten morgen agent",
        "okay agent",
        "ok agent",
        "schneller agent",
        "hallo assistent",
        "hey assistent",
        "okay assistent",
        "guten tag assistent",
        "hallo gemini",
        "hey gemini",
        "okay gemini",
        "hallo anti gravity",
        "hey anti gravity",
        "agent",
        "[unk]",
    ),
    "it": (
        "ciao agente",
        "ehi agente",
        "ei agente",
        "salve agente",
        "buongiorno agente",
        "ok agente",
        "okay agente",
        "agente rapido",
        "agente veloce",
        "ciao assistente",
        "ehi assistente",
        "salve assistente",
        "ciao gemini",
        "ehi gemini",
        "salve gemini",
        "ciao anti gravity",
        "ehi anti gravity",
        "agente",
        "[unk]",
    ),
}
_WAKE_CORE = (
    r"(?:"
    rf"{_WAKE_GREETING}(?:\s*[,.:;!?-]\s*|\s+)(?:(?:quick|di|il|der|mein|mio|mia)(?:\s*[,.:;!?-]\s*|\s+))?{_WAKE_TARGET}"
    r"|(?:okay|ok)\s+(?:a\s+)?gente"
    r"|hai\s+gi[àa]\s+mini"
    r"|o\s+gemini"
    r"|quick\s+agent"
    r"|agente\s+rapido"
    r"|agente\s+veloce"
    r"|schnell\s*agent"
    r"|schneller\s+agent"
    r"|(?:lieber|liebe)\s+agent"
    r"|caro\s+agente"
    r")"
)
WAKE_REGEX = re.compile(
    rf"^\s*(?:(?:please|bitte|per\s+favore|per\s+piacere)\s+)?{_WAKE_CORE}\b[\s,.:;!?-]*",
    re.IGNORECASE,
)
WAKE_ANYWHERE_REGEX = re.compile(
    rf"\b{_WAKE_CORE}\b",
    re.IGNORECASE,
)

SILENCE_HALLUCINATIONS = {
    "you",
    "thank you",
    "thanks for watching",
    "bye",
    "subtitles by the amara.org community",
    # Italian silence hallucinations
    "grazie",
    "grazie mille",
    "grazie per la visione",
    "grazie per aver guardato",
    "sottotitoli creati dalla comunità amara.org",
    "sottotitoli di amara.org",
    # German silence hallucinations
    "danke",
    "vielen dank",
    "danke fürs zuschauen",
    "vielen dank fürs zuschauen",
    "untertitel der amara.org-community",
    "untertitel von amara.org",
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
        # Italian
        "ferma",
        "fermati",
        "basta",
        "annulla",
        "interrompi",
        "smetti di parlare",
        "silenzio",
        "zitto",
        # German
        "stopp",
        "abbrechen",
        "aufhören",
        "hör auf",
        "halt an",
        "ruhe",
        "sei leise",
        "nicht mehr sprechen",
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
        # Italian
        "chiudi",
        "chiudi pannello",
        "chiudi finestra",
        "chiudi agente",
        "nascondi",
        "lascia perdere",
        "non importa",
        # German
        "schließen",
        "schließe",
        "fenster schließen",
        "panel schließen",
        "agent schließen",
        "ausblenden",
        "egal",
        "vergiss es",
    },
    "open": {
        "open",
        "open box",
        "open panel",
        "open agent",
        "open quick agent",
        "show agent",
        # Italian
        "apri",
        "apri pannello",
        "apri agente",
        "mostra agente",
        # German
        "öffnen",
        "öffne",
        "panel öffnen",
        "agent öffnen",
        "agent anzeigen",
    },
    "new_chat": {
        "new chat",
        "new conversation",
        "clear chat",
        "clear conversation",
        "reset chat",
        "start over",
        # Italian
        "nuova chat",
        "nuova conversazione",
        "pulisci chat",
        "cancella chat",
        "ricomincia",
        # German
        "neuer chat",
        "neues gespräch",
        "neue unterhaltung",
        "chat leeren",
        "chat zurücksetzen",
        "neu anfangen",
    },
    "copy": {
        "copy",
        "copy that",
        "copy answer",
        "copy response",
        "copy last answer",
        # Italian
        "copia",
        "copia risposta",
        "copia ultima risposta",
        # German
        "kopieren",
        "kopiere",
        "antwort kopieren",
        "letzte antwort kopieren",
    },
    "speak_last": {
        "read that",
        "read it",
        "read answer",
        "speak that",
        "say that again",
        "repeat that",
        # Italian
        "leggi",
        "leggilo",
        "leggi la risposta",
        "ripeti",
        # German
        "vorlesen",
        "lies das vor",
        "antwort vorlesen",
        "wiederholen",
    },
    "open_terminal": {
        "open in terminal",
        "continue in terminal",
        "open terminal",
        "launch terminal",
        # Italian
        "apri nel terminale",
        "continua nel terminale",
        "apri terminale",
        # German
        "im terminal öffnen",
        "im terminal fortsetzen",
        "terminal öffnen",
    },
    "disable_wake": {
        "stop listening",
        "pause listening",
        "disable wake word",
        "pause wake word",
        "turn off voice activation",
        # Italian
        "smetti di ascoltare",
        "disattiva parola di attivazione",
        "metti in pausa ascolto",
        # German
        "nicht mehr zuhören",
        "aktivierungswort deaktivieren",
        "zuhören pausieren",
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
        # Italian
        "modalità live",
        "avvia live",
        "avvia modalità live",
        "inizia conversazione",
        "conversazione live",
        "voce live",
        # German
        "live modus",
        "livemodus",
        "live starten",
        "live modus starten",
        "gespräch starten",
        "live gespräch",
        "freisprechmodus",
    },
    "live_off": {
        "end call",
        "end live mode",
        "stop live mode",
        "exit live mode",
        "hang up",
        "bye",
        "goodbye",
        # Italian
        "chiudi chiamata",
        "termina chiamata",
        "esci dalla modalità live",
        "ferma modalità live",
        "riaggancia",
        "arrivederci",
        # German
        "anruf beenden",
        "live modus beenden",
        "auflegen",
        "tschüss",
        "auf wiedersehen",
    },
}

SWITCH_MODEL_RE = re.compile(
    r"^(?:switch|change|set)\s+(?:model\s+)?to\s+((?:auto|neon|carbon|helium|hydrogen|claude|sonnet|opus|ollama)(?:\s+(?:low|medium|high|xhigh))?)$"
    r"|^use\s+((?:auto|neon|carbon|helium|hydrogen|claude|sonnet|opus|ollama)(?:\s+(?:low|medium|high|xhigh))?)(?:\s+model)?$"
    r"|^(?:passa|cambia(?:\s+modello)?)\s+a\s+((?:auto|neon|carbon|helium|hydrogen|claude|sonnet|opus|ollama)(?:\s+(?:low|medium|high|xhigh))?)$"
    r"|^usa\s+(?:il\s+modello\s+)?((?:auto|neon|carbon|helium|hydrogen|claude|sonnet|opus|ollama)(?:\s+(?:low|medium|high|xhigh))?)$"
    r"|^(?:wechsle|wechsel|schalte)(?:\s+modell)?\s+(?:zu|auf)\s+((?:auto|neon|carbon|helium|hydrogen|claude|sonnet|opus|ollama)(?:\s+(?:low|medium|high|xhigh))?)$"
    r"|^(?:nutze|benutze|verwende)\s+(?:das\s+modell\s+)?((?:auto|neon|carbon|helium|hydrogen|claude|sonnet|opus|ollama)(?:\s+(?:low|medium|high|xhigh))?)$"
)
LIVE_MODE_INTENT_RE = re.compile(
    r"^(?:(?:please|bitte|per\s+favore)\s+)?"
    r"(?:(?:start|open|launch|begin|enter|turn\s+on|enable|switch\s+to)\s+"
    r"(?:a\s+|the\s+)?(?:gemini\s+)?(?:live\s+(?:voice|chat|mode|conversation|call|session)|voice\s+conversation|hands[-\s]?free\s+mode)"
    r"|(?:avvia|inizia|apri|attiva|passa\s+alla)\s+(?:la\s+|una\s+)?(?:modalit[àa]\s+live|conversazione\s+(?:live|vocale)|voce\s+live)"
    r"|(?:starte|öffne|aktiviere|wechsle\s+in\s+den)\s+(?:den\s+|ein\s+)?(?:live[-\s]?(?:modus|gespräch|chat|stimme)|sprachgespräch|freisprechmodus))$"
)

NON_WORD_RE = re.compile(r"[^\w\s]")
MULTI_SPACE_RE = re.compile(r"\s+")

LIVE_CAPTIONS_DIR = Path.home() / ".local/state/quickshell/user/live-captions"
VENV_PYTHON = LIVE_CAPTIONS_DIR / "venv/bin/python"
VOSK_MODELS_ROOT = LIVE_CAPTIONS_DIR / "models/vosk"
VOSK_MODEL_DIR = VOSK_MODELS_ROOT / "en"
VOSK_WAKE_LANGS: tuple[str, ...] = ("en", "de", "it")
WHISPER_FINETUNED_DIR = LIVE_CAPTIONS_DIR / "models/finetuned-whisper-ct2"
WHISPER_TURBO_DIR = LIVE_CAPTIONS_DIR / "models/large-v3-turbo"
WHISPER_DISTIL_DIR = LIVE_CAPTIONS_DIR / "models/distil-large-v3"
WHISPER_SMALL_DIR = LIVE_CAPTIONS_DIR / "models/small"
WHISPER_BASE_DIR = LIVE_CAPTIONS_DIR / "models/base"
WHISPER_TINY_DIR = LIVE_CAPTIONS_DIR / "models/tiny"
WHISPER_HF_SMALL_GLOB = Path.home() / ".cache/huggingface/hub/models--Systran--faster-whisper-small/snapshots"

WHISPER_INITIAL_PROMPT = (
    "Hey Agent, Quick Agent, Hallo Agent, Hallo Assistent, Servus Agent, Moin Agent, "
    "Guten Tag Agent, Ciao Agente, Ehi Agente, Salve Agente, Ciao Assistente, "
    "Ciao Gemini, Hallo Gemini, Hey Antigravity, Ciao Antigravity, Antigravity, Jev, "
    "Hyprland, Quickshell, Brave, Dolphin, Kitty, terminal, settings, workspace, "
    "terminale, impostazioni, finestra, schermo, volume, silenzio, "
    "Terminal, Einstellungen, Fenster, Bildschirm, Lautstärke, stumm, "
    "YouTube, Spotify, IBKR, NORD, VFD."
)


def _is_valid_whisper_dir(path: Path | None) -> bool:
    return path is not None and path.is_dir() and (path / "model.bin").is_file()


def resolve_whisper_model_path() -> Path | None:
    """Return the highest-quality locally installed Faster-Whisper model directory.

    Prefers a user-specific fine-tuned CTranslate2 model when valid (`model.bin` present)
    and falls back cleanly to stock `large-v3-turbo` / smaller local models.
    """
    candidates: list[Path | None] = [
        WHISPER_FINETUNED_DIR,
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


def build_wake_grammar(lang: str) -> str:
    """Return a JSON phrase-grammar string for a Vosk wake-word spotter."""
    phrases = WAKE_GRAMMAR_PHRASES.get(str(lang or "").lower(), WAKE_GRAMMAR_PHRASES["en"])
    return json.dumps(list(phrases), ensure_ascii=False)


WAKE_BARE_TARGETS = frozenset({
    "agent",
    "agente",
    "agenten",
    "gemini",
    "assistant",
    "assistent",
    "assistente",
    "jarvis",
})


def extract_grammar_wake_match(
    result_obj: dict[str, Any] | None,
    *,
    is_partial: bool = False,
    min_word_conf: float = WAKE_GRAMMAR_MIN_WORD_CONF,
    min_avg_conf: float = WAKE_GRAMMAR_MIN_AVG_CONF,
    allow_bare_target: bool = False,
) -> tuple[str, float] | None:
    """Extract a wake phrase and confidence from a Vosk grammar result/partial JSON dict.

    Strips `[unk]` tokens before matching `WAKE_ANYWHERE_REGEX` and filters out low-confidence
    acoustic guesses using Vosk word confidence metadata when available. When
    `allow_bare_target=True` (only safe when Stage-2 CUDA Whisper verifies the full audio),
    a high-confidence bare wake target (e.g. `"agent"` when soft `"hey"` was absorbed) is also
    forwarded for verification.
    """
    if not isinstance(result_obj, dict):
        return None
    raw_text = str(result_obj.get("partial" if is_partial else "text") or "").strip()
    if not raw_text:
        return None
    tokens = [tok for tok in raw_text.split() if tok and tok.lower() != "[unk]"]
    if not tokens:
        return None
    cleaned = " ".join(tokens)
    match = WAKE_ANYWHERE_REGEX.search(cleaned)
    bare_target_hit = False
    if not match:
        if allow_bare_target:
            bare_tokens = [
                NON_WORD_RE.sub("", t.lower()) for t in tokens if NON_WORD_RE.sub("", t.lower()) in WAKE_BARE_TARGETS
            ]
            if bare_tokens:
                matched_tokens = {bare_tokens[0]}
                bare_target_hit = True
            else:
                return None
        else:
            return None
    else:
        matched_tokens = set(NON_WORD_RE.sub("", match.group(0).lower()).split())

    words_meta = result_obj.get("partial_result" if is_partial else "result")
    confs: list[float] = []
    if isinstance(words_meta, list):
        for item in words_meta:
            if not isinstance(item, dict):
                continue
            w = NON_WORD_RE.sub("", str(item.get("word") or "").lower()).strip()
            if not w or w == "unk":
                continue
            if w in matched_tokens and isinstance(item.get("conf"), (int, float)):
                confs.append(float(item["conf"]))
    if confs:
        avg_conf = sum(confs) / len(confs)
        low_conf = min(confs)
        req_word = max(min_word_conf, 0.85) if bare_target_hit else min_word_conf
        req_avg = max(min_avg_conf, 0.85) if bare_target_hit else min_avg_conf
        if low_conf < req_word or avg_conf < req_avg:
            return None
        return (cleaned, avg_conf)
    if bare_target_hit:
        return None
    return (cleaned, 0.0)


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
        target = next((g for g in match.groups() if g), "")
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
    # Italian
    "ferma",
    "fermati",
    "aspetta",
    "basta",
    "annulla",
    "silenzio",
    "ciao agente",
    "ehi agente",
    "salve agente",
    "ciao assistente",
    "ciao gemini",
    # German
    "stopp",
    "warte",
    "halt",
    "abbrechen",
    "ruhe",
    "genug",
    "hallo agent",
    "hallo assistent",
    "servus agent",
    "moin agent",
    "hallo gemini",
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


def find_active_le_audio_source(bt_sources: list[str], cards: list[dict[str, Any]] | None = None) -> str:
    """Return an active LE Audio (bap-duplex / bap-source) bluez_input source without switching profiles.

    Unlike Classic Bluetooth (which drops A2DP -> 16 kHz HFP when bluez_input opens),
    an already-active BAP LE Audio duplex profile streams 48 kHz stereo + 32 kHz mic
    simultaneously with zero compression and zero profile transitions.
    """
    if not bt_sources:
        return ""
    if cards is None:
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
            cards = json.loads(cards_res.stdout)
        except Exception:
            return ""
    for card in cards:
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

    # Fetch card metadata at most once per probe when either check needs it.
    cards_cache: list[dict[str, Any]] | None = None
    need_cards = bool(non_bt_sources) or (not allow_bluetooth and bool(bt_sources))
    if need_cards:
        try:
            cards_json = subprocess.run(
                ["pactl", "-f", "json", "list", "cards"],
                capture_output=True,
                text=True,
                timeout=2.0,
                check=False,
            )
            if cards_json.returncode == 0 and cards_json.stdout.strip():
                parsed = json.loads(cards_json.stdout)
                if isinstance(parsed, list):
                    cards_cache = parsed
        except Exception:
            cards_cache = None

    # Check if any physical non-Bluetooth mic port is actually plugged in (not 'not available').
    if non_bt_sources and cards_cache:
        for card in cards_cache:
            for port in (card.get("ports") or {}).values():
                if (
                    port.get("direction") == "Input"
                    and port.get("availability") == "available"
                    and not str(card.get("name") or "").startswith("bluez_")
                ):
                    return non_bt_sources[0]

    if not allow_bluetooth:
        # Never grab Classic Bluetooth mics during idle wake-word listening (which would force
        # A2DP -> 16 kHz mono HFP). However, if an LE Audio card is already in Hi-Fi bap-duplex,
        # its bluez_input runs simultaneously alongside 48 kHz stereo output with zero compression.
        return find_active_le_audio_source(bt_sources, cards=cards_cache)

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


def compute_wake_gate(
    idle_noise_floor: float,
    *,
    min_gate: float = 0.0005,
    max_gate: float = 0.0026,
) -> float:
    """Adaptive RMS gate for wake-word speech onset.

    Drops low in quiet rooms/headsets for soft speech sensitivity, while rising in noisier
    rooms so steady fan/ambient hum never keeps the Vosk hangover open.
    """
    lo = max(0.0002, float(min_gate))
    hi = max(lo, float(max_gate))
    return max(lo, min(hi, float(idle_noise_floor) * 1.4))


def order_wake_recognizers(
    recs: dict[str, Any],
    preferred_langs: list[str] | None = None,
) -> list[tuple[str, Any]]:
    """Order language wake recognizers so the user's most frequent languages check first."""
    ordered: list[tuple[str, Any]] = []
    seen: set[str] = set()
    for lang in (preferred_langs or []):
        code = str(lang or "").strip().lower()[:2]
        if code in recs and code not in seen:
            ordered.append((code, recs[code]))
            seen.add(code)
    for code, rec in recs.items():
        if code not in seen:
            ordered.append((code, rec))
            seen.add(code)
    return ordered


def pick_best_wake_match(
    candidates: list[tuple[str, str, float, bool]],
) -> tuple[str, str, float, bool] | None:
    """Select the strongest wake match across EN/DE/IT recognizers.

    Full greeting+target phrases (`detect_wake_phrase(txt) == True`, e.g. 'ciao agente',
    'hallo agent', 'hey agent') always outrank bare single-word target hits ('agent'),
    and ties break by highest recognizer confidence so English never shadows Italian/German.
    """
    if not candidates:
        return None
    return max(
        candidates,
        key=lambda item: (
            1 if detect_wake_phrase(item[1]) else 0,
            round(float(item[2] or 0.0), 4),
            0 if item[3] else 1,
        ),
    )


def is_audio_stream_stalled(
    last_data_at: float,
    now_mono: float,
    timeout_s: float = STREAM_STALL_TIMEOUT_S,
) -> bool:
    """Return True when an open ffmpeg/PipeWire capture stream has delivered 0 bytes for >= timeout_s."""
    if last_data_at <= 0.0:
        return False
    return (now_mono - last_data_at) >= max(0.5, float(timeout_s))


def build_whisper_transcribe_kwargs(
    mic_source: str,
    profile: dict[str, Any],
    *,
    beam_size: int = 5,
    vad_filter: bool = True,
    language: str | None = None,
) -> dict[str, Any]:
    """Build adaptive Faster-Whisper decode kwargs from learned per-mic VAD and user vocabulary."""
    tuning = qa_memory.get_whisper_tuning(mic_source, profile)
    prompt = qa_memory.build_whisper_prompt(profile)
    kwargs: dict[str, Any] = {
        "beam_size": int(beam_size),
        "best_of": int(beam_size),
        "temperature": (0.0, 0.2),
        "vad_filter": bool(vad_filter),
        "condition_on_previous_text": False,
        "no_speech_threshold": float(tuning["no_speech_threshold"]),
        "initial_prompt": prompt,
        "language": language,
    }
    if vad_filter:
        kwargs["vad_parameters"] = {
            "threshold": float(tuning["vad_threshold"]),
            "min_speech_duration_ms": int(tuning["min_speech_duration_ms"]),
            "min_silence_duration_ms": int(tuning["min_silence_duration_ms"]),
            "speech_pad_ms": int(tuning["speech_pad_ms"]),
        }
    hotwords = str(tuning.get("hotwords") or "").strip()
    if hotwords:
        kwargs["hotwords"] = hotwords
    return kwargs


def boost_chunk_for_vosk(samples_f32: Any, rms: float, prev_gain: float) -> tuple[bytes, float]:
    """Fast-attack, peak-safe AGC that lifts soft headset/distant speech toward -17 dBFS (0.14 RMS) for Kaldi/Vosk."""
    import numpy as np

    if rms >= 0.0004:
        target = min(24.0, max(1.0, 0.14 / max(rms, 1e-4)))
        alpha = 0.85 if target > prev_gain else 0.35
        gain = (1.0 - alpha) * prev_gain + alpha * target
        peak = float(np.max(np.abs(samples_f32))) if len(samples_f32) > 0 else 0.0
        if peak > 1e-4:
            # Cap gain before plosive clipping while keeping soft speech fully amplified.
            gain = min(gain, max(1.0, 0.92 / peak))
    else:
        gain = max(1.0, prev_gain * 0.90)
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
            "-fflags",
            "nobuffer",
            "-f",
            "pulse",
            "-sample_rate",
            str(SAMPLE_RATE),
            "-channels",
            "1",
            "-fragment_size",
            str(CHUNK_BYTES // 2),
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
    if all(importlib.util.find_spec(mod) is not None for mod in ("vosk", "faster_whisper", "numpy")):
        return

    if VENV_PYTHON.is_file() and os.access(VENV_PYTHON, os.X_OK):
        if Path(sys.executable).absolute() != VENV_PYTHON.absolute():
            os.execv(str(VENV_PYTHON), [str(VENV_PYTHON), "-u", *sys.argv])


def run_daemon(initial_wake_enabled: bool) -> int:
    _ensure_venv_if_needed()

    _np_mod: Any = None

    def _get_np() -> Any:
        nonlocal _np_mod
        if _np_mod is None:
            import numpy as _np
            _np_mod = _np
        return _np_mod

    running = True
    loop_wake = threading.Event()

    def _on_signal(_signum: int, _frame: Any) -> None:
        nonlocal running
        running = False
        loop_wake.set()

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
                    loop_wake.set()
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
                    loop_wake.set()
        except Exception:
            cmd_queue.put(None)
            running = False
            loop_wake.set()

    reader_thread = threading.Thread(target=stdin_reader, name="qa-voice-stdin", daemon=True)
    reader_thread.start()

    vosk_models: dict[str, Any] = {}
    vosk_recs: dict[str, Any] = {}
    vosk_wake_recs: dict[str, Any] = {}
    vosk_rec = None
    whisper_model = None
    whisper_device = "cpu"
    whisper_model_name = ""
    whisper_lock = threading.Lock()

    available_vosk_langs = sorted(
        lang for lang in VOSK_WAKE_LANGS if (VOSK_MODELS_ROOT / lang).is_dir()
    )

    def _malloc_trim() -> None:
        try:
            ctypes.CDLL("libc.so.6").malloc_trim(0)
        except Exception:
            pass

    def ensure_vosk_wake() -> bool:
        if vosk_wake_recs:
            return True
        if not available_vosk_langs:
            return False
        try:
            from vosk import KaldiRecognizer, Model, SetLogLevel

            SetLogLevel(-1)
            for lang in available_vosk_langs:
                lang_dir = VOSK_MODELS_ROOT / lang
                if not lang_dir.is_dir():
                    continue
                try:
                    m = vosk_models.get(lang)
                    if m is None:
                        m = Model(str(lang_dir))
                        vosk_models[lang] = m
                    if lang not in vosk_wake_recs:
                        # Dedicated constrained phrase-grammar spotter for ~6x faster, higher-recall wake detection.
                        w_rec = KaldiRecognizer(m, SAMPLE_RATE, build_wake_grammar(lang))
                        w_rec.SetWords(True)
                        w_rec.SetPartialWords(True)
                        vosk_wake_recs[lang] = w_rec
                except Exception as exc:
                    emit({"type": "voice_error", "message": f"Failed to load Vosk {lang.upper()}: {exc}"})
            return bool(vosk_wake_recs)
        except Exception as exc:
            emit({"type": "voice_error", "message": f"Failed to load Vosk: {exc}"})
            return False

    def ensure_vosk_full(pref_lang: str = "") -> bool:
        nonlocal vosk_rec
        if not vosk_models and not ensure_vosk_wake():
            return False
        try:
            from vosk import KaldiRecognizer

            targets: list[str]
            if pref_lang and pref_lang in vosk_models:
                targets = [pref_lang]
                if "en" in vosk_models and "en" not in targets:
                    targets.append("en")
            else:
                targets = list(vosk_models.keys())
            for lang in targets:
                if lang not in vosk_recs:
                    vosk_recs[lang] = KaldiRecognizer(vosk_models[lang], SAMPLE_RATE)
            vosk_rec = (
                vosk_recs.get(pref_lang)
                or vosk_recs.get("en")
                or next(iter(vosk_recs.values()), None)
            )
            return bool(vosk_recs)
        except Exception as exc:
            emit({"type": "voice_error", "message": f"Failed to init Vosk recognizer: {exc}"})
            return False

    def unload_vosk_if_idle() -> None:
        nonlocal vosk_rec
        if not vosk_models and not vosk_recs and not vosk_wake_recs:
            return
        vosk_recs.clear()
        vosk_wake_recs.clear()
        vosk_models.clear()
        vosk_rec = None
        gc.collect()
        _malloc_trim()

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
        for rec in vosk_recs.values():
            try:
                rec.Reset()
            except Exception:
                pass
        for rec in vosk_wake_recs.values():
            try:
                rec.Reset()
            except Exception:
                pass

    def verify_wake_candidate(
        candidate_text: str,
        candidate_lang: str,
        candidate_conf: float,
        audio_chunks: list[bytes],
        *,
        verify_prompt: str | None = None,
    ) -> tuple[bool, str, str, float | None]:
        """Stage-2 verification of a fast Vosk grammar wake candidate.

        Combines enrolled speaker verification (neural ONNX first, spectral fallback) with
        already-warmed CUDA Faster-Whisper (~100ms, max_new_tokens=24) for near-zero false
        positives across EN/DE/IT. Falls back to speaker-adjusted grammar confidence scoring
        during initial warmup or on CPU-only systems.
        """
        prof = refresh_profile_if_changed()
        audio_f32 = None
        clip_peak = 0.0
        spk_gate: dict[str, Any] = {"enrolled": False, "accepted": True, "similarity": None, "conf_delta": 0.0}
        if len(audio_chunks) >= 3:
            raw_audio = b"".join(audio_chunks[-WAKE_VERIFY_RING_CHUNKS:])
            if len(raw_audio) >= CHUNK_BYTES * 3:
                try:
                    np = _get_np()
                    pcm_int16 = np.frombuffer(raw_audio, dtype=np.int16)
                    raw_f32 = pcm_int16.astype(np.float32) / 32768.0
                    clip_peak = float(np.sqrt(np.mean(raw_f32 * raw_f32)))
                    audio_f32 = preprocess_audio(raw_f32)
                    spk_gate = qa_memory.evaluate_wake_speaker_gate(audio_f32, prof, peak_rms=clip_peak)
                except Exception:
                    audio_f32 = None

        spk_sim = spk_gate.get("similarity")
        if spk_gate.get("enrolled") and not spk_gate.get("accepted"):
            return (False, "", candidate_lang, spk_sim)

        if whisper_model is not None and whisper_device == "cuda" and audio_f32 is not None:
            try:
                if whisper_lock.acquire(blocking=False):
                    verify_lang = candidate_lang if candidate_lang in VOSK_WAKE_LANGS else None
                    lang_prompt = WAKE_VERIFY_PROMPTS_BY_LANG.get(
                        verify_lang or "",
                        verify_prompt or WAKE_VERIFY_PROMPT,
                    )
                    verified_txt = ""
                    det_lang = candidate_lang
                    try:
                        for attempt_lang, attempt_prompt in (
                            (verify_lang, lang_prompt),
                            (None, verify_prompt or WAKE_VERIFY_PROMPT),
                        ):
                            segments, info = whisper_model.transcribe(
                                audio_f32,
                                beam_size=1,
                                best_of=1,
                                temperature=0.0,
                                vad_filter=False,
                                condition_on_previous_text=False,
                                no_speech_threshold=0.82,
                                max_new_tokens=24,
                                initial_prompt=attempt_prompt,
                                language=attempt_lang,
                            )
                            txt_try = " ".join(
                                seg.text.strip() for seg in segments if seg.text.strip()
                            ).strip()
                            lang_try = str(getattr(info, "language", "") or attempt_lang or candidate_lang).strip().lower()
                            if txt_try and detect_wake_phrase(txt_try):
                                verified_txt = txt_try
                                det_lang = lang_try or candidate_lang
                                break
                            if attempt_lang is None:
                                break
                    finally:
                        whisper_lock.release()
                    if verified_txt and detect_wake_phrase(verified_txt):
                        return (True, verified_txt, det_lang or candidate_lang, spk_sim)
                    # High-confidence full multi-word Vosk wake phrase + speaker acceptance survives
                    # ultra-short (<1.1s) clips where Whisper's 30s padding occasionally truncates.
                    if detect_wake_phrase(candidate_text) and candidate_conf >= 0.85 and spk_gate.get("accepted", True):
                        return (True, candidate_text, candidate_lang, spk_sim)
                    return (False, "", candidate_lang, spk_sim)
            except Exception:
                pass
        # Fallback when Whisper CUDA isn't warmed up yet or is busy — never accept bare targets unverified.
        req_conf = max(0.58, min(0.84, WAKE_GRAMMAR_FALLBACK_AVG_CONF + float(spk_gate.get("conf_delta") or 0.0)))
        if detect_wake_phrase(candidate_text) and candidate_conf >= req_conf:
            return (True, candidate_text, candidate_lang, spk_sim)
        return (False, "", candidate_lang, spk_sim)

    # Load Vosk immediately (~0.25s) so "Hey Agent" wake-word capture starts right away.
    # Warm up heavy Faster-Whisper (large-v3-turbo CUDA) lazily once a mic is actually available,
    # and unload after prolonged mic absence so idle systems keep VRAM/RAM free.
    whisper_warmup_thread: threading.Thread | None = None
    whisper_idle_unload_s = 180.0
    mic_idle_since = time.monotonic()

    def request_whisper_warmup() -> None:
        nonlocal whisper_warmup_thread
        if whisper_model is not None or whisper_path_preview is None:
            return
        if whisper_warmup_thread is not None and whisper_warmup_thread.is_alive():
            return
        whisper_warmup_thread = threading.Thread(
            target=load_whisper,
            name="qa-whisper-warmup",
            daemon=True,
        )
        whisper_warmup_thread.start()

    def unload_whisper_if_idle() -> None:
        nonlocal whisper_model
        if whisper_model is None:
            return
        if whisper_lock.acquire(blocking=False):
            try:
                if whisper_model is not None:
                    whisper_model = None
                    gc.collect()
                    _malloc_trim()
            finally:
                whisper_lock.release()

    vosk_ready = bool(available_vosk_langs)
    whisper_path_preview = resolve_whisper_model_path()
    whisper_ready = whisper_path_preview is not None
    if whisper_path_preview is not None:
        whisper_model_name = whisper_path_preview.name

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
    preroll: deque[bytes] = deque(maxlen=WAKE_VERIFY_RING_CHUNKS)
    speech_detected = False
    speech_onset_chunks = 0
    silence_chunks = 0
    noise_floor = 0.004
    idle_noise_floor = 0.0005
    post_wake_chunks = 0
    idle_hangover = 0
    wake_active_chunks = 0
    wake_greeting_seen = False
    last_wake_reject_at = 0.0
    last_wake_fp_save_at = 0.0
    last_partial_verify_at = 0.0

    def record_wake_feedback(
        *,
        accepted: bool,
        vosk_conf: float,
        rms: float,
        lang: str,
        phrase: str,
        speaker_sim: float | None = None,
    ) -> None:
        nonlocal last_wake_fp_save_at
        prof_cur = refresh_profile_if_changed()
        qa_memory.record_wake_outcome(
            mic_source,
            accepted=accepted,
            vosk_conf=vosk_conf,
            rms=rms,
            lang=lang,
            phrase=phrase,
            speaker_sim=speaker_sim,
            profile=prof_cur,
        )
        now_mono = time.monotonic()
        if accepted or (now_mono - last_wake_fp_save_at) >= 15.0:
            persist_profile()
            if not accepted:
                last_wake_fp_save_at = now_mono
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
    audio_event_dirty = threading.Event()
    pactl_sub_alive = False
    pactl_sub_proc: subprocess.Popen[str] | None = None

    def pactl_subscribe_watcher() -> None:
        nonlocal pactl_sub_alive, pactl_sub_proc
        while running:
            try:
                proc = subprocess.Popen(
                    ["pactl", "subscribe"],
                    stdout=subprocess.PIPE,
                    stderr=subprocess.DEVNULL,
                    text=True,
                    bufsize=1,
                )
                pactl_sub_proc = proc
                pactl_sub_alive = True
                assert proc.stdout is not None
                for raw_line in proc.stdout:
                    if not running:
                        break
                    low = raw_line.lower()
                    if "source" in low or "card" in low or "server" in low:
                        audio_event_dirty.set()
                        loop_wake.set()
            except Exception:
                pass
            finally:
                pactl_sub_alive = False
                proc_cur = pactl_sub_proc
                pactl_sub_proc = None
                if proc_cur is not None and proc_cur.poll() is None:
                    try:
                        proc_cur.terminate()
                        proc_cur.wait(timeout=0.5)
                    except Exception:
                        try:
                            proc_cur.kill()
                        except Exception:
                            pass
            if running:
                time.sleep(2.0)

    threading.Thread(target=pactl_subscribe_watcher, name="qa-pactl-subscribe", daemon=True).start()
    last_audio_data_at = 0.0
    last_emitted_mic_available: bool | None = None
    last_emitted_mic_source = ""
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
        nonlocal next_idle_source_probe, cached_idle_source, mic_idle_since
        nonlocal bt_capture_active, bt_audio_gen, last_audio_data_at
        nonlocal last_emitted_mic_available, last_emitted_mic_source
        # Keep the mic stream continuously hot during active Live Voice sessions (0ms turn-taking + barge-in)
        # and explicit recording; never grab a Bluetooth mic during background idle wake-word listening.
        if audio_event_dirty.is_set():
            audio_event_dirty.clear()
            next_idle_source_probe = 0.0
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
                probe_interval = 60.0 if pactl_sub_alive else 3.0
                next_idle_source_probe = now_mono + probe_interval
                cached_idle_source = resolve_mic_source(allow_bluetooth=False)
                desired_source = cached_idle_source
            else:
                desired_source = cached_idle_source
            need_mic = bool(desired_source)
            mic_avail = bool(desired_source)
            if mic_avail != last_emitted_mic_available or (desired_source or "") != last_emitted_mic_source:
                last_emitted_mic_available = mic_avail
                last_emitted_mic_source = desired_source or ""
                emit({
                    "type": "mic_status",
                    "available": mic_avail,
                    "source": last_emitted_mic_source,
                })
        else:
            desired_source = ""
            need_mic = False

        if need_mic:
            mic_idle_since = time.monotonic()
            ensure_vosk_wake()
            if mode == "recording" or live_mode:
                ensure_vosk_full()
            request_whisper_warmup()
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
                    last_audio_data_at = time.monotonic()
                except Exception as exc:
                    ffmpeg_proc = None
                    last_audio_data_at = 0.0
                    next_ffmpeg_retry = time.monotonic() + 2.0
                    emit({"type": "voice_error", "message": f"Microphone capture failed: {exc}"})
        else:
            if ffmpeg_proc is not None:
                stop_ffmpeg(ffmpeg_proc)
                ffmpeg_proc = None
                last_audio_data_at = 0.0
                pcm_buffer.clear()
                preroll.clear()
                idle_hangover = 0
                if bt_capture_active:
                    # Keep LE Audio in permanent 48kHz+32kHz bap-duplex (zero profile switching or connection drop).
                    bt_capture_active = False
                    bt_audio_gen += 1
            if mode == "idle" and not live_mode:
                if (time.monotonic() - mic_idle_since) >= whisper_idle_unload_s:
                    unload_whisper_if_idle()
                    unload_vosk_if_idle()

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
        detected_lang = ""
        vad_retried = False
        audio_f32 = None
        if raw_audio and len(raw_audio) >= CHUNK_BYTES * 2:
            np = _get_np()
            pcm_int16 = np.frombuffer(raw_audio, dtype=np.int16)
            audio_f32 = preprocess_audio(pcm_int16.astype(np.float32) / 32768.0)
            load_whisper()
            if whisper_model is not None:
                beam = 5 if whisper_device == "cuda" else 3
                try:
                    vad_kwargs = build_whisper_transcribe_kwargs(
                        cur_mic,
                        prof,
                        beam_size=beam,
                        vad_filter=True,
                    )
                    segments, info = whisper_model.transcribe(audio_f32, **vad_kwargs)
                    detected_lang = str(getattr(info, "language", "") or "").strip().lower()
                    transcript = " ".join(seg.text.strip() for seg in segments if seg.text.strip()).strip()
                    # If gentle VAD filtered out a soft/Bluetooth utterance with clear audio energy, retry once without VAD.
                    if not transcript and cur_peak >= 0.015 and len(audio_f32) >= int(SAMPLE_RATE * 0.4):
                        vad_retried = True
                        retry_kwargs = build_whisper_transcribe_kwargs(
                            cur_mic,
                            prof,
                            beam_size=beam,
                            vad_filter=False,
                        )
                        segments, info = whisper_model.transcribe(audio_f32, **retry_kwargs)
                        detected_lang = str(getattr(info, "language", "") or "").strip().lower()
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
            qa_memory.record_transcription_outcome(
                cur_mic,
                vad_retried=vad_retried,
                empty=True,
                lang=detected_lang,
                profile=prof,
            )
            persist_profile()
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

        # Reject quiet/distant non-speaker hallucinations once speaker profile is enrolled.
        spk_gate = (
            qa_memory.evaluate_wake_speaker_gate(audio_f32, prof, peak_rms=cur_peak)
            if audio_f32 is not None
            else {"enrolled": False, "accepted": True, "similarity": None}
        )
        sim = spk_gate.get("similarity")
        if cur_source == "wake" and spk_gate.get("enrolled") and not spk_gate.get("accepted"):
            record_wake_feedback(
                accepted=False,
                vosk_conf=0.0,
                rms=cur_peak,
                lang=detected_lang,
                phrase="",
                speaker_sim=sim,
            )
            emit({"type": "listening_stopped", "reason": "empty"})
            ensure_audio_state()
            return

        emit({"type": "transcript", "text": cleaned, "source": cur_source, "language": detected_lang})

        # Learn per-mic acoustics, VAD tuning, and speaker timbre from confirmed speech.
        qa_memory.record_transcription_outcome(
            cur_mic,
            vad_retried=vad_retried,
            empty=False,
            lang=detected_lang,
            profile=prof,
        )
        qa_memory.record_mic_sample(cur_mic, cur_noise, cur_peak, prof)
        if audio_f32 is not None and cur_peak >= 0.015:
            qa_memory.update_speaker_profile(audio_f32, prof)

        # Spoken self-correction ("No, I meant open Dolphin") teaches the profile and relabels the last clip.
        spoken_fix = qa_memory.extract_spoken_correction(cleaned)
        if spoken_fix and last_emitted_text and (time.monotonic() - last_emitted_at) <= 60.0:
            learned = qa_memory.learn_correction(last_emitted_text, spoken_fix, prof)
            qa_memory.update_last_sample_transcript(spoken_fix, expected_text=last_emitted_text)
            persist_profile()
            cleaned = qa_memory.apply_corrections(spoken_fix, prof)
            if learned:
                wrong_s, right_s = learned[0]
                emit({"type": "learned", "message": f'Learned: "{wrong_s}" → "{right_s}"'})
        else:
            qa_memory.record_vocabulary(cleaned, prof, weight=1)
            if audio_f32 is not None and cur_peak >= 0.012:
                qa_memory.save_training_sample(
                    audio_f32,
                    cleaned,
                    lang=detected_lang,
                    source=cur_source,
                    speaker_sim=sim,
                    profile=prof,
                )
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
                "language": detected_lang,
            })
        ensure_audio_state()

    def handle_command(cmd_obj: dict[str, Any]) -> None:
        nonlocal wake_enabled, wake_muted, live_mode, live_muted, tts_active, barge_in_chunks
        nonlocal mode, record_source, record_chunks, vosk_rec
        nonlocal speech_detected, speech_onset_chunks, silence_chunks, noise_floor
        nonlocal post_wake_chunks, peak_rms, last_partial, finish_requested

        cmd = str(cmd_obj.get("cmd") or "").strip().lower()
        if cmd == "listen":
            if live_mode and live_muted:
                return
            pref_lang = str(cmd_obj.get("lang") or "").strip().lower()[:2]
            ensure_vosk_full(pref_lang)
            if pref_lang in vosk_recs:
                vosk_rec = vosk_recs[pref_lang]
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
        "vosk_languages": available_vosk_langs,
        "whisper_ready": whisper_ready,
        "whisper_model": whisper_model_name,
        "whisper_finetuned": whisper_model_name == WHISPER_FINETUNED_DIR.name,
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
                if not running:
                    break
                if not cmd_queue.empty() or audio_event_dirty.is_set():
                    continue
                now_wait = time.monotonic()
                if next_ffmpeg_retry > now_wait:
                    wait_timeout = max(0.05, min(5.0, next_ffmpeg_retry - now_wait))
                elif (live_mode and not live_muted) or mode == "recording" or (wake_enabled and not wake_muted):
                    wait_timeout = 15.0 if pactl_sub_alive else 5.0
                else:
                    wait_timeout = 60.0
                if whisper_model is not None:
                    rem_unload = whisper_idle_unload_s - (now_wait - mic_idle_since)
                    wait_timeout = max(0.05, min(wait_timeout, rem_unload))
                loop_wake.wait(timeout=wait_timeout)
                loop_wake.clear()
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
                if is_audio_stream_stalled(last_audio_data_at, time.monotonic()):
                    stop_ffmpeg(ffmpeg_proc)
                    ffmpeg_proc = None
                    last_audio_data_at = 0.0
                    cached_idle_source = ""
                    next_idle_source_probe = 0.0
                    pcm_buffer.clear()
                continue

            data = os.read(ffmpeg_proc.stdout.fileno(), CHUNK_BYTES * 2)
            if not data:
                stop_ffmpeg(ffmpeg_proc)
                ffmpeg_proc = None
                last_audio_data_at = 0.0
                cached_idle_source = ""
                next_idle_source_probe = 0.0
                consecutive_ffmpeg_failures += 1
                next_ffmpeg_retry = time.monotonic() + 1.0
                continue

            last_audio_data_at = time.monotonic()
            consecutive_ffmpeg_failures = 0
            pcm_buffer.extend(data)
            np = _get_np()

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
                    active_wake_recs = vosk_wake_recs or vosk_recs
                    if not active_wake_recs:
                        continue

                    # Adaptive low-threshold gate calibrated per microphone with 400ms pre-onset preroll,
                    # real audio preserved through trailing hangover, preferred-language recognizer ordering,
                    # and fast constrained-grammar Vosk spotters + speaker-gated CUDA Whisper confirmation.
                    prof_idle = refresh_profile_if_changed()
                    cuda_verifier_ready = whisper_model is not None and whisper_device == "cuda"
                    adaptive_wake = qa_memory.get_adaptive_wake_params(
                        mic_source,
                        prof_idle,
                        cuda_verifier_ready=cuda_verifier_ready,
                    )
                    wake_gate = compute_wake_gate(
                        idle_noise_floor,
                        min_gate=adaptive_wake["min_wake_gate"],
                        max_gate=adaptive_wake["max_wake_gate"],
                    )
                    wake_min_word_conf = float(adaptive_wake["min_word_conf"])
                    wake_min_avg_conf = float(adaptive_wake["min_avg_conf"])
                    ordered_wake_recs = order_wake_recognizers(
                        active_wake_recs,
                        adaptive_wake["preferred_langs"],
                    )
                    wake_verify_prompt = str(adaptive_wake["verify_prompt"] or WAKE_VERIFY_PROMPT)
                    onset_chunks: list[bytes] = []
                    if rms >= wake_gate:
                        if not vosk_has_Pending:
                            # Inject up to WAKE_PREROLL_ONSET_CHUNKS of pre-onset audio (excluding current chunk).
                            pre_list = list(preroll)[:-1][-WAKE_PREROLL_ONSET_CHUNKS:]
                            for pre_raw in pre_list:
                                pre_samples = np.frombuffer(pre_raw, dtype=np.int16).astype(np.float32) / 32768.0
                                pre_rms = float(np.sqrt(np.mean(pre_samples * pre_samples)))
                                pre_boosted, vosk_agc_gain = boost_chunk_for_vosk(
                                    pre_samples, max(pre_rms, 0.0008), vosk_agc_gain
                                )
                                onset_chunks.append(pre_boosted)
                            wake_active_chunks = 0
                            wake_greeting_seen = False
                        idle_hangover = (
                            WAKE_GREETING_HANGOVER_CHUNKS if wake_greeting_seen else WAKE_HANGOVER_CHUNKS
                        )
                        vosk_has_Pending = True
                        wake_active_chunks += 1
                        # Prevent sustained background noise (e.g. a fan turning on) from latching the gate open.
                        if wake_active_chunks >= 25 and not wake_greeting_seen:
                            idle_noise_floor = max(0.0004, min(0.004, idle_noise_floor * 0.96 + rms * 0.04))
                        vosk_chunk, vosk_agc_gain = boost_chunk_for_vosk(samples, rms, vosk_agc_gain)
                    elif idle_hangover > 0:
                        idle_noise_floor = max(0.0004, min(0.004, idle_noise_floor * 0.96 + rms * 0.04))
                        idle_hangover -= 1
                        # Feed real gently-scaled audio during hangover so quiet trailing consonants aren't chopped.
                        vosk_chunk, vosk_agc_gain = boost_chunk_for_vosk(samples, max(rms, 0.0006), vosk_agc_gain)
                    else:
                        idle_noise_floor = max(0.0004, min(0.004, idle_noise_floor * 0.96 + rms * 0.04))
                        if vosk_has_Pending:
                            verify_window_len = min(
                                WAKE_VERIFY_RING_CHUNKS,
                                max(10, wake_active_chunks + WAKE_PREROLL_ONSET_CHUNKS + 4),
                            )
                            vosk_has_Pending = False
                            wake_active_chunks = 0
                            wake_greeting_seen = False
                            vosk_agc_gain = 1.0
                            matched_txt = ""
                            matched_lang = ""
                            matched_conf = 0.0
                            flush_candidates: list[tuple[str, str, float, bool]] = []
                            for lang_code, rec in ordered_wake_recs:
                                try:
                                    f_obj = json.loads(rec.FinalResult() or "{}")
                                except Exception:
                                    f_obj = {}
                                hit = (
                                    extract_grammar_wake_match(
                                        f_obj,
                                        is_partial=False,
                                        min_word_conf=wake_min_word_conf,
                                        min_avg_conf=wake_min_avg_conf,
                                        allow_bare_target=cuda_verifier_ready,
                                    )
                                    if active_wake_recs is vosk_wake_recs
                                    else (
                                        (str(f_obj.get("text") or "").strip(), 1.0)
                                        if detect_wake_phrase(str(f_obj.get("text") or "").strip())
                                        else None
                                    )
                                )
                                if hit is not None:
                                    flush_candidates.append((lang_code, hit[0], hit[1], False))
                            best_flush = pick_best_wake_match(flush_candidates)
                            if best_flush is not None:
                                matched_lang, matched_txt, matched_conf, _ = best_flush
                            reset_vosk()
                            if matched_txt and (time.monotonic() - last_wake_reject_at) >= WAKE_VERIFY_COOLDOWN_S:
                                verify_audio = list(preroll)[-verify_window_len:]
                                verified_ok, verified_txt, verified_lang, verified_sim = (
                                    verify_wake_candidate(
                                        matched_txt,
                                        matched_lang,
                                        matched_conf,
                                        verify_audio,
                                        verify_prompt=wake_verify_prompt,
                                    )
                                    if active_wake_recs is vosk_wake_recs
                                    else (True, matched_txt, matched_lang, None)
                                )
                                if not verified_ok:
                                    record_wake_feedback(
                                        accepted=False,
                                        vosk_conf=matched_conf,
                                        rms=rms,
                                        lang=matched_lang,
                                        phrase=matched_txt,
                                        speaker_sim=verified_sim,
                                    )
                                    last_wake_reject_at = time.monotonic()
                                    preroll.clear()
                                elif not is_antigravity_in_use():
                                    record_wake_feedback(
                                        accepted=True,
                                        vosk_conf=matched_conf,
                                        rms=rms,
                                        lang=verified_lang,
                                        phrase=verified_txt,
                                        speaker_sim=verified_sim,
                                    )
                                    remainder = strip_wake_phrase(verified_txt)
                                    if verified_lang:
                                        ensure_vosk_full(verified_lang)
                                    if verified_lang in vosk_recs:
                                        vosk_rec = vosk_recs[verified_lang]
                                    idle_hangover = 0
                                    preroll.clear()
                                    wake_muted = True
                                    ensure_audio_state()
                                    emit({
                                        "type": "wake_live",
                                        "wake_text": verified_txt,
                                        "wake_lang": verified_lang,
                                        "remainder": remainder,
                                    })
                        continue

                    matched_txt = ""
                    matched_lang = ""
                    matched_conf = 0.0
                    matched_is_partial = False
                    all_accepted = True
                    using_grammar = active_wake_recs is vosk_wake_recs
                    chunk_candidates: list[tuple[str, str, float, bool]] = []
                    for lang_code, rec in ordered_wake_recs:
                        for pre_chunk in onset_chunks:
                            rec.AcceptWaveform(pre_chunk)
                        accepted = rec.AcceptWaveform(vosk_chunk)
                        if not accepted:
                            all_accepted = False
                            try:
                                obj = json.loads(rec.PartialResult() or "{}")
                            except Exception:
                                obj = {}
                            cand_raw = str(obj.get("partial") or "").strip()
                        else:
                            try:
                                obj = json.loads(rec.Result() or "{}")
                            except Exception:
                                obj = {}
                            cand_raw = str(obj.get("text") or "").strip()
                        if cand_raw:
                            hit = (
                                extract_grammar_wake_match(
                                    obj,
                                    is_partial=not accepted,
                                    min_word_conf=wake_min_word_conf,
                                    min_avg_conf=wake_min_avg_conf,
                                    allow_bare_target=(cuda_verifier_ready and accepted),
                                )
                                if using_grammar
                                else (
                                    (cand_raw, 1.0)
                                    if detect_wake_phrase(cand_raw)
                                    else None
                                )
                            )
                            if hit is not None:
                                chunk_candidates.append((lang_code, hit[0], hit[1], not accepted))
                                continue
                            cand_clean = " ".join(t for t in cand_raw.split() if t.lower() != "[unk]")
                            if not wake_greeting_seen and cand_clean and WAKE_GREETING_PREFIX_RE.search(cand_clean):
                                wake_greeting_seen = True
                                if idle_hangover > WAKE_GREETING_HANGOVER_CHUNKS:
                                    idle_hangover = WAKE_GREETING_HANGOVER_CHUNKS
                    best_chunk = pick_best_wake_match(chunk_candidates)
                    if best_chunk is not None:
                        matched_lang, matched_txt, matched_conf, matched_is_partial = best_chunk

                    if not matched_txt and vosk_has_Pending and (
                        idle_hangover == 0 or wake_active_chunks >= WAKE_MAX_ACTIVE_CHUNKS
                    ):
                        vosk_has_Pending = False
                        wake_active_chunks = 0
                        wake_greeting_seen = False
                        if not all_accepted:
                            end_candidates: list[tuple[str, str, float, bool]] = []
                            for lang_code, rec in ordered_wake_recs:
                                try:
                                    f_obj = json.loads(rec.FinalResult() or "{}")
                                except Exception:
                                    f_obj = {}
                                hit = (
                                    extract_grammar_wake_match(
                                        f_obj,
                                        is_partial=False,
                                        min_word_conf=wake_min_word_conf,
                                        min_avg_conf=wake_min_avg_conf,
                                        allow_bare_target=cuda_verifier_ready,
                                    )
                                    if using_grammar
                                    else (
                                        (str(f_obj.get("text") or "").strip(), 1.0)
                                        if detect_wake_phrase(str(f_obj.get("text") or "").strip())
                                        else None
                                    )
                                )
                                if hit is not None:
                                    end_candidates.append((lang_code, hit[0], hit[1], False))
                            best_end = pick_best_wake_match(end_candidates)
                            if best_end is not None:
                                matched_lang, matched_txt, matched_conf, matched_is_partial = best_end
                        reset_vosk()

                    if matched_txt:
                        now_mono = time.monotonic()
                        if matched_is_partial:
                            if (now_mono - last_partial_verify_at) < WAKE_PARTIAL_VERIFY_INTERVAL_S or (now_mono - last_wake_reject_at) < WAKE_VERIFY_COOLDOWN_S:
                                continue
                        elif (now_mono - last_wake_reject_at) < WAKE_VERIFY_COOLDOWN_S:
                            vosk_has_Pending = False
                            wake_active_chunks = 0
                            wake_greeting_seen = False
                            reset_vosk()
                            continue
                        verify_window_len = min(
                            WAKE_VERIFY_RING_CHUNKS,
                            max(10, wake_active_chunks + WAKE_PREROLL_ONSET_CHUNKS + 4),
                        )
                        verify_audio = list(preroll)[-verify_window_len:]
                        verified_ok, verified_txt, verified_lang, verified_sim = (
                            verify_wake_candidate(
                                matched_txt,
                                matched_lang,
                                matched_conf,
                                verify_audio,
                                verify_prompt=wake_verify_prompt,
                            )
                            if using_grammar
                            else (True, matched_txt, matched_lang, None)
                        )
                        if not verified_ok:
                            if matched_is_partial:
                                # Keep preroll and Vosk state intact so an in-progress wake phrase
                                # ("Hey Ag...") can still complete and pass on FinalResult.
                                last_partial_verify_at = time.monotonic()
                                continue
                            record_wake_feedback(
                                accepted=False,
                                vosk_conf=matched_conf,
                                rms=rms,
                                lang=matched_lang,
                                phrase=matched_txt,
                                speaker_sim=verified_sim,
                            )
                            vosk_has_Pending = False
                            wake_active_chunks = 0
                            wake_greeting_seen = False
                            vosk_agc_gain = 1.0
                            idle_hangover = 0
                            reset_vosk()
                            last_wake_reject_at = time.monotonic()
                            preroll.clear()
                            continue
                        vosk_has_Pending = False
                        wake_active_chunks = 0
                        wake_greeting_seen = False
                        vosk_agc_gain = 1.0
                        idle_hangover = 0
                        reset_vosk()
                        if is_antigravity_in_use():
                            preroll.clear()
                            continue
                        record_wake_feedback(
                            accepted=True,
                            vosk_conf=matched_conf,
                            rms=rms,
                            lang=verified_lang,
                            phrase=verified_txt,
                            speaker_sim=verified_sim,
                        )
                        remainder = strip_wake_phrase(verified_txt)
                        if verified_lang in vosk_recs:
                            vosk_rec = vosk_recs[verified_lang]
                        preroll.clear()
                        wake_muted = True
                        ensure_audio_state()
                        emit({
                            "type": "wake_live",
                            "wake_text": verified_txt,
                            "wake_lang": verified_lang,
                            "remainder": remainder,
                        })
                        break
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
        running = False
        stop_ffmpeg(ffmpeg_proc)
        if pactl_sub_proc is not None and pactl_sub_proc.poll() is None:
            try:
                pactl_sub_proc.terminate()
                pactl_sub_proc.wait(timeout=0.5)
            except Exception:
                try:
                    pactl_sub_proc.kill()
                except Exception:
                    pass
    return 0


def process_learn_correction(
    heard: str,
    intended: str,
    *,
    expected_text: str | None = None,
    profile_path: Path | None = None,
    samples_dir: Path | None = None,
) -> dict[str, Any]:
    """Learn a speech correction, relabel the matching saved audio clip, and persist the profile."""
    path = profile_path if profile_path is not None else qa_memory.default_profile_path()
    sdir = samples_dir if samples_dir is not None else qa_memory.default_samples_dir()
    prof = qa_memory.load_profile(path)
    heard_clean = (heard or "").strip()
    intended_clean = (intended or "").strip()
    expected_clean = (expected_text if expected_text is not None else heard_clean).strip()
    learned = qa_memory.learn_correction(heard_clean, intended_clean, prof)
    relabelled = qa_memory.update_last_sample_transcript(
        intended_clean,
        expected_text=expected_clean or None,
        samples_dir=sdir,
    )
    qa_memory.save_profile(prof, path)
    return {
        "ok": True,
        "heard": heard_clean,
        "intended": intended_clean,
        "expected_text": expected_clean,
        "learned": learned,
        "relabelled": relabelled,
        "stats": qa_memory.profile_stats(prof),
    }


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Quick Agent local voice daemon")
    parser.add_argument("--daemon", action="store_true", help="Run persistent JSONL voice daemon")
    parser.add_argument("--wake-enabled", default="true", help="Initial wake-word state (true/false)")
    parser.add_argument(
        "--learn-correction",
        nargs="+",
        metavar="TEXT",
        help="Learn a speech correction: either HEARD INTENDED, or INTENDED paired with --expected-text HEARD",
    )
    parser.add_argument(
        "--expected-text",
        default=None,
        metavar="TEXT",
        help="Expected original transcript of the saved audio clip to relabel (also supplies HEARD when --learn-correction has 1 argument)",
    )
    parser.add_argument("--profile-file", default="", help="Override voice_profile.json path")
    parser.add_argument("--samples-dir", default="", help="Override voice_samples directory path")
    args = parser.parse_args(argv)

    if args.learn_correction is not None:
        if len(args.learn_correction) == 2:
            heard, intended = args.learn_correction[0], args.learn_correction[1]
            expected = args.expected_text if args.expected_text is not None else heard
        elif len(args.learn_correction) == 1:
            if not (args.expected_text or "").strip():
                parser.error("--learn-correction with 1 argument requires --expected-text.")
            heard = args.expected_text
            intended = args.learn_correction[0]
            expected = args.expected_text
        else:
            parser.error(
                "--learn-correction accepts 1 argument (INTENDED, with --expected-text) or 2 arguments (HEARD INTENDED)."
            )

        path = Path(args.profile_file).expanduser() if args.profile_file else None
        sdir = Path(args.samples_dir).expanduser() if args.samples_dir else None
        result = process_learn_correction(
            heard,
            intended,
            expected_text=expected,
            profile_path=path,
            samples_dir=sdir,
        )
        print(json.dumps(result, ensure_ascii=False))
        return 0

    if args.expected_text is not None:
        parser.error("--expected-text requires --learn-correction.")

    if not args.daemon:
        parser.error("Use --daemon to start the voice daemon or --learn-correction to process a speech correction.")
    return run_daemon(_parse_bool(args.wake_enabled))


if __name__ == "__main__":
    raise SystemExit(main())

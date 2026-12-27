#!/usr/bin/env python3
"""Persistent adaptive voice recognition, speaker modeling, and fine-tuning corpus for Quick Agent.

Stores user-specific speech vocabulary, mishearing corrections, custom command aliases,
per-microphone acoustic/VAD/Whisper calibration, adaptive wake-word thresholds, and a
dual-tier (512-dim ONNX neural + 16-band spectral fallback) speaker voice profile at
`~/.local/state/quickshell/user/quick-agent/voice_profile.json`.

Also maintains a bounded local audio+transcript adaptation corpus at
`~/.local/state/quickshell/user/quick-agent/voice_samples/` for outlier-free speaker
recalibration and optional offline Whisper LoRA fine-tuning dataset export.
"""

from __future__ import annotations

import argparse
from difflib import SequenceMatcher
import json
import math
import os
from pathlib import Path
import re
import shutil
import sys
import tempfile
import threading
import time
from typing import Any
import wave

SEED_VOCABULARY: list[str] = [
    "Hey Agent",
    "Hello Assistant",
    "Quick Agent",
    "Hallo Agent",
    "Hallo Assistent",
    "Servus Agent",
    "Moin Agent",
    "Guten Tag Agent",
    "Ciao Agente",
    "Ehi Agente",
    "Salve Agente",
    "Ciao Assistente",
    "Ciao Gemini",
    "Hallo Gemini",
    "Hey Antigravity",
    "Ciao Antigravity",
    "Antigravity",
    "Jev",
    "Hyprland",
    "Quickshell",
    "Dolphin",
    "Brave",
    "Kitty",
    "IBKR",
    "NORD",
    "VFD",
    "Piper",
    "Ollama",
    "workspace",
    "terminal",
    "settings",
    "terminale",
    "impostazioni",
    "Terminal",
    "Einstellungen",
    "Spotify",
    "YouTube",
    "volume",
    "mute",
]

SEED_CORRECTIONS: dict[str, str] = {
    "anti gravity": "Antigravity",
    "anti-gravity": "Antigravity",
    "quick shell": "Quickshell",
    "hyper land": "Hyprland",
    "hyperland": "Hyprland",
    "eye b k r": "IBKR",
    "i b k r": "IBKR",
    "jeff": "Jev",
    "jef": "Jev",
    "geoff": "Jev",
}

DEFAULT_WAKE_VERIFY_PHRASES: list[str] = [
    "Hey Agent",
    "Okay Agent",
    "OK Agent",
    "Quick Agent",
    "Hey Gemini",
    "Okay Gemini",
    "Hey Antigravity",
    "Hey Assistant",
    "Hallo Agent",
    "Hallo Assistent",
    "Servus Agent",
    "Moin Agent",
    "Guten Tag Agent",
    "Hallo Gemini",
    "Ciao Agente",
    "Ehi Agente",
    "Salve Agente",
    "Ciao Assistente",
    "Ciao Gemini",
    "Ciao Antigravity",
]

SPOKEN_CORRECTION_RE = re.compile(
    r"^\s*(?:(?:no|sorry|actually|scusa|nein|entschuldigung)[,\s]+)*"
    r"(?:i\s+(?:meant|said)|not\s+that[,\s]+i\s+(?:meant|said)|change\s+that\s+to"
    r"|intendevo|ho\s+detto|volevo\s+dire"
    r"|ich\s+(?:meinte|habe\s+gesagt)|nicht\s+das[,\s]+ich\s+meinte)\s+(.+?)\s*$",
    re.IGNORECASE,
)

TEACH_ALIAS_RE = re.compile(
    r"^\s*(?:please\s+|per\s+favore\s+|bitte\s+)?(?:remember\s+(?:that\s+)?|ricorda\s+(?:che\s+)?|merk\s+dir\s+(?:dass\s+)?)?"
    r"(?:when\s+i\s+say\s+[\"']?(?P<trig1>[^\"']+?)[\"']?\s*(?:,|then\s+)?(?:mean|do|run|execute|open|switch\s+to)\s+[\"']?(?P<act1>.+?)[\"']?"
    r"|(?:always\s+)?treat\s+[\"']?(?P<trig2>[^\"']+?)[\"']?\s+as\s+[\"']?(?P<act2>.+?)[\"']?"
    r"|remember\s+[\"']?(?P<trig3>[^\"']+?)[\"']?\s+means\s+[\"']?(?P<act3>.+?)[\"']?"
    r"|quando\s+dico\s+[\"']?(?P<trig4>[^\"']+?)[\"']?\s*(?:,|allora\s+)?(?:intendi|fai|esegui|apri|passa\s+a)\s+[\"']?(?P<act4>.+?)[\"']?"
    r"|[\"']?(?P<trig5>[^\"']+?)[\"']?\s+significa\s+[\"']?(?P<act5>.+?)[\"']?"
    r"|wenn\s+ich\s+[\"']?(?P<trig6>[^\"']+?)[\"']?\s+sage\s*(?:,|dann\s+)?(?:meine|mach|mache|führe|öffne|wechsle\s+zu)\s+[\"']?(?P<act6>.+?)[\"']?"
    r"|[\"']?(?P<trig7>[^\"']+?)[\"']?\s+bedeutet\s+[\"']?(?P<act7>.+?)[\"']?)\s*[.!?]*$",
    re.IGNORECASE,
)

WORD_TOKEN_RE = re.compile(r"[A-Za-zÀ-ÖØ-öø-ÿ0-9][A-Za-zÀ-ÖØ-öø-ÿ0-9._+-]{1,32}")
EDGE_PUNCT_RE = re.compile(r"^[.,!?;:'\"()\[\]{}-]+|[.,!?;:'\"()\[\]{}-]+$")
STOP_WORDS = {
    # English
    "the", "and", "for", "with", "that", "this", "from", "have", "what", "when",
    "where", "which", "your", "into", "about", "there", "their", "them", "then",
    "just", "please", "could", "would", "should", "make", "sure", "want", "need",
    "like", "back", "here", "over", "some", "more", "very", "also", "been", "will",
    "can", "you", "are", "not", "all", "but", "now", "out", "get", "how", "why",
    # Italian
    "che", "con", "per", "una", "uno", "del", "della", "dello", "dei", "degli",
    "delle", "alla", "allo", "alle", "agli", "nel", "nella", "nello", "nelle",
    "sul", "sulla", "non", "sono", "sei", "siamo", "come", "dove", "quando",
    "perché", "perche", "questo", "questa", "quello", "quella", "anche", "molto",
    "tutto", "bene", "fare", "puoi", "può", "favore", "adesso", "ancora", "sempre",
    # German
    "und", "oder", "aber", "nicht", "kein", "keine", "der", "die", "das", "den",
    "dem", "des", "ein", "eine", "einen", "einem", "einer", "für", "mit", "von",
    "auf", "aus", "bei", "nach", "über", "unter", "wie", "was", "wer", "wann",
    "warum", "wenn", "weil", "dass", "ich", "wir", "ihr", "sie", "ist", "sind",
    "war", "haben", "hat", "kann", "wird", "bitte", "jetzt", "auch", "noch", "schon",
}

DEFAULT_SPEAKER_MODEL_PATH = (
    Path.home() / ".local/state/quickshell/user/live-captions/models/speakers/embedding.onnx"
)
_SPEAKER_EXTRACTOR_LOCK = threading.Lock()
_SPEAKER_EXTRACTOR: Any = None
_SPEAKER_EXTRACTOR_PROBED = False


def default_profile_path() -> Path:
    base = Path(os.environ.get("XDG_STATE_HOME") or (Path.home() / ".local/state"))
    return base / "quickshell/user/quick-agent/voice_profile.json"


def default_samples_dir() -> Path:
    base = Path(os.environ.get("XDG_STATE_HOME") or (Path.home() / ".local/state"))
    return base / "quickshell/user/quick-agent/voice_samples"


def empty_profile() -> dict[str, Any]:
    return {
        "version": 2,
        "corrections": dict(SEED_CORRECTIONS),
        "aliases": {},
        "vocab_counts": {},
        "mic_profiles": {},
        "wake_stats": {
            "true_positives": 0,
            "false_positives": 0,
            "tp_conf_ema": 0.78,
            "fp_conf_ema": 0.50,
            "lang_counts": {},
            "phrase_counts": {},
            "per_mic": {},
        },
        "whisper_stats": {
            "lang_counts": {},
            "per_mic": {},
        },
        "speaker_centroid": [],
        "speaker_samples": 0,
        "speaker_embedding_centroid": [],
        "speaker_embedding_samples": 0,
        "speaker_sim_stats": {
            "neural_mean": 0.72,
            "neural_var": 0.012,
            "neural_count": 0,
            "spectral_mean": 0.80,
            "spectral_var": 0.015,
            "spectral_count": 0,
        },
        "intent_history": [],
        "total_voice_turns": 0,
        "saved_clips_count": 0,
        "updated_at": time.time(),
    }


def _sanitize_vocab_counts(vocab: dict[str, Any]) -> dict[str, int]:
    cleaned: dict[str, int] = {}
    for raw_key, raw_count in (vocab or {}).items():
        token = EDGE_PUNCT_RE.sub("", str(raw_key or "").strip())
        low = token.lower()
        if len(low) < 3 or low in STOP_WORDS or low.isdigit():
            continue
        try:
            count = int(raw_count)
        except (TypeError, ValueError):
            continue
        if count <= 0:
            continue
        existing = next((k for k in cleaned if k.lower() == low), None)
        if existing is not None:
            cleaned[existing] += count
        else:
            canonical = token if (token.isupper() or token[0].isupper()) else low
            cleaned[canonical] = count
    return cleaned


def load_profile(path: Path | None = None) -> dict[str, Any]:
    target = path or default_profile_path()
    prof = empty_profile()
    if not target.is_file():
        return prof
    try:
        raw = json.loads(target.read_text(encoding="utf-8"))
        if isinstance(raw, dict):
            prof.update(raw)
    except Exception:
        return prof
    # Ensure seed corrections exist without overwriting user overrides.
    merged_corr = dict(SEED_CORRECTIONS)
    if isinstance(prof.get("corrections"), dict):
        merged_corr.update(prof["corrections"])
    prof["corrections"] = merged_corr
    defaults = empty_profile()
    for key in (
        "aliases",
        "vocab_counts",
        "mic_profiles",
        "wake_stats",
        "whisper_stats",
        "speaker_centroid",
        "speaker_embedding_centroid",
        "speaker_sim_stats",
        "intent_history",
    ):
        default_val = defaults[key]
        if not isinstance(prof.get(key), type(default_val)):
            prof[key] = default_val
        elif isinstance(default_val, dict):
            merged = dict(default_val)
            merged.update(prof[key])
            prof[key] = merged
    prof["vocab_counts"] = _sanitize_vocab_counts(prof.get("vocab_counts") or {})
    prof["version"] = 2
    return prof


def save_profile(profile: dict[str, Any], path: Path | None = None) -> None:
    target = path or default_profile_path()
    target.parent.mkdir(parents=True, exist_ok=True)
    profile["version"] = 2
    profile["updated_at"] = time.time()
    # Keep bounded history and vocab size.
    if len(profile.get("intent_history") or []) > 80:
        profile["intent_history"] = profile["intent_history"][-80:]
    vocab = _sanitize_vocab_counts(profile.get("vocab_counts") or {})
    if len(vocab) > 250:
        top = sorted(vocab.items(), key=lambda kv: kv[1], reverse=True)[:200]
        vocab = dict(top)
    profile["vocab_counts"] = vocab

    fd, tmp_name = tempfile.mkstemp(prefix=".voice_profile.", suffix=".tmp", dir=str(target.parent))
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            json.dump(profile, fh, ensure_ascii=False, indent=2)
            fh.flush()
            os.fsync(fh.fileno())
        os.replace(tmp_name, target)
    finally:
        try:
            if os.path.exists(tmp_name):
                os.unlink(tmp_name)
        except OSError:
            pass


def build_whisper_prompt(profile: dict[str, Any], max_terms: int = 48) -> str:
    """Build a personalized Whisper initial_prompt biased toward the user's vocabulary."""
    terms: list[str] = []
    seen_lower: set[str] = set()

    def add_term(term: str) -> None:
        cleaned = " ".join((term or "").strip().split())
        if not cleaned or len(cleaned) > 40:
            return
        low = cleaned.lower()
        if low in seen_lower:
            return
        seen_lower.add(low)
        terms.append(cleaned)

    # 1. Corrected target terms get highest priority so Whisper decodes them directly.
    for target in (profile.get("corrections") or {}).values():
        add_term(str(target))

    # 2. Custom alias trigger phrases.
    for trigger in (profile.get("aliases") or {}).keys():
        add_term(str(trigger))

    # 3. Most frequent learned user terms.
    vocab = profile.get("vocab_counts") or {}
    for word, _count in sorted(vocab.items(), key=lambda kv: kv[1], reverse=True)[:24]:
        add_term(str(word))

    # 4. Seed domain terms.
    for seed in SEED_VOCABULARY:
        add_term(seed)

    selected = terms[:max_terms]
    return ", ".join(selected) + "."


def build_whisper_hotwords(profile: dict[str, Any], max_terms: int = 24) -> str:
    """Build a focused hotwords string for Faster-Whisper beam-search biasing."""
    terms: list[str] = []
    seen_lower: set[str] = set()

    def add_term(term: str) -> None:
        cleaned = EDGE_PUNCT_RE.sub("", " ".join((term or "").strip().split()))
        if not cleaned or len(cleaned) < 2 or len(cleaned) > 32:
            return
        low = cleaned.lower()
        if low in seen_lower or low in STOP_WORDS:
            return
        seen_lower.add(low)
        terms.append(cleaned)

    for target in (profile.get("corrections") or {}).values():
        add_term(str(target))
    for trigger in (profile.get("aliases") or {}).keys():
        add_term(str(trigger))
    vocab = profile.get("vocab_counts") or {}
    for word, count in sorted(vocab.items(), key=lambda kv: kv[1], reverse=True):
        if int(count) >= 2 and (word[0].isupper() or word.isupper() or len(word) >= 5):
            add_term(str(word))
        if len(terms) >= max_terms:
            break
    return " ".join(terms[:max_terms])


def apply_corrections(text: str, profile: dict[str, Any]) -> str:
    """Apply learned mishearing corrections longest-phrase-first using word boundaries."""
    out = (text or "").strip()
    if not out:
        return out
    corrections = profile.get("corrections") or {}
    # Sort longest keys first so multi-word corrections win over single-word ones.
    for wrong, right in sorted(corrections.items(), key=lambda kv: len(kv[0]), reverse=True):
        w = str(wrong or "").strip()
        r = str(right or "").strip()
        if not w or not r or w.lower() == r.lower():
            continue
        pattern = re.compile(r"\b" + re.escape(w) + r"\b", re.IGNORECASE)
        out = pattern.sub(r, out)
    return out


def extract_spoken_correction(text: str) -> str | None:
    """Detect spoken self-correction like 'No, I meant open Dolphin'."""
    match = SPOKEN_CORRECTION_RE.match((text or "").strip())
    if not match:
        return None
    intended = match.group(1).strip(" .!?")
    return intended if len(intended) >= 2 else None


def learn_correction(heard: str, intended: str, profile: dict[str, Any]) -> list[tuple[str, str]]:
    """Diff a misheard transcript against intended text and store reusable phrase corrections."""
    h_raw = (heard or "").strip()
    i_raw = (intended or "").strip()
    if not h_raw or not i_raw or h_raw.lower() == i_raw.lower():
        return []

    h_tokens = re.findall(r"[A-Za-zÀ-ÖØ-öø-ÿ0-9'-]+", h_raw)
    i_tokens = re.findall(r"[A-Za-zÀ-ÖØ-öø-ÿ0-9'-]+", i_raw)
    learned: list[tuple[str, str]] = []
    corrections = profile.setdefault("corrections", {})

    if h_tokens and i_tokens:
        matcher = SequenceMatcher(None, [t.lower() for t in h_tokens], [t.lower() for t in i_tokens])
        for tag, i1, i2, j1, j2 in matcher.get_opcodes():
            if tag == "replace" and (i2 - i1) <= 4 and (j2 - j1) <= 4:
                wrong_span = " ".join(h_tokens[i1:i2]).lower().strip()
                right_span = " ".join(i_tokens[j1:j2]).strip()
                # Avoid memorizing ultra-generic 1-2 char stopword swaps.
                if len(wrong_span) >= 3 and wrong_span not in STOP_WORDS and wrong_span != right_span.lower():
                    corrections[wrong_span] = right_span
                    learned.append((wrong_span, right_span))

    # Boost intended vocabulary terms for Whisper's initial_prompt & hotwords.
    record_vocabulary(i_raw, profile, weight=3)
    return learned


def parse_teach_command(text: str) -> tuple[str, str] | None:
    """Parse explicit user teaching in EN/IT/DE (e.g. 'When I say trading mean open Brave')."""
    match = TEACH_ALIAS_RE.match((text or "").strip())
    if not match:
        return None
    trig = next((match.group(f"trig{i}") for i in range(1, 8) if match.group(f"trig{i}")), "").strip()
    act = next((match.group(f"act{i}") for i in range(1, 8) if match.group(f"act{i}")), "").strip()
    if len(trig) < 2 or len(act) < 2:
        return None
    return (trig.lower(), act)


def learn_alias(trigger: str, action_text: str, profile: dict[str, Any]) -> None:
    trig = " ".join(re.sub(r"[^\w\s-]", "", (trigger or "").lower()).split())
    act = (action_text or "").strip()
    if not trig or not act:
        return
    profile.setdefault("aliases", {})[trig] = act
    record_vocabulary(trigger, profile, weight=3)
    record_vocabulary(act, profile, weight=2)


def resolve_learned_alias(text: str, profile: dict[str, Any]) -> tuple[str, str | None]:
    """Return (resolved_text, matched_alias_trigger_or_None)."""
    raw = (text or "").strip()
    norm = " ".join(re.sub(r"[^\w\s-]", "", raw.lower()).split())
    aliases = profile.get("aliases") or {}
    if norm in aliases:
        return (str(aliases[norm]), norm)
    return (raw, None)


def record_vocabulary(text: str, profile: dict[str, Any], weight: int = 1) -> None:
    vocab = profile.setdefault("vocab_counts", {})
    for raw_token in WORD_TOKEN_RE.findall(text or ""):
        token = EDGE_PUNCT_RE.sub("", raw_token)
        low = token.lower()
        if len(low) < 3 or low in STOP_WORDS or low.isdigit():
            continue
        # Preserve capitalization for proper nouns/acronyms.
        canonical = token if (token.isupper() or token[0].isupper()) else low
        # Merge case-insensitively with existing key if present.
        existing_key = next((k for k in vocab if k.lower() == low), None)
        key = existing_key or canonical
        vocab[key] = int(vocab.get(key, 0)) + weight


def get_mic_tuning(mic_source: str, profile: dict[str, Any]) -> dict[str, float]:
    """Return adaptive VAD thresholds calibrated for this specific microphone."""
    mic = (profile.get("mic_profiles") or {}).get(mic_source or "default") or {}
    noise = float(mic.get("noise_floor", 0.004))
    speech = float(mic.get("speech_rms", 0.045))
    samples = int(mic.get("samples", 0))

    # Blend gently from safe defaults toward learned per-mic acoustics as samples grow.
    onset = max(0.008, min(0.035, max(noise * 2.4, speech * 0.24)))
    if samples < 3:
        onset = max(0.010, min(0.022, onset))
    pause_chunks = int(round(max(9, min(16, float(mic.get("silence_chunks", 12))))))
    return {
        "noise_floor": round(noise, 5),
        "speech_rms": round(speech, 5),
        "onset_threshold": round(onset, 5),
        "silence_chunks": pause_chunks,
        "samples": samples,
    }


def record_mic_sample(
    mic_source: str,
    noise_floor: float,
    peak_rms: float,
    profile: dict[str, Any],
    *,
    pause_feedback: str = "",
) -> None:
    """Update per-microphone acoustic floor, speech RMS, and optional pause timing."""
    if not mic_source:
        mic_source = "default"
    mics = profile.setdefault("mic_profiles", {})
    entry = mics.get(mic_source) or {"noise_floor": 0.004, "speech_rms": 0.045, "samples": 0, "silence_chunks": 12}
    alpha = 0.22 if entry["samples"] >= 3 else 0.45
    if 0.0002 <= noise_floor <= 0.08:
        entry["noise_floor"] = round((1 - alpha) * float(entry["noise_floor"]) + alpha * float(noise_floor), 5)
    if 0.008 <= peak_rms <= 0.95:
        entry["speech_rms"] = round((1 - alpha) * float(entry["speech_rms"]) + alpha * float(peak_rms), 5)
    cur_sil = float(entry.get("silence_chunks", 12))
    if pause_feedback == "extend":
        cur_sil = min(16.0, cur_sil + 0.5)
    elif pause_feedback == "shorten":
        cur_sil = max(9.0, cur_sil - 0.35)
    entry["silence_chunks"] = round(cur_sil, 2)
    entry["samples"] = int(entry.get("samples", 0)) + 1
    mics[mic_source] = entry


def record_wake_outcome(
    mic_source: str,
    *,
    accepted: bool,
    vosk_conf: float,
    rms: float,
    lang: str = "",
    phrase: str = "",
    speaker_sim: float | None = None,
    profile: dict[str, Any],
) -> None:
    """Record a Stage-2 wake verification outcome so wake thresholds adapt over time."""
    ws = profile.setdefault("wake_stats", {})
    ws.setdefault("true_positives", 0)
    ws.setdefault("false_positives", 0)
    ws.setdefault("tp_conf_ema", 0.78)
    ws.setdefault("fp_conf_ema", 0.50)
    lang_counts = ws.setdefault("lang_counts", {})
    phrase_counts = ws.setdefault("phrase_counts", {})
    per_mic = ws.setdefault("per_mic", {})

    mic_key = mic_source or "default"
    m_stat = per_mic.get(mic_key) or {
        "tp": 0,
        "fp": 0,
        "tp_rms_ema": 0.03,
        "tp_conf_ema": 0.78,
        "fp_conf_ema": 0.50,
    }

    conf = max(0.0, min(1.0, float(vosk_conf or 0.0)))
    alpha = 0.18
    if accepted:
        ws["true_positives"] = int(ws["true_positives"]) + 1
        m_stat["tp"] = int(m_stat["tp"]) + 1
        if conf > 0.0:
            ws["tp_conf_ema"] = round((1 - alpha) * float(ws["tp_conf_ema"]) + alpha * conf, 4)
            m_stat["tp_conf_ema"] = round((1 - alpha) * float(m_stat["tp_conf_ema"]) + alpha * conf, 4)
        if 0.001 <= rms <= 0.95:
            m_stat["tp_rms_ema"] = round((1 - alpha) * float(m_stat["tp_rms_ema"]) + alpha * float(rms), 5)
        l_clean = (lang or "").strip().lower()[:2]
        if l_clean:
            lang_counts[l_clean] = int(lang_counts.get(l_clean, 0)) + 1
        p_clean = " ".join((phrase or "").strip().split())
        if p_clean and len(p_clean) <= 32:
            phrase_counts[p_clean] = int(phrase_counts.get(p_clean, 0)) + 1
            if len(phrase_counts) > 40:
                top_p = sorted(phrase_counts.items(), key=lambda kv: kv[1], reverse=True)[:30]
                ws["phrase_counts"] = dict(top_p)
        if speaker_sim is not None:
            m_stat["last_speaker_sim"] = round(float(speaker_sim), 4)
    else:
        ws["false_positives"] = int(ws["false_positives"]) + 1
        m_stat["fp"] = int(m_stat["fp"]) + 1
        if conf > 0.0:
            ws["fp_conf_ema"] = round((1 - alpha) * float(ws["fp_conf_ema"]) + alpha * conf, 4)
            m_stat["fp_conf_ema"] = round((1 - alpha) * float(m_stat["fp_conf_ema"]) + alpha * conf, 4)
    per_mic[mic_key] = m_stat


def get_adaptive_wake_params(
    mic_source: str,
    profile: dict[str, Any],
    *,
    cuda_verifier_ready: bool = True,
) -> dict[str, Any]:
    """Compute self-tuning wake-word thresholds, gate bounds, and verify prompt."""
    ws = profile.get("wake_stats") or {}
    per_mic = (ws.get("per_mic") or {}).get(mic_source or "default") or {}
    tp = int(per_mic.get("tp", ws.get("true_positives", 0)) or 0)
    fp = int(per_mic.get("fp", ws.get("false_positives", 0)) or 0)
    total = tp + fp
    tp_conf = float(per_mic.get("tp_conf_ema", ws.get("tp_conf_ema", 0.78)) or 0.78)
    fp_conf = float(per_mic.get("fp_conf_ema", ws.get("fp_conf_ema", 0.50)) or 0.50)
    tp_rms = float(per_mic.get("tp_rms_ema", 0.03) or 0.03)

    base_word = 0.38
    base_avg = 0.60 if cuda_verifier_ready else 0.55

    if total >= 5:
        fp_rate = fp / max(1, total)
        if fp_rate > 0.45 and fp >= 4:
            # Too many Stage-2 rejections: tighten Vosk grammar gate smoothly.
            midpoint = 0.5 * (tp_conf + fp_conf)
            min_avg = max(base_avg, min(0.70, midpoint + 0.04))
            min_word = max(base_word, min(0.52, base_word + (fp_rate - 0.45) * 0.22))
        elif fp_rate < 0.20 and tp >= 5:
            # Clean mic & reliable user wake speech: relax slightly for faster/softer recall.
            min_avg = max(0.48, min(base_avg, tp_conf - 0.16))
            min_word = max(0.30, min(base_word, base_word - 0.05))
        else:
            min_avg = base_avg
            min_word = base_word
    else:
        min_avg = base_avg
        min_word = base_word

    # Adapt wake RMS gate ceiling/floor to this microphone's typical wake loudness.
    min_gate = 0.00045 if (tp >= 3 and tp_rms < 0.025) else 0.0005
    max_gate = 0.0022 if (tp >= 3 and tp_rms < 0.025) else 0.0026

    # Build personalized wake verification prompt putting user's frequent phrases first.
    phrase_counts = ws.get("phrase_counts") or {}
    phrases: list[str] = []
    seen: set[str] = set()
    for p, _cnt in sorted(phrase_counts.items(), key=lambda kv: kv[1], reverse=True)[:10]:
        low = p.lower()
        if low not in seen:
            seen.add(low)
            phrases.append(p)
    for default_p in DEFAULT_WAKE_VERIFY_PHRASES:
        low = default_p.lower()
        if low not in seen:
            seen.add(low)
            phrases.append(default_p)
    verify_prompt = ", ".join(phrases[:24]) + "."

    lang_counts = ws.get("lang_counts") or {}
    preferred_langs = [
        l for l, _cnt in sorted(lang_counts.items(), key=lambda kv: kv[1], reverse=True)
        if l in ("en", "de", "it")
    ]

    return {
        "min_word_conf": round(min_word, 3),
        "min_avg_conf": round(min_avg, 3),
        "min_wake_gate": round(min_gate, 5),
        "max_wake_gate": round(max_gate, 5),
        "verify_prompt": verify_prompt,
        "preferred_langs": preferred_langs,
    }


def record_transcription_outcome(
    mic_source: str,
    *,
    vad_retried: bool,
    empty: bool,
    lang: str = "",
    profile: dict[str, Any],
) -> None:
    """Adapt per-mic Whisper Silero VAD and no-speech thresholds from real turn outcomes."""
    wh = profile.setdefault("whisper_stats", {})
    lang_counts = wh.setdefault("lang_counts", {})
    per_mic = wh.setdefault("per_mic", {})

    mic_key = mic_source or "default"
    entry = per_mic.get(mic_key) or {
        "turns": 0,
        "vad_retries": 0,
        "empty_turns": 0,
        "vad_threshold": 0.35,
        "no_speech_threshold": 0.65,
        "speech_pad_ms": 300,
    }

    entry["turns"] = int(entry.get("turns", 0)) + 1
    vad_thresh = float(entry.get("vad_threshold", 0.35))
    no_speech = float(entry.get("no_speech_threshold", 0.65))
    pad_ms = int(entry.get("speech_pad_ms", 300))

    if vad_retried:
        # VAD clipped quiet/soft user speech — lower threshold & pad slightly wider.
        entry["vad_retries"] = int(entry.get("vad_retries", 0)) + 1
        vad_thresh = max(0.22, vad_thresh - 0.025)
        no_speech = min(0.78, no_speech + 0.02)
        pad_ms = min(420, pad_ms + 20)
    elif empty:
        # Empty / hallucinated turn — nudge threshold slightly tighter to reject noise.
        entry["empty_turns"] = int(entry.get("empty_turns", 0)) + 1
        vad_thresh = min(0.45, vad_thresh + 0.008)
        no_speech = max(0.55, no_speech - 0.01)
    else:
        # Clean first-pass decode — gently relax pad back toward 300ms.
        if pad_ms > 300:
            pad_ms = max(300, pad_ms - 5)

    entry["vad_threshold"] = round(vad_thresh, 3)
    entry["no_speech_threshold"] = round(no_speech, 3)
    entry["speech_pad_ms"] = int(pad_ms)
    per_mic[mic_key] = entry

    l_clean = (lang or "").strip().lower()[:2]
    if l_clean and not empty:
        lang_counts[l_clean] = int(lang_counts.get(l_clean, 0)) + 1


def get_whisper_tuning(mic_source: str, profile: dict[str, Any]) -> dict[str, Any]:
    """Return adaptive Whisper decoding parameters for this microphone and user."""
    wh = profile.get("whisper_stats") or {}
    entry = (wh.get("per_mic") or {}).get(mic_source or "default") or {}
    return {
        "vad_threshold": round(max(0.22, min(0.45, float(entry.get("vad_threshold", 0.35)))), 3),
        "no_speech_threshold": round(max(0.55, min(0.78, float(entry.get("no_speech_threshold", 0.65)))), 3),
        "speech_pad_ms": int(max(240, min(420, int(entry.get("speech_pad_ms", 300))))),
        "min_speech_duration_ms": 110 if float(entry.get("vad_threshold", 0.35)) < 0.30 else 120,
        "min_silence_duration_ms": 400,
        "hotwords": build_whisper_hotwords(profile),
    }


def _get_speaker_extractor(model_path: Path | None = None) -> Any:
    """Lazy-load local 512-dim ONNX neural speaker embedding extractor (sherpa_onnx)."""
    global _SPEAKER_EXTRACTOR, _SPEAKER_EXTRACTOR_PROBED
    target = model_path or DEFAULT_SPEAKER_MODEL_PATH
    with _SPEAKER_EXTRACTOR_LOCK:
        if model_path is None and _SPEAKER_EXTRACTOR_PROBED:
            return _SPEAKER_EXTRACTOR
        if not target.is_file():
            if model_path is None:
                _SPEAKER_EXTRACTOR_PROBED = True
            return None
        try:
            import sherpa_onnx as sherpa

            cfg = sherpa.SpeakerEmbeddingExtractorConfig(str(target), num_threads=2)
            extractor = sherpa.SpeakerEmbeddingExtractor(cfg)
            if model_path is None:
                _SPEAKER_EXTRACTOR = extractor
                _SPEAKER_EXTRACTOR_PROBED = True
            return extractor
        except Exception:
            if model_path is None:
                _SPEAKER_EXTRACTOR_PROBED = True
            return None


def extract_neural_speaker_embedding(
    audio_f32: Any,
    sample_rate: int = 16000,
    *,
    extractor: Any = None,
) -> list[float]:
    """Compute a 512-dim L2-normalized neural speaker embedding via local ONNX model."""
    import numpy as np

    if audio_f32 is None or len(audio_f32) < int(sample_rate * 0.35):
        return []
    ext = extractor if extractor is not None else _get_speaker_extractor()
    if ext is None:
        return []
    try:
        arr = np.asarray(audio_f32, dtype=np.float32).ravel()
        stream = ext.create_stream()
        stream.accept_waveform(sample_rate, arr)
        stream.input_finished()
        if not ext.is_ready(stream):
            return []
        vec = np.asarray(ext.compute(stream), dtype=np.float32)
        norm = float(np.linalg.norm(vec))
        if norm <= 1e-8 or not math.isfinite(norm):
            return []
        vec = vec / norm
        return [round(float(v), 5) for v in vec]
    except Exception:
        return []


def extract_voice_fingerprint(audio_f32: Any, sample_rate: int = 16000) -> list[float]:
    """Compute a lightweight 16-band log-spectral voice fingerprint (pure numpy fallback)."""
    import numpy as np

    if audio_f32 is None or len(audio_f32) < int(sample_rate * 0.25):
        return []
    arr = np.asarray(audio_f32, dtype=np.float32)
    # Keep active speech frames only so silence doesn't dilute the voice timbre.
    frame_len = 512
    hop = 256
    n_frames = max(0, (len(arr) - frame_len) // hop)
    if n_frames < 4:
        return []
    window = np.hanning(frame_len).astype(np.float32)
    freqs = np.fft.rfftfreq(frame_len, d=1.0 / sample_rate)
    # 16 log-spaced frequency bands from 100 Hz to 5500 Hz (human voice formants).
    edges = np.geomspace(100.0, 5500.0, 17)
    band_masks = [(freqs >= edges[i]) & (freqs < edges[i + 1]) for i in range(16)]

    band_energy = np.zeros(16, dtype=np.float64)
    used_frames = 0
    for idx in range(n_frames):
        frame = arr[idx * hop : idx * hop + frame_len]
        rms = float(np.sqrt(np.mean(frame * frame)))
        if rms < 0.012:
            continue
        spec = np.abs(np.fft.rfft(frame * window)) ** 2
        for b, mask in enumerate(band_masks):
            if np.any(mask):
                band_energy[b] += float(np.mean(spec[mask]))
        used_frames += 1

    if used_frames < 3:
        return []
    log_vec = np.log1p(band_energy / used_frames)
    norm = float(np.linalg.norm(log_vec))
    if norm <= 1e-8 or not math.isfinite(norm):
        return []
    return [round(float(v / norm), 5) for v in log_vec]


def _cosine_sim(a: list[float], b: list[float]) -> float:
    dot = sum(x * y for x, y in zip(a, b))
    na = math.sqrt(sum(x * x for x in a))
    nb = math.sqrt(sum(y * y for y in b))
    if na <= 1e-8 or nb <= 1e-8:
        return 0.0
    return max(0.0, min(1.0, float(dot / (na * nb))))


def adaptive_speaker_thresholds(profile: dict[str, Any], *, neural: bool = True) -> dict[str, float]:
    """Return self-calibrated accept/reject cosine similarity thresholds for the enrolled user."""
    stats = profile.get("speaker_sim_stats") or {}
    if neural:
        count = int(stats.get("neural_count") or 0)
        mean = float(stats.get("neural_mean", 0.72) or 0.72)
        std = math.sqrt(max(0.001, float(stats.get("neural_var", 0.012) or 0.012)))
        if count < 5:
            return {"accept": 0.52, "reject": 0.34, "enrolled": False}
        accept = max(0.45, min(0.72, mean - 1.8 * std))
        reject = max(0.28, min(0.46, mean - 3.0 * std))
        return {"accept": round(accept, 3), "reject": round(reject, 3), "enrolled": True}

    count = int(stats.get("spectral_count") or 0)
    mean = float(stats.get("spectral_mean", 0.80) or 0.80)
    std = math.sqrt(max(0.001, float(stats.get("spectral_var", 0.015) or 0.015)))
    if count < 5:
        return {"accept": 0.60, "reject": 0.42, "enrolled": False}
    accept = max(0.55, min(0.82, mean - 1.8 * std))
    reject = max(0.36, min(0.52, mean - 3.0 * std))
    return {"accept": round(accept, 3), "reject": round(reject, 3), "enrolled": True}


def _record_sim_stat(profile: dict[str, Any], sim: float, *, neural: bool) -> None:
    stats = profile.setdefault("speaker_sim_stats", {})
    prefix = "neural" if neural else "spectral"
    count = int(stats.get(f"{prefix}_count") or 0)
    mean = float(stats.get(f"{prefix}_mean", 0.72 if neural else 0.80))
    var = float(stats.get(f"{prefix}_var", 0.012 if neural else 0.015))
    alpha = 0.15 if count >= 4 else 0.35
    delta = sim - mean
    new_mean = (1.0 - alpha) * mean + alpha * sim
    new_var = max(0.001, min(0.05, (1.0 - alpha) * var + alpha * (delta * delta)))
    stats[f"{prefix}_mean"] = round(new_mean, 4)
    stats[f"{prefix}_var"] = round(new_var, 5)
    stats[f"{prefix}_count"] = count + 1


def speaker_similarity(
    audio_f32: Any,
    profile: dict[str, Any],
    *,
    extractor: Any = None,
    prefer_neural: bool = True,
) -> float | None:
    """Return cosine similarity [0..1] against enrolled speaker centroid (neural first, spectral fallback)."""
    if prefer_neural:
        n_centroid = profile.get("speaker_embedding_centroid") or []
        if len(n_centroid) >= 64 and int(profile.get("speaker_embedding_samples") or 0) >= 3:
            emb = extract_neural_speaker_embedding(audio_f32, extractor=extractor)
            if len(emb) == len(n_centroid):
                return _cosine_sim(emb, n_centroid)

    centroid = profile.get("speaker_centroid") or []
    if len(centroid) != 16 or int(profile.get("speaker_samples") or 0) < 3:
        return None
    fp = extract_voice_fingerprint(audio_f32)
    if len(fp) != 16:
        return None
    return _cosine_sim(fp, centroid)


def evaluate_wake_speaker_gate(
    audio_f32: Any,
    profile: dict[str, Any],
    *,
    peak_rms: float = 0.0,
    extractor: Any = None,
) -> dict[str, Any]:
    """Evaluate a wake-word audio clip against the enrolled speaker profile.

    Never hard-rejects before enrollment (<5 samples). Once enrolled:
    - Matching user voice relaxes the confidence threshold slightly (`conf_delta < 0`).
    - Clear mismatch on quiet/distant audio (e.g. TV/background) or extreme spectral/neural
      outlier is rejected before firing wake.
    - Ambiguous voice stays accepted with a modest confidence tightening (`conf_delta > 0`).
    """
    n_centroid = profile.get("speaker_embedding_centroid") or []
    n_samples = int(profile.get("speaker_embedding_samples") or 0)
    s_centroid = profile.get("speaker_centroid") or []
    s_samples = int(profile.get("speaker_samples") or 0)

    mode = "none"
    sim: float | None = None
    used_neural = False
    sample_count = 0

    if len(n_centroid) >= 64 and n_samples >= 3:
        emb = extract_neural_speaker_embedding(audio_f32, extractor=extractor)
        if len(emb) == len(n_centroid):
            sim = _cosine_sim(emb, n_centroid)
            mode = "neural"
            used_neural = True
            sample_count = n_samples

    if sim is None and len(s_centroid) == 16 and s_samples >= 3:
        fp = extract_voice_fingerprint(audio_f32)
        if len(fp) == 16:
            sim = _cosine_sim(fp, s_centroid)
            mode = "spectral"
            used_neural = False
            sample_count = s_samples

    enrolled = (n_samples >= 5) if used_neural else (s_samples >= 5)
    if mode == "none":
        enrolled = n_samples >= 5 or s_samples >= 5
        return {
            "enrolled": enrolled,
            "accepted": True,
            "similarity": None,
            "mode": mode,
            "conf_delta": 0.0,
            "accept_threshold": 0.0,
            "reject_threshold": 0.0,
            "reason": "no_embedding",
        }

    thresh = adaptive_speaker_thresholds(profile, neural=used_neural)
    accept_t = float(thresh["accept"])
    reject_t = float(thresh["reject"])
    assert sim is not None

    if not enrolled or sample_count < 5:
        return {
            "enrolled": False,
            "accepted": True,
            "similarity": round(sim, 4),
            "mode": mode,
            "conf_delta": 0.0,
            "accept_threshold": accept_t,
            "reject_threshold": reject_t,
            "reason": "not_enrolled",
        }

    if sim >= accept_t:
        return {
            "enrolled": True,
            "accepted": True,
            "similarity": round(sim, 4),
            "mode": mode,
            "conf_delta": -0.06,
            "accept_threshold": accept_t,
            "reject_threshold": reject_t,
            "reason": "speaker_match",
        }

    extreme_reject = max(0.20, reject_t - 0.12)
    if sim < reject_t and (peak_rms <= 0.0 or peak_rms < 0.035 or sim < extreme_reject):
        return {
            "enrolled": True,
            "accepted": False,
            "similarity": round(sim, 4),
            "mode": mode,
            "conf_delta": 0.12,
            "accept_threshold": accept_t,
            "reject_threshold": reject_t,
            "reason": "speaker_mismatch",
        }

    return {
        "enrolled": True,
        "accepted": True,
        "similarity": round(sim, 4),
        "mode": mode,
        "conf_delta": 0.03,
        "accept_threshold": accept_t,
        "reject_threshold": reject_t,
        "reason": "ambiguous_voice",
    }


def _blend_centroid(centroid: list[float], vec: list[float], samples: int) -> list[float] | None:
    if len(centroid) != len(vec) or samples == 0:
        return list(vec)
    alpha = max(0.04, 1.0 / (samples + 1))
    blended = [(1.0 - alpha) * c + alpha * v for c, v in zip(centroid, vec)]
    norm = math.sqrt(sum(v * v for v in blended))
    if norm <= 1e-8 or not math.isfinite(norm):
        return None
    return [round(v / norm, 5) for v in blended]


def update_speaker_profile(
    audio_f32: Any,
    profile: dict[str, Any],
    *,
    extractor: Any = None,
    force: bool = False,
) -> bool:
    """Update spectral and neural speaker centroids with outlier protection."""
    updated_any = False

    # 1. Update 512-dim neural speaker centroid when available.
    emb = extract_neural_speaker_embedding(audio_f32, extractor=extractor)
    if len(emb) >= 64:
        n_centroid = profile.get("speaker_embedding_centroid") or []
        n_samples = int(profile.get("speaker_embedding_samples") or 0)
        allow_neural = True
        if len(n_centroid) == len(emb) and n_samples >= 3:
            sim = _cosine_sim(emb, n_centroid)
            thresh = adaptive_speaker_thresholds(profile, neural=True)
            if not force and n_samples >= 5 and sim < thresh["reject"]:
                allow_neural = False
            else:
                _record_sim_stat(profile, sim, neural=True)
        if allow_neural:
            next_n = _blend_centroid(n_centroid, emb, n_samples)
            if next_n is not None:
                profile["speaker_embedding_centroid"] = next_n
                profile["speaker_embedding_samples"] = n_samples + 1
                updated_any = True

    # 2. Update 16-band spectral centroid (always available, pure numpy).
    fp = extract_voice_fingerprint(audio_f32)
    if len(fp) == 16:
        centroid = profile.get("speaker_centroid") or []
        samples = int(profile.get("speaker_samples") or 0)
        allow_spectral = True
        if len(centroid) == 16 and samples >= 3:
            sim = _cosine_sim(fp, centroid)
            thresh = adaptive_speaker_thresholds(profile, neural=False)
            if not force and samples >= 5 and sim < thresh["reject"]:
                allow_spectral = False
            else:
                _record_sim_stat(profile, sim, neural=False)
        if allow_spectral:
            next_c = _blend_centroid(centroid, fp, samples)
            if next_c is not None:
                profile["speaker_centroid"] = next_c
                profile["speaker_samples"] = samples + 1
                updated_any = True

    return updated_any


def _write_wav_f32(path: Path, audio_f32: Any, sample_rate: int = 16000) -> None:
    import numpy as np

    clipped = np.clip(np.asarray(audio_f32, dtype=np.float32), -1.0, 1.0)
    pcm = (clipped * 32767.0).astype(np.int16)
    with wave.open(str(path), "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(sample_rate)
        wf.writeframes(pcm.tobytes())


def _read_wav_f32(path: Path) -> tuple[Any, int]:
    import numpy as np

    with wave.open(str(path), "rb") as wf:
        sr = wf.getframerate()
        raw = wf.readframes(wf.getnframes())
    arr = np.frombuffer(raw, dtype=np.int16).astype(np.float32) / 32768.0
    return arr, sr


def _load_manifest(samples_dir: Path) -> list[dict[str, Any]]:
    manifest = samples_dir / "manifest.jsonl"
    if not manifest.is_file():
        return []
    rows: list[dict[str, Any]] = []
    for line in manifest.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if not line:
            continue
        try:
            obj = json.loads(line)
            if isinstance(obj, dict) and obj.get("file"):
                rows.append(obj)
        except json.JSONDecodeError:
            continue
    return rows


def _save_manifest(samples_dir: Path, rows: list[dict[str, Any]]) -> None:
    samples_dir.mkdir(parents=True, exist_ok=True)
    manifest = samples_dir / "manifest.jsonl"
    fd, tmp_name = tempfile.mkstemp(prefix=".manifest.", suffix=".tmp", dir=str(samples_dir))
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            for row in rows:
                fh.write(json.dumps(row, ensure_ascii=False) + "\n")
            fh.flush()
            os.fsync(fh.fileno())
        os.replace(tmp_name, manifest)
    finally:
        try:
            if os.path.exists(tmp_name):
                os.unlink(tmp_name)
        except OSError:
            pass


def save_training_sample(
    audio_f32: Any,
    transcript: str,
    *,
    lang: str = "",
    source: str = "manual",
    corrected: bool = False,
    speaker_sim: float | None = None,
    sample_rate: int = 16000,
    samples_dir: Path | None = None,
    max_samples: int = 200,
    profile: dict[str, Any] | None = None,
) -> Path | None:
    """Persist a bounded local audio+transcript clip for recalibration and fine-tuning."""
    if audio_f32 is None or not (transcript or "").strip():
        return None
    dur_s = len(audio_f32) / float(sample_rate)
    if dur_s < 0.35 or dur_s > 22.0:
        return None

    target_dir = samples_dir or default_samples_dir()
    target_dir.mkdir(parents=True, exist_ok=True)
    ts_ms = int(time.time() * 1000)
    tag = "corr" if corrected else source
    clip_name = f"clip_{ts_ms}_{tag}.wav"
    clip_path = target_dir / clip_name
    seq = 1
    while clip_path.exists():
        clip_name = f"clip_{ts_ms}_{seq}_{tag}.wav"
        clip_path = target_dir / clip_name
        seq += 1
    _write_wav_f32(clip_path, audio_f32, sample_rate=sample_rate)

    rows = _load_manifest(target_dir)
    rows.append({
        "file": clip_name,
        "text": transcript.strip(),
        "language": (lang or "").strip().lower()[:2],
        "source": source,
        "corrected": bool(corrected),
        "duration_s": round(dur_s, 2),
        "speaker_sim": round(float(speaker_sim), 4) if speaker_sim is not None else None,
        "ts": round(time.time(), 1),
    })

    # Enforce bounded disk usage, evicting oldest non-corrected clips first.
    while len(rows) > max_samples:
        evict_idx = next((i for i, r in enumerate(rows) if not r.get("corrected")), 0)
        removed = rows.pop(evict_idx)
        old_file = target_dir / str(removed.get("file") or "")
        try:
            if old_file.is_file():
                old_file.unlink()
        except OSError:
            pass

    _save_manifest(target_dir, rows)
    if profile is not None:
        profile["saved_clips_count"] = len(rows)
    return clip_path


def update_last_sample_transcript(
    intended_text: str,
    *,
    expected_text: str | None = None,
    samples_dir: Path | None = None,
) -> bool:
    """Mark the most recent matching saved audio clip with the user's correction."""
    target_dir = samples_dir or default_samples_dir()
    rows = _load_manifest(target_dir)
    intended = (intended_text or "").strip()
    if not rows or not intended:
        return False
    target_idx = len(rows) - 1
    if expected_text is not None:
        def _norm_match(val: str) -> str:
            return " ".join(re.sub(r"[^\w\s]", "", str(val or "").lower()).split())

        exp_norm = _norm_match(expected_text)
        if exp_norm:
            matched_idx: int | None = None
            for idx in range(len(rows) - 1, max(-1, len(rows) - 6), -1):
                if _norm_match(str(rows[idx].get("text") or "")) == exp_norm:
                    matched_idx = idx
                    break
            if matched_idx is None:
                return False
            target_idx = matched_idx
    rows[target_idx]["original_text"] = rows[target_idx].get("text", "")
    rows[target_idx]["text"] = intended
    rows[target_idx]["corrected"] = True
    _save_manifest(target_dir, rows)
    return True


def recalibrate_from_samples(
    profile: dict[str, Any],
    *,
    samples_dir: Path | None = None,
    extractor: Any = None,
) -> dict[str, Any]:
    """Rebuild outlier-filtered speaker centroids and similarity stats from saved local clips."""
    import numpy as np

    target_dir = samples_dir or default_samples_dir()
    rows = _load_manifest(target_dir)
    neural_vecs: list[list[float]] = []
    spectral_vecs: list[list[float]] = []
    used_clips = 0

    for row in rows:
        wav_path = target_dir / str(row.get("file") or "")
        if not wav_path.is_file():
            continue
        try:
            audio_f32, sr = _read_wav_f32(wav_path)
        except Exception:
            continue
        if sr != 16000 or len(audio_f32) < 5600:
            continue
        used_clips += 1
        n_vec = extract_neural_speaker_embedding(audio_f32, sample_rate=sr, extractor=extractor)
        if len(n_vec) >= 64:
            neural_vecs.append(n_vec)
        s_vec = extract_voice_fingerprint(audio_f32, sample_rate=sr)
        if len(s_vec) == 16:
            spectral_vecs.append(s_vec)

    def _robust_centroid(vecs: list[list[float]]) -> tuple[list[float], float, float, int]:
        if not vecs:
            return ([], 0.0, 0.0, 0)
        mat = np.asarray(vecs, dtype=np.float64)
        mean_vec = np.mean(mat, axis=0)
        norm = float(np.linalg.norm(mean_vec))
        if norm <= 1e-8:
            return ([], 0.0, 0.0, 0)
        mean_vec /= norm
        sims = mat @ mean_vec
        if len(vecs) >= 4:
            med = float(np.median(sims))
            keep = sims >= max(0.35, med - 0.18)
            if int(np.sum(keep)) >= 2:
                mat = mat[keep]
                mean_vec = np.mean(mat, axis=0)
                mean_vec /= float(np.linalg.norm(mean_vec))
                sims = mat @ mean_vec
        return (
            [round(float(v), 5) for v in mean_vec],
            round(float(np.mean(sims)), 4),
            round(max(0.001, float(np.var(sims))), 5),
            int(len(mat)),
        )

    n_centroid, n_mean, n_var, n_kept = _robust_centroid(neural_vecs)
    s_centroid, s_mean, s_var, s_kept = _robust_centroid(spectral_vecs)

    stats = profile.setdefault("speaker_sim_stats", {})
    if n_centroid:
        profile["speaker_embedding_centroid"] = n_centroid
        profile["speaker_embedding_samples"] = n_kept
        stats["neural_mean"] = n_mean
        stats["neural_var"] = n_var
        stats["neural_count"] = n_kept
    if s_centroid:
        profile["speaker_centroid"] = s_centroid
        profile["speaker_samples"] = s_kept
        stats["spectral_mean"] = s_mean
        stats["spectral_var"] = s_var
        stats["spectral_count"] = s_kept

    profile["saved_clips_count"] = len(rows)
    return {
        "clips_scanned": used_clips,
        "neural_kept": n_kept,
        "spectral_kept": s_kept,
        "neural_mean_sim": n_mean,
        "spectral_mean_sim": s_mean,
    }


def export_finetune_dataset(
    output_dir: Path,
    *,
    samples_dir: Path | None = None,
) -> dict[str, Any]:
    """Export collected audio+transcript clips as a Whisper/HuggingFace fine-tuning dataset."""
    src_dir = samples_dir or default_samples_dir()
    rows = _load_manifest(src_dir)
    out_dir = Path(output_dir).expanduser()
    audio_out = out_dir / "audio"
    audio_out.mkdir(parents=True, exist_ok=True)

    exported = 0
    corrected_count = 0
    meta_path = out_dir / "metadata.jsonl"
    with meta_path.open("w", encoding="utf-8") as fh:
        for row in rows:
            fname = str(row.get("file") or "")
            src_wav = src_dir / fname
            if not src_wav.is_file():
                continue
            shutil.copy2(src_wav, audio_out / fname)
            record = {
                "file_name": f"audio/{fname}",
                "transcription": str(row.get("text") or "").strip(),
                "language": str(row.get("language") or ""),
                "corrected": bool(row.get("corrected", False)),
                "duration_s": float(row.get("duration_s") or 0.0),
            }
            fh.write(json.dumps(record, ensure_ascii=False) + "\n")
            exported += 1
            if record["corrected"]:
                corrected_count += 1
    return {
        "output_dir": str(out_dir),
        "exported_clips": exported,
        "corrected_clips": corrected_count,
        "metadata_path": str(meta_path),
    }


def record_successful_interaction(
    prompt: str,
    via: str,
    summary: str,
    profile: dict[str, Any],
    from_voice: bool = False,
) -> None:
    record_vocabulary(prompt, profile, weight=2 if from_voice else 1)
    if from_voice:
        profile["total_voice_turns"] = int(profile.get("total_voice_turns") or 0) + 1
    history = profile.setdefault("intent_history", [])
    history.append({
        "prompt": (prompt or "").strip()[:140],
        "via": via,
        "summary": (summary or "").strip()[:100],
        "ts": round(time.time(), 1),
    })


def build_habit_hint(profile: dict[str, Any]) -> str:
    """Build a compact user-preference hint for cloud LLM turns when learned aliases exist."""
    aliases = profile.get("aliases") or {}
    if not aliases:
        return ""
    pairs = [f'"{k}" -> "{v}"' for k, v in list(aliases.items())[:8]]
    return "[User learned shortcuts: " + "; ".join(pairs) + "]"


def profile_stats(profile: dict[str, Any]) -> dict[str, int]:
    user_corrections = sum(
        1 for k, v in (profile.get("corrections") or {}).items()
        if SEED_CORRECTIONS.get(k) != v
    )
    ws = profile.get("wake_stats") or {}
    return {
        "speakerSamples": int(profile.get("speaker_samples") or 0),
        "neuralSamples": int(profile.get("speaker_embedding_samples") or 0),
        "voiceTurns": int(profile.get("total_voice_turns") or 0),
        "corrections": user_corrections,
        "aliases": len(profile.get("aliases") or {}),
        "vocabCount": len(profile.get("vocab_counts") or {}),
        "wakeTruePositives": int(ws.get("true_positives") or 0),
        "wakeFalsePositives": int(ws.get("false_positives") or 0),
        "savedClips": int(profile.get("saved_clips_count") or 0),
    }


def main() -> int:
    parser = argparse.ArgumentParser(description="Quick Agent adaptive voice/intent memory")
    parser.add_argument("--profile-file", default="", help="Override voice_profile.json path")
    parser.add_argument("--samples-dir", default="", help="Override voice_samples directory path")
    parser.add_argument("--stats", action="store_true", help="Print profile stats JSON")
    parser.add_argument("--learn-correction", nargs=2, metavar=("HEARD", "INTENDED"))
    parser.add_argument("--learn-alias", nargs=2, metavar=("TRIGGER", "ACTION"))
    parser.add_argument("--recalibrate", action="store_true", help="Rebuild outlier-filtered speaker profile from saved clips")
    parser.add_argument("--export-dataset", default="", metavar="DIR", help="Export Whisper fine-tuning dataset to DIR")
    args = parser.parse_args()

    path = Path(args.profile_file).expanduser() if args.profile_file else default_profile_path()
    sdir = Path(args.samples_dir).expanduser() if args.samples_dir else default_samples_dir()
    prof = load_profile(path)

    if args.learn_correction:
        learned = learn_correction(args.learn_correction[0], args.learn_correction[1], prof)
        relabelled = update_last_sample_transcript(
            args.learn_correction[1],
            expected_text=args.learn_correction[0],
            samples_dir=sdir,
        )
        save_profile(prof, path)
        print(json.dumps({"ok": True, "learned": learned, "relabelled": relabelled, "stats": profile_stats(prof)}, ensure_ascii=False))
        return 0
    if args.learn_alias:
        learn_alias(args.learn_alias[0], args.learn_alias[1], prof)
        save_profile(prof, path)
        print(json.dumps({"ok": True, "stats": profile_stats(prof)}, ensure_ascii=False))
        return 0
    if args.recalibrate:
        summary = recalibrate_from_samples(prof, samples_dir=sdir)
        save_profile(prof, path)
        print(json.dumps({"ok": True, "recalibration": summary, "stats": profile_stats(prof)}, ensure_ascii=False))
        return 0
    if args.export_dataset:
        report = export_finetune_dataset(Path(args.export_dataset), samples_dir=sdir)
        print(json.dumps({"ok": True, **report}, ensure_ascii=False))
        return 0
    print(json.dumps(profile_stats(prof), ensure_ascii=False))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

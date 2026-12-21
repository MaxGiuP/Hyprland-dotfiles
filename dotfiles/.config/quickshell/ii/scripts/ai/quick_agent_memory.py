#!/usr/bin/env python3
"""Persistent adaptive voice recognition & intent learning profile for Quick Agent.

Stores user-specific speech vocabulary, mishearing corrections, custom command aliases,
per-microphone acoustic/VAD calibration, and a lightweight spectral speaker fingerprint
at `~/.local/state/quickshell/user/quick-agent/voice_profile.json`.
"""

from __future__ import annotations

import argparse
from difflib import SequenceMatcher
import json
import math
import os
from pathlib import Path
import re
import sys
import tempfile
import time
from typing import Any

SEED_VOCABULARY: list[str] = [
    "Hey Agent",
    "Quick Agent",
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
}

SPOKEN_CORRECTION_RE = re.compile(
    r"^\s*(?:no[,\s]+|sorry[,\s]+|actually[,\s]+)?(?:i\s+(?:meant|said)|not\s+that[,\s]+i\s+(?:meant|said)|change\s+that\s+to)\s+(.+?)\s*$",
    re.IGNORECASE,
)

TEACH_ALIAS_RE = re.compile(
    r"^\s*(?:please\s+)?(?:remember\s+(?:that\s+)?)?"
    r"(?:when\s+i\s+say\s+[\"']?(?P<trig1>[^\"']+?)[\"']?\s*(?:,|then\s+)?(?:mean|do|run|execute|open|switch\s+to)\s+[\"']?(?P<act1>.+?)[\"']?"
    r"|(?:always\s+)?treat\s+[\"']?(?P<trig2>[^\"']+?)[\"']?\s+as\s+[\"']?(?P<act2>.+?)[\"']?"
    r"|remember\s+[\"']?(?P<trig3>[^\"']+?)[\"']?\s+means\s+[\"']?(?P<act3>.+?)[\"']?)\s*[.!?]*$",
    re.IGNORECASE,
)

WORD_TOKEN_RE = re.compile(r"[A-Za-z0-9][A-Za-z0-9._+-]{1,32}")
STOP_WORDS = {
    "the", "and", "for", "with", "that", "this", "from", "have", "what", "when",
    "where", "which", "your", "into", "about", "there", "their", "them", "then",
    "just", "please", "could", "would", "should", "make", "sure", "want", "need",
    "like", "back", "here", "over", "some", "more", "very", "also", "been", "will",
    "can", "you", "are", "not", "all", "but", "now", "out", "get", "how", "why",
}


def default_profile_path() -> Path:
    base = Path(os.environ.get("XDG_STATE_HOME") or (Path.home() / ".local/state"))
    return base / "quickshell/user/quick-agent/voice_profile.json"


def empty_profile() -> dict[str, Any]:
    return {
        "version": 1,
        "corrections": dict(SEED_CORRECTIONS),
        "aliases": {},
        "vocab_counts": {},
        "mic_profiles": {},
        "speaker_centroid": [],
        "speaker_samples": 0,
        "intent_history": [],
        "total_voice_turns": 0,
        "updated_at": time.time(),
    }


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
    for key, default_val in (
        ("aliases", {}),
        ("vocab_counts", {}),
        ("mic_profiles", {}),
        ("speaker_centroid", []),
        ("intent_history", []),
    ):
        if not isinstance(prof.get(key), type(default_val)):
            prof[key] = default_val
    return prof


def save_profile(profile: dict[str, Any], path: Path | None = None) -> None:
    target = path or default_profile_path()
    target.parent.mkdir(parents=True, exist_ok=True)
    profile["updated_at"] = time.time()
    # Keep bounded history and vocab size.
    if len(profile.get("intent_history") or []) > 80:
        profile["intent_history"] = profile["intent_history"][-80:]
    vocab = profile.get("vocab_counts") or {}
    if len(vocab) > 250:
        top = sorted(vocab.items(), key=lambda kv: kv[1], reverse=True)[:200]
        profile["vocab_counts"] = dict(top)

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
    """Build a personalized Whisper initial_prompt biased toward Max's vocabulary."""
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

    h_tokens = re.findall(r"[A-Za-z0-9'-]+", h_raw)
    i_tokens = re.findall(r"[A-Za-z0-9'-]+", i_raw)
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

    # Boost intended vocabulary terms for Whisper's initial_prompt.
    record_vocabulary(i_raw, profile, weight=3)
    return learned


def parse_teach_command(text: str) -> tuple[str, str] | None:
    """Parse explicit user teaching like 'When I say trading mean open Brave'."""
    match = TEACH_ALIAS_RE.match((text or "").strip())
    if not match:
        return None
    trig = (match.group("trig1") or match.group("trig2") or match.group("trig3") or "").strip()
    act = (match.group("act1") or match.group("act2") or match.group("act3") or "").strip()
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
    for token in WORD_TOKEN_RE.findall(text or ""):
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
    pause_chunks = int(round(max(10, min(16, float(mic.get("silence_chunks", 12))))))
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
) -> None:
    if not mic_source:
        mic_source = "default"
    mics = profile.setdefault("mic_profiles", {})
    entry = mics.get(mic_source) or {"noise_floor": 0.004, "speech_rms": 0.045, "samples": 0, "silence_chunks": 12}
    alpha = 0.22 if entry["samples"] >= 3 else 0.45
    if 0.0002 <= noise_floor <= 0.08:
        entry["noise_floor"] = round((1 - alpha) * float(entry["noise_floor"]) + alpha * float(noise_floor), 5)
    if 0.008 <= peak_rms <= 0.95:
        entry["speech_rms"] = round((1 - alpha) * float(entry["speech_rms"]) + alpha * float(peak_rms), 5)
    entry["samples"] = int(entry.get("samples", 0)) + 1
    mics[mic_source] = entry


def extract_voice_fingerprint(audio_f32: Any, sample_rate: int = 16000) -> list[float]:
    """Compute a lightweight 16-band log-spectral voice fingerprint (pure numpy)."""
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


def speaker_similarity(audio_f32: Any, profile: dict[str, Any]) -> float | None:
    """Return cosine similarity [0..1] against learned speaker centroid, or None if unenrolled."""
    centroid = profile.get("speaker_centroid") or []
    if len(centroid) != 16 or int(profile.get("speaker_samples") or 0) < 3:
        return None
    fp = extract_voice_fingerprint(audio_f32)
    if len(fp) != 16:
        return None
    dot = sum(a * b for a, b in zip(fp, centroid))
    return max(0.0, min(1.0, float(dot)))


def update_speaker_profile(audio_f32: Any, profile: dict[str, Any]) -> bool:
    fp = extract_voice_fingerprint(audio_f32)
    if len(fp) != 16:
        return False
    centroid = profile.get("speaker_centroid") or []
    samples = int(profile.get("speaker_samples") or 0)
    if len(centroid) != 16 or samples == 0:
        profile["speaker_centroid"] = fp
        profile["speaker_samples"] = 1
        return True
    alpha = max(0.05, 1.0 / (samples + 1))
    blended = [(1.0 - alpha) * c + alpha * f for c, f in zip(centroid, fp)]
    norm = math.sqrt(sum(v * v for v in blended))
    if norm <= 1e-8:
        return False
    profile["speaker_centroid"] = [round(v / norm, 5) for v in blended]
    profile["speaker_samples"] = samples + 1
    return True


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
    return {
        "speakerSamples": int(profile.get("speaker_samples") or 0),
        "voiceTurns": int(profile.get("total_voice_turns") or 0),
        "corrections": user_corrections,
        "aliases": len(profile.get("aliases") or {}),
        "vocabCount": len(profile.get("vocab_counts") or {}),
    }


def main() -> int:
    parser = argparse.ArgumentParser(description="Quick Agent adaptive voice/intent memory")
    parser.add_argument("--profile-file", default="", help="Override voice_profile.json path")
    parser.add_argument("--stats", action="store_true", help="Print profile stats JSON")
    parser.add_argument("--learn-correction", nargs=2, metavar=("HEARD", "INTENDED"))
    parser.add_argument("--learn-alias", nargs=2, metavar=("TRIGGER", "ACTION"))
    args = parser.parse_args()

    path = Path(args.profile_file).expanduser() if args.profile_file else default_profile_path()
    prof = load_profile(path)

    if args.learn_correction:
        learned = learn_correction(args.learn_correction[0], args.learn_correction[1], prof)
        save_profile(prof, path)
        print(json.dumps({"ok": True, "learned": learned, "stats": profile_stats(prof)}, ensure_ascii=False))
        return 0
    if args.learn_alias:
        learn_alias(args.learn_alias[0], args.learn_alias[1], prof)
        save_profile(prof, path)
        print(json.dumps({"ok": True, "stats": profile_stats(prof)}, ensure_ascii=False))
        return 0
    print(json.dumps(profile_stats(prof), ensure_ascii=False))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

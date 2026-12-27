#!/usr/bin/env python3
"""Read Quick Agent text from stdin using local multilingual neural TTS:
- English: Kokoro-82M (24kHz, bf_emma) -> Piper en_US-lessac -> espeak-ng en-gb
- Italian: Kokoro-82M (24kHz, if_sara) -> espeak-ng it
- German:  Piper de_DE-thorsten-medium -> espeak-ng de
"""

from __future__ import annotations

import argparse
import io
import os
from pathlib import Path
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import wave

FENCED_CODE_RE = re.compile(r"```[\s\S]*?```")
MARKDOWN_LINK_RE = re.compile(r"\[([^\]]+)\]\([^)]+\)")
HEADER_RE = re.compile(r"^\s{0,3}#{1,6}\s+", re.MULTILINE)
BULLET_RE = re.compile(r"^\s*(?:[-*+]|\d+[.)])\s+", re.MULTILINE)
EMPHASIS_RE = re.compile(r"[*_~]+")
WHITESPACE_RE = re.compile(r"\s+")
SENTENCE_END_RE = re.compile(r"[.!?](?:\s+|$)")
WORD_RE = re.compile(r"[a-zàèéìòùäöüß]+", re.IGNORECASE)

_IT_STOPWORDS = {
    "ciao", "salve", "ecco", "allora", "quindi", "grazie", "prego", "scusa", "subito",
    "sono", "sei", "siamo", "siete", "stato", "stata", "stati", "state",
    "non", "che", "chi", "cui", "per", "con", "tra", "fra",
    "una", "uno", "un", "gli", "dei", "degli", "delle", "della", "dello", "del",
    "alla", "allo", "alle", "agli", "nel", "nella", "nello", "nelle", "negli",
    "sul", "sulla", "sullo", "sulle", "sugli", "dal", "dalla", "dallo",
    "questo", "questa", "questi", "queste", "quello", "quella", "quelli", "quelle",
    "anche", "molto", "poco", "come", "dove", "quando", "perché", "perche",
    "puoi", "può", "posso", "devo", "devi", "vuoi", "voglio", "fare", "fatto",
    "hai", "abbiamo", "hanno", "avere", "essere", "tutto", "tutta", "tutti", "tutte",
    "bene", "male", "oggi", "domani", "ieri", "adesso", "sempre", "ancora",
    "già", "più", "così", "però", "cioè", "dunque", "invece", "senza", "dopo", "prima",
    "apri", "chiudi", "ferma", "mostra", "cerca", "leggi", "pannello", "finestra", "codice",
}

_DE_STOPWORDS = {
    "hallo", "moin", "servus", "guten", "bitte", "danke", "vielen", "genau", "ja", "nein",
    "ich", "du", "er", "sie", "es", "wir", "ihr", "mich", "dich", "mir", "dir", "uns", "euch",
    "bin", "bist", "ist", "sind", "seid", "war", "waren", "wird", "werden", "wurde",
    "habe", "hast", "hat", "haben", "habt", "hatte", "kann", "kannst", "können", "muss", "soll", "will",
    "und", "oder", "aber", "denn", "weil", "dass", "wenn", "obwohl", "sondern",
    "nicht", "kein", "keine", "keinen", "keinem", "keiner", "nichts", "nie",
    "der", "die", "das", "den", "dem", "des", "ein", "eine", "einen", "einem", "einer", "eines",
    "für", "mit", "von", "zu", "zum", "zur", "auf", "aus", "bei", "beim", "nach", "über", "unter", "durch",
    "wie", "was", "wer", "wo", "wann", "warum", "wieso", "welche", "welcher", "welches",
    "hier", "dort", "jetzt", "dann", "noch", "auch", "schon", "nur", "sehr", "mehr", "weniger",
    "mein", "meine", "dein", "deine", "sein", "seine", "unser", "unsere",
    "öffne", "öffnen", "schließe", "schließen", "zeige", "suche", "datei", "fenster", "anzeigen",
}

_EN_STOPWORDS = {
    "the", "and", "or", "but", "not", "with", "for", "from", "into", "about",
    "this", "that", "these", "those", "there", "here", "where", "when", "what", "which", "who", "how", "why",
    "you", "your", "yours", "we", "our", "they", "their", "them", "its",
    "is", "are", "was", "were", "be", "been", "being", "am",
    "have", "has", "had", "do", "does", "did", "done",
    "can", "could", "will", "would", "should", "may", "might", "must",
    "all", "some", "any", "more", "most", "very", "just", "only", "also", "now", "then",
    "please", "yes", "hello", "hey", "okay", "check", "open", "close", "show", "run", "code", "panel",
}

_CODE_PLACEHOLDER: dict[str, str] = {
    "en": " Code is shown in the panel. ",
    "it": " Il codice è mostrato nel pannello. ",
    "de": " Der Code wird im Panel angezeigt. ",
}


def normalize_lang_code(lang: str = "") -> str:
    raw = (lang or "").strip().lower()
    if not raw or raw == "auto":
        return ""
    base = re.split(r"[-_]", raw)[0]
    if base in {"ger", "deu", "de"}:
        return "de"
    if base in {"ita", "it"}:
        return "it"
    if base in {"eng", "en"}:
        return "en"
    return base


def detect_speech_language(text: str, hint: str = "") -> str:
    """Detect EN/IT/DE from spoken reply text, falling back to an optional hint."""
    norm_hint = normalize_lang_code(hint)
    low = (text or "").lower()
    words = WORD_RE.findall(low)
    if not words:
        return norm_hint or "en"

    scores = {"en": 0.0, "it": 0.0, "de": 0.0}
    # Diacritics are strong signals for German & Italian.
    for ch in low:
        if ch in "äöüß":
            scores["de"] += 2.5
        elif ch in "àèéìòù":
            scores["it"] += 2.0

    for w in words:
        if w in _DE_STOPWORDS:
            scores["de"] += 1.2
        if w in _IT_STOPWORDS:
            scores["it"] += 1.2
        if w in _EN_STOPWORDS:
            scores["en"] += 1.0

    best_lang, best_score = max(scores.items(), key=lambda kv: kv[1])
    if norm_hint in scores:
        hint_score = scores[norm_hint]
        # Let strong text evidence override a stale hint (e.g. code-switching mid-session).
        if best_score >= max(2.5, hint_score + 2.0):
            return best_lang
        if hint_score >= best_score - 1.0:
            return norm_hint
    if best_score >= 1.2:
        return best_lang
    return norm_hint or "en"


def clean_text_for_speech(text: str, max_chars: int = 420, lang: str = "") -> str:
    """Convert Markdown agent output into concise plain text suitable for TTS."""
    raw = text or ""
    effective_lang = detect_speech_language(raw, lang)
    cleaned = FENCED_CODE_RE.sub(_CODE_PLACEHOLDER.get(effective_lang, _CODE_PLACEHOLDER["en"]), raw)
    cleaned = MARKDOWN_LINK_RE.sub(r"\1", cleaned)
    cleaned = cleaned.replace("`", "")
    cleaned = HEADER_RE.sub("", cleaned)
    cleaned = BULLET_RE.sub("", cleaned)
    cleaned = EMPHASIS_RE.sub("", cleaned)
    cleaned = WHITESPACE_RE.sub(" ", cleaned).strip()

    if not cleaned or max_chars <= 0 or len(cleaned) <= max_chars:
        return cleaned

    window = cleaned[:max_chars]
    last_end = -1
    for match in SENTENCE_END_RE.finditer(window):
        last_end = match.end()
    if last_end > 0:
        return window[:last_end].strip()

    cut = window.rstrip()
    space_idx = cut.rfind(" ")
    if space_idx > 0:
        cut = cut[:space_idx]
    return cut.rstrip(".,;:!?-") + "..."


def split_sentences_for_speech(text: str, max_chunk_chars: int = 220) -> list[str]:
    """Split cleaned speech text into natural sentence chunks for low-latency streaming TTS."""
    cleaned = WHITESPACE_RE.sub(" ", (text or "")).strip()
    if not cleaned:
        return []
    raw_parts = re.split(r"(?<=[.!?])\s+", cleaned)
    chunks: list[str] = []
    for part in raw_parts:
        part = part.strip()
        if not part:
            continue
        if len(part) <= max_chunk_chars:
            # Merge ultra-short leading interjections ("Sure.", "Okay.") with next clause for smooth prosody.
            if chunks and len(chunks[-1]) < 24 and len(chunks[-1]) + 1 + len(part) <= max_chunk_chars:
                chunks[-1] = f"{chunks[-1]} {part}"
            else:
                chunks.append(part)
        else:
            # Split long run-on sentences at clause boundaries (; : , —).
            sub_parts = re.split(r"(?<=[;:,])\s+", part)
            buf = ""
            for sub in sub_parts:
                sub = sub.strip()
                if not sub:
                    continue
                if not buf:
                    buf = sub
                elif len(buf) + 1 + len(sub) <= max_chunk_chars:
                    buf = f"{buf} {sub}"
                else:
                    chunks.append(buf)
                    buf = sub
            if buf:
                chunks.append(buf)
    return chunks


def memory_file(data: bytes) -> int:
    with tempfile.TemporaryFile() as stream:
        stream.write(data)
        stream.seek(0)
        fd = os.dup(stream.fileno())
    os.set_inheritable(fd, True)
    return fd


def _resolve_kokoro_voice(kokoro: object, voice_name: str = "", target_lang: str = "en") -> tuple[object, str]:
    chosen = (voice_name or os.environ.get("QUICK_AGENT_VOICE") or "").strip()
    available = set(kokoro.get_voices())  # type: ignore[attr-defined]
    if target_lang == "it":
        if chosen and chosen in available and chosen.startswith(("if_", "im_")):
            return chosen, "it"
        for fallback in ("if_sara", "im_nicola"):
            if fallback in available:
                return fallback, "it"
        return "if_sara", "it"
    if chosen and chosen in available and not chosen.startswith(("if_", "im_")):
        lang = "en-gb" if chosen.startswith(("bf_", "bm_")) else "en-us"
        return chosen, lang
    for fallback in ("bf_emma", "bf_isabella", "bf_alice", "bf_lily"):
        if fallback in available:
            return fallback, "en-gb"
    return "bf_emma", "en-gb"


def _fade_pcm_i16(samples: object, sample_rate: int) -> bytes:
    import numpy as np

    pcm = np.asarray(samples, dtype=np.float32)
    fade = min(int(sample_rate * 0.012), len(pcm) // 4)
    if fade > 1:
        ramp = np.linspace(0.0, 1.0, fade, dtype=np.float32)
        pcm[:fade] *= ramp
        pcm[-fade:] *= ramp[::-1]
    return np.clip(pcm * 32767.0, -32768.0, 32767.0).astype(np.int16).tobytes()


def synthesize_kokoro(
    model: Path,
    voices: Path,
    text: str,
    speed: float = 1.04,
    voice_name: str = "",
    target_lang: str = "en",
) -> bytes:
    from kokoro_onnx import Kokoro

    clamped_speed = max(0.7, min(1.8, float(speed or 1.04)))
    kokoro = Kokoro(str(model), str(voices))
    voice_arg, lang = _resolve_kokoro_voice(kokoro, voice_name, target_lang)

    samples, sample_rate = kokoro.create(text, voice=voice_arg, speed=clamped_speed, lang=lang)
    if samples is None or len(samples) == 0:
        raise ValueError("Empty Kokoro speech")

    pcm_bytes = _fade_pcm_i16(samples, int(sample_rate))
    audio = io.BytesIO()
    with wave.open(audio, "wb") as wav:
        wav.setnchannels(1)
        wav.setsampwidth(2)
        wav.setframerate(int(sample_rate))
        wav.writeframes(pcm_bytes)
    return audio.getvalue()


def stream_kokoro_pacat(
    model: Path,
    voices: Path,
    sentences: list[str],
    pacat_bin: str,
    speed: float = 1.04,
    voice_name: str = "",
    target_lang: str = "en",
) -> bool:
    """Synthesize and stream sentences incrementally into pacat for low first-word latency and instant interrupt."""
    from kokoro_onnx import Kokoro

    if not sentences:
        return True
    clamped_speed = max(0.7, min(1.8, float(speed or 1.04)))
    kokoro = Kokoro(str(model), str(voices))
    voice_arg, lang = _resolve_kokoro_voice(kokoro, voice_name, target_lang)

    first_samples, sample_rate = kokoro.create(sentences[0], voice=voice_arg, speed=clamped_speed, lang=lang)
    if first_samples is None or len(first_samples) == 0:
        return False

    proc = subprocess.Popen(
        [
            pacat_bin,
            "--playback",
            "--raw",
            "--format=s16le",
            f"--rate={int(sample_rate)}",
            "--channels=1",
            "--latency-msec=40",
        ],
        stdin=subprocess.PIPE,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )

    def _stop_child(_signum: int, _frame: object) -> None:
        try:
            if proc.poll() is None:
                proc.kill()
        except Exception:
            pass
        raise SystemExit(0)

    signal.signal(signal.SIGTERM, _stop_child)
    signal.signal(signal.SIGINT, _stop_child)

    pause_bytes = b"\x00\x00" * int(sample_rate * 0.055)
    try:
        assert proc.stdin is not None
        proc.stdin.write(_fade_pcm_i16(first_samples, int(sample_rate)))
        proc.stdin.flush()
        for sent in sentences[1:]:
            if proc.poll() is not None:
                break
            seg_samples, _ = kokoro.create(sent, voice=voice_arg, speed=clamped_speed, lang=lang)
            if seg_samples is not None and len(seg_samples) > 0:
                proc.stdin.write(pause_bytes)
                proc.stdin.write(_fade_pcm_i16(seg_samples, int(sample_rate)))
                proc.stdin.flush()
        proc.stdin.close()
        proc.wait()
        return True
    except BrokenPipeError:
        return True
    finally:
        if proc.poll() is None:
            proc.terminate()


def synthesize_piper(model: Path, text: str, speed: float = 1.05) -> bytes:
    from piper_tts import PiperVoice, SynthesisConfig

    clamped_speed = max(0.6, min(2.0, float(speed or 1.05)))
    length_scale = round(1.0 / clamped_speed, 3)
    voice = PiperVoice.load(model)
    audio = io.BytesIO()
    with wave.open(audio, "wb") as wav:
        voice.synthesize_wav(text, wav, SynthesisConfig(length_scale=length_scale))
        if not wav.getnframes():
            raise ValueError("Empty speech")
    return audio.getvalue()


def stream_piper_pacat(model: Path, sentences: list[str], pacat_bin: str, speed: float = 1.05) -> bool:
    """Synthesize and stream Piper sentences incrementally into pacat (used for German)."""
    from piper_tts import PiperVoice, SynthesisConfig

    if not sentences:
        return True
    clamped_speed = max(0.6, min(2.0, float(speed or 1.05)))
    length_scale = round(1.0 / clamped_speed, 3)
    voice = PiperVoice.load(model)
    cfg = SynthesisConfig(length_scale=length_scale)

    def _synth_raw(seg_text: str) -> tuple[bytes, int]:
        buf = io.BytesIO()
        with wave.open(buf, "wb") as wav:
            voice.synthesize_wav(seg_text, wav, cfg)
            sr = wav.getframerate()
            frames = wav.getnframes()
        if not frames:
            return b"", 0
        buf.seek(0)
        with wave.open(buf, "rb") as wav_r:
            return wav_r.readframes(wav_r.getnframes()), sr

    first_pcm, sample_rate = _synth_raw(sentences[0])
    if not first_pcm:
        return False

    proc = subprocess.Popen(
        [
            pacat_bin,
            "--playback",
            "--raw",
            "--format=s16le",
            f"--rate={int(sample_rate)}",
            "--channels=1",
            "--latency-msec=40",
        ],
        stdin=subprocess.PIPE,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )

    def _stop_child(_signum: int, _frame: object) -> None:
        try:
            if proc.poll() is None:
                proc.kill()
        except Exception:
            pass
        raise SystemExit(0)

    signal.signal(signal.SIGTERM, _stop_child)
    signal.signal(signal.SIGINT, _stop_child)

    pause_bytes = b"\x00\x00" * int(sample_rate * 0.055)
    try:
        assert proc.stdin is not None
        proc.stdin.write(first_pcm)
        proc.stdin.flush()
        for sent in sentences[1:]:
            if proc.poll() is not None:
                break
            seg_pcm, _ = _synth_raw(sent)
            if seg_pcm:
                proc.stdin.write(pause_bytes)
                proc.stdin.write(seg_pcm)
                proc.stdin.flush()
        proc.stdin.close()
        proc.wait()
        return True
    except BrokenPipeError:
        return True
    finally:
        if proc.poll() is None:
            proc.terminate()


def main() -> None:
    parser = argparse.ArgumentParser(description="Quick Agent local multilingual neural TTS")
    parser.add_argument("--speed", type=float, default=1.04, help="Playback speed multiplier (0.7-1.8)")
    parser.add_argument("--voice", type=str, default="", help="Optional Kokoro voice ID (e.g. bf_emma, if_sara, im_nicola)")
    parser.add_argument("--lang", type=str, default="auto", help="Speech language hint: auto, en, it, or de")
    parser.add_argument("--max-chars", type=int, default=420, help="Maximum spoken character budget")
    args, _ = parser.parse_known_args()
    speed = max(0.7, min(1.8, float(args.speed or 1.04)))
    max_chars = max(120, min(2400, int(args.max_chars or 420)))

    data = Path(os.environ.get("XDG_DATA_HOME") or Path.home() / ".local/share") / "ii-language"
    python = data / "venv/bin/python"
    kokoro_model = data / "models/kokoro/kokoro-v1.0.onnx"
    kokoro_voices = data / "models/kokoro/voices-v1.0.bin"
    piper_en_model = data / "models/en_US-lessac-medium.onnx"
    piper_de_model = data / "models/de_DE-thorsten-medium.onnx"
    pacat = shutil.which("pacat")
    player = shutil.which("pw-play") or shutil.which("paplay") or shutil.which("aplay")

    has_kokoro = kokoro_model.is_file() and kokoro_voices.is_file()
    has_piper_en = piper_en_model.is_file() and Path(f"{piper_en_model}.json").is_file()
    has_piper_de = piper_de_model.is_file() and Path(f"{piper_de_model}.json").is_file()

    # Re-exec BEFORE reading stdin so stdin remains unread in the ii-language venv process.
    if ((pacat or player) and (has_kokoro or has_piper_en or has_piper_de)
            and os.access(python, os.X_OK)
            and Path(sys.executable).absolute() != python.absolute()):
        os.execv(str(python), [str(python), "-I", "-B", *sys.argv])

    raw_text = sys.stdin.read()
    target_lang = detect_speech_language(raw_text, args.lang)
    text = clean_text_for_speech(raw_text, max_chars=max_chars, lang=target_lang)
    if not text:
        return

    sentences = split_sentences_for_speech(text)

    # German: Piper de_DE-thorsten-medium (native neural German) -> espeak-ng de
    if target_lang == "de":
        if has_piper_de and pacat:
            try:
                if stream_piper_pacat(piper_de_model, sentences, pacat, speed=speed):
                    return
            except Exception as error:
                print(f"Piper DE stream fallback ({type(error).__name__}: {error})", file=sys.stderr)
        if player and has_piper_de:
            try:
                audio = synthesize_piper(piper_de_model, text, speed=speed)
            except Exception as error:
                print(f"Piper DE unavailable ({type(error).__name__}), using eSpeak", file=sys.stderr)
            else:
                fd = memory_file(audio)
                os.execv(player, [player, f"/proc/self/fd/{fd}"])
    else:
        # English & Italian: Kokoro-82M neural TTS (bf_emma / if_sara) -> Piper (EN) -> espeak-ng
        if has_kokoro and pacat:
            try:
                if stream_kokoro_pacat(
                    kokoro_model, kokoro_voices, sentences, pacat,
                    speed=speed, voice_name=args.voice, target_lang=target_lang,
                ):
                    return
            except Exception as error:
                print(f"Kokoro {target_lang.upper()} stream fallback ({type(error).__name__}: {error})", file=sys.stderr)

        if player and has_kokoro:
            try:
                audio = synthesize_kokoro(
                    kokoro_model, kokoro_voices, text,
                    speed=speed, voice_name=args.voice, target_lang=target_lang,
                )
            except Exception as error:
                print(f"Kokoro {target_lang.upper()} unavailable ({type(error).__name__}: {error})", file=sys.stderr)
            else:
                fd = memory_file(audio)
                os.execv(player, [player, f"/proc/self/fd/{fd}"])

        if target_lang == "en" and player and has_piper_en:
            try:
                audio = synthesize_piper(piper_en_model, text, speed=speed)
            except Exception as error:
                print(f"Piper EN unavailable ({type(error).__name__}), using eSpeak", file=sys.stderr)
            else:
                fd = memory_file(audio)
                os.execv(player, [player, f"/proc/self/fd/{fd}"])

    espeak = shutil.which("espeak-ng")
    if not espeak:
        print("No local TTS engine available (Kokoro/Piper/espeak-ng).", file=sys.stderr)
        raise SystemExit(1)

    espeak_voice = "it" if target_lang == "it" else ("de" if target_lang == "de" else "en-gb+f3")
    wpm = str(max(110, min(320, int(round(155 * speed)))))
    os.dup2(memory_file(text.encode("utf-8")), 0)
    os.execvp(espeak, [espeak, "-v", espeak_voice, "-s", wpm, "--stdin"])


if __name__ == "__main__":
    main()

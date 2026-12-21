#!/usr/bin/env python3
"""Read Quick Agent text from stdin using local Kokoro-82M neural TTS (24kHz),
falling back to Piper EN TTS and espeak-ng."""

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


def clean_text_for_speech(text: str, max_chars: int = 420) -> str:
    """Convert Markdown agent output into concise plain text suitable for TTS."""
    cleaned = text or ""
    cleaned = FENCED_CODE_RE.sub(" Code is shown in the panel. ", cleaned)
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


def _resolve_kokoro_voice(kokoro: object, voice_name: str = "") -> tuple[object, str]:
    chosen = (voice_name or os.environ.get("QUICK_AGENT_VOICE") or "").strip()
    available = set(kokoro.get_voices())  # type: ignore[attr-defined]
    if chosen and chosen in available:
        lang = "en-gb" if chosen.startswith(("bf_", "bm_")) else "en-us"
        return chosen, lang
    if "af_heart" in available and "af_bella" in available:
        voice_arg = kokoro.get_voice_style("af_heart") * 0.75 + kokoro.get_voice_style("af_bella") * 0.25  # type: ignore[attr-defined]
        return voice_arg, "en-us"
    return "af_heart", "en-us"


def _fade_pcm_i16(samples: object, sample_rate: int) -> bytes:
    import numpy as np

    pcm = np.asarray(samples, dtype=np.float32)
    fade = min(int(sample_rate * 0.012), len(pcm) // 4)
    if fade > 1:
        ramp = np.linspace(0.0, 1.0, fade, dtype=np.float32)
        pcm[:fade] *= ramp
        pcm[-fade:] *= ramp[::-1]
    return np.clip(pcm * 32767.0, -32768.0, 32767.0).astype(np.int16).tobytes()


def synthesize_kokoro(model: Path, voices: Path, text: str, speed: float = 1.04, voice_name: str = "") -> bytes:
    from kokoro_onnx import Kokoro

    clamped_speed = max(0.7, min(1.8, float(speed or 1.04)))
    kokoro = Kokoro(str(model), str(voices))
    voice_arg, lang = _resolve_kokoro_voice(kokoro, voice_name)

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
) -> bool:
    """Synthesize and stream sentences incrementally into pacat for low first-word latency and instant interrupt."""
    from kokoro_onnx import Kokoro

    if not sentences:
        return True
    clamped_speed = max(0.7, min(1.8, float(speed or 1.04)))
    kokoro = Kokoro(str(model), str(voices))
    voice_arg, lang = _resolve_kokoro_voice(kokoro, voice_name)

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


def main() -> None:
    parser = argparse.ArgumentParser(description="Quick Agent local neural TTS")
    parser.add_argument("--speed", type=float, default=1.04, help="Playback speed multiplier (0.7-1.8)")
    parser.add_argument("--voice", type=str, default="", help="Optional Kokoro voice ID (e.g. af_heart, bf_emma, bm_george)")
    parser.add_argument("--max-chars", type=int, default=420, help="Maximum spoken character budget")
    args, _ = parser.parse_known_args()
    speed = max(0.7, min(1.8, float(args.speed or 1.04)))
    max_chars = max(120, min(2400, int(args.max_chars or 420)))

    data = Path(os.environ.get("XDG_DATA_HOME") or Path.home() / ".local/share") / "ii-language"
    python = data / "venv/bin/python"
    kokoro_model = data / "models/kokoro/kokoro-v1.0.onnx"
    kokoro_voices = data / "models/kokoro/voices-v1.0.bin"
    piper_model = data / "models/en_US-lessac-medium.onnx"
    piper_json = Path(f"{piper_model}.json")
    pacat = shutil.which("pacat")
    player = shutil.which("pw-play") or shutil.which("paplay") or shutil.which("aplay")

    has_kokoro = kokoro_model.is_file() and kokoro_voices.is_file()
    has_piper = piper_model.is_file() and piper_json.is_file()

    # Re-exec BEFORE reading stdin so stdin remains unread in the ii-language venv process.
    if ((pacat or player) and (has_kokoro or has_piper)
            and os.access(python, os.X_OK)
            and Path(sys.executable).absolute() != python.absolute()):
        os.execv(str(python), [str(python), "-I", "-B", *sys.argv])

    text = clean_text_for_speech(sys.stdin.read(), max_chars=max_chars)
    if not text:
        return

    if has_kokoro and pacat:
        try:
            sentences = split_sentences_for_speech(text)
            if stream_kokoro_pacat(kokoro_model, kokoro_voices, sentences, pacat, speed=speed, voice_name=args.voice):
                return
        except Exception as error:
            print(f"Kokoro stream fallback ({type(error).__name__}: {error})", file=sys.stderr)

    if player and has_kokoro:
        try:
            audio = synthesize_kokoro(kokoro_model, kokoro_voices, text, speed=speed, voice_name=args.voice)
        except Exception as error:
            print(f"Kokoro unavailable ({type(error).__name__}: {error}), falling back to Piper", file=sys.stderr)
        else:
            fd = memory_file(audio)
            os.execv(player, [player, f"/proc/self/fd/{fd}"])

    if player and has_piper:
        try:
            audio = synthesize_piper(piper_model, text, speed=speed)
        except Exception as error:
            print(f"Piper unavailable ({type(error).__name__}), using eSpeak", file=sys.stderr)
        else:
            fd = memory_file(audio)
            os.execv(player, [player, f"/proc/self/fd/{fd}"])

    espeak = shutil.which("espeak-ng")
    if not espeak:
        print("No local TTS engine available (Kokoro/Piper/espeak-ng).", file=sys.stderr)
        raise SystemExit(1)

    wpm = str(max(110, min(320, int(round(155 * speed)))))
    os.dup2(memory_file(text.encode("utf-8")), 0)
    os.execvp(espeak, [espeak, "-v", "en", "-s", wpm, "--stdin"])


if __name__ == "__main__":
    main()

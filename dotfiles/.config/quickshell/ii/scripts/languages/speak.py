#!/usr/bin/env python3
"""Read a phrase on stdin and pronounce it locally, or write --output PATH.wav."""

import argparse
import io
import os
from pathlib import Path
import re
import shutil
import sys
import tempfile
import wave


def memory_file(data):
    with tempfile.TemporaryFile() as stream:
        stream.write(data)
        stream.seek(0)
        fd = os.dup(stream.fileno())
    os.set_inheritable(fd, True)
    return fd


def german_voice(model, text):
    from piper_tts import PiperVoice, SynthesisConfig

    voice = PiperVoice.load(model)
    audio = io.BytesIO()
    with wave.open(audio, "wb") as wav:
        voice.synthesize_wav(text, wav, SynthesisConfig(length_scale=1.1))
        if not wav.getnframes():
            raise ValueError("Empty speech")
    return audio.getvalue()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("language")
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    lang = re.split("[-_]", args.language.strip().lower())[0]
    if not re.fullmatch("[a-z]{2,3}", lang):
        parser.error("Expected a language code")
    if lang in {"ger", "deu"}:
        lang = "de"

    data = Path(os.environ.get("XDG_DATA_HOME") or Path.home() / ".local/share") / "ii-language"
    python = data / "venv/bin/python"
    model = data / "models/de_DE-thorsten-medium.onnx"
    player = shutil.which("pw-play") or shutil.which("paplay") or shutil.which("aplay")
    if (lang == "de" and (args.output or player) and model.is_file()
            and Path(f"{model}.json").is_file() and os.access(python, os.X_OK)):
        # Replacing this process preserves the caller's stop button throughout
        # synthesis and playback. No child player or temporary audio survives.
        if Path(sys.executable).absolute() != python.absolute():
            os.execv(python, [str(python), "-I", "-B", *sys.argv])
        text = sys.stdin.read().strip()
        if not text:
            return
        try:
            audio = german_voice(model, text)
        except Exception as error:
            print(f"Piper unavailable ({type(error).__name__}), using eSpeak", file=sys.stderr)
            os.dup2(memory_file(text.encode("utf-8")), 0)
        else:
            if args.output:
                args.output.write_bytes(audio)
                return
            os.execv(player, [player, f"/proc/self/fd/{memory_file(audio)}"])

    voice_lang = "en-gb+f3" if lang == "en" else lang
    command = ["espeak-ng", "-v", voice_lang, "-s", "138"]
    if args.output:
        command.extend(["-w", str(args.output)])
    os.execvp(command[0], command + ["--stdin"])


if __name__ == "__main__":
    main()

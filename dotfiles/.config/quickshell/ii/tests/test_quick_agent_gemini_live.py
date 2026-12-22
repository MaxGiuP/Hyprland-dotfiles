import importlib.util
import json
from pathlib import Path
import struct
import subprocess
import sys

AI_DIR = Path.home() / ".config/quickshell/ii/scripts/ai"
sys.path.insert(0, str(AI_DIR))

import quick_agent_gemini_auth as qa_auth


def test_gemini_auth_env_and_file_precedence(tmp_path, monkeypatch):
    monkeypatch.setattr(qa_auth, "_CACHED_KEY", None)
    fake_env_key = "AIza" + ("X" * 35)
    monkeypatch.setenv("GEMINI_API_KEY", fake_env_key)
    assert qa_auth.resolve_gemini_api_key(use_cache=False) == fake_env_key

    monkeypatch.delenv("GEMINI_API_KEY", raising=False)
    monkeypatch.delenv("GOOGLE_API_KEY", raising=False)
    key_file = tmp_path / "gemini.key"
    fake_file_key = "AIza" + ("Y" * 35)
    key_file.write_text(fake_file_key + "\n", encoding="utf-8")
    monkeypatch.setattr(qa_auth, "CRED_KEY_FILE", key_file)
    assert qa_auth.resolve_gemini_api_key(use_cache=False) == fake_file_key


def test_gemini_live_transcript_writer_and_config_in_ii_venv(tmp_path):
    """Verify quick_agent_gemini_live.py inside ii-language venv (google-genai>=3.8.0)."""
    assert qa_auth.II_LANG_PYTHON.is_file()
    state_file = tmp_path / "state.json"
    code = f"""
import json, struct, sys
from pathlib import Path
sys.path.insert(0, {str(AI_DIR)!r})
import quick_agent_gemini_live as gl

# 1. Verify PCM16 RMS helper
silence = b"\\x00\\x00" * 320
loud = struct.pack("<320h", *([16000] * 320))
assert gl.pcm16_rms(silence) == 0.0
assert 0.45 <= gl.pcm16_rms(loud) <= 0.52

# 2. Verify LiveConnectConfig uses gemini-4-live audio + transcriptions + NON_BLOCKING tools
cfg = gl.build_live_config("Aoede", "resume-tok-123")
assert cfg.input_audio_transcription is not None
assert cfg.output_audio_transcription is not None
assert cfg.session_resumption.handle == "resume-tok-123"
decls = cfg.tools[0].function_declarations
assert len(decls) == 3
assert all(str(d.behavior).endswith("NON_BLOCKING") for d in decls)

# 3. Verify incremental input & output transcription persistence in state.json
w = gl.StateTranscriptWriter(Path({str(state_file)!r}))
w.update_user_transcript("Check my", finalize=False)
w.update_user_transcript("GPU status", finalize=True)
w.update_assistant_transcript("Your RTX GPU is ", finalize=False)
w.update_assistant_transcript("running at 42 degrees.", finalize=True)

saved = json.loads(Path({str(state_file)!r}).read_text())
assert len(saved["messages"]) == 2
assert saved["messages"][0]["role"] == "user"
assert saved["messages"][0]["text"] == "Check my GPU status"
assert saved["messages"][0]["fromVoice"] is True
assert saved["messages"][0]["liveVoice"] is True
assert saved["messages"][1]["role"] == "assistant"
assert saved["messages"][1]["text"] == "Your RTX GPU is running at 42 degrees."
assert saved["messages"][1]["modelLabel"] == "Gemini 4 Live"
assert saved["messages"][1]["streaming"] is False
print("GEMINI_LIVE_UNIT_OK")
"""
    res = subprocess.run(
        [str(qa_auth.II_LANG_PYTHON), "-c", code],
        capture_output=True,
        text=True,
        timeout=10,
        check=False,
    )
    assert res.returncode == 0, res.stderr
    assert "GEMINI_LIVE_UNIT_OK" in res.stdout

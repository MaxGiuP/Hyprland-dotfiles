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
    monkeypatch.setattr(qa_auth, "_CACHED_SOURCE", "")
    fake_env_key = "AIza" + ("X" * 35)
    monkeypatch.setenv("GEMINI_API_KEY", fake_env_key)
    key, source = qa_auth.resolve_gemini_api_key_with_source(use_cache=False)
    assert key == fake_env_key
    assert source == "env"
    assert qa_auth.mask_api_key(key) == "AIza••••••••XXXX"

    monkeypatch.delenv("GEMINI_API_KEY", raising=False)
    monkeypatch.delenv("GOOGLE_API_KEY", raising=False)
    key_file = tmp_path / "gemini.key"
    fake_file_key = "AIza" + ("Y" * 35)
    key_file.write_text(fake_file_key + "\n", encoding="utf-8")
    monkeypatch.setattr(qa_auth, "CRED_KEY_FILE", key_file)
    key2, source2 = qa_auth.resolve_gemini_api_key_with_source(use_cache=False)
    assert key2 == fake_file_key
    assert source2 == "credentials_file"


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

# 2. Verify LiveConnectConfig uses gemini-4-live audio + transcriptions + 8 NON_BLOCKING tools + thinking
cfg = gl.build_live_config("Aoede", "resume-tok-123", mode="assistant", thinking_level="low")
assert cfg.input_audio_transcription is not None
assert cfg.output_audio_transcription is not None
assert cfg.session_resumption.handle == "resume-tok-123"
assert str(cfg.thinking_config.thinking_level).upper().endswith("LOW")
decls = cfg.tools[0].function_declarations
assert len(decls) == 8
assert {{d.name for d in decls}} == {{
    "desktop_control",
    "open_url",
    "get_pc_status",
    "inspect_screen",
    "configure_live_session",
    "jev_system_one",
    "run_shell_command",
    "delegate_pc_task",
}}
assert all(str(d.behavior).endswith("NON_BLOCKING") for d in decls)
assert len(cfg.tools) == 1

# 2a. Verify Paid/Ultra tier automatically unlocks GoogleSearch live grounding alongside NON_BLOCKING tools
paid_cfg = gl.build_live_config("Aoede", None, mode="assistant", paid_tier=True)
assert len(paid_cfg.tools) == 2
assert paid_cfg.tools[1].google_search is not None

# 2b. Verify gemini-4-live-translate config omits tools & thinking_config and sets target_language_code
tr_cfg = gl.build_live_config("Puck", None, mode="translate", target_lang="de")
assert tr_cfg.tools is None
assert tr_cfg.thinking_config is None
assert tr_cfg.translation_config.target_language_code == "de"
assert tr_cfg.input_audio_transcription is not None
assert tr_cfg.output_audio_transcription is not None

# 3. Verify incremental input & output transcription persistence in state.json
w = gl.StateTranscriptWriter(Path({str(state_file)!r}))
w.update_user_transcript("Check my", finalize=False)
w.update_user_transcript("GPU status", finalize=True)
# Repeated finalize=True calls (e.g. on every model_turn audio chunk) must NOT duplicate the user message!
w.update_user_transcript("", finalize=True)
w.update_user_transcript("", finalize=True)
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

# 4. Regression test: hitting MAX_PERSISTED_MESSAGES (60) truncation mid-utterance must NEVER duplicate user bubbles!
import quick_agent as qa_core
seed = qa_core.load_state(Path({str(state_file)!r}))
seed["messages"] = [
    {{"id": f"seed-{{i}}", "role": "user" if i % 2 == 0 else "assistant", "text": f"turn {{i}}"}}
    for i in range(qa_core.MAX_PERSISTED_MESSAGES)
]
qa_core.save_state(Path({str(state_file)!r}), seed)

w2 = gl.StateTranscriptWriter(Path({str(state_file)!r}))
for chunk in ["Okay,", " is", " it", " applied", "?"]:
    w2.update_user_transcript(chunk, finalize=False)
for _ in range(15):
    w2.update_user_transcript("", finalize=True)
w2.update_assistant_transcript("Yes, applied cleanly.", finalize=True)

after_cap = json.loads(Path({str(state_file)!r}).read_text())["messages"]
applied_bubbles = [m for m in after_cap if m.get("text") == "Okay, is it applied?"]
assert len(applied_bubbles) == 1, f"Expected exactly 1 bubble, got {{len(applied_bubbles)}}"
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

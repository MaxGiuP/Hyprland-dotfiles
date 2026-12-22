import importlib.util
from pathlib import Path

VOICE_PATH = Path.home() / ".config/quickshell/ii/scripts/ai/quick_agent_voice.py"
TTS_PATH = Path.home() / ".config/quickshell/ii/scripts/ai/quick_agent_tts.py"
DESKTOP_PATH = Path.home() / ".config/quickshell/ii/scripts/ai/quick_agent_desktop.py"


def _load_module(name: str, path: Path):
    spec = importlib.util.spec_from_file_location(name, path)
    mod = importlib.util.module_from_spec(spec)
    assert spec.loader is not None
    spec.loader.exec_module(mod)
    return mod


qa_voice = _load_module("quick_agent_voice", VOICE_PATH)
qa_tts = _load_module("quick_agent_tts", TTS_PATH)
qa_desktop = _load_module("quick_agent_desktop", DESKTOP_PATH)


def test_wake_phrase_detection_and_stripping():
    assert qa_voice.detect_wake_phrase("Hey agent")
    assert qa_voice.detect_wake_phrase("Hey Gemini")
    assert qa_voice.detect_wake_phrase("uh okay antigravity, check my CPU")
    assert qa_voice.detect_wake_phrase("Quick agent open terminal")
    assert not qa_voice.detect_wake_phrase("check my disk space please")

    assert qa_voice.strip_wake_phrase("Hey agent") == ""
    assert qa_voice.strip_wake_phrase("Hey Gemini, open terminal") == "open terminal"
    assert qa_voice.strip_wake_phrase("okay antigravity, check cpu") == "check cpu"
    assert qa_voice.strip_wake_phrase("uh hey agent: what time is it?") == "what time is it?"
    assert qa_voice.strip_wake_phrase("check disk usage") == "check disk usage"


def test_hallucination_filter():
    assert qa_voice.is_whisper_hallucination("", 0.5)
    assert qa_voice.is_whisper_hallucination("...", 0.5)
    assert qa_voice.is_whisper_hallucination("Thank you.", 0.005)
    assert not qa_voice.is_whisper_hallucination("Thank you.", 0.05)
    assert not qa_voice.is_whisper_hallucination("Check disk space", 0.005)


def test_voice_control_phrases_vs_real_utterances():
    expected_controls = {
        "close": ("close", ""),
        "Close quick agent.": ("close", ""),
        "stop": ("stop", ""),
        "be quiet": ("stop", ""),
        "new chat": ("new_chat", ""),
        "copy that": ("copy", ""),
        "read that": ("speak_last", ""),
        "open in terminal": ("open_terminal", ""),
        "stop listening": ("disable_wake", ""),
        "live mode": ("live_on", ""),
        "start the live conversation": ("live_on", ""),
        "start a gemini live voice": ("live_on", ""),
        "go live": ("live_on", ""),
        "switch to neon": ("switch_model", "neon"),
        "switch to helium low": ("switch_model", "helium low"),
        "use carbon high model": ("switch_model", "carbon high"),
        "switch model to auto": ("switch_model", "auto"),
        "use claude model": ("switch_model", "claude"),
        "change to ollama": ("switch_model", "ollama"),
    }
    for phrase, (action, arg) in expected_controls.items():
        res = qa_voice.classify_voice_action(phrase)
        assert res["kind"] == "control", f"Expected control for {phrase!r}, got {res}"
        assert res["action"] == action, f"Expected action {action!r} for {phrase!r}, got {res}"
        assert res["arg"] == arg, f"Expected arg {arg!r} for {phrase!r}, got {res}"

    utterances = [
        "stop the docker service",
        "close port 8080 on the firewall",
        "copy my ssh key to clipboard",
        "open the nginx config file",
        "new chat app architecture in python",
        "switch to branch main in git",
    ]
    for phrase in utterances:
        res = qa_voice.classify_voice_action(phrase)
        assert res["kind"] == "utterance", f"Expected utterance for {phrase!r}, got {res}"
        assert res["text"] == phrase


def test_tts_markdown_cleanup_and_truncation():
    raw = (
        "## Summary\n"
        "- Check [this guide](https://example.com) for `disk` info.\n"
        "```bash\ndf -h\n```\n"
        "**All** looks *good*."
    )
    cleaned = qa_tts.clean_text_for_speech(raw, max_chars=420)
    assert "```" not in cleaned
    assert "https://example.com" not in cleaned
    assert "this guide" in cleaned
    assert "Code is shown in the panel." in cleaned
    assert "#" not in cleaned
    assert "**" not in cleaned
    assert "`" not in cleaned

    long_text = (
        "First sentence ends nicely here. "
        "Second sentence also ends cleanly here. "
        "Third sentence goes on and on with many extra words so that it definitely exceeds the cap."
    )
    truncated = qa_tts.clean_text_for_speech(long_text, max_chars=80)
    assert len(truncated) <= 80
    assert truncated == "First sentence ends nicely here. Second sentence also ends cleanly here."


def test_antigravity_active_suppression_helpers():
    assert qa_voice.is_antigravity_window_focused('{"class": "antigravity", "initialClass": "antigravity", "title": "Chat"}')
    assert qa_voice.is_antigravity_window_focused('{"class": "kitty", "title": "Antigravity CLI · Workspace"}')
    assert not qa_voice.is_antigravity_window_focused('{"class": "brave-browser", "title": "Antigravity Docs - Brave"}')
    assert not qa_voice.is_antigravity_window_focused("")

    uncorked_agy_stream = """
Source Output #3772
\tDriver: PipeWire
\tCorked: no
\tProperties:
\t\tapplication.name = "Antigravity"
\t\tapplication.process.binary = "antigravity"
\t\tpulse.corked = "false"
\t\tnode.name = "Antigravity"
"""
    corked_agy_stream = """
Source Output #3772
\tDriver: PipeWire
\tCorked: yes
\tProperties:
\t\tapplication.name = "Antigravity"
\t\tapplication.process.binary = "antigravity"
\t\tpulse.corked = "true"
"""
    other_stream = """
Source Output #3522
\tDriver: PipeWire
\tCorked: no
\tProperties:
\t\tapplication.name = "Lavf63.16.100"
\t\tapplication.process.binary = "ffmpeg"
"""
    assert qa_voice.has_active_antigravity_mic_stream(uncorked_agy_stream)
    assert not qa_voice.has_active_antigravity_mic_stream(corked_agy_stream)
    assert not qa_voice.has_active_antigravity_mic_stream(other_stream)


def test_bluetooth_source_never_used_for_background_wake(monkeypatch):
    assert qa_voice.is_bluetooth_source("bluez_input.80:99:E7:F0:7D:6F")
    assert not qa_voice.is_bluetooth_source("alsa_input.pci-0000_00_1f.3.pro-input-0")
    assert qa_voice.classify_voice_action("start live mode") == {"kind": "control", "action": "live_on", "arg": ""}
    assert qa_voice.classify_voice_action("end call") == {"kind": "control", "action": "live_off", "arg": ""}

    # When PipeWire has no real Audio/Source (e.g. bap-sink without loopback), `pactl get-default-source`
    # returns literal "@DEFAULT_SOURCE@" — must NEVER be treated as a physical mic during idle wake.
    class FakeRes:
        def __init__(self, out: str):
            self.returncode = 0
            self.stdout = out

    def fake_run(cmd, **kwargs):
        if cmd[:2] == ["pactl", "get-default-source"]:
            return FakeRes("@DEFAULT_SOURCE@\n")
        if cmd[:4] == ["pactl", "list", "short", "sources"]:
            return FakeRes("341487\tbluez_output.80_99_E7_F0_7D_6F.1.monitor\tPipeWire\ts24-32le 2ch 48000Hz\tRUNNING\n")
        return FakeRes("[]")

    monkeypatch.setattr(qa_voice.subprocess, "run", fake_run)
    assert qa_voice.resolve_mic_source(allow_bluetooth=False) == ""

    # Classic Bluetooth A2DP card MUST still return "" during idle wake-word listening (prevents HFP drop)
    def fake_run_classic_bt(cmd, **kwargs):
        if cmd[:2] == ["pactl", "get-default-source"]:
            return FakeRes("bluez_input.80_99_E7_F0_7D_6F.0\n")
        if cmd[:4] == ["pactl", "list", "short", "sources"]:
            return FakeRes("789\tbluez_input.80_99_E7_F0_7D_6F.0\tPipeWire\ts16le 1ch 16000Hz\tSUSPENDED\n")
        if cmd[:4] == ["pactl", "-f", "json", "list"]:
            return FakeRes('[{"name":"bluez_card.80_99_E7_F0_7D_6F","active_profile":"a2dp-sink"}]')
        return FakeRes("")

    monkeypatch.setattr(qa_voice.subprocess, "run", fake_run_classic_bt)
    assert qa_voice.resolve_mic_source(allow_bluetooth=False) == ""

    # Active LE Audio bap-duplex card SHOULD be used for wake-word listening (48 kHz stereo + 32 kHz mic simultaneously)
    def fake_run_le_bap_duplex(cmd, **kwargs):
        if cmd[:2] == ["pactl", "get-default-source"]:
            return FakeRes("bluez_input.80_99_E7_F0_7D_6F.0\n")
        if cmd[:4] == ["pactl", "list", "short", "sources"]:
            return FakeRes("789\tbluez_input.80_99_E7_F0_7D_6F.0\tPipeWire\ts24-32le 1ch 32000Hz\tSUSPENDED\n")
        if cmd[:4] == ["pactl", "-f", "json", "list"]:
            return FakeRes('[{"name":"bluez_card.80_99_E7_F0_7D_6F","active_profile":"bap-duplex"}]')
        return FakeRes("")

    monkeypatch.setattr(qa_voice.subprocess, "run", fake_run_le_bap_duplex)
    assert qa_voice.resolve_mic_source(allow_bluetooth=False) == "bluez_input.80_99_E7_F0_7D_6F.0"


def test_activate_bap_duplex_source_zero_profile_switch_when_already_active(monkeypatch):
    calls = []

    class FakeRes:
        def __init__(self, out: str):
            self.returncode = 0
            self.stdout = out

    def fake_run(cmd, **kwargs):
        calls.append(cmd)
        if cmd[:4] == ["pactl", "-f", "json", "list"]:
            return FakeRes(
                '[{"name":"bluez_card.80_99_E7_F0_7D_6F","active_profile":"bap-duplex",'
                '"profiles":{"bap-duplex":{"available":true},"bap-sink":{"available":true}}}]'
            )
        if cmd[:4] == ["pactl", "list", "short", "sources"]:
            return FakeRes(
                "789\tbluez_input.80_99_E7_F0_7D_6F.0\tPipeWire\ts24-32le 1ch 32000Hz\tSUSPENDED\n"
                "790\tbluez_output.80_99_E7_F0_7D_6F.1.monitor\tPipeWire\ts24-32le 2ch 48000Hz\tRUNNING\n"
            )
        return FakeRes("")

    monkeypatch.setattr(qa_voice.subprocess, "run", fake_run)
    assert qa_voice.activate_bap_duplex_source() == "bluez_input.80_99_E7_F0_7D_6F.0"
    assert not any("set-card-profile" in c for c in calls)


def test_zero_llm_desktop_fast_parser():
    p1 = qa_desktop.parse_fast_plan("Go back to 4 and open file explorer")
    assert p1 is not None
    assert p1["workspace_target"] == "4"
    assert p1["app_target"] == "file_explorer"

    p2 = qa_desktop.parse_fast_plan("Go back to 2 now")
    assert p2 is not None
    assert p2["workspace_target"] == "2"

    p3 = qa_desktop.parse_fast_plan("Go back to Antigravity")
    assert p3 is not None
    assert p3["app_target"] == "antigravity"

    p4 = qa_desktop.parse_fast_plan("Go to a new workspace and open terminal")
    assert p4 is not None
    assert p4["workspace_target"] == "empty"
    assert p4["app_target"] == "terminal"

    assert qa_desktop.parse_fast_plan("Explain options trading on IBKR") is None
    assert qa_desktop.parse_fast_plan("Open browser and search for IBKR commission tiers") is None


def test_preprocess_audio_normalizes_quiet_speech_and_preserves_silence():
    import numpy as np

    # Quiet Bluetooth-like speech with DC offset should be centered and boosted toward 0.75 peak.
    t = np.linspace(0, 1.0, 16000, dtype=np.float32)
    quiet_speech = 0.05 + 0.08 * np.sin(2 * np.pi * 220 * t)
    out = qa_voice.preprocess_audio(quiet_speech)
    assert abs(float(np.mean(out))) < 1e-3
    assert 0.5 <= float(np.max(np.abs(out))) <= 0.8

    # Near-silence must NOT be amplified into loud hiss.
    silence = 0.001 * np.sin(2 * np.pi * 60 * t)
    out_sil = qa_voice.preprocess_audio(silence)
    assert float(np.max(np.abs(out_sil))) < 0.005

    # Vosk streaming AGC should boost quiet headset speech (-34 dBFS) toward ~0.085 RMS without clipping.
    quiet_chunk = (0.018 * np.sin(2 * np.pi * 240 * t[:1600])).astype(np.float32)
    rms_in = float(np.sqrt(np.mean(quiet_chunk * quiet_chunk)))
    pcm_out, next_gain = qa_voice.boost_chunk_for_vosk(quiet_chunk, rms_in, 1.0)
    boosted_f32 = np.frombuffer(pcm_out, dtype=np.int16).astype(np.float32) / 32768.0
    rms_out = float(np.sqrt(np.mean(boosted_f32 * boosted_f32)))
    assert next_gain > 2.0
    assert rms_out > rms_in * 2.0


def test_resolve_whisper_model_path_requires_model_bin(tmp_path, monkeypatch):
    incomplete = tmp_path / "incomplete"
    incomplete.mkdir()
    (incomplete / "config.json").write_text("{}", encoding="utf-8")

    valid_small = tmp_path / "small"
    valid_small.mkdir()
    (valid_small / "model.bin").write_bytes(b"weights")

    monkeypatch.setattr(qa_voice, "WHISPER_TURBO_DIR", incomplete)
    monkeypatch.setattr(qa_voice, "WHISPER_DISTIL_DIR", tmp_path / "missing")
    monkeypatch.setattr(qa_voice, "WHISPER_SMALL_DIR", valid_small)
    monkeypatch.setattr(qa_voice, "WHISPER_HF_SMALL_GLOB", tmp_path / "no_hf")
    assert qa_voice.resolve_whisper_model_path() == valid_small


def test_bt_volume_snapshot_and_a2dp_detection():
    assert qa_voice.parse_wpctl_volume("Volume: 0.72\n") == (0.72, False)
    assert qa_voice.parse_wpctl_volume("Volume: 0.35 [MUTED]") == (0.35, True)
    assert qa_voice.parse_wpctl_volume("Volume: 2.00") == (1.5, False)
    assert qa_voice.parse_wpctl_volume("") is None

    a2dp_cards = """
Card #3441
\tName: bluez_card.80_99_E7_F0_7D_6F
\tActive Profile: a2dp-sink
"""
    hfp_cards = """
Card #3441
\tName: bluez_card.80_99_E7_F0_7D_6F
\tActive Profile: headset-head-unit
"""
    bap_cards = """
Card #3441
\tName: bluez_card.80_99_E7_F0_7D_6F
\tActive Profile: bap-duplex
"""
    assert qa_voice.is_bluetooth_card_a2dp_active(a2dp_cards, "bluez_input.80:99:E7:F0:7D:6F")
    assert qa_voice.is_bluetooth_card_a2dp_active(bap_cards, "bluez_input.80:99:E7:F0:7D:6F")
    assert qa_voice.is_bluetooth_card_le_audio_active(bap_cards, "bluez_input.80:99:E7:F0_7D_6F")
    assert not qa_voice.is_bluetooth_card_le_audio_active(a2dp_cards, "bluez_input.80:99:E7:F0:7D:6F")
    assert not qa_voice.is_bluetooth_card_a2dp_active(hfp_cards, "bluez_input.80:99:E7:F0:7D:6F")
    assert not qa_voice.is_bluetooth_card_a2dp_active(a2dp_cards, "bluez_input.AA:BB:CC:DD:EE:FF")
    assert qa_voice.bluetooth_card_name("bluez_input.80:99:E7:F0:7D:6F") == "bluez_card.80_99_E7_F0_7D_6F"
    assert qa_voice.bluetooth_card_name("alsa_input.pci-0000_00_1f.3.analog-stereo") == ""


def test_headset_barge_in_vs_speaker_echo_immunity():
    assert qa_voice.is_headset_source("bluez_input.80_99_E7_F0_7D_6F.0")
    assert not qa_voice.is_headset_source("alsa_input.pci-0000_00_1f.3.analog-stereo")

    # Non-headset open mic must never trigger barge-in during TTS (prevents speaker echo loops).
    assert not qa_voice.should_trigger_barge_in(
        is_headset=False,
        rms=0.09,
        noise_floor=0.004,
        consecutive_voice_chunks=6,
        partial_text="wait hold on",
    )

    # Closed-back headset (e.g. WH-1000XM6) interrupts immediately on stop word or sustained speech.
    assert qa_voice.should_trigger_barge_in(
        is_headset=True,
        rms=0.025,
        noise_floor=0.004,
        consecutive_voice_chunks=2,
        partial_text="hold on",
    )
    assert qa_voice.should_trigger_barge_in(
        is_headset=True,
        rms=0.045,
        noise_floor=0.004,
        consecutive_voice_chunks=3,
        partial_text="",
    )
    # Brief low-energy transient on headset must not false-trigger barge-in.
    assert not qa_voice.should_trigger_barge_in(
        is_headset=True,
        rms=0.012,
        noise_floor=0.004,
        consecutive_voice_chunks=1,
        partial_text="",
    )


def test_tts_sentence_streaming_splitter():
    chunks = qa_tts.split_sentences_for_speech(
        "Sure. Your CPU load is 4 percent right now. All user services including PipeWire and Quickshell are healthy!",
        max_chunk_chars=120,
    )
    # Short leading "Sure." merges with the next sentence for natural prosody.
    assert len(chunks) == 2
    assert chunks[0].startswith("Sure. Your CPU load")
    assert chunks[1].startswith("All user services")
    assert qa_tts.split_sentences_for_speech("") == []





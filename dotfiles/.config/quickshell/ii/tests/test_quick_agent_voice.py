import pytest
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


def test_browser_navigation_fast_parser_en_it_de():
    for phrase in (
        "scroll down",
        "scroll down in Brave",
        "move down the page",
        "scorri giù",
        "nach unten scrollen",
    ):
        plan = qa_desktop.parse_fast_plan(phrase)
        assert plan is not None, f"Failed to parse: {phrase}"
        assert plan["intent"] == "browser_action"
        assert plan["sub_action"] == "scroll_down"
        assert plan["window_hint"] == ""

    p_ig = qa_desktop.parse_fast_plan("scroll down on instagram")
    assert p_ig is not None
    assert p_ig["intent"] == "browser_action"
    assert p_ig["sub_action"] == "scroll_down"
    assert p_ig["window_hint"].lower() == "instagram"

    assert qa_desktop.parse_fast_plan("page down")["sub_action"] == "page_down"
    assert qa_desktop.parse_fast_plan("go to the bottom of the page")["sub_action"] == "scroll_bottom"
    assert qa_desktop.parse_fast_plan("scroll up")["sub_action"] == "scroll_up"
    assert qa_desktop.parse_fast_plan("go back in brave")["sub_action"] == "back"
    assert qa_desktop.parse_fast_plan("next tab")["sub_action"] == "next_tab"
    assert qa_desktop.parse_fast_plan("close tab")["sub_action"] == "close_tab"

    p_move = qa_desktop.parse_fast_plan("move Brave to workspace 2")
    assert p_move is not None
    assert p_move["intent"] == "window_action"
    assert p_move["sub_action"] == "move_to_workspace"
    assert p_move["workspace_target"] == "2"
    assert p_move["app_target"] == "browser"


def test_resolve_browser_window_multi_monitor_and_hint(monkeypatch):
    clients = [
        {
            "address": "0xyt11",
            "class": "brave-browser",
            "initialClass": "brave-browser",
            "title": "flight - YouTube - Brave",
            "workspace": {"id": 11},
            "monitor": 0,
            "at": [2566, 51],
            "size": [1068, 1863],
            "mapped": True,
            "hidden": False,
            "focusHistoryID": 3,
        },
        {
            "address": "0xig2",
            "class": "brave-browser",
            "initialClass": "brave-browser",
            "title": "Instagram - Brave",
            "workspace": {"id": 2},
            "monitor": 1,
            "at": [6, 51],
            "size": [2548, 1383],
            "mapped": True,
            "hidden": False,
            "focusHistoryID": 2,
        },
    ]
    monitors = [
        {"id": 0, "name": "HDMI-A-1", "x": 2560, "y": 0, "width": 1920, "height": 1080, "transform": 1, "scale": 1, "focused": False, "activeWorkspace": {"id": 11}},
        {"id": 1, "name": "DP-1", "x": 0, "y": 0, "width": 2560, "height": 1440, "transform": 0, "scale": 1, "focused": True, "activeWorkspace": {"id": 2}},
    ]
    monkeypatch.setattr(qa_desktop, "_hypr_clients", lambda: clients)
    monkeypatch.setattr(qa_desktop, "_hypr_monitors", lambda: monitors)
    monkeypatch.setattr(qa_desktop, "_hypr_active_window", lambda: {})

    best, _ = qa_desktop.resolve_browser_window()
    assert best is not None and best["address"] == "0xig2"

    yt, _ = qa_desktop.resolve_browser_window("youtube")
    assert yt is not None and yt["address"] == "0xyt11"


def test_execute_browser_action_scroll_down_releases_sidebar_and_uses_negative_wheel(monkeypatch):
    dispatches = []
    ydotool_calls = []
    sidebar_released = {"called": False}

    def fake_release():
        sidebar_released["called"] = True
        return {
            "sidebarLeftOpen": True,
            "detach": False,
            "extend": False,
            "sidebarLeftScreen": "DP-1",
            "attachedScreenName": "DP-1",
        }

    def fake_resolve(hint=""):
        return (
            {
                "address": "0xig2",
                "class": "brave-browser",
                "title": "Instagram - Brave",
                "workspace": {"id": 2},
                "monitor": 1,
                "at": [6, 51],
                "size": [2548, 1383],
                "mapped": True,
                "hidden": False,
            },
            [
                {"id": 1, "name": "DP-1", "x": 0, "y": 0, "width": 2560, "height": 1440, "transform": 0, "scale": 1, "focused": True, "activeWorkspace": {"id": 2}}
            ],
        )

    def fake_dispatch(dispatcher, arg=""):
        dispatches.append((dispatcher, arg))
        return True

    def fake_ydo(args, env, timeout=2.0):
        ydotool_calls.append((args, env.get("YDOTOOL_SOCKET", "")))
        return True

    monkeypatch.setattr(qa_desktop, "_release_sidebar_focus", fake_release)
    monkeypatch.setattr(qa_desktop, "_is_brave_bridge_ready", lambda: False)
    monkeypatch.setattr(qa_desktop, "resolve_browser_window", fake_resolve)
    monkeypatch.setattr(qa_desktop, "_hypr_dispatch", fake_dispatch)
    monkeypatch.setattr(qa_desktop, "_hypr_cursor_pos", lambda: (100, 300))  # Under open SidebarLeft
    monkeypatch.setattr(qa_desktop, "_ydotool_env", lambda: {"YDOTOOL_SOCKET": "/run/user/1000/.ydotool_socket"})
    monkeypatch.setattr(qa_desktop, "_run_ydotool", fake_ydo)
    monkeypatch.setattr(qa_desktop.time, "sleep", lambda _s: None)

    res = qa_desktop.execute_browser_action("scroll_down")
    assert res["ok"] is True
    assert res["handled"] is True
    assert sidebar_released["called"] is True
    assert ("focuswindow", "address:0xig2") in dispatches

    cursor_moves = [arg for disp, arg in dispatches if disp == "movecursor"]
    assert cursor_moves, "Cursor should warp out from under SidebarLeft into Brave viewport"
    cx, cy = [int(v) for v in cursor_moves[0].split()]
    assert cx > 460, f"Expected cursor x > 460 clear of SidebarLeft, got {cx}"
    assert 200 <= cy <= 1300

    assert len(ydotool_calls) == 6
    for args, sock in ydotool_calls:
        assert args == ["mousemove", "--wheel", "-x", "0", "-y", "-2"]
        assert sock == "/run/user/1000/.ydotool_socket"


def test_tab_switching_fast_parser_and_fuzzy_matcher():
    for phrase in ("change tab", "switch tabs", "switch tab", "next tab", "cycle tab"):
        p = qa_desktop.parse_fast_plan(phrase)
        assert p is not None and p["intent"] == "browser_action" and p["sub_action"] == "next_tab", phrase

    assert qa_desktop.parse_fast_plan("first tab")["sub_action"] == "tab_1"
    assert qa_desktop.parse_fast_plan("go to tab 2")["sub_action"] == "tab_2"
    assert qa_desktop.parse_fast_plan("last tab")["sub_action"] == "tab_9"

    p_close_yt = qa_desktop.parse_fast_plan("close the youtube tab")
    assert p_close_yt is not None and p_close_yt["sub_action"] == "close_tab"
    assert p_close_yt["tab_query"].lower() == "youtube"

    p_open_gh = qa_desktop.parse_fast_plan("open github.com in a new tab")
    assert p_open_gh is not None and p_open_gh["sub_action"] == "open_url_tab"
    assert p_open_gh["tab_query"].lower() == "github.com"

    p_lr = qa_desktop.parse_fast_plan("switch to the Lorena Rae tab")
    assert p_lr is not None and p_lr["sub_action"] == "switch_tab"
    assert p_lr["tab_query"].lower() == "lorena rae"

    p_yt = qa_desktop.parse_fast_plan("go to the YouTube tab")
    assert p_yt is not None and p_yt["sub_action"] == "switch_tab"
    assert p_yt["tab_query"].lower() == "youtube"

    lorena_title = "Lorena Rae Jones (@lorena) • Foto e video di Instagram - Brave"
    assert qa_desktop._score_tab_match("Lauren and Ray", lorena_title) >= 0.65
    assert qa_desktop._score_tab_match("Lauren and Rae", lorena_title) >= 0.65
    assert qa_desktop._score_tab_match("Lauren and Ray", "Instagram - Brave") < 0.35


def test_execute_browser_action_next_tab_and_switch_tab(monkeypatch):
    tabs = [
        "Instagram - Brave",
        "GitHub - Brave",
        "Lorena Rae Jones (@lorena) • Foto e video di Instagram - Brave",
    ]
    idx = {"i": 0}
    ydotool_calls = []

    def fake_resolve(hint=""):
        return (
            {
                "address": "0xig2",
                "class": "brave-browser",
                "title": tabs[idx["i"]],
                "workspace": {"id": 2},
                "monitor": 1,
                "at": [6, 51],
                "size": [2548, 1383],
                "mapped": True,
                "hidden": False,
            },
            [
                {"id": 1, "name": "DP-1", "x": 0, "y": 0, "width": 2560, "height": 1440, "transform": 0, "scale": 1, "focused": True, "activeWorkspace": {"id": 2}}
            ],
        )

    def fake_clients():
        return [
            {
                "address": "0xig2",
                "class": "brave-browser",
                "title": tabs[idx["i"]],
                "workspace": {"id": 2},
                "monitor": 1,
                "mapped": True,
                "hidden": False,
            }
        ]

    def fake_ydo(args, env, timeout=2.0):
        ydotool_calls.append(args)
        if "109:1" in args:
            idx["i"] = (idx["i"] + 1) % len(tabs)
        elif "104:1" in args:
            idx["i"] = (idx["i"] - 1) % len(tabs)
        return True

    monkeypatch.setattr(qa_desktop, "_release_sidebar_focus", lambda: {"sidebarLeftOpen": False})
    monkeypatch.setattr(qa_desktop, "_is_brave_bridge_ready", lambda: False)
    monkeypatch.setattr(qa_desktop, "resolve_browser_window", fake_resolve)
    monkeypatch.setattr(qa_desktop, "_hypr_clients", fake_clients)
    monkeypatch.setattr(qa_desktop, "_hypr_dispatch", lambda d, a="": True)
    monkeypatch.setattr(qa_desktop, "_hypr_cursor_pos", lambda: (1000, 700))
    monkeypatch.setattr(qa_desktop, "_ydotool_env", lambda: {"YDOTOOL_SOCKET": "/run/user/1000/.ydotool_socket"})
    monkeypatch.setattr(qa_desktop, "_run_ydotool", fake_ydo)
    monkeypatch.setattr(qa_desktop.time, "sleep", lambda _s: None)

    # 1. next_tab uses -d 15 and Ctrl+PageDown (29, 109)
    res_next = qa_desktop.execute_browser_action("next_tab")
    assert res_next["ok"] is True
    assert idx["i"] == 1
    assert ydotool_calls[0] == ["key", "-d", "15", "29:1", "109:1", "109:0", "29:0"]
    assert "GitHub" in res_next["summary"]

    # 2. switch_tab with fuzzy phonetic voice query finds Lorena Rae tab
    idx["i"] = 0
    res_sw = qa_desktop.execute_browser_action("switch_tab", tab_query="Lauren and Ray")
    assert res_sw["ok"] is True
    assert res_sw["handled"] is True
    assert idx["i"] == 2
    assert "Lorena Rae" in res_sw["window_title"]

    # 3. switch_tab handles two adjacent tabs sharing identical titles (e.g. two Instagram tabs)
    tabs[:] = [
        "Lorena Rae Jones (@lorena) • Foto e video di Instagram - Brave",
        "Instagram - Brave",
        "Instagram - Brave",
    ]
    idx["i"] = 1
    res_dup = qa_desktop.execute_browser_action("switch_tab", tab_query="Lauren and Ray")
    assert res_dup["ok"] is True
    assert idx["i"] == 0
    assert "Lorena Rae" in res_dup["window_title"]

    # 4. switch_tab handles premature duplicate-title wrap (start on tab 2 of [Lorena, IG, IG])
    idx["i"] = 2
    res_wrap = qa_desktop.execute_browser_action("switch_tab", tab_query="Lauren and Ray")
    assert res_wrap["ok"] is True
    assert idx["i"] == 0
    assert "Lorena Rae" in res_wrap["window_title"]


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






def test_italian_and_german_wake_phrases():
    cases = {
        "Ehi agente apri il terminale": "apri il terminale",
        "Ciao Gemini che ore sono": "che ore sono",
        "per favore ok agente, controlla la CPU": "controlla la CPU",
        "Hallo Agent, wie spät ist es": "wie spät ist es",
        "Hei Ägent öffne Firefox": "öffne Firefox",
        "guten Morgen Assistent was gibt es": "was gibt es",
        "schneller Agent los": "los",
    }
    for phrase, rest in cases.items():
        assert qa_voice.detect_wake_phrase(phrase), phrase
        assert qa_voice.strip_wake_phrase(phrase) == rest, phrase
    assert not qa_voice.detect_wake_phrase("controlla lo spazio su disco")
    assert not qa_voice.detect_wake_phrase("prüfe den Speicherplatz")


def test_wakeword_sensitivity_and_responsiveness_tuning():
    import numpy as np

    # Adaptive wake gate drops to 0.0008 in quiet rooms and caps at 0.0030 in noisy rooms.
    assert qa_voice.compute_wake_gate(0.0004) == pytest.approx(0.00056)
    assert 0.0005 < qa_voice.compute_wake_gate(0.0012) < 0.0026
    assert qa_voice.compute_wake_gate(0.005) == 0.0026

    # Fast-attack AGC lifts soft speech (~0.0035 RMS) on the very first 100ms chunk.
    t = np.linspace(0, 0.1, 1600, dtype=np.float32)
    soft_chunk = (0.005 * np.sin(2 * np.pi * 220 * t)).astype(np.float32)
    rms_in = float(np.sqrt(np.mean(soft_chunk * soft_chunk)))
    pcm_out, gain = qa_voice.boost_chunk_for_vosk(soft_chunk, rms_in, 1.0)
    boosted = np.frombuffer(pcm_out, dtype=np.int16).astype(np.float32) / 32768.0
    rms_out = float(np.sqrt(np.mean(boosted * boosted)))
    assert gain >= 10.0
    assert rms_out >= rms_in * 8.0

    # Trailing hangover flushes within <= 600ms (and <= 400ms once greeting seen).
    assert qa_voice.WAKE_HANGOVER_CHUNKS <= 6
    assert qa_voice.WAKE_GREETING_HANGOVER_CHUNKS <= 4
    assert qa_voice.WAKE_PREROLL_ONSET_CHUNKS >= 2

    # Common Vosk phonetic mis-hearings still trigger wake detection.
    for variant in ("hey aging", "hey ancient", "hey jiminy", "hey germany", "heyy agent"):
        assert qa_voice.detect_wake_phrase(variant), variant
    assert not qa_voice.detect_wake_phrase("ancient history of germany")


def test_grammar_wake_spotter_helpers_and_peak_safe_agc():
    import json
    import numpy as np

    # Grammar builders cover EN/DE/IT with [unk] sink and no out-of-vocab 'antigravity' warning token.
    for lang in ("en", "de", "it"):
        phrases = json.loads(qa_voice.build_wake_grammar(lang))
        assert "[unk]" in phrases
        assert "antigravity" not in phrases

    # Confident grammar match strips [unk] and passes.
    good = {
        "text": "[unk] hey agent",
        "result": [
            {"word": "[unk]", "conf": 0.9},
            {"word": "hey", "conf": 0.72},
            {"word": "agent", "conf": 1.0},
        ],
    }
    hit = qa_voice.extract_grammar_wake_match(good, is_partial=False)
    assert hit is not None
    assert hit[0] == "hey agent"
    assert hit[1] >= 0.85

    # Low-confidence guess is rejected before hitting Stage-2 Whisper.
    noisy = {
        "text": "hey gemini",
        "result": [
            {"word": "hey", "conf": 0.35},
            {"word": "gemini", "conf": 0.62},
        ],
    }
    assert qa_voice.extract_grammar_wake_match(noisy, is_partial=False) is None

    # Partial grammar format uses partial / partial_result keys.
    partial = {
        "partial": "ciao agente",
        "partial_result": [
            {"word": "ciao", "conf": 0.95},
            {"word": "agente", "conf": 1.0},
        ],
    }
    p_hit = qa_voice.extract_grammar_wake_match(partial, is_partial=True)
    assert p_hit is not None and p_hit[0] == "ciao agente"

    # Bare target ("agent") is only forwarded when Stage-2 CUDA Whisper verifier is ready and confidence is high.
    bare = {"text": "agent [unk]", "result": [{"word": "agent", "conf": 1.0}, {"word": "[unk]", "conf": 0.9}]}
    assert qa_voice.extract_grammar_wake_match(bare, allow_bare_target=False) is None
    b_hit = qa_voice.extract_grammar_wake_match(bare, allow_bare_target=True)
    assert b_hit is not None and b_hit[0] == "agent" and b_hit[1] == 1.0
    bare_low = {"text": "agent", "result": [{"word": "agent", "conf": 0.7}]}
    assert qa_voice.extract_grammar_wake_match(bare_low, allow_bare_target=True) is None

    # Peak-safe AGC caps gain on high-crest transients to avoid clipping distortion.
    spiky = np.zeros(1600, dtype=np.float32)
    spiky[100] = 0.5
    spiky += 0.002
    rms_spiky = float(np.sqrt(np.mean(spiky * spiky)))
    _, capped_gain = qa_voice.boost_chunk_for_vosk(spiky, rms_spiky, 1.0)
    assert capped_gain <= 2.0

    # Whisper vocative punctuation between greeting and target must still match & strip cleanly.
    assert qa_voice.detect_wake_phrase("Hey, Agent.")
    assert qa_voice.detect_wake_phrase("Hey, Gemini!")
    assert qa_voice.detect_wake_phrase("Hallo, Agent.")
    assert qa_voice.detect_wake_phrase("Ciao, Agente!")
    assert qa_voice.strip_wake_phrase("Hey, Agent, open terminal") == "open terminal"
    assert qa_voice.strip_wake_phrase("Ciao, Agente, controlla la CPU") == "controlla la CPU"

    # Very soft speech (~0.0015 RMS) gets lifted >= 15x while staying peak-safe.
    t = np.linspace(0, 0.1, 1600, dtype=np.float32)
    whisper_soft = (0.002 * np.sin(2 * np.pi * 220 * t)).astype(np.float32)
    rms_whisper = float(np.sqrt(np.mean(whisper_soft * whisper_soft)))
    _, whisper_gain = qa_voice.boost_chunk_for_vosk(whisper_soft, rms_whisper, 1.0)
    assert whisper_gain >= 15.0


def test_resolve_whisper_model_path_prefers_finetuned_ct2_model(tmp_path, monkeypatch):
    incomplete_ft = tmp_path / "ft_incomplete"
    incomplete_ft.mkdir()
    (incomplete_ft / "config.json").write_text("{}", encoding="utf-8")

    turbo = tmp_path / "large-v3-turbo"
    turbo.mkdir()
    (turbo / "model.bin").write_bytes(b"turbo")

    monkeypatch.setattr(qa_voice, "WHISPER_FINETUNED_DIR", incomplete_ft)
    monkeypatch.setattr(qa_voice, "WHISPER_TURBO_DIR", turbo)
    assert qa_voice.resolve_whisper_model_path() == turbo

    valid_ft = tmp_path / "finetuned-whisper-ct2"
    valid_ft.mkdir()
    (valid_ft / "model.bin").write_bytes(b"finetuned")
    monkeypatch.setattr(qa_voice, "WHISPER_FINETUNED_DIR", valid_ft)
    assert qa_voice.resolve_whisper_model_path() == valid_ft


def test_adaptive_wake_gate_bounds_and_language_ordering():
    # Custom learned quiet-headset gate bounds allow softer wake onset than stock floor.
    assert qa_voice.compute_wake_gate(0.0003, min_gate=0.00045, max_gate=0.0022) == pytest.approx(0.00045)
    assert qa_voice.compute_wake_gate(0.0040, min_gate=0.00045, max_gate=0.0022) == pytest.approx(0.0022)

    recs = {"en": "rec_en", "de": "rec_de", "it": "rec_it"}
    ordered = qa_voice.order_wake_recognizers(recs, ["it", "de"])
    assert [lang for lang, _ in ordered] == ["it", "de", "en"]


def test_build_whisper_transcribe_kwargs_uses_learned_vad_and_hotwords():
    prof = qa_voice.qa_memory.empty_profile()
    qa_voice.qa_memory.learn_correction("open nord drive", "open NORDCON", prof)
    # Simulate two VAD-clipped turns on this headset so threshold drops and pad widens.
    qa_voice.qa_memory.record_transcription_outcome("bluez_input.xm6", vad_retried=True, empty=False, lang="en", profile=prof)
    qa_voice.qa_memory.record_transcription_outcome("bluez_input.xm6", vad_retried=True, empty=False, lang="en", profile=prof)

    kwargs = qa_voice.build_whisper_transcribe_kwargs("bluez_input.xm6", prof, beam_size=5)
    assert kwargs["vad_filter"] is True
    assert kwargs["vad_parameters"]["threshold"] < 0.35
    assert kwargs["vad_parameters"]["speech_pad_ms"] > 300
    assert kwargs["no_speech_threshold"] > 0.65
    assert "NORDCON" in kwargs["initial_prompt"]
    assert "NORDCON" in kwargs.get("hotwords", "")


def test_cli_learn_correction_with_expected_text_one_arg(tmp_path):
    import json
    import subprocess
    import sys
    import numpy as np

    prof_path = tmp_path / "voice_profile.json"
    samples_dir = tmp_path / "voice_samples"
    prof = qa_voice.qa_memory.load_profile(prof_path)

    t = np.linspace(0, 0.8, int(16000 * 0.8), dtype=np.float32)
    clip = (0.15 * np.sin(2 * np.pi * 210 * t)).astype(np.float32)
    saved = qa_voice.qa_memory.save_training_sample(
        clip,
        "open nord drive",
        lang="en",
        source="wake",
        samples_dir=samples_dir,
        profile=prof,
    )
    assert saved is not None
    qa_voice.qa_memory.save_profile(prof, prof_path)

    script_path = Path.home() / ".config/quickshell/ii/scripts/ai/quick_agent_voice.py"
    res = subprocess.run(
        [
            sys.executable,
            str(script_path),
            "--profile-file",
            str(prof_path),
            "--samples-dir",
            str(samples_dir),
            "--learn-correction",
            "open NORDCON",
            "--expected-text",
            "open nord drive",
        ],
        capture_output=True,
        text=True,
        check=True,
    )
    payload = json.loads(res.stdout)
    assert payload["ok"] is True
    assert payload["relabelled"] is True
    assert payload["learned"] == [["nord drive", "NORDCON"]]

    reloaded = qa_voice.qa_memory.load_profile(prof_path)
    assert reloaded["corrections"].get("nord drive") == "NORDCON"
    rows = qa_voice.qa_memory._load_manifest(samples_dir)
    assert len(rows) == 1
    assert rows[0]["corrected"] is True
    assert rows[0]["text"] == "open NORDCON"
    assert rows[0]["original_text"] == "open nord drive"


def test_cli_learn_correction_two_args_and_explicit_expected_text(tmp_path):
    import json
    import subprocess
    import sys
    import numpy as np

    prof_path = tmp_path / "voice_profile.json"
    samples_dir = tmp_path / "voice_samples"
    prof = qa_voice.qa_memory.load_profile(prof_path)

    t = np.linspace(0, 0.8, int(16000 * 0.8), dtype=np.float32)
    clip = (0.15 * np.sin(2 * np.pi * 220 * t)).astype(np.float32)
    qa_voice.qa_memory.save_training_sample(
        clip,
        "open nord drive.",
        lang="en",
        source="wake",
        samples_dir=samples_dir,
        profile=prof,
    )
    qa_voice.qa_memory.save_profile(prof, prof_path)

    script_path = Path.home() / ".config/quickshell/ii/scripts/ai/quick_agent_voice.py"
    # Mismatched --expected-text learns the phrase mapping but refuses to relabel an unrelated clip.
    res_mismatch = subprocess.run(
        [
            sys.executable,
            str(script_path),
            "--profile-file",
            str(prof_path),
            "--samples-dir",
            str(samples_dir),
            "--learn-correction",
            "open nord drive",
            "open NORDCON",
            "--expected-text",
            "something unrelated",
        ],
        capture_output=True,
        text=True,
        check=True,
    )
    payload_mismatch = json.loads(res_mismatch.stdout)
    assert payload_mismatch["ok"] is True
    assert payload_mismatch["relabelled"] is False
    assert payload_mismatch["learned"] == [["nord drive", "NORDCON"]]

    # Matching --expected-text (or 2-arg default) relabels the saved clip.
    res_match = subprocess.run(
        [
            sys.executable,
            str(script_path),
            "--profile-file",
            str(prof_path),
            "--samples-dir",
            str(samples_dir),
            "--learn-correction",
            "open nord drive",
            "open NORDCON",
        ],
        capture_output=True,
        text=True,
        check=True,
    )
    payload_match = json.loads(res_match.stdout)
    assert payload_match["ok"] is True
    assert payload_match["relabelled"] is True


def test_cli_learn_correction_validation_errors():
    import subprocess
    import sys

    script_path = Path.home() / ".config/quickshell/ii/scripts/ai/quick_agent_voice.py"

    # 1-arg --learn-correction without --expected-text must fail with usage error.
    res1 = subprocess.run(
        [sys.executable, str(script_path), "--learn-correction", "open NORDCON"],
        capture_output=True,
        text=True,
        check=False,
    )
    assert res1.returncode != 0
    assert "--expected-text" in res1.stderr

    # --expected-text alone without --learn-correction must fail with usage error.
    res2 = subprocess.run(
        [sys.executable, str(script_path), "--expected-text", "open nord drive"],
        capture_output=True,
        text=True,
        check=False,
    )
    assert res2.returncode != 0
    assert "--learn-correction" in res2.stderr


def test_multilingual_wake_best_match_hangover_and_stalled_stream_watchdog():
    # 1. Greeting hangover must be >= 2 chunks so a single 100ms dip between "Ciao"/"Hallo"/"Hey"
    #    and "Agente"/"Agent" does not decrement 1 -> 0 and reset Vosk mid-phrase.
    assert qa_voice.WAKE_GREETING_HANGOVER_CHUNKS >= 2
    assert qa_voice.WAKE_HANGOVER_CHUNKS >= 3

    # 2. Cross-language selection picks highest-confidence full greeting+target match
    #    instead of letting English (checked first) shadow Italian or German wake phrases.
    it_best = qa_voice.pick_best_wake_match([
        ("en", "agent", 0.96, False),
        ("en", "hey agent", 0.59, False),
        ("it", "ciao agente", 0.92, False),
    ])
    assert it_best == ("it", "ciao agente", 0.92, False)

    de_best = qa_voice.pick_best_wake_match([
        ("en", "hey agent", 0.61, True),
        ("de", "hallo agent", 0.89, True),
    ])
    assert de_best == ("de", "hallo agent", 0.89, True)

    assert qa_voice.pick_best_wake_match([]) is None

    # 3. Dedicated per-language Whisper Stage-2 verification prompts exist for EN, DE, and IT.
    for lang, expected in (("en", "Hey Agent"), ("de", "Hallo Agent"), ("it", "Ciao Agente")):
        assert expected in qa_voice.WAKE_VERIFY_PROMPTS_BY_LANG[lang]

    # 4. Stalled PipeWire/FFmpeg stream watchdog triggers when 0 bytes arrive for >= STREAM_STALL_TIMEOUT_S.
    assert qa_voice.STREAM_STALL_TIMEOUT_S <= 3.0
    assert not qa_voice.is_audio_stream_stalled(last_data_at=10.0, now_mono=11.2)
    assert qa_voice.is_audio_stream_stalled(last_data_at=10.0, now_mono=12.6)


import importlib.util
from pathlib import Path

PATH = Path.home() / ".config/quickshell/ii/scripts/audio/bt_audio_guard.py"
spec = importlib.util.spec_from_file_location("bt_audio_guard", PATH)
g = importlib.util.module_from_spec(spec)
import sys
sys.modules["bt_audio_guard"] = g
spec.loader.exec_module(g)

PROFILES = {
    "off": {"description": "Off", "priority": 0, "available": True},
    "a2dp-sink-sbc": {"description": "High Fidelity (A2DP, Codec SBC)", "priority": 132, "available": True},
    "a2dp-sink-aac": {"description": "High Fidelity (A2DP, Codec AAC)", "priority": 133, "available": True},
    "a2dp-sink": {"description": "High Fidelity (A2DP, Codec LDAC)", "priority": 134, "available": True},
    "headset-head-unit": {"description": "Headset (HFP, Codec mSBC)", "priority": 6, "available": True},
}


def test_best_profile_skips_ldac_and_aac_and_prefers_bap_duplex():
    assert g.best_a2dp_profile(PROFILES) == "a2dp-sink-sbc"
    with_xq = {**PROFILES, "a2dp-sink-sbc_xq": {"description": "SBC-XQ", "priority": 131, "available": True}}
    assert g.best_a2dp_profile(with_xq) == "a2dp-sink-sbc_xq"
    with_bap = {**with_xq, "bap-sink": {"description": "LE Audio BAP LC3 48kHz", "priority": 100, "available": True}}
    assert g.best_a2dp_profile(with_bap) == "bap-sink"
    with_dup = {**with_bap, "bap-duplex": {"description": "High Fidelity Duplex LC3 48kHz+32kHz", "priority": 100, "available": True}}
    assert g.best_a2dp_profile(with_dup) == "bap-duplex"
    assert g.best_a2dp_profile(with_dup, preferred="bap-sink") == "bap-duplex"
    assert g.is_a2dp("bap-sink") and g.is_a2dp("bap-duplex") and not g.is_hfp("bap-duplex")
    assert g.best_a2dp_profile(PROFILES, preferred="a2dp-sink-aac") == "a2dp-sink-sbc"
    assert g.best_a2dp_profile({"off": PROFILES["off"]}) == ""


def test_profile_classification():
    assert g.is_a2dp("a2dp-sink-aac") and not g.is_a2dp("headset-head-unit")
    assert g.is_hfp("headset-head-unit-cvsd") and g.is_hfp("headset-head-unit")
    assert not g.is_hfp("off")


def test_auto_reconnect_only_after_stack_reset():
    assert g.should_auto_reconnect(100.0, 95.0)       # dropped 5s after bluetoothd restart
    assert g.should_auto_reconnect(100.0, 110.0)      # restart detected just after the drop
    assert not g.should_auto_reconnect(100.0, 0.0)    # no stack event -> manual disconnect respected
    assert not g.should_auto_reconnect(100.0, 10.0)   # unrelated old event


def test_sink_volume_percent():
    sink = {"volume": {"front-left": {"value": 45875, "value_percent": "70%"}, "front-right": {"value": 45875, "value_percent": "70%"}}}
    assert g.sink_volume_percent(sink) == 70
    assert g.sink_volume_percent({}) is None
    assert g.sink_volume_percent(None) is None


def test_address_and_movable_streams():
    assert g.bluez_address({"name": "bluez_card.80_99_E7_F0_7D_6F", "properties": {}}) == "80:99:E7:F0:7D:6F"
    assert g.movable_sink_input({"properties": {"application.name": "Brave", "media.name": "Playback"}})
    assert not g.movable_sink_input({"properties": {"media.name": "Combined Sound output"}})
    assert not g.movable_sink_input({"properties": {"node.dont-reconnect": "true"}})


def test_preferred_bearer_switches_to_bredr_when_le_connect_fails(monkeypatch):
    calls = []

    def fake_run(cmd, timeout=5.0):
        calls.append(cmd)
        import subprocess
        # Device supports LE Audio UUID
        if cmd[:3] == ["busctl", "get-property", "org.bluez"] and cmd[-1] == "UUIDs":
            return subprocess.CompletedProcess(cmd, 0, stdout=f'as 1 "{g.BAP_ASCS_UUID}"\n', stderr="")
        if cmd[:3] == ["busctl", "get-property", "org.bluez"] and cmd[-1] == "PreferredBearer":
            return subprocess.CompletedProcess(cmd, 0, stdout='s "le"\n', stderr="")
        # Simulate LE1.Connect failing authentication -> LE1.Connected stays false
        if "org.bluez.Bearer.LE1" in cmd and cmd[-1] == "Connect":
            return subprocess.CompletedProcess(cmd, 1, stdout="", stderr="Authentication failure")
        if "org.bluez.Bearer.LE1" in cmd and cmd[-1] == "Connected":
            return subprocess.CompletedProcess(cmd, 0, stdout="b false\n", stderr="")
        if "org.bluez.Bearer.BREDR1" in cmd and cmd[-1] == "Connect":
            return subprocess.CompletedProcess(cmd, 0, stdout="", stderr="")
        return subprocess.CompletedProcess(cmd, 0, stdout="", stderr="")

    monkeypatch.setattr(g, "run", fake_run)
    used_bearer = g.connect_best_bearer("/org/bluez/hci0/dev_80_99_E7_F0_7D_6F")
    assert used_bearer == "bredr"
    assert any("org.bluez.Bearer.BREDR1" in c and c[-1] == "Connect" for c in calls)
    assert any(c[-3:] == ["PreferredBearer", "s", "bredr"] for c in calls)


def test_idle_tick_skips_redundant_pactl_queries_and_uses_slow_poll(monkeypatch):
    pactl_calls = []

    def fake_pactl_json(kind):
        pactl_calls.append(kind)
        return []

    monkeypatch.setattr(g, "pactl_json", fake_pactl_json)
    monkeypatch.setattr(g, "list_adapters", lambda: [("/org/bluez/hci0", "AA:BB:CC:DD:EE:FF", True)])
    monkeypatch.setattr(g, "disabled_adapters", lambda: set())
    monkeypatch.setattr(g, "bluetoothd_pid", lambda: "1234")
    monkeypatch.setattr(g, "run", lambda cmd, timeout=5.0: __import__("subprocess").CompletedProcess(cmd, 0, stdout="b true\n", stderr=""))

    guard = g.Guard()
    assert not guard.needs_fast_poll()
    guard.tick()
    assert pactl_calls == ["cards"]
    assert not guard.needs_fast_poll()

    # Grace/reconnect state switches back to fast poll.
    guard.recent_disconnects["bluez_card.TEST"] = (1.0, "/org/bluez/hci0/dev_TEST")
    assert guard.needs_fast_poll()
    guard.recent_disconnects.clear()
    guard.cards["bluez_card.TEST"] = g.CardState(announced=True, off_since=1.0)
    assert guard.needs_fast_poll()


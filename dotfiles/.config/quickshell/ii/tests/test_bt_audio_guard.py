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

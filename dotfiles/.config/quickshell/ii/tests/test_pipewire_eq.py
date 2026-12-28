"""Tests for native PipeWire 10-band equalizer backend and QML persistence."""
from __future__ import annotations

import importlib.util
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

BASE = Path(__file__).resolve().parents[1]
MOD_PATH = BASE / "scripts/desktop_expansion/pipewire_eq.py"


def _load():
    spec = importlib.util.spec_from_file_location("pipewire_eq", MOD_PATH)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def test_sanitize_and_preamp_bounds():
    m = _load()
    clamped = m.sanitize_gains([20, -25, 0, 1.25, 2, 3, 4, 5, 6, 7])
    assert len(clamped) == 10
    assert clamped[0] == 12.0
    assert clamped[1] == -12.0
    assert m.compute_preamp([0] * 10) == 0.0
    assert m.compute_preamp([10] + [0] * 9) == -6.5


def test_render_filter_chain_has_all_10_biquads_and_target():
    m = _load()
    conf = m.render_filter_chain_conf(m.PRESETS["bass_boost"]["gains"], "alsa_output.usb-DAC")
    assert 'label = bq_lowshelf' in conf
    assert 'label = bq_highshelf' in conf
    assert conf.count('label = bq_peaking') == 8
    assert 'node.name    = "effect_input.ii_eq10"' in conf
    assert 'target.object = "alsa_output.usb-DAC"' in conf
    # Must never point the EQ output back at itself.
    assert 'target.object = "effect_input.ii_eq10"' not in m.render_filter_chain_conf([0] * 10, m.EQ_SINK_NAME)


def test_find_eq_node_id_and_pw_cli_params():
    m = _load()
    dump = [
        {"id": 12, "type": "PipeWire:Interface:Node", "info": {"props": {"node.name": "other"}}},
        {
            "id": 44,
            "type": "PipeWire:Interface:Node",
            "info": {"props": {"node.name": m.EQ_OUTPUT_NAME}, "params": {"Props": []}},
        },
        {
            "id": 43,
            "type": "PipeWire:Interface:Node",
            "info": {
                "props": {"node.name": m.EQ_SINK_NAME},
                "params": {"Props": [{"params": ["eq_band_1:Gain", 0.0]}]},
            },
        },
    ]
    assert m.find_eq_node_id(dump) == 43
    params = m.build_pw_cli_params([1, 2, 3, 4, 5, 6, 7, 8, 9, 10])
    assert '"eq_band_1:Gain", 1.0' in params
    assert '"eq_band_10:Gain", 10.0' in params


def test_dispatch_dry_run_enable_set_bands_disable():
    m = _load()
    sinks = [{"name": "alsa_output.pci"}, {"name": m.EQ_SINK_NAME}]
    streams = [
        {"index": 7, "properties": {"application.name": "Brave"}},
        {"index": 8, "properties": {"node.virtual": "true"}},
    ]
    enabled = m.dispatch(
        {
            "action": "enable",
            "dryRun": True,
            "gains": m.PRESETS["vocal_lecture"]["gains"],
            "_sinks": sinks,
            "_streams": streams,
            "_defaultSink": "alsa_output.pci",
        }
    )
    assert enabled["targetSink"] == "alsa_output.pci"
    assert ["pactl", "move-sink-input", "7", m.EQ_SINK_NAME] in enabled["commands"]
    assert all("8" not in c for c in enabled["commands"])

    live = m.dispatch({"action": "set_bands", "dryRun": True, "gains": [1] * 10, "_nodeId": 99})
    assert live["liveUpdate"] is True
    assert live["commands"][0][0:3] == ["pw-cli", "set-param", "99"]

    disabled = m.dispatch(
        {
            "action": "disable",
            "dryRun": True,
            "targetSink": "alsa_output.pci",
            "_sinks": sinks,
            "_streams": streams,
        }
    )
    assert ["pactl", "set-default-sink", "alsa_output.pci"] in disabled["commands"]
    assert ["systemctl", "--user", "stop", m.SERVICE_NAME] == disabled["commands"][-1]


def test_qml_singleton_immutable_config_updates():
    with tempfile.TemporaryDirectory() as d:
        r = Path(d)
        (r / "services").mkdir()
        (r / "modules/common").mkdir(parents=True)
        shutil.copy(BASE / "services/PipewireEqualizer.qml", r / "services/PipewireEqualizer.qml")
        (r / "services/qmldir").write_text("module qs.services\nsingleton PipewireEqualizer 1.0 PipewireEqualizer.qml\n")
        (r / "modules/common/qmldir").write_text("module qs.modules.common\nsingleton Config 1.0 Config.qml\n")
        (r / "modules/common/Config.qml").write_text(
            'pragma Singleton\nimport QtQuick\nQtObject { property QtObject options: QtObject { property var desktopExpansion: ({other:{keep:true}, audio:{scenes:[{id:"s1"}]}}) } }'
        )
        (r / "shell.qml").write_text(
            """import QtQuick
import Quickshell
import qs.services
import qs.modules.common
ShellRoot {
    Component.onCompleted: {
        const before = Config.options.desktopExpansion;
        PipewireEqualizer.applyPreset("bass_boost");
        if (Config.options.desktopExpansion === before) throw Error("Mutated in place");
        if (!Config.options.desktopExpansion.other.keep) throw Error("Lost sibling");
        if (Config.options.desktopExpansion.audio.scenes.length !== 1) throw Error("Lost scenes");
        if (PipewireEqualizer.gains[0] !== 5.5) throw Error("Preset gains missing");
        PipewireEqualizer.setBandGain(0, 7.0);
        if (PipewireEqualizer.activePresetId !== "custom") throw Error("Expected custom preset");
        if (!PipewireEqualizer.saveCustomPreset("Desk")) throw Error("Save preset failed");
        if (PipewireEqualizer.activePresetId !== "custom:Desk") throw Error("Custom preset ID wrong");
        console.log("EQ_QML_PASS");
        Qt.quit();
    }
}"""
        )
        env = {**os.environ, "QT_QPA_PLATFORM": "offscreen", "XDG_STATE_HOME": str(r / "state")}
        try:
            res = subprocess.run(["quickshell", "-p", str(r), "--no-color"], env=env, capture_output=True, text=True, timeout=3)
            out = res.stdout + res.stderr
        except subprocess.TimeoutExpired as error:
            out = (error.stdout or b"").decode(errors="replace") + (error.stderr or b"").decode(errors="replace")
        assert "EQ_QML_PASS" in out, out

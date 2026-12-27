"""Hyprland settings backend: validation and generated Lua."""
import importlib.util
import json
import os
import shutil
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / "scripts/hyprland/hypr_settings.py"
SETTINGS_QML = ROOT / "modules/settings"
LUAC = shutil.which("luac")


@pytest.fixture()
def backend(tmp_path, monkeypatch):
    hypr = tmp_path / "hypr"
    (hypr / "hyprland").mkdir(parents=True)
    (hypr / "hyprland/env.lua").write_text('hl.env("FOO", "bar")\nhl.env("DIRS", h.expand("~/x"))\n')
    (hypr / "hyprland/execs.lua").write_text('-- Audio\nstart("easyeffects --hide")\n-- Clipboard: one\nstart("clip \\"q\\"")\n')
    monkeypatch.setenv("HYPR_SETTINGS_HYPR_DIR", str(hypr))
    monkeypatch.setenv("HYPR_SETTINGS_STATE", str(tmp_path / "state.json"))
    spec = importlib.util.spec_from_file_location("hypr_settings_under_test", SCRIPT)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module, hypr, tmp_path / "state.json"


def test_save_generates_valid_lua(backend):
    module, hypr, state_path = backend
    result = module.cmd_save({
        "options": {"general.gaps_in": 99, "decoration.dim_inactive": False, "input.kb_layout": "it,de"},
        "env": [{"name": "MY_VAR", "value": 'quote " and \\ backslash'}],
        "binds": [{"mods": ["Super", "Shift"], "key": "K", "action": "exec", "arg": "kitty -e htop", "description": "Top"}],
        "rules": [{"matchClass": "^(pavucontrol)$", "float": True, "center": True, "opacity": 0.9,
                   "widthPercent": 50, "heightPercent": 40, "workspace": "3", "silent": True}],
        "autostart": {"disabled": ["easyeffects --hide"], "extra": [{"command": "discord", "enabled": True}]},
    }, apply=False)
    assert result["ok"], result
    main = (hypr / "hyprland/settings_ui.lua").read_text()
    assert "gaps_in = 40" in main  # clamped to the schema maximum
    assert 'hl.env("MY_VAR", "quote \\" and \\\\ backslash")' in main
    assert 'workspace = "3 silent"' in main and "size = " in main
    binds = (hypr / "hyprland/settings_ui_binds.lua").read_text()
    assert 'bind("Super+Shift", "K", "exec", "kitty -e htop", { description = "Top" })' in binds
    autostart = (hypr / "hyprland/settings_ui_autostart.lua").read_text()
    assert '"easyeffects --hide"' in autostart and '"discord"' in autostart
    assert json.loads(state_path.read_text())["options"]["general.gaps_in"] == 40
    if LUAC:
        for name in ("settings_ui.lua", "settings_ui_binds.lua", "settings_ui_autostart.lua"):
            subprocess.run([LUAC, "-p", str(hypr / "hyprland" / name)], check=True)


@pytest.mark.parametrize("data", [
    {"options": {"general.bogus": 1}},
    {"options": {"general.layout": "spiral"}},
    {"env": [{"name": "1BAD", "value": "x"}]},
    {"binds": [{"mods": ["Hyper"], "key": "K", "action": "exec", "arg": "x"}]},
    {"binds": [{"mods": ["Super"], "key": "K", "action": "exec", "arg": ""}]},
    {"binds": [{"mods": ["Super"], "key": "K", "action": "exec", "arg": "a"},
               {"mods": ["Super"], "key": "k", "action": "exec", "arg": "b"}]},
    {"rules": [{"float": True}]},
    {"rules": [{"matchClass": "(", "float": True}]},
    {"rules": [{"matchClass": "x", "widthPercent": 50}]},
])
def test_invalid_input_is_rejected_without_writing(backend, data):
    module, hypr, state_path = backend
    with pytest.raises(module.ValidationError):
        module.cmd_save(data, apply=False)
    assert not state_path.exists()
    assert not (hypr / "hyprland/settings_ui.lua").exists()


def test_parsers_read_hand_written_files(backend):
    module, _, _ = backend
    env = module.parse_env_defaults()
    assert env[0] == {"name": "FOO", "value": "bar", "computed": False}
    assert env[1]["computed"] is True
    builtin = module.parse_builtin_autostart({"easyeffects --hide"})
    assert builtin == [
        {"command": "easyeffects --hide", "group": "Audio", "enabled": False},
        {"command": 'clip "q"', "group": "Clipboard", "enabled": True},
    ]


def test_settings_menu_has_no_raw_config_editors():
    hypr_page = (SETTINGS_QML / "HyprConfig.qml").read_text()
    assert "FileView" not in hypr_page and "MaterialTextArea" not in hypr_page
    assert not (SETTINGS_QML / "DesktopSettingsJsonEditor.qml").exists()
    for page in ("InterfaceConfig.qml", "DateTimeLanguageConfig.qml", "DesktopSettingsPinnedApps.qml",
                 "DesktopSettingsRegexList.qml"):
        text = (SETTINGS_QML / page).read_text()
        assert "root.parseJson(text," not in text and "Edit JSON" not in text and "rawJsonEditor" not in text and "DesktopSettingsJsonEditor" not in text
    for page in ("HyprConfig.qml", "ServicesConfig.qml", "InterfaceConfig.qml", "DisplayPowerConfig.qml",
                 "ClipboardPrivacyConfig.qml", "FileSearchConfig.qml"):
        text = (SETTINGS_QML / page).read_text()
        assert "MaterialTextArea" not in text and "TextArea {" not in text, page
    header = (ROOT / "modules/common/widgets/SettingsPageHeader.qml").read_text()
    assert "openConfigFile" not in header

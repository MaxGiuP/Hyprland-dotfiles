"""Isolated integration tests for the ./ii-plugin manager."""

from __future__ import annotations

import os
from pathlib import Path
import subprocess
import sys


REPO = Path(__file__).resolve().parents[1]
CLI = REPO / "ii-plugin"


def run_cli(home: Path, *args: str, extra_env: dict[str, str] | None = None) -> subprocess.CompletedProcess[str]:
    env = os.environ.copy()
    env.update({
        "HOME": str(home),
        "XDG_CONFIG_HOME": str(home / ".config"),
        "XDG_STATE_HOME": str(home / ".local/state"),
        "II_DOTFILES_REPO": str(REPO),
        "II_PLUGIN_NO_SYSTEMCTL": "1",
        "II_PLUGIN_NO_HYPRCTL": "1",
        "II_PLUGIN_NO_BUILD": "1",
    })
    if extra_env:
        env.update(extra_env)
    return subprocess.run(
        [sys.executable, str(CLI), *args],
        env=env,
        capture_output=True,
        text=True,
        check=False,
    )


def test_detect_zenbook_duo_via_dmi_and_drm(tmp_path: Path):
    home = tmp_path / "home"
    home.mkdir()
    dmi = tmp_path / "dmi"
    dmi.mkdir()
    (dmi / "product_name").write_text("ZenBook UX482EG_UX482EG\n", encoding="utf-8")
    drm = tmp_path / "drm"
    drm.mkdir()
    (drm / "card0-eDP-1").mkdir()
    (drm / "card0-eDP-2").mkdir()

    res = run_cli(home, "detect", extra_env={"II_TEST_DMI_DIR": str(dmi), "II_TEST_DRM_DIR": str(drm)})
    assert res.returncode == 0
    assert "zenbook-duo" in res.stdout.splitlines()


def test_enable_and_disable_plugins_isolated(tmp_path: Path):
    home = tmp_path / "home"
    home.mkdir()

    res = run_cli(home, "enable", "tv-mode", "zenbook-duo")
    assert res.returncode == 0, res.stderr

    enabled = (home / ".config/illogical-impulse/enabled-plugins.txt").read_text(encoding="utf-8").splitlines()
    assert "tv-mode" in enabled
    assert "zenbook-duo" in enabled

    assert (home / ".config/hypr/hyprland/plugins.d/tv-mode.lua").is_file()
    assert (home / ".config/hypr/hyprland/plugins.d/tv-mode.binds.lua").is_file()
    assert (home / ".config/hypr/hyprland/plugins.d/zenbook-duo.lua").is_file()
    assert (home / ".config/hypr/hyprland/plugins.d/zenbook-duo.binds.lua").is_file()
    assert (home / ".config/quickshell/tv-home/shell.qml").is_file()
    assert (home / ".local/bin/ii-zenbook-duo").is_file()

    res_dis = run_cli(home, "disable", "tv-mode")
    assert res_dis.returncode == 0, res_dis.stderr

    enabled_after = (home / ".config/illogical-impulse/enabled-plugins.txt").read_text(encoding="utf-8").splitlines()
    assert "tv-mode" not in enabled_after
    assert "zenbook-duo" in enabled_after
    assert not (home / ".config/hypr/hyprland/plugins.d/tv-mode.lua").exists()
    assert not (home / ".config/hypr/hyprland/plugins.d/tv-mode.binds.lua").exists()
    assert not (home / ".config/quickshell/tv-home/shell.qml").exists()
    assert (home / ".local/bin/ii-zenbook-duo").is_file()

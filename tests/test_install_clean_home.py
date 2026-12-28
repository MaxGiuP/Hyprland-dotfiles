"""Clean-HOME smoke test for install.sh --configs-only."""

from __future__ import annotations

import json
import os
from pathlib import Path
import subprocess


REPO = Path(__file__).resolve().parents[1]


def test_clean_home_install(tmp_path: Path):
    home = tmp_path / "fresh_user"
    home.mkdir()
    env = os.environ.copy()
    env.update({
        "HOME": str(home),
        "XDG_CONFIG_HOME": str(home / ".config"),
        "XDG_STATE_HOME": str(home / ".local/state"),
        "II_PLUGIN_NO_SYSTEMCTL": "1",
        "II_PLUGIN_NO_HYPRCTL": "1",
    })
    res = subprocess.run(
        ["bash", str(REPO / "install.sh"), "-y", "--configs-only", "--no-auto-plugins"],
        env=env,
        capture_output=True,
        text=True,
        check=False,
    )
    assert res.returncode == 0, f"stdout:\n{res.stdout}\nstderr:\n{res.stderr}"

    assert (home / ".config/hypr/hyprland.lua").is_file()
    assert not (home / ".config/hypr/hyprland/monitor_layout.lua").exists()
    assert not (home / ".config/hypr/hyprland/peripherals.lua").exists()

    cfg_text = (home / ".config/illogical-impulse/config.json").read_text(encoding="utf-8")
    assert f"{home}/Pictures/Wallpapers/dynamic-system" in cfg_text
    assert "__HOME__" not in cfg_text
    assert "/home/linmax" not in cfg_text

    for bin_name in ("ii-plugin", "qs", "quickshell", "ii-usage", "ii-events"):
        p = home / ".local/bin" / bin_name
        assert p.is_file(), f"Missing {p}"
        assert os.access(p, os.X_OK), f"Not executable: {p}"

    palette_path = home / ".local/state/quickshell/user/generated/colors.json"
    assert palette_path.is_file()
    palette = json.loads(palette_path.read_text(encoding="utf-8"))
    assert palette.get("primary", "").startswith("#")

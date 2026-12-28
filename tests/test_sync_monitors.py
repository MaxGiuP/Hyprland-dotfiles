"""Unit tests for dynamic monitor, workspace-bank & dual-touchscreen Lua planning."""

from __future__ import annotations

import importlib.util
from pathlib import Path


SCRIPT = (
    Path(__file__).resolve().parents[1]
    / "dotfiles/.config/hypr/hyprland/scripts/sync_monitors.py"
)
SPEC = importlib.util.spec_from_file_location("sync_monitors", SCRIPT)
sync_monitors = importlib.util.module_from_spec(SPEC)
assert SPEC and SPEC.loader
SPEC.loader.exec_module(sync_monitors)


def test_single_monitor_laptop_with_touch():
    monitors = [
        {"name": "eDP-1", "x": 0, "y": 0, "width": 1920, "height": 1080, "scale": 1, "disabled": False}
    ]
    devices = {"touch": [{"name": "elan-touchscreen"}], "tablets": []}
    cmds = sync_monitors.plan_commands(monitors, devices, has_saved_layout=False)

    assert not any(c.startswith("hl.monitor(") for c in cmds)
    assert 'hl.workspace_rule({ workspace = "1", monitor = "eDP-1", persistent = true })' in cmds
    assert 'hl.workspace_rule({ workspace = "10", monitor = "eDP-1", persistent = true, layout = "scrolling" })' in cmds
    assert not any('workspace = "11"' in c for c in cmds)
    assert 'hl.device({ name = "elan-touchscreen", output = "eDP-1" })' in cmds


def test_zenbook_duo_2021_auto_stacks_and_maps_dual_touch():
    monitors = [
        {"name": "eDP-1", "x": 0, "y": 0, "width": 1920, "height": 1080, "scale": 1, "disabled": False},
        {"name": "eDP-2", "x": 1920, "y": 0, "width": 1920, "height": 515, "scale": 1, "disabled": False},
    ]
    devices = {
        "touch": [
            {"name": "ELAN9008:00 04F3:2D43"},
            {"name": "ELAN9008:01 04F3:2D44"},
        ],
        "tablets": [{"name": "ELAN9008:00 04F3:2D43 Stylus"}],
    }
    cmds = sync_monitors.plan_commands(monitors, devices, has_saved_layout=False)

    assert 'hl.monitor({ output = "eDP-1", mode = "preferred", position = "0x0", scale = 1 })' in cmds
    assert 'hl.monitor({ output = "eDP-2", mode = "preferred", position = "0x1080", scale = 1 })' in cmds
    assert 'hl.workspace_rule({ workspace = "1", monitor = "eDP-1", persistent = true })' in cmds
    assert 'hl.workspace_rule({ workspace = "10", monitor = "eDP-1", persistent = true, layout = "scrolling" })' in cmds
    assert 'hl.workspace_rule({ workspace = "11", monitor = "eDP-2", persistent = true })' in cmds
    assert 'hl.workspace_rule({ workspace = "20", monitor = "eDP-2", persistent = true, layout = "scrolling" })' in cmds
    assert 'hl.device({ name = "ELAN9008:00 04F3:2D43", output = "eDP-1" })' in cmds
    assert 'hl.device({ name = "ELAN9008:01 04F3:2D44", output = "eDP-2" })' in cmds
    assert 'hl.device({ name = "ELAN9008:00 04F3:2D43 Stylus", output = "eDP-1" })' in cmds


def test_dual_monitor_desktop_respects_origin_and_saved_layout():
    monitors = [
        {"name": "HDMI-A-1", "x": 2560, "y": 0, "width": 1920, "height": 1080, "scale": 1, "disabled": False},
        {"name": "DP-1", "x": 0, "y": 0, "width": 2560, "height": 1440, "scale": 1, "disabled": False},
    ]
    cmds = sync_monitors.plan_commands(monitors, {}, has_saved_layout=True)

    assert not any(c.startswith("hl.monitor(") for c in cmds)
    assert 'hl.workspace_rule({ workspace = "1", monitor = "DP-1", persistent = true })' in cmds
    assert 'hl.workspace_rule({ workspace = "11", monitor = "HDMI-A-1", persistent = true })' in cmds

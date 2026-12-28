"""Tests for Hyprland 0.57.2 native scrolling layout and per-workspace scope."""
from __future__ import annotations

import os
from pathlib import Path
import stat
import subprocess
import tempfile

SCRIPTS_DIR = Path.home() / ".config/hypr/hyprland/scripts"


def _make_fake_bin(tmp: Path, workspace_id: int = 2, tiled_layout: str = "dwindle"):
    log = tmp / "hyprctl.log"
    hyprctl = tmp / "hyprctl"
    hyprctl.write_text(
        f"""#!/usr/bin/env bash
printf '%s\\n' "$*" >> "{log}"
case "${{1:-}}" in
    activeworkspace)
        printf '{{"id": {workspace_id}, "tiledLayout": "{tiled_layout}"}}\\n'
        ;;
    getoption)
        printf '{{"str": "{tiled_layout}"}}\\n'
        ;;
    *)
        printf 'ok\\n'
        ;;
esac
"""
    )
    hyprctl.chmod(hyprctl.stat().st_mode | stat.S_IEXEC)

    notify = tmp / "notify-send"
    notify.write_text("#!/usr/bin/env bash\nexit 0\n")
    notify.chmod(notify.stat().st_mode | stat.S_IEXEC)
    return log


def test_select_layout_scroller_maps_to_scrolling_workspace_scope():
    with tempfile.TemporaryDirectory() as d:
        tmp = Path(d)
        log = _make_fake_bin(tmp, workspace_id=3, tiled_layout="dwindle")
        env = {**os.environ, "PATH": f"{tmp}:{os.environ['PATH']}"}
        res = subprocess.run(
            [str(SCRIPTS_DIR / "select_layout.sh"), "scroller", "workspace"],
            env=env,
            capture_output=True,
            text=True,
        )
        assert res.returncode == 0, res.stderr
        calls = log.read_text()
        assert 'hl.workspace_rule({ workspace = "3", layout = "scrolling" })' in calls
        assert "hl.config({ general" not in calls
        assert '"scroller"' not in calls


def test_select_layout_global_scope_updates_config_and_workspace():
    with tempfile.TemporaryDirectory() as d:
        tmp = Path(d)
        log = _make_fake_bin(tmp, workspace_id=10, tiled_layout="scrolling")
        env = {**os.environ, "PATH": f"{tmp}:{os.environ['PATH']}"}
        res = subprocess.run(
            [str(SCRIPTS_DIR / "select_layout.sh"), "master-center", "global"],
            env=env,
            capture_output=True,
            text=True,
        )
        assert res.returncode == 0, res.stderr
        calls = log.read_text()
        assert 'general = { layout = "master" }' in calls
        assert 'orientation = "center"' in calls
        assert 'smart_resizing = false' in calls
        assert 'hl.workspace_rule({ workspace = "10", layout = "master" })' in calls


def test_cycle_layout_advances_workspace_to_scrolling():
    with tempfile.TemporaryDirectory() as d:
        tmp = Path(d)
        log = _make_fake_bin(tmp, workspace_id=4, tiled_layout="master")
        env = {**os.environ, "PATH": f"{tmp}:{os.environ['PATH']}"}
        res = subprocess.run(
            [str(SCRIPTS_DIR / "cycle_layout.sh")],
            env=env,
            capture_output=True,
            text=True,
        )
        assert res.returncode == 0, res.stderr
        calls = log.read_text()
        assert 'hl.workspace_rule({ workspace = "4", layout = "scrolling" })' in calls


def test_select_layout_rejects_bad_scope():
    res = subprocess.run(
        [str(SCRIPTS_DIR / "select_layout.sh"), "dwindle", "invalid"],
        capture_output=True,
        text=True,
    )
    assert res.returncode == 2

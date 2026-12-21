"""Regression tests for XDG systemd app scope naming (Mission Center compatibility) and IBKR Desktop isolation."""
import os
from pathlib import Path
import re
import subprocess
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]
LAUNCH_DETACHED = ROOT / "scripts/launch_detached.sh"
APP_LAUNCH_QML = ROOT / "modules/common/functions/AppLaunch.qml"
IBKR_WRAPPER = Path.home() / ".local/bin/ibkr-desktop"
IBKR_DESKTOP = Path.home() / ".local/share/applications/install4j_hkmld4-ntws.desktop"

# Exact app-rummage cgroup regex used by Mission Center (missioncenter-magpie):
MISSION_CENTER_CGROUP_RE = re.compile(
    r"^(?:apps|app|flatpak|dbus)-(?:[^-]*-)?(?:([^-]+)-[^-]*\.scope|([^@]+?)(?:@[^@]*)?\.(?:service|slice))$"
)


def test_ibkr_wrapper_and_desktop_entry_hardened():
    assert IBKR_WRAPPER.is_file() and os.access(IBKR_WRAPPER, os.X_OK)
    wrapper_text = IBKR_WRAPPER.read_text()
    assert "QT_QPA_PLATFORM=xcb" in wrapper_text
    assert "QT_QPA_PLATFORMTHEME" in wrapper_text
    assert "WAYLAND_DISPLAY" in wrapper_text
    assert "exec systemd-run" in wrapper_text
    assert "install4j_hkmld4-ntws" in wrapper_text

    desktop_text = IBKR_DESKTOP.read_text()
    assert "Exec=/home/linmax/.local/bin/ibkr-desktop" in desktop_text
    assert "StartupWMClass=IBKR Desktop" in desktop_text


def test_applaunch_qml_passes_app_id_to_launch_detached():
    qml_text = APP_LAUNCH_QML.read_text()
    assert '"--app-id"' in qml_text


def test_launch_detached_creates_mission_center_compatible_xdg_scope_and_never_respawns_on_failure():
    with tempfile.TemporaryDirectory() as tmp:
        out_file = Path(tmp) / "cgroup.txt"
        runs_file = Path(tmp) / "runs.txt"
        subprocess.run(
            [
                str(LAUNCH_DETACHED),
                "--app-id",
                "install4j_hkmld4-ntws",
                "sh",
                "-c",
                f'echo run >> "{runs_file}"; cat /proc/self/cgroup > "{out_file}"; exit 137',
            ],
            check=True,
            timeout=10,
        )
        deadline = time.monotonic() + 3.0
        while not out_file.exists() and time.monotonic() < deadline:
            time.sleep(0.05)
        time.sleep(0.25)
        assert out_file.exists(), "Detached child did not write its cgroup path"
        cgroup_line = out_file.read_text().strip()
        run_lines = runs_file.read_text().strip().splitlines()

    assert len(run_lines) == 1, f"Non-zero exit / SIGKILL caused fallback respawn: {run_lines}"
    unit_name = cgroup_line.rsplit("/", 1)[-1]
    match = MISSION_CENTER_CGROUP_RE.match(unit_name)
    assert match is not None, f"Unit {unit_name!r} failed Mission Center app-rummage regex"
    raw_id = match.group(1) or match.group(2)
    unescaped_id = bytes(raw_id, "utf-8").decode("unicode_escape")
    assert unescaped_id == "install4j_hkmld4-ntws", (
        f"Mission Center resolved wrong desktop ID {unescaped_id!r} from {unit_name!r}"
    )

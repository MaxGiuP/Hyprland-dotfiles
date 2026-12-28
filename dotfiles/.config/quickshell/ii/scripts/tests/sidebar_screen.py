#!/usr/bin/env python3
"""Exercise the shell's sidebar entry points against a private cursor and two logical screens."""
import os
from pathlib import Path
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[2]
SCENARIO = """
import QtQuick
import Quickshell
import qs

ShellRoot {
    Timer {
        running: true
        interval: 120
        repeat: true
        property int step: 0
        onTriggered: {
            const state = GlobalStates
            function check(left, right) {
                if (state.sidebarLeftScreen !== left || state.sidebarRightScreen !== right ||
                        state.sidebarLeftOpen !== !!left || state.sidebarRightOpen !== !!right) {
                    console.error("FAIL step", step, "expected", [left, right], "got",
                                  [state.sidebarLeftScreen, state.sidebarRightScreen])
                    Qt.quit()
                }
            }
            switch (step++) {
            case 0:
                state.toggleSidebarLeft()
                state.toggleSidebarRight()
                break
            case 1:
                check("portrait", "portrait")
                state.toggleSidebarLeft()
                state.toggleSidebarRight()
                break
            case 2:
                check("", "")
                state.openSidebarLeft("primary")
                state.openSidebarRight("primary")
                check("primary", "primary")
                state.openCalculator()
                state.openCalendar()
                break
            case 3:
                check("portrait", "portrait")
                state.closeSidebarLeft()
                state.closeSidebarRight()
                state.openSidebarLeft()
                state.openSidebarRight()
                state.closeSidebarLeft()
                state.openSidebarRight("primary")
                break
            case 4:
                check("", "primary")
                state.closeSidebarRight()
                state.toggleSidebarLeft()
                state.toggleSidebarLeft()
                state.toggleSidebarRight()
                state.toggleSidebarRight()
                break
            case 5:
                check("", "")
                state.pinnedSidebarLeftScreen = "primary"
                state.openSidebarLeft()
                state.openSidebarRight("removed")
                break
            case 6:
                check("primary", "portrait")
                state.pinnedSidebarLeftScreen = ""
                state.toggleSidebarLeft()
                state.toggleSidebarRight("primary")
                break
            case 7:
                check("portrait", "primary")
                state.closeSidebarLeft()
                state.closeSidebarRight()
                // A layout change leaves the reported coordinates in a gap.
                state.fakeScreens = [state.fakeScreens[0],
                    {name:"portrait", x:-901, y:-250, width:900, height:1600}]
                state.openSidebarLeft()
                state.openSidebarRight()
                break
            case 8:
                check("primary", "primary")
                state.closeSidebarLeft()
                state.closeSidebarRight()
                state.fakeScreens = state.fakeScreens.slice(0, 1)
                state.openSidebarLeft()
                state.openSidebarRight()
                check("primary", "primary")
                state.pinnedSidebarLeftScreen = "primary"
                Config.options = { sidebar: { keepLeftSidebarPinned: true } }
                state.closeSidebarLeft()
                state.closeSidebarRight()
                break
            case 9:
                check("primary", "")
                console.log("PASS sidebar screens")
                Qt.quit()
            }
        }
    }
}
"""


class SidebarScreen(unittest.TestCase):
    def test_cursor_and_explicit_targets(self):
        with tempfile.TemporaryDirectory() as directory:
            work = Path(directory)
            # Keep the real open/close/toggle functions and processes. Avoid
            # registering global shortcuts or touching the user's desktop.
            (work / "SidebarTarget.qml").write_bytes((ROOT / "modules/common/SidebarTarget.qml").read_bytes())
            source = (ROOT / "GlobalStates.qml").read_text().split("    property real screenZoom:")[0]
            source = source.replace("import qs.modules.common", "import qs").replace("import qs.services", "")
            source = source.replace("Quickshell.screens", "root.fakeScreens")
            source = source.replace("Hyprland.focusedMonitor", '({name: "primary"})')
            (work / "GlobalStates.qml").write_text(source + """
    property var fakeScreens: [
        {name:"primary", x:0, y:0, width:1920, height:1080},
        {name:"portrait", x:-900, y:-250, width:900, height:1600}
    ]
}
""")
            for name, body in {
                "Config": "property var options: ({})",
                "Persistent": "property bool ready: false",
                "HyprlandData": 'property var monitors: [{name:"primary", focused:true}]',
                "Notifications": "function timeoutAll() {} function markAllRead() {}",
            }.items():
                (work / f"{name}.qml").write_text(
                    "pragma Singleton\nimport Quickshell\nSingleton { " + body + " }\n")
            (work / "shell.qml").write_text(SCENARIO)
            mock = work / "hyprctl"
            mock.write_text("""#!/bin/sh
sleep 0.02
case "$*" in
    *cursorpos*) echo '{"x":-1,"y":-250}' ;;
    *) exit 1 ;;
esac
""")
            mock.chmod(0o755)
            env = dict(os.environ, QT_QPA_PLATFORM="offscreen", QT_QUICK_BACKEND="software",
                       PATH=f"{work}:{os.environ['PATH']}", XDG_CONFIG_HOME=str(work / "config"),
                       XDG_CACHE_HOME=str(work / "cache"), XDG_STATE_HOME=str(work / "state"))
            env.pop("WAYLAND_DISPLAY", None)
            env.pop("HYPRLAND_INSTANCE_SIGNATURE", None)
            result = subprocess.run(["qs", "-p", directory, "--no-color"], env=env,
                                    stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=6)
            self.assertEqual(result.returncode, 0, result.stdout)
            self.assertIn("PASS sidebar screens", result.stdout, result.stdout)
            self.assertNotRegex(result.stdout, "FAIL|TypeError|ReferenceError|Binding loop")


if __name__ == "__main__":
    unittest.main()

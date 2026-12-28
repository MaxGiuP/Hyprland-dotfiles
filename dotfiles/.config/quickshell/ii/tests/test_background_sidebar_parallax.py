"""Verify per-monitor sidebar parallax scoping in Background.qml."""
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
BACKGROUND_QML = ROOT / "modules/ii/background/Background.qml"


def _extract_between(source: str, start: str, end: str) -> str:
    start_idx = source.index(start)
    end_idx = source.index(end, start_idx)
    return source[start_idx:end_idx]


class BackgroundSidebarParallaxTest(unittest.TestCase):
    def test_sidebar_parallax_is_scoped_per_monitor(self):
        source = BACKGROUND_QML.read_text()

        # Extract the real per-monitor sidebar open bindings from bgRoot.
        monitor_props = _extract_between(
            source,
            "        readonly property string screenName:",
            "        readonly property var monitorData:",
        )

        # Extract the real wallpaper valueX / valueY / effectiveValueX / effectiveValueY bindings.
        wallpaper_values = _extract_between(
            source,
            "                property real valueX: {",
            "                x: -(bgRoot.movableXSpace)",
        )

        # Sanity-check we didn't regress to global booleans inside valueX.
        self.assertIn("bgRoot.sidebarRightOpenOnMonitor", wallpaper_values)
        self.assertIn("bgRoot.sidebarLeftOpenOnMonitor", wallpaper_values)
        self.assertNotRegex(wallpaper_values, r"GlobalStates\.sidebar(Left|Right)Open")

        global_states_qml = """pragma Singleton
import QtQuick

QtObject {
    property bool sidebarLeftOpen: false
    property bool sidebarRightOpen: false
    property bool sidebarLeftDetached: false
    property string sidebarLeftScreen: ""
    property string pinnedSidebarLeftScreen: ""
    property string sidebarRightScreen: ""
}
"""

        config_qml = """pragma Singleton
import QtQuick

QtObject {
    property var options: ({
        background: {
            parallax: {
                enableWorkspace: true,
                enableSidebar: true
            }
        }
    })
}
"""

        tst_qml = f"""import QtQuick
import QtTest
import "."

TestCase {{
    id: testRoot
    name: "BackgroundSidebarParallax"

    component MockMonitor: Item {{
        id: bgRoot
        required property string mockName
        property var screenScope: QtObject {{
            property var modelData: ({{ name: bgRoot.mockName }})
        }}
        property var monitor: ({{ name: bgRoot.mockName, activeWorkspace: ({{ id: 5 }}) }})
        property bool verticalParallax: false
        property int lower: 0
        property int range: 10
{monitor_props}
        Item {{
            id: wallpaperItem
            property int lower: bgRoot.lower
            property int range: bgRoot.range
{wallpaper_values}
        }}
        property alias wp: wallpaperItem
    }}

    MockMonitor {{
        id: monitorDp1
        mockName: "DP-1"
    }}

    MockMonitor {{
        id: monitorHdmi
        mockName: "HDMI-A-2"
    }}

    function resetState() {{
        GlobalStates.sidebarLeftOpen = false;
        GlobalStates.sidebarRightOpen = false;
        GlobalStates.sidebarLeftDetached = false;
        GlobalStates.sidebarLeftScreen = "";
        GlobalStates.pinnedSidebarLeftScreen = "";
        GlobalStates.sidebarRightScreen = "";
        Config.options = {{
            background: ({{
                parallax: ({{
                    enableWorkspace: true,
                    enableSidebar: true
                }})
            }})
        }};
        monitorDp1.monitor = {{ name: "DP-1", activeWorkspace: {{ id: 5 }} }};
        monitorHdmi.monitor = {{ name: "HDMI-A-2", activeWorkspace: {{ id: 5 }} }};
    }}

    function test_left_sidebar_only_shifts_its_monitor() {{
        resetState();
        GlobalStates.sidebarLeftScreen = "DP-1";
        GlobalStates.sidebarLeftOpen = true;
        fuzzyCompare(monitorDp1.wp.valueX, 0.35, 1e-6);
        fuzzyCompare(monitorHdmi.wp.valueX, 0.50, 1e-6);
        verify(monitorDp1.sidebarLeftOpenOnMonitor);
        verify(!monitorHdmi.sidebarLeftOpenOnMonitor);
    }}

    function test_right_sidebar_only_shifts_its_monitor() {{
        resetState();
        GlobalStates.sidebarRightScreen = "HDMI-A-2";
        GlobalStates.sidebarRightOpen = true;
        fuzzyCompare(monitorDp1.wp.valueX, 0.50, 1e-6);
        fuzzyCompare(monitorHdmi.wp.valueX, 0.65, 1e-6);
        verify(!monitorDp1.sidebarRightOpenOnMonitor);
        verify(monitorHdmi.sidebarRightOpenOnMonitor);
    }}

    function test_simultaneous_sidebars_do_not_cancel_across_monitors() {{
        resetState();
        GlobalStates.sidebarLeftScreen = "DP-1";
        GlobalStates.sidebarLeftOpen = true;
        GlobalStates.sidebarRightScreen = "HDMI-A-2";
        GlobalStates.sidebarRightOpen = true;
        fuzzyCompare(monitorDp1.wp.valueX, 0.35, 1e-6);
        fuzzyCompare(monitorHdmi.wp.valueX, 0.65, 1e-6);

        // Both on the same monitor cancel each other on that monitor only.
        GlobalStates.sidebarRightScreen = "DP-1";
        fuzzyCompare(monitorDp1.wp.valueX, 0.50, 1e-6);
        fuzzyCompare(monitorHdmi.wp.valueX, 0.50, 1e-6);
    }}

    function test_pinned_left_sidebar_overrides_sidebar_left_screen() {{
        resetState();
        GlobalStates.sidebarLeftScreen = "DP-1";
        GlobalStates.pinnedSidebarLeftScreen = "HDMI-A-2";
        GlobalStates.sidebarLeftOpen = true;
        fuzzyCompare(monitorDp1.wp.valueX, 0.50, 1e-6);
        fuzzyCompare(monitorHdmi.wp.valueX, 0.35, 1e-6);
    }}

    function test_detached_left_sidebar_produces_no_parallax() {{
        resetState();
        GlobalStates.sidebarLeftScreen = "DP-1";
        GlobalStates.sidebarLeftOpen = true;
        GlobalStates.sidebarLeftDetached = true;
        fuzzyCompare(monitorDp1.wp.valueX, 0.50, 1e-6);
        fuzzyCompare(monitorHdmi.wp.valueX, 0.50, 1e-6);
    }}

    function test_enable_sidebar_false_preserves_workspace_parallax() {{
        resetState();
        Config.options = {{
            background: ({{
                parallax: ({{
                    enableWorkspace: true,
                    enableSidebar: false
                }})
            }})
        }};
        monitorDp1.monitor = {{ name: "DP-1", activeWorkspace: {{ id: 2 }} }};
        monitorHdmi.monitor = {{ name: "HDMI-A-2", activeWorkspace: {{ id: 8 }} }};
        GlobalStates.sidebarLeftScreen = "DP-1";
        GlobalStates.sidebarLeftOpen = true;
        GlobalStates.sidebarRightScreen = "HDMI-A-2";
        GlobalStates.sidebarRightOpen = true;
        fuzzyCompare(monitorDp1.wp.valueX, 0.20, 1e-6);
        fuzzyCompare(monitorHdmi.wp.valueX, 0.80, 1e-6);
    }}
}}
"""
        with tempfile.TemporaryDirectory() as tmp:
            work = Path(tmp)
            (work / "qmldir").write_text(
                "singleton GlobalStates 1.0 GlobalStates.qml\n"
                "singleton Config 1.0 Config.qml\n"
            )
            (work / "GlobalStates.qml").write_text(global_states_qml)
            (work / "Config.qml").write_text(config_qml)
            qml_path = work / "tst_background_sidebar_parallax.qml"
            qml_path.write_text(tst_qml)
            env = dict(
                os.environ,
                QT_QPA_PLATFORM="offscreen",
                QT_QUICK_BACKEND="software",
                XDG_CONFIG_HOME=tmp,
                XDG_CACHE_HOME=tmp,
            )
            run = subprocess.run(
                ["/usr/lib/qt6/bin/qmltestrunner", "-input", str(qml_path)],
                env=env,
                capture_output=True,
                text=True,
                timeout=15,
            )
            self.assertEqual(run.returncode, 0, run.stdout + run.stderr)


if __name__ == "__main__":
    unittest.main()

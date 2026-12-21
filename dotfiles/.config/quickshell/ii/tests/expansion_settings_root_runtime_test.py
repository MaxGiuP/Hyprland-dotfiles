"""Run unmodified settings.qml/catalog with inert UI/service/page boundaries.

The production ApplicationWindow, Repeater and Loaders are not extracted or
replaced. Private XDG roots and inert loaded pages prohibit host actions.
"""
from pathlib import Path
import json
import os
import re
import shutil
import subprocess
import tempfile
import time

import pytest

ROOT = Path(__file__).resolve().parents[1]

DRIVER = r'''
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
Singleton {
    id: config
    property bool ready: false
    property int readWriteDelay: 100
    property var options: ({windows: {showTitlebar: true, centerTitle: true}})
    property var host: null
    property var loaded: ({})
    property int phase: 0
    property int ticks: 0
    property var hiddenPolls: ({})
    property var checks: []
    property FileView report: FileView {path: Quickshell.env("SETTINGS_TEST_REPORT")}
    function check(value, label) {
        if (!value) throw Error(label)
        checks = checks.concat([label])
    }
    function remember(name, item) {loaded[name] = item}
    function activity(name, expected) {
        const p = loaded[name]
        check(p && p.pageActive === expected && p.panelActive === expected,
              name + " activity=" + expected + " phase=" + phase)
    }
    property Timer driver: Timer {
        interval: 120; running: true; repeat: true
        onTriggered: {
            try {
                if (++config.ticks > 60) throw Error("loader/driver timeout phase=" + config.phase)
                if (!config.host) return
                if (config.phase === 0) {
                    config.check(!config.ready, "Config.ready is delayed")
                    config.check(SettingsCatalog.pages[config.host.currentPage].id === "system-tools", "cold env page before ready")
                    config.check(config.host.requestedSubTab === 2 && config.host.requestedSectionId === "drives", "cold env pending subtab/section before ready")
                    config.check(Object.keys(config.loaded).length === 0, "real loaders wait for ready")
                    config.ready = true
                } else if (config.phase === 1) {
                    const p = config.loaded["system-tools"]
                    if (!p) return
                    config.check(p.settingsHost === config.host, "real loader prepares host")
                    config.check(p.tab === 2 && p.section === "drives" && p.calls === 1, "real loader consumes cold route once")
                    config.check(config.host.requestedSubTab === -1 && config.host.requestedSectionId === "", "pending cold route cleared")
                    config.activity("system-tools", true)
                    config.host.applyNavigationById("audio-scenes", 1, "scenes")
                } else if (config.phase === 2) {
                    const p = config.loaded["audio-scenes"]
                    if (!p) return
                    config.activity("system-tools", false)
                    config.activity("audio-scenes", true)
                    config.check(p.tab === 1 && p.section === "scenes", "new loader receives navigation")
                    config.host.applyNavigationById("system-tools", 0, "processes")
                } else if (config.phase === 3) {
                    config.activity("audio-scenes", false)
                    config.activity("system-tools", true)
                    const p = config.loaded["system-tools"]
                    config.check(p.tab === 0 && p.section === "processes" && p.calls === 2, "cached loader receives navigation")
                    config.host.visible = false
                    config.hiddenPolls = {system: config.loaded["system-tools"].polls, audio: config.loaded["audio-scenes"].polls}
                } else if (config.phase === 4) {
                    config.activity("system-tools", false)
                    config.activity("audio-scenes", false)
                    config.check(config.loaded["system-tools"].polls === config.hiddenPolls.system && config.loaded["audio-scenes"].polls === config.hiddenPolls.audio, "hide stops current and cached polling")
                    config.host.applyNavigationById("audio-scenes", 0, "hidden-target")
                } else if (config.phase === 5) {
                    config.activity("system-tools", false)
                    config.activity("audio-scenes", false)
                    config.check(config.loaded["system-tools"].polls === config.hiddenPolls.system && config.loaded["audio-scenes"].polls === config.hiddenPolls.audio, "hidden navigation keeps polling stopped")
                    config.check(config.loaded["audio-scenes"].section === "hidden-target", "hidden navigation still routes")
                    config.host.visible = true
                } else {
                    config.activity("system-tools", false)
                    config.activity("audio-scenes", true)
                    config.report.setText(JSON.stringify({ok: true, checks: config.checks}))
                    Qt.quit()
                }
                config.phase++
            } catch (e) {
                config.report.setText(JSON.stringify({ok: false, error: String(e), checks: config.checks}))
                console.error("SETTINGS_ROOT_FAIL " + e)
                Qt.quit()
            }
        }
    }
}
'''


def fixture(root):
    def put(name, text):
        target = root / name
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(text)

    shutil.copy2(ROOT / "settings.qml", root / "settings.qml")
    put("modules/common/SettingsCatalog.qml", (ROOT / "modules/common/SettingsCatalog.qml").read_text())
    put("modules/common/Config.qml", DRIVER)
    singleton = 'pragma Singleton\nimport QtQuick\nimport Quickshell\nSingleton {'
    put("services/Translation.qml", singleton + 'function tr(text) {return text}}')
    put("services/DesktopEffects.qml", singleton + 'function load() {}}')
    put("modules/common/MaterialThemeLoader.qml", singleton + 'function reapplyTheme() {}}')
    put("modules/common/Directories.qml", singleton + 'property string shellConfigPath: "fixture-only"}')
    put("modules/common/Appearance.qml", singleton + '''
      property bool reduceMotion: true
      property bool disableVariableFonts: true
      property var m3colors: ({darkmode:true,m3background:"#202020",m3surfaceContainerLow:"#252525",m3onSurface:"#eeeeee",m3onSurfaceVariant:"#cccccc",m3surfaceContainer:"#303030",m3surfaceContainerHighest:"#404040",m3primary:"#ebbac7",m3onPrimary:"#492532",m3outline:"#948f94"})
      property var colors: ({colOnLayer0:"white", colOnLayer1:"white", colSubtext:"grey", colSecondaryContainer:"#303030", colOnSecondaryContainer:"white", colOutlineVariant:"grey"})
      property var font: ({family:{title:"sans"},pixelSize:{title:18,large:18,smaller:12},variableAxes:{title:{}}})
      property var rounding: ({full:20,small:8,windowRounding:16})
      property var animationCurves: ({emphasizedDecel:[0,0,1,1,1,1],emphasizedAccel:[0,0,1,1,1,1]})
      property var animation: ({elementMoveFast:{numberAnimation:anim},elementMoveEnter:{type:Easing.Linear},elementMoveExit:{type:Easing.Linear}})
      property Component anim: NumberAnimation {duration:0}
    }''')
    widgets = {
        "StyledText": 'import QtQuick\nText {}',
        "MaterialSymbol": 'import QtQuick\nText {property real iconSize:20; property real fill:0}',
        "RippleButton": 'import QtQuick.Controls\nButton {property real buttonRadius:0}',
        "StyledFlickable": 'import QtQuick\nFlickable {}',
        "NavigationRail": 'import QtQuick.Layouts\nColumnLayout {property bool expanded:true}',
        "NavigationRailExpandButton": 'import QtQuick.Controls\nButton {}',
        "NavigationRailTabArray": 'import QtQuick.Layouts\nColumnLayout {property int currentIndex:0;property bool expanded:true}',
        "NavigationRailButton": 'import QtQuick.Controls\nButton {property bool toggled:false;property bool expanded:true;property bool showCollapsedText:false;property string buttonIcon;property string buttonText;property real baseSize;property real baseHighlightHeight}',
        "SettingsHeaderSearch": '''import QtQuick
import QtQuick.Window
import qs.modules.common
Item {property string query;property var pages;signal queryEdited(string value);signal resultSelected(var result);Component.onCompleted: Config.host = Window.window}''',
        "IconToolbarButton": 'import QtQuick.Controls\nButton {property var downAction;property var altAction}',
        "StyledToolTip": 'import QtQuick.Controls\nToolTip {}',
    }
    for name, code in widgets.items():
        put(f"modules/common/widgets/{name}.qml", code)
    for widget in ("AnimatedValue", "SettingsPageHeader", "SettingsNavigation", "SettingsPageLoader"):
        file = f"modules/common/widgets/{widget}.qml"
        put(file, (ROOT / file).read_text())
    catalog = (ROOT / "modules/common/SettingsCatalog.qml").read_text()
    for page_id, component in re.findall(r'id: "([^"]+)"[^\n]+component: "([^"]+)"', catalog):
        put(component, '''import QtQuick
import qs.modules.common
Item {
    property var settingsHost: null
    property bool pageActive: false
    property bool panelActive: false
    property int tab: -1
    property string section: ""
    property int calls: 0
    id: fixturePage
    property int polls: 0
    Timer {interval: 20; repeat: true; running: fixturePage.pageActive || fixturePage.panelActive; onTriggered: fixturePage.polls++}
    function applySubTab(t, s) {tab=t; section=s; calls++}
    Component.onCompleted: Config.remember("''' + page_id + '''", this)
}''')


@pytest.mark.parametrize("launch", ["direct", "cold-helper"])
def test_actual_settings_root_delayed_route_and_window_activity(launch):
    with tempfile.TemporaryDirectory(prefix="settings-root-runtime-") as temp:
        root = Path(temp)
        fixture(root)
        report = root / "report.json"
        report.write_text("{}")
        env = {**os.environ, "NO_COLOR": "1", "QT_QPA_PLATFORM": "offscreen", "QSG_RHI_BACKEND": "software",
               "XDG_CONFIG_HOME": str(root / "config"), "XDG_STATE_HOME": str(root / "state"),
               "XDG_CACHE_HOME": str(root / "cache"), "SETTINGS_TEST_REPORT": str(report),
               "II_SETTINGS_PAGE": "system-tools", "II_SETTINGS_SUBTAB": "2", "II_SETTINGS_SECTION": "drives"}
        env.pop("WAYLAND_DISPLAY", None)
        process = None
        output = ""
        try:
            if launch == "direct":
                process = subprocess.Popen(["qs", "-p", str(root / "settings.qml"), "--no-color"], env=env,
                                           stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
            else:
                # Let the real helper set env; prevent inherited values hiding a bug.
                for key in ("II_SETTINGS_PAGE", "II_SETTINGS_SUBTAB", "II_SETTINGS_SECTION"):
                    env.pop(key)
                result = subprocess.run(["bash", str(ROOT / "helpers/expansion_launcher_settings.sh"),
                                         str(root / "settings.qml"), "system-tools", "2", "drives"],
                                        env=env, capture_output=True, text=True, timeout=8)
                output = result.stdout + result.stderr
                assert result.returncode == 0, output
            deadline = time.monotonic() + 10
            while "ok" not in json.loads(report.read_text()) and time.monotonic() < deadline:
                if process is not None and process.poll() is not None:
                    break
                time.sleep(.05)
            if process is not None:
                output += process.communicate(timeout=3)[0]
            else:
                # Daemon logs are retained after Qt.quit; read the exact launched log.
                match = re.search(r'(?:Saving logs to|Logs will be saved to) "([^"]+)"', output)
                assert match, output
                log_path = Path(match.group(1))
                if log_path.is_dir():
                    log_path /= "log.qslog"
                log = subprocess.run(["qs", "log", str(log_path), "--no-color"], env=env,
                                     capture_output=True, text=True, timeout=3)
                output += log.stdout + log.stderr
                assert log.returncode == 0, output
            data = json.loads(report.read_text())
            assert "ok" in data, output
            assert data["ok"], (data, output)
            assert len(data["checks"]) == 23, data
            assert not any(error in output for error in
                           ("TypeError", "ReferenceError", "Binding loop", "Failed to load configuration", "Unable to assign")), output
        finally:
            if process is not None and process.poll() is None:
                process.terminate()
                process.wait(timeout=3)
            if launch == "cold-helper":
                subprocess.run(["qs", "kill", "-p", str(root / "settings.qml")], env=env,
                               capture_output=True, timeout=3)

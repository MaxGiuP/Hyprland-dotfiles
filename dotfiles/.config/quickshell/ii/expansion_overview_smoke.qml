//@ pragma Env II_SETTINGS_APP=1
import QtQuick
import QtQuick.Window
import Quickshell
import qs.services
import qs.modules.common
import "modules/ii/overview" as Overview
ShellRoot {
    Window {
        id: window
        visible: true
        width: 1500; height: 950
        title: "Desktop expansion overview fixture"
        Overview.OverviewWidget { id: overview; anchors.centerIn: parent; screen: Quickshell.screens.find(s => s.name === "HDMI-A-1") || Quickshell.screens[0] }
    }
    Timer {
        interval: 2000; running: true
        onTriggered: {
            if (overview.workspaceActionCount !== 20 || overview.monitorActionCount !== HyprlandData.monitors.length)
                console.error("EXPANSION_FAILED context menu", overview.workspaceActionCount, overview.monitorActionCount);
            else console.log("EXPANSION_MENU_PASS", overview.workspaceActionCount, overview.monitorActionCount);
            WindowActions.dryRun = true;
            if (!WindowActions.perform("fullscreen", "0x123")) console.error("EXPANSION_FAILED action");
            console.log("EXPANSION_ACTION", JSON.stringify(WindowActions.lastCommand));
            const settings = LauncherSearch.settingResults("rdmtn");
            console.log("EXPANSION_SETTINGS", settings.length, settings[0]?.name);
            overview.searchWindows("ff");
            console.log("EXPANSION_OVERVIEW", overview.windowQuery, overview.implicitWidth, overview.implicitHeight);
            overview.resetWindowSearch();
            overview.grabToImage(function(result) { result.saveToFile("/tmp/expansion-overview.png"); Qt.quit(); });
        }
    }
    Timer { interval: 15000; running: true; onTriggered: { console.error("EXPANSION_TIMEOUT"); Qt.quit(); } }
}

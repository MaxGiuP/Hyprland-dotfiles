import QtQuick
import QtQuick.Window
import Quickshell
import "modules/settings" as Settings

ShellRoot {
    Window {
        id: window
        visible: true
        width: 1000; height: 900
        Settings.SystemToolsConfig { id: page; anchors.fill: parent }
    }
    Timer {
        interval: 1000; running: true; repeat: true
        property int phase: 0
        onTriggered: {
            if (page.controller.busy) return
            if (!page.controller.available) { console.error("SYSTEM_TOOLS_SMOKE_FAILED", page.controller.error); Qt.quit(); return }
            console.log("SYSTEM_TOOLS_SMOKE", phase, page.controller.items.length)
            const tabName = ["processes", "vpn", "drives"][phase]
            stop()
            page.grabToImage(function(result) {
                if (!result.saveToFile("/tmp/expansion-system-tools-" + tabName + ".png"))
                    console.error("SYSTEM_TOOLS_SMOKE_FAILED", "Could not save screenshot")
                if (phase < 2) { phase++; page.applySubTab(phase); restart() }
                else Qt.quit()
            })
        }
    }
    Timer { interval: 15000; running: true; onTriggered: { console.error("SYSTEM_TOOLS_SMOKE_TIMEOUT"); Qt.quit() } }
}

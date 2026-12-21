import QtQuick
import Quickshell
import Quickshell.Io
ShellRoot {
    IpcHandler {
        target: "settingsApp"
        function navigate(pageId: string, subTab: int, sectionId: string): void {
            console.log("EXPANSION_ROUTE", JSON.stringify([pageId,subTab,sectionId]));
            exitTimer.start();
        }
    }
    Timer { id: exitTimer; interval: 100; onTriggered: Qt.quit() }
    Component.onCompleted: {
        const page = Quickshell.env("II_SETTINGS_PAGE");
        if (page) {
            console.log("EXPANSION_INITIAL_ROUTE", JSON.stringify([page,Number(Quickshell.env("II_SETTINGS_SUBTAB")),Quickshell.env("II_SETTINGS_SECTION")]));
            exitTimer.start();
        }
    }
    Timer { interval: 15000; running: true; onTriggered: Qt.quit() }
}

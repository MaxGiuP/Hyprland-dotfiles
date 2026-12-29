pragma Singleton
pragma ComponentBehavior: Bound

import qs.modules.common
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    readonly property bool standalone: Quickshell.env("II_SETTINGS_APP") === "1"
    property bool hostWindowVisible: Quickshell.env("II_SETTINGS_HIDDEN") !== "1"
    onHostWindowVisibleChanged: if (!root.hostWindowVisible) reconnect.stop()
    property bool gameModeActive: false
    property alias currentMode: snapshot.currentMode

    // Subscribe only in Settings. Shell and overlay users share this singleton.
    // Coalesce rapid clicks and always read back the actual shell state.
    readonly property var ipc: ["qs", "ipc", "-p", Quickshell.shellPath("shell.qml")]
    property string pendingMode: ""
    property bool refreshPending: false
    function sync() {
        if (!standalone) return
        if (request.running) {
            refreshPending = true
            return
        }
        refreshPending = false
        request.writing = !!pendingMode
        const args = request.writing ? ["call", "desktopMode", "apply", pendingMode]
                                    : ["prop", "get", "desktopMode", "state"]
        pendingMode = ""
        request.command = ["timeout", "2s"].concat(ipc, args)
        request.running = true
    }
    Process {
        id: watch
        running: root.standalone && root.hostWindowVisible
        command: root.ipc.concat(["listen", "desktopMode", "stateChanged"])
        onStarted: root.sync()
        stdout: SplitParser { onRead: root.sync() }
        onExited: if (root.standalone && root.hostWindowVisible) reconnect.restart()
    }
    Timer {
        id: reconnect
        interval: 3000
        onTriggered: if (root.standalone && root.hostWindowVisible) watch.running = true
    }
    Process {
        id: request
        property bool writing: false
        stdout: StdioCollector { id: reply }
        onExited: (code, status) => {
            if (writing || root.refreshPending || root.pendingMode) {
                Qt.callLater(root.sync)
                return
            }
            if (code !== 0) return
            try {
                const data = JSON.parse(reply.text)
                if (!root.modes.some(entry => entry.id === data.mode)) return
                root.currentMode = data.mode
                root.gameModeActive = data.gaming === true
            } catch (error) {
                console.warn("Invalid desktop mode reply", error)
            }
        }
    }

    function setGaming(enabled) {
        if (enabled) apply("gaming")
        else if (standalone) {
            pendingMode = "stopGaming"
            sync()
        } else if (SmartGameMode.active) SmartGameMode.toggle()
    }

    // Preserve the restore point across a live shell reload.
    PersistentProperties {
        id: snapshot
        reloadableId: "desktopModeSnapshot"
        property string currentMode: "balanced"
        property bool captured: false
        property bool previousBarAutoHide: false
        property bool previousDockEnabled: false
        property bool previousSilent: false
        property bool previousIdleInhibit: false
    }
    readonly property var modes: [
        { id: "balanced", name: Translation.tr("Balanced"), icon: "tune", detail: Translation.tr("Restore your normal desktop") },
        { id: "focus", name: Translation.tr("Focus"), icon: "center_focus_strong", detail: Translation.tr("Quiet alerts and hide chrome") },
        { id: "gaming", name: Translation.tr("Gaming"), icon: "sports_esports", detail: Translation.tr("Performance power and no interruptions") },
        { id: "tv", name: Translation.tr("TV"), icon: "tv", detail: Translation.tr("Keep awake for couch sessions") },
        { id: "presentation", name: Translation.tr("Presentation"), icon: "co_present", detail: Translation.tr("Stay awake and silence popups") }
    ]

    function captureCurrent() {
        if (snapshot.captured) return;
        snapshot.previousBarAutoHide = Config.options.bar.autoHide.enable;
        snapshot.previousDockEnabled = Config.options.dock.enable;
        snapshot.previousSilent = Notifications.silent;
        snapshot.previousIdleInhibit = Idle.inhibit;
        snapshot.captured = true;
    }

    function apply(mode) {
        if (!modes.some(entry => entry.id === mode)) return;
        if (standalone) {
            pendingMode = mode
            sync()
            return
        }
        captureCurrent();
        currentMode = mode;

        if (mode === "balanced") {
            Config.options.bar.autoHide.enable = snapshot.previousBarAutoHide;
            Config.options.dock.enable = snapshot.previousDockEnabled;
            Notifications.silent = snapshot.previousSilent;
            Idle.toggleInhibit(snapshot.previousIdleInhibit);
            snapshot.captured = false;
            return;
        }

        const quiet = mode === "focus" || mode === "gaming" || mode === "presentation";
        const distractionFree = mode === "focus" || mode === "gaming" || mode === "presentation";
        const stayAwake = mode === "gaming" || mode === "tv" || mode === "presentation";
        Notifications.silent = quiet;
        Config.options.bar.autoHide.enable = distractionFree;
        Config.options.dock.enable = distractionFree ? false : snapshot.previousDockEnabled;
        Idle.toggleInhibit(stayAwake || snapshot.previousIdleInhibit);
    }
}

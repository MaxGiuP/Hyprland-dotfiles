pragma Singleton
import qs.modules.common
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

Singleton {
    id: root

    // Only the main shell owns the inhibitor and persists its value. Settings
    // runs in a separate process, sometimes long after Persistent became ready.
    readonly property bool standalone: Quickshell.env("II_STANDALONE_APP") === "1"
        || Quickshell.env("II_SETTINGS_APP") === "1"
    property bool hostWindowVisible: Quickshell.env("II_SETTINGS_HIDDEN") !== "1"
    onHostWindowVisibleChanged: if (!root.hostWindowVisible) reconnect.stop()
    property bool inhibit: false
    property bool lockSleepInhibit: false

    function toggleLockSleepInhibit(active = null) {
        root.lockSleepInhibit = active === null ? !root.lockSleepInhibit : !!active;
    }

    function restore() {
        if (!root.standalone && Persistent.ready) {
            if (Persistent.isNewHyprlandInstance)
                Persistent.states.idle.inhibit = false;
            root.inhibit = Persistent.states.idle.inhibit;
        }
    }

    Component.onCompleted: {
        if (!root.standalone)
            root.restore();
    }

    Connections {
        target: root.standalone ? null : Persistent
        function onReadyChanged() { root.restore(); }
    }

    function toggleInhibit(active = null) {
        root.inhibit = active === null ? !root.inhibit : !!active;
        if (root.standalone) {
            root.nextWrite = root.inhibit;
            root.sync();
        } else {
            Persistent.states.idle.inhibit = root.inhibit;
        }
    }

    // Listen for changes from the sidebar and lock screen without polling.
    readonly property var ipc: ["qs", "ipc", "-p", Quickshell.shellPath("shell.qml")]
    Process {
        id: watch
        running: root.standalone && root.hostWindowVisible
        command: root.ipc.concat(["listen", "lock", "idleInhibitedChanged"])
        stdout: SplitParser { onRead: root.sync() }
        onStarted: root.sync()
        onExited: if (root.standalone && root.hostWindowVisible) reconnect.restart()
    }
    Timer {
        id: reconnect
        interval: 3000
        onTriggered: if (root.standalone && root.hostWindowVisible) watch.running = true
    }

    // Serialize clicks and re-read the authoritative state after a write. A
    // late reply must never overwrite a more recent click still in the queue.
    property var nextWrite: null
    property bool refreshPending: false
    function sync() {
        if (!root.standalone)
            return;
        if (request.running) {
            root.refreshPending = true;
            return;
        }
        root.refreshPending = false;
        request.writing = root.nextWrite !== null;
        const args = request.writing
            ? ["call", "lock", "setIdleInhibited", String(root.nextWrite)]
            : ["prop", "get", "lock", "idleInhibited"];
        root.nextWrite = null;
        request.command = ["timeout", "2s"].concat(root.ipc, args);
        request.running = true;
    }
    Process {
        id: request
        property bool writing: false
        stdout: StdioCollector { id: reply }
        onExited: (code, status) => {
            if (writing || root.refreshPending || root.nextWrite !== null)
                Qt.callLater(root.sync);
            else
                root.inhibit = code === 0 && reply.text.trim() === "true";
        }
    }

    IdleInhibitor {
        enabled: !root.standalone && root.inhibit
        window: PanelWindow {
            visible: !root.standalone && root.inhibit
            // Wayland needs a mapped, nonzero surface. Keep it out of the
            // work area calculation and never intercept pointer input.
            implicitWidth: 1
            implicitHeight: 1
            exclusiveZone: 0
            color: "transparent"
            anchors {
                right: true
                bottom: true
            }
            mask: Region { item: null }
        }
    }
}

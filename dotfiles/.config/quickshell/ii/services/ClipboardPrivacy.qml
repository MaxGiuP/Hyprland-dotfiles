pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common

Singleton {
    id: root
    readonly property var preferences: Config.options.desktopExpansion?.clipboard ?? ({})
    property var favourites: []
    property string lastError: ""
    readonly property bool busy: operation.running
    property var queue: []
    property var pending: ({})
    signal updated()
    function setPreference(key, value) {
        const top = Object.assign({}, Config.options.desktopExpansion ?? {});
        top.clipboard = Object.assign({}, top.clipboard ?? {});
        top.clipboard[key] = value;
        Config.options.desktopExpansion = top;
    }
    function request(data) { queue = queue.concat([data]); next(); }
    function next() {
        if (operation.running || !queue.length) return;
        pending = queue[0]; queue = queue.slice(1);
        operation.stdinEnabled = true;
        operation.running = true;
    }
    function refresh() { request({action: "list"}); }
    function pin(entry) { request({action: "pin", entry: entry}); }
    function unpin(key) { request({action: "unpin", key: key}); }
    function copyPin(key) { request({action: "copyPin", key: key}); }
    function deleteEntry(entry) { request({action: "delete", entry: entry}); }
    function wipeUnpinned() { request({action: "wipeUnpinned"}); }
    function retain() { request({action: "retain", policy: preferences}); }
    Process {
        id: operation
        command: ["python3", Quickshell.shellPath("scripts/desktop_expansion/clipboard_control.py")]
        onStarted: { operation.write(JSON.stringify(root.pending)); operation.stdinEnabled = false; }
        stdout: StdioCollector { id: result }
        onExited: (code, status) => {
            try {
                const response = JSON.parse(result.text);
                if (response.ok && code === 0) {
                    root.favourites = response.data.favourites ?? root.favourites;
                    root.lastError = ""; root.updated();
                } else root.lastError = response.error ?? "Clipboard operation failed";
            } catch(e) { root.lastError = "Clipboard backend unavailable; install cliphist, wl-clipboard and Python 3"; }
            Qt.callLater(() => root.next());
        }
    }
}

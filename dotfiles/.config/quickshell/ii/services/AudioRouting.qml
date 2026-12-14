pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root
    property var sinks: []
    property var streams: []
    property string lastError: ""
    // Process.running may not become true until the event loop starts it.
    property bool active: false
    readonly property bool busy: active || operation.running
    property var restoredStreams: []
    property var queue: []
    property var pending: ({})

    function request(data) {
        queue = queue.concat([data]); next();
    }
    function next() {
        if (busy || !queue.length) return;
        pending = queue[0]; queue = queue.slice(1);
        active = true;
        operation.command = ["python3", Quickshell.shellPath("scripts/desktop_expansion/audio_control.py"), JSON.stringify(pending)];
        operation.running = true;
    }
    function refresh() {
        if (!queue.some(item => item.action === "probe")) request({action: "probe"});
    }
    function streamFor(node) {
        const serial = node?.properties?.["object.serial"];
        return streams.find(stream => stream.properties["object.serial"] != null
            && (serial != null ? String(stream.properties["object.serial"]) === String(serial)
                               : Number(stream.properties["object.id"]) === node?.id)) ?? null;
    }
    function route(stream, sink) {
        request({action: "route", index: stream.index, serial: stream.properties["object.serial"], sink: sink});
    }
    function stableMatch(stream) {
        const props = stream.properties ?? {};
        if (props["application.id"]) return {"application.id": props["application.id"]};
        if (props["application.process.binary"]) return {"application.process.binary": props["application.process.binary"]};
        return null;
    }
    Process {
        id: operation
        stdout: StdioCollector { id: result }
        onExited: (code, status) => {
            const finished = root.pending;
            let success = false;
            try {
                const response = JSON.parse(result.text);
                success = response.ok === true && code === 0;
                if (success) {
                    if (finished.action === "restore") root.restoredStreams = response.data.seen;
                    root.sinks = response.data.sinks ?? root.sinks;
                    root.streams = response.data.streams ?? root.streams;
                    if (finished.action !== "probe") root.lastError = "";
                } else {
                    root.lastError = response.error ?? "Audio operation failed";
                    if (finished.action === "route") root.refresh();
                }
            } catch (e) { root.lastError = "Audio backend unavailable; install pactl (libpulse) and Python 3"; }
            root.active = false;
            Qt.callLater(() => root.next());
        }
    }
}

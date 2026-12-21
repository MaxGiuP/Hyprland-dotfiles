pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root
    property var sinks: []
    property var streams: []
    property var cards: []
    property var effects: ({available: false, presets: []})
    property string defaultSink: ""
    property string lastError: ""
    // Process.running may not become true until the event loop starts it.
    property bool active: false
    readonly property bool busy: active || operation.running
    property var restoredStreams: []
    property var queue: []
    property var pending: ({})
    signal completed(string action, bool success, string requestId)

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
    function refresh() { if (!busy && !queue.length) request({action: "probe"}); }
    function route(index, sink) { request({action: "route", index: index, sink: sink}); }
    function volume(index, value) { request({action: "volume", index: index, volume: value}); }
    function profile(card, profile) { request({action: "profile", card: card, profile: profile}); }
    function preset(name) { request({action: "effects", preset: name}); }
    function applyScene(scene, requestId = "") {
        // Legacy patterns resolve against a demand probe, never the settings cache.
        request(scene.output ? {action: "scene", scene: scene, requestId: requestId}
                             : {action: "probe", legacyScene: scene, requestId: requestId});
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
                    root.cards = response.data.cards ?? root.cards;
                    root.effects = response.data.effects ?? root.effects;
                    root.defaultSink = response.data.defaultSink ?? root.defaultSink;
                    root.lastError = "";
                } else root.lastError = response.error ?? "Audio operation failed";
            } catch (e) { root.lastError = "Audio backend unavailable; install pactl (libpulse) and Python 3"; }
            if (finished.legacyScene) {
                const legacy = finished.legacyScene;
                const device = success ? root.sinks.find(d => legacy.pattern.test(`${d?.name ?? ""} ${d?.description ?? ""}`)) : null;
                if (device) {
                    // Keep this scene's probe and mutation ahead of later requests.
                    root.queue = [{action: "scene", scene: {output: device.name, routes: []}, requestId: finished.requestId ?? ""}].concat(root.queue);
                } else {
                    if (success) root.lastError = `No ${legacy.name} output is currently available`;
                    root.completed("scene", false, finished.requestId ?? "");
                }
            } else root.completed(finished.action ?? "", success, finished.requestId ?? "");
            root.active = false;
            Qt.callLater(() => root.next());
        }
    }
}

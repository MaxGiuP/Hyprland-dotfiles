pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common

Singleton {
    id: root
    readonly property var preferences: Config.options.desktopExpansion?.fileSearch ?? ({})
    readonly property bool enabled: preferences.enabled === true
    property var results: []
    property string lastError: ""
    property string status: enabled ? "Rebuild required" : "Disabled"
    property int indexedCount: 0
    readonly property bool busy: operation.running
    property var pending: null
    property var queued: null
    property int generation: 0
    property int activeGeneration: 0
    property bool interrupted: false
    signal searchFinished()
    signal operationFinished(string action, bool success)

    function setPreference(key, value) {
        const top = Object.assign({}, Config.options.desktopExpansion ?? {});
        top.fileSearch = Object.assign({}, top.fileSearch ?? {});
        top.fileSearch[key] = value;
        Config.options.desktopExpansion = top;
    }
    function saveScope(roots, exclusions, maxFiles, maxBytes) {
        const top = Object.assign({}, Config.options.desktopExpansion ?? {});
        top.fileSearch = Object.assign({}, top.fileSearch ?? {}, {roots: roots, exclusions: exclusions, maxFiles: maxFiles, maxBytes: maxBytes});
        Config.options.desktopExpansion = top;
    }
    onPreferencesChanged: {
        generation++;
        cancel();
        results = [];
        indexedCount = 0;
        status = enabled ? "Scope changed: rebuild required" : "Disabled";
        lastError = "";
    }
    function request(action, text = "") {
        if (!enabled) { results = []; status = "Disabled"; if (action === "query") searchFinished(); return; }
        const item = {action: action, text: text, generation: generation};
        if (busy) { if (action === "query") queued = item; return; }
        start(item);
    }
    function start(item) {
        if (!enabled || item.generation !== generation) return;
        pending = item;
        activeGeneration = generation;
        interrupted = false;
        lastError = "";
        operation.command = ["python3", Quickshell.shellPath("scripts/desktop_expansion/file_index.py"), item.action, JSON.stringify(preferences), item.text];
        status = item.action === "rebuild" ? "Building selected directories…" : status;
        operation.running = true;
        deadline.restart();
    }
    function query(text) {
        if (!text.trim().length) { queued = null; generation++; results = []; searchFinished(); return; }
        request("query", text);
    }
    function rebuild() { request("rebuild"); }
    function refreshStatus() { request("status"); }
    function clearIndex() { request("clear"); }
    function cancel() {
        queued = null;
        deadline.stop();
        interrupted = true;
        generation++;
        if (operation.running) operation.running = false;
        status = enabled ? "Cancelled; previous index preserved" : "Disabled";
    }
    Timer {
        id: deadline
        interval: Math.max(1, Math.min(120, root.preferences.timeoutSeconds ?? 20)) * 1000
        onTriggered: { root.cancel(); root.lastError = "Index operation timed out; choose a smaller scope"; }
    }
    Process {
        id: operation
        stdout: StdioCollector { id: responseText }
        onExited: (code, exitStatus) => {
            deadline.stop();
            const action = root.pending?.action ?? "";
            let success = false;
            if (!root.interrupted && root.enabled && root.activeGeneration === root.generation) {
                try {
                    const response = JSON.parse(responseText.text);
                    success = code === 0 && response.ok === true;
                    root.lastError = success ? "" : (response.error ?? "Index operation failed");
                    if (action === "query" || (action === "clear" && success)) root.results = success ? (response.results ?? []) : [];
                    if (response.status) root.status = response.status;
                    if (response.count !== undefined) root.indexedCount = response.count;
                } catch (e) { root.lastError = "File index unavailable; Python 3 with SQLite FTS5 is required"; if (action === "query") root.results = []; }
            }
            if (action === "query") root.searchFinished();
            root.operationFinished(action, success);
            Qt.callLater(() => {
                const next = root.queued;
                root.queued = null;
                if (next) root.start(next);
            });
        }
    }
}

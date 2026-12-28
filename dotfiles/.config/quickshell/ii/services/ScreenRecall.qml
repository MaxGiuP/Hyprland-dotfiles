pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.modules.common
import qs.services

Singleton {
    id: root

    readonly property string scriptPath: Qt.resolvedUrl("../scripts/desktop_expansion/screen_recall.py").toString().replace(/^file:\/\//, "")
    readonly property var prefs: Config.options?.desktopExpansion?.screenRecall ?? ({})
    readonly property bool autoCaptureEnabled: prefs.autoCapture === true

    property var results: []
    property int entryCount: 0
    property int dbBytes: 0
    property double lastCapturedAt: 0
    property var langs: []
    property bool busy: false
    property string lastError: ""
    property string lastQuery: ""
    property int lastDays: 0

    function cloneObj(value) {
        return value && typeof value === "object" && !Array.isArray(value)
            ? JSON.parse(JSON.stringify(value)) : ({});
    }

    function setAutoCapture(on) {
        const expansion = cloneObj(Config.options.desktopExpansion);
        const recall = cloneObj(expansion.screenRecall);
        recall.autoCapture = !!on;
        expansion.screenRecall = recall;
        Config.options.desktopExpansion = expansion;
    }

    function load() {
        // Zero idle overhead: do not poll or capture on startup unless opted in.
    }

    function refreshStatus() {
        if (statusProc.running) return;
        statusProc.command = ["python3", scriptPath, JSON.stringify({ action: "status" })];
        statusProc.running = true;
    }

    function search(queryText, daysFilter) {
        lastQuery = String(queryText ?? "");
        lastDays = Number(daysFilter ?? 0);
        busy = true;
        lastError = "";
        queryProc.command = ["python3", scriptPath, JSON.stringify({
            action: lastQuery.trim().length > 0 ? "query" : "recent",
            query: lastQuery,
            days: lastDays,
            limit: 25
        })];
        queryProc.running = true;
    }

    function captureWindow() {
        if (captureProc.running) return;
        busy = true;
        lastError = "";
        captureProc.command = ["python3", scriptPath, JSON.stringify({ action: "capture", mode: "active-window" })];
        captureProc.running = true;
    }

    function deleteEntry(id) {
        actionProc.command = ["python3", scriptPath, JSON.stringify({ action: "delete", id: id })];
        actionProc.running = true;
    }

    function clearAll() {
        actionProc.command = ["python3", scriptPath, JSON.stringify({ action: "clear" })];
        actionProc.running = true;
    }

    Timer {
        interval: 60000
        repeat: true
        running: root.autoCaptureEnabled && !GlobalStates.screenLocked && !SmartGameMode.active
        onTriggered: root.captureWindow()
    }

    Process {
        id: statusProc
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const payload = JSON.parse(text);
                    if (payload.ok && payload.data) {
                        root.entryCount = Number(payload.data.count ?? 0);
                        root.dbBytes = Number(payload.data.dbBytes ?? 0);
                        root.lastCapturedAt = Number(payload.data.lastCapturedAt ?? 0);
                        root.langs = payload.data.langs ?? [];
                    }
                } catch (_) {}
            }
        }
    }

    Process {
        id: queryProc
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const payload = JSON.parse(text);
                    if (payload.ok && payload.data) {
                        root.results = payload.data.results ?? [];
                    } else if (payload.error) {
                        root.lastError = payload.error;
                    }
                } catch (e) {
                    root.lastError = "Unable to search Screen Recall";
                }
            }
        }
        onExited: root.busy = false
    }

    Process {
        id: captureProc
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const payload = JSON.parse(text);
                    if (!payload.ok && payload.error) {
                        root.lastError = payload.error;
                    }
                } catch (_) {}
            }
        }
        onExited: {
            root.busy = false;
            root.refreshStatus();
            root.search(root.lastQuery, root.lastDays);
        }
    }

    Process {
        id: actionProc
        onExited: {
            root.refreshStatus();
            root.search(root.lastQuery, root.lastDays);
        }
    }

    IpcHandler {
        target: "screenRecall"
        function status(): string {
            return JSON.stringify({
                count: root.entryCount,
                dbBytes: root.dbBytes,
                autoCapture: root.autoCaptureEnabled,
                lastCapturedAt: root.lastCapturedAt
            });
        }
        function captureWindow(): void { root.captureWindow(); }
        function open(): void {
            Quickshell.execDetached(["qs", "-c", "ii", "ipc", "call", "sidebarLeft", "openTool", "recall"]);
        }
    }
}

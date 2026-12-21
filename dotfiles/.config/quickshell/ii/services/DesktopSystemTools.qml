import QtQuick
import Quickshell.Io

// One instance per settings page; no background singleton polling.
QtObject {
    id: root
    property bool transportEnabled: true
    property bool demanded: false
    property int tab: 0
    property string query: ""
    property string sort: "cpu"
    property bool busy: false
    property bool refreshQueued: false
    property bool available: false
    property string error: ""
    property string message: ""
    property var items: []
    property var pending: null
    property var activeRequest: ({})
    signal requested(var request)
    readonly property string backendPath: decodeURIComponent(Qt.resolvedUrl("../scripts/desktop_expansion/system_tools.py").toString().replace(/^file:\/\//, ""))
    onDemandedChanged: { if (demanded) refresh(); else { pending = null; refreshQueued = false } }
    onTabChanged: { items = []; available = false; pending = null; refresh() }
    onQueryChanged: debounce.restart()
    onSortChanged: refresh()

    function send(request, preserveFeedback = false) {
        if (busy) return false
        busy = true
        if (!preserveFeedback) { error = ""; message = "" }
        activeRequest = request
        requested(request)
        if (transportEnabled) transport.exec(["python3", backendPath, JSON.stringify(request)])
        return true
    }
    function refresh(preserveFeedback = false) {
        if (!demanded) return
        if (busy) { refreshQueued = true; return }
        send(tab === 0 ? {op: "processes", query: query, sort: sort} : {op: tab === 1 ? "vpn" : "drives"}, preserveFeedback)
    }
    function acceptResponse(text) {
        busy = false
        const queued = refreshQueued
        refreshQueued = false
        const isRead = ["processes", "vpn", "drives"].includes(activeRequest.op)
        let response
        try {
            response = JSON.parse(text)
            if (!response || typeof response.ok !== "boolean" || (response.ok && (!response.data || typeof response.data !== "object" || (isRead && !Array.isArray(response.data.items)))))
                throw new Error("Invalid backend schema")
        } catch (e) { response = {ok: false, error: "Backend unavailable or invalid response"} }
        if (!response.ok) {
            available = false
            items = []
            error = response.error || "Operation failed"
            if (isRead && queued) Qt.callLater(refresh)
            else if (!isRead)
                Qt.callLater(function() { root.refresh(true) })
            return
        }
        if (activeRequest.op === "processes" || activeRequest.op === "vpn" || activeRequest.op === "drives") {
            const expected = tab === 0 ? "processes" : tab === 1 ? "vpn" : "drives"
            if (activeRequest.op === expected) {
                items = response.data.items || []
                available = response.data.available === true
            }
            if (queued || activeRequest.op !== expected) Qt.callLater(refresh)
        } else {
            message = response.data.message || "Command completed; refreshing state"
            Qt.callLater(function() { root.refresh(true) })
        }
    }
    function askTerminate(row, force) {
        if (!demanded || !available || !row || row.protected || busy) return
        pending = {op: "terminate", identity: JSON.parse(JSON.stringify(row)), force: force === true, confirmed: true}
    }
    function askDrive(row, action) {
        if (!demanded || !available || !row || !row.safe || busy) return
        pending = {op: "drive-action", identity: JSON.parse(JSON.stringify(row)), action: action, confirmed: true}
    }
    function confirmPending() {
        if (!pending || !demanded || !available || busy) return
        const request = pending
        pending = null
        send(request)
    }
    function cancelPending() { pending = null }
    function vpnAction(row) {
        if (!demanded || !available || busy || !row) return
        pending = {op: "vpn-action", uuid: row.uuid, name: row.name, action: row.active ? "disconnect" : "connect", confirmed: true}
    }
    function importVpn(kind, path) { if (demanded && available) send({op: "vpn-import", kind: kind, path: path}) }

    property Timer debounce: Timer { interval: 300; onTriggered: root.refresh() }
    property Timer poll: Timer { interval: 4000; repeat: true; running: root.demanded && root.tab === 0; onTriggered: root.refresh() }
    property Process transport: Process {
        stdout: StdioCollector { onStreamFinished: root.acceptResponse(text) }
    }
}

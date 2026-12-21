import QtQuick
import Quickshell
import Quickshell.Io
QtObject {
    id: root
    property bool active: false
    property var sessions: []
    property var providers: []
    property string error: ""
    readonly property string helper: Qt.resolvedUrl("../scripts/desktop_expansion/agent-desk/agent-desk").toString().replace(/^file:\/\//, "")
    function refresh() { if (active && !scan.running) scan.running = true; }
    function launch(provider, resume) { if (launchProcess.running) return; launchProcess.command = [helper, "launch", provider, resume ? "resume" : "new"]; launchProcess.running = true; }
    onActiveChanged: { if (active) refresh(); else { scan.running = false; sessions = []; } }
    property Timer poll: Timer { interval: 5000; running: root.active; repeat: true; onTriggered: root.refresh() }
    property Process scan: Process {
        command: [root.helper, "scan"]
        stdout: StdioCollector { id: output }
        onExited: (code, status) => {
            if (!root.active) return;
            try { if (code !== 0) throw new Error(); const data = JSON.parse(output.text); root.sessions = data.sessions; root.providers = data.providers; root.error = ""; }
            catch(e) { root.sessions = []; root.error = "Agent discovery unavailable. Build and install the Agent Desk helper."; }
        }
    }
    property Process launchProcess: Process {
        stderr: StdioCollector { id: launchError }
        onExited: (code, status) => { if (code !== 0) root.error = "Agent launch failed. Check provider and terminal installation."; }
    }
}

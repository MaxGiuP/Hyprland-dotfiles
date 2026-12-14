pragma Singleton
import QtQuick
import "../scripts/desktop_expansion/jev/text.js" as JevText
import Quickshell
import Quickshell.Io
import qs.modules.common

Singleton {
    id: root
    readonly property bool enabled: Config.options?.desktopExpansion?.jev?.enabled ?? true
    property bool configured: false
    property bool busy: false
    property bool cancelled: false
    property var result: ({})
    property string error: ""
    property string submittedText: ""
    readonly property string helper: Qt.resolvedUrl("../scripts/desktop_expansion/jev/run.sh").toString().replace(/^file:\/\//, "")
    function probe() { if (!statusProcess.running) statusProcess.running = true; }
    function setEnabled(value) {
        const expansion = Config.options.desktopExpansion ?? {};
        Config.options.desktopExpansion = Object.assign({}, expansion, {jev: Object.assign({}, expansion.jev ?? {}, {enabled: value})});
    }
    function check(text) {
        if (!enabled || !configured || busy || !text.trim() || JevText.characterCount(text) > 2000) return false;
        result = ({}); error = ""; submittedText = text;
        cancelled = false; busy = true;
        requestProcess.stdinEnabled = true;
        requestProcess.running = true;
        return true;
    }
    onEnabledChanged: {
        if (!enabled) {
            cancelled = true;
            result = ({}); error = "";
            requestProcess.running = false;
        }
    }
    Process {
        id: statusProcess
        command: ["sh", root.helper, "--status"]
        stdout: StdioCollector { id: statusOutput }
        onExited: (code, status) => {
            try { root.configured = code === 0 && JSON.parse(statusOutput.text).configured === true; }
            catch(e) { root.configured = false; }
        }
    }
    Process {
        id: requestProcess
        command: ["sh", root.helper]
        onStarted: {
            if (root.cancelled) { requestProcess.stdinEnabled = false; requestProcess.running = false; return; }
            requestProcess.write(JSON.stringify({text: root.submittedText}));
            requestProcess.stdinEnabled = false;
        }
        stdout: StdioCollector { id: output }
        onExited: (code, status) => {
            if (!root.cancelled && root.enabled) {
                try {
                    const data = JSON.parse(output.text);
                    if (code === 0 && data.ok) root.result = data;
                    else root.error = data.error ?? "Jev request failed.";
                } catch(e) { root.error = "Could not read the Jev response."; }
            }
            // Keep the explicit latch until Process.running settles after onExited.
            Qt.callLater(() => { root.busy = false; });
        }
    }
}

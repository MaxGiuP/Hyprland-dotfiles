pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import qs
import qs.modules.common
import qs.services

Singleton {
    id: root
    readonly property bool enabled: Config.ready && Config.options.peripherals.keyboard.typingSuggestions
    readonly property bool automatic: Config.options.peripherals.keyboard.autoCorrect
    readonly property var top: ToplevelManager.activeToplevel
    readonly property bool blocked: !enabled || GlobalStates.screenLocked || GlobalStates.overlayOpen
        || GlobalStates.overviewOpen || GlobalStates.sessionOpen || GlobalStates.regionSelectorOpen
        || GlobalStates.sidebarRightOpen || top?.fullscreen === true
        || HyprlandData.monitorShouldSuppressShell(Hyprland.focusedMonitor?.name ?? Quickshell.screens[0]?.name ?? "")
    property var field: null
    // Restrict external connections to the active window's exact process.
    // The adapter checks the actual text field again before reading or editing.
    readonly property string destination: {
        if (blocked) return "";
        if (field?.eligible) return "shell:0";
        if (GlobalStates.sidebarLeftOpen || !top) return "";
        const id = String(top.appId ?? "").toLowerCase();
        if (!/^(org\.xfce\.mousepad|mousepad|gedit|org\.gnome\.gedit)$/.test(id))
            return "";
        // Unknown extensions and application dialogs are intentionally excluded.
        if (!/^(?:\*?\s*)(?:[^/]+\.txt|(?:untitled document|untitled|documento \d+ senza nome|unsaved document|ungespeichertes dokument|unbenannt|senza titolo|documento non salvato)(?:\s+\d+)?)(?:\s+[-–—(]|$)/i.test(top.title ?? ""))
            return "";
        const win = HyprlandData.clientForToplevel(top);
        if (!win?.pid || win.fullscreen >= 2) return "";
        return "gtk:" + win.pid;
    }

    property var suggestions: []
    property bool undoAvailable: false
    property int scope: 0
    property int revision: 0
    property int serial: 0
    property bool ready: false

    function attach(target) { field = target; }
    function detach(target) { if (field === target) field = null; }
    function hide() {
        suggestions = [];
        undoAvailable = false;
        idle.stop();
    }
    function send(payload) {
        if (!ready) return;
        payload.scope = scope;
        payload.serial = serial;
        worker.write(JSON.stringify(payload) + "\n");
    }
    function sync() {
        scope++;
        revision = 0;
        hide();
        if (destination) {
            retire.stop();
            if (!worker.running) {
                worker.stdinEnabled = true;
                worker.running = true;
            }
        } else if (worker.running) {
            retire.restart();
        }
        const parts = destination.split(":");
        send({op:"focus", kind:parts[0], pid:Number(parts[1] ?? 0), automatic:automatic});
    }
    onFieldChanged: Qt.callLater(root.sync)
    onDestinationChanged: Qt.callLater(root.sync)
    onAutomaticChanged: Qt.callLater(root.sync)

    function input(target, pos, size, before, after) {
        if (target !== field || destination !== "shell:0") return;
        revision++;
        send({op:"input", revision:revision, pos:pos, size:size, before:before, after:after});
    }
    function invalidate(target) {
        if (target === field) dismiss();
    }
    function dismiss() {
        revision++;
        hide();
        send({op:"clear"});
    }
    function choose(index) {
        if (destination && index >= 0 && index < suggestions.length)
            send({op:"choose", index:index});
    }
    function undo() {
        if (destination && undoAvailable) send({op:"undo"});
    }

    function response(line) {
        let result;
        try { result = JSON.parse(line); } catch (_) { hide(); return; }
        if (result.scope !== scope || !destination || (field && result.revision !== revision)) return;
        if (result.edit) {
            if (!field || !field.replace(result)) dismiss();
            return;
        }
        serial = result.serial;
        suggestions = result.suggestions;
        undoAvailable = result.undo;
        if (suggestions.length || undoAvailable) idle.restart();
        else idle.stop();
    }

    Timer { id: idle; interval: 6000; onTriggered: root.dismiss() }
    Timer {
        id: retire
        interval: 10000
        onTriggered: if (!root.destination) worker.running = false
    }

    Process {
        id: worker
        command: ["python3", "-B", Quickshell.shellPath("scripts/typing/assistant.py")]
        onStarted: { root.ready = true; root.sync(); }
        onExited: { root.ready = false; root.hide(); }
        stdout: SplitParser { onRead: data => root.response(data) }
    }
}

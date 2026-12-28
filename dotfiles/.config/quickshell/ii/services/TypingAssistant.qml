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
import "../scripts/typing/scope.js" as TypingScope

Singleton {
    id: root
    readonly property bool enabled: Config.ready && Config.options.peripherals.keyboard.typingSuggestions
    readonly property bool automatic: Config.options.peripherals.keyboard.autoCorrect
    readonly property var top: ToplevelManager.activeToplevel
    readonly property bool blocked: !enabled || GlobalStates.screenLocked
        || (GlobalStates.overlayOpen && !(root.field?.eligible ?? false))
        || GlobalStates.overviewOpen || GlobalStates.sessionOpen || GlobalStates.regionSelectorOpen
        || GlobalStates.sidebarRightOpen || top?.fullscreen === true
        || HyprlandData.monitorShouldSuppressShell(Hyprland.focusedMonitor?.name ?? Quickshell.screens[0]?.name ?? "")
    property var field: null
    // Never send window titles or app text to the helper for classification.
    // Require a native window and a second, field-level check at the seat.
    readonly property string destination: {
        if (blocked) return "";
        if (field?.eligible) return "shell:0";
        const leftFlyoutBlocking = GlobalStates.sidebarLeftOpen
            && !GlobalStates.sidebarLeftDetached
            && !((GlobalStates.pinnedSidebarLeftScreen ?? "").length > 0);
        if (leftFlyoutBlocking || GlobalStates.searchOpen || !top) return "";
        const id = top.appId;
        const win = HyprlandData.clientForToplevel(top);
        if (!id || !win?.pid || win.fullscreen >= 2 || win.xwayland) return "";
        const title = String(top.title ?? "");
        const mode = TypingScope.classify(id, title);
        return mode ? mode + ":" + win.pid : "";
    }

    property var suggestions: []
    property bool autofill: false
    property bool undoAvailable: false
    property int scope: 0
    property int revision: 0
    property int serial: 0
    property bool ready: false
    property bool nativeReady: false

    IpcHandler {
        target: "typing"
        function status(): string {
            if (!root.enabled) return "off";
            if (!root.ready) return "starting";
            return root.nativeReady ? "wayland" : "shell-only";
        }
        function toggle(): string {
            Config.options.peripherals.keyboard.typingSuggestions = !Config.options.peripherals.keyboard.typingSuggestions;
            return Config.options.peripherals.keyboard.typingSuggestions ? "on" : "off";
        }
        function setEnabled(value: bool): string {
            Config.options.peripherals.keyboard.typingSuggestions = value;
            return value ? "on" : "off";
        }
    }

    function attach(target) { field = target; }
    function detach(target) { if (field === target) field = null; }
    function hide() {
        suggestions = [];
        autofill = false;
        undoAvailable = false;
        idle.stop();
    }
    function send(payload) {
        if (!ready) return;
        payload.scope = scope;
        payload.serial = serial;
        worker.write(JSON.stringify(payload) + "\n");
    }
    function changeFocus() {
        scope++;
        revision = 0;
        hide();
        Qt.callLater(root.sync);
    }
    function sync() {
        // Register before an app focuses its first text control. A late
        // connection can miss the compositor's initial activation event.
        if (enabled) {
            if (!worker.running) {
                worker.stdinEnabled = true;
                worker.running = true;
            }
        } else if (worker.running) {
            worker.running = false;
        }
        const parts = destination.split(":");
        send({op:"focus", kind:parts[0], pid:Number(parts[1] ?? 0), automatic:automatic});
    }
    Component.onCompleted: root.changeFocus()
    onEnabledChanged: root.changeFocus()
    onTopChanged: root.changeFocus()
    onFieldChanged: root.changeFocus()
    onDestinationChanged: root.changeFocus()
    onAutomaticChanged: root.changeFocus()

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
        if (result.scope !== scope) return;
        if (result.native !== undefined) nativeReady = result.native;
        if (!destination || (field && result.revision !== revision)) return;
        if (result.edit) {
            if (!field || !field.replace(result)) dismiss();
            return;
        }
        serial = result.serial;
        suggestions = result.suggestions;
        autofill = Boolean(result.autofill);
        undoAvailable = result.undo;
        if (suggestions.length || undoAvailable) idle.restart();
        else idle.stop();
    }

    Timer { id: idle; interval: 6000; onTriggered: root.dismiss() }
    Process {
        id: worker
        command: ["python3", "-B", Quickshell.shellPath("scripts/typing/assistant.py")]
        onStarted: { root.ready = true; root.sync(); }
        onExited: { root.ready = false; root.nativeReady = false; root.hide(); }
        stdout: SplitParser { onRead: data => root.response(data) }
    }
}

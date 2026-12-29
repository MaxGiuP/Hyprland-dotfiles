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
    readonly property var top: {
        const activeToplevel = ToplevelManager.activeToplevel;
        const trackedAddr = HyprlandData.normalizeActiveWindowAddress(HyprlandData.lastActiveWindowAddress);
        if (trackedAddr) {
            const activeAddr = HyprlandData.normalizeActiveWindowAddress(activeToplevel?.HyprlandToplevel?.address);
            if (activeAddr === trackedAddr)
                return activeToplevel;
            const matched = ToplevelManager.toplevels.values.find(
                candidate => HyprlandData.normalizeActiveWindowAddress(candidate?.HyprlandToplevel?.address) === trackedAddr
            );
            if (matched)
                return matched;
        }
        return activeToplevel;
    }
    readonly property var activeClient: {
        const fromTop = top ? HyprlandData.clientForToplevel(top) : null;
        if (fromTop)
            return fromTop;
        const trackedAddr = HyprlandData.normalizeActiveWindowAddress(HyprlandData.lastActiveWindowAddress);
        return trackedAddr ? (HyprlandData.windowByAddress[`0x${trackedAddr}`] ?? null) : null;
    }
    readonly property string activeScreen: {
        if (field?.eligible) {
            const editorScreen = field.screenName ?? field.editor?.QsWindow?.window?.screen?.name ?? "";
            if (editorScreen)
                return editorScreen;
            if (GlobalStates.overlayOpen && GlobalStates.overlayScreen)
                return GlobalStates.overlayScreen;
            if (GlobalStates.sidebarLeftOpen && GlobalStates.sidebarLeftScreen)
                return GlobalStates.sidebarLeftScreen;
            if (GlobalStates.pinnedSidebarLeftScreen)
                return GlobalStates.pinnedSidebarLeftScreen;
        }
        const clientScreen = HyprlandData.monitorNameForId(activeClient?.monitor);
        if (clientScreen)
            return clientScreen;
        const toplevelScreen = top?.screens?.[0]?.name ?? "";
        if (toplevelScreen)
            return toplevelScreen;
        return HyprlandData.focusedMonitorName;
    }
    readonly property bool rightSidebarBlocking: GlobalStates.sidebarRightOpen
        && (!GlobalStates.sidebarRightScreen || GlobalStates.sidebarRightScreen === root.activeScreen)
    readonly property bool blocked: !enabled || GlobalStates.screenLocked
        || (GlobalStates.overlayOpen && !(root.field?.eligible ?? false)
            && (!GlobalStates.overlayScreen || GlobalStates.overlayScreen === root.activeScreen))
        || GlobalStates.overviewOpen || GlobalStates.sessionOpen || GlobalStates.regionSelectorOpen
        || (rightSidebarBlocking && !(root.field?.eligible ?? false))
        || (!(root.field?.eligible ?? false) && (top?.fullscreen === true || (activeClient?.fullscreen ?? 0) >= 2))
        || (root.activeScreen.length > 0 && HyprlandData.monitorShouldSuppressShell(root.activeScreen))
    property var field: null
    // Never send window titles or app text to the helper for classification.
    // Require a native window and a second, field-level check at the seat.
    readonly property string destination: {
        if (blocked) return "";
        if (field?.eligible) return "shell:0";
        const leftFlyoutBlocking = GlobalStates.sidebarLeftOpen
            && !GlobalStates.sidebarLeftDetached
            && !((GlobalStates.pinnedSidebarLeftScreen ?? "").length > 0)
            && (!GlobalStates.sidebarLeftScreen || GlobalStates.sidebarLeftScreen === root.activeScreen);
        if (leftFlyoutBlocking || GlobalStates.searchOpen || (!top && !activeClient)) return "";
        const id = top?.appId || activeClient?.class || "";
        const win = activeClient;
        if (!id || !win?.pid || win.fullscreen >= 2 || win.xwayland) return "";
        const title = String(top?.title ?? win?.title ?? "");
        const mode = TypingScope.classify(id, title);
        return mode ? mode + ":" + win.pid : "";
    }
    readonly property string activeClientAddress: HyprlandData.normalizeActiveWindowAddress(
        activeClient?.address ?? top?.HyprlandToplevel?.address ?? HyprlandData.lastActiveWindowAddress
    )
    readonly property string focusTargetKey: {
        if (!destination)
            return "";
        if (field?.eligible)
            return "shell:0";
        return `${destination}@${activeClientAddress}`;
    }

    property var suggestions: []
    property bool autofill: false
    property bool undoAvailable: false
    property int scope: 0
    property int revision: 0
    property int serial: 0
    property bool ready: false
    property bool nativeReady: false
    readonly property int baseBottomMargin: ((Config.options?.dock?.enable ?? false) && (Config.options?.dock?.pinnedOnStartup ?? false))
        ? ((Config.options?.dock?.height ?? 64) + 20)
        : ((Config.options?.bar?.bottom ?? false) ? ((Appearance.sizes?.barHeight ?? 40) + 14) : 16)
    readonly property int stripReservedHeight: Math.max(44, (Appearance.font?.pixelSize?.normal ?? 16) + 26)
    property var workerWaylandCaret: null
    property var workerWindowCaret: null

    function resolveMonitorCaretRect(screenObj) {
        const targetScreen = screenObj?.name || root.activeScreen;
        const mon = HyprlandData.monitors.find(m => m.name === targetScreen) ?? null;
        const screenW = Number(screenObj?.width ?? mon?.width ?? 0);
        const screenH = Number(screenObj?.height ?? mon?.height ?? 0);
        const screenX = Number(screenObj?.x ?? mon?.x ?? 0);
        const screenY = Number(screenObj?.y ?? mon?.y ?? 0);

        if (root.field?.eligible) {
            const cr = root.field.caretRect;
            if (cr && cr.height > 0 && screenW > 0 && screenH > 0) {
                const winH = Number(root.field.windowHeight || screenH);
                let offsetX = 0;
                let offsetY = 0;
                if (GlobalStates.sidebarLeftDetached && Array.isArray(root.activeClient?.at)) {
                    offsetX = Number(root.activeClient.at[0] ?? 0) - screenX;
                    offsetY = Number(root.activeClient.at[1] ?? 0) - screenY;
                } else {
                    offsetY = (winH > 0 && winH < screenH && !(Config.options?.bar?.bottom ?? false))
                        ? Math.max(0, screenH - winH)
                        : 0;
                }
                const ch = Math.max(16, cr.height);
                return {
                    valid: true,
                    x: Math.max(0, Math.min(screenW - 1, offsetX + cr.x)),
                    y: Math.max(0, Math.min(screenH - ch, offsetY + cr.y)),
                    width: Math.max(1, cr.width),
                    height: ch
                };
            }
        }

        if (Array.isArray(root.workerWindowCaret) && root.workerWindowCaret.length === 4
                && Array.isArray(root.activeClient?.at) && screenW > 0 && screenH > 0) {
            const localX = (Number(root.activeClient.at[0] ?? 0) - screenX) + Number(root.workerWindowCaret[0]);
            const localY = (Number(root.activeClient.at[1] ?? 0) - screenY) + Number(root.workerWindowCaret[1]);
            const cw = Math.max(1, Math.min(400, Number(root.workerWindowCaret[2]) || 2));
            const ch = Math.max(14, Math.min(120, Number(root.workerWindowCaret[3]) || 22));
            if (localX >= -64 && localX <= screenW + 64 && localY >= -64 && localY <= screenH + 64) {
                return {
                    valid: true,
                    x: Math.max(0, Math.min(screenW - 1, localX)),
                    y: Math.max(0, Math.min(screenH - ch, localY)),
                    width: cw,
                    height: ch
                };
            }
        }

        if (Array.isArray(root.workerWaylandCaret) && root.workerWaylandCaret.length === 4
                && screenW > 0 && screenH > 0) {
            const distRight = Number(root.workerWaylandCaret[0]);
            const distBottom = Number(root.workerWaylandCaret[1]);
            const cw = Math.max(1, Math.min(200, Number(root.workerWaylandCaret[2]) || 2));
            const ch = Math.max(14, Math.min(120, Number(root.workerWaylandCaret[3]) || 22));
            const localX = Math.max(0, Math.min(screenW - cw, screenW - distRight));
            const caretBottom = Math.max(ch, Math.min(screenH, screenH - distBottom));
            const localY = Math.max(0, caretBottom - ch);
            return {
                valid: true,
                x: localX,
                y: localY,
                width: cw,
                height: ch
            };
        }

        return { valid: false, x: 0, y: 0, width: 0, height: 0 };
    }

    function popupPlacement(screenObj, stripWidth, stripHeight, preferAbove) {
        const targetScreen = screenObj?.name || root.activeScreen;
        const mon = HyprlandData.monitors.find(m => m.name === targetScreen) ?? null;
        const screenW = Number(screenObj?.width ?? mon?.width ?? 0);
        const screenH = Number(screenObj?.height ?? mon?.height ?? 0);
        const sw = Math.max(140, Math.min(440, Number(stripWidth) || 220));
        const sh = Math.max(36, Number(stripHeight) || root.stripReservedHeight);
        const minTop = !(Config.options?.bar?.bottom ?? false) ? (Math.max(Appearance.sizes?.barHeight ?? 40, 48) + 16) : 12;
        const maxBottom = Math.max(minTop + sh, screenH - root.baseBottomMargin);
        const maxTop = Math.max(minTop, maxBottom - sh);
        const minLeft = 12;
        const maxLeft = Math.max(minLeft, screenW - sw - 12);
        const caret = root.resolveMonitorCaretRect(screenObj);

        if (!caret.valid || screenW <= 0 || screenH <= 0) {
            const screenX = Number(screenObj?.x ?? mon?.x ?? 0);
            const winCenter = (Array.isArray(root.activeClient?.at) && Array.isArray(root.activeClient?.size))
                ? ((Number(root.activeClient.at[0] ?? 0) - screenX) + Number(root.activeClient.size[0] ?? 0) / 2)
                : (screenW / 2);
            return {
                left: Math.round(Math.max(minLeft, Math.min(maxLeft, winCenter - sw / 2))),
                top: Math.round(minTop + 6),
                above: false,
                nearCaret: false,
                caretTop: 0,
                caretBottom: 0
            };
        }

        const belowGapY = 26;
        const aboveGapY = 38;
        const caretTop = caret.y;
        const caretBottom = caret.y + caret.height;
        const belowTop = caretBottom + belowGapY;
        const aboveTop = caretTop - sh - aboveGapY;
        const bottomComfort = preferAbove ? 44 : 24;
        const fitsBelow = (belowTop >= minTop) && (belowTop + sh + bottomComfort <= maxBottom);
        const fitsAbove = (aboveTop >= minTop) && (aboveTop + sh <= maxBottom);

        let top;
        let above;
        if (fitsBelow) {
            top = belowTop;
            above = false;
        } else if (fitsAbove) {
            top = aboveTop;
            above = true;
        } else if ((caretTop - minTop) >= (maxBottom - caretBottom)) {
            top = Math.max(4, Math.min(maxTop, aboveTop));
            above = true;
        } else {
            top = Math.max(minTop, Math.min(Math.max(minTop, screenH - sh - 4), belowTop));
            above = false;
        }

        // Hard non-overlap invariant around the active caret line.
        if (top < caretBottom + 20 && (top + sh) > caretTop - 22) {
            if (caretTop - sh - 24 >= 4) {
                top = caretTop - sh - 24;
                above = true;
            } else {
                top = Math.min(Math.max(4, screenH - sh - 4), caretBottom + 22);
                above = false;
            }
        }

        const rawLeft = caret.x - Math.round(sw * 0.28);
        const left = Math.round(Math.max(minLeft, Math.min(maxLeft, rawLeft)));
        return {
            left: left,
            top: Math.round(top),
            above: above,
            nearCaret: true,
            caretTop: caretTop,
            caretBottom: caretBottom
        };
    }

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
        function debugState(): string {
            const scr = Quickshell.screens.find(s => s.name === root.activeScreen) ?? null;
            const placement = root.popupPlacement(scr, 220, root.stripReservedHeight, false);
            return JSON.stringify({
                status: status(),
                activeScreen: root.activeScreen,
                destination: root.destination,
                focusTargetKey: root.focusTargetKey,
                scope: root.scope,
                blocked: root.blocked,
                nearCaret: placement.nearCaret,
                hasWaylandCaret: Array.isArray(root.workerWaylandCaret),
                hasWindowCaret: Array.isArray(root.workerWindowCaret),
                popupLeft: placement.left,
                popupTop: placement.top,
                popupAbove: placement.above
            });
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
        workerWaylandCaret = null;
        workerWindowCaret = null;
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
        send({
            op: "focus",
            kind: parts[0],
            pid: Number(parts[1] ?? 0),
            target: root.focusTargetKey,
            automatic: automatic
        });
    }
    Component.onCompleted: root.changeFocus()
    onEnabledChanged: root.changeFocus()
    onFocusTargetKeyChanged: root.changeFocus()
    onFieldChanged: if (root.focusTargetKey === "shell:0") root.changeFocus()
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
        if (result.waylandCaret !== undefined) workerWaylandCaret = result.waylandCaret;
        if (result.windowCaret !== undefined) workerWindowCaret = result.windowCaret;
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
        command: [
            "sh", "-c",
            "if [ -x \"$HOME/.local/bin/ii-fast\" ]; then exec \"$HOME/.local/bin/ii-fast\" typing-assistant; fi; exec python3 -B \"$1\"",
            "sh", Quickshell.shellPath("scripts/typing/assistant.py")
        ]
        onStarted: { root.ready = true; root.sync(); }
        onExited: {
            root.ready = false;
            root.nativeReady = false;
            root.workerWaylandCaret = null;
            root.workerWindowCaret = null;
            root.hide();
        }
        stdout: SplitParser { onRead: data => root.response(data) }
    }
}

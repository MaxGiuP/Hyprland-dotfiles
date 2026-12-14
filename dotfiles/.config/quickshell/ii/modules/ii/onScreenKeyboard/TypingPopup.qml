pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs
import qs.services

Scope {
    id: root
    readonly property string focusedScreen: Hyprland.focusedMonitor?.name ?? Quickshell.screens[0]?.name ?? ""
    readonly property bool allowed: TypingAssistant.enabled && !GlobalStates.oskOpen
        && !GlobalStates.screenLocked && !GlobalStates.overlayOpen && !GlobalStates.overviewOpen
        && !GlobalStates.sessionOpen && !GlobalStates.regionSelectorOpen

    Variants {
        model: TypingAssistant.enabled ? Quickshell.screens : []

        PanelWindow {
            id: panel
            required property var modelData
            readonly property string output: modelData?.name ?? ""
            readonly property bool shown: root.allowed && root.focusedScreen === output
                && (TypingAssistant.suggestions.length > 0 || TypingAssistant.undoAvailable)
                && !HyprlandData.monitorShouldSuppressShell(output)
                && !HyprlandData.monitorShowsTvModeWorkspace(output)

            // Unmapping a layer between words can refocus the window under
            // the pointer. Idle strips have no input region and sit below apps.
            visible: true
            screen: modelData
            anchors.bottom: true
            margins.bottom: 18
            implicitWidth: Math.min(440, Math.max(1, (screen?.width ?? 0) - 24))
            implicitHeight: strip.implicitHeight
            color: "transparent"
            exclusiveZone: 0
            WlrLayershell.namespace: "quickshell:typing"
            WlrLayershell.layer: shown ? WlrLayer.Overlay : WlrLayer.Bottom
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            mask: Region { item: panel.shown ? strip : null }

            Component.onCompleted: GlobalFocusGrab.addPersistent(panel)
            Component.onDestruction: GlobalFocusGrab.removePersistent(panel)

            TypingStrip {
                id: strip
                floating: true
                available: panel.shown
                visible: panel.shown
                anchors.centerIn: parent
                width: Math.min(parent.width, 64 + Math.max(count, 1) * 124 + (count && canUndo ? 38 : 0))
            }
        }
    }
}

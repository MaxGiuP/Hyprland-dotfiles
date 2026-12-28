pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs
import qs.services
import qs.modules.common

Scope {
    id: root
    readonly property string focusedScreen: Hyprland.focusedMonitor?.name ?? Quickshell.screens[0]?.name ?? ""
    readonly property bool allowed: TypingAssistant.enabled && !GlobalStates.oskOpen
        && !GlobalStates.screenLocked && (!GlobalStates.overlayOpen || (TypingAssistant.field?.eligible ?? false))
        && !GlobalStates.overviewOpen && !GlobalStates.sessionOpen && !GlobalStates.regionSelectorOpen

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
            margins.bottom: (Config.options?.dock?.enable ?? false)
                ? 88
                : ((Config.options?.bar?.bottom ?? false) ? (Appearance.sizes.barHeight + 14) : 18)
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
                visible: panel.shown || stripFade.running
                opacity: panel.shown ? 1 : 0
                anchors.centerIn: parent
                width: Math.min(parent.width, 64 + Math.max(count, 1) * 124 + (count && canUndo ? 38 : 0))
                transform: Translate {
                    y: panel.shown ? 0 : 6
                    Behavior on y {
                        NumberAnimation {
                            duration: Appearance.reduceMotion ? 0 : 110
                            easing.type: Easing.OutCubic
                        }
                    }
                }
                Behavior on opacity {
                    NumberAnimation {
                        id: stripFade
                        duration: Appearance.reduceMotion ? 0 : 110
                        easing.type: Easing.OutCubic
                    }
                }
            }
        }
    }
}

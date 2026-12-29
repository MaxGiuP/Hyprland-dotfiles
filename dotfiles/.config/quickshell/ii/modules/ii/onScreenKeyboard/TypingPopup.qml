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
    readonly property string focusedScreen: TypingAssistant.activeScreen || HyprlandData.focusedMonitorName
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

            readonly property int targetCount: Math.min(3, TypingAssistant.suggestions.length)
            readonly property bool targetCanUndo: TypingAssistant.undoAvailable
            readonly property real stripTargetWidth: Math.min(
                panel.implicitWidth,
                panel.targetCount === 0
                    ? (strip.implicitHeight * 2 + 14)
                    : (64 + panel.targetCount * 124 + (panel.targetCanUndo ? 38 : 0))
            )
            readonly property real maxPanelLeft: Math.max(0, (panel.screen?.width ?? 0) - panel.implicitWidth)
            property bool hadNearCaret: false
            property bool preferAbove: false
            property bool animateMove: false
            property int trackedScope: -1
            property real pillLeft: 12
            property real pillTop: 12
            readonly property real clampedPanelLeft: Math.max(0, Math.min(panel.maxPanelLeft, panel.pillLeft))
            readonly property var currentCaret: TypingAssistant.resolveMonitorCaretRect(panel.screen)

            function syncPlacement(snap) {
                const p = TypingAssistant.popupPlacement(
                    panel.screen, panel.stripTargetWidth, strip.implicitHeight, panel.preferAbove
                );
                if (!p)
                    return;
                if (snap || !panel.shown || panel.trackedScope !== TypingAssistant.scope || p.nearCaret !== panel.hadNearCaret) {
                    panel.animateMove = false;
                    panel.hadNearCaret = p.nearCaret;
                    panel.preferAbove = p.above;
                    panel.pillLeft = p.left;
                    panel.pillTop = p.top;
                    panel.trackedScope = TypingAssistant.scope;
                    if (panel.shown)
                        Qt.callLater(() => { panel.animateMove = panel.shown; });
                    return;
                }
                const sh = Math.max(36, strip.implicitHeight);
                const overlapsCaret = p.nearCaret
                    && (panel.pillTop < p.caretBottom + 20)
                    && (panel.pillTop + sh > p.caretTop - 20);
                const lineMoved = overlapsCaret
                    || (p.above !== panel.preferAbove)
                    || (Math.abs(p.top - panel.pillTop) >= 14);
                if (lineMoved) {
                    panel.preferAbove = p.above;
                    panel.pillTop = p.top;
                }
                if (Math.abs(p.left - panel.pillLeft) >= (lineMoved ? 20 : 56)) {
                    panel.pillLeft = p.left;
                }
            }

            onCurrentCaretChanged: panel.syncPlacement(false)
            onStripTargetWidthChanged: panel.syncPlacement(false)
            Connections {
                target: TypingAssistant
                function onBaseBottomMarginChanged() { panel.syncPlacement(false); }
            }
            onShownChanged: {
                if (panel.shown)
                    panel.syncPlacement(true);
                else
                    panel.animateMove = false;
            }

            Behavior on pillLeft {
                enabled: panel.animateMove && !Appearance.reduceMotion
                NumberAnimation {
                    duration: 115
                    easing.type: Easing.OutCubic
                }
            }
            Behavior on pillTop {
                enabled: panel.animateMove && !Appearance.reduceMotion
                NumberAnimation {
                    duration: 115
                    easing.type: Easing.OutCubic
                }
            }

            // Unmapping a layer between words can refocus the window under
            // the pointer. Idle strips have no input region and sit below apps.
            visible: true
            screen: modelData
            anchors.top: true
            anchors.left: true
            margins.top: Math.round(Math.max(0, panel.pillTop))
            margins.left: Math.round(panel.clampedPanelLeft)
            implicitWidth: Math.min(440, Math.max(1, (screen?.width ?? 0) - 24))
            implicitHeight: strip.implicitHeight
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            exclusiveZone: 0
            WlrLayershell.namespace: "quickshell:typing"
            WlrLayershell.layer: shown ? WlrLayer.Overlay : WlrLayer.Bottom
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            mask: Region { item: panel.shown ? strip : null }

            Component.onCompleted: {
                panel.syncPlacement(true);
                GlobalFocusGrab.addPersistent(panel);
            }
            Component.onDestruction: GlobalFocusGrab.removePersistent(panel)

            TypingStrip {
                id: strip
                floating: true
                available: panel.shown
                visible: panel.shown || stripFade.running
                opacity: panel.shown ? 1 : 0
                anchors.verticalCenter: parent.verticalCenter
                x: Math.round(Math.max(0, Math.min(panel.implicitWidth - width, panel.pillLeft - panel.clampedPanelLeft)))
                width: panel.stripTargetWidth
                transform: Translate {
                    y: panel.shown ? 0 : (panel.preferAbove ? 6 : -6)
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

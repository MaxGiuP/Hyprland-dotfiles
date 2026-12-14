pragma ComponentBehavior: Bound
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland

Scope {
    id: root
    required property Component contentComponent

    // Only a real agent request can open a dialog. Never attach password
    // controls or credentials to the desktop notification service.
    readonly property bool pending: PolkitService.active && !!PolkitService.flow
        && !PolkitService.flow.isCompleted && !PolkitService.flow.isCancelled && !GlobalStates.screenLocked
    property string preferredOutput: ""
    property string activeOutput: ""
    readonly property var dialogScreen: pending && activeOutput
        ? Quickshell.screens.find(s => s.name === activeOutput) ?? null : null
    readonly property var cueScreen: {
        if (!pending || dialogScreen) return null;
        const screens = Quickshell.screens;
        const preferred = screens.find(s => s.name === preferredOutput) ?? screens[0];
        return safeOutput(preferred) ? preferred : screens.find(s => safeOutput(s)) ?? preferred ?? null;
    }
    readonly property bool clickable: safeOutput(cueScreen)

    function safeOutput(screen) {
        return !!screen && !HyprlandData.monitorShouldSuppressShell(screen.name)
            && !HyprlandData.monitorShowsTvModeWorkspace(screen.name);
    }

    function reset() {
        activeOutput = "";
        preferredOutput = pending ? Hyprland.focusedMonitor?.name ?? "" : "";
    }

    function activate() {
        if (!pending || !cueScreen) return false;
        activeOutput = cueScreen.name;
        return true;
    }

    onPendingChanged: reset()
    onDialogScreenChanged: if (!dialogScreen) activeOutput = ""
    Connections {
        target: PolkitService
        function onFlowChanged() { root.reset(); }
    }

    IpcHandler {
        target: "polkit"
        function activate(): bool { return root.activate(); }
    }

    Loader {
        id: cueLoader
        active: !!root.cueScreen
        sourceComponent: PanelWindow {
            screen: root.cueScreen
            anchors.top: true
            margins.top: 12
            implicitWidth: Math.min(screen?.width ?? 380, 380)
            implicitHeight: 52
            color: "transparent"
            exclusionMode: ExclusionMode.Normal
            WlrLayershell.namespace: "quickshell:polkit"
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            WlrLayershell.layer: card.visible ? WlrLayer.Overlay : WlrLayer.Bottom
            mask: Region { item: root.clickable ? card : null }

            // Leave a full-screen app in control even if every display is busy.
            // Retain the empty surface after fading to avoid a pointer refocus.
            Timer {
                id: hint
                interval: 5000
                running: !root.clickable
            }
            Rectangle {
                id: card
                anchors.fill: parent
                radius: height / 2
                color: Appearance.m3colors.m3surfaceContainerHigh
                border.color: Appearance.colors.colOutlineVariant
                opacity: root.clickable || hint.running ? 1 : 0
                visible: opacity > 0
                Behavior on opacity {
                    NumberAnimation { duration: Appearance.reduceMotion ? 0 : 140 }
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.margins: 4
                    spacing: 0
                    RippleButton {
                        objectName: "polkitOpen"
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        buttonRadius: height / 2
                        buttonText: Translation.tr("Authentication")
                        pointingHandCursor: root.clickable
                        onClicked: if (root.clickable) root.activate()
                        contentItem: RowLayout {
                            spacing: 10
                            MaterialSymbol {
                                Layout.leftMargin: 12
                                iconSize: 22
                                text: "verified_user"
                                color: Appearance.colors.colPrimary
                            }
                            StyledText {
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                                text: Translation.tr("Authentication")
                                color: Appearance.colors.colOnSurface
                            }
                            StyledText {
                                Layout.rightMargin: 12
                                text: "Super + Ctrl + P"
                                color: Appearance.colors.colSecondary
                                font.pixelSize: Appearance.font.pixelSize.smaller
                            }
                        }
                    }
                    RippleButton {
                        visible: root.clickable
                        Layout.preferredWidth: 44
                        Layout.fillHeight: true
                        buttonRadius: height / 2
                        buttonText: Translation.tr("Cancel")
                        onClicked: PolkitService.cancel()
                        contentItem: MaterialSymbol {
                            horizontalAlignment: Text.AlignHCenter
                            iconSize: 20
                            text: "close"
                        }
                    }
                }
            }
        }
    }

    Loader {
        id: dialogLoader
        active: !!root.dialogScreen
        sourceComponent: PanelWindow {
            screen: root.dialogScreen
            anchors { top: true; left: true; right: true; bottom: true }
            color: "transparent"
            WlrLayershell.namespace: "quickshell:polkit"
            WlrLayershell.keyboardFocus: root.dialogScreen ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
            WlrLayershell.layer: WlrLayer.Overlay
            exclusionMode: ExclusionMode.Ignore
            Loader {
                anchors.fill: parent
                sourceComponent: root.contentComponent
            }
        }
    }
}

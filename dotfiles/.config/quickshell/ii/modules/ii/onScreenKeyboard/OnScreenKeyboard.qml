import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell.Io
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland

Scope { // Scope
    id: root
    property bool pinned: Config.options?.osk.pinnedOnStartup ?? false
    property bool hydrateContent: false

    Connections {
        target: GlobalStates
        function onOskOpenChanged() {
            if (GlobalStates.oskOpen && !GlobalStates.screenLocked) {
                if (Appearance.reduceMotion) {
                    oskHydrateTimer.stop();
                    root.hydrateContent = true;
                } else {
                    oskHydrateTimer.restart();
                }
            } else {
                oskHydrateTimer.stop();
            }
        }
    }

    Timer {
        id: oskHydrateTimer
        interval: 115
        repeat: false
        onTriggered: {
            if (GlobalStates.oskOpen && !GlobalStates.screenLocked)
                root.hydrateContent = true;
        }
    }

    PanelTransition {
        id: reveal
        open: GlobalStates.oskOpen && !GlobalStates.screenLocked
        enterDuration: 190
        exitDuration: 135
        onMappedChanged: {
            if (!mapped && (!GlobalStates.oskOpen || GlobalStates.screenLocked))
                root.hydrateContent = false;
        }
    }

    TypingPopup {}

    component OskControlButton: GroupButton { // Pin button
        baseWidth: 40
        baseHeight: 40
        clickedWidth: baseWidth
        clickedHeight: baseHeight + 10
        buttonRadius: Appearance.rounding.normal
    }

    Loader {
        id: oskLoader
        active: reveal.mapped
        onActiveChanged: {
            if (!oskLoader.active) {
                Ydotool.releaseAllKeys();
            }
        }
        
        sourceComponent: PanelWindow { // Window
            id: oskRoot
            visible: reveal.mapped
            screen: Quickshell.screens.find(s => s.name === (TypingAssistant.activeScreen || HyprlandData.focusedMonitorName)) ?? Quickshell.screens[0] ?? null

            anchors {
                bottom: true
                left: true
                right: true
            }

            function hide() {
                GlobalStates.oskOpen = false
            }
            exclusiveZone: root.pinned ? implicitHeight - Appearance.sizes.hyprlandGapsOut : 0
            implicitWidth: oskBackground.width + Appearance.sizes.elevationMargin * 2
            implicitHeight: oskBackground.height + Appearance.sizes.elevationMargin * 2
            WlrLayershell.namespace: "quickshell:osk"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            color: "transparent"

            mask: Region {
                item: reveal.open ? oskBackground : null
            }

            // Make it usable with other panels
            Component.onCompleted: {
                GlobalFocusGrab.addPersistent(oskRoot);
            }
            Component.onDestruction: {
                GlobalFocusGrab.removePersistent(oskRoot);
            }

            PanelTransition {
                id: oskContentFade
                open: oskContentLoader.status === Loader.Ready && reveal.mapped
                enterDuration: 130
                exitDuration: 0
            }

            // Background
            StyledRectangularShadow {
                target: oskBackground
                opacity: reveal.progress
            }
            Rectangle {
                id: oskBackground
                anchors.centerIn: parent
                opacity: reveal.progress
                transform: Translate { y: (1 - reveal.progress) * 24 }
                color: Appearance.colors.colLayer0
                radius: Appearance.rounding.windowRounding
                property real padding: 10
                implicitWidth: oskContentLoader.status === Loader.Ready && oskContentLoader.item
                    ? (oskContentLoader.item.implicitWidth + padding * 2)
                    : 920
                implicitHeight: oskContentLoader.status === Loader.Ready && oskContentLoader.item
                    ? (oskContentLoader.item.implicitHeight + padding * 2)
                    : 250
                clip: true

                Keys.onPressed: (event) => { // Esc to close
                    if (event.key === Qt.Key_Escape) {
                        oskRoot.hide()
                    }
                }

                PageLoadingSkeleton {
                    anchors.fill: parent
                    anchors.margins: 8
                    compact: true
                    cardCount: 2
                    visible: oskContentFade.progress < 1
                }

                Loader {
                    id: oskContentLoader
                    anchors.centerIn: parent
                    active: reveal.mapped && root.hydrateContent
                    asynchronous: true
                    opacity: oskContentFade.progress
                    visible: opacity > 0
                    sourceComponent: RowLayout {
                        id: oskRowLayout
                        spacing: 5
                        VerticalButtonGroup {
                            OskControlButton { // Pin button
                                toggled: root.pinned
                                downAction: () => root.pinned = !root.pinned
                                contentItem: MaterialSymbol {
                                    text: "keep"
                                    horizontalAlignment: Text.AlignHCenter
                                    iconSize: Appearance.font.pixelSize.larger
                                    color: root.pinned ? Appearance.m3colors.m3onPrimary : Appearance.colors.colOnLayer0
                                }
                            }
                            OskControlButton {
                                onClicked: () => {
                                    oskRoot.hide()
                                }
                                contentItem: MaterialSymbol {
                                    horizontalAlignment: Text.AlignHCenter
                                    text: "keyboard_hide"
                                    iconSize: Appearance.font.pixelSize.larger
                                }
                            }
                        }
                        Rectangle {
                            Layout.topMargin: 20
                            Layout.bottomMargin: 20
                            Layout.fillHeight: true
                            implicitWidth: 1
                            color: Appearance.colors.colOutlineVariant
                        }
                        OskContent {
                            id: oskContent
                            Layout.fillWidth: true
                        }
                    }
                }
            }

        }
    }

    IpcHandler {
        target: "osk"

        function toggle(): void {
            GlobalStates.oskOpen = !GlobalStates.oskOpen;
        }

        function close(): void {
            GlobalStates.oskOpen = false
        }

        function open(): void {
            GlobalStates.oskOpen = true
        }
    }

    GlobalShortcut {
        name: "oskToggle"
        description: Translation.tr("Toggles on screen keyboard on press")

        onPressed: {
            GlobalStates.oskOpen = !GlobalStates.oskOpen;
        }
    }

    GlobalShortcut {
        name: "oskOpen"
        description: Translation.tr("Opens on screen keyboard on press")

        onPressed: {
            GlobalStates.oskOpen = true
        }
    }

    GlobalShortcut {
        name: "oskClose"
        description: Translation.tr("Closes on screen keyboard on press")

        onPressed: {
            GlobalStates.oskOpen = false
        }
    }

}

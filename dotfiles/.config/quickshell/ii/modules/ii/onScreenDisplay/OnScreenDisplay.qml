import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland

Scope {
    id: root
    property string protectionMessage: ""
    readonly property string focusedMonitorName: HyprlandData.eventFocusedMonitorName
        || HyprlandData.monitors.find(monitor => monitor.focused)?.name
        || Hyprland.focusedMonitor?.name
        || ""
    property var focusedScreen: Quickshell.screens.find(screen => screen.name === root.focusedMonitorName)
    property var indicatorScreen: root.currentIndicator === "brightness"
        ? (Brightness.lastChangedMonitor?.screen ?? root.focusedScreen)
        : root.focusedScreen

    property string currentIndicator: "volume"
    property var indicators: [
        {
            id: "volume",
            sourceUrl: "indicators/VolumeIndicator.qml"
        },
        {
            id: "brightness",
            sourceUrl: "indicators/BrightnessIndicator.qml"
        },
    ]

    function triggerOsd(message = "") {
        // Leave the current warning in place during the exit transition.
        if (message || !GlobalStates.osdVolumeOpen || currentIndicator !== "volume")
            protectionMessage = message;
        GlobalStates.osdVolumeOpen = true;
        osdTimeout.restart();
    }

    Timer {
        id: osdTimeout
        interval: Config.options.osd.timeout
        repeat: false
        running: false
        onTriggered: GlobalStates.osdVolumeOpen = false
    }

    Connections {
        target: Brightness
        function onBrightnessChanged() {
            root.currentIndicator = "brightness";
            root.triggerOsd();
        }
    }

    Connections {
        // Listen to volume changes
        target: Audio
        function onValueChanged() {
            root.currentIndicator = "volume";
            root.triggerOsd();
        }
        function onMutedChanged() {
            root.currentIndicator = "volume";
            root.triggerOsd();
        }
    }

    Connections {
        // Listen to protection triggers
        target: Audio
        function onSinkProtectionTriggered(reason) {
            root.currentIndicator = "volume";
            root.triggerOsd(reason);
        }
    }

    Variants {
        model: Quickshell.screens

        Loader {
            id: osdLoader
            required property ShellScreen modelData
            property PanelTransition reveal: PanelTransition {
                open: GlobalStates.osdVolumeOpen && osdLoader.modelData.name === root.indicatorScreen?.name
                enterDuration: 125
                exitDuration: 100
            }
            active: reveal.mapped

            sourceComponent: PanelWindow {
                id: osdRoot
                screen: osdLoader.modelData
                color: "transparent"

                WlrLayershell.namespace: "quickshell:onScreenDisplay"
                WlrLayershell.layer: WlrLayer.Overlay
                anchors {
                    top: !Config.options.bar.bottom
                    bottom: Config.options.bar.bottom
                }
                mask: Region {
                    item: osdLoader.reveal.open ? osdValuesWrapper : null
                }

                exclusionMode: ExclusionMode.Ignore
                exclusiveZone: 0
                margins {
                    top: Appearance.sizes.barHeight
                    bottom: Appearance.sizes.barHeight
                }

                implicitWidth: columnLayout.implicitWidth
                implicitHeight: columnLayout.implicitHeight
                visible: osdLoader.active

                ColumnLayout {
                    id: columnLayout
                    opacity: osdLoader.reveal.progress
                    transform: Translate {
                        y: Math.round((1 - osdLoader.reveal.progress) * (Config.options.bar.bottom ? 8 : -8))
                    }
                    anchors.horizontalCenter: parent.horizontalCenter

                    Item {
                        id: osdValuesWrapper
                        // Extra space for shadow
                        implicitHeight: contentColumnLayout.implicitHeight
                        implicitWidth: contentColumnLayout.implicitWidth
                        clip: true

                        MouseArea {
                            anchors.fill: parent
                            hoverEnabled: true
                            onEntered: GlobalStates.osdVolumeOpen = false
                        }

                        Column {
                            id: contentColumnLayout
                            anchors {
                                top: parent.top
                                left: parent.left
                                right: parent.right
                            }
                            spacing: 0

                            Loader {
                                id: osdIndicatorLoader
                                source: root.indicators.find(i => i.id === root.currentIndicator)?.sourceUrl
                            }

                            Item {
                                id: protectionMessageWrapper
                                anchors.horizontalCenter: parent.horizontalCenter
                                implicitHeight: protectionMessageBackground.implicitHeight
                                implicitWidth: protectionMessageBackground.implicitWidth
                                visible: root.protectionMessage !== ""

                                StyledRectangularShadow {
                                    target: protectionMessageBackground
                                }
                                Rectangle {
                                    id: protectionMessageBackground
                                    anchors.centerIn: parent
                                    color: Appearance.m3colors.m3error
                                    property real padding: 10
                                    implicitHeight: protectionMessageRowLayout.implicitHeight + padding * 2
                                    implicitWidth: protectionMessageRowLayout.implicitWidth + padding * 2
                                    radius: Appearance.rounding.normal

                                    RowLayout {
                                        id: protectionMessageRowLayout
                                        anchors.centerIn: parent
                                        MaterialSymbol {
                                            id: protectionMessageIcon
                                            text: "dangerous"
                                            iconSize: Appearance.font.pixelSize.hugeass
                                            color: Appearance.m3colors.m3onError
                                        }
                                        StyledText {
                                            id: protectionMessageTextWidget
                                            horizontalAlignment: Text.AlignHCenter
                                            color: Appearance.m3colors.m3onError
                                            wrapMode: Text.Wrap
                                            text: root.protectionMessage
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    IpcHandler {
        target: "osdVolume"

        function trigger() {
            root.currentIndicator = "volume";
            root.triggerOsd();
        }

        function hide() {
            GlobalStates.osdVolumeOpen = false;
        }

        function toggle() {
            root.currentIndicator = "volume";
            if (GlobalStates.osdVolumeOpen) GlobalStates.osdVolumeOpen = false;
            else root.triggerOsd();
        }
    }
    GlobalShortcut {
        name: "osdVolumeTrigger"
        description: Translation.tr("Triggers volume OSD on press")

        onPressed: {
            root.currentIndicator = "volume";
            root.triggerOsd();
        }
    }
    GlobalShortcut {
        name: "osdVolumeHide"
        description: Translation.tr("Hides volume OSD on press")

        onPressed: {
            GlobalStates.osdVolumeOpen = false;
        }
    }
}

import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.Pipewire

ColumnLayout {
    id: root
    required property bool isSink
    readonly property list<var> appPwNodes: isSink ? Audio.outputAppNodes : Audio.inputAppNodes
    readonly property list<var> devices: isSink ? Audio.selectableOutputDevices : Audio.selectableInputDevices
    readonly property bool hasApps: appPwNodes.length > 0
    spacing: 16

    StyledFlickable {
        id: appFlickable
        Layout.fillHeight: true
        Layout.fillWidth: true
        clip: true
        contentHeight: appListColumn.implicitHeight
        contentWidth: width

        ColumnLayout {
            id: appListColumn
            width: parent.width
            spacing: 6

            Repeater {
                model: root.appPwNodes
                delegate: VolumeMixerEntry {
                    Layout.fillWidth: true
                    required property var modelData
                    node: modelData
                }
            }

            Item {
                visible: !root.hasApps
                Layout.fillWidth: true
                Layout.preferredHeight: visible ? Math.max(160, appFlickable.height) : 0

                PagePlaceholder {
                    icon: "widgets"
                    title: Translation.tr("No applications")
                    shape: MaterialShape.Shape.Cookie7Sided
                }
            }
        }
    }

    RippleButton {
        visible: root.isSink
        Layout.fillWidth: true
        implicitHeight: 38
        buttonRadius: Appearance.rounding.small
        colBackground: PipewireEqualizer.enabled
            ? Appearance.colors.colSecondaryContainer
            : Appearance.colors.colLayer1
        colBackgroundHover: PipewireEqualizer.enabled
            ? Appearance.colors.colSecondaryContainerHover
            : Appearance.colors.colLayer1Hover
        onClicked: GlobalStates.openSettingsPage("audio", 3)

        contentItem: RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 12
            anchors.rightMargin: 12
            spacing: 8

            MaterialSymbol {
                text: "equalizer"
                iconSize: 18
                color: PipewireEqualizer.enabled
                    ? Appearance.colors.colOnSecondaryContainer
                    : Appearance.colors.colOnLayer1
            }

            StyledText {
                Layout.fillWidth: true
                text: Translation.tr("10-band equalizer")
                font.pixelSize: Appearance.font.pixelSize.small
                font.weight: Font.Medium
                color: PipewireEqualizer.enabled
                    ? Appearance.colors.colOnSecondaryContainer
                    : Appearance.colors.colOnLayer1
            }

            StyledText {
                text: PipewireEqualizer.enabled
                    ? PipewireEqualizer.activePresetLabel
                    : Translation.tr("Off")
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: PipewireEqualizer.enabled
                    ? Appearance.colors.colOnSecondaryContainer
                    : Appearance.m3colors.m3onSurfaceVariant
            }

            MaterialSymbol {
                text: "chevron_right"
                iconSize: 18
                color: PipewireEqualizer.enabled
                    ? Appearance.colors.colOnSecondaryContainer
                    : Appearance.m3colors.m3onSurfaceVariant
            }
        }
    }

    StyledComboBox {
        id: deviceSelector
        Layout.fillHeight: false
        Layout.fillWidth: true
        Layout.bottomMargin: 6
        model: root.devices.map(node => Audio.friendlyDeviceName(node))
        currentIndex: root.devices.findIndex(item => {
            if (root.isSink) {
                return Audio.isCurrentDefaultSink(item)
            } else {
                return Audio.isCurrentDefaultSource(item)
            }
        })
        onActivated: (index) => {
            const item = root.devices[index]
            if (root.isSink) {
                Audio.setDefaultSink(item)
            } else {
                Audio.setDefaultSource(item)
            }
        }
    }
}

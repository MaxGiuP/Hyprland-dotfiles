import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import qs.services
import qs.modules.common
import qs.modules.common.widgets

ColumnLayout {
    id: root
    Layout.fillWidth: true
    spacing: 12

    property bool showSaveRow: false
    Component.onCompleted: PipewireEqualizer.refresh()

    ContentSection {
        icon: "equalizer"
        title: Translation.tr("10-Band PipeWire Equalizer")

        StyledText {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            font.pixelSize: Appearance.font.pixelSize.smaller
            color: Appearance.m3colors.m3onSurfaceVariant
            text: PipewireEqualizer.enabled
                ? Translation.tr("Active via PipeWire filter-chain (%1 · headroom %2 dB)").arg(
                    PipewireEqualizer.lastHardwareSink || Translation.tr("default output"),
                    PipewireEqualizer.preampDb.toFixed(1)
                )
                : Translation.tr("Disabled — PipeWire EQ service is stopped (0% idle CPU & RAM).")
        }

        ConfigRow {
            ConfigSwitch {
                buttonIcon: "equalizer"
                text: Translation.tr("Enable equalizer")
                enabled: PipewireEqualizer.available && !PipewireEqualizer.busy
                checked: PipewireEqualizer.enabled
                onClicked: PipewireEqualizer.setEnabled(!PipewireEqualizer.enabled)
            }

            RippleButtonWithIcon {
                materialIcon: "restart_alt"
                mainText: Translation.tr("Reset 0 dB")
                onClicked: PipewireEqualizer.resetFlat()
            }

            RippleButtonWithIcon {
                materialIcon: root.showSaveRow ? "close" : "bookmark_add"
                mainText: root.showSaveRow ? Translation.tr("Cancel") : Translation.tr("Save preset")
                onClicked: root.showSaveRow = !root.showSaveRow
            }
        }

        RowLayout {
            Layout.fillWidth: true
            visible: root.showSaveRow
            spacing: 8

            TextField {
                id: presetNameField
                Layout.fillWidth: true
                placeholderText: Translation.tr("Preset name (e.g. Headphones, Desk)")
                color: Appearance.colors.colOnLayer1
                background: Rectangle {
                    radius: Appearance.rounding.small
                    color: Appearance.colors.colLayer1
                    border.width: presetNameField.activeFocus ? 2 : 1
                    border.color: presetNameField.activeFocus ? Appearance.colors.colPrimary : Appearance.m3colors.m3outline
                }
                onAccepted: savePresetBtn.clicked()
            }

            RippleButtonWithIcon {
                id: savePresetBtn
                materialIcon: "save"
                mainText: Translation.tr("Save")
                enabled: presetNameField.text.trim().length > 0
                onClicked: {
                    if (PipewireEqualizer.saveCustomPreset(presetNameField.text)) {
                        presetNameField.clear();
                        root.showSaveRow = false;
                    }
                }
            }
        }

        StyledText {
            Layout.fillWidth: true
            visible: PipewireEqualizer.lastError.length > 0
            text: PipewireEqualizer.lastError
            color: Appearance.m3colors.m3error
            font.pixelSize: Appearance.font.pixelSize.smaller
            wrapMode: Text.WordWrap
        }

        Flow {
            Layout.fillWidth: true
            spacing: 6

            Repeater {
                model: PipewireEqualizer.presets
                delegate: RippleButton {
                    required property var modelData
                    readonly property bool selected: PipewireEqualizer.activePresetId === modelData.id
                    implicitHeight: 32
                    implicitWidth: chipRow.implicitWidth + 20
                    buttonRadius: height / 2
                    colBackground: selected ? Appearance.colors.colPrimary : Appearance.colors.colLayer1
                    colBackgroundHover: selected ? Appearance.colors.colPrimaryHover : Appearance.colors.colLayer1Hover
                    onClicked: PipewireEqualizer.applyPreset(modelData.id)

                    contentItem: Row {
                        id: chipRow
                        anchors.centerIn: parent
                        spacing: 6
                        StyledText {
                            text: modelData.name
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            font.weight: selected ? Font.DemiBold : Font.Medium
                            color: selected ? Appearance.colors.colOnPrimary : Appearance.colors.colOnLayer1
                        }
                        MaterialSymbol {
                            visible: !!modelData.custom
                            text: "close"
                            iconSize: 14
                            color: selected ? Appearance.colors.colOnPrimary : Appearance.m3colors.m3onSurfaceVariant
                            MouseArea {
                                anchors.fill: parent
                                onClicked: mouse => {
                                    mouse.accepted = true;
                                    PipewireEqualizer.removeCustomPreset(modelData.name);
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    ContentSection {
        icon: "tune"
        title: Translation.tr("Bands (−12 dB to +12 dB)")

        Item {
            Layout.fillWidth: true
            implicitHeight: 230

            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                y: 26 + (164 / 2)
                height: 1
                color: Qt.alpha(Appearance.m3colors.m3outline, 0.35)
            }

            RowLayout {
                anchors.fill: parent
                spacing: 4

                Repeater {
                    model: 10
                    delegate: ColumnLayout {
                        id: bandColumn
                        required property int index
                        readonly property real gain: Number(PipewireEqualizer.gains[index] ?? 0)
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: 4

                        StyledText {
                            Layout.alignment: Qt.AlignHCenter
                            font.family: Appearance.font.family.numbers
                            font.pixelSize: 11
                            font.weight: bandColumn.gain !== 0 ? Font.DemiBold : Font.Normal
                            color: bandColumn.gain > 0
                                ? Appearance.colors.colPrimary
                                : (bandColumn.gain < 0 ? Appearance.m3colors.m3onSurfaceVariant : Appearance.colors.colSubtext)
                            text: (bandColumn.gain > 0 ? "+" : "") + bandColumn.gain.toFixed(1)
                        }

                        Slider {
                            id: bandSlider
                            Layout.alignment: Qt.AlignHCenter
                            Layout.fillHeight: true
                            Layout.preferredHeight: 164
                            orientation: Qt.Vertical
                            from: -12
                            to: 12
                            stepSize: 0.5
                            value: bandColumn.gain
                            onMoved: PipewireEqualizer.setBandGain(bandColumn.index, value)

                            background: Rectangle {
                                x: bandSlider.leftPadding + bandSlider.availableWidth / 2 - width / 2
                                y: bandSlider.topPadding
                                width: 6
                                height: bandSlider.availableHeight
                                radius: 3
                                color: Appearance.colors.colLayer2

                                Rectangle {
                                    readonly property real zeroY: parent.height / 2
                                    readonly property real handleY: bandSlider.visualPosition * parent.height
                                    width: parent.width
                                    radius: 3
                                    y: Math.min(zeroY, handleY)
                                    height: Math.max(2, Math.abs(handleY - zeroY))
                                    color: PipewireEqualizer.enabled ? Appearance.colors.colPrimary : Appearance.m3colors.m3outline
                                }
                            }

                            handle: Rectangle {
                                x: bandSlider.leftPadding + bandSlider.availableWidth / 2 - width / 2
                                y: bandSlider.topPadding + bandSlider.visualPosition * (bandSlider.availableHeight - height)
                                width: 16
                                height: 16
                                radius: 8
                                color: bandSlider.pressed ? Appearance.colors.colPrimaryActive : Appearance.colors.colPrimary
                                border.width: 2
                                border.color: Appearance.colors.colLayer0
                            }
                        }

                        StyledText {
                            Layout.alignment: Qt.AlignHCenter
                            font.family: Appearance.font.family.numbers
                            font.pixelSize: 11
                            font.weight: Font.Medium
                            color: Appearance.colors.colOnLayer1
                            text: PipewireEqualizer.bandLabels[bandColumn.index]
                        }
                    }
                }
            }
        }
    }
}

import qs
import qs.services
import qs.services as Services
import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Services.Pipewire
import Quickshell.Services.UPower
import Quickshell.Io

Item {
    id: root
    property bool borderless: Config.options.bar.borderless
    implicitWidth: rowLayout.implicitWidth + rowLayout.spacing * 2
    implicitHeight: rowLayout.implicitHeight

    property bool barAutoHideEnabled: Config.options.bar.autoHide.enable

    function launchUpdateScript() {
        Quickshell.execDetached(["kitty", "-1", "--hold=yes", Services.Updates.updateScriptPath])
    }

    function toggleBarAutoHideInFile() {
        Config.options.bar.autoHide.enable = !Config.options.bar.autoHide.enable
    }

    GlobalShortcut {
        name: "barAutoHideToggle"
        description: "Toggle bar autoHide.enable in illogical-impulse config.json"
        onPressed: root.toggleBarAutoHideInFile()
    }


    RowLayout {
        id: rowLayout
        spacing: 4
        anchors.centerIn: parent

        Loader {
            active: Config.options.bar.utilButtons.showUpdates
            visible: Config.options.bar.utilButtons.showUpdates
            sourceComponent: Item {
                id: updateWrap
                clip: false
                implicitWidth: updateBtn.implicitWidth
                implicitHeight: updateBtn.implicitHeight

                CircleUtilButton {
                    id: updateBtn
                    anchors.fill: parent
                    onClicked: root.launchUpdateScript()

                    MaterialSymbol {
                        horizontalAlignment: Qt.AlignHCenter
                        fill: 1
                        text: "update"
                        iconSize: Appearance.font.pixelSize.large
                        color: Appearance.colors.colOnLayer2
                    }
                }

                Item {
                    id: badge
                    z: 999999
                    property int displayCount: Services.Updates.count >= 0 ? Services.Updates.count : 0
                    visible: displayCount > 0
                    anchors.right: parent.right
                    // Keep the count inside the utility button and, therefore,
                    // inside the bar's rounded background.
                    anchors.top: parent.top
                    anchors.topMargin: -2
                    anchors.rightMargin: -5

                    property int badgeH: 14
                    property int badgeHorizontalPadding: 4
                    property string badgeTextValue: displayCount > 999 ? "999+" : String(displayCount)

                    width: Math.max(badgeH, badgeTextItem.implicitWidth + badgeHorizontalPadding * 2)
                    height: badgeH

                    Rectangle {
                        anchors.fill: parent
                        radius: height / 2
                        antialiasing: true
                        color: badge.displayCount > 0
                            ? (Appearance.m3colors.darkmode ? "#FFFFFF" : Appearance.colors.colPrimary)
                            : Appearance.colors.colLayer2
                    }

                    Text {
                        id: badgeTextItem
                        anchors.centerIn: parent
                        text: badge.badgeTextValue
                        font.pixelSize: 10
                        font.weight: Font.DemiBold
                        color: badge.displayCount > 0
                            ? (Appearance.m3colors.darkmode ? "#000000" : Appearance.colors.colOnPrimary)
                            : Appearance.colors.colOnLayer2
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }
                }
            }
        }

        Loader {
            active: Config.options.bar.utilButtons.showScreenSnip
            visible: Config.options.bar.utilButtons.showScreenSnip
            sourceComponent: CircleUtilButton {
                Layout.alignment: Qt.AlignVCenter
                onClicked: Quickshell.execDetached(["qs", "-p", Quickshell.shellPath(""), "ipc", "call", "region", "screenshot"])
                MaterialSymbol {
                    horizontalAlignment: Qt.AlignHCenter
                    fill: 1
                    text: "screenshot_region"
                    iconSize: Appearance.font.pixelSize.large
                    color: Appearance.colors.colOnLayer2
                }
            }
        }

        Loader {
            active: Config.options.bar.utilButtons.showScreenRecord
            visible: Config.options.bar.utilButtons.showScreenRecord
            sourceComponent: CircleUtilButton {
                Layout.alignment: Qt.AlignVCenter
                onClicked: Quickshell.execDetached([Directories.recordScriptPath])
                MaterialSymbol {
                    horizontalAlignment: Qt.AlignHCenter
                    fill: 1
                    text: "videocam"
                    iconSize: Appearance.font.pixelSize.large
                    color: Appearance.colors.colOnLayer2
                }
            }
        }

        Loader {
            active: Config.options.bar.utilButtons.showColorPicker
            visible: Config.options.bar.utilButtons.showColorPicker
            sourceComponent: CircleUtilButton {
                Layout.alignment: Qt.AlignVCenter
                onClicked: Quickshell.execDetached([Directories.wallpaperSwitchScriptPath, "--noswitch", "--color"])
                MaterialSymbol {
                    horizontalAlignment: Qt.AlignHCenter
                    fill: 1
                    text: "colorize"
                    iconSize: Appearance.font.pixelSize.large
                    color: Appearance.colors.colOnLayer2
                }
            }
        }

        Loader {
            active: Config.options.bar.utilButtons.showKeyboardToggle
            visible: Config.options.bar.utilButtons.showKeyboardToggle
            sourceComponent: CircleUtilButton {
                Layout.alignment: Qt.AlignVCenter
                onClicked: GlobalStates.oskOpen = !GlobalStates.oskOpen
                MaterialSymbol {
                    horizontalAlignment: Qt.AlignHCenter
                    fill: 0
                    text: "keyboard"
                    iconSize: Appearance.font.pixelSize.large
                    color: Appearance.colors.colOnLayer2
                }
            }
        }

        Loader {
            active: Config.options.bar.utilButtons.showMicToggle
            visible: Config.options.bar.utilButtons.showMicToggle
            sourceComponent: CircleUtilButton {
                Layout.alignment: Qt.AlignVCenter
                onClicked: Quickshell.execDetached(["wpctl", "set-mute", "@DEFAULT_SOURCE@", "toggle"])
                MaterialSymbol {
                    horizontalAlignment: Qt.AlignHCenter
                    fill: 0
                    text: Pipewire.defaultAudioSource?.audio?.muted ? "mic_off" : "mic"
                    iconSize: Appearance.font.pixelSize.large
                    color: Appearance.colors.colOnLayer2
                }
            }
        }

        Loader {
            active: Config.options.bar.utilButtons.showDarkModeToggle
            visible: Config.options.bar.utilButtons.showDarkModeToggle
            sourceComponent: CircleUtilButton {
                Layout.alignment: Qt.AlignVCenter
                onClicked: event => {
                    if (Appearance.m3colors.darkmode) {
                        Quickshell.execDetached([Directories.wallpaperSwitchScriptPath, "--mode", "light", "--noswitch"])
                    } else {
                        Quickshell.execDetached([Directories.wallpaperSwitchScriptPath, "--mode", "dark", "--noswitch"])
                    }
                }
                MaterialSymbol {
                    horizontalAlignment: Qt.AlignHCenter
                    fill: 0
                    text: Appearance.m3colors.darkmode ? "light_mode" : "dark_mode"
                    iconSize: Appearance.font.pixelSize.large
                    color: Appearance.colors.colOnLayer2
                }
            }
        }

        Loader {
            active: Config.options.bar.utilButtons.showPerformanceProfileToggle
            visible: Config.options.bar.utilButtons.showPerformanceProfileToggle
            sourceComponent: CircleUtilButton {
                Layout.alignment: Qt.AlignVCenter
                onClicked: event => {
                    if (PowerProfiles.hasPerformanceProfile) {
                        switch (PowerProfiles.profile) {
                            case PowerProfile.PowerSaver: PowerProfiles.profile = PowerProfile.Balanced
                            break
                            case PowerProfile.Balanced: PowerProfiles.profile = PowerProfile.Performance
                            break
                            case PowerProfile.Performance: PowerProfiles.profile = PowerProfile.PowerSaver
                            break
                        }
                    } else {
                        PowerProfiles.profile = PowerProfiles.profile == PowerProfile.Balanced ? PowerProfile.PowerSaver : PowerProfile.Balanced
                    }
                }
                MaterialSymbol {
                    horizontalAlignment: Qt.AlignHCenter
                    fill: 0
                    text: switch(PowerProfiles.profile) {
                        case PowerProfile.PowerSaver: return "energy_savings_leaf"
                        case PowerProfile.Balanced: return "airwave"
                        case PowerProfile.Performance: return "local_fire_department"
                    }
                    iconSize: Appearance.font.pixelSize.large
                    color: Appearance.colors.colOnLayer2
                }
            }
        }

        Loader {
            active: Config.options.bar.utilButtons.showKeyboardLayoutSwitcher && HyprlandXkb.layoutCodes.length > 1
            visible: active
            sourceComponent: CircleUtilButton {
                Layout.alignment: Qt.AlignVCenter
                id: layoutButton
                Accessible.name: HyprlandXkb.label
                Accessible.description: HyprlandXkb.hint
                onClicked: HyprlandXkb.switchLayout()
                altAction: () => Quickshell.execDetached(["input-remapper-gtk"])

                Item {
                    StyledToolTip {
                        parent: layoutButton
                        text: HyprlandXkb.switchFailed ? Translation.tr("Could not switch keyboard layout") : HyprlandXkb.hint
                    }

                    implicitWidth: layoutLabel.implicitWidth + 14
                    implicitHeight: layoutLabel.implicitHeight + 8

                    Rectangle {
                        anchors.fill: parent
                        radius: height / 2
                        color: "transparent"
                        border.width: 1
                        border.color: Appearance.colors.colOutlineVariant
                    }

                    Text {
                        id: layoutLabel
                        anchors.centerIn: parent
                        horizontalAlignment: Text.AlignHCenter
                        text: HyprlandXkb.switchFailed ? "!" : HyprlandXkb.currentLayoutCode.split(':')[0].slice(0, 2).toUpperCase()
                        font.pixelSize: Appearance.font.pixelSize.small
                        font.weight: Font.Bold
                        color: Appearance.colors.colOnLayer2

                        Behavior on text {
                            enabled: !Appearance.reduceMotion
                            SequentialAnimation {
                                NumberAnimation { target: layoutLabel; property: "opacity"; to: 0; duration: 80 }
                                PropertyAction {}
                                NumberAnimation { target: layoutLabel; property: "opacity"; to: 1; duration: 80 }
                            }
                        }
                    }
                }
            }
        }

        Loader {
            active: Config.options.bar.utilButtons.showBarHideToggle
            visible: active
            sourceComponent: CircleUtilButton {
                Layout.alignment: Qt.AlignVCenter
                onClicked: root.toggleBarAutoHideInFile()

                MaterialSymbol {
                    horizontalAlignment: Qt.AlignHCenter
                    fill: 0
                    text: root.barAutoHideEnabled ? "visibility_off" : "visibility"
                    iconSize: Appearance.font.pixelSize.large
                    color: Appearance.colors.colOnLayer2
                }
            }
        }
    }
}

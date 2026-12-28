import qs
import qs.services
import qs.services as Services
import qs.modules.common
import qs.modules.common.functions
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
    property bool barHideOnly: false
    implicitWidth: rowLayout.implicitWidth + rowLayout.spacing * 2
    implicitHeight: rowLayout.implicitHeight

    readonly property string wallpaperLabel: Translation.tr("Change wallpaper")
    property bool barAutoHideEnabled: Config.options.bar.autoHide.enable
    readonly property bool groupUtilities: Config.options.bar.utilButtons.groupUtilities ?? true
    readonly property bool autocorrectEnabled: Config.options?.peripherals?.keyboard?.typingSuggestions ?? true
    function toggleAutocorrect() {
        Config.options.peripherals.keyboard.typingSuggestions = !root.autocorrectEnabled
    }
    readonly property var groupedActions: {
        const buttons = Config.options.bar.utilButtons
        const actions = []
        if (buttons.showColorPicker) actions.push({label: Translation.tr("Color picker"), icon: "colorize", run: () => Quickshell.execDetached([Directories.wallpaperSwitchScriptPath, "--noswitch", "--color"])})
        if (buttons.showWallpaperPicker) actions.push({label: root.wallpaperLabel, icon: "wallpaper", run: () => root.openWallpaperPicker()})
        if (buttons.showKeyboardToggle) actions.push({label: Translation.tr("On-screen keyboard"), icon: "keyboard", run: () => GlobalStates.oskOpen = !GlobalStates.oskOpen})
        if (buttons.showAutocorrectToggle ?? true) actions.push({
            label: root.autocorrectEnabled ? Translation.tr("Autocorrect: On") : Translation.tr("Autocorrect: Off"),
            icon: "spellcheck",
            run: () => root.toggleAutocorrect()
        })
        if (buttons.showLiveCaptions) actions.push({label: Translation.tr("Live captions"), icon: "closed_caption", run: () => Quickshell.execDetached(["qs", "-c", "ii", "ipc", "call", "liveCaptionsWindow", "toggle"])})
        actions.push({label: Translation.tr("Window layout"), icon: "view_quilt", run: () => Quickshell.execDetached(["qs", "-c", "ii", "ipc", "call", "layoutSwitcher", "toggle"])})
        actions.push({label: Translation.tr("Settings"), icon: "settings", run: () => GlobalStates.openSettings()})
        return actions
    }
    UtilitiesPopup {
        id: utilitiesPopup
        anchorItem: utilitiesButton
        actions: root.groupedActions
    }

    function openWallpaperPicker() {
        Quickshell.execDetached(["qs", "-p", Quickshell.shellPath(""), "ipc", "call", "wallpaperSelector", "toggle"])
    }

    function launchUpdateScript() {
        Quickshell.execDetached(["kitty", "-1", "--hold=yes", Services.Updates.updateScriptPath])
    }

    function toggleBarAutoHideInFile() {
        Config.options.bar.autoHide.enable = !Config.options.bar.autoHide.enable
    }

    GlobalShortcut {
        name: "barAutoHideToggle"
        description: Translation.tr("Toggle bar autoHide.enable in illogical-impulse config.json")
        onPressed: root.toggleBarAutoHideInFile()
    }


    RowLayout {
        id: rowLayout
        spacing: 4
        anchors.centerIn: parent

        CircleUtilButton {
            id: utilitiesButton
            visible: !root.barHideOnly && root.groupUtilities
            Accessible.name: Translation.tr("Utilities")
            onClicked: utilitiesPopup.expanded = !utilitiesPopup.expanded
            MaterialSymbol {
                text: "more_horiz"
                iconSize: Appearance.font.pixelSize.large
                color: Appearance.colors.colOnLayer2
            }
            Accessible.description: Translation.tr("Utilities and settings")
        }

        Loader {
            active: !root.barHideOnly && Config.options.bar.utilButtons.showUpdates
            visible: active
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
            active: !root.barHideOnly && Config.options.bar.utilButtons.showScreenSnip
            visible: active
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
            active: !root.barHideOnly && Config.options.bar.utilButtons.showScreenRecord
            visible: active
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
            active: !root.barHideOnly && !root.groupUtilities && Config.options.bar.utilButtons.showColorPicker
            visible: active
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
            active: !root.barHideOnly && !root.groupUtilities && Config.options.bar.utilButtons.showWallpaperPicker
            visible: active
            sourceComponent: CircleUtilButton {
                id: wallpaperButton
                Layout.alignment: Qt.AlignVCenter
                Accessible.name: root.wallpaperLabel
                onClicked: root.openWallpaperPicker()

                MaterialSymbol {
                    horizontalAlignment: Qt.AlignHCenter
                    text: "wallpaper"
                    iconSize: Appearance.font.pixelSize.large
                    color: Appearance.colors.colOnLayer2

                    StyledToolTip {
                        parent: wallpaperButton
                        text: root.wallpaperLabel
                    }
                }
            }
        }

        Loader {
            active: !root.barHideOnly && !root.groupUtilities && Config.options.bar.utilButtons.showKeyboardToggle
            visible: active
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
            active: !root.barHideOnly && !root.groupUtilities && (Config.options.bar.utilButtons.showAutocorrectToggle ?? true)
            visible: active
            sourceComponent: CircleUtilButton {
                id: autocorrectButton
                Layout.alignment: Qt.AlignVCenter
                Accessible.name: root.autocorrectEnabled ? Translation.tr("Autocorrect: On") : Translation.tr("Autocorrect: Off")
                colBackground: root.autocorrectEnabled
                    ? (Config.options?.bar.borderless
                        ? ColorUtils.transparentize(Appearance.colors.colSecondaryContainer, 0.25)
                        : Appearance.colors.colSecondaryContainer)
                    : (Config.options?.bar.borderless
                        ? "transparent"
                        : (Appearance.m3colors.darkmode
                            ? ColorUtils.transparentize(Appearance.colors.colLayer1Hover, 1)
                            : ColorUtils.mix(Appearance.colors.colLayer1Base, Appearance.colors.colOnLayer1, 0.90)))
                colBackgroundHover: root.autocorrectEnabled
                    ? Appearance.colors.colSecondaryContainerHover
                    : (Config.options?.bar.borderless
                        ? "transparent"
                        : (Appearance.m3colors.darkmode
                            ? Appearance.colors.colLayer1Hover
                            : ColorUtils.mix(Appearance.colors.colLayer1Base, Appearance.colors.colOnLayer1, 0.80)))
                onClicked: root.toggleAutocorrect()
                altAction: () => GlobalStates.openSettingsPage("peripherals", 2)
                MaterialSymbol {
                    horizontalAlignment: Qt.AlignHCenter
                    fill: root.autocorrectEnabled ? 1 : 0
                    text: "spellcheck"
                    iconSize: Appearance.font.pixelSize.large
                    color: root.autocorrectEnabled ? Appearance.m3colors.m3onSecondaryContainer : Appearance.colors.colSubtext
                    opacity: root.autocorrectEnabled ? 1.0 : 0.65

                    StyledToolTip {
                        parent: autocorrectButton
                        text: (root.autocorrectEnabled
                            ? Translation.tr("Autocorrect & suggestions: On")
                            : Translation.tr("Autocorrect & suggestions: Off"))
                            + " · " + Translation.tr("Right-click for settings")
                    }
                }
            }
        }

        Loader {
            active: !root.barHideOnly && Config.options.bar.utilButtons.showMicToggle
            visible: active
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
            active: !root.barHideOnly && Config.options.bar.utilButtons.showDarkModeToggle
            visible: active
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
            active: !root.barHideOnly && Config.options.bar.utilButtons.showPerformanceProfileToggle
            visible: active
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
            active: !root.barHideOnly && Config.options.bar.utilButtons.showKeyboardLayoutSwitcher && HyprlandXkb.layoutCodes.length > 1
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

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets

ContentPage {
    id: root
    forceWidth: true
    baseWidth: 760
    property int currentSubTab: 0
    property var settingsHost: null

    property var installedCursorThemes: ["Adwaita"]
    readonly property var cursorThemeChoices: {
        const list = root.installedCursorThemes.slice()
        const cur = (Config.options.accessibility.cursorTheme ?? "").trim()
        if (cur.length && list.indexOf(cur) < 0)
            list.unshift(cur)
        return list
    }

    Process {
        id: cursorThemeScanner
        running: true
        command: ["bash", "-c", "for d in /usr/share/icons/*/cursors \"$HOME/.local/share/icons\"/*/cursors \"$HOME/.icons\"/*/cursors; do [ -d \"$d\" ] && basename \"$(dirname \"$d\")\"; done | sort -u"]
        stdout: StdioCollector { id: cursorThemeOut }
        onExited: {
            const found = cursorThemeOut.text.split(/\r?\n/).map(s => s.trim()).filter(s => s.length > 0)
            if (found.length > 0)
                root.installedCursorThemes = found
        }
    }

    readonly property var tabs: [
        { name: Translation.tr("Vision"), icon: "visibility" },
        { name: Translation.tr("Motion"), icon: "animation" },
        { name: Translation.tr("Hearing & input"), icon: "hearing" }
    ]

    function applySubTab(subTab, sectionId = "") {
        root.currentSubTab = Math.max(0, Math.min(subTab, root.tabs.length - 1))
        root.contentY = 0
    }

    function navigate(page, subTab = -1, sectionId = "") {
        if (root.settingsHost && typeof root.settingsHost.applyNavigation === "function")
            root.settingsHost.applyNavigation(typeof page === "string" ? SettingsCatalog.indexOf(page) : page, subTab, sectionId)
    }

    SecondaryTabBar {
        Layout.fillWidth: true
        currentIndex: root.currentSubTab
        onCurrentIndexChanged: {
            root.currentSubTab = currentIndex
            root.contentY = 0
        }

        Repeater {
            model: root.tabs
            delegate: SecondaryTabButton {
                required property var modelData
                buttonIcon: modelData.icon
                buttonText: modelData.name
            }
        }
    }

    ContentSection {
        visible: root.currentSubTab === 0
        icon: "text_fields"
        title: Translation.tr("Text and interface")
        description: Translation.tr("Applied immediately across every Quickshell surface")

        ConfigSlider {
            text: Translation.tr("Text scale")
            buttonIcon: "format_size"
            from: 0.75
            to: 2.0
            stepSize: 0.05
            usePercentTooltip: false
            tooltipDecimals: 2
            value: Config.options.accessibility.textScale
            onValueChanged: Config.options.accessibility.textScale = value
        }

        ConfigRow {
            uniform: true

            ConfigSwitch {
                buttonIcon: "contrast"
                text: Translation.tr("Higher contrast")
                checked: Config.options.accessibility.highContrast
                onCheckedChanged: Config.options.accessibility.highContrast = checked
            }

            ConfigSwitch {
                buttonIcon: "opacity"
                text: Translation.tr("Reduce transparency")
                checked: Config.options.accessibility.reduceTransparency
                onCheckedChanged: Config.options.accessibility.reduceTransparency = checked
            }
        }

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: previewText.implicitHeight + 28
            radius: Appearance.rounding.normal
            color: Appearance.colors.colLayer1
            border.width: 1
            border.color: Appearance.colors.colOutlineVariant

            StyledText {
                id: previewText
                anchors.fill: parent
                anchors.margins: 14
                text: Translation.tr("The quick brown fox jumps over the lazy dog. 1234567890")
                color: Appearance.colors.colOnLayer1
                wrapMode: Text.Wrap
            }
        }
    }

    ContentSection {
        visible: root.currentSubTab === 0
        icon: "mouse"
        title: Translation.tr("Pointer")
        description: Translation.tr("Native Hyprland cursor settings")

        ConfigSpinBox {
            icon: "mouse"
            text: Translation.tr("Cursor size")
            from: 16
            to: 96
            stepSize: 1
            value: Config.options.accessibility.cursorSize
            onValueChanged: Config.options.accessibility.cursorSize = value
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 10
            MaterialSymbol { text: "arrow_selector_tool"; iconSize: 19; color: Appearance.colors.colOnLayer1 }
            StyledText { Layout.fillWidth: true; text: Translation.tr("Cursor theme"); color: Appearance.colors.colOnLayer1 }
            StyledComboBox {
                Layout.preferredWidth: 260
                model: root.cursorThemeChoices
                currentIndex: Math.max(0, root.cursorThemeChoices.indexOf((Config.options.accessibility.cursorTheme ?? "").trim()))
                onActivated: index => Config.options.accessibility.cursorTheme = root.cursorThemeChoices[index]
            }
        }

        StyledText {
            Layout.fillWidth: true
            text: Translation.tr("Cursor changes are sent directly to Hyprland and restored automatically when the shell starts.")
            color: Appearance.m3colors.m3onSurfaceVariant
            font.pixelSize: Appearance.font.pixelSize.small
            wrapMode: Text.Wrap
        }
    }

    ContentSection {
        visible: root.currentSubTab === 1
        icon: "animation"
        title: Translation.tr("Motion and effects")

        ConfigSwitch {
            buttonIcon: "motion_photos_off"
            text: Translation.tr("Reduce motion")
            checked: Config.options.accessibility.reduceMotion
            onCheckedChanged: Config.options.accessibility.reduceMotion = checked
        }

        ConfigSwitch {
            buttonIcon: "zoom_in_map"
            text: Translation.tr("Opening zoom animation")
            enabled: !Config.options.accessibility.reduceMotion
            checked: Config.options.overlay.openingZoomAnimation
            onCheckedChanged: Config.options.overlay.openingZoomAnimation = checked
        }

        StyledText {
            Layout.fillWidth: true
            text: Config.options.accessibility.reduceMotion
                ? Translation.tr("Reduced motion is on. Controls and pages respond immediately.")
                : Appearance.gameModeActive
                    ? Translation.tr("Game mode has paused animations. They will return when it ends.")
                    : Translation.tr("Animations are on. Game mode pauses them without changing your preference.")
            color: Appearance.m3colors.m3onSurfaceVariant
            wrapMode: Text.Wrap
        }
        RippleButtonWithIcon {
            Layout.fillWidth: true
            visible: !Config.options.accessibility.reduceMotion
            materialIcon: Appearance.gameModeActive ? "sports_esports" : "replay"
            mainText: Appearance.gameModeActive ? Translation.tr("Game mode") : Translation.tr("Preview animation")
            onClicked: {
                if (Appearance.gameModeActive) root.navigate("gaming", 0)
                else root.settingsHost?.previewMotion()
            }
        }
    }

    ContentSection {
        visible: root.currentSubTab === 2
        icon: "hearing"
        title: Translation.tr("Captions and sound cues")

        ConfigRow {
            uniform: true

            ConfigSwitch {
                buttonIcon: "battery_charging_full"
                text: Translation.tr("Battery sound cues")
                checked: Config.options.sounds.battery
                onCheckedChanged: Config.options.sounds.battery = checked
            }

            ConfigSwitch {
                buttonIcon: "timer"
                text: Translation.tr("Timer sound cues")
                checked: Config.options.sounds.pomodoro
                onCheckedChanged: Config.options.sounds.pomodoro = checked
            }
        }

        ConfigRow {
            uniform: true

            RippleButtonWithIcon {
                Layout.fillWidth: true
                materialIcon: "subtitles"
                mainText: GlobalStates.liveCaptionsOpen ? Translation.tr("Hide live captions") : Translation.tr("Show live captions")
                onClicked: GlobalStates.liveCaptionsOpen = !GlobalStates.liveCaptionsOpen
            }

            RippleButtonWithIcon {
                Layout.fillWidth: true
                materialIcon: "settings_voice"
                mainText: Translation.tr("Caption settings")
                onClicked: GlobalStates.openOverlayWidget("liveCaptionsSettings")
            }
        }
    }

    ContentSection {
        visible: root.currentSubTab === 2
        icon: "keyboard"
        title: Translation.tr("Alternative input")

        ConfigRow {
            uniform: true

            RippleButtonWithIcon {
                Layout.fillWidth: true
                materialIcon: "keyboard"
                mainText: GlobalStates.oskOpen ? Translation.tr("Hide on-screen keyboard") : Translation.tr("Open on-screen keyboard")
                onClicked: GlobalStates.oskOpen = !GlobalStates.oskOpen
            }

            RippleButtonWithIcon {
                Layout.fillWidth: true
                materialIcon: "keyboard_alt"
                mainText: Translation.tr("Keyboard settings")
                onClicked: root.navigate("peripherals", 2, "keyboard")
            }

            RippleButtonWithIcon {
                Layout.fillWidth: true
                materialIcon: "hearing"
                mainText: Translation.tr("Audio safety")
                onClicked: root.navigate("audio", 2, "protection")
            }
        }
    }
}

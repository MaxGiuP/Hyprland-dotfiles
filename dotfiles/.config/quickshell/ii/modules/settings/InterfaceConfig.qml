import QtQuick
import QtQuick.Dialogs
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

ContentPage {
    id: root
    forceWidth: true

    readonly property var installedFonts: Qt.fontFamilies()

    function fontChoices(current) {
        const list = root.installedFonts.slice()
        if (current && current.trim().length && list.indexOf(current) < 0)
            list.unshift(current)
        return list
    }

    function friendlyPath(path, emptyLabel) {
        if (!path || !path.trim().length)
            return emptyLabel
        const home = Quickshell.env("HOME") || ""
        return home && path.startsWith(home) ? "~" + path.slice(home.length) : path
    }

    readonly property var fontRoles: [
        { key: "main", icon: "text_fields", label: Translation.tr("Main font"), hint: Translation.tr("Used for general UI text") },
        { key: "title", icon: "title", label: Translation.tr("Title font"), hint: Translation.tr("Used for headings and titles") },
        { key: "numbers", icon: "123", label: Translation.tr("Numbers font"), hint: Translation.tr("Used for displaying numbers") },
        { key: "monospace", icon: "code", label: Translation.tr("Monospace font"), hint: Translation.tr("Used for code and terminal") },
        { key: "iconNerd", icon: "icons", label: Translation.tr("Nerd Font icons"), hint: Translation.tr("Font used for Nerd Font icons") },
        { key: "reading", icon: "menu_book", label: Translation.tr("Reading font"), hint: Translation.tr("Used for reading longer text") },
        { key: "expressive", icon: "brush", label: Translation.tr("Expressive font"), hint: Translation.tr("Used for decorative text") }
    ]

    readonly property var systemAppRoles: [
        {
            key: "terminal", icon: "terminal", label: Translation.tr("Terminal"),
            presets: [
                { name: "Kitty", cmd: "kitty -1" },
                { name: "Alacritty", cmd: "alacritty" },
                { name: "Foot", cmd: "foot" },
                { name: "Ghostty", cmd: "ghostty" },
                { name: "WezTerm", cmd: "wezterm" }
            ]
        },
        {
            key: "volumeMixer", icon: "tune", label: Translation.tr("Volume mixer"),
            presets: [
                { name: Translation.tr("Pavucontrol (auto)"), cmd: '~/.config/hypr/hyprland/scripts/launch_first_available.sh "pavucontrol-qt" "pavucontrol"' },
                { name: "Pavucontrol", cmd: "pavucontrol" },
                { name: Translation.tr("Built-in sound settings"), cmd: "" }
            ]
        },
        {
            key: "taskManager", icon: "monitoring", label: Translation.tr("Task manager"),
            presets: [
                { name: Translation.tr("Built-in Processes & Tools"), cmd: 'bash ~/.config/quickshell/ii/helpers/expansion_launcher_settings.sh ~/.config/quickshell/ii/settings.qml system-tools 0 ""' },
                { name: "btop (in Kitty)", cmd: "kitty -1 -e btop" },
                { name: "htop (in Kitty)", cmd: "kitty -1 -e htop" },
                { name: "Mission Center", cmd: "missioncenter" }
            ]
        },
        {
            key: "update", icon: "system_update", label: Translation.tr("System update"),
            presets: [
                { name: Translation.tr("Pacman update (in terminal)"), cmd: "kitty -1 --hold=yes fish -i -c 'pkexec pacman -Syu'" },
                { name: Translation.tr("Yay update (in terminal)"), cmd: "kitty -1 --hold=yes fish -i -c 'yay -Syu'" },
                { name: Translation.tr("Built-in System settings"), cmd: "" }
            ]
        },
        {
            key: "bluetooth", icon: "bluetooth", label: Translation.tr("Bluetooth settings"),
            presets: [
                { name: Translation.tr("Built-in Bluetooth settings"), cmd: "" },
                { name: "Blueman Manager", cmd: "blueman-manager" }
            ]
        },
        {
            key: "network", icon: "wifi", label: Translation.tr("Network settings"),
            presets: [
                { name: Translation.tr("Built-in Network settings"), cmd: "" },
                { name: "NetworkManager Editor", cmd: "nm-connection-editor" }
            ]
        },
        {
            key: "networkEthernet", icon: "settings_ethernet", label: Translation.tr("Ethernet settings"),
            presets: [
                { name: Translation.tr("Built-in Network settings"), cmd: "" },
                { name: "NetworkManager Editor", cmd: "nm-connection-editor" }
            ]
        },
        {
            key: "manageUser", icon: "manage_accounts", label: Translation.tr("User management"),
            presets: [
                { name: Translation.tr("Built-in Accounts settings"), cmd: "" }
            ]
        },
        {
            key: "changePassword", icon: "password", label: Translation.tr("Change password"),
            presets: [
                { name: Translation.tr("Interactive passwd (in terminal)"), cmd: "kitty -1 --hold=yes fish -i -c 'passwd'" },
                { name: Translation.tr("Built-in Accounts settings"), cmd: "" }
            ]
        }
    ]

    FileDialog {
        id: floatingImageDialog
        title: Translation.tr("Choose floating overlay image")
        nameFilters: [Translation.tr("Images (*.png *.jpg *.jpeg *.webp *.svg *.gif)"), Translation.tr("All files (*)")]
        onAccepted: {
            const path = FileUtils.trimFileProtocol(selectedFile.toString())
            if (path.length)
                Config.options.overlay.floatingImage.imageSource = path
        }
    }

    Loader {
        Layout.fillWidth: true
        source: "BarSettingsSection.qml"
    }
    ContentSection {
        icon: "call_to_action"
        title: Translation.tr("Dock")

        ConfigSwitch {
            buttonIcon: "check"
            text: Translation.tr("Enable")
            checked: Config.options.dock.enable
            onCheckedChanged: {
                Config.options.dock.enable = checked;
            }
        }

        ConfigRow {
            uniform: true
            ConfigSwitch {
                buttonIcon: "highlight_mouse_cursor"
                text: Translation.tr("Hover to reveal")
                checked: Config.options.dock.hoverToReveal
                onCheckedChanged: {
                    Config.options.dock.hoverToReveal = checked;
                }
            }
            ConfigSwitch {
                buttonIcon: "keep"
                text: Translation.tr("Pinned on startup")
                checked: Config.options.dock.pinnedOnStartup
                onCheckedChanged: {
                    Config.options.dock.pinnedOnStartup = checked;
                }
            }
        }
        ConfigSwitch {
            buttonIcon: "fullscreen"
            text: Translation.tr("Hide in fullscreen")
            checked: Config.options.dock.hideWhenFullscreen ?? false
            onCheckedChanged: {
                Config.options.dock.hideWhenFullscreen = checked;
            }
        }
        ContentSubsection {
            title: Translation.tr("Dock position")

            ConfigSelectionArray {
                currentValue: Config.options.dock.mode ?? "fixed"
                onSelected: newValue => {
                    Config.options.dock.mode = newValue;
                }
                options: [
                    {
                        displayName: Translation.tr("Fixed"),
                        icon: "dock_to_bottom",
                        value: "fixed"
                    },
                    {
                        displayName: Translation.tr("Floating"),
                        icon: "page_header",
                        value: "floating"
                    }
                ]
            }
        }
        ConfigSwitch {
            buttonIcon: "rounded_corner"
            text: Translation.tr("Flared attached base")
            checked: Config.options.dock.rounded ?? true
            onCheckedChanged: {
                Config.options.dock.rounded = checked;
            }
            StyledToolTip {
                text: Translation.tr("Only affects the fixed dock. Turn this off to keep the top corners rounded while the sides run straight down into the screen edge.")
            }
        }
        ConfigRow {
            uniform: true
            ConfigSpinBox {
                icon: "height"
                text: Translation.tr("Dock height")
                value: Config.options.dock.height
                from: 48
                to: 160
                stepSize: 2
                onValueChanged: Config.options.dock.height = value
            }
            ConfigSpinBox {
                icon: "gesture"
                text: Translation.tr("Reveal edge height")
                value: Config.options.dock.hoverRegionHeight
                from: 1
                to: 40
                stepSize: 1
                onValueChanged: Config.options.dock.hoverRegionHeight = value
            }
        }
        ConfigSwitch {
            buttonIcon: "colors"
            text: Translation.tr("Tint app icons")
            checked: Config.options.dock.monochromeIcons
            onCheckedChanged: {
                Config.options.dock.monochromeIcons = checked;
            }
        }

        ContentSubsection {
            title: Translation.tr("Pinned apps")

            DesktopSettingsPinnedApps {
                value: Config.options.dock.pinnedApps
                onEdited: nextValue => Config.options.dock.pinnedApps = nextValue
            }
        }

        ContentSubsection {
            title: Translation.tr("Ignored apps")

            DesktopSettingsRegexList {
                value: Config.options.dock.ignoredAppRegexes
                onEdited: nextValue => Config.options.dock.ignoredAppRegexes = nextValue
            }
        }
    }

    Loader {
        Layout.fillWidth: true
        source: "LeftSidebarSettingsSection.qml"
    }
    Loader {
        Layout.fillWidth: true
        source: "RightSidebarSettingsSection.qml"
    }
    Loader {
        Layout.fillWidth: true
        source: "CheatSheetSettingsSection.qml"
    }

    ContentSection {
        icon: "lock"
        title: Translation.tr("Lock screen")

        ConfigSwitch {
            buttonIcon: "water_drop"
            text: Translation.tr('Use Hyprlock (instead of Quickshell)')
            checked: Config.options.lock.useHyprlock
            onCheckedChanged: {
                Config.options.lock.useHyprlock = checked;
            }
            StyledToolTip {
                text: Translation.tr("If you want to somehow use fingerprint unlock...")
            }
        }

        ConfigSwitch {
            buttonIcon: "account_circle"
            text: Translation.tr('Launch on startup')
            checked: Config.options.lock.launchOnStartup
            onCheckedChanged: {
                Config.options.lock.launchOnStartup = checked;
            }
        }

        ConfigSwitch {
            buttonIcon: "lock_clock"
            text: Translation.tr("Lock automatically after inactivity")
            checked: Config.options.lock.autoLock
            onClicked: IdleLockConfig.setAutoLockEnabled(!Config.options.lock.autoLock)
        }

        ConfigSpinBox {
            icon: "timer"
            text: Translation.tr("Lock after inactivity (min)")
            enabled: Config.options.lock.autoLock && !Idle.inhibit
            value: IdleLockConfig.lockTimeoutMinutes()
            from: 1
            to: 240
            stepSize: 1
            onValueChanged: {
                IdleLockConfig.setLockTimeout(value);
            }
            StyledToolTip {
                text: Translation.tr("Controls the inactivity timeout before locking. Use the coffee cup (Keep awake) to pause automatic locking.")
            }
        }

        ConfigSwitch {
            buttonIcon: "bedtime"
            text: Translation.tr("Go to sleep after being locked")
            checked: Config.options.lock.sleepWhenLocked
            onClicked: IdleLockConfig.setSleepWhenLockedEnabled(!Config.options.lock.sleepWhenLocked)
        }

        ConfigSpinBox {
            icon: "bedtime"
            text: Translation.tr("Sleep after being locked (min)")
            enabled: Config.options.lock.sleepWhenLocked
            value: IdleLockConfig.sleepAfterLockedMinutes()
            from: 1
            to: 240
            stepSize: 5
            onValueChanged: {
                IdleLockConfig.setSleepAfterLockedTimeout(value);
            }
        }

        ContentSubsection {
            title: Translation.tr("Security")

            ConfigSwitch {
                buttonIcon: "settings_power"
                text: Translation.tr('Require password to power off/restart')
                checked: Config.options.lock.security.requirePasswordToPower
                onCheckedChanged: {
                    Config.options.lock.security.requirePasswordToPower = checked;
                }
                StyledToolTip {
                    text: Translation.tr("Remember that on most devices one can always hold the power button to force shutdown\nThis only makes it a tiny bit harder for accidents to happen")
                }
            }

            ConfigSwitch {
                buttonIcon: "key_vertical"
                text: Translation.tr('Also unlock keyring')
                checked: Config.options.lock.security.unlockKeyring
                onCheckedChanged: {
                    Config.options.lock.security.unlockKeyring = checked;
                }
                StyledToolTip {
                    text: Translation.tr("This is usually safe and needed for your browser and AI sidebar anyway\nMostly useful for those who use lock on startup instead of a display manager that does it (GDM, SDDM, etc.)")
                }
            }
        }

        ContentSubsection {
            title: Translation.tr("Style: general")

            ConfigSwitch {
                buttonIcon: "center_focus_weak"
                text: Translation.tr('Center clock')
                checked: Config.options.lock.centerClock
                onCheckedChanged: {
                    Config.options.lock.centerClock = checked;
                }
            }

            ConfigSwitch {
                buttonIcon: "info"
                text: Translation.tr('Show "Locked" text')
                checked: Config.options.lock.showLockedText
                onCheckedChanged: {
                    Config.options.lock.showLockedText = checked;
                }
            }

            ConfigSwitch {
                buttonIcon: "shapes"
                text: Translation.tr('Use varying shapes for password characters')
                checked: Config.options.lock.materialShapeChars
                onCheckedChanged: {
                    Config.options.lock.materialShapeChars = checked;
                }
            }
        }
        ContentSubsection {
            title: Translation.tr("Style: Blurred")

            ConfigSwitch {
                buttonIcon: "blur_on"
                text: Translation.tr('Enable blur')
                checked: Config.options.lock.blur.enable
                onCheckedChanged: {
                    Config.options.lock.blur.enable = checked;
                }
            }

            ConfigSpinBox {
                icon: "loupe"
                text: Translation.tr("Extra wallpaper zoom (%)")
                value: Math.max(1, Config.options.lock.blur.extraZoom) * 100
                from: 100
                to: 150
                stepSize: 2
                onValueChanged: {
                    Config.options.lock.blur.extraZoom = value / 100;
                }
            }
        }
    }

    ContentSection {
        icon: "notifications"
        title: Translation.tr("Notifications")

        ConfigSpinBox {
            icon: "av_timer"
            text: Translation.tr("Timeout duration (if not defined by notification) (ms)")
            value: Config.options.notifications.timeout
            from: 1000
            to: 60000
            stepSize: 1000
            onValueChanged: {
                Config.options.notifications.timeout = value;
            }
        }
    }

    ContentSection {
        icon: "select_window"
        title: Translation.tr("Overlay: General")

        ConfigSwitch {
            buttonIcon: "high_density"
            text: Translation.tr("Enable opening zoom animation")
            checked: Config.options.overlay.openingZoomAnimation
            onCheckedChanged: {
                Config.options.overlay.openingZoomAnimation = checked;
            }
        }
        ConfigSwitch {
            buttonIcon: "texture"
            text: Translation.tr("Darken screen")
            checked: Config.options.overlay.darkenScreen
            onCheckedChanged: {
                Config.options.overlay.darkenScreen = checked;
            }
        }
    }

    ContentSection {
        icon: "point_scan"
        title: Translation.tr("Overlay: Crosshair")

        MaterialTextField {
            Layout.fillWidth: true
            placeholderText: Translation.tr("Crosshair code (Valorant format)")
            text: Config.options.crosshair.code
            onEditingFinished: Config.options.crosshair.code = text.trim()
        }

        RowLayout {
            StyledText {
                Layout.leftMargin: 10
                color: Appearance.m3colors.m3onSurfaceVariant
                font.pixelSize: Appearance.font.pixelSize.smallie
                text: Translation.tr("Press Super+G to open the overlay and pin the crosshair")
            }
            Item {
                Layout.fillWidth: true
            }
            RippleButtonWithIcon {
                id: editorButton
                buttonRadius: Appearance.rounding.full
                materialIcon: "open_in_new"
                mainText: Translation.tr("Open editor")
                onClicked: {
                    Qt.openUrlExternally(`https://www.vcrdb.net/builder?c=${Config.options.crosshair.code}`);
                }
                StyledToolTip {
                    text: "www.vcrdb.net"
                }
            }
        }
    }

    ContentSection {
        icon: "image"
        title: Translation.tr("Overlay: Floating Image")

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: floatImgRow.implicitHeight + 16
            radius: Appearance.rounding.normal
            color: Appearance.colors.colLayer2

            RowLayout {
                id: floatImgRow
                anchors { fill: parent; leftMargin: 14; rightMargin: 8; topMargin: 8; bottomMargin: 8 }
                spacing: 10

                MaterialSymbol { text: "image"; iconSize: 20; color: Appearance.colors.colOnLayer2 }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    StyledText {
                        text: Translation.tr("Selected image")
                        color: Appearance.colors.colOnLayer2
                    }
                    StyledText {
                        Layout.fillWidth: true
                        elide: Text.ElideMiddle
                        text: root.friendlyPath(Config.options.overlay.floatingImage.imageSource, Translation.tr("No image selected"))
                        font.pixelSize: Appearance.font.pixelSize.small
                        color: Appearance.m3colors.m3onSurfaceVariant
                    }
                }
                RippleButtonWithIcon {
                    visible: (Config.options.overlay.floatingImage.imageSource ?? "").length > 0
                    mainText: ""
                    materialIcon: "close"
                    Accessible.name: Translation.tr("Clear image")
                    onClicked: Config.options.overlay.floatingImage.imageSource = ""
                    StyledToolTip { text: Translation.tr("Clear image") }
                }
                RippleButtonWithIcon {
                    materialIcon: "folder_open"
                    mainText: Translation.tr("Choose image")
                    onClicked: floatingImageDialog.open()
                }
            }
        }
    }

    ContentSection {
        icon: "screenshot_frame_2"
        title: Translation.tr("Region selector (screen snipping/Google Lens)")

        ContentSubsection {
            title: Translation.tr("Hint target regions")
            ConfigRow {
                ConfigSwitch {
                    buttonIcon: "select_window"
                    text: Translation.tr('Windows')
                    checked: Config.options.regionSelector.targetRegions.windows
                    onCheckedChanged: {
                        Config.options.regionSelector.targetRegions.windows = checked;
                    }
                }
                ConfigSwitch {
                    buttonIcon: "right_panel_open"
                    text: Translation.tr('Layers')
                    checked: Config.options.regionSelector.targetRegions.layers
                    onCheckedChanged: {
                        Config.options.regionSelector.targetRegions.layers = checked;
                    }
                }
                ConfigSwitch {
                    buttonIcon: "nearby"
                    text: Translation.tr('Content')
                    checked: Config.options.regionSelector.targetRegions.content
                    onCheckedChanged: {
                        Config.options.regionSelector.targetRegions.content = checked;
                    }
                    StyledToolTip {
                        text: Translation.tr("Could be images or parts of the screen that have some containment.\nMight not always be accurate.\nThis is done with an image processing algorithm run locally and no AI is used.")
                    }
                }
            }
        }
        
        ContentSubsection {
            title: Translation.tr("Google Lens")
            
            ConfigSelectionArray {
                currentValue: Config.options.search.imageSearch.useCircleSelection ? "circle" : "rectangles"
                onSelected: newValue => {
                    Config.options.search.imageSearch.useCircleSelection = (newValue === "circle");
                }
                options: [
                    { icon: "activity_zone", value: "rectangles", displayName: Translation.tr("Rectangular selection") },
                    { icon: "gesture", value: "circle", displayName: Translation.tr("Circle to Search") }
                ]
            }
        }

        ContentSubsection {
            title: Translation.tr("Rectangular selection")

            ConfigSwitch {
                buttonIcon: "point_scan"
                text: Translation.tr("Show aim lines")
                checked: Config.options.regionSelector.rect.showAimLines
                onCheckedChanged: {
                    Config.options.regionSelector.rect.showAimLines = checked;
                }
            }
        }

        ContentSubsection {
            title: Translation.tr("Circle selection")
            
            ConfigSpinBox {
                icon: "eraser_size_3"
                text: Translation.tr("Stroke width")
                value: Config.options.regionSelector.circle.strokeWidth
                from: 1
                to: 20
                stepSize: 1
                onValueChanged: {
                    Config.options.regionSelector.circle.strokeWidth = value;
                }
            }

            ConfigSpinBox {
                icon: "screenshot_frame_2"
                text: Translation.tr("Padding")
                value: Config.options.regionSelector.circle.padding
                from: 0
                to: 100
                stepSize: 5
                onValueChanged: {
                    Config.options.regionSelector.circle.padding = value;
                }
            }
        }
    }

    ContentSection {
        icon: "voting_chip"
        title: Translation.tr("On-screen display")

        ConfigSpinBox {
            icon: "av_timer"
            text: Translation.tr("Timeout (ms)")
            value: Config.options.osd.timeout
            from: 100
            to: 3000
            stepSize: 100
            onValueChanged: {
                Config.options.osd.timeout = value;
            }
        }
    }

    ContentSection {
        icon: "overview_key"
        title: Translation.tr("Overview")

        ConfigSwitch {
            buttonIcon: "check"
            text: Translation.tr("Enable")
            checked: Config.options.overview.enable
            onCheckedChanged: {
                Config.options.overview.enable = checked;
            }
        }
        ConfigSwitch {
            buttonIcon: "center_focus_strong"
            text: Translation.tr("Center icons")
            checked: Config.options.overview.centerIcons
            onCheckedChanged: {
                Config.options.overview.centerIcons = checked;
            }
        }
        ConfigSwitch {
            buttonIcon: "screenshot_monitor"
            text: Translation.tr("Live window previews")
            checked: Config.options.overview.livePreviews
            onCheckedChanged: {
                Config.options.overview.livePreviews = checked;
            }
        }
        ConfigSpinBox {
            icon: "loupe"
            text: Translation.tr("Scale (%)")
            value: Config.options.overview.scale * 100
            from: 1
            to: 100
            stepSize: 1
            onValueChanged: {
                Config.options.overview.scale = value / 100;
            }
        }
        ConfigRow {
            uniform: true
            ConfigSpinBox {
                icon: "splitscreen_bottom"
                text: Translation.tr("Rows")
                value: Config.options.overview.rows
                from: 1
                to: 20
                stepSize: 1
                onValueChanged: {
                    Config.options.overview.rows = value;
                }
            }
            ConfigSpinBox {
                icon: "splitscreen_right"
                text: Translation.tr("Columns")
                value: Config.options.overview.columns
                from: 1
                to: 20
                stepSize: 1
                onValueChanged: {
                    Config.options.overview.columns = value;
                }
            }
        }
        ConfigRow {
            uniform: true
            ConfigSelectionArray {
                currentValue: Config.options.overview.orderRightLeft
                onSelected: newValue => {
                    Config.options.overview.orderRightLeft = newValue
                }
                options: [
                    {
                        displayName: Translation.tr("Left to right"),
                        icon: "arrow_forward",
                        value: 0
                    },
                    {
                        displayName: Translation.tr("Right to left"),
                        icon: "arrow_back",
                        value: 1
                    }
                ]
            }
            ConfigSelectionArray {
                currentValue: Config.options.overview.orderBottomUp
                onSelected: newValue => {
                    Config.options.overview.orderBottomUp = newValue
                }
                options: [
                    {
                        displayName: Translation.tr("Top-down"),
                        icon: "arrow_downward",
                        value: 0
                    },
                    {
                        displayName: Translation.tr("Bottom-up"),
                        icon: "arrow_upward",
                        value: 1
                    }
                ]
            }
        }
    }

    ContentSection {
        icon: "wallpaper_slideshow"
        title: Translation.tr("Wallpaper selector")

        ConfigSwitch {
            buttonIcon: "ad"
            text: Translation.tr('Use system file picker')
            checked: Config.options.wallpaperSelector.useSystemFileDialog
            onCheckedChanged: {
                Config.options.wallpaperSelector.useSystemFileDialog = checked;
            }
        }
    }

    ContentSection {
        icon: "text_format"
        title: Translation.tr("Fonts")
        description: Translation.tr("Choose installed font families for each part of the desktop.")

        Repeater {
            model: root.fontRoles
            delegate: RowLayout {
                id: fontRow
                required property var modelData
                readonly property string currentFont: Config.options.appearance.fonts[modelData.key] || ""
                readonly property var choices: root.fontChoices(currentFont)
                Layout.fillWidth: true
                spacing: 10

                MaterialSymbol {
                    text: fontRow.modelData.icon
                    iconSize: 19
                    color: Appearance.colors.colOnLayer1
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 1
                    StyledText {
                        text: fontRow.modelData.label
                        color: Appearance.colors.colOnLayer1
                    }
                    StyledText {
                        text: fontRow.modelData.hint
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.m3colors.m3onSurfaceVariant
                    }
                }
                StyledComboBox {
                    Layout.preferredWidth: 260
                    model: fontRow.choices
                    currentIndex: Math.max(0, fontRow.choices.indexOf(fontRow.currentFont))
                    onActivated: index => Config.options.appearance.fonts[fontRow.modelData.key] = fontRow.choices[index]
                }
            }
        }
    }

    ContentSection {
        icon: "apps"
        title: Translation.tr("System apps")
        description: Translation.tr("Choose which app opens for each built-in system action.")

        Repeater {
            model: root.systemAppRoles
            delegate: RowLayout {
                id: appRoleRow
                required property var modelData
                readonly property string currentCmd: Config.options.apps[modelData.key] ?? ""
                readonly property int matchIndex: modelData.presets.findIndex(p => p.cmd === currentCmd)
                readonly property var choices: matchIndex >= 0
                    ? modelData.presets
                    : modelData.presets.concat([{ name: Translation.tr("Custom (%1)").arg(currentCmd.split(/\s+/)[0] || "command"), cmd: currentCmd }])
                Layout.fillWidth: true
                spacing: 10

                MaterialSymbol {
                    text: appRoleRow.modelData.icon
                    iconSize: 19
                    color: Appearance.colors.colOnLayer1
                }
                StyledText {
                    Layout.fillWidth: true
                    text: appRoleRow.modelData.label
                    color: Appearance.colors.colOnLayer1
                    elide: Text.ElideRight
                }
                StyledComboBox {
                    Layout.preferredWidth: 280
                    textRole: "name"
                    model: appRoleRow.choices
                    currentIndex: appRoleRow.matchIndex >= 0 ? appRoleRow.matchIndex : appRoleRow.choices.length - 1
                    onActivated: index => Config.options.apps[appRoleRow.modelData.key] = appRoleRow.choices[index].cmd
                }
            }
        }
    }

    ContentSection {
        icon: "rocket_launch"
        title: Translation.tr("Launcher")

        ContentSubsection {
            title: Translation.tr("Pinned apps")

            DesktopSettingsPinnedApps {
                hint: Translation.tr("Choose apps to pin at the top of the launcher. Use the arrows to change their order.")
                value: Config.options.launcher.pinnedApps
                onEdited: nextValue => Config.options.launcher.pinnedApps = nextValue
            }
        }
    }

}

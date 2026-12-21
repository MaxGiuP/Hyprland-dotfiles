pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Templates as T
import QtQuick.Window
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import "../ii/sidebarRight/calendar/agenda_dates.js" as AgendaDates

ContentPage {
    id: root
    forceWidth: true
    baseWidth: 1010
    horizontalContentPadding: width < 530 ? 12 : 20

    property var settingsHost: null
    property bool pageActive: true
    property int dashboardTab: 0
    property string taskDraft: ""
    readonly property color surface: Appearance.m3colors.darkmode
        ? Appearance.colors.colLayer1 : Qt.tint(Appearance.colors.colLayer0, "#d9ffffff")
    readonly property color ink: Appearance.m3colors.m3onSurface
    readonly property color muted: Appearance.m3colors.m3onSurfaceVariant
    readonly property color accent: Appearance.colors.colPrimary
    readonly property var tabs: [
        { id: 0, label: Translation.tr("Overview"), icon: "space_dashboard" },
        { id: 3, label: Translation.tr("Controls"), icon: "tune" },
        { id: 1, label: Translation.tr("Agenda"), icon: "event_upcoming" },
        { id: 2, label: Translation.tr("Inbox"), icon: "all_inbox" }
    ]
    readonly property var shortcuts: [
        "display", "peripherals", "personalisation", "language", "notifications", "sidebar-widgets",
        "apps", "accounts", "accessibility", "privacy", "gaming", "hyprland"
    ].map(key => SettingsCatalog.pages.find(page => page.id === key)).filter(Boolean)

    function navigate(pageId, tab = -1, section = "") {
        const host = settingsHost ?? Window.window
        if (host?.applyNavigation)
            host.applyNavigation(SettingsCatalog.indexOf(pageId), tab, section)
    }

    function dateLabel(item) {
        if (!item.timestamp) return Translation.tr("Any time")
        const allDay = !!(item.allDay || item.dateOnly)
        const date = AgendaDates.displayDate(item.timestamp, allDay)
        const day = date.toDateString() === new Date().toDateString()
            ? Translation.tr("Today") : date.toLocaleString(Translation.locale, "ddd d MMM")
        return allDay ? day : day + " · " + date.toLocaleString(Translation.locale, "HH:mm")
    }

    onDashboardTabChanged: contentY = 0

    component LabelText: StyledText {
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        color: root.ink
        textFormat: Text.PlainText
        elide: Text.ElideRight
        font.weight: Font.Medium
    }

    component Detail: LabelText {
        color: root.muted
        font.pixelSize: Appearance.font.pixelSize.smaller
        font.weight: Font.Normal
    }

    component Heading: RowLayout {
        id: heading
        required property string title
        property string note: ""
        Layout.fillWidth: true
        Layout.topMargin: 8
        Layout.leftMargin: 3
        Layout.rightMargin: 3
        LabelText {
            text: heading.title
            font.pixelSize: Appearance.font.pixelSize.larger
            font.weight: Font.DemiBold
        }
        Detail {
            Layout.fillWidth: false
            Layout.maximumWidth: heading.width * 0.56
            visible: !!heading.note
            text: heading.note
            horizontalAlignment: Text.AlignRight
        }
    }

    component Grid: GridLayout {
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        uniformCellWidths: true
        columnSpacing: 8
        rowSpacing: 8
        columns: width >= 830 ? 3 : width >= 526 ? 2 : 1
    }

    component Action: T.AbstractButton {
        id: button
        property bool active: false
        property color fillColor: root.surface
        property color foreground: active ? Appearance.colors.colOnPrimary : root.ink
        property real corner: 14
        property string detail: ""
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        implicitWidth: implicitContentWidth + leftPadding + rightPadding
        implicitHeight: Math.max(42, implicitContentHeight + topPadding + bottomPadding)
        horizontalPadding: 12
        verticalPadding: 8
        hoverEnabled: true
        focusPolicy: Qt.StrongFocus
        opacity: enabled ? 1 : 0.56
        Accessible.name: text
        Accessible.description: detail
        Keys.onReturnPressed: event => { if (!event.isAutoRepeat) click() }
        Keys.onEnterPressed: event => { if (!event.isAutoRepeat) click() }
        HoverHandler { cursorShape: Qt.PointingHandCursor }
        background: Rectangle {
            radius: button.corner
            color: button.active ? root.accent : button.down ? Appearance.colors.colSecondaryContainer
                : button.hovered ? Appearance.colors.colLayer1Hover : button.fillColor
            border.width: button.visualFocus ? 2 : 0
            border.color: button.active ? Appearance.colors.colOnPrimary : root.accent
            Behavior on color { ColorAnimation { duration: Appearance.reduceMotion ? 0 : 90 } }
        }
    }

    component Link: Action {
        id: link
        required property string symbol
        property bool emphasized: false
        property bool selected: false
        Layout.fillHeight: true
        verticalPadding: 12
        ToolTip.visible: (hovered || visualFocus) && (name.truncated || subtitle.truncated)
        ToolTip.delay: 420
        ToolTip.text: [text, detail].filter(Boolean).join("\n")
        contentItem: RowLayout {
            spacing: 10
            Rectangle {
                Layout.preferredWidth: link.emphasized ? 38 : 24
                Layout.preferredHeight: link.emphasized ? 38 : 24
                radius: 13
                color: link.emphasized ? Appearance.colors.colSecondaryContainer : "transparent"
                scale: link.down ? 0.92 : link.hovered || link.visualFocus ? 1.07 : 1
                Behavior on scale {
                    NumberAnimation { duration: Appearance.reduceMotion ? 0 : 115; easing.type: Easing.OutCubic }
                }
                MaterialSymbol {
                    anchors.centerIn: parent
                    text: link.symbol
                    iconSize: 21
                    color: link.emphasized ? Appearance.colors.colOnSecondaryContainer : root.accent
                }
            }
            ColumnLayout {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                spacing: 2
                LabelText {
                    id: name
                    text: link.text
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    font.weight: Font.DemiBold
                }
                Detail {
                    id: subtitle
                    visible: !!text
                    text: link.detail
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                }
            }
            MaterialSymbol { text: link.selected ? "check_circle" : "chevron_right"; color: link.selected ? root.accent : root.muted; iconSize: 18 }
        }
    }

    component Command: Action {
        id: command
        required property string symbol
        property bool compact: false
        property bool stateful: false
        horizontalPadding: 8
        corner: 13
        Accessible.checkable: stateful
        Accessible.checked: stateful && active
        ToolTip.visible: (hovered || visualFocus) && (compact || label.truncated || !!detail)
        ToolTip.delay: 420
        ToolTip.text: detail || text
        contentItem: Item {
            implicitWidth: body.implicitWidth
            implicitHeight: body.implicitHeight
            RowLayout {
                id: body
                anchors.centerIn: parent
                width: Math.min(parent.width, implicitWidth)
                spacing: 7
                MaterialSymbol {
                    visible: !!command.symbol
                    text: command.symbol
                    iconSize: 19
                    color: command.active ? command.foreground : root.accent
                }
                LabelText {
                    id: label
                    visible: !command.compact
                    text: command.text
                    color: command.foreground
                    font.pixelSize: Appearance.font.pixelSize.small
                    horizontalAlignment: Text.AlignHCenter
                }
            }
        }
    }

    component Record: Rectangle {
        id: record
        required property string symbol
        property bool added: false
        property bool unread: false
        required property string text
        required property string detail
        required property string actionName
        signal addRequested()
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        implicitHeight: recordRow.implicitHeight + 12
        radius: 14
        color: root.surface
        RowLayout {
            id: recordRow
            anchors.fill: parent
            anchors.leftMargin: 12
            anchors.rightMargin: 6
            spacing: 10
            MaterialSymbol { text: record.symbol; iconSize: 20; color: record.unread ? root.accent : root.muted }
            ColumnLayout {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                spacing: 2
                LabelText { text: record.text; font.weight: record.unread ? Font.DemiBold : Font.Medium }
                Detail { text: record.detail }
            }
            Command {
                objectName: record.actionName
                Layout.fillWidth: false
                implicitWidth: 40
                implicitHeight: 40
                fillColor: "transparent"
                symbol: record.added ? "task_alt" : "add_task"
                text: record.added ? Translation.tr("Done") : Translation.tr("Add as task")
                Accessible.description: record.text
                compact: true
                enabled: !record.added
                onClicked: record.addRequested()
            }
        }
    }

    ColumnLayout {
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        spacing: 10

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: tabsGrid.implicitHeight + 8
            radius: 17
            color: Qt.alpha(Appearance.m3colors.m3outline, 0.12)
            Grid {
                id: tabsGrid
                anchors.fill: parent
                anchors.margins: 4
                columns: width < 454 ? 2 : 4
                columnSpacing: 3
                rowSpacing: 3
                Repeater {
                    id: tabButtons
                    model: root.tabs
                    delegate: Command {
                        required property var modelData
                        required property int index
                        objectName: "home_tab_" + modelData.id
                        text: modelData.label
                        symbol: width > 145 ? modelData.icon : ""
                        active: root.dashboardTab === modelData.id
                        fillColor: "transparent"
                        stateful: true
                        implicitHeight: 38
                        onClicked: root.dashboardTab = modelData.id
                        function move(delta) {
                            const item = tabButtons.itemAt((index + delta + tabButtons.count) % tabButtons.count)
                            item.forceActiveFocus(Qt.TabFocusReason)
                            item.click()
                        }
                        Keys.onLeftPressed: move(-1)
                        Keys.onRightPressed: move(1)
                    }
                }
            }
        }

        Heading {
            visible: root.dashboardTab === 0
            title: Translation.tr("At a glance")
            note: width > 520 ? DateTime.longDate + " · " + DateTime.time : DateTime.time
        }

        Grid {
            visible: root.dashboardTab === 0
            columns: width >= 930 ? 4 : width >= 420 ? 2 : 1
            Link {
                objectName: "home_network"
                emphasized: true
                symbol: Network.wifi && Network.wifiEnabled
                    ? (Network.wifiStatus === "connected" ? "wifi" : "signal_wifi_bad")
                    : Network.ethernet ? "lan" : Network.wifiEnabled ? "wifi_find" : "wifi_off"
                text: Translation.tr("Network")
                detail: Network.wifi && Network.wifiEnabled ? (Network.networkName || Translation.tr("Connected"))
                    : Network.ethernet ? Translation.tr("Ethernet connected")
                    : Network.wifiEnabled ? Translation.tr("Not connected") : Translation.tr("Off")
                onClicked: root.navigate("connectivity", 0, "networks")
            }
            Link {
                objectName: "home_bluetooth"
                emphasized: true
                text: Translation.tr("Bluetooth")
                symbol: BluetoothStatus.connected ? "bluetooth_connected" : BluetoothStatus.enabled ? "bluetooth" : "bluetooth_disabled"
                detail: BluetoothStatus.connected ? (BluetoothStatus.firstActiveDevice?.name || Translation.tr("Connected"))
                    : BluetoothStatus.enabled ? Translation.tr("Ready") : Translation.tr("Off")
                onClicked: root.navigate("connectivity", 1, "devices")
            }
            Link {
                objectName: "home_sound"
                emphasized: true
                text: Translation.tr("Audio")
                symbol: Audio.muted ? "volume_off" : "volume_up"
                detail: Audio.currentSinkDisplayName
                onClicked: root.navigate("audio")
            }
            Link {
                objectName: "home_health"
                emphasized: true
                text: Translation.tr("System")
                symbol: SystemHealth.healthy ? "check_circle" : "monitor_heart"
                detail: SystemHealth.healthy ? Translation.tr("Healthy")
                    : SystemHealth.refreshing && !SystemHealth.lastRefresh ? Translation.tr("Checking…") : Translation.tr("Needs attention")
                onClicked: root.navigate("system", 3)
            }
        }

        Heading {
            visible: root.dashboardTab === 3
            title: Translation.tr("Quick controls")
        }
        Grid {
            visible: root.dashboardTab === 0 || root.dashboardTab === 3
            id: switches
            readonly property bool textOnly: columns === 3 && width < 676
            columns: width >= 576 ? 3 : 1
            Command {
                objectName: "home_quiet"
                text: Translation.tr("Do not disturb")
                symbol: switches.textOnly ? "" : Notifications.silent ? "notifications_off" : "notifications"
                stateful: true
                active: Notifications.silent
                onClicked: Notifications.silent = !Notifications.silent
            }
            Command {
                objectName: "home_mic"
                text: Translation.tr("Mute microphone")
                symbol: switches.textOnly ? "" : Audio.micMuted ? "mic_off" : "mic"
                stateful: true
                active: Audio.micMuted
                onClicked: Audio.toggleMicMute()
            }
            Command {
                objectName: "home_awake"
                text: Translation.tr("Keep awake")
                symbol: switches.textOnly ? "" : Idle.inhibit ? "bedtime_off" : "bedtime"
                stateful: true
                active: Idle.inhibit
                onClicked: Idle.toggleInhibit()
            }
        }
        Heading {
            visible: root.dashboardTab === 0
            title: Translation.tr("Common settings")
        }
        Grid {
            visible: root.dashboardTab === 0
            Repeater {
                model: root.shortcuts
                delegate: Link {
                    required property var modelData
                    objectName: "home_" + modelData.id
                    symbol: modelData.icon
                    text: modelData.displayName
                    detail: modelData.description
                    onClicked: root.navigate(modelData.id)
                }
            }
        }
        Loader {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            visible: active
            active: root.pageActive && root.dashboardTab !== 0
            sourceComponent: root.dashboardTab === 3 ? modes : correspondence
        }
    }

    Component {
        id: modes
        ColumnLayout {
            spacing: 10
            Heading { title: Translation.tr("Desktop modes") }
            Grid {
                Repeater {
                    model: DesktopModes.modes
                    delegate: Link {
                        required property var modelData
                        objectName: "home_mode_" + modelData.id
                        text: modelData.name
                        detail: modelData.detail
                        symbol: modelData.icon
                        selected: DesktopModes.currentMode === modelData.id
                        Accessible.checkable: true
                        Accessible.checked: selected
                        fillColor: selected ? Appearance.colors.colSecondaryContainer : root.surface
                        onClicked: DesktopModes.apply(modelData.id)
                    }
                }
            }
        }
    }

    ContentSection {
        icon: "space_dashboard"
        title: Translation.tr("At a glance")
        description: Translation.tr("Current devices and the settings you use most")

        ConfigRow {
            preferredColumns: 3
            collapseWidth: 700
            uniform: true

            HomeStatusButton {
                iconName: Network.wifi && Network.wifiEnabled
                    ? (Network.wifiStatus === "connected" ? "wifi" : "signal_wifi_bad")
                    : Network.ethernet
                        ? "lan"
                        : Network.wifiEnabled ? "wifi_find" : "wifi_off"
                label: Translation.tr("Network")
                value: Network.wifi && Network.wifiEnabled
                    ? (Network.networkName || Translation.tr("Connected"))
                    : Network.ethernet
                        ? Translation.tr("Ethernet connected")
                        : Network.wifiEnabled ? Translation.tr("Not connected") : Translation.tr("Off")
                onClicked: root.navigate("connectivity", 0, "networks")
            }

            HomeStatusButton {
                iconName: BluetoothStatus.connected ? "bluetooth_connected"
                    : BluetoothStatus.enabled ? "bluetooth" : "bluetooth_disabled"
                label: Translation.tr("Bluetooth")
                value: BluetoothStatus.connected
                    ? (BluetoothStatus.firstActiveDevice?.name ?? Translation.tr("Connected"))
                    : BluetoothStatus.enabled ? Translation.tr("Ready") : Translation.tr("Off")
                onClicked: root.navigate("connectivity", 1, "devices")
            }

            HomeStatusButton {
                iconName: Audio.muted ? "volume_off" : "volume_up"
                label: Translation.tr("Audio")
                value: Audio.currentSinkDisplayName
                onClicked: root.navigate("audio")
            }
        }
    }

    ContentSection {
        icon: "apps"
        title: Translation.tr("Common settings")

        GridLayout {
            Layout.fillWidth: true
            columns: width < 600 ? 1 : 2
            columnSpacing: 8
            rowSpacing: 8
            uniformCellWidths: true

            HomeCategoryButton {
                iconName: "mouse"
                label: Translation.tr("Peripherals")
                detail: Translation.tr("Mouse, touchpad and keyboard")
                onClicked: root.navigate("peripherals")
            }

            HomeCategoryButton {
                iconName: "desktop_windows"
                label: Translation.tr("Display")
                detail: Translation.tr("Monitors, brightness and power")
                onClicked: root.navigate("display")
            }

            HomeCategoryButton {
                iconName: "palette"
                label: Translation.tr("Personalisation")
                detail: Translation.tr("Theme, wallpaper and interface")
                onClicked: root.navigate("personalisation")
            }

            HomeCategoryButton {
                iconName: "notifications"
                label: Translation.tr("Notifications & focus")
                detail: Translation.tr("Alerts, history and desktop modes")
                onClicked: root.navigate("notifications")
            }

            HomeCategoryButton {
                iconName: "apps"
                label: Translation.tr("Apps & defaults")
                detail: Translation.tr("Handlers and startup services")
                onClicked: root.navigate("apps")
            }

            HomeCategoryButton {
                iconName: "person"
                label: Translation.tr("Accounts")
                detail: Translation.tr("Profile, mail and sign-in")
                onClicked: root.navigate("accounts")
            }

            HomeCategoryButton {
                iconName: "accessibility_new"
                label: Translation.tr("Accessibility")
                detail: Translation.tr("Sizing, readability and motion")
                onClicked: root.navigate("accessibility")
            }

            HomeCategoryButton {
                iconName: "shield_lock"
                label: Translation.tr("Privacy & security")
                detail: Translation.tr("Policies, permissions and protection")
                onClicked: root.navigate("privacy")
            }

            HomeCategoryButton {
                iconName: "sports_esports"
                label: Translation.tr("Gaming")
                detail: Translation.tr("Modes, performance and tools")
                onClicked: root.navigate("gaming")
            }

            HomeCategoryButton {
                iconName: "system_update"
                label: Translation.tr("System update")
                detail: Translation.tr("Updates and system information")
                onClicked: root.navigate("system")
            }

            HomeCategoryButton {
                iconName: "deployed_code"
                label: Translation.tr("Hyprland")
                detail: Translation.tr("Keybinds, rules and configuration")
                onClicked: root.navigate("hyprland")
            }
        }
    }

    // ── Audio ─────────────────────────────────────────────────────────────
    ContentSection {
        visible: false
        icon: "volume_up"
        title: Translation.tr("Audio output")

        StyledComboBox {
            Layout.fillWidth: true
            buttonIcon: "speaker"
            textRole: "displayName"
            model: root.realOutputDevices.map(d => ({ displayName: Audio.friendlyDeviceName(d) }))
            currentIndex: Math.max(0, root.realOutputDevices.findIndex(d => Audio.isCurrentDefaultSink(d)))
            onActivated: index => Audio.setDefaultSink(root.realOutputDevices[index])
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            RippleButton {
                buttonRadius: Appearance.rounding.full
                implicitWidth: 40; implicitHeight: 40
                onClicked: Audio.toggleMute()
                contentItem: MaterialSymbol {
                    anchors.centerIn: parent
                    text: Audio.sink?.audio?.muted ? "volume_off" : "volume_up"
                    iconSize: 22
                    color: Appearance.colors.colOnLayer1
                }
            }

            StyledSlider {
                Layout.fillWidth: true
                from: 0; to: 1.54
                value: Audio.value
                configuration: StyledSlider.Configuration.M
                usePercentTooltip: false
                tooltipContent: `${Math.round(value * 100)}%`
                onMoved: Audio.setVolume(value)
            }

            StyledText {
                text: `${Math.round(Audio.value * 100)}%`
                color: Appearance.colors.colSubtext
                font.pixelSize: Appearance.font.pixelSize.small
            }
        }
    }

    // ── Wi-Fi ─────────────────────────────────────────────────────────────
    ContentSection {
        visible: false
        icon: Network.wifiEnabled ? "wifi" : "wifi_off"
        title: Translation.tr("Wi-Fi")

        ConfigRow {
            uniform: true

            ConfigSwitch {
                buttonIcon: Network.wifiEnabled ? "wifi" : "wifi_off"
                text: Network.wifiEnabled
                    ? (Network.wifi
                        ? Translation.tr("Connected")
                        : Network.wifiStatus === "connecting"
                            ? Translation.tr("Connecting…")
                            : Translation.tr("On, searching"))
                    : Translation.tr("Off")
                checked: Network.wifiEnabled
                onClicked: Network.toggleWifi()
            }

            RippleButtonWithIcon {
                Layout.fillWidth: true
                materialIcon: Network.wifiScanning ? "radar" : "refresh"
                mainText: Network.wifiScanning ? Translation.tr("Scanning…") : Translation.tr("Scan networks")
                enabled: !Network.wifiScanning && Network.wifiEnabled
                onClicked: Network.rescanWifi()
            }
        }

        Rectangle {
            visible: Network.active !== null && Network.wifi
            Layout.fillWidth: true
            implicitHeight: connRow.implicitHeight + 16
            radius: Appearance.rounding.normal
            color: Appearance.colors.colSecondaryContainer

            RowLayout {
                id: connRow
                anchors { fill: parent; margins: 8 }
                spacing: 8
                MaterialSymbol {
                    text: "check_circle"
                    iconSize: 20
                    color: Appearance.colors.colOnSecondaryContainer
                }
                StyledText {
                    Layout.fillWidth: true
                    text: Network.networkName + (Network.networkStrength > 0 ? " • " + Network.networkStrength + "%" : "")
                    color: Appearance.colors.colOnSecondaryContainer
                    font.weight: Font.Medium
                }
                RippleButton {
                    buttonRadius: Appearance.rounding.full
                    implicitWidth: 90
                    implicitHeight: 28
                    colBackground: Appearance.colors.colLayer2
                    onClicked: Network.disconnectWifiNetwork()
                    contentItem: StyledText {
                        anchors.centerIn: parent
                        text: Translation.tr("Disconnect")
                        color: Appearance.colors.colOnLayer1
                        font.pixelSize: Appearance.font.pixelSize.small
                    }
                }
            }
        }

        Repeater {
            model: Network.friendlyWifiNetworks
            delegate: Rectangle {
                id: netItem
                required property var modelData
                Layout.fillWidth: true
                implicitHeight: netCol.implicitHeight + 16
                radius: Appearance.rounding.normal
                color: modelData.active
                    ? Appearance.colors.colPrimaryContainer
                    : netHover.containsMouse
                        ? Appearance.colors.colLayer1Hover
                        : Appearance.colors.colLayer1

                Behavior on color {
                    animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
                }

                ColumnLayout {
                    id: netCol
                    anchors { fill: parent; margins: 8 }
                    spacing: 4

                    RowLayout {
                        spacing: 8
                        MaterialSymbol {
                            property int s: netItem.modelData?.strength ?? 0
                            text: s > 80 ? "signal_wifi_4_bar"
                                : s > 60 ? "network_wifi_3_bar"
                                : s > 40 ? "network_wifi_2_bar"
                                : s > 20 ? "network_wifi_1_bar"
                                : "signal_wifi_0_bar"
                            iconSize: 20
                            color: netItem.modelData.active ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colOnLayer1
                        }
                        StyledText {
                            Layout.fillWidth: true
                            text: netItem.modelData?.ssid ?? Translation.tr("Unknown")
                            color: netItem.modelData.active ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colOnLayer1
                            font.weight: netItem.modelData.active ? Font.Medium : Font.Normal
                            elide: Text.ElideRight
                        }
                        StyledText {
                            visible: netItem.modelData?.strength > 0
                            text: netItem.modelData?.strength + "%"
                            color: netItem.modelData.active ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colSubtext
                            font.pixelSize: Appearance.font.pixelSize.smaller
                        }
                        MaterialSymbol {
                            visible: !!(netItem.modelData?.isSecure || netItem.modelData?.active)
                            text: netItem.modelData?.active ? "check" : "lock"
                            iconSize: 16
                            color: netItem.modelData.active ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colSubtext
                        }
                    }

                    ColumnLayout {
                        visible: netItem.modelData?.askingPassword ?? false
                        Layout.fillWidth: true
                        spacing: 4
                        MaterialTextField {
                            id: pwField
                            Layout.fillWidth: true
                            placeholderText: Translation.tr("Password")
                            echoMode: TextInput.Password
                            inputMethodHints: Qt.ImhSensitiveData
                            onAccepted: Network.changePassword(netItem.modelData, pwField.text)
                        }
                        RowLayout {
                            Item { Layout.fillWidth: true }
                            DialogButton {
                                buttonText: Translation.tr("Cancel")
                                onClicked: netItem.modelData.askingPassword = false
                            }
                            DialogButton {
                                buttonText: Translation.tr("Connect")
                                onClicked: Network.changePassword(netItem.modelData, pwField.text)
                            }
                        }
                    }
                }

                MouseArea {
                    id: netHover
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    visible: !(netItem.modelData?.askingPassword ?? false)
                    onClicked: Network.connectToWifiNetwork(netItem.modelData)
                }
            }
        }

        StyledText {
            visible: !Network.wifiEnabled || Network.friendlyWifiNetworks.length === 0
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            text: !Network.wifiEnabled ? Translation.tr("Enable Wi-Fi to see networks") : Translation.tr("No networks found — press scan")
            color: Appearance.colors.colSubtext
        }
    }

    // ── Bluetooth ──────────────────────────────────────────────────────────
    ContentSection {
        visible: false
        icon: BluetoothStatus.enabled ? "bluetooth" : "bluetooth_disabled"
        title: Translation.tr("Bluetooth")

        ConfigRow {
            uniform: true

            ConfigSwitch {
                buttonIcon: BluetoothStatus.connected ? "bluetooth_connected"
                    : BluetoothStatus.enabled ? "bluetooth"
                    : "bluetooth_disabled"
                text: BluetoothStatus.connected
                    ? Translation.tr("Connected: %1").arg(BluetoothStatus.firstActiveDevice?.name ?? "")
                    : BluetoothStatus.enabled ? Translation.tr("On, not connected") : Translation.tr("Off")
                checked: BluetoothStatus.enabled
                onClicked: {
                    BluetoothStatus.toggleEnabled()
                }
            }

            RippleButtonWithIcon {
                Layout.fillWidth: true
                materialIcon: "search"
                mainText: (BluetoothStatus.activeAdapter?.discovering ?? false) ? Translation.tr("Scanning…") : Translation.tr("Scan devices")
                enabled: BluetoothStatus.enabled
                onClicked: {
                    BluetoothStatus.toggleDiscovering()
                }
            }
        }

        Repeater {
            model: ScriptModel {
                values: BluetoothStatus.friendlyDeviceList ?? []
            }
            delegate: Rectangle {
                id: btItem
                required property BluetoothDevice modelData
                Layout.fillWidth: true
                implicitHeight: btRow.implicitHeight + 16
                radius: Appearance.rounding.normal
                color: modelData.connected ? Appearance.colors.colPrimaryContainer : Appearance.colors.colLayer1

                Behavior on color {
                    animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
                }

                RowLayout {
                    id: btRow
                    anchors { fill: parent; margins: 8 }
                    spacing: 8

                    MaterialSymbol {
                        text: modelData.connected ? "bluetooth_connected" : "bluetooth"
                        iconSize: 20
                        color: modelData.connected ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colOnLayer1
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2
                        StyledText {
                            text: modelData.name || Translation.tr("Unknown device")
                            color: modelData.connected ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colOnLayer1
                            font.weight: modelData.connected ? Font.Medium : Font.Normal
                        }
                        StyledText {
                            visible: modelData.paired
                            text: {
                                let s = modelData.connected ? Translation.tr("Connected") : Translation.tr("Paired")
                                if (modelData.batteryAvailable) s += " • " + Math.round(modelData.battery * 100) + "%"
                                return s
                            }
                            color: modelData.connected ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
                            font.pixelSize: Appearance.font.pixelSize.smaller
                        }
                    }

                    RippleButton {
                        visible: modelData.paired
                        buttonRadius: Appearance.rounding.full
                        implicitWidth: 90
                        implicitHeight: 28
                        colBackground: modelData.connected ? Appearance.colors.colLayer2 : Appearance.colors.colPrimary
                        onClicked: modelData.connected ? BluetoothStatus.manualDisconnect(modelData) : modelData.connect()
                        contentItem: StyledText {
                            anchors.centerIn: parent
                            text: btItem.modelData.connected ? Translation.tr("Disconnect") : Translation.tr("Connect")
                            color: btItem.modelData.connected ? Appearance.colors.colOnLayer1 : Appearance.colors.colOnPrimary
                            font.pixelSize: Appearance.font.pixelSize.small
                        }
                    }
                }
            }
        }

        StyledText {
            visible: !BluetoothStatus.enabled
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            text: Translation.tr("Enable Bluetooth to see devices")
            color: Appearance.colors.colSubtext
        }

        RippleButtonWithIcon {
            Layout.fillWidth: true
            materialIcon: "settings_bluetooth"
            mainText: Translation.tr("Open full Bluetooth settings")
            onClicked: root.navigate("connectivity", 1, "devices")
        }
    }

    // ── Network tools ──────────────────────────────────────────────────────
    ContentSection {
        visible: false
        icon: "lan"
        title: Translation.tr("Network tools")

        ConfigRow {
            uniform: true

            RippleButtonWithIcon {
                Layout.fillWidth: true
                materialIcon: "settings_ethernet"
                mainText: Translation.tr("Ethernet settings")
                onClicked: root.navigate("connectivity", 0, "overview")
            }

            RippleButtonWithIcon {
                Layout.fillWidth: true
                materialIcon: "open_in_browser"
                mainText: Translation.tr("Portal / captive login")
                onClicked: Network.openPublicWifiPortal()
            }
        }
    }

    component HomeStatusButton: RippleButton {
        id: statusButton
        required property string iconName
        required property string label
        required property string value

        Layout.fillWidth: true
        implicitHeight: 72
        buttonRadius: Appearance.rounding.small
        colBackground: Appearance.colors.colLayer1
        colBackgroundHover: Appearance.colors.colLayer1Hover

        contentItem: RowLayout {
            spacing: 10

            Rectangle {
                Layout.preferredWidth: 36
                Layout.preferredHeight: 36
                radius: Appearance.rounding.small
                color: Appearance.colors.colSecondaryContainer

                MaterialSymbol {
                    anchors.centerIn: parent
                    text: statusButton.iconName
                    iconSize: 20
                    fill: 1
                    color: Appearance.colors.colOnSecondaryContainer
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 1

                StyledText {
                    Layout.fillWidth: true
                    text: statusButton.label
                    color: Appearance.colors.colSubtext
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    elide: Text.ElideRight
                }

                StyledText {
                    Layout.fillWidth: true
                    text: statusButton.value
                    color: Appearance.colors.colOnLayer1
                    font.weight: Font.Medium
                    elide: Text.ElideRight
                }
            }

            MaterialSymbol {
                text: "chevron_right"
                iconSize: 18
                color: Appearance.colors.colSubtext
            }
        }
    }

    component HomeCategoryButton: RippleButton {
        id: categoryButton
        required property string iconName
        required property string label
        required property string detail

        Layout.fillWidth: true
        implicitHeight: 58
        buttonRadius: Appearance.rounding.small
        colBackground: Appearance.colors.colLayer1
        colBackgroundHover: Appearance.colors.colLayer1Hover

        contentItem: RowLayout {
            spacing: 10

            MaterialSymbol {
                text: categoryButton.iconName
                iconSize: 21
                fill: 1
                color: Appearance.colors.colOnSecondaryContainer
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 1

                StyledText {
                    Layout.fillWidth: true
                    text: categoryButton.label
                    color: Appearance.colors.colOnLayer1
                    font.weight: Font.Medium
                    elide: Text.ElideRight
                }

                StyledText {
                    Layout.fillWidth: true
                    text: categoryButton.detail
                    color: Appearance.colors.colSubtext
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    elide: Text.ElideRight
                }
            }

            MaterialSymbol {
                text: "chevron_right"
                iconSize: 18
                color: Appearance.colors.colSubtext
            }
        }
    }

    component DashboardPanel: Rectangle {
        id: dashboardPanel
        required property string title
        required property string iconName
        default property alias panelContent: panelColumn.data

        Layout.fillWidth: true
        Layout.alignment: Qt.AlignTop
        implicitHeight: panelColumn.implicitHeight + 20
        radius: Appearance.rounding.normal
        color: Appearance.colors.colLayer1
        border.width: 1
        border.color: Appearance.colors.colOutlineVariant

        ColumnLayout {
            id: records
            readonly property bool inbox: root.dashboardTab === 2
            spacing: 8
            Grid {
                columns: width >= (records.inbox ? 820 : 608) ? (records.inbox ? 4 : 3) : width >= 430 ? 2 : 1
                Command {
                    text: records.inbox ? Translation.tr("Open mail") : Translation.tr("Open calendar")
                    symbol: records.inbox ? "mail" : "calendar_month"
                    onClicked: records.inbox ? UnifiedAgenda.openMail() : UnifiedAgenda.openCalendar()
                }
                Command {
                    visible: records.inbox
                    text: Translation.tr("Compose")
                    symbol: "edit"
                    onClicked: UnifiedAgenda.openCompose()
                }
                Command {
                    text: Translation.tr("Connected accounts")
                    symbol: "manage_accounts"
                    onClicked: root.navigate("accounts")
                }
                Command {
                    text: Translation.tr("Refresh all")
                    symbol: "refresh"
                    enabled: !UnifiedAgenda.loading
                    onClicked: UnifiedAgenda.refresh()
                }
            }

            Heading {
                title: records.inbox ? Translation.tr("Inbox") : Translation.tr("Events")
                note: records.inbox ? Translation.tr("%1 unread").arg(UnifiedAgenda.unreadCount)
                    : Translation.tr("%1 days").arg(UnifiedAgenda.upcomingDays)
            }
            Repeater {
                model: records.inbox ? UnifiedAgenda.recentMail.slice(0,10) : UnifiedAgenda.upcomingEvents.slice(0,7)
                delegate: Record {
                    required property var modelData
                    actionName: records.inbox ? "home_mailRow" : "home_eventRow"
                    text: modelData.title
                    symbol: !records.inbox ? "event" : modelData.starred ? "star" : modelData.read ? "mail" : "mark_email_unread"
                    unread: records.inbox && !modelData.read
                    detail: [records.inbox ? modelData.author || modelData.provider : "", root.dateLabel(modelData), modelData.account].filter(Boolean).join(" · ")
                    added: UnifiedAgenda.hasTaskForExternalId(records.inbox
                        ? "mail:" + modelData.accountId + ":" + modelData.id : "event:" + modelData.externalId)
                    onAddRequested: records.inbox ? UnifiedAgenda.addMailAsTask(modelData) : UnifiedAgenda.addEventAsTask(modelData)
                }
            }
            Detail {
                visible: (records.inbox ? UnifiedAgenda.recentMail : UnifiedAgenda.upcomingEvents).length === 0
                text: UnifiedAgenda.loading ? Translation.tr("Refreshing agenda…")
                    : UnifiedAgenda.mailError ? Translation.tr("QuickMail is unavailable.")
                    : records.inbox ? Translation.tr("No indexed messages") : Translation.tr("No upcoming events")
                wrapMode: Text.Wrap
            }
            Heading {
                visible: !records.inbox
                title: Translation.tr("Tasks")
                note: Translation.tr("%1 open").arg(UnifiedAgenda.openLocalTaskCount + UnifiedAgenda.openRemoteTaskCount)
            }
            RowLayout {
                visible: !records.inbox
                Layout.fillWidth: true
                MaterialTextField {
                    id: input
                    objectName: "home_quickTask"
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    placeholderText: Translation.tr("Add a task…")
                    text: root.taskDraft
                    onTextChanged: if (root.taskDraft !== text) root.taskDraft = text
                    onAccepted: submit()
                    function submit() {
                        if (!text.trim()) return
                        Todo.addTask(text.trim())
                        clear()
                    }
                }
                Command {
                    Layout.fillWidth: false
                    symbol: "add"
                    text: Translation.tr("Add")
                    compact: records.width < 430
                    enabled: !!input.text.trim()
                    onClicked: input.submit()
                }
            }
            Repeater {
                model: records.inbox ? [] : UnifiedAgenda.agendaItems.filter(item => item.kind === "task").slice(0,7)
                delegate: Rectangle {
                    id: task
                    required property var modelData
                    Layout.fillWidth: true
                    implicitHeight: taskRow.implicitHeight + 20
                    radius: 14
                    color: root.surface
                    RowLayout {
                        id: taskRow
                        anchors.fill: parent
                        anchors.margins: 10
                        spacing: 10
                        MaterialSymbol { text: "check_box_outline_blank"; color: root.muted; iconSize: 19 }
                        LabelText { text: task.modelData.title }
                        Detail { Layout.fillWidth: false; Layout.maximumWidth: task.width * 0.4; text: root.dateLabel(task.modelData) }
                    }
                }
            }
        }
    }
}

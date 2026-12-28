import qs.modules.common
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland

Item {
    id: root

    property int currentTab: 0
    readonly property bool healthVisible: visible && currentTab === 0
    readonly property bool healthReady: SystemHealth.lastRefresh > 0
    readonly property string healthSummary: SystemHealth.snapshotError ? Translation.tr("Refresh failed")
        : !healthReady ? Translation.tr("Checking…")
        : SystemHealth.failedScopes < 2 ? Translation.tr("Incomplete service report")
        : SystemHealth.healthy ? Translation.tr("System healthy") : Translation.tr("Attention needed")

    Timer {
        running: root.healthVisible
        repeat: true
        triggeredOnStart: true
        interval: 60000
        onTriggered: if (Date.now() - SystemHealth.lastRefresh > 5000) SystemHealth.refresh()
    }
    onHealthVisibleChanged: {
        if (healthVisible) {
            ResourceUsage.setConsumerDemand(root, true, ["resources"])
            SystemMetrics.setConsumerDemand(root, true, ["gpu", "network"])
        } else {
            ResourceUsage.releaseConsumer(root)
            SystemMetrics.releaseConsumer(root)
        }
    }
    Component.onDestruction: {
        ResourceUsage.releaseConsumer(root)
        SystemMetrics.releaseConsumer(root)
    }
    readonly property var tabs: [
        { name: Translation.tr("Today"), icon: "today" },
        { name: Translation.tr("Modes"), icon: "tune" },
        { name: Translation.tr("Workspaces"), icon: "grid_view" },
        { name: Translation.tr("Privacy"), icon: "shield_lock" },
        { name: Translation.tr("Widgets"), icon: "widgets" }
    ]

    function serviceStatusLabel(status) {
        switch (status) {
        case "active": return Translation.tr("Active");
        case "inactive": return Translation.tr("Inactive");
        case "failed": return Translation.tr("Failed");
        default: return status;
        }
    }

    component MetricCard: Rectangle {
        id: card
        property real percent: -1
        property string iconName: "info"
        property string label: ""
        property string value: ""
        property color accent: Appearance.colors.colPrimary
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        implicitHeight: 86
        radius: Appearance.rounding.normal
        color: Appearance.colors.colLayer1
        border.width: 1
        border.color: Appearance.colors.colOutlineVariant

        RowLayout {
            anchors.fill: parent
            anchors.margins: 12
            anchors.bottomMargin: card.percent >= 0 ? 20 : 12
            spacing: 10

            MaterialSymbol { text: card.iconName; iconSize: 26; color: card.accent }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2
                Layout.minimumWidth: 0
                StyledText { Layout.fillWidth: true; Layout.minimumWidth: 0; elide: Text.ElideRight; text: card.label; color: Appearance.colors.colSubtext; font.pixelSize: Appearance.font.pixelSize.small }
                StyledText { Layout.fillWidth: true; Layout.minimumWidth: 0; text: card.value; color: Appearance.colors.colOnLayer1; font.weight: Font.DemiBold; elide: Text.ElideRight }
            }
        }
        Rectangle {
            visible: card.percent >= 0
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 14 }
            color: Appearance.colors.colLayer3Base
            height: 4
            radius: 2
            Rectangle {
                color: card.accent
                height: parent.height
                radius: parent.radius
                width: parent.width * Math.max(0, Math.min(100, card.percent)) / 100
                Behavior on width {
                    enabled: !Appearance.reduceMotion && root.healthVisible
                    NumberAnimation { duration: 160; easing.type: Easing.OutCubic }
                }
            }
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 10

        SecondaryTabBar {
            id: tabBar
            Layout.fillWidth: true
            currentIndex: root.currentTab
            onCurrentIndexChanged: root.currentTab = currentIndex

            Repeater {
                model: root.tabs
                delegate: SecondaryTabButton {
                    required property var modelData
                    buttonIcon: modelData.icon
                    buttonText: modelData.name
                }
            }
        }

        SwipeView {
            id: pages
            Layout.fillWidth: true
            Layout.fillHeight: true
            currentIndex: root.currentTab
            onCurrentIndexChanged: root.currentTab = currentIndex
            clip: true

            // Today: a compact daily dashboard plus health overview.
            Item {
                StyledFlickable {
                    anchors.fill: parent
                    contentHeight: todayColumn.implicitHeight + 24
                    clip: true

                    ColumnLayout {
                        id: todayColumn
                        width: parent.width
                        anchors.margins: 12
                        spacing: 12

                        RowLayout {
                            Layout.fillWidth: true
                            ColumnLayout {
                                Layout.fillWidth: true
                                StyledText { text: DateTime.time; font.pixelSize: Appearance.font.pixelSize.massive; font.weight: Font.DemiBold; color: Appearance.colors.colOnLayer0 }
                                StyledText { text: DateTime.longDate; color: Appearance.colors.colSubtext }
                            }
                            Rectangle {
                                radius: Appearance.rounding.full
                                color: SystemHealth.healthy ? Appearance.colors.colPrimaryContainer : Appearance.colors.colErrorContainer
                                implicitWidth: healthLabel.implicitWidth + 24
                                implicitHeight: healthLabel.implicitHeight + 12
                                StyledText {
                                    id: healthLabel
                                    anchors.centerIn: parent
                                    text: root.healthSummary
                                    color: SystemHealth.healthy ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colOnErrorContainer
                                }
                            }
                        }

                        GridLayout {
                            Layout.fillWidth: true
                            columns: width < 500 ? 1 : width < 780 ? 2 : width < 950 ? 3 : 4
                            uniformCellWidths: true
                            columnSpacing: 10
                            rowSpacing: 10
                            MetricCard {
                                iconName: "developer_board"; label: "CPU"
                                percent: Math.round(ResourceUsage.cpuUsage * 100)
                                value: percent + "%"
                            }
                            MetricCard {
                                iconName: "memory"; label: Translation.tr("Memory")
                                percent: Math.round(ResourceUsage.memoryUsedPercentage * 100)
                                value: percent + "%  ·  " + (ResourceUsage.memoryUsed / 1048576).toFixed(1) + " GiB"
                            }
                            MetricCard {
                                iconName: "thermostat"; label: Translation.tr("CPU temperature")
                                value: SystemHealth.temperature > 0 ? SystemHealth.temperature + " °C" : "—"
                                accent: SystemHealth.temperature >= 85 ? Appearance.colors.colError : Appearance.colors.colPrimary
                            }
                            MetricCard {
                                iconName: "hard_drive"; label: Translation.tr("Root disk")
                                percent: SystemHealth.diskFreeBytes >= 0 ? SystemHealth.diskPercent : -1
                                value: percent >= 0 ? Translation.tr("%1 GiB free").arg((SystemHealth.diskFreeBytes / 1073741824).toFixed(1)) + "  ·  " + percent + "%" : "—"
                                accent: percent >= 90 ? Appearance.colors.colError : Appearance.colors.colPrimary
                            }
                            MetricCard {
                                iconName: "jamboard_kiosk"; label: "GPU"
                                percent: SystemMetrics.gpuAvailable ? SystemMetrics.gpuUtil : -1
                                value: percent >= 0 ? percent + "%" : "—"
                            }
                            MetricCard {
                                iconName: "memory"; label: "VRAM"
                                percent: SystemMetrics.gpuAvailable ? SystemMetrics.vramPercent : -1
                                value: percent >= 0 ? percent + "%  ·  " + (SystemMetrics.vramUsedMB / 1024).toFixed(1) + " GiB" : "—"
                            }
                            MetricCard {
                                iconName: "thermostat"; label: Translation.tr("GPU temperature")
                                value: SystemMetrics.gpuAvailable && SystemMetrics.gpuTemperature >= 0 ? SystemMetrics.gpuTemperature + " °C" : "—"
                                accent: SystemMetrics.gpuTemperature >= 85 ? Appearance.colors.colError : Appearance.colors.colPrimary
                            }
                            MetricCard {
                                iconName: "monitor_heart"; label: Translation.tr("Services")
                                value: SystemHealth.failedScopes === 2 ? Translation.tr("%1 unhealthy").arg(SystemHealth.unhealthyServices) : "—"
                                accent: SystemHealth.unhealthyServices ? Appearance.colors.colError : Appearance.colors.colPrimary
                            }
                            MetricCard { iconName: "network_check"; label: Translation.tr("Network"); value: `↓ ${SystemMetrics.netDisplayDown.toFixed(1)} ↑ ${SystemMetrics.netDisplayUp.toFixed(1)} ${SystemMetrics.netDisplayUnit}` }
                            MetricCard { iconName: "system_update"; label: Translation.tr("Updates"); value: !Updates.available ? "—" : Updates.checking ? Translation.tr("Checking…") : Translation.tr("%1 available").arg(Updates.count) }
                            MetricCard {
                                iconName: "swap_vert"; label: Translation.tr("Swap")
                                percent: ResourceUsage.swapTotal > 1 ? Math.round(ResourceUsage.swapUsedPercentage * 100) : -1
                                value: percent >= 0 ? percent + "%  ·  " + (ResourceUsage.swapUsed / 1048576).toFixed(1) + " GiB" : "—"
                            }
                            MetricCard { iconName: "event_note"; label: Translation.tr("Agenda & mail"); value: Translation.tr("%1 tasks • %2 unread").arg(UnifiedAgenda.openLocalTaskCount + UnifiedAgenda.openRemoteTaskCount).arg(UnifiedAgenda.unreadCount) }
                        }

                        ContentSection {
                            Layout.fillWidth: true
                            icon: "monitor_heart"
                            title: Translation.tr("Shell health")
                            description: Translation.tr("%1 warnings this boot • %2 crashes").arg(SystemHealth.warningCount).arg(SystemHealth.crashCount)

                            Repeater {
                                model: Object.keys(SystemHealth.services).sort((a, b) => Number(SystemHealth.services[a] === "active") - Number(SystemHealth.services[b] === "active"))
                                delegate: RowLayout {
                                    required property string modelData
                                    Layout.fillWidth: true
                                    MaterialSymbol { text: SystemHealth.services[modelData] === "active" ? "check_circle" : "error"; color: SystemHealth.services[modelData] === "active" ? Appearance.colors.colPrimary : Appearance.colors.colError }
                                    StyledText { Layout.fillWidth: true; Layout.minimumWidth: 0; textFormat: Text.PlainText; elide: Text.ElideMiddle; text: modelData.replace(/\.service$/, ""); color: Appearance.colors.colOnLayer1 }
                                    StyledText { text: root.serviceStatusLabel(SystemHealth.services[modelData]); color: Appearance.colors.colSubtext }
                                }
                            }

                            ConfigRow {
                                uniform: true
                                RippleButtonWithIcon { Layout.fillWidth: true; materialIcon: "refresh"; enabled: !SystemHealth.refreshing; mainText: SystemHealth.refreshing ? Translation.tr("Checking…") : Translation.tr("Refresh"); onClicked: { SystemHealth.refresh(); SystemMetrics.requestGpuRefresh() } }
                                RippleButtonWithIcon { Layout.fillWidth: true; materialIcon: "restart_alt"; mainText: Translation.tr("Restart bridges"); onClicked: SystemHealth.restartBridges() }
                                RippleButtonWithIcon { Layout.fillWidth: true; materialIcon: "terminal"; mainText: Translation.tr("Live logs"); onClicked: SystemHealth.openLogs() }
                            }
                        }

                        ContentSection {
                            Layout.fillWidth: true
                            icon: "task_alt"
                            title: Translation.tr("Next up")
                            Repeater {
                                model: UnifiedAgenda.agendaItems.slice(0, 5)
                                delegate: RowLayout {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    MaterialSymbol { text: modelData.kind === "event" ? "event" : "radio_button_unchecked"; color: Appearance.colors.colPrimary }
                                    StyledText { Layout.fillWidth: true; text: modelData.title; color: Appearance.colors.colOnLayer1; elide: Text.ElideRight }
                                    StyledText { visible: modelData.account.length > 0; text: modelData.account; color: Appearance.colors.colSubtext; font.pixelSize: Appearance.font.pixelSize.smaller }
                                }
                            }
                            StyledText { visible: UnifiedAgenda.agendaItems.length === 0; text: Translation.tr("Nothing pending."); color: Appearance.colors.colSubtext }
                        }
                    }
                }
            }

            // Desktop scenes and audio routing presets.
            Item {
                StyledFlickable {
                    anchors.fill: parent
                    contentHeight: modesColumn.implicitHeight + 24
                    clip: true
                    ColumnLayout {
                        id: modesColumn
                        width: parent.width
                        spacing: 12

                        ContentSection {
                            Layout.fillWidth: true
                            icon: "tune"
                            title: Translation.tr("Desktop modes")
                            description: Translation.tr("Switch power, interruption, idle and shell behaviour together")
                            GridLayout {
                                Layout.fillWidth: true
                                columns: width < 650 ? 1 : 2
                                columnSpacing: 8
                                rowSpacing: 8
                                Repeater {
                                    model: DesktopModes.modes
                                    delegate: RippleButtonWithIcon {
                                        required property var modelData
                                        Layout.fillWidth: true
                                        materialIcon: modelData.icon
                                        mainText: modelData.name
                                        toggled: DesktopModes.currentMode === modelData.id
                                        onClicked: DesktopModes.apply(modelData.id)
                                    }
                                }
                            }
                        }

                        ContentSection {
                            Layout.fillWidth: true
                            icon: "speaker_group"
                            title: Translation.tr("Audio scenes")
                            description: Translation.tr("Current output: %1").arg(Audio.currentSinkDisplayName)
                            ConfigRow {
                                uniform: true
                                Repeater {
                                    model: AudioScenes.scenes
                                    delegate: RippleButtonWithIcon {
                                        required property var modelData
                                        Layout.fillWidth: true
                                        materialIcon: modelData.icon
                                        mainText: modelData.name
                                        toggled: AudioScenes.lastScene === modelData.id
                                        onClicked: AudioScenes.apply(modelData.id)
                                    }
                                }
                            }
                            StyledText { visible: AudioScenes.lastError.length > 0; text: AudioScenes.lastError; color: Appearance.colors.colError }
                        }
                    }
                }
            }

            // The 30 persistent workspaces grouped into their monitor banks.
            Item {
                StyledFlickable {
                    anchors.fill: parent
                    contentHeight: atlasColumn.implicitHeight + 24
                    clip: true
                    ColumnLayout {
                        id: atlasColumn
                        width: parent.width
                        spacing: 12
                        StyledText { text: Translation.tr("Workspace atlas"); font.pixelSize: Appearance.font.pixelSize.huge; font.weight: Font.DemiBold; color: Appearance.colors.colOnLayer0 }
                        StyledText { text: Translation.tr("Your persistent workspaces are grouped by display bank. Click one to switch."); color: Appearance.colors.colSubtext }

                        Repeater {
                            model: {
                                const screens = Quickshell.screens ?? [];
                                if (screens.length === 0)
                                    return [{ name: Translation.tr("Primary"), start: 1 }];
                                return screens.map((s, idx) => {
                                    const label = idx === 0
                                        ? Translation.tr("Primary")
                                        : (idx === 1 ? Translation.tr("Secondary") : Translation.tr("Display %1").arg(idx + 1));
                                    return {
                                        name: `${label} • ${s.name}`,
                                        start: idx * 10 + 1,
                                        isTv: HyprlandData.monitorShowsTvSpecialWorkspace(s.name)
                                    };
                                });
                            }
                            delegate: ContentSection {
                                required property var modelData
                                Layout.fillWidth: true
                                icon: modelData.isTv ? "tv" : "desktop_windows"
                                title: modelData.name
                                GridLayout {
                                    Layout.fillWidth: true
                                    columns: 5
                                    columnSpacing: 8
                                    rowSpacing: 8
                                    Repeater {
                                        model: 10
                                        delegate: RippleButton {
                                            required property int index
                                            readonly property int workspaceId: parent.parent.parent.modelData.start + index
                                            Layout.fillWidth: true
                                            implicitHeight: 60
                                            buttonRadius: Appearance.rounding.normal
                                            colBackground: HyprlandData.activeWorkspace?.id === workspaceId ? Appearance.colors.colPrimaryContainer : Appearance.colors.colLayer1
                                            onClicked: Hyprland.dispatch(`workspace ${workspaceId}`)
                                            contentItem: ColumnLayout {
                                                anchors.centerIn: parent
                                                StyledText { Layout.alignment: Qt.AlignHCenter; text: parent.parent.workspaceId; font.weight: Font.DemiBold; color: Appearance.colors.colOnLayer1 }
                                                StyledText { Layout.alignment: Qt.AlignHCenter; text: Translation.tr("%1 windows").arg(HyprlandData.hyprlandClientsForWorkspace(parent.parent.workspaceId).length); font.pixelSize: Appearance.font.pixelSize.smaller; color: Appearance.colors.colSubtext }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            Item {
                StyledFlickable {
                    anchors.fill: parent
                    contentHeight: privacyColumn.implicitHeight + 24
                    clip: true
                    ColumnLayout {
                        id: privacyColumn
                        width: parent.width
                        spacing: 12

                        ContentSection {
                            Layout.fillWidth: true
                            icon: "shield_lock"
                            title: Translation.tr("Privacy dashboard")
                            GridLayout {
                                Layout.fillWidth: true
                                columns: 2
                                columnSpacing: 10
                                rowSpacing: 10
                                MetricCard { iconName: Privacy.screenSharing ? "screen_share" : "stop_screen_share"; label: Translation.tr("Screen sharing"); value: Privacy.screenSharing ? Translation.tr("Active") : Translation.tr("Inactive"); accent: Privacy.screenSharing ? Appearance.colors.colError : Appearance.colors.colPrimary }
                                MetricCard { iconName: Privacy.micActive ? "mic" : "mic_off"; label: Translation.tr("Microphone use"); value: Privacy.micActive ? Translation.tr("In use") : Translation.tr("Idle"); accent: Privacy.micActive ? Appearance.colors.colError : Appearance.colors.colPrimary }
                            }
                            ConfigRow {
                                uniform: true
                                ConfigSwitch { Layout.fillWidth: true; buttonIcon: Audio.micMuted ? "mic_off" : "mic"; text: Translation.tr("Mute microphone"); checked: Audio.micMuted; onClicked: Audio.toggleMicMute() }
                                ConfigSwitch { Layout.fillWidth: true; buttonIcon: Notifications.silent ? "notifications_off" : "notifications"; text: Translation.tr("Do not disturb"); checked: Notifications.silent; onClicked: Notifications.silent = !Notifications.silent }
                                ConfigSwitch { Layout.fillWidth: true; buttonIcon: Idle.inhibit ? "bedtime_off" : "bedtime"; text: Translation.tr("Keep awake"); checked: Idle.inhibit; onClicked: Idle.toggleInhibit() }
                            }
                        }
                    }
                }
            }

            Item {
                StyledFlickable {
                    anchors.fill: parent
                    contentHeight: widgetColumn.implicitHeight + 24
                    clip: true
                    ColumnLayout {
                        id: widgetColumn
                        width: parent.width
                        spacing: 12
                        ContentSection {
                            Layout.fillWidth: true
                            icon: "widgets"
                            title: Translation.tr("Widget studio")
                            description: Translation.tr("Compose the desktop without opening the full settings app")
                            ConfigRow {
                                uniform: true
                                ConfigSwitch { Layout.fillWidth: true; buttonIcon: "schedule"; text: Translation.tr("Desktop clock"); checked: Config.options.background.widgets.clock.enable; onClicked: Config.options.background.widgets.clock.enable = !Config.options.background.widgets.clock.enable }
                                ConfigSwitch { Layout.fillWidth: true; buttonIcon: "partly_cloudy_day"; text: Translation.tr("Desktop weather"); checked: Config.options.background.widgets.weather.enable; onClicked: Config.options.background.widgets.weather.enable = !Config.options.background.widgets.weather.enable }
                                ConfigSwitch { Layout.fillWidth: true; buttonIcon: "wb_cloudy"; text: Translation.tr("Bar weather"); checked: Config.options.bar.weather.enable; onClicked: Config.options.bar.weather.enable = !Config.options.bar.weather.enable }
                                ConfigSwitch { Layout.fillWidth: true; buttonIcon: "dock_to_bottom"; text: Translation.tr("Dock"); checked: Config.options.dock.enable; onClicked: Config.options.dock.enable = !Config.options.dock.enable }
                            }
                            ConfigRow {
                                uniform: true
                                RippleButtonWithIcon { Layout.fillWidth: true; materialIcon: "schedule"; mainText: Translation.tr("Cookie clock"); toggled: Config.options.background.widgets.clock.style === "cookie"; onClicked: Config.options.background.widgets.clock.style = "cookie" }
                                RippleButtonWithIcon { Layout.fillWidth: true; materialIcon: "digital_out_of_home"; mainText: Translation.tr("Digital clock"); toggled: Config.options.background.widgets.clock.style === "digital"; onClicked: Config.options.background.widgets.clock.style = "digital" }
                                RippleButtonWithIcon { Layout.fillWidth: true; materialIcon: "settings"; mainText: Translation.tr("Full settings"); onClicked: Quickshell.execDetached(["qs", "-p", `${Directories.shellConfigPath}/settings.qml`]) }
                            }
                        }
                    }
                }
            }
        }
    }
}

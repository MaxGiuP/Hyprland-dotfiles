import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import QtQuick.Controls.Material as MaterialStyle
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import "../../services" as Services

Pane {
    id: root
    padding: 0
    background: null
    palette.window: Appearance.colors.colLayer0
    palette.windowText: Appearance.colors.colOnLayer0
    palette.base: Appearance.colors.colLayer1
    palette.alternateBase: Appearance.colors.colLayer0
    palette.text: Appearance.colors.colOnLayer1
    palette.button: Appearance.colors.colLayer1
    palette.buttonText: Appearance.colors.colOnLayer1
    palette.highlight: Appearance.colors.colPrimary
    palette.highlightedText: Appearance.colors.colOnPrimary
    palette.toolTipBase: Appearance.colors.colLayer1
    palette.toolTipText: Appearance.colors.colOnLayer1
    palette.light: Appearance.colors.colLayer1
    palette.midlight: Appearance.colors.colLayer1
    palette.mid: Appearance.colors.colOutline
    palette.dark: Appearance.colors.colOutline
    palette.shadow: Appearance.colors.colOutline
    palette.placeholderText: Appearance.m3colors.m3onSurfaceVariant
    palette.disabled.text: Appearance.m3colors.m3onSurfaceVariant
    palette.disabled.buttonText: Appearance.m3colors.m3onSurfaceVariant
    palette.disabled.windowText: Appearance.m3colors.m3onSurfaceVariant

    property bool panelActive: true
    property int currentSubTab: 0
    property var settingsHost: null
    property alias controller: tools
    readonly property alias contextMenu: processContextMenu
    readonly property bool confirmationOpen: confirmDialog.opened
    readonly property bool reduceMotion: Config.options.accessibility.reduceMotion
    readonly property real textScale: Appearance.accessibilityTextScale ?? 1

    MaterialStyle.Material.theme: Appearance.m3colors.darkmode ? MaterialStyle.Material.Dark : MaterialStyle.Material.Light
    MaterialStyle.Material.accent: Appearance.colors.colPrimary
    MaterialStyle.Material.background: Appearance.colors.colLayer0
    MaterialStyle.Material.foreground: Appearance.colors.colOnLayer0

    function applySubTab(subTab, sectionId = "") { currentSubTab = Math.max(0, Math.min(2, subTab)) }
    function _syncResourceDemand() {
        if (typeof ResourceUsage !== "undefined" && ResourceUsage && typeof ResourceUsage.setConsumerDemand === "function")
            ResourceUsage.setConsumerDemand(root, root.visible && root.panelActive, ["resources"])
    }
    onVisibleChanged: root._syncResourceDemand()
    onPanelActiveChanged: root._syncResourceDemand()
    Component.onCompleted: root._syncResourceDemand()
    Component.onDestruction: {
        if (typeof ResourceUsage !== "undefined" && ResourceUsage && typeof ResourceUsage.releaseConsumer === "function")
            ResourceUsage.releaseConsumer(root)
    }

    Services.DesktopSystemTools {
        id: tools
        demanded: root.visible && root.panelActive
        tab: root.currentSubTab
        onPendingChanged: { if (pending) confirmDialog.open(); else confirmDialog.close() }
    }

    // === SHARED TABLE GEOMETRY (100% locked header <-> row alignment) ===
    readonly property int colPidW: 72
    readonly property int colCpuW: 78
    readonly property int colGpuW: 94
    readonly property int colMemW: 94
    readonly property int colActW: 118
    readonly property int colGap: 10
    readonly property int rowPadX: 12

    function fade(c, alpha) { return Qt.rgba(c.r, c.g, c.b, alpha) }

    readonly property color surfaceCard: Appearance.m3colors.darkmode
        ? Appearance.colors.colLayer1 : Qt.tint(Appearance.colors.colLayer0, "#d9ffffff")
    readonly property color opaqueMenuBg: Qt.rgba(
        Appearance.m3colors.m3surfaceContainerHigh.r,
        Appearance.m3colors.m3surfaceContainerHigh.g,
        Appearance.m3colors.m3surfaceContainerHigh.b,
        1.0
    )
    readonly property color hairline: root.fade(Appearance.colors.colOutlineVariant, 0.45)
    readonly property color muted: Appearance.m3colors.m3onSurfaceVariant
    readonly property bool narrow: width < 640
    property string expandedProcess: ""
    property string selectedProcess: ""
    property string processFilter: "all" // "all" | "user" | "active_cpu" | "high_mem"
    property int vpnFormatIndex: 0
    property string toastMessage: ""

    readonly property var filteredItems: {
        if (root.currentSubTab !== 0)
            return tools.items
        const all = tools.items || []
        if (root.processFilter === "user")
            return all.filter(r => !r.protected)
        if (root.processFilter === "active_cpu")
            return all.filter(r => (Number(r.cpu) || 0) >= 1.0)
        if (root.processFilter === "gpu")
            return all.filter(r => (Number(r.gpu) || 0) > 0 || (Number(r.gpuMemory) || 0) > 0)
        if (root.processFilter === "high_mem")
            return all.filter(r => (Number(r.memory) || 0) >= 100 * 1048576)
        return all
    }

    readonly property var selectedProcessItem: {
        if (root.currentSubTab !== 0 || !root.selectedProcess)
            return null
        const arr = tools.items || []
        for (let i = 0; i < arr.length; ++i) {
            const r = arr[i]
            if ((r.pid + ":" + r.start) === root.selectedProcess)
                return r
        }
        return null
    }

    readonly property real liveGpuFraction: {
        const g = tools.gpuSummary
        if (g && g.available) return Math.min(1, Math.max(0, Number(g.utilization || 0) / 100.0))
        return 0
    }

    readonly property string vramSummary: {
        const g = tools.gpuSummary
        if (!g || !g.available || !g.memoryTotalMb) return ""
        return `${(Number(g.memoryUsedMb || 0) / 1024).toFixed(1)}/${(Number(g.memoryTotalMb) / 1024).toFixed(0)}G`
    }

    function formatGpuCell(item) {
        const sm = Number(item?.gpu || 0)
        const vram = Number(item?.gpuMemory || 0)
        if (sm > 0 && vram > 0) return `${sm.toFixed(0)}% · ${Math.round(vram / 1048576)}M`
        if (sm > 0) return `${sm.toFixed(1)}%`
        if (vram >= 1073741824) return (vram / 1073741824).toFixed(2) + " GiB"
        if (vram > 0) return Math.round(vram / 1048576) + " MiB"
        return "—"
    }

    function gpuBarFraction(item) {
        const sm = Number(item?.gpu || 0)
        if (sm > 0) return Math.min(1, sm / 100.0)
        const vram = Number(item?.gpuMemory || 0)
        const totalBytes = Math.max(1073741824, Number(tools.gpuSummary?.memoryTotalMb || 8192) * 1048576)
        return vram > 0 ? Math.min(1, vram / totalBytes) : 0
    }

    readonly property int totalProcessCount: root.currentSubTab === 0 ? (tools.items || []).length : 0
    readonly property int userProcessCount: root.currentSubTab === 0 ? (tools.items || []).filter(r => !r.protected).length : 0

    readonly property real liveCpuFraction: {
        const ru = (typeof ResourceUsage !== "undefined" && ResourceUsage) ? Number(ResourceUsage.cpuUsage || 0) : 0
        if (ru > 0.001) return Math.min(1, ru)
        if (root.currentSubTab !== 0) return 0
        let acc = 0
        const arr = tools.items || []
        for (let i = 0; i < arr.length; ++i) acc += Number(arr[i].cpu || 0)
        const cores = (typeof ResourceUsage !== "undefined" && ResourceUsage && ResourceUsage.logicalCpuCount > 0)
            ? ResourceUsage.logicalCpuCount : 16
        return Math.min(1, acc / (cores * 100.0))
    }

    readonly property real liveMemFraction: {
        return (typeof ResourceUsage !== "undefined" && ResourceUsage)
            ? Math.min(1, Math.max(0, Number(ResourceUsage.memoryUsedPercentage || 0)))
            : 0
    }

    readonly property real liveMemTotalBytes: {
        const kb = (typeof ResourceUsage !== "undefined" && ResourceUsage) ? Number(ResourceUsage.memoryTotal || 0) : 0
        return kb > 0 ? kb * 1024 : 16 * 1073741824
    }

    readonly property string ramSummary: {
        if (typeof ResourceUsage === "undefined" || !ResourceUsage) return "—"
        const usedGb = (Number(ResourceUsage.memoryUsed || 0) / 1048576).toFixed(1)
        const totalGb = (Number(ResourceUsage.memoryTotal || 0) / 1048576).toFixed(0)
        return Number(totalGb) > 0 ? `${usedGb}/${totalGb}G` : "—"
    }

    function formatMemory(bytes) {
        const b = Number(bytes || 0)
        if (b >= 1073741824)
            return (b / 1073741824).toFixed(2) + " GiB"
        return (b / 1048576).toFixed(1) + " MiB"
    }

    function showToast(msg) {
        root.toastMessage = msg
        toastTimer.restart()
    }

    Timer {
        id: toastTimer
        interval: 2200
        onTriggered: root.toastMessage = ""
    }

    onCurrentSubTabChanged: { expandedProcess = ""; selectedProcess = "" }
    onPanelActiveChanged: if (!panelActive) { expandedProcess = ""; processContextMenu.close() }
    onVisibleChanged: if (!visible) { expandedProcess = ""; processContextMenu.close() }

    function openProcessMenu(procData, anchorItem, localX, localY) {
        if (!procData || !Overlay.overlay || !anchorItem) return
        processContextMenu.procData = procData
        const pt = anchorItem.mapToItem(Overlay.overlay, localX, localY)
        const menuW = processContextMenu.width
        const menuH = 220
        processContextMenu.x = Math.max(8, Math.min(pt.x, Overlay.overlay.width - menuW - 8))
        processContextMenu.y = Math.max(8, Math.min(pt.y, Overlay.overlay.height - menuH - 8))
        processContextMenu.open()
    }

    // === MATERIAL YOU THEMED CONTROLS ===
    component ActionButton: Button {
        property bool primary: false
        property bool danger: false
        implicitHeight: 32
        horizontalPadding: 12
        background: Rectangle {
            radius: 10
            color: !parent.enabled ? Appearance.colors.colLayer2
                : parent.danger ? (parent.hovered ? Qt.darker(Appearance.m3colors.m3error, 1.1) : Appearance.m3colors.m3error)
                : parent.primary ? (parent.hovered ? Qt.darker(Appearance.colors.colPrimary, 1.08) : Appearance.colors.colPrimary)
                : (parent.hovered ? Appearance.colors.colLayer2Hover : Appearance.colors.colLayer2)
            border.width: (!parent.primary && !parent.danger) ? 1 : 0
            border.color: root.hairline
        }
        contentItem: Label {
            text: parent.text
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
            font.pixelSize: Appearance.font.pixelSize.small
            font.weight: Font.Medium
            color: !parent.enabled ? root.muted
                : parent.danger ? Appearance.m3colors.m3onError
                : parent.primary ? Appearance.colors.colOnPrimary
                : Appearance.colors.colOnLayer1
        }
    }

    component Field: TextField {
        Layout.fillWidth: true
        implicitHeight: 36
        leftPadding: 34
        rightPadding: 12
        color: Appearance.colors.colOnLayer1
        placeholderTextColor: root.muted
        font.pixelSize: Appearance.font.pixelSize.small
        background: Rectangle {
            radius: 12
            color: root.surfaceCard
            border.width: parent.activeFocus ? 1.5 : 1
            border.color: parent.activeFocus ? Appearance.colors.colPrimary : root.hairline

            MaterialSymbol {
                anchors.left: parent.left
                anchors.leftMargin: 10
                anchors.verticalCenter: parent.verticalCenter
                text: "search"
                iconSize: 17
                color: parent.parent.activeFocus ? Appearance.colors.colPrimary : root.muted
            }
        }
    }

    // Reliable opaque menu row: responds cleanly to both left-click and right-click without stealing popup focus
    component MenuItemRow: Rectangle {
        id: mItem
        property string iconName: ""
        property string labelText: ""
        property bool active: false
        property bool danger: false
        property bool itemEnabled: true
        signal triggered()

        Layout.fillWidth: true
        implicitHeight: 34
        radius: 10
        opacity: itemEnabled ? 1.0 : 0.42
        color: active
            ? Appearance.colors.colSecondaryContainer
            : (mArea.containsMouse && itemEnabled
                ? (danger ? root.fade(Appearance.m3colors.m3error, 0.16) : Appearance.colors.colLayer2Hover)
                : "transparent")

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 10
            anchors.rightMargin: 10
            spacing: 8

            MaterialSymbol {
                visible: mItem.iconName.length > 0
                text: mItem.iconName
                iconSize: 16
                color: mItem.danger
                    ? Appearance.m3colors.m3error
                    : (mItem.active ? Appearance.colors.colOnSecondaryContainer : root.muted)
            }

            StyledText {
                Layout.fillWidth: true
                text: mItem.labelText
                elide: Text.ElideRight
                font.pixelSize: Appearance.font.pixelSize.small
                font.weight: mItem.active ? Font.DemiBold : Font.Normal
                color: mItem.danger
                    ? Appearance.m3colors.m3error
                    : (mItem.active ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnLayer1)
            }

            MaterialSymbol {
                visible: mItem.active
                text: "check"
                iconSize: 16
                color: Appearance.colors.colPrimary
            }
        }

        MouseArea {
            id: mArea
            anchors.fill: parent
            enabled: mItem.itemEnabled
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onClicked: mItem.triggered()
        }
    }

    // System-themed Material You dropdown menu (opaque, overlay-anchored, left & right click friendly)
    component ModernDropdown: Item {
        id: dd
        property string iconName: ""
        property string labelPrefix: ""
        property var options: [] // [{ label, value, icon }]
        property string currentValue: ""
        property int popupMinWidth: 184
        signal activated(string value)

        readonly property var selectedOption: {
            for (let i = 0; i < options.length; ++i) {
                if (options[i].value === currentValue)
                    return options[i]
            }
            return options.length > 0 ? options[0] : { label: "", value: "", icon: "" }
        }

        function togglePopup() {
            if (ddPopup.opened) {
                ddPopup.close()
                return
            }
            if (Overlay.overlay) {
                const pt = dd.mapToItem(Overlay.overlay, 0, dd.height + 6)
                const popW = Math.max(dd.width, dd.popupMinWidth)
                const popH = Math.max(48, dd.options.length * 36 + 16)
                ddPopup.x = Math.max(8, Math.min(pt.x, Overlay.overlay.width - popW - 8))
                ddPopup.y = (pt.y + popH > Overlay.overlay.height - 8)
                    ? Math.max(8, pt.y - dd.height - popH - 12)
                    : pt.y
            }
            ddPopup.open()
        }

        implicitHeight: 36
        implicitWidth: ddRow.implicitWidth + 20

        Rectangle {
            anchors.fill: parent
            radius: 12
            color: ddPopup.opened
                ? Appearance.colors.colSecondaryContainer
                : (ddTriggerArea.containsMouse ? Appearance.colors.colLayer2Hover : root.surfaceCard)
            border.width: 1
            border.color: ddPopup.opened ? Appearance.colors.colPrimary : root.hairline

            RowLayout {
                id: ddRow
                anchors.centerIn: parent
                spacing: 5

                MaterialSymbol {
                    visible: dd.iconName.length > 0
                    text: dd.iconName
                    iconSize: 16
                    color: ddPopup.opened ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colPrimary
                }

                StyledText {
                    visible: dd.labelPrefix.length > 0
                    text: dd.labelPrefix + ":"
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: ddPopup.opened ? Appearance.colors.colOnSecondaryContainer : root.muted
                }

                StyledText {
                    text: dd.selectedOption.label
                    font.pixelSize: Appearance.font.pixelSize.small
                    font.weight: Font.Medium
                    color: ddPopup.opened ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnLayer1
                }

                MaterialSymbol {
                    text: ddPopup.opened ? "expand_less" : "expand_more"
                    iconSize: 16
                    color: ddPopup.opened ? Appearance.colors.colOnSecondaryContainer : root.muted
                }
            }

            MouseArea {
                id: ddTriggerArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                onClicked: dd.togglePopup()
            }
        }

        Popup {
            id: ddPopup
            palette: root.palette
            parent: Overlay.overlay
            width: Math.max(dd.width, dd.popupMinWidth)
            padding: 6
            modal: true
            dim: false
            Overlay.modal: Item {}
            closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

            enter: Transition {
                NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: root.reduceMotion ? 0 : 110; easing.type: Easing.OutCubic }
            }
            exit: Transition {
                NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: root.reduceMotion ? 0 : 80; easing.type: Easing.InCubic }
            }

            background: Rectangle {
                radius: 14
                color: root.opaqueMenuBg
                border.width: 1
                border.color: root.fade(Appearance.colors.colOutlineVariant, 0.7)
            }

            contentItem: ColumnLayout {
                spacing: 2
                Repeater {
                    model: dd.options
                    delegate: MenuItemRow {
                        required property var modelData
                        iconName: modelData.icon || ""
                        labelText: modelData.label
                        active: modelData.value === dd.currentValue
                        onTriggered: {
                            ddPopup.close()
                            dd.activated(modelData.value)
                        }
                    }
                }
            }
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 10

        // === TOP TAB BAR + REFRESH ===
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 38
                radius: 19
                color: root.surfaceCard
                border.width: 1
                border.color: root.hairline

                RowLayout {
                    anchors.fill: parent
                    anchors.margins: 3
                    spacing: 3

                    Repeater {
                        model: [
                            { label: Translation.tr("Processes"), icon: "monitoring" },
                            { label: Translation.tr("VPN"), icon: "vpn_lock" },
                            { label: Translation.tr("Removable drives"), icon: "usb" }
                        ]
                        delegate: RippleButton {
                            required property var modelData
                            required property int index
                            readonly property bool selected: root.currentSubTab === index
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            buttonRadius: 16
                            colBackground: selected ? Appearance.colors.colSecondaryContainer : "transparent"
                            colBackgroundHover: selected ? Appearance.colors.colSecondaryContainer : Appearance.colors.colLayer2Hover
                            onClicked: root.currentSubTab = index

                            contentItem: Item {
                                Row {
                                    anchors.centerIn: parent
                                    spacing: 6
                                    MaterialSymbol {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: modelData.icon
                                        iconSize: 16
                                        color: selected ? Appearance.colors.colOnSecondaryContainer : root.muted
                                    }
                                    StyledText {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: modelData.label
                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                        font.weight: selected ? Font.DemiBold : Font.Medium
                                        color: selected ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnLayer1
                                    }
                                }
                            }
                        }
                    }
                }
            }

            RippleButton {
                implicitWidth: 38
                implicitHeight: 38
                buttonRadius: 19
                enabled: !tools.busy
                colBackground: root.surfaceCard
                colBackgroundHover: Appearance.colors.colLayer2Hover
                onClicked: tools.refresh(true)

                Rectangle {
                    anchors.fill: parent
                    radius: 19
                    color: "transparent"
                    border.width: 1
                    border.color: root.hairline
                }

                contentItem: MaterialSymbol {
                    anchors.centerIn: parent
                    text: "refresh"
                    iconSize: 18
                    color: tools.busy ? root.muted : Appearance.colors.colOnLayer1
                    RotationAnimation on rotation {
                        running: tools.busy && (root.Window.window?.visible === true) && !root.reduceMotion
                        from: 0; to: 360; duration: 900; loops: Animation.Infinite
                    }
                }
                StyledToolTip { text: Translation.tr("Refresh now") }
            }
        }

        // === COMPACT LIVE SYSTEM METRIC STRIP (Processes) ===
        RowLayout {
            visible: root.currentSubTab === 0
            Layout.fillWidth: true
            spacing: 8

            // Card 1: Processes
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                implicitHeight: 58
                radius: 14
                color: root.surfaceCard
                border.width: 1
                border.color: root.hairline

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    spacing: 10

                    Rectangle {
                        width: 34
                        height: 34
                        radius: 10
                        color: Appearance.colors.colSecondaryContainer
                        MaterialSymbol {
                            anchors.centerIn: parent
                            text: "memory"
                            iconSize: 18
                            color: Appearance.colors.colOnSecondaryContainer
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 1
                        StyledText {
                            text: root.totalProcessCount + " " + Translation.tr("processes")
                            font.pixelSize: Appearance.font.pixelSize.small
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colOnLayer1
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }
                        StyledText {
                            text: `${root.userProcessCount} ${Translation.tr("user")} · Rust`
                            font.pixelSize: Appearance.font.pixelSize.small
                            color: root.muted
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }
                    }
                }
            }

            // Card 2: CPU
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                implicitHeight: 58
                radius: 14
                color: root.surfaceCard
                border.width: 1
                border.color: root.hairline

                ColumnLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    anchors.topMargin: 9
                    anchors.bottomMargin: 9
                    spacing: 6

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 5
                        MaterialSymbol { text: "speed"; iconSize: 16; color: Appearance.colors.colPrimary }
                        StyledText {
                            text: Translation.tr("CPU")
                            font.pixelSize: Math.round(14 * root.textScale)
                            font.weight: Font.Medium
                            color: root.muted
                        }
                        Item { Layout.fillWidth: true }
                        StyledText {
                            text: Math.round(root.liveCpuFraction * 100) + "%"
                            font.family: Appearance.font.family.monospace
                            font.pixelSize: Appearance.font.pixelSize.small
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colOnLayer1
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        height: 5
                        radius: 2.5
                        color: Appearance.colors.colLayer2
                        clip: true
                        Rectangle {
                            anchors.left: parent.left
                            anchors.top: parent.top
                            anchors.bottom: parent.bottom
                            width: Math.max(4, Math.round(parent.width * root.liveCpuFraction))
                            radius: 2.5
                            color: root.liveCpuFraction > 0.8 ? Appearance.m3colors.m3error : Appearance.colors.colPrimary
                            Behavior on width { enabled: !root.reduceMotion; NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                        }
                    }
                }
            }

            // Card 3: GPU (live NVIDIA utilization & VRAM)
            Rectangle {
                visible: Boolean(tools.gpuSummary && tools.gpuSummary.available)
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                implicitHeight: 58
                radius: 14
                color: root.surfaceCard
                border.width: 1
                border.color: root.hairline

                ColumnLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    anchors.topMargin: 9
                    anchors.bottomMargin: 9
                    spacing: 6

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 5
                        MaterialSymbol { text: "developer_board"; iconSize: 16; color: Appearance.m3colors.m3tertiary }
                        StyledText {
                            text: "GPU"
                            font.pixelSize: Math.round(14 * root.textScale)
                            font.weight: Font.Medium
                            color: root.muted
                        }
                        Item { Layout.fillWidth: true }
                        StyledText {
                            text: `${Math.round(root.liveGpuFraction * 100)}%` + (root.vramSummary ? ` · ${root.vramSummary}` : "")
                            font.family: Appearance.font.family.monospace
                            font.pixelSize: Math.round(14 * root.textScale)
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colOnLayer1
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        height: 5
                        radius: 2.5
                        color: Appearance.colors.colLayer2
                        clip: true
                        Rectangle {
                            anchors.left: parent.left
                            anchors.top: parent.top
                            anchors.bottom: parent.bottom
                            width: Math.max(4, Math.round(parent.width * root.liveGpuFraction))
                            radius: 2.5
                            color: root.liveGpuFraction > 0.85 ? Appearance.m3colors.m3error : Appearance.m3colors.m3tertiary
                            Behavior on width { enabled: !root.reduceMotion; NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                        }
                    }
                }
            }

            // Card 4: Memory
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                implicitHeight: 58
                radius: 14
                color: root.surfaceCard
                border.width: 1
                border.color: root.hairline

                ColumnLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    anchors.topMargin: 9
                    anchors.bottomMargin: 9
                    spacing: 6

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 5
                        MaterialSymbol { text: "memory_alt"; iconSize: 16; color: Appearance.colors.colSecondary }
                        StyledText {
                            text: "RAM"
                            font.pixelSize: Math.round(14 * root.textScale)
                            font.weight: Font.Medium
                            color: root.muted
                        }
                        Item { Layout.fillWidth: true }
                        StyledText {
                            text: root.ramSummary
                            font.family: Appearance.font.family.monospace
                            font.pixelSize: Math.round(14 * root.textScale)
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colOnLayer1
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        height: 5
                        radius: 2.5
                        color: Appearance.colors.colLayer2
                        clip: true
                        Rectangle {
                            anchors.left: parent.left
                            anchors.top: parent.top
                            anchors.bottom: parent.bottom
                            width: Math.max(4, Math.round(parent.width * root.liveMemFraction))
                            radius: 2.5
                            color: root.liveMemFraction > 0.85 ? Appearance.m3colors.m3error : Appearance.colors.colSecondary
                            Behavior on width { enabled: !root.reduceMotion; NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                        }
                    }
                }
            }
        }

        // === SEARCH + DROPDOWNS TOOLBAR (Processes) ===
        RowLayout {
            visible: root.currentSubTab === 0
            Layout.fillWidth: true
            spacing: 8

            Field {
                Layout.fillWidth: true
                placeholderText: Translation.tr("Search process, command, or PID…")
                onTextChanged: { root.expandedProcess = ""; tools.query = text }
            }

            ModernDropdown {
                visible: !root.narrow
                iconName: "sort"
                currentValue: tools.sort
                options: [
                    { label: Translation.tr("CPU %"), value: "cpu", icon: "speed" },
                    { label: Translation.tr("GPU"), value: "gpu", icon: "developer_board" },
                    { label: Translation.tr("VRAM"), value: "gpu_mem", icon: "memory" },
                    { label: Translation.tr("Memory"), value: "memory", icon: "memory_alt" },
                    { label: Translation.tr("Name"), value: "command", icon: "sort_by_alpha" },
                    { label: Translation.tr("PID"), value: "pid", icon: "tag" }
                ]
                onActivated: value => { tools.sort = value }
            }

            RippleButton {
                implicitWidth: 36
                implicitHeight: 36
                buttonRadius: 12
                colBackground: root.surfaceCard
                colBackgroundHover: Appearance.colors.colLayer2Hover
                onClicked: tools.sortDescending = !tools.sortDescending

                Rectangle {
                    anchors.fill: parent
                    radius: 12
                    color: "transparent"
                    border.width: 1
                    border.color: root.hairline
                }

                contentItem: MaterialSymbol {
                    anchors.centerIn: parent
                    text: tools.sortDescending ? "arrow_downward" : "arrow_upward"
                    iconSize: 17
                    color: Appearance.colors.colPrimary
                }
                StyledToolTip {
                    text: tools.sortDescending ? Translation.tr("Descending order") : Translation.tr("Ascending order")
                }
            }

            ModernDropdown {
                visible: !root.narrow
                iconName: "filter_list"
                currentValue: root.processFilter
                options: [
                    { label: Translation.tr("All"), value: "all", icon: "apps" },
                    { label: Translation.tr("User apps"), value: "user", icon: "person" },
                    { label: Translation.tr("Active CPU"), value: "active_cpu", icon: "bolt" },
                    { label: Translation.tr("Using GPU"), value: "gpu", icon: "developer_board" },
                    { label: Translation.tr("High RAM"), value: "high_mem", icon: "data_usage" }
                ]
                onActivated: value => { root.processFilter = value }
            }

            ModernDropdown {
                visible: !root.narrow
                iconName: "schedule"
                currentValue: String(tools.pollInterval)
                popupMinWidth: 144
                options: [
                    { label: Translation.tr("2s"), value: "2000", icon: "fast_forward" },
                    { label: Translation.tr("4s"), value: "4000", icon: "schedule" },
                    { label: Translation.tr("8s"), value: "8000", icon: "hourglass_bottom" },
                    { label: Translation.tr("Paused"), value: "0", icon: "pause" }
                ]
                onActivated: value => { tools.pollInterval = parseInt(value) || 0 }
            }
        }

        // === TOP SELECTION ACTION BAR (Terminate / Force Kill selected process) ===
        Rectangle {
            visible: root.currentSubTab === 0
            Layout.fillWidth: true
            implicitHeight: 42
            radius: 12
            color: root.selectedProcessItem
                ? root.fade(Appearance.colors.colSecondaryContainer, 0.45)
                : root.surfaceCard
            border.width: 1
            border.color: root.selectedProcessItem ? Appearance.colors.colPrimary : root.hairline

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 8
                spacing: 8

                MaterialSymbol {
                    text: root.selectedProcessItem
                        ? (root.selectedProcessItem.protected ? "verified_user" : "check_circle")
                        : "touch_app"
                    iconSize: 17
                    color: root.selectedProcessItem ? Appearance.colors.colPrimary : root.muted
                }

                StyledText {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    font.pixelSize: Appearance.font.pixelSize.small
                    font.weight: root.selectedProcessItem ? Font.DemiBold : Font.Normal
                    color: root.selectedProcessItem ? Appearance.colors.colOnLayer1 : root.muted
                    text: {
                        const p = root.selectedProcessItem
                        if (!p) return Translation.tr("Click a process to select, or right-click for actions")
                        const gpuStr = root.formatGpuCell(p)
                        const protStr = p.protected ? ` · ${Translation.tr("Protected")}` : ""
                        return `${p.name}  ·  PID ${p.pid}  ·  CPU ${Number(p.cpu || 0).toFixed(1)}%`
                            + (gpuStr !== "—" ? `  ·  GPU ${gpuStr}` : "")
                            + `  ·  ${root.formatMemory(p.memory)}${protStr}`
                    }
                }

                ActionButton {
                    objectName: "selectedTerminateBtn"
                    implicitHeight: 30
                    text: Translation.tr("Terminate")
                    enabled: Boolean(root.selectedProcessItem) && !tools.busy && !root.selectedProcessItem.protected
                    onClicked: tools.askTerminate(root.selectedProcessItem, false)
                }

                ActionButton {
                    objectName: "selectedKillBtn"
                    implicitHeight: 30
                    danger: true
                    text: Translation.tr("Force kill")
                    enabled: Boolean(root.selectedProcessItem) && !tools.busy && !root.selectedProcessItem.protected
                    onClicked: tools.askTerminate(root.selectedProcessItem, true)
                }

                RippleButton {
                    visible: Boolean(root.selectedProcessItem)
                    implicitWidth: 28
                    implicitHeight: 28
                    buttonRadius: 8
                    colBackground: "transparent"
                    colBackgroundHover: Appearance.colors.colLayer2Hover
                    onClicked: root.selectedProcess = ""
                    contentItem: MaterialSymbol {
                        anchors.centerIn: parent
                        text: "close"
                        iconSize: 16
                        color: root.muted
                    }
                    StyledToolTip { text: Translation.tr("Clear selection") }
                }
            }
        }

        // === VPN IMPORT TOOLBAR ===
        GridLayout {
            visible: root.currentSubTab === 1
            Layout.fillWidth: true
            columns: root.narrow ? 2 : 3
            columnSpacing: 8
            rowSpacing: 8

            ModernDropdown {
                iconName: "vpn_key"
                currentValue: root.vpnFormatIndex === 0 ? "wireguard" : "openvpn"
                options: [
                    { label: "WireGuard", value: "wireguard", icon: "shield" },
                    { label: "OpenVPN", value: "openvpn", icon: "vpn_lock" }
                ]
                onActivated: value => { root.vpnFormatIndex = (value === "wireguard" ? 0 : 1) }
            }

            Field {
                id: importFile
                objectName: "vpnFile"
                Layout.row: root.narrow ? 1 : 0
                Layout.column: root.narrow ? 0 : 1
                Layout.columnSpan: root.narrow ? 2 : 1
                placeholderText: Translation.tr("Absolute path to .conf or .ovpn profile")
            }

            ActionButton {
                primary: true
                Layout.fillWidth: root.narrow
                Layout.row: 0
                Layout.column: root.narrow ? 1 : 2
                objectName: "vpnImport"
                text: Translation.tr("Import")
                enabled: tools.available && !tools.busy && importFile.text.length > 0
                onClicked: tools.importVpn(root.vpnFormatIndex === 0 ? "wireguard" : "openvpn", importFile.text)
            }
        }

        // === STATUS / ERROR / TOAST ===
        Label {
            Layout.fillWidth: true
            visible: tools.error.length > 0 || tools.message.length > 0 || root.toastMessage.length > 0
            wrapMode: Text.Wrap
            textFormat: Text.PlainText
            text: tools.error || tools.message || root.toastMessage
            color: tools.error ? Appearance.m3colors.m3error : Appearance.colors.colPrimary
            font.pixelSize: Appearance.font.pixelSize.small
            Accessible.role: Accessible.AlertMessage
        }

        // === UNIFIED MATERIAL 3 DATA TABLE SURFACE ===
        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: 16
            color: root.surfaceCard
            border.width: 1
            border.color: root.hairline
            clip: true

            ColumnLayout {
                anchors.fill: parent
                spacing: 0

                // === STICKY CLICKABLE TABLE HEADER (Processes) ===
                Rectangle {
                    visible: root.currentSubTab === 0 && !root.narrow
                    Layout.fillWidth: true
                    implicitHeight: 36
                    color: root.fade(Appearance.colors.colLayer2, 0.65)

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: root.rowPadX
                        anchors.rightMargin: root.rowPadX + (listScroll.visible ? 10 : 0)
                        spacing: root.colGap

                        // Process column header (matches icon + name)
                        RippleButton {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 120
                            implicitHeight: 28
                            buttonRadius: 8
                            colBackground: "transparent"
                            colBackgroundHover: Appearance.colors.colLayer2Hover
                            onClicked: tools.toggleSortColumn("command")
                            contentItem: RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 2
                                spacing: 4
                                StyledText {
                                    text: Translation.tr("Process")
                                    font.pixelSize: Math.round(14 * root.textScale)
                                    font.weight: tools.sort === "command" ? Font.DemiBold : Font.Medium
                                    color: tools.sort === "command" ? Appearance.colors.colPrimary : root.muted
                                }
                                MaterialSymbol {
                                    visible: tools.sort === "command"
                                    text: tools.sortDescending ? "arrow_downward" : "arrow_upward"
                                    iconSize: 13
                                    color: Appearance.colors.colPrimary
                                }
                                Item { Layout.fillWidth: true }
                            }
                        }

                        // PID column header (right-aligned, locked width)
                        RippleButton {
                            Layout.preferredWidth: root.colPidW
                            Layout.minimumWidth: root.colPidW
                            Layout.maximumWidth: root.colPidW
                            implicitHeight: 28
                            buttonRadius: 8
                            colBackground: "transparent"
                            colBackgroundHover: Appearance.colors.colLayer2Hover
                            onClicked: tools.toggleSortColumn("pid")
                            contentItem: RowLayout {
                                anchors.fill: parent
                                anchors.rightMargin: 2
                                spacing: 3
                                Item { Layout.fillWidth: true }
                                StyledText {
                                    text: "PID"
                                    font.pixelSize: Math.round(14 * root.textScale)
                                    font.weight: tools.sort === "pid" ? Font.DemiBold : Font.Medium
                                    color: tools.sort === "pid" ? Appearance.colors.colPrimary : root.muted
                                }
                                MaterialSymbol {
                                    visible: tools.sort === "pid"
                                    text: tools.sortDescending ? "arrow_downward" : "arrow_upward"
                                    iconSize: 13
                                    color: Appearance.colors.colPrimary
                                }
                            }
                        }

                        // CPU column header (right-aligned, locked width)
                        RippleButton {
                            Layout.preferredWidth: root.colCpuW
                            Layout.minimumWidth: root.colCpuW
                            Layout.maximumWidth: root.colCpuW
                            implicitHeight: 28
                            buttonRadius: 8
                            colBackground: "transparent"
                            colBackgroundHover: Appearance.colors.colLayer2Hover
                            onClicked: tools.toggleSortColumn("cpu")
                            contentItem: RowLayout {
                                anchors.fill: parent
                                anchors.rightMargin: 2
                                spacing: 3
                                Item { Layout.fillWidth: true }
                                StyledText {
                                    text: "CPU"
                                    font.pixelSize: Math.round(14 * root.textScale)
                                    font.weight: tools.sort === "cpu" ? Font.DemiBold : Font.Medium
                                    color: tools.sort === "cpu" ? Appearance.colors.colPrimary : root.muted
                                }
                                MaterialSymbol {
                                    visible: tools.sort === "cpu"
                                    text: tools.sortDescending ? "arrow_downward" : "arrow_upward"
                                    iconSize: 13
                                    color: Appearance.colors.colPrimary
                                }
                            }
                        }

                        // GPU column header (right-aligned, locked width)
                        RippleButton {
                            Layout.preferredWidth: root.colGpuW
                            Layout.minimumWidth: root.colGpuW
                            Layout.maximumWidth: root.colGpuW
                            implicitHeight: 28
                            buttonRadius: 8
                            colBackground: "transparent"
                            colBackgroundHover: Appearance.colors.colLayer2Hover
                            onClicked: tools.toggleSortColumn("gpu")
                            contentItem: RowLayout {
                                anchors.fill: parent
                                anchors.rightMargin: 2
                                spacing: 3
                                Item { Layout.fillWidth: true }
                                StyledText {
                                    text: "GPU"
                                    font.pixelSize: Math.round(14 * root.textScale)
                                    font.weight: (tools.sort === "gpu" || tools.sort === "gpu_mem") ? Font.DemiBold : Font.Medium
                                    color: (tools.sort === "gpu" || tools.sort === "gpu_mem") ? Appearance.colors.colPrimary : root.muted
                                }
                                MaterialSymbol {
                                    visible: tools.sort === "gpu" || tools.sort === "gpu_mem"
                                    text: tools.sortDescending ? "arrow_downward" : "arrow_upward"
                                    iconSize: 13
                                    color: Appearance.colors.colPrimary
                                }
                            }
                        }

                        // Memory column header (right-aligned, locked width)
                        RippleButton {
                            Layout.preferredWidth: root.colMemW
                            Layout.minimumWidth: root.colMemW
                            Layout.maximumWidth: root.colMemW
                            implicitHeight: 28
                            buttonRadius: 8
                            colBackground: "transparent"
                            colBackgroundHover: Appearance.colors.colLayer2Hover
                            onClicked: tools.toggleSortColumn("memory")
                            contentItem: RowLayout {
                                anchors.fill: parent
                                anchors.rightMargin: 2
                                spacing: 3
                                Item { Layout.fillWidth: true }
                                StyledText {
                                    text: Translation.tr("Memory")
                                    font.pixelSize: Math.round(14 * root.textScale)
                                    font.weight: tools.sort === "memory" ? Font.DemiBold : Font.Medium
                                    color: tools.sort === "memory" ? Appearance.colors.colPrimary : root.muted
                                }
                                MaterialSymbol {
                                    visible: tools.sort === "memory"
                                    text: tools.sortDescending ? "arrow_downward" : "arrow_upward"
                                    iconSize: 13
                                    color: Appearance.colors.colPrimary
                                }
                            }
                        }

                        // Actions column spacer (locked exact width)
                        StyledText {
                            Layout.preferredWidth: root.colActW
                            Layout.minimumWidth: root.colActW
                            Layout.maximumWidth: root.colActW
                            horizontalAlignment: Text.AlignRight
                            text: Translation.tr("Actions")
                            font.pixelSize: Math.round(14 * root.textScale)
                            font.weight: Font.Medium
                            color: root.muted
                        }
                    }

                    // Bottom hairline
                    Rectangle {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        height: 1
                        color: root.hairline
                    }
                }

                // Indeterminate loading bar while refreshing
                Item {
                    id: toolsBusyBar
                    readonly property bool themeBoundary: true
                    visible: tools.busy
                    Layout.fillWidth: true
                    implicitHeight: 3
                    clip: true
                    property real phase: 0
                    readonly property bool animating: visible && (root.Window.window?.visible === true) && !Appearance.reduceMotion
                    NumberAnimation on phase {
                        from: 0; to: 1; duration: 1150; loops: Animation.Infinite
                        running: toolsBusyBar.animating
                        easing.type: Easing.InOutCubic
                    }
                    Rectangle {
                        anchors.fill: parent
                        color: Qt.alpha(Appearance.colors.colPrimary, 0.18)
                    }
                    Rectangle {
                        height: parent.height
                        radius: height / 2
                        color: Appearance.colors.colPrimary
                        width: Appearance.reduceMotion
                            ? parent.width * 0.45
                            : parent.width * (0.24 + 0.22 * Math.sin(toolsBusyBar.phase * Math.PI))
                        x: Appearance.reduceMotion
                            ? (parent.width - width) / 2
                            : -width + toolsBusyBar.phase * (parent.width + width)
                    }
                }

                // Loading skeleton rows while initial data loads
                Item {
                    id: toolsSkeleton
                    readonly property bool themeBoundary: true
                    visible: tools.busy && root.filteredItems.length === 0
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    property real pulseOpacity: 0.7
                    readonly property bool animating: visible && (root.Window.window?.visible === true) && !Appearance.reduceMotion
                    SequentialAnimation on pulseOpacity {
                        running: toolsSkeleton.animating
                        loops: Animation.Infinite
                        NumberAnimation { from: 0.42; to: 0.85; duration: 900; easing.type: Easing.InOutSine }
                        NumberAnimation { from: 0.85; to: 0.42; duration: 900; easing.type: Easing.InOutSine }
                    }
                    ColumnLayout {
                        anchors.top: parent.top
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.margins: 16
                        spacing: 12
                        Repeater {
                            model: 5
                            delegate: RowLayout {
                                required property int index
                                Layout.fillWidth: true
                                spacing: 14
                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 14
                                    radius: 7
                                    color: Appearance.colors.colLayer2
                                    opacity: toolsSkeleton.animating ? toolsSkeleton.pulseOpacity : 0.6
                                }
                                Rectangle {
                                    Layout.preferredWidth: 72
                                    Layout.preferredHeight: 12
                                    radius: 6
                                    color: Appearance.colors.colLayer2
                                    opacity: toolsSkeleton.animating ? toolsSkeleton.pulseOpacity * 0.85 : 0.5
                                }
                                Rectangle {
                                    Layout.preferredWidth: 56
                                    Layout.preferredHeight: 12
                                    radius: 6
                                    color: Appearance.colors.colLayer2
                                    opacity: toolsSkeleton.animating ? toolsSkeleton.pulseOpacity * 0.75 : 0.45
                                }
                            }
                        }
                    }
                }

                // Empty state
                Item {
                    visible: !tools.busy && root.filteredItems.length === 0
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: 8
                        MaterialSymbol {
                            Layout.alignment: Qt.AlignHCenter
                            text: root.currentSubTab === 0 ? "search_off" : (root.currentSubTab === 1 ? "vpn_lock" : "usb_off")
                            iconSize: 32
                            color: root.muted
                        }
                        Label {
                            Layout.alignment: Qt.AlignHCenter
                            color: root.muted
                            text: !tools.available ? Translation.tr("Unavailable. Refresh to retry.")
                                : root.currentSubTab === 0 ? Translation.tr("No matching processes.")
                                : root.currentSubTab === 1 ? Translation.tr("No VPN profiles configured.")
                                : Translation.tr("No removable volumes detected.")
                        }
                    }
                }

                // === PROCESS / VPN / DRIVES LIST ===
                ListView {
                    id: list
                    visible: root.filteredItems.length > 0
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    spacing: 0
                    model: root.filteredItems
                    ScrollBar.vertical: ScrollBar {
                        id: listScroll
                        policy: ScrollBar.AsNeeded
                    }

                    delegate: Rectangle {
                        id: row
                        required property var modelData
                        required property int index
                        width: list.width
                        implicitHeight: rowCol.implicitHeight + 16
                        readonly property bool process: root.currentSubTab === 0
                        readonly property string identity: process ? modelData.pid + ":" + modelData.start : ""
                        readonly property bool selected: process && identity.length > 0 && identity === root.selectedProcess
                        readonly property bool expanded: process && identity === root.expandedProcess
                        readonly property string procTitle: process
                            ? (modelData.name || String(modelData.command ?? "").split(/\s+/)[0].split("/").pop())
                            : (root.currentSubTab === 1 ? modelData.name : modelData.label)
                        color: row.selected
                            ? root.fade(Appearance.colors.colSecondaryContainer, 0.55)
                            : (rowMouse.containsMouse
                                ? Appearance.colors.colLayer2Hover
                                : (index % 2 === 1 ? root.fade(Appearance.colors.colLayer2, 0.28) : "transparent"))

                        // Left accent strip when row is selected
                        Rectangle {
                            visible: row.selected
                            anchors.left: parent.left
                            anchors.top: parent.top
                            anchors.bottom: parent.bottom
                            width: 3
                            color: Appearance.colors.colPrimary
                        }

                        MouseArea {
                            id: rowMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            cursorShape: row.process ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: mouse => {
                                if (!row.process) return
                                root.selectedProcess = row.identity
                                if (mouse.button === Qt.RightButton) {
                                    root.openProcessMenu(row.modelData, rowMouse, mouse.x, mouse.y)
                                }
                            }
                            onDoubleClicked: mouse => {
                                if (!row.process || mouse.button !== Qt.LeftButton) return
                                root.expandedProcess = row.expanded ? "" : row.identity
                            }
                        }

                        ColumnLayout {
                            id: rowCol
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.topMargin: 8
                            anchors.leftMargin: root.rowPadX
                            anchors.rightMargin: root.rowPadX + (listScroll.visible ? 10 : 0)
                            spacing: 6

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: root.colGap

                                // Process icon + name/command (flexible primary column)
                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 120
                                    spacing: 10

                                    Rectangle {
                                        width: 30
                                        height: 30
                                        radius: 9
                                        color: row.process
                                            ? (row.modelData.protected ? Appearance.colors.colLayer2 : Appearance.colors.colSecondaryContainer)
                                            : Appearance.colors.colSecondaryContainer

                                        MaterialSymbol {
                                            anchors.centerIn: parent
                                            text: row.process
                                                ? (row.modelData.protected ? "shield" : "terminal")
                                                : (root.currentSubTab === 1 ? "vpn_key" : "hard_drive")
                                            iconSize: 15
                                            color: row.process && row.modelData.protected
                                                ? root.muted
                                                : Appearance.colors.colOnSecondaryContainer
                                        }
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        spacing: 1

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 5

                                            Label {
                                                objectName: "name_" + row.modelData.pid
                                                Layout.fillWidth: true
                                                Layout.minimumWidth: 0
                                                textFormat: Text.PlainText
                                                elide: Text.ElideRight
                                                text: row.procTitle
                                                font.pixelSize: Appearance.font.pixelSize.small
                                                font.weight: Font.DemiBold
                                                color: Appearance.colors.colOnLayer1
                                            }

                                            MaterialSymbol {
                                                visible: row.process && Boolean(row.modelData.protected)
                                                text: "verified_user"
                                                iconSize: 13
                                                color: root.muted
                                            }
                                        }

                                        Label {
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                            textFormat: Text.PlainText
                                            elide: Text.ElideRight
                                            color: root.muted
                                            font.pixelSize: Appearance.font.pixelSize.small
                                            text: row.process
                                                ? (root.narrow
                                                    ? `PID ${row.modelData.pid} · ${Number(row.modelData.cpu).toFixed(1)}% · ${root.formatMemory(row.modelData.memory)}`
                                                    : String(row.modelData.command || row.procTitle))
                                                : (root.currentSubTab === 1
                                                    ? row.modelData.type + " · " + (row.modelData.active ? Translation.tr("Connected") : Translation.tr("Disconnected"))
                                                    : row.modelData.device + " · " + row.modelData.size + " · " + (row.modelData.mounts?.length ? row.modelData.mounts.join(", ") : Translation.tr("Unmounted")) + (row.modelData.safe ? "" : " · " + row.modelData.reason))
                                        }
                                    }
                                }

                                // PID column (exact locked width, right-aligned)
                                StyledText {
                                    visible: row.process && !root.narrow
                                    Layout.preferredWidth: root.colPidW
                                    Layout.minimumWidth: root.colPidW
                                    Layout.maximumWidth: root.colPidW
                                    horizontalAlignment: Text.AlignRight
                                    text: String(row.modelData.pid)
                                    font.family: Appearance.font.family.monospace
                                    font.pixelSize: Math.round(14 * root.textScale)
                                    color: root.muted
                                }

                                // CPU column (exact locked width, right-aligned + thin bar)
                                ColumnLayout {
                                    visible: row.process && !root.narrow
                                    Layout.preferredWidth: root.colCpuW
                                    Layout.minimumWidth: root.colCpuW
                                    Layout.maximumWidth: root.colCpuW
                                    spacing: 3

                                    StyledText {
                                        Layout.fillWidth: true
                                        horizontalAlignment: Text.AlignRight
                                        text: Number(row.modelData.cpu || 0).toFixed(1) + "%"
                                        font.family: Appearance.font.family.monospace
                                        font.pixelSize: Math.round(14 * root.textScale)
                                        font.weight: Number(row.modelData.cpu || 0) >= 15 ? Font.DemiBold : Font.Normal
                                        color: Number(row.modelData.cpu || 0) >= 50
                                            ? Appearance.m3colors.m3error
                                            : (Number(row.modelData.cpu || 0) >= 10 ? Appearance.colors.colPrimary : Appearance.colors.colOnLayer1)
                                    }

                                    Rectangle {
                                        Layout.fillWidth: true
                                        height: 3
                                        radius: 1.5
                                        color: Appearance.colors.colLayer2
                                        clip: true
                                        Rectangle {
                                            anchors.right: parent.right
                                            anchors.top: parent.top
                                            anchors.bottom: parent.bottom
                                            width: Math.round(parent.width * Math.min(1, Number(row.modelData.cpu || 0) / 100.0))
                                            radius: 1.5
                                            color: Number(row.modelData.cpu || 0) >= 50 ? Appearance.m3colors.m3error : Appearance.colors.colPrimary
                                        }
                                    }
                                }

                                // GPU column (exact locked width, right-aligned SM% / VRAM + thin bar)
                                ColumnLayout {
                                    visible: row.process && !root.narrow
                                    Layout.preferredWidth: root.colGpuW
                                    Layout.minimumWidth: root.colGpuW
                                    Layout.maximumWidth: root.colGpuW
                                    spacing: 3

                                    readonly property string gpuText: root.formatGpuCell(row.modelData)
                                    readonly property real gpuFrac: root.gpuBarFraction(row.modelData)

                                    StyledText {
                                        Layout.fillWidth: true
                                        horizontalAlignment: Text.AlignRight
                                        elide: Text.ElideRight
                                        text: parent.gpuText
                                        font.family: Appearance.font.family.monospace
                                        font.pixelSize: Math.round(14 * root.textScale)
                                        font.weight: Number(row.modelData.gpu || 0) >= 10 ? Font.DemiBold : Font.Normal
                                        color: parent.gpuText === "—"
                                            ? root.muted
                                            : (Number(row.modelData.gpu || 0) >= 50 ? Appearance.m3colors.m3error : Appearance.m3colors.m3tertiary)
                                    }

                                    Rectangle {
                                        Layout.fillWidth: true
                                        height: 3
                                        radius: 1.5
                                        color: Appearance.colors.colLayer2
                                        clip: true
                                        Rectangle {
                                            anchors.right: parent.right
                                            anchors.top: parent.top
                                            anchors.bottom: parent.bottom
                                            width: Math.round(parent.width * parent.parent.gpuFrac)
                                            radius: 1.5
                                            color: Number(row.modelData.gpu || 0) >= 50 ? Appearance.m3colors.m3error : Appearance.m3colors.m3tertiary
                                        }
                                    }
                                }

                                // Memory column (exact locked width, right-aligned + thin bar)
                                ColumnLayout {
                                    visible: row.process && !root.narrow
                                    Layout.preferredWidth: root.colMemW
                                    Layout.minimumWidth: root.colMemW
                                    Layout.maximumWidth: root.colMemW
                                    spacing: 3

                                    StyledText {
                                        Layout.fillWidth: true
                                        horizontalAlignment: Text.AlignRight
                                        text: root.formatMemory(row.modelData.memory)
                                        font.family: Appearance.font.family.monospace
                                        font.pixelSize: Math.round(14 * root.textScale)
                                        color: Appearance.colors.colOnLayer1
                                    }

                                    Rectangle {
                                        Layout.fillWidth: true
                                        height: 3
                                        radius: 1.5
                                        color: Appearance.colors.colLayer2
                                        clip: true
                                        Rectangle {
                                            anchors.right: parent.right
                                            anchors.top: parent.top
                                            anchors.bottom: parent.bottom
                                            width: Math.round(parent.width * Math.min(1, Number(row.modelData.memory || 0) / root.liveMemTotalBytes))
                                            radius: 1.5
                                            color: Appearance.colors.colSecondary
                                        }
                                    }
                                }

                                // Action cluster (exact locked width on desktop!)
                                RowLayout {
                                    Layout.preferredWidth: row.process && !root.narrow ? root.colActW : -1
                                    Layout.minimumWidth: row.process && !root.narrow ? root.colActW : 0
                                    Layout.maximumWidth: row.process && !root.narrow ? root.colActW : 10000
                                    spacing: 4

                                    Item { Layout.fillWidth: row.process && !root.narrow }

                                    RippleButton {
                                        visible: row.process
                                        objectName: "details_" + row.modelData.pid
                                        implicitWidth: 28
                                        implicitHeight: 28
                                        buttonRadius: 8
                                        colBackground: row.expanded ? Appearance.colors.colSecondaryContainer : "transparent"
                                        colBackgroundHover: Appearance.colors.colLayer2Hover
                                        onClicked: root.expandedProcess = row.expanded ? "" : row.identity
                                        contentItem: MaterialSymbol {
                                            anchors.centerIn: parent
                                            text: row.expanded ? "expand_less" : "expand_more"
                                            iconSize: 17
                                            color: Appearance.colors.colOnLayer1
                                        }
                                        StyledToolTip { text: row.expanded ? Translation.tr("Hide command") : Translation.tr("Show command") }
                                    }

                                    ActionButton {
                                        visible: row.process
                                        objectName: "terminate_" + row.modelData.pid
                                        text: Translation.tr("End")
                                        implicitWidth: 58
                                        implicitHeight: 28
                                        horizontalPadding: 4
                                        enabled: !tools.busy && !row.modelData.protected
                                        onClicked: tools.askTerminate(row.modelData, false)
                                    }

                                    Item {
                                        visible: row.process
                                        implicitWidth: 28
                                        implicitHeight: 28

                                        RippleButton {
                                            id: rowMenuBtn
                                            objectName: "force_" + row.modelData.pid
                                            anchors.fill: parent
                                            buttonRadius: 8
                                            colBackground: (processContextMenu.opened && processContextMenu.procData && processContextMenu.procData.pid === row.modelData.pid)
                                                ? Appearance.colors.colSecondaryContainer : "transparent"
                                            colBackgroundHover: Appearance.colors.colLayer2Hover
                                            onClicked: {
                                                root.selectedProcess = row.identity
                                                root.openProcessMenu(row.modelData, rowMenuBtn, -180 + rowMenuBtn.width, rowMenuBtn.height + 4)
                                            }
                                            contentItem: MaterialSymbol {
                                                anchors.centerIn: parent
                                                text: "more_vert"
                                                iconSize: 17
                                                color: Appearance.colors.colOnLayer1
                                            }
                                            StyledToolTip { text: Translation.tr("Process actions") }
                                        }
                                    }

                                    // VPN & Drive buttons
                                    ActionButton {
                                        visible: root.currentSubTab === 1
                                        primary: !row.modelData.active
                                        enabled: !tools.busy
                                        text: row.modelData.active ? Translation.tr("Disconnect") : Translation.tr("Connect")
                                        onClicked: tools.vpnAction(row.modelData)
                                    }
                                    ActionButton {
                                        visible: root.currentSubTab === 2
                                        objectName: "mount_" + row.modelData.device
                                        primary: !row.modelData.mounted
                                        enabled: !tools.busy && Boolean(row.modelData.safe)
                                        text: row.modelData.mounted ? Translation.tr("Unmount") : Translation.tr("Mount")
                                        onClicked: tools.askDrive(row.modelData, row.modelData.mounted ? "unmount" : "mount")
                                    }
                                    ActionButton {
                                        visible: root.currentSubTab === 2
                                        enabled: !tools.busy && Boolean(row.modelData.safe)
                                        text: Translation.tr("Safely remove")
                                        onClicked: tools.askDrive(row.modelData, "eject")
                                    }
                                }
                            }

                            // Expandable full command line box
                            Rectangle {
                                visible: row.expanded
                                Layout.fillWidth: true
                                implicitHeight: cmdLabel.implicitHeight + 12
                                radius: 10
                                color: Appearance.colors.colLayer0
                                border.width: 1
                                border.color: root.hairline

                                Label {
                                    id: cmdLabel
                                    objectName: "command_" + row.modelData.pid
                                    anchors.fill: parent
                                    anchors.margins: 8
                                    textFormat: Text.PlainText
                                    wrapMode: Text.WrapAnywhere
                                    color: Appearance.colors.colOnLayer0
                                    font.family: Appearance.font.family.monospace
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    text: row.expanded ? String(row.modelData.command ?? "") : ""
                                }
                            }
                        }

                        // Subtle row divider
                        Rectangle {
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            height: 1
                            color: root.fade(root.hairline, 0.65)
                        }
                    }
                }
            }
        }
    }

    // === SHARED OPAQUE PROCESS CONTEXT MENU (Right-click row or click ⋮) ===
    Popup {
        id: processContextMenu
        palette: root.palette
        parent: Overlay.overlay
        property var procData: null
        readonly property string procIdentity: procData ? (procData.pid + ":" + procData.start) : ""
        width: 212
        padding: 6
        modal: true
        dim: false
        Overlay.modal: Item {}
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

        enter: Transition {
            NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: root.reduceMotion ? 0 : 100; easing.type: Easing.OutCubic }
        }
        exit: Transition {
            NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: root.reduceMotion ? 0 : 80; easing.type: Easing.InCubic }
        }

        background: Rectangle {
            radius: 14
            color: root.opaqueMenuBg
            border.width: 1
            border.color: root.fade(Appearance.colors.colOutlineVariant, 0.7)
        }

        contentItem: ColumnLayout {
            spacing: 2

            MenuItemRow {
                iconName: root.expandedProcess === processContextMenu.procIdentity ? "expand_less" : "expand_more"
                labelText: root.expandedProcess === processContextMenu.procIdentity
                    ? Translation.tr("Hide command") : Translation.tr("Show command")
                onTriggered: {
                    if (processContextMenu.procIdentity)
                        root.expandedProcess = (root.expandedProcess === processContextMenu.procIdentity) ? "" : processContextMenu.procIdentity
                    processContextMenu.close()
                }
            }

            MenuItemRow {
                iconName: "content_copy"
                labelText: Translation.tr("Copy PID")
                onTriggered: {
                    if (processContextMenu.procData) {
                        tools.copyText(String(processContextMenu.procData.pid))
                        root.showToast(Translation.tr("Copied PID %1").arg(processContextMenu.procData.pid))
                    }
                    processContextMenu.close()
                }
            }

            MenuItemRow {
                iconName: "terminal"
                labelText: Translation.tr("Copy command")
                onTriggered: {
                    if (processContextMenu.procData) {
                        tools.copyText(String(processContextMenu.procData.command || processContextMenu.procData.name || ""))
                        root.showToast(Translation.tr("Copied full command"))
                    }
                    processContextMenu.close()
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.leftMargin: 8
                Layout.rightMargin: 8
                Layout.topMargin: 3
                Layout.bottomMargin: 3
                height: 1
                color: root.hairline
            }

            MenuItemRow {
                iconName: "stop_circle"
                labelText: Translation.tr("End process")
                itemEnabled: !tools.busy && Boolean(processContextMenu.procData) && !processContextMenu.procData.protected
                onTriggered: {
                    const target = processContextMenu.procData
                    processContextMenu.close()
                    if (target) tools.askTerminate(target, false)
                }
            }

            MenuItemRow {
                objectName: "menuForceKill"
                iconName: "dangerous"
                labelText: Translation.tr("Force kill (SIGKILL)")
                danger: true
                itemEnabled: !tools.busy && Boolean(processContextMenu.procData) && !processContextMenu.procData.protected
                onTriggered: {
                    const target = processContextMenu.procData
                    processContextMenu.close()
                    if (target) tools.askTerminate(target, true)
                }
            }
        }
    }

    // === CONFIRMATION DIALOG ===
    Dialog {
        id: confirmDialog
        palette: root.palette
        MaterialStyle.Material.theme: root.MaterialStyle.Material.theme
        MaterialStyle.Material.background: Appearance.colors.colLayer0
        MaterialStyle.Material.foreground: Appearance.colors.colOnLayer0
        MaterialStyle.Material.accent: Appearance.colors.colPrimary
        objectName: "systemToolsConfirmation"
        modal: true
        anchors.centerIn: Overlay.overlay
        width: Math.min(460, Math.max(280, root.width - 24))
        closePolicy: Popup.CloseOnEscape
        onRejected: tools.cancelPending()
        enter: Transition {
            NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: root.reduceMotion ? 0 : 100; easing.type: Easing.OutCubic }
        }
        exit: Transition {
            NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: root.reduceMotion ? 0 : 80; easing.type: Easing.InCubic }
        }
        background: Rectangle {
            radius: 20
            color: root.opaqueMenuBg
            border.width: 1
            border.color: root.fade(Appearance.colors.colOutlineVariant, 0.7)
        }
        contentItem: ColumnLayout {
            spacing: 12
            RowLayout {
                spacing: 8
                MaterialSymbol {
                    text: tools.pending?.force ? "dangerous" : "warning"
                    iconSize: 22
                    color: tools.pending?.force ? Appearance.m3colors.m3error : Appearance.colors.colPrimary
                }
                Label {
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    font.pixelSize: Appearance.font.pixelSize.normal
                    font.weight: Font.DemiBold
                    color: Appearance.colors.colOnLayer1
                    text: !tools.pending ? ""
                        : tools.pending.op === "terminate" ? (tools.pending.force ? Translation.tr("Force kill process?") : Translation.tr("End process?"))
                        : tools.pending.op === "vpn-action" ? (tools.pending.action === "connect" ? Translation.tr("Connect VPN?") : Translation.tr("Disconnect VPN?"))
                        : Translation.tr("Confirm removable drive action")
                }
            }
            Flickable {
                Layout.fillWidth: true
                Layout.preferredHeight: Math.min(confirmBodyLabel.implicitHeight, Math.max(80, root.height - 220))
                contentWidth: width
                contentHeight: confirmBodyLabel.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                Label {
                    id: confirmBodyLabel
                    width: parent.width
                    wrapMode: Text.Wrap
                    textFormat: Text.PlainText
                    color: root.muted
                    font.pixelSize: Appearance.font.pixelSize.small
                    text: !tools.pending ? ""
                        : tools.pending.op === "terminate" ? (tools.pending.identity.name + " (PID " + tools.pending.identity.pid + ")\n" + tools.pending.identity.command)
                        : tools.pending.op === "vpn-action" ? tools.pending.name
                        : (tools.pending.action + " " + tools.pending.identity.label + " (" + tools.pending.identity.device + ")")
                }
            }
            RowLayout {
                Layout.fillWidth: true
                Item { Layout.fillWidth: true }
                ActionButton { text: Translation.tr("Cancel"); onClicked: tools.cancelPending() }
                ActionButton {
                    primary: !(tools.pending && tools.pending.force)
                    danger: Boolean(tools.pending && tools.pending.force)
                    text: Translation.tr("Confirm")
                    onClicked: tools.confirmPending()
                }
            }
        }
    }
}

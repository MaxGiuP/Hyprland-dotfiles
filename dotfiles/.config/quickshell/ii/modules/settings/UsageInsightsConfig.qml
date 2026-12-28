pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

ContentPage {
    id: root
    forceWidth: true
    baseWidth: 880

    property var settingsHost: null
    property bool pageActive: false
    property bool panelActive: false
    readonly property bool activeView: pageActive || panelActive
    property int currentSubTab: 0
    property int selectedDays: 30
    property bool loading: false
    property string statusText: Translation.tr("Ready")
    property bool briefCopiedToast: false
    property string recFilter: "all"
    property string catalogFilter: "all"
    property string catalogQuery: ""
    property string selectedNodeId: ""
    property bool resetArmed: false

    property var report: null
    readonly property var maturity: report?.maturity ?? ({ distinct_active_days: 0, target_days: 7, total_active_hours: 0, target_hours: 15, prune_confident: false })
    readonly property var summary: report?.summary ?? ({ total_active_sec: 0, total_actions: 0, top_app: null, top_app_share: 0, keybind_uses: 0, mouse_uses: 0, shortcut_rate: 0, used_interactive: 0, total_interactive: 0, unused_interactive: 0 })
    readonly property bool isPaused: !!(report?.paused ?? false)
    readonly property var dailySeries: Array.isArray(report?.daily_series) ? report.daily_series : []
    readonly property var hourlySeries: Array.isArray(report?.hourly_series) ? report.hourly_series : []
    readonly property var topApps: Array.isArray(report?.top_apps) ? report.top_apps : []
    readonly property var topShell: Array.isArray(report?.top_shell) ? report.top_shell : []
    readonly property var historicalLaunches: Array.isArray(report?.historical_launches) ? report.historical_launches : []
    readonly property var graphData: report?.graph ?? ({ nodes: [], edges: [] })
    readonly property var graphNodes: Array.isArray(graphData?.nodes) ? graphData.nodes : []
    readonly property var graphEdges: Array.isArray(graphData?.edges) ? graphData.edges : []
    readonly property var notificationsList: Array.isArray(report?.notifications) ? report.notifications : []
    readonly property var allRecommendations: Array.isArray(report?.recommendations) ? report.recommendations : []
    readonly property var fullCatalog: Array.isArray(report?.catalog) ? report.catalog : []

    readonly property var filteredRecommendations: {
        const list = root.allRecommendations
        if (root.recFilter === "all")
            return list
        return list.filter(r => r.kind === root.recFilter)
    }

    readonly property var filteredCatalog: {
        const q = root.catalogQuery.trim().toLowerCase()
        return root.fullCatalog.filter(item => {
            if (root.catalogFilter === "used" && !(Number(item.action_count ?? 0) > 0 || Number(item.dwell_sec ?? 0) >= 1))
                return false
            if (root.catalogFilter === "unused" && (item.role === "safety" || item.role === "glanceable" || item.enabled === false || Number(item.action_count ?? 0) > 0 || Number(item.dwell_sec ?? 0) >= 1))
                return false
            if (root.catalogFilter === "glanceable" && item.role !== "glanceable")
                return false
            if (root.catalogFilter === "safety" && item.role !== "safety")
                return false
            if (q.length > 0) {
                const hay = `${item.id ?? ""} ${item.title ?? ""} ${item.category ?? ""}`.toLowerCase()
                if (!hay.includes(q))
                    return false
            }
            return true
        })
    }

    readonly property var selectedNode: {
        if (!root.selectedNodeId)
            return null
        return root.graphNodes.find(n => n.id === root.selectedNodeId) ?? null
    }

    readonly property var selectedNodeIncoming: {
        if (!root.selectedNodeId)
            return []
        return root.graphEdges.filter(e => e.dst === root.selectedNodeId).slice(0, 5)
    }

    readonly property var selectedNodeOutgoing: {
        if (!root.selectedNodeId)
            return []
        return root.graphEdges.filter(e => e.src === root.selectedNodeId).slice(0, 5)
    }

    readonly property string scriptPath: FileUtils.trimFileProtocol(Quickshell.shellPath("scripts/system/ii_usage.py"))
    readonly property string cliPath: `${Quickshell.env("HOME")}/.local/bin/ii-usage`

    readonly property var tabs: [
        { name: Translation.tr("Overview"), icon: "insights" },
        { name: Translation.tr("Workflow Graph"), icon: "hub" },
        { name: Translation.tr("Ignored & Prune"), icon: "auto_delete" },
        { name: Translation.tr("Feature Catalog"), icon: "inventory_2" }
    ]

    readonly property var dayOptions: [
        { days: 7, label: Translation.tr("7 days") },
        { days: 14, label: Translation.tr("14 days") },
        { days: 30, label: Translation.tr("30 days") },
        { days: 0, label: Translation.tr("All time") }
    ]

    function applySubTab(subTab, sectionId = "") {
        root.currentSubTab = Math.max(0, Math.min(subTab, root.tabs.length - 1))
        root.contentY = 0
        if (root.activeView && !root.report && !root.loading)
            root.refresh(false)
        Qt.callLater(() => {
            dailyCanvas.requestPaint()
            hourlyCanvas.requestPaint()
            graphCanvas.requestPaint()
        })
    }

    function diagnosticState() {
        return {
            subTab: root.currentSubTab,
            days: root.selectedDays,
            hasReport: root.report !== null,
            nodes: root.graphNodes.length,
            recommendations: root.allRecommendations.length,
            catalogCount: root.fullCatalog.length
        }
    }

    function navigate(page, subTab = -1, sectionId = "") {
        if (root.settingsHost && typeof root.settingsHost.applyNavigation === "function") {
            const idx = typeof page === "string" ? SettingsCatalog.indexOf(page) : page
            root.settingsHost.applyNavigation(idx, subTab, sectionId)
        }
    }

    function formatDuration(sec) {
        const total = Math.max(0, Math.round(Number(sec ?? 0)))
        if (total < 60) return `${total}s`
        const mins = Math.floor(total / 60)
        if (mins < 60) return `${mins}m`
        const hrs = Math.floor(mins / 60)
        const rem = mins % 60
        return rem > 0 ? `${hrs}h ${rem}m` : `${hrs}h`
    }

    function nodeColor(category) {
        if (category === "app") return Appearance.colors.colPrimary
        if (category === "surface") return Appearance.m3colors.m3tertiary ?? "#7e5260"
        if (category === "sidebar_left" || category === "overlay") return Appearance.m3colors.m3secondary ?? "#565e71"
        return Appearance.m3colors.m3outline
    }

    function refresh(flushShellFirst = true) {
        if (root.loading)
            return
        root.loading = true
        root.briefCopiedToast = false
        root.statusText = flushShellFirst
            ? Translation.tr("Flushing live shell telemetry…")
            : Translation.tr("Loading usage report…")
        if (flushShellFirst) {
            flushProc.running = true
        } else {
            runReportProc()
        }
    }

    function runReportProc() {
        reportProc.command = ["python3", root.scriptPath, "report", "--days", String(root.selectedDays), "--json"]
        reportProc.running = true
    }

    function setOverride(featureId, status) {
        if (!featureId || overrideProc.running)
            return
        overrideProc.command = ["python3", root.scriptPath, "override", featureId, status]
        overrideProc.running = true
    }

    function togglePause() {
        if (pauseProc.running)
            return
        pauseProc.command = ["python3", root.scriptPath, "pause", root.isPaused ? "off" : "on"]
        pauseProc.running = true
    }

    function confirmReset() {
        if (!root.resetArmed) {
            root.resetArmed = true
            resetArmTimer.restart()
            return
        }
        root.resetArmed = false
        resetArmTimer.stop()
        if (!resetProc.running) {
            resetProc.command = ["python3", root.scriptPath, "reset", "--confirm"]
            resetProc.running = true
        }
    }

    onActiveViewChanged: {
        if (root.activeView && !root.loading)
            root.refresh(true)
    }

    Timer {
        id: resetArmTimer
        interval: 6000
        repeat: false
        onTriggered: root.resetArmed = false
    }

    Process {
        id: flushProc
        command: ["timeout", "1.5s", "qs", "-c", "ii", "ipc", "call", "usageTracker", "flush"]
        onExited: (code, status) => root.runReportProc()
    }

    Process {
        id: reportProc
        stdout: StdioCollector {
            id: reportCollector
            onStreamFinished: {
                root.loading = false
                try {
                    const data = JSON.parse(reportCollector.text)
                    if (data && data.ok) {
                        root.report = data
                        if (root.selectedNodeId && !root.graphNodes.some(n => n.id === root.selectedNodeId))
                            root.selectedNodeId = ""
                        const activeDays = Number(data.maturity?.distinct_active_days ?? 0)
                        root.statusText = data.paused
                            ? Translation.tr("Tracking paused")
                            : Translation.tr("Updated · %1 active day(s) recorded").arg(activeDays)
                        dailyCanvas.requestPaint()
                        hourlyCanvas.requestPaint()
                        graphCanvas.requestPaint()
                    } else {
                        root.statusText = Translation.tr("Usage report unavailable")
                    }
                } catch (e) {
                    root.statusText = Translation.tr("Failed to parse usage report")
                }
            }
        }
        onExited: (code, status) => {
            if (code !== 0) {
                root.loading = false
                root.statusText = Translation.tr("Usage collector returned an error")
            }
        }
    }

    Process {
        id: copyBriefProc
        command: ["bash", "-lc", `python3 "${root.scriptPath}" brief --days ${root.selectedDays} --markdown | wl-copy`]
        onExited: (code, status) => {
            if (code === 0) {
                root.briefCopiedToast = true
                root.statusText = Translation.tr("Copied AI usage brief to clipboard")
            } else {
                root.statusText = Translation.tr("Failed to copy usage brief")
            }
        }
    }

    Process {
        id: overrideProc
        onExited: (code, status) => {
            if (code === 0)
                root.refresh(false)
        }
    }

    Process {
        id: pauseProc
        onExited: (code, status) => {
            if (code === 0)
                root.refresh(false)
        }
    }

    Process {
        id: resetProc
        onExited: (code, status) => {
            if (code === 0) {
                root.selectedNodeId = ""
                root.refresh(false)
            }
        }
    }

    component KpiCard: Rectangle {
        id: card
        property string label: ""
        property string value: "—"
        property string sublabel: ""
        property string iconName: "analytics"
        Layout.fillWidth: true
        Layout.minimumWidth: 160
        implicitHeight: kpiCol.implicitHeight + 24
        radius: Appearance.rounding.normal
        color: Appearance.colors.colLayer1

        ColumnLayout {
            id: kpiCol
            anchors.fill: parent
            anchors.margins: 12
            spacing: 4

            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                MaterialSymbol {
                    text: card.iconName
                    iconSize: 16
                    color: Appearance.colors.colPrimary
                }
                StyledText {
                    Layout.fillWidth: true
                    text: card.label
                    color: Appearance.m3colors.m3onSurfaceVariant
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    elide: Text.ElideRight
                }
            }

            StyledText {
                Layout.fillWidth: true
                textFormat: Text.PlainText
                text: card.value
                color: Appearance.colors.colOnLayer1
                font.pixelSize: Appearance.font.pixelSize.large
                font.weight: Font.DemiBold
                elide: Text.ElideRight
            }

            StyledText {
                Layout.fillWidth: true
                textFormat: Text.PlainText
                text: card.sublabel
                color: Appearance.m3colors.m3onSurfaceVariant
                font.pixelSize: Appearance.font.pixelSize.smaller
                elide: Text.ElideRight
            }
        }
    }

    SecondaryTabBar {
        Layout.fillWidth: true
        currentIndex: root.currentSubTab
        onCurrentIndexChanged: root.applySubTab(currentIndex)

        Repeater {
            model: root.tabs
            delegate: SecondaryTabButton {
                required property var modelData
                buttonIcon: modelData.icon
                buttonText: modelData.name
            }
        }
    }

    // Toolbar row shared across tabs
    RowLayout {
        Layout.fillWidth: true
        spacing: 8

        RowLayout {
            spacing: 6
            Repeater {
                model: root.dayOptions
                delegate: RippleButton {
                    required property var modelData
                    readonly property bool selected: root.selectedDays === modelData.days
                    buttonRadius: Appearance.rounding.full
                    implicitHeight: 32
                    implicitWidth: dayLbl.implicitWidth + 20
                    colBackground: selected ? Appearance.colors.colSecondaryContainer : Appearance.colors.colLayer1
                    onClicked: {
                        if (root.selectedDays !== modelData.days) {
                            root.selectedDays = modelData.days
                            root.refresh(false)
                        }
                    }
                    contentItem: StyledText {
                        id: dayLbl
                        anchors.centerIn: parent
                        text: modelData.label
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: parent.selected ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnLayer1
                    }
                }
            }
        }

        Item { Layout.fillWidth: true }

        RippleButtonWithIcon {
            materialIcon: "sync"
            mainText: Translation.tr("Refresh")
            enabled: !root.loading
            onClicked: root.refresh(true)
        }

        RippleButtonWithIcon {
            materialIcon: "content_copy"
            mainText: Translation.tr("Copy AI brief")
            enabled: !copyBriefProc.running
            onClicked: {
                copyBriefProc.command = ["bash", "-lc", `python3 "${root.scriptPath}" brief --days ${root.selectedDays} --markdown | wl-copy`]
                copyBriefProc.running = true
            }
        }

        RippleButtonWithIcon {
            materialIcon: root.isPaused ? "play_arrow" : "pause"
            mainText: root.isPaused ? Translation.tr("Resume") : Translation.tr("Pause")
            enabled: !pauseProc.running
            onClicked: root.togglePause()
        }
    }

    StyledText {
        Layout.fillWidth: true
        textFormat: Text.PlainText
        text: root.statusText
        color: root.briefCopiedToast ? Appearance.colors.colPrimary : Appearance.m3colors.m3onSurfaceVariant
        font.pixelSize: Appearance.font.pixelSize.smaller
        wrapMode: Text.Wrap
    }

    // ==================== TAB 0: OVERVIEW ====================
    ColumnLayout {
        visible: root.currentSubTab === 0
        Layout.fillWidth: true
        spacing: 18

        GridLayout {
            Layout.fillWidth: true
            columns: width < 680 ? 2 : 4
            columnSpacing: 10
            rowSpacing: 10

            KpiCard {
                iconName: "schedule"
                label: Translation.tr("Active desktop time")
                value: root.formatDuration(root.summary.total_active_sec)
                sublabel: root.maturity.prune_confident
                    ? Translation.tr("Confident baseline (%1d)").arg(root.maturity.distinct_active_days)
                    : Translation.tr("Observing %1/%2 active days").arg(root.maturity.distinct_active_days).arg(root.maturity.target_days)
            }

            KpiCard {
                iconName: "apps"
                label: Translation.tr("Top application")
                value: root.summary.top_app ? String(root.summary.top_app.label) : Translation.tr("Collecting…")
                sublabel: root.summary.top_app
                    ? `${Math.round(Number(root.summary.top_app_share ?? 0) * 100)}% · ${root.formatDuration(root.summary.top_app.dwell_sec)}`
                    : Translation.tr("No live app focus yet")
            }

            KpiCard {
                iconName: "keyboard"
                label: Translation.tr("Shortcut vs click")
                value: (Number(root.summary.keybind_uses ?? 0) + Number(root.summary.mouse_uses ?? 0)) > 0
                    ? `${Math.round(Number(root.summary.shortcut_rate ?? 0) * 100)}%`
                    : "—"
                sublabel: Translation.tr("%1 keys · %2 clicks").arg(root.summary.keybind_uses ?? 0).arg(root.summary.mouse_uses ?? 0)
            }

            KpiCard {
                iconName: "inventory_2"
                label: Translation.tr("Feature coverage")
                value: `${root.summary.used_interactive ?? 0} / ${root.summary.total_interactive ?? 0}`
                sublabel: Translation.tr("%1 interactive unused").arg(root.summary.unused_interactive ?? 0)
            }
        }

        ContentSection {
            icon: "bar_chart"
            title: Translation.tr("Daily active time")
            description: Translation.tr("Tracked foreground desktop activity per day (local SQLite store, no window titles or URLs)")

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 168
                radius: Appearance.rounding.normal
                color: Appearance.colors.colLayer1

                Canvas {
                    id: dailyCanvas
                    anchors.fill: parent
                    anchors.margins: 14
                    onWidthChanged: requestPaint()
                    onHeightChanged: requestPaint()
                    onPaint: {
                        const w = Number(width)
                        const h = Number(height)
                        if (!Number.isFinite(w) || !Number.isFinite(h) || w <= 0 || h <= 0)
                            return
                        const ctx = getContext("2d")
                        if (!ctx) return
                        ctx.clearRect(0, 0, w, h)
                        const data = root.dailySeries
                        if (!data || data.length === 0) return
                        let maxVal = 60
                        for (let i = 0; i < data.length; ++i)
                            maxVal = Math.max(maxVal, Number(data[i].active_sec ?? 0))
                        const chartH = h - 22
                        const gap = Math.max(2, Math.min(6, w / (data.length * 4)))
                        const barW = Math.max(3, (w - gap * (data.length - 1)) / data.length)
                        ctx.fillStyle = Appearance.colors.colPrimary
                        for (let i = 0; i < data.length; ++i) {
                            const val = Number(data[i].active_sec ?? 0)
                            const bh = val > 0 ? Math.max(3, (val / maxVal) * chartH) : 2
                            const x = i * (barW + gap)
                            const y = chartH - bh
                            ctx.globalAlpha = val > 0 ? 0.88 : 0.16
                            ctx.fillRect(x, y, barW, bh)
                        }
                        ctx.globalAlpha = 0.72
                        ctx.fillStyle = Appearance.m3colors.m3onSurfaceVariant
                        ctx.font = "11px sans-serif"
                        ctx.textAlign = "left"
                        ctx.fillText(String(data[0].day ?? "").slice(5), 0, h - 4)
                        if (data.length > 2) {
                            ctx.textAlign = "center"
                            const mid = data[Math.floor(data.length / 2)]
                            ctx.fillText(String(mid.day ?? "").slice(5), w / 2, h - 4)
                        }
                        ctx.textAlign = "right"
                        ctx.fillText(String(data[data.length - 1].day ?? "").slice(5), w, h - 4)
                        ctx.fillText(root.formatDuration(maxVal), w, 10)
                    }
                }
            }
        }

        ContentSection {
            icon: "schedule"
            title: Translation.tr("24-hour activity rhythm")
            description: Translation.tr("When you spend active desktop time across hours of the day")

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 140
                radius: Appearance.rounding.normal
                color: Appearance.colors.colLayer1

                Canvas {
                    id: hourlyCanvas
                    anchors.fill: parent
                    anchors.margins: 14
                    onWidthChanged: requestPaint()
                    onHeightChanged: requestPaint()
                    onPaint: {
                        const w = Number(width)
                        const h = Number(height)
                        if (!Number.isFinite(w) || !Number.isFinite(h) || w <= 0 || h <= 0)
                            return
                        const ctx = getContext("2d")
                        if (!ctx) return
                        ctx.clearRect(0, 0, w, h)
                        const data = root.hourlySeries
                        if (!data || data.length === 0) return
                        let maxVal = 60
                        for (let i = 0; i < data.length; ++i)
                            maxVal = Math.max(maxVal, Number(data[i].active_sec ?? 0))
                        const chartH = h - 22
                        const gap = 4
                        const barW = Math.max(4, (w - gap * (data.length - 1)) / data.length)
                        ctx.fillStyle = Appearance.m3colors.m3tertiary ?? Appearance.colors.colPrimary
                        for (let i = 0; i < data.length; ++i) {
                            const val = Number(data[i].active_sec ?? 0)
                            const bh = val > 0 ? Math.max(3, (val / maxVal) * chartH) : 2
                            const x = i * (barW + gap)
                            const y = chartH - bh
                            ctx.globalAlpha = val > 0 ? 0.85 : 0.16
                            ctx.fillRect(x, y, barW, bh)
                        }
                        ctx.globalAlpha = 0.72
                        ctx.fillStyle = Appearance.m3colors.m3onSurfaceVariant
                        ctx.font = "11px sans-serif"
                        ctx.textAlign = "center"
                        for (const hr of [0, 6, 12, 18, 23]) {
                            const x = hr * (barW + gap) + barW / 2
                            ctx.fillText(String(hr).padStart(2, "0") + "h", Math.max(12, Math.min(w - 12, x)), h - 4)
                        }
                    }
                }
            }
        }

        GridLayout {
            Layout.fillWidth: true
            columns: width < 680 ? 1 : 2
            columnSpacing: 16
            rowSpacing: 16

            ContentSection {
                icon: "apps"
                title: Translation.tr("Top applications")
                description: root.topApps.length > 0
                    ? Translation.tr("Ranked by active foreground dwell time")
                    : Translation.tr("Historical launcher counts shown until live focus builds up")

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    Repeater {
                        model: root.topApps.length > 0 ? root.topApps : root.historicalLaunches
                        delegate: Rectangle {
                            required property var modelData
                            readonly property bool isLive: root.topApps.length > 0
                            readonly property real maxRef: {
                                const arr = isLive ? root.topApps : root.historicalLaunches
                                if (!arr.length) return 1
                                return Math.max(1, Number(isLive ? arr[0].dwell_sec : arr[0].launches))
                            }
                            readonly property real curVal: Number(isLive ? modelData.dwell_sec : modelData.launches)
                            Layout.fillWidth: true
                            implicitHeight: 40
                            radius: Appearance.rounding.small
                            color: Appearance.colors.colLayer1

                            Rectangle {
                                anchors.left: parent.left
                                anchors.top: parent.top
                                anchors.bottom: parent.bottom
                                width: Math.max(4, parent.width * Math.min(1, parent.curVal / parent.maxRef))
                                radius: Appearance.rounding.small
                                color: Appearance.colors.colPrimary
                                opacity: 0.16
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 12
                                anchors.rightMargin: 12
                                StyledText {
                                    Layout.fillWidth: true
                                    textFormat: Text.PlainText
                                    text: String(modelData.label ?? modelData.id)
                                    color: Appearance.colors.colOnLayer1
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    elide: Text.ElideRight
                                }
                                StyledText {
                                    textFormat: Text.PlainText
                                    text: parent.parent.isLive
                                        ? `${root.formatDuration(modelData.dwell_sec)} · ${modelData.action_count}×`
                                        : `${modelData.launches}× launched`
                                    color: Appearance.m3colors.m3onSurfaceVariant
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                }
                            }
                        }
                    }

                    StyledText {
                        visible: root.topApps.length === 0 && root.historicalLaunches.length === 0
                        Layout.fillWidth: true
                        text: Translation.tr("No application activity recorded yet.")
                        color: Appearance.m3colors.m3onSurfaceVariant
                        font.pixelSize: Appearance.font.pixelSize.small
                    }
                }
            }

            ContentSection {
                icon: "widgets"
                title: Translation.tr("Top shell surfaces & tools")
                description: Translation.tr("Most opened sidebars, overlays, and settings pages")

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    Repeater {
                        model: root.topShell
                        delegate: Rectangle {
                            required property var modelData
                            readonly property real maxRef: root.topShell.length ? Math.max(1, Number(root.topShell[0].action_count)) : 1
                            Layout.fillWidth: true
                            implicitHeight: 40
                            radius: Appearance.rounding.small
                            color: Appearance.colors.colLayer1

                            Rectangle {
                                anchors.left: parent.left
                                anchors.top: parent.top
                                anchors.bottom: parent.bottom
                                width: Math.max(4, parent.width * Math.min(1, Number(modelData.action_count ?? 0) / parent.maxRef))
                                radius: Appearance.rounding.small
                                color: Appearance.m3colors.m3secondary ?? Appearance.colors.colPrimary
                                opacity: 0.18
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 12
                                anchors.rightMargin: 12
                                StyledText {
                                    Layout.fillWidth: true
                                    textFormat: Text.PlainText
                                    text: String(modelData.label ?? modelData.id)
                                    color: Appearance.colors.colOnLayer1
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    elide: Text.ElideRight
                                }
                                StyledText {
                                    textFormat: Text.PlainText
                                    text: `${Number(modelData.action_count ?? 0)}× · ${root.formatDuration(modelData.dwell_sec)}`
                                    color: Appearance.m3colors.m3onSurfaceVariant
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                }
                            }
                        }
                    }

                    StyledText {
                        visible: root.topShell.length === 0
                        Layout.fillWidth: true
                        text: Translation.tr("No shell feature interactions recorded yet.")
                        color: Appearance.m3colors.m3onSurfaceVariant
                        font.pixelSize: Appearance.font.pixelSize.small
                    }
                }
            }
        }
    }

    // ==================== TAB 1: WORKFLOW GRAPH ====================
    ColumnLayout {
        visible: root.currentSubTab === 1
        Layout.fillWidth: true
        spacing: 16

        ContentSection {
            icon: "hub"
            title: Translation.tr("Workflow transition map")
            description: Translation.tr("Directed switches between apps, shell surfaces, sidebar tools, and workspaces. Click a node to inspect paths.")

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 380
                radius: Appearance.rounding.normal
                color: Appearance.colors.colLayer1
                clip: true

                Canvas {
                    id: graphCanvas
                    anchors.fill: parent
                    onWidthChanged: requestPaint()
                    onHeightChanged: requestPaint()
                    onPaint: {
                        const w = Number(width)
                        const h = Number(height)
                        if (!Number.isFinite(w) || !Number.isFinite(h) || w <= 0 || h <= 0)
                            return
                        const ctx = getContext("2d")
                        if (!ctx) return
                        ctx.clearRect(0, 0, w, h)
                        const nodes = root.graphNodes
                        const edges = root.graphEdges
                        if (!nodes.length) return

                        const byId = {}
                        let maxScore = 1
                        for (let i = 0; i < nodes.length; ++i) {
                            byId[nodes[i].id] = nodes[i]
                            maxScore = Math.max(maxScore, Number(nodes[i].score ?? 1))
                        }
                        let maxEdge = 1
                        for (let i = 0; i < edges.length; ++i)
                            maxEdge = Math.max(maxEdge, Number(edges[i].count ?? 1))

                        // Draw curved directed edges
                        for (let i = 0; i < edges.length; ++i) {
                            const e = edges[i]
                            const a = byId[e.src]
                            const b = byId[e.dst]
                            if (!a || !b) continue
                            const ax = a.x * w
                            const ay = a.y * h
                            const bx = b.x * w
                            const by = b.y * h
                            const selected = !root.selectedNodeId || e.src === root.selectedNodeId || e.dst === root.selectedNodeId
                            const ratio = Number(e.count ?? 1) / maxEdge
                            const mx = (ax + bx) / 2
                            const my = (ay + by) / 2
                            const dx = bx - ax
                            const dy = by - ay
                            const cx = mx - dy * 0.14
                            const cy = my + dx * 0.14

                            ctx.beginPath()
                            ctx.moveTo(ax, ay)
                            ctx.quadraticCurveTo(cx, cy, bx, by)
                            ctx.strokeStyle = root.selectedNodeId && selected ? Appearance.colors.colPrimary : Appearance.m3colors.m3outline
                            ctx.lineWidth = 1.2 + ratio * 3.8
                            ctx.globalAlpha = selected ? (0.28 + ratio * 0.58) : 0.08
                            ctx.stroke()
                        }

                        // Draw nodes
                        ctx.globalAlpha = 1
                        for (let i = 0; i < nodes.length; ++i) {
                            const n = nodes[i]
                            const nx = n.x * w
                            const ny = n.y * h
                            const r = 10 + Math.sqrt(Math.max(0.1, Number(n.score ?? 1) / maxScore)) * 12
                            const isSel = root.selectedNodeId === n.id
                            const isNeighbor = !root.selectedNodeId || isSel || edges.some(e =>
                                (e.src === root.selectedNodeId && e.dst === n.id) ||
                                (e.dst === root.selectedNodeId && e.src === n.id)
                            )

                            ctx.globalAlpha = isNeighbor ? 1.0 : 0.28
                            ctx.beginPath()
                            ctx.arc(nx, ny, r, 0, Math.PI * 2)
                            ctx.fillStyle = root.nodeColor(n.category)
                            ctx.fill()

                            if (isSel) {
                                ctx.lineWidth = 3
                                ctx.strokeStyle = Appearance.colors.colOnLayer1
                                ctx.stroke()
                            }

                            ctx.font = "12px sans-serif"
                            ctx.fillStyle = Appearance.colors.colOnLayer1
                            ctx.textAlign = nx < w / 2 ? "right" : "left"
                            const labelX = nx < w / 2 ? nx - r - 8 : nx + r + 8
                            const rawLabel = String(n.label ?? n.id)
                            const clipped = rawLabel.length > 22 ? rawLabel.slice(0, 21) + "…" : rawLabel
                            ctx.fillText(clipped, labelX, ny + 4)
                        }
                        ctx.globalAlpha = 1
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    onClicked: mouse => {
                        const w = width
                        const h = height
                        let hit = ""
                        let bestDist = 36
                        for (const n of root.graphNodes) {
                            const dx = mouse.x - n.x * w
                            const dy = mouse.y - n.y * h
                            const d = Math.sqrt(dx * dx + dy * dy)
                            if (d < bestDist) {
                                bestDist = d
                                hit = n.id
                            }
                        }
                        root.selectedNodeId = (hit && hit === root.selectedNodeId) ? "" : hit
                        graphCanvas.requestPaint()
                    }
                }

                StyledText {
                    visible: root.graphNodes.length === 0
                    anchors.centerIn: parent
                    text: Translation.tr("Switch between apps and shell panels to populate your workflow graph.")
                    color: Appearance.m3colors.m3onSurfaceVariant
                    font.pixelSize: Appearance.font.pixelSize.small
                }
            }

            // Legend row
            RowLayout {
                Layout.fillWidth: true
                spacing: 16
                Repeater {
                    model: [
                        { cat: "app", label: Translation.tr("Applications") },
                        { cat: "surface", label: Translation.tr("Shell surfaces") },
                        { cat: "sidebar_left", label: Translation.tr("Tools & overlays") },
                        { cat: "workspace", label: Translation.tr("Workspaces") }
                    ]
                    delegate: RowLayout {
                        required property var modelData
                        spacing: 6
                        Rectangle {
                            width: 10
                            height: 10
                            radius: 5
                            color: root.nodeColor(modelData.cat)
                        }
                        StyledText {
                            text: modelData.label
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: Appearance.m3colors.m3onSurfaceVariant
                        }
                    }
                }
                Item { Layout.fillWidth: true }
                RippleButton {
                    visible: root.selectedNodeId.length > 0
                    buttonRadius: Appearance.rounding.full
                    implicitHeight: 28
                    implicitWidth: clearNodeLbl.implicitWidth + 18
                    colBackground: Appearance.colors.colLayer2
                    onClicked: {
                        root.selectedNodeId = ""
                        graphCanvas.requestPaint()
                    }
                    contentItem: StyledText {
                        id: clearNodeLbl
                        anchors.centerIn: parent
                        text: Translation.tr("Clear selection")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colOnLayer1
                    }
                }
            }

            // Selected node inspector
            Rectangle {
                visible: root.selectedNode !== null
                Layout.fillWidth: true
                implicitHeight: inspCol.implicitHeight + 20
                radius: Appearance.rounding.normal
                color: Appearance.colors.colLayer1

                ColumnLayout {
                    id: inspCol
                    anchors.fill: parent
                    anchors.margins: 10
                    spacing: 6

                    StyledText {
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: root.selectedNode ? `${root.selectedNode.label} · ${root.formatDuration(root.selectedNode.dwell_sec)} · ${root.selectedNode.action_count} actions` : ""
                        font.weight: Font.DemiBold
                        color: Appearance.colors.colOnLayer1
                    }
                    StyledText {
                        visible: root.selectedNodeIncoming.length > 0
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: Translation.tr("From: ") + root.selectedNodeIncoming.map(e => `${e.src_label} (${e.count}×)`).join(", ")
                        color: Appearance.m3colors.m3onSurfaceVariant
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        wrapMode: Text.Wrap
                    }
                    StyledText {
                        visible: root.selectedNodeOutgoing.length > 0
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: Translation.tr("Next: ") + root.selectedNodeOutgoing.map(e => `${e.dst_label} (${e.count}×, ${Math.round(e.probability * 100)}%)`).join(", ")
                        color: Appearance.m3colors.m3onSurfaceVariant
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        wrapMode: Text.Wrap
                    }
                }
            }
        }

        ContentSection {
            icon: "timeline"
            title: Translation.tr("Top workflow sequences")
            description: Translation.tr("Most frequent consecutive transitions")

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 6

                Repeater {
                    model: root.graphEdges.slice(0, 12)
                    delegate: Rectangle {
                        required property var modelData
                        Layout.fillWidth: true
                        implicitHeight: 38
                        radius: Appearance.rounding.small
                        color: Appearance.colors.colLayer1

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            spacing: 8
                            StyledText {
                                Layout.fillWidth: true
                                textFormat: Text.PlainText
                                text: `${modelData.src_label}  →  ${modelData.dst_label}`
                                color: Appearance.colors.colOnLayer1
                                font.pixelSize: Appearance.font.pixelSize.small
                                elide: Text.ElideRight
                            }
                            StyledText {
                                textFormat: Text.PlainText
                                text: `${modelData.count}× · ${Math.round(Number(modelData.probability ?? 0) * 100)}%`
                                color: Appearance.m3colors.m3onSurfaceVariant
                                font.pixelSize: Appearance.font.pixelSize.smaller
                            }
                        }
                    }
                }

                StyledText {
                    visible: root.graphEdges.length === 0
                    Layout.fillWidth: true
                    text: Translation.tr("No transitions recorded in this time window.")
                    color: Appearance.m3colors.m3onSurfaceVariant
                    font.pixelSize: Appearance.font.pixelSize.small
                }
            }
        }
    }

    // ==================== TAB 2: IGNORED & PRUNE ====================
    ColumnLayout {
        visible: root.currentSubTab === 2
        Layout.fillWidth: true
        spacing: 16

        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            Repeater {
                model: [
                    { id: "all", label: Translation.tr("All") },
                    { id: "promote", label: Translation.tr("Promote") },
                    { id: "shortcut", label: Translation.tr("Shortcuts") },
                    { id: "declutter", label: Translation.tr("Declutter") },
                    { id: "prune", label: Translation.tr("Prune / Unused") }
                ]
                delegate: RippleButton {
                    required property var modelData
                    readonly property bool selected: root.recFilter === modelData.id
                    buttonRadius: Appearance.rounding.full
                    implicitHeight: 30
                    implicitWidth: recTabLbl.implicitWidth + 18
                    colBackground: selected ? Appearance.colors.colSecondaryContainer : Appearance.colors.colLayer1
                    onClicked: root.recFilter = modelData.id
                    contentItem: StyledText {
                        id: recTabLbl
                        anchors.centerIn: parent
                        text: modelData.label
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: parent.selected ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnLayer1
                    }
                }
            }
        }

        ContentSection {
            icon: "lightbulb"
            title: Translation.tr("Recommendations & cleanup audit")
            description: root.maturity.prune_confident
                ? Translation.tr("Sufficient history collected — prune candidates are ready to act on.")
                : Translation.tr("Early observation (%1/%2 active days) — zero-use items are marked preliminary to avoid removing weekly tools.").arg(root.maturity.distinct_active_days).arg(root.maturity.target_days)

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 8

                Repeater {
                    model: root.filteredRecommendations
                    delegate: Rectangle {
                        required property var modelData
                        readonly property string kind: String(modelData.kind ?? "prune")
                        readonly property string iconName: kind === "shortcut" ? "keyboard" : (kind === "promote" ? "push_pin" : (kind === "declutter" ? "notifications_off" : "auto_delete"))
                        Layout.fillWidth: true
                        implicitHeight: recRow.implicitHeight + 20
                        radius: Appearance.rounding.normal
                        color: Appearance.colors.colLayer1

                        RowLayout {
                            id: recRow
                            anchors.fill: parent
                            anchors.margins: 10
                            spacing: 10

                            MaterialSymbol {
                                text: parent.parent.iconName
                                iconSize: 20
                                color: modelData.preliminary ? Appearance.m3colors.m3onSurfaceVariant : Appearance.colors.colPrimary
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                spacing: 2

                                StyledText {
                                    Layout.fillWidth: true
                                    textFormat: Text.PlainText
                                    text: String(modelData.title ?? "")
                                    color: Appearance.colors.colOnLayer1
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    font.weight: Font.Medium
                                    wrapMode: Text.Wrap
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    textFormat: Text.PlainText
                                    text: String(modelData.evidence ?? "")
                                    color: Appearance.m3colors.m3onSurfaceVariant
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    wrapMode: Text.Wrap
                                }
                            }

                            RippleButton {
                                visible: !!modelData.settings_page
                                buttonRadius: Appearance.rounding.full
                                implicitHeight: 30
                                implicitWidth: openLbl.implicitWidth + 16
                                colBackground: Appearance.colors.colLayer2
                                onClicked: root.navigate(String(modelData.settings_page), Number(modelData.sub_tab ?? -1))
                                contentItem: StyledText {
                                    id: openLbl
                                    anchors.centerIn: parent
                                    text: Translation.tr("Open")
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    color: Appearance.colors.colOnLayer1
                                }
                            }

                            RippleButton {
                                buttonRadius: Appearance.rounding.full
                                implicitHeight: 30
                                implicitWidth: exemptLbl.implicitWidth + 16
                                colBackground: Appearance.colors.colLayer2
                                onClicked: root.setOverride(String(modelData.feature_id), "exempt")
                                contentItem: StyledText {
                                    id: exemptLbl
                                    anchors.centerIn: parent
                                    text: Translation.tr("Exempt")
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    color: Appearance.m3colors.m3onSurfaceVariant
                                }
                            }
                        }
                    }
                }

                StyledText {
                    visible: root.filteredRecommendations.length === 0
                    Layout.fillWidth: true
                    text: Translation.tr("No recommendations in this category right now.")
                    color: Appearance.m3colors.m3onSurfaceVariant
                    font.pixelSize: Appearance.font.pixelSize.small
                }
            }
        }

        ContentSection {
            icon: "notifications"
            title: Translation.tr("Notification signal-to-noise")
            description: Translation.tr("Popup senders ranked by ignored percentage (dismissed or expired without clicking)")

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 6

                Repeater {
                    model: root.notificationsList
                    delegate: Rectangle {
                        required property var modelData
                        Layout.fillWidth: true
                        implicitHeight: 40
                        radius: Appearance.rounding.small
                        color: Appearance.colors.colLayer1

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            spacing: 10
                            StyledText {
                                Layout.fillWidth: true
                                textFormat: Text.PlainText
                                text: String(modelData.app_name ?? "")
                                color: Appearance.colors.colOnLayer1
                                font.pixelSize: Appearance.font.pixelSize.small
                                elide: Text.ElideRight
                            }
                            StyledText {
                                textFormat: Text.PlainText
                                text: `${modelData.shown} shown · ${modelData.activated} clicked · ${modelData.dismissed} dismissed · ${modelData.expired} expired`
                                color: Appearance.m3colors.m3onSurfaceVariant
                                font.pixelSize: Appearance.font.pixelSize.smaller
                            }
                            StyledText {
                                textFormat: Text.PlainText
                                text: `${Math.round(Number(modelData.ignored_rate ?? 0) * 100)}% ignored`
                                color: Number(modelData.ignored_rate ?? 0) >= 0.85 ? Appearance.colors.colError : Appearance.colors.colOnLayer1
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                font.weight: Font.Medium
                            }
                        }
                    }
                }

                StyledText {
                    visible: root.notificationsList.length === 0
                    Layout.fillWidth: true
                    text: Translation.tr("No notification popup outcomes recorded yet.")
                    color: Appearance.m3colors.m3onSurfaceVariant
                    font.pixelSize: Appearance.font.pixelSize.small
                }
            }
        }

        ContentSection {
            icon: "privacy_tip"
            title: Translation.tr("Privacy & maintenance")
            description: Translation.tr("Stored locally in ~/.local/state/ii-usage/usage.db (mode 0700). Never records window titles, URLs, clipboard text, or keystrokes.")

            ConfigRow {
                uniform: true
                RippleButtonWithIcon {
                    Layout.fillWidth: true
                    materialIcon: root.isPaused ? "play_arrow" : "pause"
                    mainText: root.isPaused ? Translation.tr("Resume tracking") : Translation.tr("Pause tracking")
                    onClicked: root.togglePause()
                }
                RippleButtonWithIcon {
                    Layout.fillWidth: true
                    materialIcon: "delete_forever"
                    mainText: root.resetArmed ? Translation.tr("Click again to confirm reset") : Translation.tr("Reset usage database")
                    onClicked: root.confirmReset()
                }
            }
        }
    }

    // ==================== TAB 3: FEATURE CATALOG ====================
    ColumnLayout {
        visible: root.currentSubTab === 3
        Layout.fillWidth: true
        spacing: 14

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            MaterialTextField {
                Layout.fillWidth: true
                placeholderText: Translation.tr("Filter catalog (surface, tool, keybind, service)…")
                text: root.catalogQuery
                onTextChanged: root.catalogQuery = text
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            Repeater {
                model: [
                    { id: "all", label: Translation.tr("All") },
                    { id: "used", label: Translation.tr("Used") },
                    { id: "unused", label: Translation.tr("Unused") },
                    { id: "glanceable", label: Translation.tr("Glanceable") },
                    { id: "safety", label: Translation.tr("Safety") }
                ]
                delegate: RippleButton {
                    required property var modelData
                    readonly property bool selected: root.catalogFilter === modelData.id
                    buttonRadius: Appearance.rounding.full
                    implicitHeight: 30
                    implicitWidth: catTabLbl.implicitWidth + 18
                    colBackground: selected ? Appearance.colors.colSecondaryContainer : Appearance.colors.colLayer1
                    onClicked: root.catalogFilter = modelData.id
                    contentItem: StyledText {
                        id: catTabLbl
                        anchors.centerIn: parent
                        text: modelData.label
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: parent.selected ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnLayer1
                    }
                }
            }

            Item { Layout.fillWidth: true }
            StyledText {
                text: Translation.tr("%1 items").arg(root.filteredCatalog.length)
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.m3colors.m3onSurfaceVariant
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 6

            Repeater {
                model: root.filteredCatalog.slice(0, 120)
                delegate: Rectangle {
                    required property var modelData
                    Layout.fillWidth: true
                    implicitHeight: catRow.implicitHeight + 16
                    radius: Appearance.rounding.small
                    color: Appearance.colors.colLayer1

                    RowLayout {
                        id: catRow
                        anchors.fill: parent
                        anchors.margins: 8
                        spacing: 10

                        MaterialSymbol {
                            text: String(modelData.icon ?? "extension")
                            iconSize: 18
                            color: Appearance.m3colors.m3onSurfaceVariant
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            spacing: 2
                            StyledText {
                                Layout.fillWidth: true
                                textFormat: Text.PlainText
                                text: String(modelData.title ?? modelData.id)
                                color: Appearance.colors.colOnLayer1
                                font.pixelSize: Appearance.font.pixelSize.small
                                elide: Text.ElideRight
                            }
                            StyledText {
                                Layout.fillWidth: true
                                textFormat: Text.PlainText
                                text: `${modelData.id} · ${modelData.role}` + (modelData.enabled === false ? " · disabled" : "")
                                color: Appearance.m3colors.m3onSurfaceVariant
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                elide: Text.ElideRight
                            }
                        }

                        StyledText {
                            textFormat: Text.PlainText
                            text: `${Number(modelData.action_count ?? 0)} act · ${Number(modelData.exposure_count ?? 0)} exp · ${root.formatDuration(modelData.dwell_sec)}`
                            color: Appearance.m3colors.m3onSurfaceVariant
                            font.pixelSize: Appearance.font.pixelSize.smaller
                        }

                        RippleButton {
                            visible: modelData.role !== "safety"
                            buttonRadius: Appearance.rounding.full
                            implicitHeight: 26
                            implicitWidth: ovLbl.implicitWidth + 14
                            colBackground: modelData.override === "exempt" ? Appearance.colors.colSecondaryContainer : Appearance.colors.colLayer2
                            onClicked: root.setOverride(String(modelData.id), modelData.override === "exempt" ? "clear" : "exempt")
                            contentItem: StyledText {
                                id: ovLbl
                                anchors.centerIn: parent
                                text: modelData.override === "exempt" ? Translation.tr("Exempt") : Translation.tr("Ignore")
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                color: Appearance.colors.colOnLayer1
                            }
                        }
                    }
                }
            }
        }
    }
}

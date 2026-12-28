pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

Rectangle {
    id: root
    objectName: "sidebarAgentProcessBar"

    property bool panelActive: false
    property bool expanded: false

    readonly property color colEmeraldAccent: Appearance.m3colors.darkmode ? "#4ade80" : "#15803d"
    readonly property color colEmeraldContainer: Appearance.m3colors.darkmode ? "#143824" : "#dcfce7"
    readonly property color colOnEmeraldContainer: Appearance.m3colors.darkmode ? "#bbf7d0" : "#14532d"

    readonly property int workingAgents: AgentProcessMonitor.effectiveWorkingAgents
    readonly property int totalAgents: AgentProcessMonitor.effectiveTotalAgents
    readonly property int nearlyDoneCount: AgentProcessMonitor.effectiveNearlyFinishedCount
    // Only delegated sub-tasks spawned by agents (tests, builds, child agents) — never generic system processes
    readonly property var agentTasks: (AgentProcessMonitor.processes || []).filter(p => Boolean(p.agentChild))
    readonly property var leadAgent: AgentProcessMonitor.leadAgent
    readonly property real leadProgress: (leadAgent && leadAgent.state === "working")
        ? Math.max(0.06, Math.min(1.0, Number(leadAgent.progress) || 0))
        : 0.0
    readonly property int leadElapsedSec: (leadAgent && leadAgent.state === "working")
        ? AgentProcessMonitor.liveElapsedFor(leadAgent.startedAt, leadAgent.elapsedSec)
        : 0

    onPanelActiveChanged: {
        if (panelActive)
            AgentProcessMonitor.acquire("sidebarLeft");
        else
            AgentProcessMonitor.release("sidebarLeft");
    }
    onExpandedChanged: AgentProcessMonitor.drawerOpen = expanded
    Component.onCompleted: {
        if (panelActive)
            AgentProcessMonitor.acquire("sidebarLeft");
    }
    Component.onDestruction: AgentProcessMonitor.release("sidebarLeft")

    Layout.fillWidth: true
    Layout.minimumWidth: 0
    implicitHeight: barColumn.implicitHeight
    color: Appearance.m3colors.darkmode
        ? ColorUtils.transparentize(Appearance.colors.colLayer2, 0.22)
        : Qt.tint(Appearance.colors.colLayer1, "#66ffffff")

    Behavior on implicitHeight {
        enabled: !Appearance.reduceMotion
        NumberAnimation { duration: 165; easing.type: Easing.OutCubic }
    }

    property real pulsePhase: 1.0
    Timer {
        property real phase: 0.0
        interval: 125
        repeat: true
        running: root.panelActive && root.workingAgents > 0 && !Appearance.reduceMotion
        onRunningChanged: {
            phase = 0.0
            if (!running) root.pulsePhase = 1.0
        }
        onTriggered: {
            phase = (phase + (2.0 * Math.PI * interval / 1520.0)) % (2.0 * Math.PI)
            root.pulsePhase = 0.675 + 0.325 * Math.cos(phase)
        }
    }

    ColumnLayout {
        id: barColumn
        width: parent.width
        spacing: 0

        // === 1. COMPACT ALWAYS-VISIBLE LIVE TELEMETRY HEADER STRIP ===
        RippleButton {
            id: summaryToggleBtn
            objectName: "agentProcessSummaryToggle"
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            implicitHeight: 42
            buttonRadius: 0
            colBackground: "transparent"
            colBackgroundHover: ColorUtils.transparentize(Appearance.colors.colLayer2Hover, 0.45)
            onClicked: {
                root.expanded = !root.expanded;
                if (root.expanded)
                    AgentProcessMonitor.refresh();
            }

            contentItem: RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 8
                spacing: 6

                // Live status pulse dot + Agents count chip
                Rectangle {
                    Layout.alignment: Qt.AlignVCenter
                    implicitHeight: 28
                    implicitWidth: agentsChipRow.implicitWidth + 14
                    radius: 14
                    color: root.nearlyDoneCount > 0
                        ? root.colEmeraldContainer
                        : (root.workingAgents > 0
                            ? Appearance.colors.colPrimaryContainer
                            : Appearance.colors.colLayer2)

                    RowLayout {
                        id: agentsChipRow
                        anchors.centerIn: parent
                        spacing: 5

                        Rectangle {
                            width: 7
                            height: 7
                            radius: 3.5
                            opacity: root.workingAgents > 0 ? root.pulsePhase : 0.75
                            color: root.nearlyDoneCount > 0
                                ? root.colEmeraldAccent
                                : (root.workingAgents > 0
                                    ? Appearance.colors.colPrimary
                                    : Appearance.colors.colSubtext)
                        }

                        StyledText {
                            text: root.workingAgents > 0
                                ? (root.totalAgents > root.workingAgents
                                    ? `${root.workingAgents}/${root.totalAgents} ${Translation.tr("Agents")}`
                                    : `${root.workingAgents} ${root.workingAgents === 1 ? Translation.tr("Agent") : Translation.tr("Agents")}`)
                                : `0/${root.totalAgents} ${Translation.tr("Agents")}`
                            font.pixelSize: Appearance.font.pixelSize.small
                            font.weight: Font.DemiBold
                            color: root.nearlyDoneCount > 0
                                ? root.colOnEmeraldContainer
                                : (root.workingAgents > 0
                                    ? Appearance.colors.colOnPrimaryContainer
                                    : Appearance.colors.colOnLayer2)
                        }
                    }
                }

                StyledText {
                    objectName: "collapsedLeadStatusText"
                    visible: root.workingAgents > 0 && root.leadAgent !== null
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: root.leadAgent
                        ? (root.leadAgent.stepText
                            ? `[${root.leadAgent.stepText}] ${root.leadAgent.statusText || ""}`
                            : String(root.leadAgent.statusText || ""))
                        : ""
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: Appearance.colors.colOnLayer1
                    elide: Text.ElideRight
                }

                Item {
                    visible: !(root.workingAgents > 0 && root.leadAgent !== null)
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                }

                // Right-side Live Runtime & "Nearly Finished" pill
                Rectangle {
                    visible: root.workingAgents > 0
                    Layout.alignment: Qt.AlignVCenter
                    implicitHeight: 28
                    implicitWidth: etaRow.implicitWidth + 16
                    radius: 14
                    color: root.nearlyDoneCount > 0
                        ? root.colEmeraldContainer
                        : Appearance.colors.colSecondaryContainer

                    RowLayout {
                        id: etaRow
                        anchors.centerIn: parent
                        spacing: 4

                        MaterialSymbol {
                            text: root.nearlyDoneCount > 0 ? "task_alt" : "schedule"
                            fill: root.nearlyDoneCount > 0 ? 1 : 0
                            iconSize: 14
                            color: root.nearlyDoneCount > 0
                                ? root.colOnEmeraldContainer
                                : Appearance.colors.colOnSecondaryContainer
                        }

                        StyledText {
                            text: root.nearlyDoneCount > 0
                                ? `${Translation.tr("Nearly done")} · ${AgentProcessMonitor.formatDuration(root.leadElapsedSec)}`
                                : `${Math.round(root.leadProgress * 100)}% · ${AgentProcessMonitor.formatDuration(root.leadElapsedSec)}`
                            font.family: Appearance.font.family.monospace
                            font.pixelSize: Math.round(14 * (Appearance.accessibilityTextScale ?? 1))
                            font.weight: Font.DemiBold
                            color: root.nearlyDoneCount > 0
                                ? root.colOnEmeraldContainer
                                : Appearance.colors.colOnSecondaryContainer
                        }
                    }
                }

                StyledText {
                    visible: root.workingAgents === 0
                    text: root.totalAgents > 0 ? Translation.tr("All idle") : Translation.tr("No agents")
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: Appearance.colors.colSubtext
                }

                MaterialSymbol {
                    text: root.expanded ? "expand_less" : "expand_more"
                    iconSize: 18
                    color: Appearance.colors.colSubtext
                }
            }

            StyledToolTip {
                text: root.workingAgents > 0 && root.leadAgent
                    ? `${root.leadAgent.provider} (${root.leadAgent.model}) · ${root.leadAgent.statusText}`
                    : Translation.tr("View running agents and their progress")
            }
        }

        // Thin live completion progress bar beneath compact strip when an agent is working
        Rectangle {
            visible: root.workingAgents > 0
            Layout.fillWidth: true
            height: 2
            color: ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.7)

            Rectangle {
                height: parent.height
                width: Math.max(8, Math.round(parent.width * root.leadProgress))
                color: root.nearlyDoneCount > 0 ? root.colEmeraldAccent : Appearance.colors.colPrimary
                Behavior on width {
                    enabled: !Appearance.reduceMotion
                    NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
                }
            }
        }

        // === 2. EXPANDABLE INLINE AGENTS PROGRESS DRAWER ===
        ColumnLayout {
            id: drawerContent
            visible: root.expanded
            Layout.fillWidth: true
            Layout.leftMargin: 10
            Layout.rightMargin: 10
            Layout.topMargin: 8
            Layout.bottomMargin: 8
            spacing: 8

            // Section header + refresh
            RowLayout {
                Layout.fillWidth: true
                spacing: 5

                StyledText {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: root.workingAgents > 0
                        ? `${Translation.tr("Agents")} · ${root.workingAgents} ${Translation.tr("active")}, ${Math.max(0, root.totalAgents - root.workingAgents)} ${Translation.tr("idle")}`
                        : `${Translation.tr("Agents")} · ${root.totalAgents} ${Translation.tr("idle")}`
                    font.pixelSize: Appearance.font.pixelSize.small
                    font.weight: Font.DemiBold
                    color: Appearance.colors.colSubtext
                    elide: Text.ElideRight
                }

                RippleButton {
                    implicitWidth: 26
                    implicitHeight: 26
                    buttonRadius: 13
                    colBackground: Appearance.colors.colLayer2
                    colBackgroundHover: Appearance.colors.colLayer2Hover
                    onClicked: AgentProcessMonitor.refresh()
                    contentItem: MaterialSymbol {
                        anchors.centerIn: parent
                        text: "refresh"
                        iconSize: 15
                        color: Appearance.colors.colOnLayer2
                    }
                    StyledToolTip { text: Translation.tr("Refresh now") }
                }
            }

            Flickable {
                id: drawerScroll
                Layout.fillWidth: true
                Layout.preferredHeight: Math.min(270, scrollCol.implicitHeight)
                contentWidth: width
                contentHeight: scrollCol.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                ColumnLayout {
                    id: scrollCol
                    width: drawerScroll.width
                    spacing: 6

                    // --- SECTION A: RUNNING & MOUNTED AGENTS ---
                    StyledText {
                        visible: AgentProcessMonitor.agents.length === 0
                        text: Translation.tr("No active AI agent sessions detected.")
                        font.pixelSize: Appearance.font.pixelSize.small
                        color: Appearance.colors.colSubtext
                    }

                    Repeater {
                        model: AgentProcessMonitor.agents
                        delegate: Rectangle {
                            id: agentCard
                            required property var modelData
                            property bool logsOpen: Boolean(modelData.spawnedByLive) && modelData.state === "working"
                            readonly property bool isWorking: modelData.state === "working"
                            readonly property bool isNearlyDone: isWorking && Boolean(modelData.nearlyFinished)
                            readonly property bool isFromLive: Boolean(modelData.spawnedByLive)
                            readonly property var verboseEntries: Array.isArray(modelData.verboseLog) ? modelData.verboseLog : []
                            readonly property var stepEntries: Array.isArray(modelData.steps) ? modelData.steps : []
                            readonly property int liveTurnSec: isWorking
                                ? AgentProcessMonitor.liveElapsedFor(modelData.startedAt, modelData.elapsedSec)
                                : 0
                            readonly property int liveSessionSec: AgentProcessMonitor.liveElapsedFor(
                                modelData.sessionStartedAt, modelData.sessionElapsedSec
                            )
                            readonly property real prog: isWorking
                                ? Math.max(0.05, Math.min(1.0, Number(modelData.progress) || 0))
                                : 1.0
                            readonly property bool canFocus: /^0x[0-9a-f]+$/i.test(String(modelData.windowAddress || ""))

                            Layout.fillWidth: true
                            implicitHeight: agentCardCol.implicitHeight + 16
                            radius: 12
                            color: Appearance.colors.colLayer1
                            border.width: 1
                            border.color: isNearlyDone
                                ? ColorUtils.transparentize(root.colEmeraldAccent, 0.45)
                                : (isWorking
                                    ? ColorUtils.transparentize(Appearance.colors.colPrimary, 0.55)
                                    : ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.65))

                            ColumnLayout {
                                id: agentCardCol
                                anchors.fill: parent
                                anchors.margins: 8
                                spacing: 5

                                // Row 1: Icon + Provider/Model + Status / Nearly Finished Pill + Focus button
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 6

                                    Rectangle {
                                        width: 24
                                        height: 24
                                        radius: 12
                                        color: agentCard.isNearlyDone
                                            ? root.colEmeraldContainer
                                            : (agentCard.isWorking
                                                ? Appearance.colors.colPrimaryContainer
                                                : Appearance.colors.colLayer2)

                                        MaterialSymbol {
                                            anchors.centerIn: parent
                                            text: agentCard.modelData.icon || "smart_toy"
                                            iconSize: 14
                                            color: agentCard.isNearlyDone
                                                ? root.colOnEmeraldContainer
                                                : (agentCard.isWorking
                                                    ? Appearance.colors.colOnPrimaryContainer
                                                    : Appearance.colors.colSubtext)
                                        }
                                    }

                                    StyledText {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        text: agentCard.modelData.model && agentCard.modelData.model !== agentCard.modelData.provider
                                            ? `${agentCard.modelData.shortProvider || agentCard.modelData.provider} · ${agentCard.modelData.model}`
                                            : agentCard.modelData.provider
                                        font.pixelSize: Appearance.font.pixelSize.small
                                        font.weight: Font.DemiBold
                                        color: Appearance.colors.colOnLayer1
                                        elide: Text.ElideRight
                                    }

                                    // Optional "LIVE" badge for agents spawned from Live Voice conversation
                                    Rectangle {
                                        visible: agentCard.isFromLive
                                        implicitHeight: 22
                                        implicitWidth: liveOriginTxt.implicitWidth + 10
                                        radius: 11
                                        color: Appearance.colors.colTertiaryContainer

                                        StyledText {
                                            id: liveOriginTxt
                                            anchors.centerIn: parent
                                            text: Translation.tr("Live")
                                            font.pixelSize: Appearance.font.pixelSize.small
                                            font.weight: Font.Bold
                                            color: Appearance.colors.colOnTertiaryContainer
                                        }
                                    }

                                    // Status / Nearly Finished badge
                                    Rectangle {
                                        implicitHeight: 26
                                        implicitWidth: statusPillTxt.implicitWidth + 14
                                        radius: 13
                                        color: agentCard.isNearlyDone
                                            ? root.colEmeraldContainer
                                            : (agentCard.isWorking
                                                ? Appearance.colors.colPrimaryContainer
                                                : Appearance.colors.colLayer2)

                                        StyledText {
                                            id: statusPillTxt
                                            anchors.centerIn: parent
                                            text: agentCard.isNearlyDone
                                                ? Translation.tr("Nearly finished")
                                                : (agentCard.isWorking
                                                    ? Translation.tr("Running")
                                                    : Translation.tr("Idle"))
                                            font.pixelSize: Appearance.font.pixelSize.small
                                            font.weight: Font.Bold
                                            color: agentCard.isNearlyDone
                                                ? root.colOnEmeraldContainer
                                                : (agentCard.isWorking
                                                    ? Appearance.colors.colOnPrimaryContainer
                                                    : Appearance.colors.colSubtext)
                                        }
                                    }

                                    RippleButton {
                                        visible: agentCard.canFocus
                                        implicitWidth: 22
                                        implicitHeight: 22
                                        buttonRadius: 11
                                        colBackground: Appearance.colors.colLayer2
                                        colBackgroundHover: Appearance.colors.colLayer2Hover
                                        onClicked: AgentProcessMonitor.focusAgentWindow(agentCard.modelData)
                                        contentItem: MaterialSymbol {
                                            anchors.centerIn: parent
                                            text: "arrow_outward"
                                            iconSize: 13
                                            color: Appearance.colors.colOnLayer2
                                        }
                                        StyledToolTip {
                                            text: agentCard.modelData.workspaceId > 0
                                                ? Translation.tr("Focus window (Workspace %1)").arg(agentCard.modelData.workspaceId)
                                                : Translation.tr("Focus agent window")
                                        }
                                    }
                                }

                                // Optional task prompt summary
                                StyledText {
                                    visible: String(agentCard.modelData.taskSummary || "").length > 0
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    text: String(agentCard.modelData.taskSummary || "")
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    color: Appearance.colors.colSubtext
                                    maximumLineCount: 2
                                    wrapMode: Text.Wrap
                                    elide: Text.ElideRight
                                }

                                // Row 2: Exact current status / tool / step
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 6

                                    StyledText {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        text: agentCard.modelData.stepText
                                            ? `[${agentCard.modelData.stepText}] ${agentCard.modelData.statusText}`
                                            : agentCard.modelData.statusText
                                        font.pixelSize: Appearance.font.pixelSize.small
                                        color: agentCard.isWorking
                                            ? Appearance.colors.colOnLayer1
                                            : Appearance.colors.colSubtext
                                        elide: Text.ElideRight
                                    }

                                    RippleButton {
                                        visible: agentCard.verboseEntries.length > 0 || agentCard.stepEntries.length > 0
                                        implicitHeight: 22
                                        implicitWidth: cardLogsRow.implicitWidth + 12
                                        buttonRadius: 11
                                        colBackground: agentCard.logsOpen
                                            ? Appearance.colors.colSecondaryContainer
                                            : Appearance.colors.colLayer2
                                        colBackgroundHover: Appearance.colors.colLayer2Hover
                                        onClicked: agentCard.logsOpen = !agentCard.logsOpen

                                        contentItem: RowLayout {
                                            id: cardLogsRow
                                            anchors.centerIn: parent
                                            spacing: 3

                                            MaterialSymbol {
                                                text: "terminal"
                                                iconSize: 13
                                                color: agentCard.logsOpen
                                                    ? Appearance.colors.colOnSecondaryContainer
                                                    : Appearance.colors.colSubtext
                                            }

                                            StyledText {
                                                text: Translation.tr("Logs")
                                                font.pixelSize: Appearance.font.pixelSize.small
                                                color: agentCard.logsOpen
                                                    ? Appearance.colors.colOnSecondaryContainer
                                                    : Appearance.colors.colSubtext
                                            }
                                        }
                                    }
                                }

                                // Row 3: Progress bar (when working)
                                Rectangle {
                                    visible: agentCard.isWorking
                                    Layout.fillWidth: true
                                    height: 5
                                    radius: 2.5
                                    color: Appearance.colors.colLayer2

                                    Rectangle {
                                        height: parent.height
                                        radius: 2.5
                                        width: Math.max(8, Math.round(parent.width * agentCard.prog))
                                        color: agentCard.isNearlyDone ? root.colEmeraldAccent : Appearance.colors.colPrimary
                                        Behavior on width {
                                            enabled: !Appearance.reduceMotion
                                            NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
                                        }
                                    }
                                }

                                // Row 4: Elapsed duration + progress % / stage
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 6

                                    StyledText {
                                        text: agentCard.isWorking
                                            ? `⏱ ${AgentProcessMonitor.formatDuration(agentCard.liveTurnSec)} · ${Translation.tr("Session")} ${AgentProcessMonitor.formatDuration(agentCard.liveSessionSec)}`
                                            : `${Translation.tr("Session")} ${AgentProcessMonitor.formatDuration(agentCard.liveSessionSec)}`
                                        font.family: Appearance.font.family.monospace
                                        font.pixelSize: Appearance.font.pixelSize.small
                                        color: Appearance.colors.colSubtext
                                    }

                                    Item { Layout.fillWidth: true }

                                    StyledText {
                                        text: agentCard.isWorking
                                            ? `${Math.round(agentCard.prog * 100)}%${agentCard.isNearlyDone ? " · " + Translation.tr("Finishing up") : ""}`
                                            : (agentCard.modelData.pid ? `PID ${agentCard.modelData.pid}` : "")
                                        font.family: Appearance.font.family.monospace
                                        font.pixelSize: Appearance.font.pixelSize.small
                                        font.weight: agentCard.isNearlyDone ? Font.Bold : Font.Medium
                                        color: agentCard.isNearlyDone
                                            ? root.colEmeraldAccent
                                            : (agentCard.isWorking ? Appearance.colors.colPrimary : Appearance.colors.colSubtext)
                                    }
                                }

                                // Row 5: Expandable Verbose Checklist & Live Output Log
                                Rectangle {
                                    visible: agentCard.logsOpen && (agentCard.verboseEntries.length > 0 || agentCard.stepEntries.length > 0)
                                    Layout.fillWidth: true
                                    implicitHeight: drawerVerboseCol.implicitHeight + 12
                                    radius: 8
                                    color: Appearance.colors.colLayer2

                                    ColumnLayout {
                                        id: drawerVerboseCol
                                        anchors.fill: parent
                                        anchors.margins: 6
                                        spacing: 3

                                        Repeater {
                                            model: agentCard.stepEntries
                                            delegate: StyledText {
                                                required property var modelData
                                                Layout.fillWidth: true
                                                Layout.minimumWidth: 0
                                                text: {
                                                    const st = String(modelData.status || "");
                                                    const mark = (st === "done" || st === "skipped") ? "✓" : (st === "in_progress" ? "●" : "○");
                                                    return `${mark} ${modelData.title || ""}`;
                                                }
                                                font.pixelSize: Appearance.font.pixelSize.small
                                                color: String(modelData.status || "") === "in_progress"
                                                    ? Appearance.colors.colPrimary
                                                    : Appearance.colors.colOnLayer2
                                                elide: Text.ElideRight
                                            }
                                        }

                                        Repeater {
                                            model: agentCard.verboseEntries.slice(-6)
                                            delegate: StyledText {
                                                required property var modelData
                                                Layout.fillWidth: true
                                                Layout.minimumWidth: 0
                                                text: String(modelData || "")
                                                font.family: Appearance.font.family.monospace
                                                font.pixelSize: Appearance.font.pixelSize.small
                                                color: Appearance.colors.colSubtext
                                                wrapMode: Text.Wrap
                                                maximumLineCount: 2
                                                elide: Text.ElideRight
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // --- SECTION B: AGENT-DELEGATED SUB-TASKS ONLY (no system processes) ---
                    StyledText {
                        visible: root.agentTasks.length > 0
                        Layout.topMargin: 4
                        text: `${Translation.tr("Agent sub-tasks")} · ${root.agentTasks.length}`
                        font.pixelSize: Appearance.font.pixelSize.small
                        font.weight: Font.DemiBold
                        color: Appearance.colors.colSubtext
                    }

                    Repeater {
                        model: root.agentTasks
                        delegate: Rectangle {
                            id: procRow
                            required property var modelData
                            readonly property bool isNearly: Boolean(modelData.nearlyFinished)
                            readonly property bool isChild: Boolean(modelData.agentChild)
                            readonly property int liveSec: AgentProcessMonitor.liveElapsedFor(modelData.startedAt, modelData.elapsedSec)

                            Layout.fillWidth: true
                            implicitHeight: 54
                            radius: 10
                            color: Appearance.colors.colLayer1
                            border.width: isChild ? 1 : 0
                            border.color: isNearly
                                ? ColorUtils.transparentize(root.colEmeraldAccent, 0.5)
                                : ColorUtils.transparentize(Appearance.colors.colPrimary, 0.6)

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 8
                                anchors.rightMargin: 8
                                spacing: 7

                                MaterialSymbol {
                                    text: procRow.isChild ? "subdirectory_arrow_right" : "terminal"
                                    iconSize: 15
                                    color: procRow.isNearly
                                        ? root.colEmeraldAccent
                                        : (procRow.isChild || procRow.modelData.cpuPct >= 1.0
                                            ? Appearance.colors.colPrimary
                                            : Appearance.colors.colSubtext)
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    spacing: 1

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 5

                                        StyledText {
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                            text: procRow.modelData.name
                                            font.pixelSize: Appearance.font.pixelSize.small
                                            font.weight: Font.Medium
                                            color: Appearance.colors.colOnLayer1
                                            elide: Text.ElideRight
                                        }

                                        Rectangle {
                                            visible: procRow.isNearly
                                            implicitHeight: 24
                                            implicitWidth: procNearlyTxt.implicitWidth + 12
                                            radius: 12
                                            color: root.colEmeraldContainer

                                            StyledText {
                                                id: procNearlyTxt
                                                anchors.centerIn: parent
                                                text: Translation.tr("Nearly done")
                                                font.pixelSize: Appearance.font.pixelSize.small
                                                font.weight: Font.Bold
                                                color: root.colOnEmeraldContainer
                                            }
                                        }
                                    }

                                    StyledText {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        text: procRow.isChild
                                            ? `${procRow.modelData.detail} · ${procRow.modelData.cpuPct.toFixed(1)}% CPU`
                                            : `${procRow.modelData.statusText} · ${procRow.modelData.cpuPct.toFixed(1)}% CPU · ${Math.round(procRow.modelData.memMb)} MB`
                                        font.pixelSize: Appearance.font.pixelSize.small
                                        color: Appearance.colors.colSubtext
                                        elide: Text.ElideRight
                                    }
                                }

                                StyledText {
                                    text: AgentProcessMonitor.formatDuration(procRow.liveSec)
                                    font.family: Appearance.font.family.monospace
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    font.weight: Font.Medium
                                    color: procRow.isNearly
                                        ? root.colEmeraldAccent
                                        : Appearance.colors.colOnLayer2
                                }
                            }
                        }
                    }
                }
            }
        }

        // Bottom hairline separator between telemetry bar and page content
        Rectangle {
            Layout.fillWidth: true
            height: 1
            color: ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.55)
        }
    }
}

pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

StyledPopup {
    id: root

    keepOpenOnPopupHover: true
    alignLeftToHoverTarget: true
    contentPadding: 16
    surfaceRadius: Appearance.rounding.windowRounding
    surfaceColor: ColorUtils.applyAlpha(Appearance.colors.colLayer0, 1)
    surfaceBorderColor: Appearance.colors.colLayer0Border

    property string preferredScreen: ""
    property real contentWidth: 356
    property real maxListHeight: 320

    readonly property color m3Success: Appearance.m3colors.m3success ?? "#B5CCBA"
    readonly property color m3SuccessContainer: Appearance.m3colors.m3successContainer ?? Appearance.m3colors.m3secondaryContainer
    readonly property color m3OnSuccessContainer: Appearance.m3colors.m3onSuccessContainer ?? Appearance.m3colors.m3onSecondaryContainer
    readonly property color m3CardSurface: Appearance.m3colors.m3surfaceContainer
    readonly property color m3CardSurfaceHover: Appearance.m3colors.m3surfaceContainerHigh

    readonly property var workingAgents: {
        const list = (typeof AgentProcessMonitor !== "undefined" && AgentProcessMonitor && Array.isArray(AgentProcessMonitor.agents))
            ? AgentProcessMonitor.agents.filter(a => Boolean(a && a.state === "working"))
            : [];
        if (list.length === 0 && QuickAgent.running && !QuickAgent.liveVoiceActive) {
            return [{
                id: "quick-agent:ui",
                provider: "Sidebar Agent",
                shortProvider: "Sidebar",
                icon: "smart_toy",
                model: QuickAgent.activeModelLabel || "Auto",
                state: "working",
                statusText: QuickAgent.statusText || Translation.tr("Thinking…"),
                stepText: "",
                startedAt: 0,
                elapsedSec: 1,
                progress: 0.6,
                nearlyFinished: false,
                windowAddress: "",
                workspaceId: 0,
                taskSummary: ""
            }];
        }
        return list.slice(0, 5);
    }

    readonly property var finishedList: {
        const list = (typeof AgentProcessMonitor !== "undefined" && AgentProcessMonitor && Array.isArray(AgentProcessMonitor.finishedAgents))
            ? AgentProcessMonitor.finishedAgents.slice(0, 4)
            : [];
        if (list.length === 0 && QuickAgent.unreadDone) {
            return [{
                key: "quick-agent:done",
                id: "quick-agent:done",
                provider: "Quick Agent",
                shortProvider: "Quick Agent",
                model: QuickAgent.activeModelLabel || "Auto",
                statusText: QuickAgent.unreadError ? Translation.tr("Failed") : Translation.tr("Response ready"),
                durationSec: 0,
                failed: Boolean(QuickAgent.unreadError),
                windowAddress: "",
                workspaceId: 0,
                taskSummary: ""
            }];
        }
        return list;
    }

    readonly property int idleSessionsCount: {
        const total = (typeof AgentProcessMonitor !== "undefined" && AgentProcessMonitor)
            ? Number(AgentProcessMonitor.effectiveTotalAgents || 0)
            : 0;
        const working = (typeof AgentProcessMonitor !== "undefined" && AgentProcessMonitor)
            ? Number(AgentProcessMonitor.effectiveWorkingAgents || 0)
            : 0;
        return Math.max(0, total - working);
    }

    readonly property string headerSubtitle: {
        if (QuickAgent.liveVoiceActive) {
            return root.workingAgents.length > 0
                ? `${root.livePhaseLabel(QuickAgent.livePhase)} · ${root.workingAgents.length} ${Translation.tr("active")}`
                : root.livePhaseLabel(QuickAgent.livePhase);
        }
        if (root.workingAgents.length > 0) {
            return root.workingAgents.length === 1
                ? `1 ${Translation.tr("Agent")} ${Translation.tr("active")}`
                : `${root.workingAgents.length} ${Translation.tr("Agents")} ${Translation.tr("active")}`;
        }
        if (root.finishedList.length > 0)
            return `${root.finishedList.length} ${Translation.tr("Finished").toLowerCase()}`;
        if (root.idleSessionsCount > 0)
            return Translation.tr("%1 agent session(s) idle").arg(root.idleSessionsCount);
        return Translation.tr("No active AI tasks");
    }

    function openAgentTab() {
        if (typeof AgentProcessMonitor !== "undefined" && AgentProcessMonitor && typeof AgentProcessMonitor.acknowledgeFinished === "function")
            AgentProcessMonitor.acknowledgeFinished();
        if (typeof QuickAgent.acknowledgeUnread === "function")
            QuickAgent.acknowledgeUnread();
        if (typeof GlobalStates.openSidebarLeftTab === "function")
            GlobalStates.openSidebarLeftTab("agent", root.preferredScreen);
        else
            GlobalStates.toggleSidebarLeft(root.preferredScreen);
    }

    Component.onDestruction: {
        if (typeof AgentProcessMonitor !== "undefined" && AgentProcessMonitor && AgentProcessMonitor.popupOpen)
            AgentProcessMonitor.popupOpen = false;
    }

    function livePhaseLabel(phase) {
        switch (String(phase || "idle")) {
        case "connecting": return Translation.tr("Connecting…");
        case "speaking": return Translation.tr("Speaking");
        case "transcribing": return Translation.tr("Transcribing…");
        case "thinking": return Translation.tr("Thinking…");
        case "muted": return Translation.tr("Mic muted");
        case "listening": return Translation.tr("Listening");
        default: return Translation.tr("Live");
        }
    }

    // Plain Item wrapper ensures StyledPopup ALWAYS gets exact implicitWidth/implicitHeight (zero ColumnLayout C++ implicitWidth clobbering or clipping!)
    Item {
        id: popupBody
        objectName: "aiPopupBody"
        anchors.centerIn: parent
        implicitWidth: root.contentWidth
        implicitHeight: mainColumn.implicitHeight
        width: implicitWidth
        height: implicitHeight

        Connections {
            target: root
            ignoreUnknownSignals: true
            function onActiveChanged() {
                if (typeof AgentProcessMonitor !== "undefined" && AgentProcessMonitor)
                    AgentProcessMonitor.popupOpen = Boolean(root.active);
            }
        }

        ColumnLayout {
            id: mainColumn
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            spacing: 12

            // === GOOGLE MATERIAL 3 HEADER ===
            RowLayout {
                Layout.fillWidth: true
                spacing: 12

                Rectangle {
                    implicitWidth: 40
                    implicitHeight: 40
                    radius: Appearance.rounding.full
                    color: QuickAgent.liveVoiceActive
                        ? Appearance.colors.colErrorContainer
                        : (root.workingAgents.length > 0
                            ? Appearance.colors.colPrimaryContainer
                            : (root.finishedList.length > 0
                                ? root.m3SuccessContainer
                                : Appearance.colors.colSecondaryContainer))

                    MaterialSymbol {
                        anchors.centerIn: parent
                        text: QuickAgent.liveVoiceActive ? "graphic_eq" : "auto_awesome"
                        fill: 1
                        iconSize: 20
                        color: QuickAgent.liveVoiceActive
                            ? Appearance.colors.colOnErrorContainer
                            : (root.workingAgents.length > 0
                                ? Appearance.colors.colOnPrimaryContainer
                                : (root.finishedList.length > 0
                                    ? root.m3OnSuccessContainer
                                    : Appearance.colors.colOnSecondaryContainer))
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    spacing: 1

                    StyledText {
                        Layout.fillWidth: true
                        text: QuickAgent.liveVoiceActive
                            ? Translation.tr("Live Conversation")
                            : Translation.tr("AI & Agents")
                        font.family: Appearance.font.family.title ?? Appearance.font.family.main
                        font.pixelSize: Appearance.font.pixelSize.normal
                        font.weight: Font.DemiBold
                        color: Appearance.colors.colOnSurface
                        elide: Text.ElideRight
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: root.headerSubtitle
                        font.family: Appearance.font.family.main
                        font.pixelSize: Appearance.font.pixelSize.smallie
                        color: Appearance.colors.colOnSurfaceVariant
                        elide: Text.ElideRight
                    }
                }

                RippleButton {
                    objectName: "popupOpenAgentSidebarButton"
                    implicitHeight: 34
                    implicitWidth: openBtnRow.implicitWidth + 22
                    buttonRadius: Appearance.rounding.full
                    colBackground: Appearance.colors.colSecondaryContainer
                    colBackgroundHover: Appearance.colors.colSecondaryContainerHover
                    onClicked: root.openAgentTab()

                    contentItem: Item {
                        RowLayout {
                            id: openBtnRow
                            anchors.centerIn: parent
                            spacing: 4

                            StyledText {
                                text: Translation.tr("Open")
                                font.family: Appearance.font.family.main
                                font.pixelSize: Appearance.font.pixelSize.smallie
                                font.weight: Font.DemiBold
                                color: Appearance.colors.colOnSecondaryContainer
                            }

                            MaterialSymbol {
                                text: "chevron_right"
                                iconSize: 17
                                color: Appearance.colors.colOnSecondaryContainer
                            }
                        }
                    }
                }
            }

            // === 1. GOOGLE PIXEL LIVE CALL HERO CARD ===
            Rectangle {
                id: liveCard
                objectName: "popupLiveCallCard"
                visible: QuickAgent.liveVoiceActive
                Layout.fillWidth: true
                implicitHeight: liveCardCol.implicitHeight + 28
                radius: Appearance.rounding.normal
                color: Appearance.colors.colErrorContainer

                ColumnLayout {
                    id: liveCardCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 14
                    spacing: 10

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Rectangle {
                            implicitHeight: 26
                            implicitWidth: livePhaseChipRow.implicitWidth + 18
                            radius: Appearance.rounding.full
                            color: Qt.alpha(Appearance.colors.colOnErrorContainer, 0.14)

                            RowLayout {
                                id: livePhaseChipRow
                                anchors.centerIn: parent
                                spacing: 6

                                Rectangle {
                                    width: 7
                                    height: 7
                                    radius: 3.5
                                    color: Appearance.colors.colError
                                }

                                StyledText {
                                    text: `${QuickAgent.activeModelLabel || "Gemini 4 Live"} · ${root.livePhaseLabel(QuickAgent.livePhase)}`
                                    font.family: Appearance.font.family.main
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    font.weight: Font.DemiBold
                                    color: Appearance.colors.colOnErrorContainer
                                }
                            }
                        }

                        Item { Layout.fillWidth: true }

                        StyledText {
                            objectName: "popupLiveTimerText"
                            text: QuickAgent.liveCallDurationText || "00:00"
                            font.family: Appearance.font.family.numbers
                            font.pixelSize: Appearance.font.pixelSize.normal
                            font.weight: Font.DemiBold
                            font.features: ({ "tnum": 1 })
                            color: Appearance.colors.colOnErrorContainer
                        }
                    }

                    StyledText {
                        readonly property string previewText: String(QuickAgent.liveAssistantPreview || QuickAgent.lastTranscribedText || "").trim()
                        visible: previewText.length > 0
                        Layout.fillWidth: true
                        text: previewText
                        font.family: Appearance.font.family.main
                        font.pixelSize: Appearance.font.pixelSize.smallie
                        color: Qt.alpha(Appearance.colors.colOnErrorContainer, 0.88)
                        maximumLineCount: 2
                        wrapMode: Text.Wrap
                        elide: Text.ElideRight
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        RippleButton {
                            objectName: "popupLiveMuteButton"
                            Layout.fillWidth: true
                            Layout.preferredWidth: 0
                            implicitHeight: 36
                            buttonRadius: Appearance.rounding.full
                            colBackground: root.m3CardSurface
                            colBackgroundHover: root.m3CardSurfaceHover
                            onClicked: QuickAgent.toggleLiveMute()

                            contentItem: Item {
                                RowLayout {
                                    anchors.centerIn: parent
                                    spacing: 6

                                    MaterialSymbol {
                                        text: QuickAgent.liveMicMuted ? "mic_off" : "mic"
                                        iconSize: 17
                                        color: Appearance.colors.colOnSurface
                                    }
                                    StyledText {
                                        text: QuickAgent.liveMicMuted ? Translation.tr("Unmute") : Translation.tr("Mute")
                                        font.family: Appearance.font.family.main
                                        font.pixelSize: Appearance.font.pixelSize.smallie
                                        font.weight: Font.DemiBold
                                        color: Appearance.colors.colOnSurface
                                    }
                                }
                            }
                        }

                        RippleButton {
                            objectName: "popupLiveEndButton"
                            Layout.fillWidth: true
                            Layout.preferredWidth: 0
                            implicitHeight: 36
                            buttonRadius: Appearance.rounding.full
                            colBackground: Appearance.colors.colError
                            colBackgroundHover: ColorUtils.mix(Appearance.colors.colError, "#ffffff", 0.88)
                            onClicked: QuickAgent.stopLiveVoice()

                            contentItem: Item {
                                RowLayout {
                                    anchors.centerIn: parent
                                    spacing: 6

                                    MaterialSymbol {
                                        text: "call_end"
                                        fill: 1
                                        iconSize: 17
                                        color: Appearance.colors.colOnError
                                    }
                                    StyledText {
                                        text: Translation.tr("End")
                                        font.family: Appearance.font.family.main
                                        font.pixelSize: Appearance.font.pixelSize.smallie
                                        font.weight: Font.DemiBold
                                        color: Appearance.colors.colOnError
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // === 2 & 3. SCROLLABLE MATERIAL 3 AGENT CARDS (never overflows vertically) ===
            Flickable {
                id: agentsScroll
                visible: root.workingAgents.length > 0 || root.finishedList.length > 0
                Layout.fillWidth: true
                Layout.preferredHeight: Math.min(root.maxListHeight, agentsListColumn.implicitHeight)
                implicitHeight: Math.min(root.maxListHeight, agentsListColumn.implicitHeight)
                contentWidth: width
                contentHeight: agentsListColumn.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                ColumnLayout {
                    id: agentsListColumn
                    width: agentsScroll.width
                    spacing: 8

                    // --- ACTIVE AGENTS ---
                    StyledText {
                        visible: root.workingAgents.length > 0
                        text: Translation.tr("Running")
                        font.family: Appearance.font.family.main
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        font.weight: Font.DemiBold
                        color: Appearance.colors.colOnSurfaceVariant
                    }

                    Repeater {
                        model: root.workingAgents
                        delegate: RippleButton {
                            id: activeCard
                            required property var modelData
                            required property int index
                            objectName: "popupWorkingAgent_" + index

                            readonly property bool isNearlyDone: Boolean(modelData.nearlyFinished)
                            readonly property bool canFocus: /^0x[0-9a-f]+$/i.test(String(modelData.windowAddress || ""))
                            readonly property int liveSec: (typeof AgentProcessMonitor !== "undefined" && AgentProcessMonitor)
                                ? AgentProcessMonitor.liveElapsedFor(modelData.startedAt, modelData.elapsedSec)
                                : (Number(modelData.elapsedSec) || 0)
                            readonly property real prog: Math.max(0.08, Math.min(1.0, Number(modelData.progress) || 0.2))

                            Layout.fillWidth: true
                            implicitHeight: activeInnerCol.implicitHeight + 24
                            buttonRadius: Appearance.rounding.normal
                            colBackground: root.m3CardSurface
                            colBackgroundHover: root.m3CardSurfaceHover
                            onClicked: {
                                if (activeCard.canFocus && typeof AgentProcessMonitor !== "undefined" && AgentProcessMonitor)
                                    AgentProcessMonitor.focusAgentWindow(activeCard.modelData);
                                else
                                    root.openAgentTab();
                            }

                            contentItem: Item {
                                ColumnLayout {
                                    id: activeInnerCol
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.leftMargin: 12
                                    anchors.rightMargin: 12
                                    spacing: 8

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 10

                                        Rectangle {
                                            implicitWidth: 36
                                            implicitHeight: 36
                                            radius: Appearance.rounding.full
                                            color: activeCard.isNearlyDone
                                                ? root.m3SuccessContainer
                                                : Appearance.colors.colPrimaryContainer

                                            MaterialSymbol {
                                                anchors.centerIn: parent
                                                text: String(activeCard.modelData.icon || (activeCard.isNearlyDone ? "task_alt" : "auto_awesome"))
                                                iconSize: 18
                                                color: activeCard.isNearlyDone
                                                    ? root.m3OnSuccessContainer
                                                    : Appearance.colors.colOnPrimaryContainer
                                            }
                                        }

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                            spacing: 1

                                            StyledText {
                                                Layout.fillWidth: true
                                                text: {
                                                    const prov = String(activeCard.modelData.shortProvider || activeCard.modelData.provider || "Agent");
                                                    const mdl = String(activeCard.modelData.model || "");
                                                    return (mdl && mdl !== prov) ? `${prov} · ${mdl}` : prov;
                                                }
                                                font.family: Appearance.font.family.main
                                                font.pixelSize: Appearance.font.pixelSize.small
                                                font.weight: Font.DemiBold
                                                color: Appearance.colors.colOnSurface
                                                elide: Text.ElideRight
                                            }

                                            StyledText {
                                                Layout.fillWidth: true
                                                text: {
                                                    const step = String(activeCard.modelData.stepText || "");
                                                    const st = String(activeCard.modelData.statusText || activeCard.modelData.taskSummary || Translation.tr("Working"));
                                                    return step ? `${step} · ${st}` : st;
                                                }
                                                font.family: Appearance.font.family.main
                                                font.pixelSize: Appearance.font.pixelSize.smallie
                                                color: Appearance.colors.colOnSurfaceVariant
                                                elide: Text.ElideRight
                                            }
                                        }

                                        Rectangle {
                                            implicitHeight: 24
                                            implicitWidth: activeTimeTxt.implicitWidth + 14
                                            radius: Appearance.rounding.full
                                            color: activeCard.isNearlyDone
                                                ? root.m3SuccessContainer
                                                : Appearance.colors.colSecondaryContainer

                                            StyledText {
                                                id: activeTimeTxt
                                                anchors.centerIn: parent
                                                text: (typeof AgentProcessMonitor !== "undefined" && AgentProcessMonitor)
                                                    ? AgentProcessMonitor.formatDuration(activeCard.liveSec)
                                                    : `${activeCard.liveSec}s`
                                                font.family: Appearance.font.family.numbers
                                                font.pixelSize: Appearance.font.pixelSize.smaller
                                                font.weight: Font.DemiBold
                                                font.features: ({ "tnum": 1 })
                                                color: activeCard.isNearlyDone
                                                    ? root.m3OnSuccessContainer
                                                    : Appearance.colors.colOnSecondaryContainer
                                            }
                                        }

                                        MaterialSymbol {
                                            visible: activeCard.canFocus
                                            text: "arrow_outward"
                                            iconSize: 16
                                            color: Appearance.colors.colOnSurfaceVariant
                                        }
                                    }

                                    // Material 3 Linear Progress Indicator
                                    Rectangle {
                                        Layout.fillWidth: true
                                        height: 4
                                        radius: 2
                                        color: activeCard.isNearlyDone
                                            ? Qt.alpha(root.m3Success, 0.22)
                                            : Appearance.colors.colPrimaryContainer

                                        Rectangle {
                                            height: parent.height
                                            radius: 2
                                            width: Math.max(12, Math.round(parent.width * activeCard.prog))
                                            color: activeCard.isNearlyDone
                                                ? root.m3Success
                                                : Appearance.colors.colPrimary
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // --- RECENTLY FINISHED AGENTS ---
                    RowLayout {
                        visible: root.finishedList.length > 0
                        Layout.fillWidth: true
                        Layout.topMargin: root.workingAgents.length > 0 ? 4 : 0
                        spacing: 6

                        StyledText {
                            Layout.fillWidth: true
                            text: Translation.tr("Finished")
                            font.family: Appearance.font.family.main
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colOnSurfaceVariant
                        }

                        RippleButton {
                            implicitHeight: 26
                            implicitWidth: clearLbl.implicitWidth + 18
                            buttonRadius: Appearance.rounding.full
                            colBackground: Appearance.m3colors.m3surfaceContainerHigh
                            colBackgroundHover: Appearance.m3colors.m3surfaceContainerHighest
                            onClicked: {
                                if (typeof AgentProcessMonitor !== "undefined" && AgentProcessMonitor && typeof AgentProcessMonitor.acknowledgeFinished === "function")
                                    AgentProcessMonitor.acknowledgeFinished();
                                if (typeof QuickAgent.acknowledgeUnread === "function")
                                    QuickAgent.acknowledgeUnread();
                            }

                            contentItem: StyledText {
                                id: clearLbl
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                                text: Translation.tr("Clear")
                                font.family: Appearance.font.family.main
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                font.weight: Font.Medium
                                color: Appearance.colors.colOnSurfaceVariant
                            }
                        }
                    }

                    Repeater {
                        model: root.finishedList
                        delegate: RippleButton {
                            id: doneCard
                            required property var modelData
                            required property int index
                            objectName: "popupFinishedAgent_" + index

                            readonly property bool isError: Boolean(modelData.failed)
                            readonly property bool canFocus: /^0x[0-9a-f]+$/i.test(String(modelData.windowAddress || ""))

                            Layout.fillWidth: true
                            implicitHeight: doneInnerRow.implicitHeight + 22
                            buttonRadius: Appearance.rounding.normal
                            colBackground: isError ? Appearance.colors.colErrorContainer : root.m3SuccessContainer
                            colBackgroundHover: isError
                                ? (Appearance.colors.colErrorContainerHover ?? ColorUtils.mix(Appearance.colors.colErrorContainer, "#ffffff", 0.90))
                                : ColorUtils.mix(root.m3SuccessContainer, root.m3OnSuccessContainer, 0.90)
                            onClicked: {
                                if (doneCard.canFocus && typeof AgentProcessMonitor !== "undefined" && AgentProcessMonitor)
                                    AgentProcessMonitor.focusAgentWindow(doneCard.modelData);
                                else
                                    root.openAgentTab();
                            }

                            contentItem: Item {
                                RowLayout {
                                    id: doneInnerRow
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.leftMargin: 12
                                    anchors.rightMargin: 12
                                    spacing: 10

                                    Rectangle {
                                        implicitWidth: 34
                                        implicitHeight: 34
                                        radius: Appearance.rounding.full
                                        color: Qt.alpha(
                                            doneCard.isError ? Appearance.colors.colOnErrorContainer : root.m3OnSuccessContainer,
                                            0.14
                                        )

                                        MaterialSymbol {
                                            anchors.centerIn: parent
                                            text: doneCard.isError ? "error" : "check_circle"
                                            fill: 1
                                            iconSize: 18
                                            color: doneCard.isError ? Appearance.colors.colError : root.m3Success
                                        }
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        spacing: 1

                                        StyledText {
                                            Layout.fillWidth: true
                                            text: {
                                                const prov = String(doneCard.modelData.shortProvider || doneCard.modelData.provider || "Agent");
                                                const mdl = String(doneCard.modelData.model || "");
                                                return (mdl && mdl !== prov) ? `${prov} · ${mdl}` : prov;
                                            }
                                            font.family: Appearance.font.family.main
                                            font.pixelSize: Appearance.font.pixelSize.small
                                            font.weight: Font.DemiBold
                                            color: doneCard.isError ? Appearance.colors.colOnErrorContainer : root.m3OnSuccessContainer
                                            elide: Text.ElideRight
                                        }

                                        StyledText {
                                            Layout.fillWidth: true
                                            text: String(doneCard.modelData.taskSummary || doneCard.modelData.statusText || Translation.tr("Done"))
                                            font.family: Appearance.font.family.main
                                            font.pixelSize: Appearance.font.pixelSize.smallie
                                            color: Qt.alpha(
                                                doneCard.isError ? Appearance.colors.colOnErrorContainer : root.m3OnSuccessContainer,
                                                0.84
                                            )
                                            elide: Text.ElideRight
                                        }
                                    }

                                    StyledText {
                                        visible: Number(doneCard.modelData.durationSec) > 0
                                        text: (typeof AgentProcessMonitor !== "undefined" && AgentProcessMonitor)
                                            ? AgentProcessMonitor.formatDuration(doneCard.modelData.durationSec)
                                            : `${doneCard.modelData.durationSec}s`
                                        font.family: Appearance.font.family.numbers
                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                        font.weight: Font.DemiBold
                                        font.features: ({ "tnum": 1 })
                                        color: doneCard.isError ? Appearance.colors.colOnErrorContainer : root.m3OnSuccessContainer
                                    }

                                    MaterialSymbol {
                                        visible: doneCard.canFocus
                                        text: "arrow_outward"
                                        iconSize: 16
                                        color: doneCard.isError ? Appearance.colors.colOnErrorContainer : root.m3OnSuccessContainer
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // === 4. GOOGLE MATERIAL 3 IDLE SURFACE ===
            Rectangle {
                visible: !QuickAgent.liveVoiceActive && root.workingAgents.length === 0 && root.finishedList.length === 0
                Layout.fillWidth: true
                implicitHeight: idleRow.implicitHeight + 24
                radius: Appearance.rounding.normal
                color: root.m3CardSurface

                RowLayout {
                    id: idleRow
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    spacing: 10

                    Rectangle {
                        implicitWidth: 34
                        implicitHeight: 34
                        radius: Appearance.rounding.full
                        color: Appearance.colors.colSecondaryContainer

                        MaterialSymbol {
                            anchors.centerIn: parent
                            text: "mic"
                            iconSize: 18
                            color: Appearance.colors.colOnSecondaryContainer
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        spacing: 1

                        StyledText {
                            Layout.fillWidth: true
                            text: root.idleSessionsCount > 0
                                ? Translation.tr("%1 agent session(s) idle").arg(root.idleSessionsCount)
                                : Translation.tr("No active AI tasks")
                            font.family: Appearance.font.family.main
                            font.pixelSize: Appearance.font.pixelSize.smallie
                            font.weight: Font.Medium
                            color: Appearance.colors.colOnSurface
                            elide: Text.ElideRight
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: Translation.tr("Left-click: Sidebar · Right-click: Voice prompt")
                            font.family: Appearance.font.family.main
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: Appearance.colors.colOnSurfaceVariant
                            elide: Text.ElideRight
                        }
                    }
                }
            }
        }
    }
}

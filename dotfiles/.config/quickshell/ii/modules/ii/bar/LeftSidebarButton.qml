import QtQuick
import QtQuick.Layouts
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

RippleButton {
    id: root
    objectName: "leftSidebarAiButton"

    property string preferredScreen: ""
    property bool vertical: Config.options?.bar?.vertical ?? false
    property string _monitorToken: ""

    property bool aiChatEnabled: (Config.options?.policies?.ai ?? 1) !== 0
    property bool translatorEnabled: Config.options?.sidebar?.translator?.enable ?? false
    visible: aiChatEnabled || translatorEnabled

    // Pure Google Material You 3 tonal tokens (dynamically generated from wallpaper)
    readonly property color m3Success: Appearance.m3colors.m3success ?? "#B5CCBA"
    readonly property color m3SuccessContainer: Appearance.m3colors.m3successContainer ?? Appearance.colors.colSecondaryContainer
    readonly property color m3OnSuccessContainer: Appearance.m3colors.m3onSuccessContainer ?? Appearance.colors.colOnSecondaryContainer

    readonly property int monWorkingCount: (typeof AgentProcessMonitor !== "undefined" && AgentProcessMonitor)
        ? Number(AgentProcessMonitor.effectiveWorkingAgents || 0)
        : 0
    readonly property bool _hasQuickUiInMonitor: (typeof AgentProcessMonitor !== "undefined" && AgentProcessMonitor && Array.isArray(AgentProcessMonitor.agents))
        ? AgentProcessMonitor.agents.some(a => Boolean(a && String(a.id || "") === "quick-agent:ui"))
        : false
    readonly property int workingCount: Math.max(
        root.monWorkingCount + ((QuickAgent.running && !QuickAgent.liveVoiceActive && !root._hasQuickUiInMonitor) ? 1 : 0),
        Number(QuickAgent.activeDelegatedCount || 0)
    )
    readonly property int nearlyDoneCount: (typeof AgentProcessMonitor !== "undefined" && AgentProcessMonitor)
        ? Number(AgentProcessMonitor.effectiveNearlyFinishedCount || 0)
        : 0

    readonly property int monFinishedCount: (typeof AgentProcessMonitor !== "undefined" && AgentProcessMonitor)
        ? Number(AgentProcessMonitor.unreadFinishedCount || 0)
        : 0
    readonly property int monErrorCount: (typeof AgentProcessMonitor !== "undefined" && AgentProcessMonitor)
        ? Number(AgentProcessMonitor.unreadErrorCount || 0)
        : 0
    readonly property bool _hasLiveSpawnedFinished: (typeof AgentProcessMonitor !== "undefined" && AgentProcessMonitor && Array.isArray(AgentProcessMonitor.finishedAgents))
        ? AgentProcessMonitor.finishedAgents.some(a => Boolean(a && a.spawnedByLive))
        : false
    readonly property int unreadDoneCount: GlobalStates.sidebarLeftOpen
        ? 0
        : (root.monFinishedCount + ((QuickAgent.unreadDone && !root._hasLiveSpawnedFinished) ? 1 : 0))
    readonly property int unreadErrorCount: GlobalStates.sidebarLeftOpen
        ? 0
        : (root.monErrorCount + ((QuickAgent.unreadDone && Boolean(QuickAgent.unreadError) && !root._hasLiveSpawnedFinished) ? 1 : 0))

    readonly property var leadAgent: (typeof AgentProcessMonitor !== "undefined" && AgentProcessMonitor)
        ? AgentProcessMonitor.leadAgent
        : null
    readonly property int leadElapsedSec: (root.leadAgent && root.leadAgent.state === "working" && typeof AgentProcessMonitor !== "undefined" && AgentProcessMonitor)
        ? AgentProcessMonitor.liveElapsedFor(root.leadAgent.startedAt, root.leadAgent.elapsedSec)
        : 0

    readonly property string statusMode: {
        if (QuickAgent.liveVoiceActive)
            return "live";
        if (QuickAgent.voiceListening || QuickAgent.voiceTranscribing || QuickAgent.speaking)
            return "voice";
        if (root.workingCount > 0)
            return "working";
        if (root.unreadErrorCount > 0)
            return "error";
        if (root.unreadDoneCount > 0)
            return "done";
        return "idle";
    }

    property bool showPing: root.statusMode !== "idle"

    readonly property bool isLiveOrMicState: root.statusMode === "live"
        || (root.statusMode === "voice" && QuickAgent.voiceListening)
    readonly property bool isSuccessState: root.statusMode === "done"
        || (root.statusMode === "working" && root.nearlyDoneCount > 0)

    readonly property color statusContainerColor: {
        if (root.isLiveOrMicState || root.statusMode === "error")
            return root.hovered
                ? (Appearance.colors.colErrorContainerHover ?? Appearance.colors.colErrorContainer)
                : Appearance.colors.colErrorContainer;
        if (root.isSuccessState)
            return root.hovered
                ? ColorUtils.mix(root.m3SuccessContainer, root.m3OnSuccessContainer, 0.90)
                : root.m3SuccessContainer;
        if (root.statusMode === "working")
            return root.hovered
                ? (Appearance.colors.colPrimaryContainerHover ?? Appearance.colors.colPrimaryContainer)
                : Appearance.colors.colPrimaryContainer;
        if (root.statusMode === "voice")
            return root.hovered
                ? Appearance.colors.colSecondaryContainerHover
                : Appearance.colors.colSecondaryContainer;
        return "transparent";
    }

    readonly property color statusTextColor: {
        if (root.isLiveOrMicState || root.statusMode === "error")
            return Appearance.colors.colOnErrorContainer;
        if (root.isSuccessState)
            return root.m3OnSuccessContainer;
        if (root.statusMode === "working")
            return Appearance.colors.colOnPrimaryContainer;
        if (root.statusMode === "voice")
            return Appearance.colors.colOnSecondaryContainer;
        return root.toggled ? Appearance.m3colors.m3onSecondaryContainer : Appearance.colors.colOnLayer0;
    }

    readonly property color statusAccentColor: {
        if (root.isLiveOrMicState || root.statusMode === "error")
            return Appearance.colors.colError;
        if (root.isSuccessState)
            return root.m3Success;
        if (root.statusMode === "working")
            return Appearance.colors.colPrimary;
        if (root.statusMode === "voice")
            return Appearance.colors.colOnSecondaryContainer;
        return root.toggled ? Appearance.m3colors.m3onSecondaryContainer : Appearance.colors.colOnLayer0;
    }

    function compactElapsed(sec) {
        const s = Math.max(0, Math.floor(Number(sec) || 0));
        if (s < 60)
            return `${s}s`;
        const m = Math.floor(s / 60);
        const remS = s % 60;
        if (m < 60)
            return `${m}:${remS < 10 ? "0" : ""}${remS}`;
        const h = Math.floor(m / 60);
        const remM = m % 60;
        return `${h}h ${remM < 10 ? "0" : ""}${remM}m`;
    }

    readonly property string statusLabelText: {
        if (root.statusMode === "live")
            return QuickAgent.liveCallDurationText || "00:00";
        if (root.statusMode === "voice") {
            if (QuickAgent.voiceListening)
                return Translation.tr("Mic");
            if (QuickAgent.voiceTranscribing)
                return "…";
            return Translation.tr("Audio");
        }
        if (root.statusMode === "working") {
            const dur = root.compactElapsed(root.leadElapsedSec);
            return root.workingCount > 1 ? `${root.workingCount} · ${dur}` : dur;
        }
        if (root.statusMode === "error") {
            return root.unreadErrorCount > 1
                ? `${root.unreadErrorCount} ${Translation.tr("err")}`
                : Translation.tr("Failed");
        }
        if (root.statusMode === "done") {
            return root.unreadDoneCount > 1
                ? `${root.unreadDoneCount} ${Translation.tr("done")}`
                : Translation.tr("Done");
        }
        return "";
    }

    property real buttonPadding: 5
    readonly property real baseIconBoxSize: distroIcon.width + buttonPadding * 2

    onStatusModeChanged: pillRow.forceLayout()
    onStatusLabelTextChanged: pillRow.forceLayout()
    onWorkingCountChanged: pillRow.forceLayout()

    implicitWidth: root.vertical
        ? root.baseIconBoxSize
        : (root.statusMode === "idle" ? root.baseIconBoxSize : (pillRow.implicitWidth + 20))
    implicitHeight: root.vertical
        ? (root.statusMode === "idle" ? root.baseIconBoxSize : (root.baseIconBoxSize + verticalDotBadge.height + 6))
        : root.baseIconBoxSize

    Behavior on implicitWidth {
        enabled: !Appearance.reduceMotion
        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
    }

    buttonRadius: Appearance.rounding.full
    colBackgroundHover: Appearance.colors.colLayer1Hover
    colRipple: Appearance.colors.colLayer1Active
    colBackgroundToggled: Appearance.colors.colSecondaryContainer
    colBackgroundToggledHover: Appearance.colors.colSecondaryContainerHover
    colRippleToggled: Appearance.colors.colSecondaryContainerActive
    toggled: GlobalStates.sidebarLeftOpen && GlobalStates.sidebarLeftScreen === preferredScreen

    function _syncMonitorRegistration() {
        if (typeof AgentProcessMonitor === "undefined" || !AgentProcessMonitor)
            return;
        if (!root._monitorToken)
            root._monitorToken = "barAiBtn_" + Math.random().toString(36).slice(2, 9);
        if (root.visible)
            AgentProcessMonitor.acquire(root._monitorToken);
        else
            AgentProcessMonitor.release(root._monitorToken);
    }

    Component.onCompleted: root._syncMonitorRegistration()
    onVisibleChanged: root._syncMonitorRegistration()
    Component.onDestruction: {
        if (root._monitorToken && typeof AgentProcessMonitor !== "undefined" && AgentProcessMonitor)
            AgentProcessMonitor.release(root._monitorToken);
    }

    onClicked: {
        const openOnThisScreen = GlobalStates.sidebarLeftOpen
            && (GlobalStates.sidebarLeftScreen === root.preferredScreen || root.preferredScreen === "");
        if (openOnThisScreen) {
            GlobalStates.toggleSidebarLeft(root.preferredScreen);
            return;
        }
        const activeMode = root.statusMode;
        if (typeof AgentProcessMonitor !== "undefined" && AgentProcessMonitor && typeof AgentProcessMonitor.acknowledgeFinished === "function")
            AgentProcessMonitor.acknowledgeFinished();
        if (typeof QuickAgent.acknowledgeUnread === "function")
            QuickAgent.acknowledgeUnread();
        else
            QuickAgent.unreadDone = false;

        if (activeMode !== "idle" && typeof GlobalStates.openSidebarLeftTab === "function")
            GlobalStates.openSidebarLeftTab("agent", root.preferredScreen);
        else
            GlobalStates.toggleSidebarLeft(root.preferredScreen);
    }
    altAction: () => QuickAgent.triggerVoiceCommand()

    property real pulseOpacity: 1.0
    SequentialAnimation on pulseOpacity {
        id: pulseAnim
        running: !Appearance.reduceMotion && (
            (root.statusMode === "live" && !QuickAgent.liveMicMuted)
            || (root.statusMode === "voice" && QuickAgent.voiceListening)
            || root.statusMode === "working"
        )
        loops: Animation.Infinite
        onRunningChanged: {
            if (!running) root.pulseOpacity = 1.0
        }
        NumberAnimation {
            from: 1.0
            to: 0.38
            duration: root.isLiveOrMicState ? 680 : 900
            easing.type: Easing.InOutSine
        }
        NumberAnimation {
            from: 0.38
            to: 1.0
            duration: root.isLiveOrMicState ? 680 : 900
            easing.type: Easing.InOutSine
        }
    }

    contentItem: Item {
        anchors.fill: parent

        // Pure Google Material 3 borderless tonal pill chip (no retro 1px outlines)
        Rectangle {
            id: statusPillBg
            objectName: "aiStatusPillBg"
            anchors.fill: parent
            radius: Appearance.rounding.full
            visible: root.statusMode !== "idle"
            color: root.statusContainerColor
            border.width: 0

            Behavior on color {
                enabled: !Appearance.reduceMotion
                animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
            }
        }

        // Google Pixel Ongoing-Activity chip row (Row updates implicitWidth synchronously with zero 1-frame lag)
        Row {
            id: pillRow
            anchors.centerIn: parent
            spacing: 6

            CustomIcon {
                id: distroIcon
                anchors.verticalCenter: parent.verticalCenter
                width: 19
                height: 19
                source: Config.options.bar.topLeftIcon == 'distro' ? SystemInfo.distroIcon : `${Config.options.bar.topLeftIcon}-symbolic`
                colorize: true
                color: root.statusTextColor
            }

            // Soft breathing tonal status dot (live call / mic / active work)
            Rectangle {
                visible: !root.vertical && (
                    (root.statusMode === "live" && !QuickAgent.liveMicMuted)
                    || (root.statusMode === "voice" && QuickAgent.voiceListening)
                    || root.statusMode === "working"
                )
                anchors.verticalCenter: parent.verticalCenter
                width: 7
                height: 7
                radius: 3.5
                color: root.statusAccentColor
                opacity: root.pulseOpacity
            }

            // Material Symbol for muted live mic, audio waveform, completed checkmark, or error
            MaterialSymbol {
                visible: !root.vertical && (
                    (root.statusMode === "live" && QuickAgent.liveMicMuted)
                    || (root.statusMode === "voice" && !QuickAgent.voiceListening)
                    || root.statusMode === "done"
                    || root.statusMode === "error"
                )
                anchors.verticalCenter: parent.verticalCenter
                text: {
                    if (root.statusMode === "live" && QuickAgent.liveMicMuted)
                        return "mic_off";
                    if (root.statusMode === "done")
                        return "check_circle";
                    if (root.statusMode === "error")
                        return "error";
                    return QuickAgent.speaking ? "graphic_eq" : "more_horiz";
                }
                fill: (root.statusMode === "done" || root.statusMode === "error") ? 1 : 0
                iconSize: 15
                color: root.statusAccentColor
            }

            // Google Sans Flex status & tabular-numeral timer text
            StyledText {
                id: statusLabel
                objectName: "aiStatusLabel"
                visible: !root.vertical && root.statusMode !== "idle" && root.statusLabelText.length > 0
                anchors.verticalCenter: parent.verticalCenter
                text: root.statusLabelText
                font.family: (root.statusMode === "live" || root.statusMode === "working")
                    ? Appearance.font.family.numbers
                    : Appearance.font.family.main
                font.pixelSize: Appearance.font.pixelSize.smallie
                font.weight: Font.DemiBold
                font.features: ({ "tnum": 1 })
                color: root.statusTextColor
            }

            // Tonal sub-chip when background agents run or finish alongside a live call / multi-agent session
            Rectangle {
                id: subAgentsBadge
                objectName: "aiLiveAgentsBadge"
                readonly property bool showWorkingInLive: root.statusMode === "live" && root.workingCount > 0
                readonly property bool showDoneOverlay: (root.statusMode === "live" || root.statusMode === "working")
                    && !showWorkingInLive && root.unreadDoneCount > 0
                visible: !root.vertical && (showWorkingInLive || showDoneOverlay)
                anchors.verticalCenter: parent.verticalCenter
                implicitHeight: 18
                implicitWidth: subBadgeRow.implicitWidth + 10
                width: implicitWidth
                height: implicitHeight
                radius: Appearance.rounding.full
                color: showDoneOverlay
                    ? root.m3SuccessContainer
                    : Qt.alpha(root.statusTextColor, 0.16)

                RowLayout {
                    id: subBadgeRow
                    anchors.centerIn: parent
                    spacing: 3

                    MaterialSymbol {
                        text: subAgentsBadge.showDoneOverlay ? "check" : "smart_toy"
                        iconSize: 12
                        color: subAgentsBadge.showDoneOverlay ? root.m3OnSuccessContainer : root.statusTextColor
                    }

                    StyledText {
                        visible: subAgentsBadge.showWorkingInLive
                        text: `${root.workingCount}`
                        font.family: Appearance.font.family.numbers
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        font.weight: Font.DemiBold
                        font.features: ({ "tnum": 1 })
                        color: root.statusTextColor
                    }
                }
            }
        }

        // Compact vertical-bar indicator dot (never widens past 46px vertical bar)
        Rectangle {
            id: verticalDotBadge
            visible: root.vertical && root.statusMode !== "idle"
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 4
            width: 8
            height: 8
            radius: 4
            color: root.statusAccentColor
            opacity: (root.statusMode === "live" || root.statusMode === "working") ? root.pulseOpacity : 1.0
        }

        // Non-consuming hover sensor for StyledPopup
        MouseArea {
            id: hoverSensor
            anchors.fill: parent
            hoverEnabled: !(Config.options?.bar?.tooltips?.clickToShow ?? false)
            acceptedButtons: Qt.NoButton
        }
    }

    AiStatusPopup {
        hoverTarget: hoverSensor
        preferredScreen: root.preferredScreen
    }
}

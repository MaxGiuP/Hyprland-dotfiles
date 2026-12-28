pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

FocusScope {
    id: root
    objectName: "voiceAgentPage"
    focus: true
    activeFocusOnTab: true
    clip: true

    property bool modelPickerOpen: false
    property bool geminiDrawerOpen: false
    property bool apiKeyEditOpen: false
    property int copiedMessageIndex: -1
    property string copiedCodeKey: ""
    property string correctingHeardText: ""
    property bool correctionBarOpen: false
    property bool liveStageCompact: false
    property bool agentVerboseOpen: true
    property real orbPulsePhase: 0.0
    property real agentShimmerPhase: 0.0

    readonly property color colEmeraldAccent: Appearance.m3colors.darkmode ? "#4ade80" : "#15803d"
    readonly property color colEmeraldContainer: Appearance.m3colors.darkmode ? "#143824" : "#dcfce7"
    readonly property color colOnEmeraldContainer: Appearance.m3colors.darkmode ? "#bbf7d0" : "#14532d"

    readonly property var displayedBackgroundAgents: {
        if (typeof AgentProcessMonitor !== "undefined" && AgentProcessMonitor && Array.isArray(AgentProcessMonitor.backgroundSystemAgents)) {
            return AgentProcessMonitor.backgroundSystemAgents;
        }
        return Array.isArray(QuickAgent.delegatedAgents) ? QuickAgent.delegatedAgents : [];
    }

    readonly property int workingBgAgentsCount: {
        let n = 0;
        const arr = root.displayedBackgroundAgents;
        for (let i = 0; i < arr.length; ++i) {
            if (arr[i] && (arr[i].state === "working" || arr[i].status === "working"))
                n += 1;
        }
        return n;
    }

    readonly property int nearlyDoneBgAgentsCount: {
        let n = 0;
        const arr = root.displayedBackgroundAgents;
        for (let i = 0; i < arr.length; ++i) {
            const a = arr[i];
            if (a && (a.state === "working" || a.status === "working") && Boolean(a.nearlyFinished))
                n += 1;
        }
        return n;
    }

    function focusActiveItem() {
        if (!QuickAgent.liveVoiceActive)
            promptInput.forceActiveFocus();
    }

    function compactModelLabel(raw) {
        const s = String(raw || "").trim();
        if (!s)
            return "Auto";
        return s
            .replace(/^Gemini\s+/i, "")
            .replace(/\s*\(Smart Router\)/i, "")
            .replace(/\s*\(Medium\)/i, " · Med")
            .replace(/\s*\(Minimal\)/i, "")
            .replace(/\s*\(API\)/i, " ⚡");
    }

    Timer {
        id: copiedResetTimer
        interval: 1400
        onTriggered: {
            root.copiedMessageIndex = -1;
            root.copiedCodeKey = "";
        }
    }

    Timer {
        id: scrollBottomTimer
        interval: 35
        onTriggered: {
            if (messagesFlickable.contentHeight > messagesFlickable.height) {
                messagesFlickable.contentY = messagesFlickable.contentHeight - messagesFlickable.height;
            }
        }
    }

    Timer {
        id: orbAnimTimer
        interval: 45
        repeat: true
        running: root.visible && !Appearance.reduceMotion && (
            root.workingBgAgentsCount > 0
            || (QuickAgent.liveVoiceActive && (QuickAgent.speaking || QuickAgent.running || QuickAgent.voiceListening || QuickAgent.voiceTranscribing))
        )
        onTriggered: {
            root.orbPulsePhase = (root.orbPulsePhase + 0.24) % (Math.PI * 2);
            root.agentShimmerPhase = (root.agentShimmerPhase + 0.035) % 1.0;
        }
    }

    Connections {
        target: QuickAgent
        function onMessagesChanged() {
            scrollBottomTimer.restart();
        }
        function onVoicePartialTextChanged() {
            if (QuickAgent.messages.length > 0) {
                scrollBottomTimer.restart();
            }
        }
        function onLastTranscribedTextChanged() {
            scrollBottomTimer.restart();
        }
    }

    readonly property string livePhaseTitle: {
        const isTr = QuickAgent.liveSessionMode === "translate";
        const trLang = QuickAgent.liveTranslateLang.toUpperCase();
        switch (QuickAgent.livePhase) {
        case "connecting":
            return isTr
                ? Translation.tr("Connecting Translate (%1)…").arg(trLang)
                : Translation.tr("Connecting Gemini 4 Live…");
        case "speaking":
            return isTr
                ? Translation.tr("Translating → %1 · Tap orb to interrupt").arg(trLang)
                : Translation.tr("Speaking (%1) · Tap orb to interrupt").arg(QuickAgent.liveVoiceName);
        case "transcribing":
            return Translation.tr("Transcribing speech…");
        case "thinking":
            return QuickAgent.statusText || Translation.tr("Thinking…");
        case "muted":
            return Translation.tr("Muted · Tap orb or mic to resume");
        case "listening":
            return isTr
                ? Translation.tr("Listening · Translating → %1").arg(trLang)
                : Translation.tr("Listening (%1) · Speak naturally").arg(QuickAgent.liveVoiceName);
        default:
            return isTr
                ? Translation.tr("Live Translate · %1").arg(trLang)
                : Translation.tr("Gemini 4 Live · %1").arg(QuickAgent.liveVoiceName);
        }
    }

    Rectangle {
        anchors.fill: parent
        color: Appearance.colors.colLayer1
    }

    ColumnLayout {
        id: mainColumn
        anchors.fill: parent
        anchors.margins: 10
        spacing: 8

        // === 1. COMPACT SINGLE-ROW TOOLBAR (Model Picker + 4 Clean Action Icons) ===
        RowLayout {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            spacing: 6

            // Model selector chip
            RippleButton {
                id: modelSelectorBtn
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                Layout.maximumWidth: 205
                implicitHeight: 32
                buttonRadius: 16
                colBackground: root.modelPickerOpen
                    ? Appearance.colors.colSecondaryContainer
                    : Appearance.colors.colLayer2
                colBackgroundHover: Appearance.colors.colLayer2Hover
                onClicked: {
                    root.modelPickerOpen = !root.modelPickerOpen;
                    if (root.modelPickerOpen) {
                        root.geminiDrawerOpen = false;
                        if (QuickAgent.availableModels.length <= 1) {
                            QuickAgent.refreshModels();
                        }
                    }
                }

                contentItem: RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 8
                    spacing: 5

                    MaterialSymbol {
                        text: QuickAgent.selectedModel === "auto" ? "auto_awesome" : "bolt"
                        fill: 1
                        iconSize: 15
                        color: root.modelPickerOpen
                            ? Appearance.colors.colOnSecondaryContainer
                            : Appearance.colors.colPrimary
                    }

                    StyledText {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: QuickAgent.selectedModel === "auto"
                            ? ((QuickAgent.running || QuickAgent.messages.length > 0) && QuickAgent.activeModelLabel !== "Auto"
                                ? `Auto · ${root.compactModelLabel(QuickAgent.activeModelLabel)}`
                                : "Auto Router")
                            : root.compactModelLabel(QuickAgent.modelLabelFor(QuickAgent.selectedModel))
                        font.pixelSize: Appearance.font.pixelSize.small
                        font.weight: Font.DemiBold
                        color: root.modelPickerOpen
                            ? Appearance.colors.colOnSecondaryContainer
                            : Appearance.colors.colOnLayer1
                        elide: Text.ElideRight
                    }

                    MaterialSymbol {
                        text: root.modelPickerOpen ? "expand_less" : "expand_more"
                        iconSize: 16
                        color: root.modelPickerOpen
                            ? Appearance.colors.colOnSecondaryContainer
                            : Appearance.colors.colSubtext
                    }
                }

                StyledToolTip {
                    text: Translation.tr("Select model or Auto Smart Router")
                }
            }

            Item {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
            }

            // Voice & Gemini API Settings toggle
            RippleButton {
                objectName: "geminiApiTuningButton"
                implicitWidth: 30
                implicitHeight: 30
                buttonRadius: 15
                colBackground: root.geminiDrawerOpen
                    ? Appearance.colors.colSecondaryContainer
                    : Appearance.colors.colLayer2
                colBackgroundHover: Appearance.colors.colLayer2Hover
                onClicked: {
                    root.geminiDrawerOpen = !root.geminiDrawerOpen;
                    if (root.geminiDrawerOpen) {
                        root.modelPickerOpen = false;
                        QuickAgent.refreshGeminiKeyStatus();
                    }
                }

                contentItem: Item {
                    anchors.fill: parent

                    MaterialSymbol {
                        anchors.centerIn: parent
                        text: "tune"
                        iconSize: 16
                        color: root.geminiDrawerOpen
                            ? Appearance.colors.colOnSecondaryContainer
                            : Appearance.colors.colOnLayer1
                    }

                    Rectangle {
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.rightMargin: 4
                        anchors.topMargin: 4
                        width: 6
                        height: 6
                        radius: 3
                        color: QuickAgent.geminiApiConfigured
                            ? Appearance.colors.colPrimary
                            : Appearance.colors.colError
                    }
                }

                StyledToolTip {
                    text: QuickAgent.geminiApiConfigured
                        ? Translation.tr("Voice, Translate & Gemini API settings (%1)").arg(QuickAgent.geminiApiMaskedKey || "Connected")
                        : Translation.tr("Configure Gemini API & Voice settings")
                }
            }

            // Spoken reply / Stop speaking
            RippleButton {
                implicitWidth: 30
                implicitHeight: 30
                buttonRadius: 15
                colBackground: QuickAgent.speaking
                    ? Appearance.colors.colErrorContainer
                    : Appearance.colors.colLayer2
                colBackgroundHover: QuickAgent.speaking
                    ? Appearance.colors.colErrorContainer
                    : Appearance.colors.colLayer2Hover
                onClicked: QuickAgent.speaking ? QuickAgent.stopSpeaking() : QuickAgent.toggleVoiceReply()
                contentItem: MaterialSymbol {
                    anchors.centerIn: parent
                    text: QuickAgent.speaking
                        ? "stop"
                        : (QuickAgent.voiceReplyEnabled ? "volume_up" : "volume_off")
                    fill: QuickAgent.speaking ? 1 : 0
                    iconSize: 16
                    color: QuickAgent.speaking
                        ? Appearance.colors.colOnErrorContainer
                        : (QuickAgent.voiceReplyEnabled ? Appearance.colors.colOnLayer1 : Appearance.colors.colSubtext)
                }
                StyledToolTip {
                    text: QuickAgent.speaking
                        ? Translation.tr("Stop speaking")
                        : (QuickAgent.voiceReplyEnabled
                            ? Translation.tr("Spoken replies: On")
                            : Translation.tr("Spoken replies: Muted"))
                }
            }

            // New chat
            RippleButton {
                implicitWidth: 30
                implicitHeight: 30
                buttonRadius: 15
                enabled: QuickAgent.messages.length > 0 || QuickAgent.running
                colBackground: Appearance.colors.colLayer2
                colBackgroundHover: Appearance.colors.colLayer2Hover
                onClicked: {
                    QuickAgent.newChat();
                    promptInput.forceActiveFocus();
                }
                contentItem: MaterialSymbol {
                    anchors.centerIn: parent
                    text: "edit_square"
                    iconSize: 15
                    color: (QuickAgent.messages.length > 0 || QuickAgent.running)
                        ? Appearance.colors.colOnLayer1
                        : Appearance.colors.colSubtext
                }
                StyledToolTip {
                    text: Translation.tr("New conversation")
                }
            }

            // Continue in terminal
            RippleButton {
                implicitWidth: 30
                implicitHeight: 30
                buttonRadius: 15
                colBackground: Appearance.colors.colLayer2
                colBackgroundHover: Appearance.colors.colLayer2Hover
                onClicked: QuickAgent.openInTerminal()
                contentItem: MaterialSymbol {
                    anchors.centerIn: parent
                    text: "terminal"
                    iconSize: 16
                    color: Appearance.colors.colOnLayer1
                }
                StyledToolTip {
                    text: Translation.tr("Continue in terminal")
                }
            }
        }

        // === 2A. POPOVER: MODEL PICKER ===
        Rectangle {
            visible: root.modelPickerOpen
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            implicitHeight: Math.min(210, modelPickerList.contentHeight + 12)
            radius: Appearance.rounding.normal
            color: Appearance.colors.colLayer2
            border.width: 1
            border.color: ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.5)
            clip: true

            ListView {
                id: modelPickerList
                anchors.fill: parent
                anchors.margins: 6
                spacing: 2
                clip: true
                model: QuickAgent.availableModels

                delegate: RippleButton {
                    id: modelOptionBtn
                    required property var modelData
                    readonly property bool isSelected: QuickAgent.selectedModel === modelOptionBtn.modelData.id
                    width: modelPickerList.width
                    implicitHeight: 32
                    buttonRadius: Appearance.rounding.small
                    colBackground: isSelected ? Appearance.colors.colSecondaryContainer : "transparent"
                    colBackgroundHover: Appearance.colors.colLayer1Hover
                    onClicked: {
                        QuickAgent.selectModel(modelOptionBtn.modelData.id);
                        root.modelPickerOpen = false;
                        promptInput.forceActiveFocus();
                    }

                    contentItem: RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        spacing: 8

                        MaterialSymbol {
                            text: modelOptionBtn.modelData.provider === "auto"
                                ? "auto_awesome"
                                : (modelOptionBtn.modelData.provider === "gemini-api"
                                    ? "bolt"
                                    : (modelOptionBtn.modelData.provider === "ollama" ? "memory" : "smart_toy"))
                            iconSize: 15
                            color: modelOptionBtn.isSelected
                                ? Appearance.colors.colOnSecondaryContainer
                                : Appearance.colors.colSubtext
                        }

                        StyledText {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: modelOptionBtn.modelData.label || modelOptionBtn.modelData.id
                            font.pixelSize: Appearance.font.pixelSize.small
                            font.weight: modelOptionBtn.isSelected ? Font.DemiBold : Font.Normal
                            color: modelOptionBtn.isSelected
                                ? Appearance.colors.colOnSecondaryContainer
                                : Appearance.colors.colOnLayer1
                            elide: Text.ElideRight
                        }

                        MaterialSymbol {
                            visible: modelOptionBtn.isSelected
                            text: "check"
                            iconSize: 16
                            color: Appearance.colors.colPrimary
                        }
                    }
                }
            }
        }

        // === 2B. POPOVER: VOICE, TRANSLATE & GEMINI API SETTINGS ===
        Rectangle {
            id: geminiTuningDrawer
            objectName: "geminiApiTuningDrawer"
            visible: root.geminiDrawerOpen
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            implicitHeight: geminiDrawerCol.implicitHeight + 20
            radius: Appearance.rounding.normal
            color: Appearance.colors.colLayer2
            border.width: 1
            border.color: ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.5)

            ColumnLayout {
                id: geminiDrawerCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 10
                spacing: 9

                // Mode selector (2 equal-width segmented pills)
                RowLayout {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    spacing: 6

                    RippleButton {
                        objectName: "liveModeAssistantPill"
                        Layout.fillWidth: true
                        Layout.preferredWidth: 0
                        implicitHeight: 30
                        buttonRadius: 15
                        colBackground: QuickAgent.liveSessionMode !== "translate"
                            ? Appearance.colors.colPrimaryContainer
                            : Appearance.colors.colLayer1
                        colBackgroundHover: QuickAgent.liveSessionMode !== "translate"
                            ? Appearance.colors.colPrimaryContainer
                            : Appearance.colors.colLayer1Hover
                        onClicked: QuickAgent.setLiveSessionMode("assistant")

                        contentItem: Item {
                            RowLayout {
                                anchors.centerIn: parent
                                spacing: 5

                                MaterialSymbol {
                                    text: "auto_awesome"
                                    fill: QuickAgent.liveSessionMode !== "translate" ? 1 : 0
                                    iconSize: 14
                                    color: QuickAgent.liveSessionMode !== "translate"
                                        ? Appearance.colors.colOnPrimaryContainer
                                        : Appearance.colors.colSubtext
                                }

                                StyledText {
                                    text: Translation.tr("Live Assistant")
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    font.weight: Font.DemiBold
                                    color: QuickAgent.liveSessionMode !== "translate"
                                        ? Appearance.colors.colOnPrimaryContainer
                                        : Appearance.colors.colOnLayer1
                                }
                            }
                        }
                    }

                    RippleButton {
                        objectName: "liveModeTranslatePill"
                        Layout.fillWidth: true
                        Layout.preferredWidth: 0
                        implicitHeight: 30
                        buttonRadius: 15
                        colBackground: QuickAgent.liveSessionMode === "translate"
                            ? Appearance.colors.colTertiaryContainer
                            : Appearance.colors.colLayer1
                        colBackgroundHover: QuickAgent.liveSessionMode === "translate"
                            ? Appearance.colors.colTertiaryContainer
                            : Appearance.colors.colLayer1Hover
                        onClicked: QuickAgent.setLiveSessionMode("translate")

                        contentItem: Item {
                            RowLayout {
                                anchors.centerIn: parent
                                spacing: 5

                                MaterialSymbol {
                                    text: "translate"
                                    iconSize: 14
                                    color: QuickAgent.liveSessionMode === "translate"
                                        ? Appearance.colors.colOnTertiaryContainer
                                        : Appearance.colors.colSubtext
                                }

                                StyledText {
                                    text: Translation.tr("Live Translate")
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    font.weight: Font.DemiBold
                                    color: QuickAgent.liveSessionMode === "translate"
                                        ? Appearance.colors.colOnTertiaryContainer
                                        : Appearance.colors.colOnLayer1
                                }
                            }
                        }
                    }
                }

                // Target language row (visible when Live Translate is selected)
                RowLayout {
                    visible: QuickAgent.liveSessionMode === "translate"
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    spacing: 4

                    StyledText {
                        text: Translation.tr("Target:")
                        font.pixelSize: Appearance.font.pixelSize.small
                        color: Appearance.colors.colSubtext
                    }

                    Repeater {
                        model: QuickAgent.liveTranslateLangOptions
                        delegate: RippleButton {
                            id: langPill
                            required property var modelData
                            readonly property bool active: QuickAgent.liveTranslateLang === langPill.modelData.id
                            Layout.fillWidth: true
                            Layout.preferredWidth: 0
                            implicitHeight: 28
                            buttonRadius: 14
                            colBackground: active
                                ? Appearance.colors.colSecondaryContainer
                                : Appearance.colors.colLayer1
                            colBackgroundHover: Appearance.colors.colLayer1Hover
                            onClicked: QuickAgent.setLiveTranslateLang(langPill.modelData.id)

                            contentItem: StyledText {
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                                text: langPill.modelData.label
                                font.pixelSize: Appearance.font.pixelSize.small
                                font.weight: langPill.active ? Font.DemiBold : Font.Medium
                                color: langPill.active
                                    ? Appearance.colors.colOnSecondaryContainer
                                    : Appearance.colors.colOnLayer1
                            }
                        }
                    }
                }

                // Symmetric 4x2 Voice Persona grid
                GridLayout {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    columns: 4
                    uniformCellWidths: true
                    columnSpacing: 5
                    rowSpacing: 5

                    Repeater {
                        model: QuickAgent.liveVoiceOptions
                        delegate: RippleButton {
                            id: voiceChip
                            required property var modelData
                            readonly property string voiceId: String(voiceChip.modelData)
                            readonly property bool active: QuickAgent.liveVoiceName === voiceId
                            Layout.fillWidth: true
                            Layout.preferredWidth: 0
                            implicitHeight: 29
                            buttonRadius: 14.5
                            colBackground: active
                                ? Appearance.colors.colPrimaryContainer
                                : Appearance.colors.colLayer1
                            colBackgroundHover: active
                                ? Appearance.colors.colPrimaryContainer
                                : Appearance.colors.colLayer1Hover
                            onClicked: QuickAgent.setLiveVoiceName(voiceChip.voiceId)

                            contentItem: StyledText {
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                                text: voiceChip.voiceId
                                font.pixelSize: Appearance.font.pixelSize.small
                                font.weight: voiceChip.active ? Font.DemiBold : Font.Normal
                                color: voiceChip.active
                                    ? Appearance.colors.colOnPrimaryContainer
                                    : Appearance.colors.colOnLayer1
                            }
                        }
                    }
                }

                // Thinking effort row (Assistant mode)
                RowLayout {
                    visible: QuickAgent.liveSessionMode !== "translate"
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    spacing: 4

                    StyledText {
                        text: Translation.tr("Thinking:")
                        font.pixelSize: Appearance.font.pixelSize.small
                        color: Appearance.colors.colSubtext
                    }

                    Repeater {
                        model: QuickAgent.liveThinkingOptions
                        delegate: RippleButton {
                            id: thinkChip
                            required property var modelData
                            readonly property bool active: QuickAgent.liveThinkingLevel === thinkChip.modelData.id
                            Layout.fillWidth: true
                            Layout.preferredWidth: 0
                            implicitHeight: 28
                            buttonRadius: 14
                            colBackground: active
                                ? Appearance.colors.colSecondaryContainer
                                : Appearance.colors.colLayer1
                            colBackgroundHover: Appearance.colors.colLayer1Hover
                            onClicked: QuickAgent.setLiveThinkingLevel(thinkChip.modelData.id)

                            contentItem: StyledText {
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                                text: thinkChip.modelData.label
                                font.pixelSize: Appearance.font.pixelSize.small
                                font.weight: thinkChip.active ? Font.DemiBold : Font.Normal
                                color: thinkChip.active
                                    ? Appearance.colors.colOnSecondaryContainer
                                    : Appearance.colors.colOnLayer1
                            }
                        }
                    }
                }

                // Wake-word & Live Screen Vision quick toggles
                RowLayout {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    spacing: 6

                    RippleButton {
                        Layout.fillWidth: true
                        Layout.preferredWidth: 0
                        implicitHeight: 30
                        buttonRadius: 15
                        colBackground: QuickAgent.wakeWordEnabled
                            ? Appearance.colors.colSecondaryContainer
                            : Appearance.colors.colLayer1
                        colBackgroundHover: Appearance.colors.colLayer1Hover
                        onClicked: QuickAgent.toggleWakeWord()

                        contentItem: Item {
                            RowLayout {
                                anchors.centerIn: parent
                                spacing: 5

                                MaterialSymbol {
                                    text: QuickAgent.wakeWordEnabled ? "hearing" : "hearing_disabled"
                                    iconSize: 14
                                    color: QuickAgent.wakeWordEnabled
                                        ? Appearance.colors.colOnSecondaryContainer
                                        : Appearance.colors.colSubtext
                                }

                                StyledText {
                                    text: QuickAgent.wakeWordEnabled
                                        ? Translation.tr('"Hey Agent" On')
                                        : Translation.tr('"Hey Agent" Off')
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    font.weight: Font.Medium
                                    color: QuickAgent.wakeWordEnabled
                                        ? Appearance.colors.colOnSecondaryContainer
                                        : Appearance.colors.colSubtext
                                }
                            }
                        }
                    }

                    RippleButton {
                        objectName: "liveScreenVisionToggle"
                        visible: QuickAgent.liveSessionMode !== "translate"
                        Layout.fillWidth: true
                        Layout.preferredWidth: 0
                        implicitHeight: 30
                        buttonRadius: 15
                        colBackground: QuickAgent.liveScreenShare
                            ? Appearance.colors.colSecondaryContainer
                            : Appearance.colors.colLayer1
                        colBackgroundHover: Appearance.colors.colLayer1Hover
                        onClicked: QuickAgent.toggleLiveScreenShare()

                        contentItem: Item {
                            RowLayout {
                                anchors.centerIn: parent
                                spacing: 5

                                MaterialSymbol {
                                    text: "screenshot_monitor"
                                    iconSize: 14
                                    color: QuickAgent.liveScreenShare
                                        ? Appearance.colors.colOnSecondaryContainer
                                        : Appearance.colors.colSubtext
                                }

                                StyledText {
                                    text: QuickAgent.liveScreenShare
                                        ? Translation.tr("Live Screen On")
                                        : Translation.tr("Live Screen Off")
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    font.weight: Font.Medium
                                    color: QuickAgent.liveScreenShare
                                        ? Appearance.colors.colOnSecondaryContainer
                                        : Appearance.colors.colSubtext
                                }
                            }
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    height: 1
                    color: ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.6)
                }

                // Gemini API Key Status, Ultra Credit Activation & Keyring Editor
                RowLayout {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    spacing: 6

                    MaterialSymbol {
                        text: QuickAgent.geminiApiTier === "paid"
                            ? "workspace_premium"
                            : (QuickAgent.geminiApiConfigured ? "verified" : "key")
                        fill: QuickAgent.geminiApiConfigured ? 1 : 0
                        iconSize: 15
                        color: QuickAgent.geminiApiTier === "paid"
                            ? Appearance.colors.colTertiary
                            : (QuickAgent.geminiApiConfigured
                                ? Appearance.colors.colPrimary
                                : Appearance.colors.colError)
                    }

                    StyledText {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: !QuickAgent.geminiApiConfigured
                            ? Translation.tr("Gemini API key missing")
                            : (QuickAgent.geminiApiTier === "paid"
                                ? `Ultra Paid · ${QuickAgent.geminiApiMaskedKey}`
                                : `Free Tier · ${QuickAgent.geminiApiMaskedKey}`)
                        font.pixelSize: Appearance.font.pixelSize.small
                        font.weight: QuickAgent.geminiApiTier === "paid" ? Font.DemiBold : Font.Normal
                        color: Appearance.colors.colOnLayer1
                        elide: Text.ElideRight
                    }

                    RippleButton {
                        visible: QuickAgent.geminiApiConfigured
                        implicitWidth: 24
                        implicitHeight: 24
                        buttonRadius: 12
                        enabled: !QuickAgent.geminiApiProbing
                        colBackground: Appearance.colors.colLayer1
                        colBackgroundHover: Appearance.colors.colLayer1Hover
                        onClicked: QuickAgent.refreshGeminiKeyStatus(true)
                        contentItem: MaterialSymbol {
                            anchors.centerIn: parent
                            text: "refresh"
                            iconSize: 14
                            color: QuickAgent.geminiApiProbing
                                ? Appearance.colors.colPrimary
                                : Appearance.colors.colSubtext
                        }
                        StyledToolTip {
                            text: Translation.tr("Re-check Paid / Ultra API credit tier")
                        }
                    }

                    RippleButton {
                        implicitHeight: 26
                        implicitWidth: editKeyLabel.implicitWidth + 16
                        buttonRadius: 13
                        colBackground: Appearance.colors.colLayer1
                        colBackgroundHover: Appearance.colors.colLayer1Hover
                        onClicked: {
                            root.apiKeyEditOpen = !root.apiKeyEditOpen;
                            if (root.apiKeyEditOpen) {
                                apiKeyField.forceActiveFocus();
                            }
                        }

                        contentItem: StyledText {
                            id: editKeyLabel
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                            text: root.apiKeyEditOpen
                                ? Translation.tr("Cancel")
                                : (QuickAgent.geminiApiConfigured ? Translation.tr("Change") : Translation.tr("Add key"))
                            font.pixelSize: Appearance.font.pixelSize.small
                            font.weight: Font.Medium
                            color: Appearance.colors.colOnLayer1
                        }
                    }
                }

                // 1-Click Google AI Ultra Credit Redemption + Clipboard Key Paste (hidden once Paid Tier is active)
                RowLayout {
                    visible: QuickAgent.geminiApiTier !== "paid"
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    spacing: 6

                    RippleButton {
                        Layout.fillWidth: true
                        Layout.preferredWidth: 0
                        implicitHeight: 30
                        buttonRadius: 15
                        colBackground: Appearance.colors.colTertiaryContainer
                        colBackgroundHover: Appearance.colors.colTertiaryContainer
                        onClicked: QuickAgent.openAiStudioClaimCredits()

                        contentItem: Item {
                            RowLayout {
                                anchors.centerIn: parent
                                spacing: 5

                                MaterialSymbol {
                                    text: "redeem"
                                    iconSize: 14
                                    color: Appearance.colors.colOnTertiaryContainer
                                }

                                StyledText {
                                    text: Translation.tr("Claim Ultra Credits")
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    font.weight: Font.DemiBold
                                    color: Appearance.colors.colOnTertiaryContainer
                                }
                            }
                        }
                        StyledToolTip {
                            text: Translation.tr("Open AI Studio Billing & API Keys to redeem your included $40–$100/mo Ultra credits")
                        }
                    }

                    RippleButton {
                        Layout.fillWidth: true
                        Layout.preferredWidth: 0
                        implicitHeight: 30
                        buttonRadius: 15
                        colBackground: Appearance.colors.colLayer1
                        colBackgroundHover: Appearance.colors.colLayer1Hover
                        onClicked: QuickAgent.pasteGeminiApiKeyFromClipboard()

                        contentItem: Item {
                            RowLayout {
                                anchors.centerIn: parent
                                spacing: 5

                                MaterialSymbol {
                                    text: "content_paste"
                                    iconSize: 14
                                    color: Appearance.colors.colOnLayer1
                                }

                                StyledText {
                                    text: Translation.tr("Paste Copied Key")
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    font.weight: Font.Medium
                                    color: Appearance.colors.colOnLayer1
                                }
                            }
                        }
                        StyledToolTip {
                            text: Translation.tr("Paste & save an AIza… paid key directly from your clipboard")
                        }
                    }
                }

                RowLayout {
                    visible: root.apiKeyEditOpen || !QuickAgent.geminiApiConfigured
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    spacing: 6

                    TextField {
                        id: apiKeyField
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        echoMode: TextInput.Password
                        font.family: Appearance.font.family.monospace
                        font.pixelSize: Appearance.font.pixelSize.small
                        color: Appearance.colors.colOnLayer1
                        placeholderText: Translation.tr("Paste AIza… key")
                        onAccepted: {
                            const val = apiKeyField.text.trim();
                            if (val.length >= 20) {
                                QuickAgent.saveGeminiApiKey(val);
                                apiKeyField.text = "";
                                root.apiKeyEditOpen = false;
                            }
                        }
                    }

                    RippleButton {
                        implicitHeight: 30
                        implicitWidth: saveKeyText.implicitWidth + 16
                        buttonRadius: 15
                        enabled: !QuickAgent.geminiApiSaving && apiKeyField.text.trim().length >= 20
                        colBackground: enabled ? Appearance.colors.colPrimary : Appearance.colors.colLayer1
                        colBackgroundHover: Appearance.colors.colPrimaryHover
                        onClicked: {
                            const val = apiKeyField.text.trim();
                            if (val.length >= 20) {
                                QuickAgent.saveGeminiApiKey(val);
                                apiKeyField.text = "";
                                root.apiKeyEditOpen = false;
                            }
                        }

                        contentItem: StyledText {
                            id: saveKeyText
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                            text: QuickAgent.geminiApiSaving ? Translation.tr("…") : Translation.tr("Save")
                            font.pixelSize: Appearance.font.pixelSize.small
                            font.weight: Font.DemiBold
                            color: apiKeyField.text.trim().length >= 20
                                ? Appearance.colors.colOnPrimary
                                : Appearance.colors.colSubtext
                        }
                    }
                }
            }
        }

        // === 3. SLEEK DOCKED GEMINI LIVE VOICE CARD (Compact 54px Idle Bar -> Full Live Orb & Transcript Stage) ===
        Rectangle {
            id: liveStageCard
            objectName: "liveVoiceStage"
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            implicitHeight: liveStageLayout.implicitHeight + 18
            radius: 16
            color: Appearance.colors.colLayer2
            border.width: QuickAgent.liveVoiceActive ? 1 : 0
            border.color: QuickAgent.speaking
                ? ColorUtils.transparentize(Appearance.colors.colPrimary, 0.4)
                : ColorUtils.transparentize(Appearance.colors.colTertiary, 0.45)

            ColumnLayout {
                id: liveStageLayout
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 9
                spacing: 8

                // --- IDLE COMPACT LAUNCHER (!QuickAgent.liveVoiceActive) ---
                RowLayout {
                    visible: !QuickAgent.liveVoiceActive
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    spacing: 9

                    Rectangle {
                        width: 34
                        height: 34
                        radius: 17
                        color: (QuickAgent.voiceListening || QuickAgent.voiceTranscribing)
                            ? Appearance.colors.colTertiary
                            : (QuickAgent.wakeWordEnabled && !QuickAgent.wakeMicAvailable
                                ? Appearance.colors.colErrorContainer
                                : (QuickAgent.liveSessionMode === "translate"
                                    ? Appearance.colors.colTertiaryContainer
                                    : Appearance.colors.colPrimaryContainer))

                        MaterialSymbol {
                            anchors.centerIn: parent
                            text: QuickAgent.voiceTranscribing
                                ? "subtitles"
                                : (QuickAgent.voiceListening
                                    ? "mic"
                                    : (QuickAgent.wakeWordEnabled && !QuickAgent.wakeMicAvailable
                                        ? "mic_off"
                                        : (QuickAgent.liveSessionMode === "translate" ? "translate" : "graphic_eq")))
                            fill: 1
                            iconSize: 18
                            color: (QuickAgent.voiceListening || QuickAgent.voiceTranscribing)
                                ? Appearance.colors.colOnTertiary
                                : (QuickAgent.wakeWordEnabled && !QuickAgent.wakeMicAvailable
                                    ? Appearance.colors.colOnErrorContainer
                                    : (QuickAgent.liveSessionMode === "translate"
                                        ? Appearance.colors.colOnTertiaryContainer
                                        : Appearance.colors.colOnPrimaryContainer))
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        spacing: 1

                        StyledText {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: QuickAgent.voiceTranscribing
                                ? Translation.tr("Transcribing…")
                                : (QuickAgent.voiceListening
                                    ? Translation.tr("Listening… Speak now")
                                    : (QuickAgent.liveSessionMode === "translate"
                                        ? Translation.tr("Live Translate · %1").arg(QuickAgent.liveTranslateLang.toUpperCase())
                                        : Translation.tr("Gemini 4 Live")))
                            font.pixelSize: Appearance.font.pixelSize.small
                            font.weight: Font.DemiBold
                            color: (QuickAgent.voiceListening || QuickAgent.voiceTranscribing)
                                ? Appearance.colors.colTertiary
                                : Appearance.colors.colOnLayer1
                            elide: Text.ElideRight
                        }

                        StyledText {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: QuickAgent.voiceListening
                                ? Translation.tr('Wake word active · Say command or "live mode"')
                                : (QuickAgent.wakeWordEnabled && !QuickAgent.wakeMicAvailable
                                    ? Translation.tr("No mic input · Enable LE Audio or connect a mic")
                                    : (QuickAgent.liveSessionMode === "translate"
                                        ? Translation.tr("Real-time speech interpreter")
                                        : `${QuickAgent.liveVoiceName} · ${Translation.tr('Say "Hey Agent" or tap Live')}`))
                            font.pixelSize: Appearance.font.pixelSize.small
                            color: (QuickAgent.wakeWordEnabled && !QuickAgent.wakeMicAvailable && !QuickAgent.voiceListening)
                                ? Appearance.colors.colError
                                : Appearance.colors.colSubtext
                            elide: Text.ElideRight
                        }
                    }

                    // Quick 1-tap toggle between Assistant & Translate
                    RippleButton {
                        implicitWidth: 30
                        implicitHeight: 30
                        buttonRadius: 15
                        colBackground: QuickAgent.liveSessionMode === "translate"
                            ? Appearance.colors.colTertiaryContainer
                            : Appearance.colors.colLayer1
                        colBackgroundHover: Appearance.colors.colLayer1Hover
                        onClicked: QuickAgent.setLiveSessionMode(QuickAgent.liveSessionMode === "translate" ? "assistant" : "translate")

                        contentItem: MaterialSymbol {
                            anchors.centerIn: parent
                            text: "translate"
                            iconSize: 15
                            color: QuickAgent.liveSessionMode === "translate"
                                ? Appearance.colors.colOnTertiaryContainer
                                : Appearance.colors.colSubtext
                        }

                        StyledToolTip {
                            text: QuickAgent.liveSessionMode === "translate"
                                ? Translation.tr("Switch to Live AI Assistant")
                                : Translation.tr("Switch to Live Speech Translate (%1)").arg(QuickAgent.liveTranslateLang.toUpperCase())
                        }
                    }

                    // Primary Start Live CTA
                    RippleButton {
                        id: dockedStartBtn
                        objectName: "dockedStartLiveButton"
                        implicitHeight: 32
                        implicitWidth: startLiveDockRow.implicitWidth + 20
                        buttonRadius: 16
                        colBackground: Appearance.colors.colTertiary
                        colBackgroundHover: Appearance.colors.colTertiary
                        onClicked: QuickAgent.startLiveVoice()

                        contentItem: Item {
                            RowLayout {
                                id: startLiveDockRow
                                anchors.centerIn: parent
                                spacing: 5

                                MaterialSymbol {
                                    text: "record_voice_over"
                                    fill: 1
                                    iconSize: 15
                                    color: Appearance.colors.colOnTertiary
                                }

                                StyledText {
                                    text: Translation.tr("Live")
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    font.weight: Font.DemiBold
                                    color: Appearance.colors.colOnTertiary
                                }
                            }
                        }

                        StyledToolTip {
                            text: Translation.tr("Start Live Voice conversation (Super+Ctrl+Alt+A)")
                        }
                    }
                }

                // --- ACTIVE LIVE CALL HEADER (QuickAgent.liveVoiceActive) ---
                RowLayout {
                    visible: QuickAgent.liveVoiceActive
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    spacing: 6

                    Rectangle {
                        id: livePulseDot
                        width: 8
                        height: 8
                        radius: 4
                        color: QuickAgent.liveMicMuted
                            ? Appearance.colors.colSubtext
                            : (QuickAgent.speaking
                                ? Appearance.colors.colPrimary
                                : Appearance.colors.colTertiary)

                        SequentialAnimation on opacity {
                            running: QuickAgent.liveVoiceActive && !QuickAgent.liveMicMuted && !Appearance.reduceMotion
                            loops: Animation.Infinite
                            NumberAnimation { to: 0.35; duration: 600; easing.type: Easing.InOutSine }
                            NumberAnimation { to: 1.0; duration: 600; easing.type: Easing.InOutSine }
                            onRunningChanged: if (!running) livePulseDot.opacity = 1.0
                        }
                    }

                    StyledText {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: root.livePhaseTitle
                        font.pixelSize: Appearance.font.pixelSize.small
                        font.weight: Font.DemiBold
                        color: Appearance.colors.colOnLayer1
                        elide: Text.ElideRight
                    }

                    Rectangle {
                        visible: root.workingBgAgentsCount > 0
                        implicitHeight: 22
                        implicitWidth: liveHeaderAgentsBadge.implicitWidth + 12
                        radius: 11
                        color: root.nearlyDoneBgAgentsCount > 0
                            ? root.colEmeraldContainer
                            : Appearance.colors.colPrimaryContainer

                        RowLayout {
                            id: liveHeaderAgentsBadge
                            anchors.centerIn: parent
                            spacing: 4

                            MaterialSymbol {
                                text: "engineering"
                                fill: 1
                                iconSize: 13
                                color: root.nearlyDoneBgAgentsCount > 0
                                    ? root.colOnEmeraldContainer
                                    : Appearance.colors.colOnPrimaryContainer
                            }

                            StyledText {
                                text: root.workingBgAgentsCount === 1
                                    ? Translation.tr("1 Agent")
                                    : Translation.tr("%1 Agents").arg(root.workingBgAgentsCount)
                                font.pixelSize: Appearance.font.pixelSize.small
                                font.weight: Font.DemiBold
                                color: root.nearlyDoneBgAgentsCount > 0
                                    ? root.colOnEmeraldContainer
                                    : Appearance.colors.colOnPrimaryContainer
                            }
                        }
                    }

                    Rectangle {
                        implicitHeight: 22
                        implicitWidth: liveTimerText.implicitWidth + 12
                        radius: 11
                        color: Appearance.colors.colLayer1

                        StyledText {
                            id: liveTimerText
                            anchors.centerIn: parent
                            text: QuickAgent.liveCallDurationText
                            font.family: Appearance.font.family.monospace
                            font.pixelSize: Appearance.font.pixelSize.small
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colOnLayer1
                        }
                    }

                    RippleButton {
                        implicitWidth: 24
                        implicitHeight: 24
                        buttonRadius: 12
                        colBackground: "transparent"
                        colBackgroundHover: Appearance.colors.colLayer1Hover
                        onClicked: root.liveStageCompact = !root.liveStageCompact
                        contentItem: MaterialSymbol {
                            anchors.centerIn: parent
                            text: root.liveStageCompact ? "unfold_more" : "unfold_less"
                            iconSize: 16
                            color: Appearance.colors.colSubtext
                        }
                    }
                }

                // --- ACTIVE INTERACTIVE WAVEFORM ORB ---
                Item {
                    id: orbStageContainer
                    visible: QuickAgent.liveVoiceActive && !root.liveStageCompact
                    Layout.fillWidth: true
                    implicitHeight: 92

                    readonly property real dynamicEnergy: {
                        if (QuickAgent.speaking)
                            return 0.42 + 0.38 * Math.abs(Math.sin(root.orbPulsePhase));
                        if (QuickAgent.voiceListening)
                            return Math.min(1.0, QuickAgent.voiceLevel * 1.15);
                        if (QuickAgent.running || QuickAgent.voiceTranscribing)
                            return 0.25 + 0.22 * Math.abs(Math.sin(root.orbPulsePhase * 0.7));
                        return 0.06;
                    }

                    Rectangle {
                        anchors.centerIn: parent
                        width: Math.round(64 + orbStageContainer.dynamicEnergy * 28)
                        height: width
                        radius: width / 2
                        color: QuickAgent.speaking
                            ? ColorUtils.transparentize(Appearance.colors.colPrimary, 0.82)
                            : ColorUtils.transparentize(Appearance.colors.colTertiary, 0.82)
                        visible: !QuickAgent.liveMicMuted
                    }

                    Rectangle {
                        anchors.centerIn: parent
                        width: Math.round(64 + orbStageContainer.dynamicEnergy * 14)
                        height: width
                        radius: width / 2
                        color: QuickAgent.speaking
                            ? ColorUtils.transparentize(Appearance.colors.colPrimary, 0.65)
                            : ColorUtils.transparentize(Appearance.colors.colTertiary, 0.65)
                        visible: !QuickAgent.liveMicMuted
                    }

                    RippleButton {
                        id: liveOrbButton
                        objectName: "liveVoiceOrb"
                        anchors.centerIn: parent
                        implicitWidth: 62
                        implicitHeight: 62
                        buttonRadius: 31
                        colBackground: QuickAgent.liveMicMuted
                            ? Appearance.colors.colLayer1
                            : (QuickAgent.speaking
                                ? Appearance.colors.colPrimary
                                : (QuickAgent.running || QuickAgent.voiceTranscribing
                                    ? Appearance.colors.colSecondaryContainer
                                    : Appearance.colors.colTertiary))
                        colBackgroundHover: colBackground
                        onClicked: {
                            if (QuickAgent.speaking || QuickAgent.running) {
                                QuickAgent.interruptLiveVoice();
                            } else if (QuickAgent.liveMicMuted) {
                                QuickAgent.toggleLiveMute();
                            } else if (QuickAgent.voiceListening) {
                                QuickAgent.triggerVoiceCommand();
                            } else {
                                QuickAgent.interruptLiveVoice();
                            }
                        }

                        contentItem: Item {
                            anchors.fill: parent

                            Row {
                                id: waveBarsRow
                                visible: !QuickAgent.liveMicMuted && (QuickAgent.voiceListening || QuickAgent.speaking)
                                anchors.centerIn: parent
                                spacing: 3.5

                                Repeater {
                                    model: [0.55, 0.85, 1.0, 0.80, 0.50]
                                    delegate: Rectangle {
                                        id: waveBar
                                        required property int index
                                        required property var modelData
                                        width: 3.5
                                        radius: 2
                                        readonly property real waveOffset: Math.abs(Math.sin(root.orbPulsePhase + waveBar.index * 0.85))
                                        readonly property real barLevel: QuickAgent.speaking
                                            ? (0.28 + 0.72 * waveOffset * Number(waveBar.modelData))
                                            : Math.max(0.18, Math.min(1.0, (QuickAgent.voiceLevel * 1.35 + 0.12 * waveOffset) * Number(waveBar.modelData)))
                                        height: Math.round(7 + 20 * barLevel)
                                        anchors.verticalCenter: waveBarsRow.verticalCenter
                                        color: QuickAgent.speaking
                                            ? Appearance.colors.colOnPrimary
                                            : Appearance.colors.colOnTertiary
                                    }
                                }
                            }

                            MaterialSymbol {
                                visible: QuickAgent.liveMicMuted || (!QuickAgent.voiceListening && !QuickAgent.speaking)
                                anchors.centerIn: parent
                                text: QuickAgent.liveMicMuted
                                    ? "mic_off"
                                    : (QuickAgent.liveSessionMode === "translate" ? "translate" : "auto_awesome")
                                fill: 1
                                iconSize: 24
                                color: QuickAgent.liveMicMuted
                                    ? Appearance.colors.colSubtext
                                    : Appearance.colors.colOnSecondaryContainer
                            }
                        }
                    }
                }

                // --- REAL-TIME LIVE TRANSCRIPT STREAM (Active during Live Call or Active Dictation) ---
                Rectangle {
                    objectName: "liveTranscriptBox"
                    visible: QuickAgent.liveVoiceActive || QuickAgent.voiceListening || QuickAgent.voiceTranscribing
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    implicitHeight: liveTranscriptCol.implicitHeight + 16
                    radius: 12
                    color: Appearance.colors.colLayer1

                    ColumnLayout {
                        id: liveTranscriptCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 8
                        spacing: 6

                        RowLayout {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            spacing: 6

                            MaterialSymbol {
                                Layout.alignment: Qt.AlignTop
                                Layout.topMargin: 2
                                text: QuickAgent.voiceListening ? "mic" : "subtitles"
                                fill: QuickAgent.voiceListening ? 1 : 0
                                iconSize: 15
                                color: QuickAgent.voiceListening
                                    ? Appearance.colors.colTertiary
                                    : Appearance.colors.colSubtext
                            }

                            StyledText {
                                objectName: "liveUserTranscriptText"
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: QuickAgent.voicePartialText.length > 0
                                    ? `${QuickAgent.voicePartialText}▍`
                                    : (QuickAgent.lastTranscribedText.length > 0
                                        ? QuickAgent.lastTranscribedText
                                        : Translation.tr("Listening — your live words appear here…"))
                                font.family: Appearance.font.family.reading
                                font.pixelSize: Appearance.font.pixelSize.small
                                color: (QuickAgent.voicePartialText.length > 0 || QuickAgent.lastTranscribedText.length > 0)
                                    ? Appearance.colors.colOnLayer1
                                    : Appearance.colors.colSubtext
                                wrapMode: Text.Wrap
                                maximumLineCount: 3
                                elide: Text.ElideRight
                            }

                            // One-shot dictation quick send/cancel buttons
                            RippleButton {
                                visible: !QuickAgent.liveVoiceActive && QuickAgent.voiceListening
                                implicitWidth: 24
                                implicitHeight: 24
                                buttonRadius: 12
                                colBackground: Appearance.colors.colPrimary
                                colBackgroundHover: Appearance.colors.colPrimaryHover
                                onClicked: QuickAgent.triggerVoiceCommand()
                                contentItem: MaterialSymbol {
                                    anchors.centerIn: parent
                                    text: "check"
                                    iconSize: 14
                                    color: Appearance.colors.colOnPrimary
                                }
                            }

                            RippleButton {
                                visible: !QuickAgent.liveVoiceActive && QuickAgent.voiceListening
                                implicitWidth: 24
                                implicitHeight: 24
                                buttonRadius: 12
                                colBackground: Appearance.colors.colLayer2
                                colBackgroundHover: Appearance.colors.colLayer2Hover
                                onClicked: QuickAgent.cancelVoiceCommand()
                                contentItem: MaterialSymbol {
                                    anchors.centerIn: parent
                                    text: "close"
                                    iconSize: 14
                                    color: Appearance.colors.colSubtext
                                }
                            }
                        }

                        // Gemini live spoken/translated caption
                        Rectangle {
                            visible: QuickAgent.liveVoiceActive && (QuickAgent.speaking || QuickAgent.running) && QuickAgent.liveAssistantPreview.length > 0
                            Layout.fillWidth: true
                            height: 1
                            color: ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.65)
                        }

                        RowLayout {
                            visible: QuickAgent.liveVoiceActive && (QuickAgent.speaking || QuickAgent.running) && QuickAgent.liveAssistantPreview.length > 0
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            spacing: 6

                            MaterialSymbol {
                                Layout.alignment: Qt.AlignTop
                                Layout.topMargin: 2
                                text: QuickAgent.speaking ? "volume_up" : "auto_awesome"
                                fill: 1
                                iconSize: 14
                                color: Appearance.colors.colPrimary
                            }

                            StyledText {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: QuickAgent.liveAssistantPreview
                                font.family: Appearance.font.family.reading
                                font.pixelSize: Appearance.font.pixelSize.small
                                color: Appearance.colors.colSubtext
                                wrapMode: Text.Wrap
                                maximumLineCount: 2
                                elide: Text.ElideRight
                            }
                        }
                    }
                }

                // --- ACTIVE LIVE CALL CONTROLS (Uniform widths -> never overflows!) ---
                RowLayout {
                    visible: QuickAgent.liveVoiceActive
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    spacing: 6

                    RippleButton {
                        objectName: "liveMuteButton"
                        Layout.fillWidth: true
                        Layout.preferredWidth: 0
                        implicitHeight: 32
                        buttonRadius: 16
                        colBackground: QuickAgent.liveMicMuted
                            ? Appearance.colors.colSecondaryContainer
                            : Appearance.colors.colLayer1
                        colBackgroundHover: Appearance.colors.colLayer1Hover
                        onClicked: QuickAgent.toggleLiveMute()

                        contentItem: Item {
                            RowLayout {
                                anchors.centerIn: parent
                                spacing: 5

                                MaterialSymbol {
                                    text: QuickAgent.liveMicMuted ? "mic_off" : "mic"
                                    fill: 1
                                    iconSize: 15
                                    color: QuickAgent.liveMicMuted
                                        ? Appearance.colors.colOnSecondaryContainer
                                        : Appearance.colors.colOnLayer1
                                }

                                StyledText {
                                    text: QuickAgent.liveMicMuted ? Translation.tr("Unmute") : Translation.tr("Mute")
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    font.weight: Font.Medium
                                    color: QuickAgent.liveMicMuted
                                        ? Appearance.colors.colOnSecondaryContainer
                                        : Appearance.colors.colOnLayer1
                                }
                            }
                        }
                    }

                    RippleButton {
                        visible: QuickAgent.liveSessionMode !== "translate"
                        Layout.fillWidth: true
                        Layout.preferredWidth: 0
                        implicitHeight: 32
                        buttonRadius: 16
                        colBackground: QuickAgent.liveScreenShare
                            ? Appearance.colors.colSecondaryContainer
                            : Appearance.colors.colLayer1
                        colBackgroundHover: Appearance.colors.colLayer1Hover
                        onClicked: QuickAgent.toggleLiveScreenShare()

                        contentItem: Item {
                            RowLayout {
                                anchors.centerIn: parent
                                spacing: 5

                                MaterialSymbol {
                                    text: "screenshot_monitor"
                                    fill: QuickAgent.liveScreenShare ? 1 : 0
                                    iconSize: 15
                                    color: QuickAgent.liveScreenShare
                                        ? Appearance.colors.colOnSecondaryContainer
                                        : Appearance.colors.colOnLayer1
                                }

                                StyledText {
                                    text: Translation.tr("Screen")
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    font.weight: QuickAgent.liveScreenShare ? Font.DemiBold : Font.Medium
                                    color: QuickAgent.liveScreenShare
                                        ? Appearance.colors.colOnSecondaryContainer
                                        : Appearance.colors.colOnLayer1
                                }
                            }
                        }
                    }

                    RippleButton {
                        objectName: "liveEndCallButton"
                        Layout.fillWidth: true
                        Layout.preferredWidth: 0
                        implicitHeight: 32
                        buttonRadius: 16
                        colBackground: Appearance.colors.colErrorContainer
                        colBackgroundHover: Appearance.colors.colErrorContainer
                        onClicked: QuickAgent.stopLiveVoice()

                        contentItem: Item {
                            RowLayout {
                                anchors.centerIn: parent
                                spacing: 5

                                MaterialSymbol {
                                    text: "call_end"
                                    fill: 1
                                    iconSize: 15
                                    color: Appearance.colors.colOnErrorContainer
                                }

                                StyledText {
                                    text: Translation.tr("End")
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    font.weight: Font.DemiBold
                                    color: Appearance.colors.colOnErrorContainer
                                }
                            }
                        }
                    }
                }
            }
        }

        // === 3b. LIVE BACKGROUND SYSTEM AGENTS PROGRESS BAR & VERBOSE OUTPUT CARD ===
        Rectangle {
            id: liveBackgroundAgentsCard
            objectName: "liveBackgroundAgentsCard"
            visible: root.displayedBackgroundAgents.length > 0
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            implicitHeight: bgAgentsOuterCol.implicitHeight + 18
            radius: 16
            color: Appearance.colors.colLayer2
            border.width: 1
            border.color: root.nearlyDoneBgAgentsCount > 0
                ? ColorUtils.transparentize(root.colEmeraldAccent, 0.42)
                : (root.workingBgAgentsCount > 0
                    ? ColorUtils.transparentize(Appearance.colors.colPrimary, 0.45)
                    : ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.55))

            ColumnLayout {
                id: bgAgentsOuterCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 9
                spacing: 7

                // Header Row: Pulsing Activity Icon + Title + Verbose Toggle + Dismiss
                RowLayout {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    spacing: 7

                    Rectangle {
                        width: 28
                        height: 28
                        radius: 14
                        color: root.nearlyDoneBgAgentsCount > 0 || (root.workingBgAgentsCount === 0 && root.displayedBackgroundAgents.length > 0 && root.displayedBackgroundAgents[0].state !== "error")
                            ? root.colEmeraldContainer
                            : (root.workingBgAgentsCount > 0
                                ? Appearance.colors.colPrimaryContainer
                                : Appearance.colors.colErrorContainer)

                        MaterialSymbol {
                            anchors.centerIn: parent
                            text: root.workingBgAgentsCount > 0
                                ? (root.nearlyDoneBgAgentsCount > 0 ? "task_alt" : "engineering")
                                : (root.displayedBackgroundAgents.length > 0 && root.displayedBackgroundAgents[0].state === "error"
                                    ? "error"
                                    : "check_circle")
                            fill: 1
                            iconSize: 16
                            opacity: (root.workingBgAgentsCount > 0 && !Appearance.reduceMotion)
                                ? (0.55 + 0.45 * Math.abs(Math.sin(root.orbPulsePhase * 0.6)))
                                : 1.0
                            color: root.nearlyDoneBgAgentsCount > 0 || (root.workingBgAgentsCount === 0 && root.displayedBackgroundAgents.length > 0 && root.displayedBackgroundAgents[0].state !== "error")
                                ? root.colOnEmeraldContainer
                                : (root.workingBgAgentsCount > 0
                                    ? Appearance.colors.colOnPrimaryContainer
                                    : Appearance.colors.colOnErrorContainer)
                        }
                    }

                    StyledText {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: root.workingBgAgentsCount > 0
                            ? (root.workingBgAgentsCount === 1
                                ? Translation.tr("1 Agent Working")
                                : Translation.tr("%1 Agents Working").arg(root.workingBgAgentsCount))
                            : (root.displayedBackgroundAgents.length > 0 && root.displayedBackgroundAgents[0].state === "error"
                                ? Translation.tr("Background Agent Failed")
                                : Translation.tr("Background Agent Finished"))
                        font.pixelSize: Appearance.font.pixelSize.small
                        font.weight: Font.DemiBold
                        color: Appearance.colors.colOnLayer1
                        elide: Text.ElideRight
                    }

                    // Verbose Output Toggle Chip
                    RippleButton {
                        objectName: "toggleAgentVerboseButton"
                        implicitHeight: 26
                        implicitWidth: verboseBtnRow.implicitWidth + 14
                        buttonRadius: 13
                        colBackground: root.agentVerboseOpen
                            ? Appearance.colors.colSecondaryContainer
                            : Appearance.colors.colLayer1
                        colBackgroundHover: Appearance.colors.colLayer1Hover
                        onClicked: root.agentVerboseOpen = !root.agentVerboseOpen

                        contentItem: RowLayout {
                            id: verboseBtnRow
                            anchors.centerIn: parent
                            spacing: 4

                            MaterialSymbol {
                                text: "terminal"
                                iconSize: 14
                                color: root.agentVerboseOpen
                                    ? Appearance.colors.colOnSecondaryContainer
                                    : Appearance.colors.colSubtext
                            }

                            StyledText {
                                text: root.agentVerboseOpen ? Translation.tr("Hide logs") : Translation.tr("Verbose")
                                font.pixelSize: Appearance.font.pixelSize.small
                                font.weight: Font.Medium
                                color: root.agentVerboseOpen
                                    ? Appearance.colors.colOnSecondaryContainer
                                    : Appearance.colors.colSubtext
                            }
                        }
                    }

                    // Dismiss completed agent card button
                    RippleButton {
                        objectName: "dismissFinishedAgentsButton"
                        visible: root.workingBgAgentsCount === 0
                        implicitWidth: 24
                        implicitHeight: 24
                        buttonRadius: 12
                        colBackground: "transparent"
                        colBackgroundHover: Appearance.colors.colLayer1Hover
                        onClicked: QuickAgent.dismissFinishedDelegatedAgents()
                        contentItem: MaterialSymbol {
                            anchors.centerIn: parent
                            text: "close"
                            iconSize: 15
                            color: Appearance.colors.colSubtext
                        }
                        StyledToolTip {
                            text: Translation.tr("Dismiss finished agent log")
                        }
                    }
                }

                // Scroll-bounded per-agent progress & verbose log stream (keeps chat usable even with multiple agents)
                Flickable {
                    id: bgAgentsScroll
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    Layout.preferredHeight: Math.min(root.agentVerboseOpen ? 215 : 115, bgAgentsListCol.implicitHeight)
                    contentWidth: width
                    contentHeight: bgAgentsListCol.implicitHeight
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds

                    ScrollBar.vertical: ScrollBar {
                        policy: ScrollBar.AsNeeded
                    }

                    ColumnLayout {
                        id: bgAgentsListCol
                        width: bgAgentsScroll.width
                        spacing: 8

                        Repeater {
                            model: root.displayedBackgroundAgents
                            delegate: Rectangle {
                                id: bgAgentItem
                                required property int index
                                required property var modelData
                                readonly property string agState: String(modelData.state || modelData.status || "working")
                                readonly property bool isWorking: agState === "working"
                                readonly property bool isError: agState === "error"
                                readonly property bool isNearlyDone: isWorking && Boolean(modelData.nearlyFinished)
                                readonly property real prog: isWorking
                                    ? Math.max(0.08, Math.min(0.98, Number(modelData.progress) || 0.12))
                                    : (isError ? Math.max(0.15, Number(modelData.progress) || 0.5) : 1.0)
                                readonly property int elapsedSec: {
                                    if (typeof AgentProcessMonitor !== "undefined" && AgentProcessMonitor && isWorking) {
                                        return AgentProcessMonitor.liveElapsedFor(modelData.startedAt, modelData.elapsedSec || modelData.durationSec || 0);
                                    }
                                    return Math.max(0, Math.round(Number(modelData.elapsedSec || modelData.durationSec) || 0));
                                }
                                readonly property string formattedTime: (typeof AgentProcessMonitor !== "undefined" && AgentProcessMonitor)
                                    ? AgentProcessMonitor.formatDuration(elapsedSec)
                                    : `${elapsedSec}s`
                                readonly property string taskText: String(modelData.taskSummary || modelData.task || "").trim()
                                readonly property var stepList: Array.isArray(modelData.steps) ? modelData.steps : []
                                readonly property var logList: Array.isArray(modelData.verboseLog) ? modelData.verboseLog : []

                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                implicitHeight: bgAgentInnerCol.implicitHeight + 14
                                radius: 12
                                color: Appearance.colors.colLayer1

                                ColumnLayout {
                                    id: bgAgentInnerCol
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    anchors.margins: 7
                                    spacing: 5

                                    // Row 1: Agent Provider/Model + Step Counter + % & Live Elapsed Timer
                                    RowLayout {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        spacing: 6

                                        StyledText {
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                            text: {
                                                const prov = String(bgAgentItem.modelData.shortProvider || bgAgentItem.modelData.provider || "Live Agent");
                                                const mdl = String(bgAgentItem.modelData.model || "");
                                                return (mdl && mdl !== prov) ? `${prov} · ${mdl}` : prov;
                                            }
                                            font.pixelSize: Appearance.font.pixelSize.small
                                            font.weight: Font.DemiBold
                                            color: Appearance.colors.colOnLayer1
                                            elide: Text.ElideRight
                                        }

                                        Rectangle {
                                            visible: String(bgAgentItem.modelData.stepText || "").length > 0
                                            implicitHeight: 20
                                            implicitWidth: stepBadgeTxt.implicitWidth + 10
                                            radius: 10
                                            color: Appearance.colors.colLayer2

                                            StyledText {
                                                id: stepBadgeTxt
                                                anchors.centerIn: parent
                                                text: String(bgAgentItem.modelData.stepText || "")
                                                font.family: Appearance.font.family.monospace
                                                font.pixelSize: Appearance.font.pixelSize.small
                                                font.weight: Font.DemiBold
                                                color: Appearance.colors.colOnLayer2
                                            }
                                        }

                                        StyledText {
                                            text: bgAgentItem.isWorking
                                                ? (bgAgentItem.isNearlyDone
                                                    ? `${Translation.tr("Nearly done")} · ${bgAgentItem.formattedTime}`
                                                    : `${Math.round(bgAgentItem.prog * 100)}% · ${bgAgentItem.formattedTime}`)
                                                : (bgAgentItem.isError
                                                    ? `${Translation.tr("Failed")} · ${bgAgentItem.formattedTime}`
                                                    : `${Translation.tr("Done")} · ${bgAgentItem.formattedTime}`)
                                            font.family: Appearance.font.family.monospace
                                            font.pixelSize: Appearance.font.pixelSize.small
                                            font.weight: Font.DemiBold
                                            color: bgAgentItem.isError
                                                ? Appearance.colors.colError
                                                : (bgAgentItem.isNearlyDone || !bgAgentItem.isWorking
                                                    ? root.colEmeraldAccent
                                                    : Appearance.colors.colPrimary)
                                        }
                                    }

                                    // Row 2: Task description
                                    StyledText {
                                        visible: bgAgentItem.taskText.length > 0
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        text: bgAgentItem.taskText
                                        font.pixelSize: Appearance.font.pixelSize.small
                                        color: Appearance.colors.colSubtext
                                        wrapMode: Text.Wrap
                                        maximumLineCount: 2
                                        elide: Text.ElideRight
                                    }

                                    // Row 3: Animated Progress Bar
                                    Rectangle {
                                        id: progTrack
                                        objectName: "liveAgentProgressTrack_" + bgAgentItem.index
                                        Layout.fillWidth: true
                                        height: 6
                                        radius: 3
                                        color: Appearance.colors.colLayer2
                                        clip: true

                                        Rectangle {
                                            id: progFill
                                            objectName: "liveAgentProgressFill_" + bgAgentItem.index
                                            height: parent.height
                                            radius: 3
                                            width: Math.max(10, Math.round(parent.width * bgAgentItem.prog))
                                            color: bgAgentItem.isError
                                                ? Appearance.colors.colError
                                                : (bgAgentItem.isNearlyDone || !bgAgentItem.isWorking
                                                    ? root.colEmeraldAccent
                                                    : Appearance.colors.colPrimary)

                                            Behavior on width {
                                                enabled: !Appearance.reduceMotion
                                                NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
                                            }

                                            // Subtle traveling highlight shimmer while actively working
                                            Rectangle {
                                                visible: bgAgentItem.isWorking && !Appearance.reduceMotion
                                                width: Math.max(24, Math.round(parent.width * 0.35))
                                                height: parent.height
                                                radius: 3
                                                x: Math.round((parent.width + width) * root.agentShimmerPhase) - width
                                                color: "#44ffffff"
                                            }
                                        }
                                    }

                                    // Row 4: Live Current Step / Tool Action
                                    StyledText {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        text: String(bgAgentItem.modelData.statusText || Translation.tr("Working…"))
                                        font.pixelSize: Appearance.font.pixelSize.small
                                        font.weight: Font.Medium
                                        color: bgAgentItem.isError
                                            ? Appearance.colors.colError
                                            : Appearance.colors.colOnLayer1
                                        elide: Text.ElideRight
                                    }

                                    // Row 5: Collapsible Verbose Output & Checklist Console
                                    Rectangle {
                                        objectName: "liveAgentVerboseConsole_" + bgAgentItem.index
                                        visible: root.agentVerboseOpen && (
                                            bgAgentItem.stepList.length > 0
                                            || bgAgentItem.logList.length > 0
                                            || String(bgAgentItem.modelData.resultSummary || "").length > 0
                                        )
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        implicitHeight: verboseInnerCol.implicitHeight + 12
                                        radius: 9
                                        color: Appearance.colors.colLayer2

                                        ColumnLayout {
                                            id: verboseInnerCol
                                            anchors.left: parent.left
                                            anchors.right: parent.right
                                            anchors.top: parent.top
                                            anchors.margins: 6
                                            spacing: 3

                                            Repeater {
                                                model: bgAgentItem.stepList
                                                delegate: StyledText {
                                                    required property var modelData
                                                    Layout.fillWidth: true
                                                    Layout.minimumWidth: 0
                                                    text: {
                                                        const st = String(modelData.status || "");
                                                        const sym = (st === "done" || st === "skipped") ? "✓" : (st === "in_progress" ? "●" : "○");
                                                        return `${sym} ${modelData.title || ""}`;
                                                    }
                                                    font.pixelSize: Appearance.font.pixelSize.small
                                                    font.weight: String(modelData.status || "") === "in_progress" ? Font.DemiBold : Font.Normal
                                                    color: String(modelData.status || "") === "in_progress"
                                                        ? Appearance.colors.colPrimary
                                                        : ((String(modelData.status || "") === "done" || String(modelData.status || "") === "skipped")
                                                            ? root.colEmeraldAccent
                                                            : Appearance.colors.colSubtext)
                                                    elide: Text.ElideRight
                                                }
                                            }

                                            Rectangle {
                                                visible: bgAgentItem.stepList.length > 0 && bgAgentItem.logList.length > 0
                                                Layout.fillWidth: true
                                                height: 1
                                                color: ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.65)
                                            }

                                            Repeater {
                                                model: bgAgentItem.logList.slice(-8)
                                                delegate: StyledText {
                                                    required property var modelData
                                                    Layout.fillWidth: true
                                                    Layout.minimumWidth: 0
                                                    text: String(modelData || "")
                                                    font.family: Appearance.font.family.monospace
                                                    font.pixelSize: Appearance.font.pixelSize.small
                                                    color: Appearance.colors.colOnLayer2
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
                    }
                }
            }
        }

        // === 4. CONVERSATION & RICH MARKDOWN TRANSCRIPT STREAM ===
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumWidth: 0

            // Clean Empty State
            Column {
                visible: QuickAgent.messages.length === 0
                anchors.centerIn: parent
                width: Math.min(parent.width - 16, 320)
                spacing: 10

                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 48
                    height: 48
                    radius: 24
                    color: Appearance.colors.colLayer2

                    MaterialSymbol {
                        anchors.centerIn: parent
                        text: QuickAgent.liveVoiceActive ? "record_voice_over" : "auto_awesome"
                        fill: 1
                        iconSize: 24
                        color: Appearance.colors.colPrimary
                    }
                }

                StyledText {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: QuickAgent.liveVoiceActive
                        ? Translation.tr("Listening — start talking")
                        : Translation.tr("How can I help?")
                    font.pixelSize: Appearance.font.pixelSize.normal
                    font.weight: Font.DemiBold
                    color: Appearance.colors.colOnLayer1
                    wrapMode: Text.Wrap
                }

                StyledText {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: QuickAgent.liveVoiceActive
                        ? Translation.tr("Your spoken conversation and answers stream right here.")
                        : Translation.tr('Tap Live above, say "Hey Agent", or ask below.')
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: Appearance.colors.colSubtext
                    wrapMode: Text.Wrap
                }

                Flow {
                    visible: !QuickAgent.liveVoiceActive
                    width: parent.width
                    spacing: 6

                    Repeater {
                        model: [
                            { label: Translation.tr("System health"), prompt: "Give me a concise system health check (CPU, RAM, disk space, and any failed systemd services)." },
                            { label: Translation.tr("Disk usage"), prompt: "Check my disk usage and highlight the largest folders or anything needing cleanup." },
                            { label: Translation.tr("Recent errors"), prompt: "Check recent system and user journal errors from today and summarize anything important." }
                        ]
                        delegate: RippleButton {
                            id: quickChip
                            required property var modelData
                            implicitHeight: 30
                            implicitWidth: chipText.implicitWidth + 20
                            buttonRadius: 15
                            colBackground: Appearance.colors.colLayer2
                            colBackgroundHover: Appearance.colors.colLayer2Hover
                            onClicked: QuickAgent.sendPrompt(quickChip.modelData.prompt)

                            contentItem: StyledText {
                                id: chipText
                                anchors.centerIn: parent
                                text: quickChip.modelData.label
                                font.pixelSize: Appearance.font.pixelSize.small
                                color: Appearance.colors.colOnLayer1
                            }
                        }
                    }
                }
            }

            // Scrollable Message Stream (Strict width-bounded Column -> zero horizontal clipping!)
            Flickable {
                id: messagesFlickable
                visible: QuickAgent.messages.length > 0
                anchors.fill: parent
                contentWidth: width
                contentHeight: messagesColumn.implicitHeight + 12
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                ScrollBar.vertical: ScrollBar {
                    id: vScroll
                    policy: ScrollBar.AsNeeded
                }

                Column {
                    id: messagesColumn
                    width: messagesFlickable.width - (vScroll.visible ? 8 : 0)
                    spacing: 12

                    Repeater {
                        model: QuickAgent.messages

                        delegate: Item {
                            id: msgDelegate
                            required property int index
                            required property var modelData
                            readonly property bool isUser: modelData.role === "user"
                            readonly property bool isFromVoice: Boolean(modelData.fromVoice)
                            readonly property string imagePath: String(modelData.imagePath || "")
                            readonly property string rawText: String(modelData.text || "")
                            readonly property var mdBlocks: (!isUser && rawText.length > 0)
                                ? StringUtils.splitMarkdownBlocks(rawText)
                                : []

                            width: messagesColumn.width
                            implicitHeight: isUser ? userTurnColumn.implicitHeight : assistantTurnCard.implicitHeight

                            // --- USER BUBBLE ---
                            Column {
                                id: userTurnColumn
                                visible: msgDelegate.isUser
                                width: parent.width
                                spacing: 4

                                HoverHandler {
                                    id: userRowHover
                                }

                                // Optional screenshot attachment preview
                                Rectangle {
                                    visible: msgDelegate.imagePath.length > 0
                                    anchors.right: parent.right
                                    width: Math.min(parent.width * 0.78, 196)
                                    height: 110
                                    radius: 12
                                    color: Appearance.colors.colLayer2
                                    clip: true

                                    Image {
                                        anchors.fill: parent
                                        source: msgDelegate.imagePath.length > 0 ? ("file://" + msgDelegate.imagePath) : ""
                                        fillMode: Image.PreserveAspectCrop
                                        sourceSize: Qt.size(480, 320)
                                        cache: false
                                        asynchronous: true
                                    }
                                }

                                Row {
                                    anchors.right: parent.right
                                    spacing: 4
                                    layoutDirection: Qt.LeftToRight

                                    RippleButton {
                                        anchors.verticalCenter: userBubbleRect.verticalCenter
                                        implicitWidth: 24
                                        implicitHeight: 24
                                        buttonRadius: 12
                                        opacity: (userRowHover.hovered || msgDelegate.isFromVoice) ? 0.9 : 0.0
                                        colBackground: "transparent"
                                        colBackgroundHover: Appearance.colors.colLayer2Hover
                                        onClicked: {
                                            root.correctingHeardText = msgDelegate.rawText;
                                            correctionInput.text = root.correctingHeardText;
                                            root.correctionBarOpen = true;
                                            correctionInput.forceActiveFocus();
                                        }
                                        contentItem: MaterialSymbol {
                                            anchors.centerIn: parent
                                            text: "edit"
                                            iconSize: 13
                                            color: Appearance.colors.colSubtext
                                        }
                                        StyledToolTip {
                                            text: Translation.tr("Edit or teach voice correction")
                                        }
                                    }

                                    Rectangle {
                                        id: userBubbleRect
                                        readonly property real maxBubbleW: Math.max(120, msgDelegate.width - 36)
                                        width: Math.min(maxBubbleW, Math.max(44, userMeasureText.implicitWidth + 26))
                                        height: userBubbleText.implicitHeight + 18
                                        topLeftRadius: 16
                                        topRightRadius: 16
                                        bottomLeftRadius: 16
                                        bottomRightRadius: 5
                                        color: Appearance.colors.colPrimaryContainer

                                        Text {
                                            id: userMeasureText
                                            visible: false
                                            text: msgDelegate.rawText
                                            font.family: Appearance.font.family.reading
                                            font.pixelSize: Appearance.font.pixelSize.small
                                        }

                                        StyledText {
                                            id: userBubbleText
                                            anchors.left: parent.left
                                            anchors.right: parent.right
                                            anchors.verticalCenter: parent.verticalCenter
                                            anchors.leftMargin: 13
                                            anchors.rightMargin: 13
                                            text: msgDelegate.rawText
                                            font.family: Appearance.font.family.reading
                                            font.pixelSize: Appearance.font.pixelSize.small
                                            color: Appearance.colors.colOnPrimaryContainer
                                            wrapMode: Text.Wrap
                                        }
                                    }
                                }

                                Row {
                                    visible: msgDelegate.isFromVoice
                                    anchors.right: parent.right
                                    spacing: 4

                                    MaterialSymbol {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: msgDelegate.modelData.liveVoice ? "record_voice_over" : "mic"
                                        iconSize: 13
                                        color: Appearance.colors.colSubtext
                                    }

                                    StyledText {
                                        text: msgDelegate.modelData.liveVoice
                                            ? Translation.tr("Live voice")
                                            : Translation.tr("Voice")
                                        font.pixelSize: Appearance.font.pixelSize.small
                                        color: Appearance.colors.colSubtext
                                    }
                                }
                            }

                            // --- ASSISTANT CARD (Full Markdown + Syntax Code Blocks) ---
                            Rectangle {
                                id: assistantTurnCard
                                visible: !msgDelegate.isUser
                                width: parent.width
                                implicitHeight: assistantInnerCol.implicitHeight + 22
                                radius: 16
                                color: msgDelegate.modelData.error
                                    ? ColorUtils.transparentize(Appearance.colors.colErrorContainer, 0.28)
                                    : Appearance.colors.colLayer2
                                border.width: msgDelegate.modelData.error ? 1 : 0
                                border.color: Appearance.colors.colError

                                Column {
                                    id: assistantInnerCol
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    anchors.margins: 11
                                    spacing: 8

                                    // Assistant Header Row
                                    RowLayout {
                                        width: assistantInnerCol.width
                                        spacing: 6

                                        MaterialSymbol {
                                            text: msgDelegate.modelData.error ? "error" : "auto_awesome"
                                            fill: 1
                                            iconSize: 14
                                            color: msgDelegate.modelData.error
                                                ? Appearance.colors.colError
                                                : Appearance.colors.colPrimary
                                        }

                                        StyledText {
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                            text: {
                                                const base = root.compactModelLabel(msgDelegate.modelData.modelLabel || "Assistant");
                                                const tier = String(msgDelegate.modelData.autoTierLabel || "");
                                                const dur = (!msgDelegate.modelData.streaming && Number(msgDelegate.modelData.duration || 0) > 0)
                                                    ? ` · ${Number(msgDelegate.modelData.duration).toFixed(1)}s`
                                                    : "";
                                                return tier.length > 0 ? `${base} (${tier})${dur}` : `${base}${dur}`;
                                            }
                                            font.pixelSize: Appearance.font.pixelSize.small
                                            font.weight: Font.DemiBold
                                            color: msgDelegate.modelData.error
                                                ? Appearance.colors.colError
                                                : Appearance.colors.colSubtext
                                            elide: Text.ElideRight
                                        }

                                        RippleButton {
                                            visible: !msgDelegate.modelData.streaming && msgDelegate.rawText.length > 0
                                            implicitWidth: 24
                                            implicitHeight: 24
                                            buttonRadius: 12
                                            colBackground: "transparent"
                                            colBackgroundHover: Appearance.colors.colLayer1Hover
                                            onClicked: QuickAgent.speaking ? QuickAgent.stopSpeaking() : QuickAgent.speakText(msgDelegate.rawText)
                                            contentItem: MaterialSymbol {
                                                anchors.centerIn: parent
                                                text: QuickAgent.speaking ? "stop" : "volume_up"
                                                iconSize: 14
                                                color: QuickAgent.speaking ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
                                            }
                                            StyledToolTip {
                                                text: QuickAgent.speaking ? Translation.tr("Stop speaking") : Translation.tr("Read aloud")
                                            }
                                        }

                                        RippleButton {
                                            visible: !msgDelegate.modelData.streaming && msgDelegate.rawText.length > 0
                                            implicitWidth: 24
                                            implicitHeight: 24
                                            buttonRadius: 12
                                            colBackground: "transparent"
                                            colBackgroundHover: Appearance.colors.colLayer1Hover
                                            onClicked: {
                                                QuickAgent.copyText(msgDelegate.rawText);
                                                root.copiedMessageIndex = msgDelegate.index;
                                                copiedResetTimer.restart();
                                            }
                                            contentItem: MaterialSymbol {
                                                anchors.centerIn: parent
                                                text: root.copiedMessageIndex === msgDelegate.index ? "check" : "content_copy"
                                                iconSize: 14
                                                color: root.copiedMessageIndex === msgDelegate.index
                                                    ? Appearance.colors.colPrimary
                                                    : Appearance.colors.colSubtext
                                            }
                                            StyledToolTip {
                                                text: Translation.tr("Copy response")
                                            }
                                        }
                                    }

                                    // Fallback model switch notice (if any)
                                    Rectangle {
                                        visible: (msgDelegate.modelData.switchedNotice || "").length > 0
                                        width: assistantInnerCol.width
                                        implicitHeight: switchNoticeText.implicitHeight + 10
                                        radius: 8
                                        color: ColorUtils.transparentize(Appearance.colors.colSecondaryContainer, 0.45)

                                        StyledText {
                                            id: switchNoticeText
                                            anchors.left: parent.left
                                            anchors.right: parent.right
                                            anchors.top: parent.top
                                            anchors.margins: 5
                                            text: msgDelegate.modelData.switchedNotice || ""
                                            font.pixelSize: Appearance.font.pixelSize.small
                                            color: Appearance.colors.colOnSecondaryContainer
                                            wrapMode: Text.Wrap
                                        }
                                    }

                                    // Streaming placeholder before first token arrives
                                    StyledText {
                                        visible: msgDelegate.rawText.length === 0 && Boolean(msgDelegate.modelData.streaming)
                                        width: assistantInnerCol.width
                                        text: QuickAgent.statusText || Translation.tr("Thinking…")
                                        font.family: Appearance.font.family.reading
                                        font.pixelSize: Appearance.font.pixelSize.small
                                        color: Appearance.colors.colSubtext
                                        wrapMode: Text.Wrap
                                    }

                                    // Markdown + Fenced Code Block Segments
                                    Repeater {
                                        model: msgDelegate.mdBlocks

                                        delegate: Item {
                                            id: segItem
                                            required property int index
                                            required property var modelData
                                            readonly property string segType: String(modelData.type || "text")
                                            readonly property string segContent: String(modelData.content || "").replace(/^\n+|\n+$/g, "")
                                            readonly property string segLang: String(modelData.lang || "code")
                                            readonly property string codeKey: `${msgDelegate.index}_${index}`

                                            width: assistantInnerCol.width
                                            implicitHeight: segType === "code"
                                                ? codeCard.implicitHeight
                                                : (segType === "think" ? thinkCard.implicitHeight : mdTextEdit.implicitHeight)

                                            // 1. Rich Markdown Text Segment
                                            TextEdit {
                                                id: mdTextEdit
                                                visible: segItem.segType === "text"
                                                width: parent.width
                                                readOnly: true
                                                selectByMouse: true
                                                renderType: Text.NativeRendering
                                                wrapMode: TextEdit.Wrap
                                                textFormat: TextEdit.MarkdownText
                                                font.family: Appearance.font.family.reading
                                                font.hintingPreference: Font.PreferNoHinting
                                                font.pixelSize: Appearance.font.pixelSize.small
                                                color: msgDelegate.modelData.error
                                                    ? Appearance.colors.colOnErrorContainer
                                                    : Appearance.colors.colOnLayer1
                                                selectedTextColor: Appearance.colors.colOnPrimary
                                                selectionColor: Appearance.colors.colPrimary
                                                palette.link: Appearance.colors.colPrimary
                                                text: segItem.segType === "text" ? segItem.segContent : ""
                                                onLinkActivated: link => Qt.openUrlExternally(link)

                                                MouseArea {
                                                    anchors.fill: parent
                                                    acceptedButtons: Qt.NoButton
                                                    hoverEnabled: true
                                                    cursorShape: mdTextEdit.hoveredLink !== ""
                                                        ? Qt.PointingHandCursor
                                                        : Qt.ArrowCursor
                                                }
                                            }

                                            // 2. Fenced Code Block Card
                                            Rectangle {
                                                id: codeCard
                                                visible: segItem.segType === "code"
                                                width: parent.width
                                                implicitHeight: codeCol.implicitHeight
                                                radius: 10
                                                color: Appearance.colors.colLayer1
                                                border.width: 1
                                                border.color: ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.55)
                                                clip: true

                                                Column {
                                                    id: codeCol
                                                    width: parent.width
                                                    spacing: 0

                                                    Rectangle {
                                                        width: parent.width
                                                        height: 28
                                                        color: ColorUtils.transparentize(Appearance.colors.colSurfaceContainerHighest, 0.35)

                                                        RowLayout {
                                                            anchors.fill: parent
                                                            anchors.leftMargin: 10
                                                            anchors.rightMargin: 6
                                                            spacing: 6

                                                            StyledText {
                                                                Layout.fillWidth: true
                                                                text: segItem.segLang
                                                                font.family: Appearance.font.family.monospace
                                                                font.pixelSize: Appearance.font.pixelSize.small
                                                                font.weight: Font.DemiBold
                                                                color: Appearance.colors.colSubtext
                                                            }

                                                            RippleButton {
                                                                implicitWidth: 22
                                                                implicitHeight: 22
                                                                buttonRadius: 11
                                                                colBackground: "transparent"
                                                                colBackgroundHover: Appearance.colors.colLayer2Hover
                                                                onClicked: {
                                                                    QuickAgent.copyText(segItem.segContent);
                                                                    root.copiedCodeKey = segItem.codeKey;
                                                                    copiedResetTimer.restart();
                                                                }
                                                                contentItem: MaterialSymbol {
                                                                    anchors.centerIn: parent
                                                                    text: root.copiedCodeKey === segItem.codeKey ? "check" : "content_copy"
                                                                    iconSize: 13
                                                                    color: root.copiedCodeKey === segItem.codeKey
                                                                        ? Appearance.colors.colPrimary
                                                                        : Appearance.colors.colSubtext
                                                                }
                                                            }
                                                        }
                                                    }

                                                    TextEdit {
                                                        width: parent.width - 18
                                                        x: 9
                                                        topPadding: 7
                                                        bottomPadding: 8
                                                        readOnly: true
                                                        selectByMouse: true
                                                        wrapMode: TextEdit.WrapAnywhere
                                                        textFormat: TextEdit.PlainText
                                                        font.family: Appearance.font.family.monospace
                                                        font.pixelSize: Appearance.font.pixelSize.small
                                                        color: Appearance.colors.colOnLayer1
                                                        selectedTextColor: Appearance.colors.colOnPrimary
                                                        selectionColor: Appearance.colors.colPrimary
                                                        text: segItem.segType === "code" ? segItem.segContent : ""
                                                    }
                                                }
                                            }

                                            // 3. Collapsible Reasoning / Think Block
                                            Rectangle {
                                                id: thinkCard
                                                property bool expanded: false
                                                visible: segItem.segType === "think"
                                                width: parent.width
                                                implicitHeight: thinkInner.implicitHeight + 12
                                                radius: 10
                                                color: Appearance.colors.colLayer1

                                                Column {
                                                    id: thinkInner
                                                    anchors.left: parent.left
                                                    anchors.right: parent.right
                                                    anchors.top: parent.top
                                                    anchors.margins: 6
                                                    spacing: 4

                                                    RippleButton {
                                                        width: parent.width
                                                        implicitHeight: 22
                                                        buttonRadius: 8
                                                        colBackground: "transparent"
                                                        colBackgroundHover: Appearance.colors.colLayer2Hover
                                                        onClicked: thinkCard.expanded = !thinkCard.expanded

                                                        contentItem: RowLayout {
                                                            anchors.fill: parent
                                                            anchors.leftMargin: 4
                                                            anchors.rightMargin: 4
                                                            spacing: 5

                                                            MaterialSymbol {
                                                                text: "psychology"
                                                                iconSize: 14
                                                                color: Appearance.colors.colSubtext
                                                            }

                                                            StyledText {
                                                                Layout.fillWidth: true
                                                                text: Translation.tr("Reasoning")
                                                                font.pixelSize: Appearance.font.pixelSize.small
                                                                color: Appearance.colors.colSubtext
                                                            }

                                                            MaterialSymbol {
                                                                text: thinkCard.expanded ? "expand_less" : "expand_more"
                                                                iconSize: 14
                                                                color: Appearance.colors.colSubtext
                                                            }
                                                        }
                                                    }

                                                    StyledText {
                                                        visible: thinkCard.expanded
                                                        width: parent.width - 8
                                                        x: 4
                                                        text: segItem.segContent
                                                        font.family: Appearance.font.family.reading
                                                        font.pixelSize: Appearance.font.pixelSize.small
                                                        color: Appearance.colors.colSubtext
                                                        wrapMode: Text.Wrap
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // === 5. COMPACT STATUS TOAST ===
        Rectangle {
            visible: QuickAgent.voiceStatusNotice.length > 0
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            implicitHeight: statusToastRow.implicitHeight + 12
            radius: 12
            color: Appearance.colors.colSecondaryContainer

            RowLayout {
                id: statusToastRow
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 10
                spacing: 6

                MaterialSymbol {
                    text: "info"
                    iconSize: 15
                    color: Appearance.colors.colOnSecondaryContainer
                }

                StyledText {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: QuickAgent.voiceStatusNotice
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: Appearance.colors.colOnSecondaryContainer
                    elide: Text.ElideRight
                }
            }
        }

        // === 6. INLINE VOICE CORRECTION BAR ===
        Rectangle {
            visible: root.correctionBarOpen
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            implicitHeight: correctionCol.implicitHeight + 14
            radius: 14
            color: Appearance.colors.colSecondaryContainer

            ColumnLayout {
                id: correctionCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 7
                spacing: 6

                RowLayout {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    spacing: 6

                    MaterialSymbol {
                        text: "school"
                        iconSize: 15
                        color: Appearance.colors.colOnSecondaryContainer
                    }

                    StyledText {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: Translation.tr("Teach voice correction:")
                        font.pixelSize: Appearance.font.pixelSize.small
                        font.weight: Font.Medium
                        color: Appearance.colors.colOnSecondaryContainer
                        elide: Text.ElideRight
                    }

                    RippleButton {
                        implicitWidth: 22
                        implicitHeight: 22
                        buttonRadius: 11
                        colBackground: "transparent"
                        colBackgroundHover: Appearance.colors.colLayer1Hover
                        onClicked: root.correctionBarOpen = false
                        contentItem: MaterialSymbol {
                            anchors.centerIn: parent
                            text: "close"
                            iconSize: 14
                            color: Appearance.colors.colOnSecondaryContainer
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    spacing: 6

                    TextField {
                        id: correctionInput
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        font.family: Appearance.font.family.main
                        font.pixelSize: Appearance.font.pixelSize.small
                        color: Appearance.colors.colOnLayer1
                        placeholderText: Translation.tr("What you meant…")
                        WritingField { editor: correctionInput }
                        onAccepted: {
                            const fixed = correctionInput.text.trim();
                            if (fixed.length > 0) {
                                root.correctionBarOpen = false;
                                QuickAgent.correctAndResend(root.correctingHeardText, fixed);
                            }
                        }
                    }

                    RippleButton {
                        implicitHeight: 30
                        implicitWidth: teachBtnText.implicitWidth + 16
                        buttonRadius: 15
                        colBackground: Appearance.colors.colPrimary
                        colBackgroundHover: Appearance.colors.colPrimaryHover
                        onClicked: {
                            const fixed = correctionInput.text.trim();
                            if (fixed.length > 0) {
                                root.correctionBarOpen = false;
                                QuickAgent.correctAndResend(root.correctingHeardText, fixed);
                            }
                        }
                        contentItem: StyledText {
                            id: teachBtnText
                            anchors.centerIn: parent
                            text: Translation.tr("Run")
                            font.pixelSize: Appearance.font.pixelSize.small
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colOnPrimary
                        }
                    }
                }
            }
        }

        // === 7. CLEAN UNIFIED BOTTOM COMPOSER ===
        Rectangle {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            implicitHeight: composerOuterCol.implicitHeight + 10
            radius: 20
            color: Appearance.colors.colLayer2
            border.width: promptInput.activeFocus ? 1.5 : 1
            border.color: promptInput.activeFocus
                ? Appearance.colors.colPrimary
                : ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.45)

            ColumnLayout {
                id: composerOuterCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.leftMargin: 8
                anchors.rightMargin: 6
                anchors.topMargin: 5
                spacing: 5

                // Attached screenshot preview bar
                Rectangle {
                    visible: QuickAgent.attachedImagePath.length > 0
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    implicitHeight: 36
                    radius: 10
                    color: Appearance.colors.colLayer1

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 6
                        anchors.rightMargin: 6
                        spacing: 7

                        Rectangle {
                            width: 40
                            height: 26
                            radius: 5
                            color: Appearance.colors.colLayer2
                            clip: true

                            Image {
                                anchors.fill: parent
                                source: QuickAgent.attachedImagePath.length > 0 ? ("file://" + QuickAgent.attachedImagePath) : ""
                                fillMode: Image.PreserveAspectCrop
                                sourceSize: Qt.size(480, 320)
                                cache: false
                                asynchronous: true
                            }
                        }

                        StyledText {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: Translation.tr("Screen snapshot attached")
                            font.pixelSize: Appearance.font.pixelSize.small
                            color: Appearance.colors.colOnLayer1
                            elide: Text.ElideRight
                        }

                        RippleButton {
                            implicitWidth: 22
                            implicitHeight: 22
                            buttonRadius: 11
                            colBackground: "transparent"
                            colBackgroundHover: Appearance.colors.colLayer2Hover
                            onClicked: QuickAgent.clearScreenAttachment()
                            contentItem: MaterialSymbol {
                                anchors.centerIn: parent
                                text: "close"
                                iconSize: 14
                                color: Appearance.colors.colSubtext
                            }
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    spacing: 4

                    // Screen snapshot button (clean ghost icon on left)
                    RippleButton {
                        objectName: "composerCaptureScreenButton"
                        Layout.alignment: Qt.AlignBottom
                        Layout.bottomMargin: 2
                        implicitWidth: 30
                        implicitHeight: 30
                        buttonRadius: 15
                        enabled: !QuickAgent.capturingScreen && !QuickAgent.running
                        colBackground: QuickAgent.attachedImagePath.length > 0
                            ? Appearance.colors.colSecondaryContainer
                            : "transparent"
                        colBackgroundHover: Appearance.colors.colLayer1Hover
                        onClicked: QuickAgent.captureScreenAttachment()

                        contentItem: MaterialSymbol {
                            anchors.centerIn: parent
                            text: "screenshot_monitor"
                            fill: QuickAgent.attachedImagePath.length > 0 ? 1 : 0
                            iconSize: 17
                            color: QuickAgent.attachedImagePath.length > 0
                                ? Appearance.colors.colOnSecondaryContainer
                                : Appearance.colors.colSubtext
                        }
                        StyledToolTip {
                            text: Translation.tr("Attach current screen for Gemini Vision")
                        }
                    }

                    Flickable {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        implicitHeight: Math.min(104, Math.max(34, promptInput.implicitHeight))
                        contentWidth: width
                        contentHeight: promptInput.implicitHeight
                        clip: true

                        TextArea {
                            id: promptInput
                            width: parent.width
                            background: null
                            wrapMode: TextEdit.Wrap
                            font.family: Appearance.font.family.main
                            font.pixelSize: Appearance.font.pixelSize.small
                            color: Appearance.colors.colOnLayer1
                            placeholderTextColor: Appearance.colors.colSubtext
                            placeholderText: QuickAgent.attachedImagePath.length > 0
                                ? Translation.tr("Ask about your screen…")
                                : (QuickAgent.liveVoiceActive
                                    ? Translation.tr("Message Live Voice…")
                                    : Translation.tr("Ask anything…"))
                            topPadding: 6
                            bottomPadding: 6
                            leftPadding: 4
                            rightPadding: 4
                            enabled: !QuickAgent.running
                            WritingField { editor: promptInput }

                            onActiveFocusChanged: {
                                if (!activeFocus && QuickAgent.liveVoiceActive)
                                    QuickAgent.liveInputRequested = false;
                            }

                            TapHandler {
                                onPressedChanged: {
                                    if (pressed) {
                                        if (QuickAgent.liveVoiceActive)
                                            QuickAgent.liveInputRequested = true;
                                        Qt.callLater(() => promptInput.forceActiveFocus());
                                    }
                                }
                            }

                            Keys.onReturnPressed: event => {
                                if (event.modifiers & Qt.ShiftModifier) {
                                    event.accepted = false;
                                } else {
                                    event.accepted = true;
                                    const txt = promptInput.text.trim();
                                    if ((txt.length > 0 || QuickAgent.attachedImagePath.length > 0) && !QuickAgent.running) {
                                        promptInput.text = "";
                                        QuickAgent.sendPrompt(txt, false, QuickAgent.liveVoiceActive);
                                    }
                                }
                            }
                            Keys.onEnterPressed: event => {
                                if (event.modifiers & Qt.ShiftModifier) {
                                    event.accepted = false;
                                } else {
                                    event.accepted = true;
                                    const txt = promptInput.text.trim();
                                    if ((txt.length > 0 || QuickAgent.attachedImagePath.length > 0) && !QuickAgent.running) {
                                        promptInput.text = "";
                                        QuickAgent.sendPrompt(txt, false, QuickAgent.liveVoiceActive);
                                    }
                                }
                            }
                        }
                    }

                    // Dictate single turn button
                    RippleButton {
                        Layout.alignment: Qt.AlignBottom
                        Layout.bottomMargin: 2
                        implicitWidth: 30
                        implicitHeight: 30
                        buttonRadius: 15
                        colBackground: (QuickAgent.voiceListening && !QuickAgent.liveVoiceActive)
                            ? Appearance.colors.colTertiary
                            : "transparent"
                        colBackgroundHover: (QuickAgent.voiceListening && !QuickAgent.liveVoiceActive)
                            ? Appearance.colors.colTertiary
                            : Appearance.colors.colLayer1Hover
                        onClicked: QuickAgent.triggerVoiceCommand()

                        contentItem: MaterialSymbol {
                            anchors.centerIn: parent
                            text: (QuickAgent.voiceListening && !QuickAgent.liveVoiceActive) ? "graphic_eq" : "mic"
                            fill: (QuickAgent.voiceListening && !QuickAgent.liveVoiceActive) ? 1 : 0
                            iconSize: 18
                            color: (QuickAgent.voiceListening && !QuickAgent.liveVoiceActive)
                                ? Appearance.colors.colOnTertiary
                                : Appearance.colors.colSubtext
                        }
                        StyledToolTip {
                            text: QuickAgent.voiceListening
                                ? Translation.tr("Finish & send voice command")
                                : Translation.tr("Dictate voice command (Super+Ctrl+A)")
                        }
                    }

                    // Primary Send / Stop button
                    RippleButton {
                        id: sendStopBtn
                        readonly property bool canSubmit: QuickAgent.running || promptInput.text.trim().length > 0 || QuickAgent.attachedImagePath.length > 0
                        Layout.alignment: Qt.AlignBottom
                        Layout.bottomMargin: 1
                        implicitWidth: 32
                        implicitHeight: 32
                        buttonRadius: 16
                        enabled: canSubmit
                        colBackground: QuickAgent.running
                            ? Appearance.colors.colError
                            : (canSubmit ? Appearance.colors.colPrimary : Appearance.colors.colLayer1)
                        colBackgroundHover: QuickAgent.running
                            ? Appearance.colors.colError
                            : Appearance.colors.colPrimaryHover
                        onClicked: {
                            if (QuickAgent.running) {
                                QuickAgent.stop();
                            } else {
                                const txt = promptInput.text.trim();
                                if (txt.length > 0 || QuickAgent.attachedImagePath.length > 0) {
                                    promptInput.text = "";
                                    QuickAgent.sendPrompt(txt, false, QuickAgent.liveVoiceActive);
                                }
                            }
                        }

                        contentItem: MaterialSymbol {
                            anchors.centerIn: parent
                            text: QuickAgent.running ? "stop" : "arrow_upward"
                            fill: 1
                            iconSize: 18
                            color: QuickAgent.running
                                ? Appearance.colors.colOnError
                                : (sendStopBtn.canSubmit ? Appearance.colors.colOnPrimary : Appearance.colors.colSubtext)
                        }
                    }
                }
            }
        }
    }
}

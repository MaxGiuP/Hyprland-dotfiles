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

    property bool modelPickerOpen: false
    property int copiedMessageIndex: -1
    property string correctingHeardText: ""
    property bool correctionBarOpen: false
    property bool liveStageCompact: false
    property real orbPulsePhase: 0.0

    function focusActiveItem() {
        promptInput.forceActiveFocus();
    }

    Timer {
        id: copiedResetTimer
        interval: 1400
        onTriggered: root.copiedMessageIndex = -1
    }

    Timer {
        id: scrollBottomTimer
        interval: 30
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
        running: QuickAgent.liveVoiceActive && !Appearance.reduceMotion && (QuickAgent.speaking || QuickAgent.running || QuickAgent.voiceListening || QuickAgent.voiceTranscribing)
        onTriggered: {
            root.orbPulsePhase = (root.orbPulsePhase + 0.24) % (Math.PI * 2);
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
        switch (QuickAgent.livePhase) {
        case "connecting":
            return Translation.tr("Connecting to Gemini 4 Live…");
        case "speaking":
            return Translation.tr("Speaking · Speak or tap orb to interrupt");
        case "transcribing":
            return Translation.tr("Transcribing your speech…");
        case "thinking":
            return QuickAgent.statusText || Translation.tr("Thinking…");
        case "muted":
            return Translation.tr("Mic muted · Tap orb or mic to resume");
        case "listening":
            return Translation.tr("Listening… Speak naturally");
        default:
            return Translation.tr("Gemini 4 Live ready");
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 12
        spacing: 10

        // === HEADER ===
        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            Rectangle {
                width: 34
                height: 34
                radius: 17
                color: QuickAgent.liveVoiceActive
                    ? Appearance.colors.colTertiary
                    : (QuickAgent.voiceListening
                        ? Appearance.colors.colTertiary
                        : (QuickAgent.running
                            ? Appearance.colors.colPrimary
                            : Appearance.colors.colPrimaryContainer))

                MaterialSymbol {
                    anchors.centerIn: parent
                    text: QuickAgent.liveVoiceActive
                        ? "record_voice_over"
                        : ((QuickAgent.voiceListening || QuickAgent.voiceTranscribing) ? "graphic_eq" : "auto_awesome")
                    fill: 1
                    iconSize: 19
                    color: (QuickAgent.liveVoiceActive || QuickAgent.voiceListening)
                        ? Appearance.colors.colOnTertiary
                        : (QuickAgent.running
                            ? Appearance.colors.colOnPrimary
                            : Appearance.colors.colOnPrimaryContainer)
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0

                RowLayout {
                    spacing: 6

                    StyledText {
                        text: QuickAgent.liveVoiceActive
                            ? Translation.tr("Live Voice")
                            : Translation.tr("Voice Agent")
                        font.pixelSize: Appearance.font.pixelSize.normal
                        font.weight: Font.DemiBold
                        color: Appearance.colors.colOnLayer0
                    }

                    Rectangle {
                        visible: QuickAgent.liveVoiceActive
                        implicitHeight: 18
                        implicitWidth: liveTimerLabel.implicitWidth + 12
                        radius: 9
                        color: Appearance.colors.colTertiaryContainer

                        StyledText {
                            id: liveTimerLabel
                            anchors.centerIn: parent
                            text: QuickAgent.liveCallDurationText
                            font.family: Appearance.font.family.monospace
                            font.pixelSize: Appearance.font.pixelSize.smallest ?? 10
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colOnTertiaryContainer
                        }
                    }
                }

                StyledText {
                    text: QuickAgent.liveVoiceActive
                        ? root.livePhaseTitle
                        : (QuickAgent.voiceListening
                            ? Translation.tr("Listening…")
                            : (QuickAgent.voiceTranscribing
                                ? Translation.tr("Transcribing…")
                                : (QuickAgent.running
                                    ? (QuickAgent.statusText || Translation.tr("Working…"))
                                    : (QuickAgent.learnedVoiceSamples > 0 || QuickAgent.learnedCorrections > 0 || QuickAgent.learnedAliases > 0
                                        ? Translation.tr("Adaptive · %1 samples · %2 learned").arg(QuickAgent.learnedVoiceSamples).arg(QuickAgent.learnedCorrections + QuickAgent.learnedAliases)
                                        : Translation.tr('Say "Hey Agent" or start Live Voice')))))
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: (QuickAgent.liveVoiceActive || QuickAgent.running || QuickAgent.voiceListening || QuickAgent.voiceTranscribing)
                        ? Appearance.colors.colPrimary
                        : Appearance.colors.colSubtext
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }
            }

            // Live Voice Call toggle pill
            RippleButton {
                objectName: "liveVoiceHeaderToggle"
                implicitHeight: 28
                implicitWidth: liveHeaderPillRow.implicitWidth + 14
                buttonRadius: 14
                colBackground: QuickAgent.liveVoiceActive
                    ? Appearance.colors.colErrorContainer
                    : Appearance.colors.colTertiaryContainer
                colBackgroundHover: QuickAgent.liveVoiceActive
                    ? Appearance.colors.colErrorContainer
                    : Appearance.colors.colTertiaryContainer
                onClicked: QuickAgent.toggleLiveVoice()

                contentItem: RowLayout {
                    id: liveHeaderPillRow
                    anchors.centerIn: parent
                    spacing: 4

                    MaterialSymbol {
                        text: QuickAgent.liveVoiceActive ? "call_end" : "graphic_eq"
                        fill: 1
                        iconSize: 15
                        color: QuickAgent.liveVoiceActive
                            ? Appearance.colors.colOnErrorContainer
                            : Appearance.colors.colOnTertiaryContainer
                    }

                    StyledText {
                        text: QuickAgent.liveVoiceActive
                            ? Translation.tr("End")
                            : Translation.tr("Live")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        font.weight: Font.DemiBold
                        color: QuickAgent.liveVoiceActive
                            ? Appearance.colors.colOnErrorContainer
                            : Appearance.colors.colOnTertiaryContainer
                    }
                }
                StyledToolTip {
                    text: QuickAgent.liveVoiceActive
                        ? Translation.tr("End Live Voice conversation (Super+Ctrl+Alt+A)")
                        : Translation.tr("Start hands-free Live Voice conversation (Super+Ctrl+Alt+A)")
                }
            }

            // Model selector pill
            RippleButton {
                implicitHeight: 28
                implicitWidth: modelPillRow.implicitWidth + 14
                buttonRadius: 14
                colBackground: root.modelPickerOpen
                    ? Appearance.colors.colSecondaryContainer
                    : Appearance.colors.colLayer1
                colBackgroundHover: Appearance.colors.colLayer1Hover
                onClicked: {
                    root.modelPickerOpen = !root.modelPickerOpen;
                    if (root.modelPickerOpen && QuickAgent.availableModels.length <= 1) {
                        QuickAgent.refreshModels();
                    }
                }

                contentItem: RowLayout {
                    id: modelPillRow
                    anchors.centerIn: parent
                    spacing: 3

                    StyledText {
                        text: QuickAgent.selectedModel === "auto"
                            ? (QuickAgent.running || QuickAgent.messages.length > 0
                                ? `Auto · ${QuickAgent.activeModelLabel}`
                                : "Auto")
                            : QuickAgent.modelLabelFor(QuickAgent.selectedModel)
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        font.weight: Font.Medium
                        color: root.modelPickerOpen
                            ? Appearance.colors.colOnSecondaryContainer
                            : Appearance.colors.colOnLayer1
                        elide: Text.ElideRight
                        Layout.maximumWidth: 96
                    }

                    MaterialSymbol {
                        text: root.modelPickerOpen ? "expand_less" : "expand_more"
                        iconSize: 15
                        color: root.modelPickerOpen
                            ? Appearance.colors.colOnSecondaryContainer
                            : Appearance.colors.colSubtext
                    }
                }
            }

            // Wake word toggle
            RippleButton {
                implicitWidth: 28
                implicitHeight: 28
                buttonRadius: 14
                colBackground: QuickAgent.wakeWordEnabled
                    ? Appearance.colors.colPrimaryContainer
                    : Appearance.colors.colLayer1
                colBackgroundHover: QuickAgent.wakeWordEnabled
                    ? Appearance.colors.colPrimaryContainer
                    : Appearance.colors.colLayer1Hover
                onClicked: QuickAgent.toggleWakeWord()
                contentItem: MaterialSymbol {
                    anchors.centerIn: parent
                    text: QuickAgent.wakeWordEnabled ? "hearing" : "hearing_disabled"
                    iconSize: 16
                    color: QuickAgent.wakeWordEnabled
                        ? Appearance.colors.colOnPrimaryContainer
                        : Appearance.colors.colSubtext
                }
                StyledToolTip {
                    text: QuickAgent.wakeWordEnabled
                        ? Translation.tr('Hands-free "Hey Agent" wake word: On')
                        : Translation.tr('Hands-free "Hey Agent" wake word: Off')
                }
            }

            // Voice reply / Stop speaking
            RippleButton {
                implicitWidth: 28
                implicitHeight: 28
                buttonRadius: 14
                colBackground: QuickAgent.speaking
                    ? Appearance.colors.colErrorContainer
                    : Appearance.colors.colLayer1
                colBackgroundHover: QuickAgent.speaking
                    ? Appearance.colors.colErrorContainer
                    : Appearance.colors.colLayer1Hover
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
                            ? Translation.tr("Spoken voice replies: On")
                            : Translation.tr("Spoken voice replies: Muted"))
                }
            }

            // New chat
            RippleButton {
                visible: QuickAgent.messages.length > 0
                implicitWidth: 28
                implicitHeight: 28
                buttonRadius: 14
                colBackground: Appearance.colors.colLayer1
                colBackgroundHover: Appearance.colors.colLayer1Hover
                onClicked: {
                    QuickAgent.newChat();
                    promptInput.forceActiveFocus();
                }
                contentItem: MaterialSymbol {
                    anchors.centerIn: parent
                    text: "add"
                    iconSize: 17
                    color: Appearance.colors.colOnLayer1
                }
                StyledToolTip {
                    text: Translation.tr("New conversation")
                }
            }

            // Open in terminal
            RippleButton {
                implicitWidth: 28
                implicitHeight: 28
                buttonRadius: 14
                colBackground: Appearance.colors.colLayer1
                colBackgroundHover: Appearance.colors.colLayer1Hover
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

        // === INLINE MODEL PICKER ===
        Rectangle {
            visible: root.modelPickerOpen
            Layout.fillWidth: true
            implicitHeight: Math.min(200, modelPickerList.contentHeight + 12)
            radius: Appearance.rounding.normal
            color: Appearance.colors.colLayer1
            border.width: 1
            border.color: ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.4)
            clip: true

            ListView {
                id: modelPickerList
                anchors.fill: parent
                anchors.margins: 6
                spacing: 2
                clip: true
                model: QuickAgent.availableModels

                delegate: RippleButton {
                    required property var modelData
                    width: modelPickerList.width
                    implicitHeight: 30
                    buttonRadius: Appearance.rounding.small
                    readonly property bool isSelected: QuickAgent.selectedModel === modelData.id
                    colBackground: isSelected ? Appearance.colors.colSecondaryContainer : "transparent"
                    colBackgroundHover: Appearance.colors.colLayer2Hover
                    onClicked: {
                        QuickAgent.selectModel(modelData.id);
                        root.modelPickerOpen = false;
                        promptInput.forceActiveFocus();
                    }

                    contentItem: RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        spacing: 6

                        MaterialSymbol {
                            text: modelData.provider === "auto"
                                ? "auto_awesome"
                                : (modelData.provider === "gemini-api"
                                    ? "bolt"
                                    : (modelData.provider === "ollama" ? "memory" : "smart_toy"))
                            iconSize: 15
                            color: isSelected
                                ? Appearance.colors.colOnSecondaryContainer
                                : Appearance.colors.colSubtext
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: modelData.label || modelData.id
                            font.pixelSize: Appearance.font.pixelSize.small
                            font.weight: isSelected ? Font.DemiBold : Font.Normal
                            color: isSelected
                                ? Appearance.colors.colOnSecondaryContainer
                                : Appearance.colors.colOnLayer1
                            elide: Text.ElideRight
                        }

                        MaterialSymbol {
                            visible: isSelected
                            text: "check"
                            iconSize: 16
                            color: Appearance.colors.colPrimary
                        }
                    }
                }
            }
        }

        // === LIVE VOICE CONVERSATION STAGE (CHATGPT / ANTIGRAVITY STYLE) ===
        Rectangle {
            id: liveStageCard
            objectName: "liveVoiceStage"
            visible: QuickAgent.liveVoiceActive
            Layout.fillWidth: true
            implicitHeight: liveStageLayout.implicitHeight + 20
            radius: Appearance.rounding.normal
            color: Appearance.colors.colLayer2
            border.width: 1
            border.color: QuickAgent.speaking
                ? ColorUtils.transparentize(Appearance.colors.colPrimary, 0.35)
                : (QuickAgent.voiceListening
                    ? ColorUtils.transparentize(Appearance.colors.colTertiary, 0.35)
                    : ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.45))

            ColumnLayout {
                id: liveStageLayout
                anchors.fill: parent
                anchors.margins: 10
                spacing: 8

                // Top status strip inside stage
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    Rectangle {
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
                            onRunningChanged: if (!running) parent.opacity = 1.0
                        }
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: root.livePhaseTitle
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        font.weight: Font.DemiBold
                        color: Appearance.colors.colOnLayer1
                        elide: Text.ElideRight
                    }

                    Rectangle {
                        visible: QuickAgent.liveEngine === "gemini-4-live"
                        implicitHeight: 18
                        implicitWidth: liveEngineBadge.implicitWidth + 10
                        radius: 9
                        color: Appearance.colors.colPrimaryContainer

                        StyledText {
                            id: liveEngineBadge
                            anchors.centerIn: parent
                            text: "Gemini 4 Live"
                            font.pixelSize: Appearance.font.pixelSize.smallest ?? 10
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colOnPrimaryContainer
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
                            iconSize: 15
                            color: Appearance.colors.colSubtext
                        }
                        StyledToolTip {
                            text: root.liveStageCompact
                                ? Translation.tr("Expand Live Voice orb")
                                : Translation.tr("Compact Live Voice bar")
                        }
                    }
                }

                // Interactive Animated Voice Orb (collapsible when reading long code/transcripts)
                Item {
                    visible: !root.liveStageCompact
                    Layout.fillWidth: true
                    implicitHeight: 112

                    readonly property real dynamicEnergy: {
                        if (QuickAgent.speaking)
                            return 0.42 + 0.38 * Math.abs(Math.sin(root.orbPulsePhase));
                        if (QuickAgent.voiceListening)
                            return Math.min(1.0, QuickAgent.voiceLevel * 1.15);
                        if (QuickAgent.running || QuickAgent.voiceTranscribing)
                            return 0.25 + 0.22 * Math.abs(Math.sin(root.orbPulsePhase * 0.7));
                        return 0.06;
                    }

                    // Outer soft aura
                    Rectangle {
                        anchors.centerIn: parent
                        width: Math.round(76 + parent.dynamicEnergy * 34)
                        height: width
                        radius: width / 2
                        color: QuickAgent.speaking
                            ? ColorUtils.transparentize(Appearance.colors.colPrimary, 0.80)
                            : ColorUtils.transparentize(Appearance.colors.colTertiary, 0.80)
                        visible: !QuickAgent.liveMicMuted

                        Behavior on width {
                            enabled: !Appearance.reduceMotion
                            NumberAnimation { duration: 80; easing.type: Easing.OutQuad }
                        }
                    }

                    // Middle halo ring
                    Rectangle {
                        anchors.centerIn: parent
                        width: Math.round(76 + parent.dynamicEnergy * 18)
                        height: width
                        radius: width / 2
                        color: QuickAgent.speaking
                            ? ColorUtils.transparentize(Appearance.colors.colPrimary, 0.62)
                            : ColorUtils.transparentize(Appearance.colors.colTertiary, 0.62)
                        visible: !QuickAgent.liveMicMuted

                        Behavior on width {
                            enabled: !Appearance.reduceMotion
                            NumberAnimation { duration: 65; easing.type: Easing.OutQuad }
                        }
                    }

                    // Core clickable orb
                    RippleButton {
                        id: liveOrbButton
                        objectName: "liveVoiceOrb"
                        anchors.centerIn: parent
                        implicitWidth: 74
                        implicitHeight: 74
                        buttonRadius: 37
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

                            // 5-bar live waveform visualizer during listening or speaking
                            Row {
                                visible: !QuickAgent.liveMicMuted && (QuickAgent.voiceListening || QuickAgent.speaking)
                                anchors.centerIn: parent
                                spacing: 4

                                Repeater {
                                    model: [0.55, 0.85, 1.0, 0.80, 0.50]
                                    delegate: Rectangle {
                                        required property int index
                                        required property var modelData
                                        width: 4
                                        radius: 2
                                        readonly property real waveOffset: Math.abs(Math.sin(root.orbPulsePhase + index * 0.85))
                                        readonly property real barLevel: QuickAgent.speaking
                                            ? (0.28 + 0.72 * waveOffset * Number(modelData))
                                            : Math.max(0.18, Math.min(1.0, (QuickAgent.voiceLevel * 1.35 + 0.12 * waveOffset) * Number(modelData)))
                                        height: Math.round(8 + 24 * barLevel)
                                        anchors.verticalCenter: parent.verticalCenter
                                        color: QuickAgent.speaking
                                            ? Appearance.colors.colOnPrimary
                                            : Appearance.colors.colOnTertiary

                                        Behavior on height {
                                            enabled: !Appearance.reduceMotion
                                            NumberAnimation { duration: 60; easing.type: Easing.OutQuad }
                                        }
                                    }
                                }
                            }

                            MaterialSymbol {
                                visible: QuickAgent.liveMicMuted || (!QuickAgent.voiceListening && !QuickAgent.speaking)
                                anchors.centerIn: parent
                                text: QuickAgent.liveMicMuted
                                    ? "mic_off"
                                    : "auto_awesome"
                                fill: 1
                                iconSize: 28
                                color: QuickAgent.liveMicMuted
                                    ? Appearance.colors.colSubtext
                                    : Appearance.colors.colOnSecondaryContainer
                            }
                        }

                        StyledToolTip {
                            text: (QuickAgent.speaking || QuickAgent.running)
                                ? Translation.tr("Tap to interrupt & speak now")
                                : (QuickAgent.liveMicMuted
                                    ? Translation.tr("Tap to unmute microphone")
                                    : Translation.tr("Tap to finish turn & send immediately"))
                        }
                    }
                }

                // === LIVE TRANSCRIBED TEXT & SPOKEN CAPTION CARD ===
                Rectangle {
                    objectName: "liveTranscriptBox"
                    Layout.fillWidth: true
                    implicitHeight: liveTranscriptCol.implicitHeight + 16
                    radius: Appearance.rounding.small
                    color: Appearance.colors.colLayer1
                    border.width: 1
                    border.color: ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.5)

                    ColumnLayout {
                        id: liveTranscriptCol
                        anchors.fill: parent
                        anchors.margins: 8
                        spacing: 5

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 5

                            MaterialSymbol {
                                text: "mic"
                                fill: QuickAgent.voiceListening ? 1 : 0
                                iconSize: 14
                                color: QuickAgent.voiceListening
                                    ? Appearance.colors.colTertiary
                                    : Appearance.colors.colPrimary
                            }

                            StyledText {
                                text: QuickAgent.voicePartialText.length > 0
                                    ? Translation.tr("LIVE TRANSCRIPT")
                                    : Translation.tr("TRANSCRIBED SPEECH")
                                font.pixelSize: Appearance.font.pixelSize.smallest ?? 10
                                font.weight: Font.Bold
                                color: QuickAgent.voicePartialText.length > 0
                                    ? Appearance.colors.colTertiary
                                    : Appearance.colors.colSubtext
                            }

                            Item { Layout.fillWidth: true }

                            RippleButton {
                                visible: QuickAgent.lastTranscribedText.length > 0 && QuickAgent.voicePartialText.length === 0
                                implicitWidth: 20
                                implicitHeight: 20
                                buttonRadius: 10
                                colBackground: "transparent"
                                colBackgroundHover: Appearance.colors.colLayer2Hover
                                onClicked: {
                                    root.correctingHeardText = QuickAgent.lastTranscribedText;
                                    correctionInput.text = root.correctingHeardText;
                                    root.correctionBarOpen = true;
                                    correctionInput.forceActiveFocus();
                                }
                                contentItem: MaterialSymbol {
                                    anchors.centerIn: parent
                                    text: "edit"
                                    iconSize: 12
                                    color: Appearance.colors.colSubtext
                                }
                                StyledToolTip {
                                    text: Translation.tr("Correct & teach voice recognition")
                                }
                            }
                        }

                        StyledText {
                            objectName: "liveUserTranscriptText"
                            Layout.fillWidth: true
                            text: QuickAgent.voicePartialText.length > 0
                                ? `${QuickAgent.voicePartialText}▍`
                                : (QuickAgent.lastTranscribedText.length > 0
                                    ? `“${QuickAgent.lastTranscribedText}”`
                                    : Translation.tr("Start speaking — your live transcribed words appear here and in the chat below."))
                            font.pixelSize: Appearance.font.pixelSize.small
                            font.weight: (QuickAgent.voicePartialText.length > 0 || QuickAgent.lastTranscribedText.length > 0)
                                ? Font.Medium
                                : Font.Normal
                            color: (QuickAgent.voicePartialText.length > 0 || QuickAgent.lastTranscribedText.length > 0)
                                ? Appearance.colors.colOnLayer1
                                : Appearance.colors.colSubtext
                            wrapMode: Text.Wrap
                            maximumLineCount: 3
                            elide: Text.ElideRight
                        }

                        // Live assistant spoken/streaming caption preview
                        Rectangle {
                            visible: (QuickAgent.speaking || QuickAgent.running) && QuickAgent.liveAssistantPreview.length > 0
                            Layout.fillWidth: true
                            height: 1
                            color: ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.6)
                        }

                        RowLayout {
                            visible: (QuickAgent.speaking || QuickAgent.running) && QuickAgent.liveAssistantPreview.length > 0
                            Layout.fillWidth: true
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
                                text: QuickAgent.liveAssistantPreview
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                color: Appearance.colors.colSubtext
                                wrapMode: Text.Wrap
                                maximumLineCount: 2
                                elide: Text.ElideRight
                            }
                        }
                    }
                }

                // === LIVE CALL CONTROLS ===
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    RippleButton {
                        objectName: "liveMuteButton"
                        Layout.fillWidth: true
                        implicitHeight: 32
                        buttonRadius: 16
                        colBackground: QuickAgent.liveMicMuted
                            ? Appearance.colors.colSecondaryContainer
                            : Appearance.colors.colLayer1
                        colBackgroundHover: Appearance.colors.colLayer1Hover
                        onClicked: QuickAgent.toggleLiveMute()

                        contentItem: RowLayout {
                            anchors.centerIn: parent
                            spacing: 5

                            MaterialSymbol {
                                text: QuickAgent.liveMicMuted ? "mic_off" : "mic"
                                fill: 1
                                iconSize: 16
                                color: QuickAgent.liveMicMuted
                                    ? Appearance.colors.colOnSecondaryContainer
                                    : Appearance.colors.colOnLayer1
                            }

                            StyledText {
                                text: QuickAgent.liveMicMuted
                                    ? Translation.tr("Unmute")
                                    : Translation.tr("Mute")
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                font.weight: Font.Medium
                                color: QuickAgent.liveMicMuted
                                    ? Appearance.colors.colOnSecondaryContainer
                                    : Appearance.colors.colOnLayer1
                            }
                        }
                    }

                    RippleButton {
                        visible: QuickAgent.speaking || QuickAgent.running || (QuickAgent.voiceListening && QuickAgent.voicePartialText.length > 0)
                        Layout.fillWidth: true
                        implicitHeight: 32
                        buttonRadius: 16
                        colBackground: Appearance.colors.colPrimaryContainer
                        colBackgroundHover: Appearance.colors.colPrimaryContainer
                        onClicked: {
                            if (QuickAgent.speaking || QuickAgent.running) {
                                QuickAgent.interruptLiveVoice();
                            } else {
                                QuickAgent.triggerVoiceCommand();
                            }
                        }

                        contentItem: RowLayout {
                            anchors.centerIn: parent
                            spacing: 5

                            MaterialSymbol {
                                text: (QuickAgent.speaking || QuickAgent.running) ? "pan_tool" : "check"
                                fill: 1
                                iconSize: 15
                                color: Appearance.colors.colOnPrimaryContainer
                            }

                            StyledText {
                                text: (QuickAgent.speaking || QuickAgent.running)
                                    ? Translation.tr("Interrupt")
                                    : Translation.tr("Send turn")
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                font.weight: Font.Medium
                                color: Appearance.colors.colOnPrimaryContainer
                            }
                        }
                    }

                    RippleButton {
                        objectName: "liveEndCallButton"
                        Layout.fillWidth: true
                        implicitHeight: 32
                        buttonRadius: 16
                        colBackground: Appearance.colors.colErrorContainer
                        colBackgroundHover: Appearance.colors.colErrorContainer
                        onClicked: QuickAgent.stopLiveVoice()

                        contentItem: RowLayout {
                            anchors.centerIn: parent
                            spacing: 5

                            MaterialSymbol {
                                text: "call_end"
                                fill: 1
                                iconSize: 16
                                color: Appearance.colors.colOnErrorContainer
                            }

                            StyledText {
                                text: Translation.tr("End live")
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                font.weight: Font.DemiBold
                                color: Appearance.colors.colOnErrorContainer
                            }
                        }
                    }
                }
            }
        }

        // === FULL-HEIGHT BODY (EMPTY STATE OR CONVERSATION TRANSCRIPT STREAM) ===
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            // Empty state centered cleanly when no messages and Live Voice isn't occupying the stage
            ColumnLayout {
                visible: QuickAgent.messages.length === 0 && !QuickAgent.liveVoiceActive
                anchors.centerIn: parent
                width: Math.min(parent.width, 360)
                spacing: 12

                Rectangle {
                    Layout.alignment: Qt.AlignHCenter
                    width: 56
                    height: 56
                    radius: 28
                    color: Appearance.colors.colPrimaryContainer

                    MaterialSymbol {
                        anchors.centerIn: parent
                        text: QuickAgent.voiceListening ? "graphic_eq" : "auto_awesome"
                        fill: 1
                        iconSize: 28
                        color: Appearance.colors.colOnPrimaryContainer
                    }
                }

                StyledText {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    text: Translation.tr("What do you need me to do?")
                    font.pixelSize: Appearance.font.pixelSize.larger
                    font.weight: Font.DemiBold
                    color: Appearance.colors.colOnLayer0
                    wrapMode: Text.Wrap
                }

                StyledText {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    text: Translation.tr('Start a hands-free Live Voice conversation, say "Hey Agent", press Super+Ctrl+A, or type below.')
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: Appearance.colors.colSubtext
                    wrapMode: Text.Wrap
                }

                // Prominent Start Live Voice hero CTA
                RippleButton {
                    objectName: "startLiveVoiceHeroButton"
                    Layout.alignment: Qt.AlignHCenter
                    implicitHeight: 38
                    implicitWidth: heroLiveRow.implicitWidth + 28
                    buttonRadius: 19
                    colBackground: Appearance.colors.colTertiaryContainer
                    colBackgroundHover: Appearance.colors.colTertiaryContainer
                    onClicked: QuickAgent.startLiveVoice()

                    contentItem: RowLayout {
                        id: heroLiveRow
                        anchors.centerIn: parent
                        spacing: 8

                        MaterialSymbol {
                            text: "record_voice_over"
                            fill: 1
                            iconSize: 19
                            color: Appearance.colors.colOnTertiaryContainer
                        }

                        StyledText {
                            text: Translation.tr("Start Live Voice Conversation")
                            font.pixelSize: Appearance.font.pixelSize.small
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colOnTertiaryContainer
                        }
                    }
                }

                Flow {
                    Layout.fillWidth: true
                    Layout.topMargin: 4
                    spacing: 8

                    Repeater {
                        model: [
                            { label: Translation.tr("System health check"), prompt: "Give me a concise system health check (CPU, RAM, disk space, and any failed systemd services)." },
                            { label: Translation.tr("Disk space summary"), prompt: "Check my disk usage and highlight the largest folders or anything needing cleanup." },
                            { label: Translation.tr("Recent system errors"), prompt: "Check recent system and user journal errors from today and summarize anything important." }
                        ]
                        delegate: RippleButton {
                            required property var modelData
                            implicitHeight: 30
                            implicitWidth: chipText.implicitWidth + 20
                            buttonRadius: 15
                            colBackground: Appearance.colors.colLayer1
                            colBackgroundHover: Appearance.colors.colLayer2Hover
                            onClicked: QuickAgent.sendPrompt(modelData.prompt)

                            contentItem: StyledText {
                                id: chipText
                                anchors.centerIn: parent
                                text: modelData.label
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                color: Appearance.colors.colOnLayer1
                            }
                        }
                    }
                }
            }

            // Placeholder inside transcript area when Live Voice just started on a blank chat
            ColumnLayout {
                visible: QuickAgent.messages.length === 0 && QuickAgent.liveVoiceActive
                anchors.centerIn: parent
                width: Math.min(parent.width, 320)
                spacing: 6

                MaterialSymbol {
                    Layout.alignment: Qt.AlignHCenter
                    text: "subtitles"
                    iconSize: 24
                    color: Appearance.colors.colSubtext
                }

                StyledText {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    text: Translation.tr("Full voice transcript & answers appear here as you talk.")
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colSubtext
                    wrapMode: Text.Wrap
                }
            }

            // Full-height scrollable conversation & voice transcript stream
            Flickable {
                id: messagesFlickable
                visible: QuickAgent.messages.length > 0
                anchors.fill: parent
                contentWidth: width
                contentHeight: messagesColumn.implicitHeight + 8
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                ScrollBar.vertical: ScrollBar {
                    policy: ScrollBar.AsNeeded
                }

                ColumnLayout {
                    id: messagesColumn
                    width: messagesFlickable.width
                    spacing: 10

                    Repeater {
                        model: QuickAgent.messages

                        delegate: Item {
                            id: msgDelegate
                            required property int index
                            required property var modelData
                            readonly property bool isUser: modelData.role === "user"
                            readonly property bool isFromVoice: Boolean(modelData.fromVoice)
                            Layout.fillWidth: true
                            implicitHeight: isUser ? userBubbleCol.implicitHeight : assistantCard.implicitHeight

                            ColumnLayout {
                                id: userBubbleCol
                                visible: msgDelegate.isUser
                                anchors.right: parent.right
                                spacing: 3

                                // Voice transcript badge on spoken user messages
                                RowLayout {
                                    visible: msgDelegate.isFromVoice
                                    Layout.alignment: Qt.AlignRight
                                    spacing: 4

                                    MaterialSymbol {
                                        text: modelData.liveVoice ? "record_voice_over" : "mic"
                                        iconSize: 12
                                        color: Appearance.colors.colSubtext
                                    }

                                    StyledText {
                                        text: modelData.liveVoice
                                            ? Translation.tr("Live voice transcript")
                                            : Translation.tr("Voice transcript")
                                        font.pixelSize: Appearance.font.pixelSize.smallest ?? 10
                                        color: Appearance.colors.colSubtext
                                    }
                                }

                                RowLayout {
                                    Layout.alignment: Qt.AlignRight
                                    spacing: 4

                                    RippleButton {
                                        implicitWidth: 24
                                        implicitHeight: 24
                                        buttonRadius: 12
                                        colBackground: "transparent"
                                        colBackgroundHover: Appearance.colors.colLayer1Hover
                                        onClicked: {
                                            root.correctingHeardText = msgDelegate.modelData.text || "";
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
                                            text: Translation.tr("Correct & teach voice recognition")
                                        }
                                    }

                                    Rectangle {
                                        width: Math.min(msgDelegate.width * 0.82, userText.implicitWidth + 24)
                                        implicitHeight: userText.implicitHeight + 16
                                        radius: Appearance.rounding.normal
                                        color: Appearance.colors.colPrimaryContainer

                                        StyledText {
                                            id: userText
                                            anchors.fill: parent
                                            anchors.margins: 10
                                            text: msgDelegate.modelData.text || ""
                                            font.pixelSize: Appearance.font.pixelSize.small
                                            color: Appearance.colors.colOnPrimaryContainer
                                            wrapMode: Text.Wrap
                                        }
                                    }
                                }
                            }

                            Rectangle {
                                id: assistantCard
                                visible: !msgDelegate.isUser
                                width: parent.width
                                implicitHeight: assistantLayout.implicitHeight + 20
                                radius: Appearance.rounding.normal
                                color: msgDelegate.modelData.error
                                    ? ColorUtils.transparentize(Appearance.colors.colErrorContainer, 0.25)
                                    : Appearance.colors.colLayer1
                                border.width: 1
                                border.color: msgDelegate.modelData.error
                                    ? Appearance.colors.colError
                                    : ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.45)

                                ColumnLayout {
                                    id: assistantLayout
                                    anchors.fill: parent
                                    anchors.margins: 10
                                    spacing: 6

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 6

                                        StyledText {
                                            text: msgDelegate.modelData.modelLabel || "Voice Agent"
                                            font.pixelSize: Appearance.font.pixelSize.smaller
                                            font.weight: Font.DemiBold
                                            color: msgDelegate.modelData.error
                                                ? Appearance.colors.colError
                                                : Appearance.colors.colPrimary
                                        }

                                        Rectangle {
                                            visible: (msgDelegate.modelData.autoTierLabel || "").length > 0
                                            implicitHeight: 17
                                            implicitWidth: tierTagText.implicitWidth + 10
                                            radius: 8.5
                                            color: Appearance.colors.colSecondaryContainer

                                            StyledText {
                                                id: tierTagText
                                                anchors.centerIn: parent
                                                text: `Auto · ${msgDelegate.modelData.autoTierLabel || ""}`
                                                font.pixelSize: Appearance.font.pixelSize.smallest ?? 10
                                                font.weight: Font.Medium
                                                color: Appearance.colors.colOnSecondaryContainer
                                            }
                                        }

                                        StyledText {
                                            visible: (msgDelegate.modelData.duration || 0) > 0 && !msgDelegate.modelData.streaming
                                            text: `${Number(msgDelegate.modelData.duration).toFixed(1)}s`
                                            font.pixelSize: Appearance.font.pixelSize.smaller
                                            color: Appearance.colors.colSubtext
                                        }

                                        Item { Layout.fillWidth: true }

                                        RippleButton {
                                            visible: !msgDelegate.modelData.streaming && (msgDelegate.modelData.text || "").length > 0
                                            implicitWidth: 24
                                            implicitHeight: 24
                                            buttonRadius: 12
                                            colBackground: "transparent"
                                            colBackgroundHover: Appearance.colors.colLayer2Hover
                                            onClicked: QuickAgent.speaking ? QuickAgent.stopSpeaking() : QuickAgent.speakText(msgDelegate.modelData.text)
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
                                            visible: !msgDelegate.modelData.streaming && (msgDelegate.modelData.text || "").length > 0
                                            implicitWidth: 24
                                            implicitHeight: 24
                                            buttonRadius: 12
                                            colBackground: "transparent"
                                            colBackgroundHover: Appearance.colors.colLayer2Hover
                                            onClicked: {
                                                QuickAgent.copyText(msgDelegate.modelData.text);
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
                                        }
                                    }

                                    Rectangle {
                                        visible: (msgDelegate.modelData.switchedNotice || "").length > 0
                                        Layout.fillWidth: true
                                        implicitHeight: switchNoticeText.implicitHeight + 8
                                        radius: Appearance.rounding.small
                                        color: ColorUtils.transparentize(Appearance.colors.colSecondaryContainer, 0.35)

                                        StyledText {
                                            id: switchNoticeText
                                            anchors.fill: parent
                                            anchors.leftMargin: 8
                                            anchors.rightMargin: 8
                                            anchors.topMargin: 4
                                            anchors.bottomMargin: 4
                                            text: msgDelegate.modelData.switchedNotice || ""
                                            font.pixelSize: Appearance.font.pixelSize.smaller
                                            color: Appearance.colors.colOnSecondaryContainer
                                            wrapMode: Text.Wrap
                                        }
                                    }

                                    TextEdit {
                                        Layout.fillWidth: true
                                        readOnly: true
                                        selectByMouse: true
                                        wrapMode: TextEdit.Wrap
                                        textFormat: TextEdit.PlainText
                                        font.family: Appearance.font.family.main
                                        font.pixelSize: Appearance.font.pixelSize.small
                                        color: msgDelegate.modelData.error
                                            ? Appearance.colors.colOnErrorContainer
                                            : Appearance.colors.colOnLayer1
                                        selectedTextColor: Appearance.colors.colOnPrimary
                                        selectionColor: Appearance.colors.colPrimary
                                        text: (msgDelegate.modelData.text || "").length > 0
                                            ? msgDelegate.modelData.text
                                            : (msgDelegate.modelData.streaming ? (QuickAgent.statusText || Translation.tr("Thinking…")) : "")
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // === ONE-SHOT VOICE LISTENING / TRANSCRIBED FEEDBACK BANNER ===
        Rectangle {
            visible: !QuickAgent.liveVoiceActive && (QuickAgent.voiceListening || QuickAgent.voiceTranscribing || QuickAgent.voiceStatusNotice.length > 0)
            Layout.fillWidth: true
            implicitHeight: Math.max(38, voiceBannerRow.implicitHeight + 14)
            radius: Appearance.rounding.normal
            color: QuickAgent.voiceListening
                ? Appearance.colors.colPrimaryContainer
                : Appearance.colors.colSecondaryContainer

            RowLayout {
                id: voiceBannerRow
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 8
                anchors.topMargin: 6
                anchors.bottomMargin: 6
                spacing: 8

                MaterialSymbol {
                    text: QuickAgent.voiceTranscribing ? "subtitles" : "graphic_eq"
                    fill: 1
                    iconSize: 18
                    color: QuickAgent.voiceListening
                        ? Appearance.colors.colOnPrimaryContainer
                        : Appearance.colors.colOnSecondaryContainer

                    SequentialAnimation on opacity {
                        running: QuickAgent.voiceListening || QuickAgent.voiceTranscribing
                        loops: Animation.Infinite
                        NumberAnimation { to: 0.4; duration: 480; easing.type: Easing.InOutSine }
                        NumberAnimation { to: 1.0; duration: 480; easing.type: Easing.InOutSine }
                        onRunningChanged: if (!running) parent.opacity = 1.0
                    }
                }

                Rectangle {
                    visible: QuickAgent.voiceListening
                    width: 44
                    height: 8
                    radius: 4
                    color: ColorUtils.transparentize(Appearance.colors.colOnPrimaryContainer, 0.78)
                    clip: true

                    Rectangle {
                        anchors.left: parent.left
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        width: Math.max(6, Math.round(parent.width * Math.min(1.0, QuickAgent.voiceLevel)))
                        radius: 4
                        color: Appearance.colors.colPrimary

                        Behavior on width {
                            enabled: !Appearance.reduceMotion
                            NumberAnimation { duration: 75; easing.type: Easing.OutQuad }
                        }
                    }
                }

                StyledText {
                    Layout.fillWidth: true
                    text: QuickAgent.voiceTranscribing
                        ? (QuickAgent.voicePartialText.length > 0
                            ? `${Translation.tr("Transcribing:")} “${QuickAgent.voicePartialText}”`
                            : Translation.tr("Transcribing speech…"))
                        : (QuickAgent.voiceListening
                            ? (QuickAgent.voicePartialText.length > 0
                                ? `${QuickAgent.voicePartialText}▍`
                                : Translation.tr('Listening… Speak or say "live mode", "new chat", "stop"'))
                            : QuickAgent.voiceStatusNotice)
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: QuickAgent.voiceListening
                        ? Appearance.colors.colOnPrimaryContainer
                        : Appearance.colors.colOnSecondaryContainer
                    elide: Text.ElideRight
                    wrapMode: Text.Wrap
                    maximumLineCount: 3
                }

                RippleButton {
                    visible: QuickAgent.voiceListening
                    implicitWidth: 26
                    implicitHeight: 26
                    buttonRadius: 13
                    colBackground: Appearance.colors.colPrimary
                    colBackgroundHover: Appearance.colors.colPrimaryHover
                    onClicked: QuickAgent.triggerVoiceCommand()
                    contentItem: MaterialSymbol {
                        anchors.centerIn: parent
                        text: "check"
                        iconSize: 16
                        color: Appearance.colors.colOnPrimary
                    }
                    StyledToolTip { text: Translation.tr("Send now") }
                }

                RippleButton {
                    visible: QuickAgent.voiceListening
                    implicitWidth: 26
                    implicitHeight: 26
                    buttonRadius: 13
                    colBackground: ColorUtils.transparentize(Appearance.colors.colOnPrimaryContainer, 0.85)
                    colBackgroundHover: ColorUtils.transparentize(Appearance.colors.colOnPrimaryContainer, 0.72)
                    onClicked: QuickAgent.cancelVoiceCommand()
                    contentItem: MaterialSymbol {
                        anchors.centerIn: parent
                        text: "close"
                        iconSize: 15
                        color: Appearance.colors.colOnPrimaryContainer
                    }
                    StyledToolTip { text: Translation.tr("Cancel listening") }
                }
            }
        }

        // === INLINE CORRECTION & TEACH BAR ===
        Rectangle {
            visible: root.correctionBarOpen
            Layout.fillWidth: true
            implicitHeight: correctionCol.implicitHeight + 14
            radius: Appearance.rounding.normal
            color: Appearance.colors.colSecondaryContainer

            ColumnLayout {
                id: correctionCol
                anchors.fill: parent
                anchors.margins: 7
                spacing: 6

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    MaterialSymbol {
                        text: "school"
                        iconSize: 16
                        color: Appearance.colors.colOnSecondaryContainer
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: Translation.tr("Correct & teach what you meant:")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        font.weight: Font.Medium
                        color: Appearance.colors.colOnSecondaryContainer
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
                    spacing: 6

                    TextField {
                        id: correctionInput
                        Layout.fillWidth: true
                        font.family: Appearance.font.family.main
                        font.pixelSize: Appearance.font.pixelSize.small
                        color: Appearance.colors.colOnLayer1
                        placeholderText: Translation.tr("Type what you actually meant…")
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
                        implicitWidth: teachBtnText.implicitWidth + 18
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
                            text: Translation.tr("Teach & Run")
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            font.weight: Font.Medium
                            color: Appearance.colors.colOnPrimary
                        }
                    }
                }
            }
        }

        // === PINNED BOTTOM INPUT COMPOSER ===
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: Math.min(130, Math.max(46, promptInput.implicitHeight + 12))
            radius: Appearance.rounding.normal
            color: Appearance.colors.colLayer1
            border.width: promptInput.activeFocus ? 1.5 : 1
            border.color: promptInput.activeFocus
                ? Appearance.colors.colPrimary
                : ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.4)

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 6
                anchors.topMargin: 4
                anchors.bottomMargin: 4
                spacing: 6

                Flickable {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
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
                        placeholderText: QuickAgent.liveVoiceActive
                            ? Translation.tr("Type or paste anything during Live Voice…")
                            : (QuickAgent.messages.length === 0
                                ? Translation.tr("What do you need me to do?")
                                : Translation.tr("Ask a follow-up…"))
                        padding: 6
                        enabled: !QuickAgent.running

                        Keys.onReturnPressed: event => {
                            if (event.modifiers & Qt.ShiftModifier) {
                                event.accepted = false;
                            } else {
                                event.accepted = true;
                                const txt = promptInput.text.trim();
                                if (txt.length > 0 && !QuickAgent.running) {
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
                                if (txt.length > 0 && !QuickAgent.running) {
                                    promptInput.text = "";
                                    QuickAgent.sendPrompt(txt, false, QuickAgent.liveVoiceActive);
                                }
                            }
                        }
                    }
                }

                // Single-shot Mic button
                RippleButton {
                    Layout.alignment: Qt.AlignBottom
                    Layout.bottomMargin: 2
                    implicitWidth: 32
                    implicitHeight: 32
                    buttonRadius: 16
                    colBackground: QuickAgent.voiceListening && !QuickAgent.liveVoiceActive
                        ? Appearance.colors.colTertiary
                        : Appearance.colors.colLayer2
                    colBackgroundHover: QuickAgent.voiceListening && !QuickAgent.liveVoiceActive
                        ? Appearance.colors.colTertiary
                        : Appearance.colors.colLayer2Hover
                    onClicked: QuickAgent.triggerVoiceCommand()

                    contentItem: MaterialSymbol {
                        anchors.centerIn: parent
                        text: (QuickAgent.voiceListening && !QuickAgent.liveVoiceActive) ? "graphic_eq" : "mic"
                        fill: 1
                        iconSize: 18
                        color: (QuickAgent.voiceListening && !QuickAgent.liveVoiceActive)
                            ? Appearance.colors.colOnTertiary
                            : Appearance.colors.colOnLayer1
                    }
                    StyledToolTip {
                        text: QuickAgent.voiceListening
                            ? Translation.tr("Finish & send voice command")
                            : Translation.tr("Speak a single voice command (Super+Ctrl+A)")
                    }
                }

                // Live Voice Conversation button (like ChatGPT Voice Mode / Antigravity Live)
                RippleButton {
                    objectName: "composerLiveVoiceButton"
                    Layout.alignment: Qt.AlignBottom
                    Layout.bottomMargin: 2
                    implicitWidth: 32
                    implicitHeight: 32
                    buttonRadius: 16
                    colBackground: QuickAgent.liveVoiceActive
                        ? Appearance.colors.colErrorContainer
                        : Appearance.colors.colTertiaryContainer
                    colBackgroundHover: QuickAgent.liveVoiceActive
                        ? Appearance.colors.colErrorContainer
                        : Appearance.colors.colTertiaryContainer
                    onClicked: QuickAgent.toggleLiveVoice()

                    contentItem: MaterialSymbol {
                        anchors.centerIn: parent
                        text: QuickAgent.liveVoiceActive ? "call_end" : "record_voice_over"
                        fill: 1
                        iconSize: 17
                        color: QuickAgent.liveVoiceActive
                            ? Appearance.colors.colOnErrorContainer
                            : Appearance.colors.colOnTertiaryContainer
                    }
                    StyledToolTip {
                        text: QuickAgent.liveVoiceActive
                            ? Translation.tr("End Live Voice conversation")
                            : Translation.tr("Start Live Voice conversation (Super+Ctrl+Alt+A)")
                    }
                }

                // Send / Stop button
                RippleButton {
                    Layout.alignment: Qt.AlignBottom
                    Layout.bottomMargin: 2
                    implicitWidth: 32
                    implicitHeight: 32
                    buttonRadius: 16
                    enabled: QuickAgent.running || promptInput.text.trim().length > 0
                    colBackground: QuickAgent.running
                        ? Appearance.colors.colError
                        : (enabled ? Appearance.colors.colPrimary : Appearance.colors.colLayer2)
                    colBackgroundHover: QuickAgent.running
                        ? Appearance.colors.colError
                        : Appearance.colors.colPrimaryHover
                    onClicked: {
                        if (QuickAgent.running) {
                            QuickAgent.stop();
                        } else {
                            const txt = promptInput.text.trim();
                            if (txt.length > 0) {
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
                            : (parent.enabled ? Appearance.colors.colOnPrimary : Appearance.colors.colSubtext)
                    }
                }
            }
        }
    }
}

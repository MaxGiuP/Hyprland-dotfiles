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

    Connections {
        target: QuickAgent
        function onMessagesChanged() {
            scrollBottomTimer.restart();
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
                color: QuickAgent.voiceListening
                    ? Appearance.colors.colTertiary
                    : (QuickAgent.running
                        ? Appearance.colors.colPrimary
                        : Appearance.colors.colPrimaryContainer)

                MaterialSymbol {
                    anchors.centerIn: parent
                    text: (QuickAgent.voiceListening || QuickAgent.voiceTranscribing) ? "graphic_eq" : "auto_awesome"
                    fill: 1
                    iconSize: 19
                    color: QuickAgent.voiceListening
                        ? Appearance.colors.colOnTertiary
                        : (QuickAgent.running
                            ? Appearance.colors.colOnPrimary
                            : Appearance.colors.colOnPrimaryContainer)
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0

                StyledText {
                    text: Translation.tr("Voice Agent")
                    font.pixelSize: Appearance.font.pixelSize.normal
                    font.weight: Font.DemiBold
                    color: Appearance.colors.colOnLayer0
                }

                StyledText {
                    text: QuickAgent.voiceListening
                        ? Translation.tr("Listening…")
                        : (QuickAgent.voiceTranscribing
                            ? Translation.tr("Transcribing…")
                            : (QuickAgent.running
                                ? (QuickAgent.statusText || Translation.tr("Working…"))
                                : (QuickAgent.learnedVoiceSamples > 0 || QuickAgent.learnedCorrections > 0 || QuickAgent.learnedAliases > 0
                                    ? Translation.tr("Adaptive · %1 samples · %2 learned").arg(QuickAgent.learnedVoiceSamples).arg(QuickAgent.learnedCorrections + QuickAgent.learnedAliases)
                                    : Translation.tr('Say "Hey Agent" · Auto-fallback'))))
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: (QuickAgent.running || QuickAgent.voiceListening || QuickAgent.voiceTranscribing)
                        ? Appearance.colors.colPrimary
                        : Appearance.colors.colSubtext
                    elide: Text.ElideRight
                    Layout.fillWidth: true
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
                        Layout.maximumWidth: 118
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
                                : (modelData.provider === "ollama" ? "memory" : "smart_toy")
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

        // === FULL-HEIGHT BODY (EMPTY STATE OR CONVERSATION) ===
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            // Empty state centered cleanly in full page
            ColumnLayout {
                visible: QuickAgent.messages.length === 0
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
                    text: Translation.tr('Say "Hey Agent", press Super+Ctrl+A, tap the mic, or type below. Context and running tasks survive shell restarts.')
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: Appearance.colors.colSubtext
                    wrapMode: Text.Wrap
                }

                Flow {
                    Layout.fillWidth: true
                    Layout.topMargin: 6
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

            // Full-height scrollable conversation stream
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
                            Layout.fillWidth: true
                            implicitHeight: isUser ? userBubble.implicitHeight : assistantCard.implicitHeight

                            RowLayout {
                                id: userBubble
                                visible: msgDelegate.isUser
                                anchors.right: parent.right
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
                                    width: Math.min(msgDelegate.width * 0.80, userText.implicitWidth + 24)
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

        // === VOICE LISTENING / FEEDBACK BANNER ===
        Rectangle {
            visible: QuickAgent.voiceListening || QuickAgent.voiceTranscribing || QuickAgent.voiceStatusNotice.length > 0
            Layout.fillWidth: true
            implicitHeight: Math.max(36, voiceBannerRow.implicitHeight + 12)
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
                    text: QuickAgent.voiceTranscribing ? "auto_awesome" : "graphic_eq"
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
                        ? Translation.tr("Transcribing…")
                        : (QuickAgent.voiceListening
                            ? (QuickAgent.voicePartialText.length > 0
                                ? QuickAgent.voicePartialText
                                : Translation.tr('Listening… Speak or say "close", "new chat", "stop"'))
                            : QuickAgent.voiceStatusNotice)
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: QuickAgent.voiceListening
                        ? Appearance.colors.colOnPrimaryContainer
                        : Appearance.colors.colOnSecondaryContainer
                    elide: Text.ElideRight
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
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
                        placeholderText: QuickAgent.messages.length === 0
                            ? Translation.tr("What do you need me to do?")
                            : Translation.tr("Ask a follow-up…")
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
                                    QuickAgent.sendPrompt(txt);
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
                                    QuickAgent.sendPrompt(txt);
                                }
                            }
                        }
                    }
                }

                // Mic button
                RippleButton {
                    Layout.alignment: Qt.AlignBottom
                    Layout.bottomMargin: 2
                    implicitWidth: 32
                    implicitHeight: 32
                    buttonRadius: 16
                    colBackground: QuickAgent.voiceListening
                        ? Appearance.colors.colTertiary
                        : Appearance.colors.colLayer2
                    colBackgroundHover: QuickAgent.voiceListening
                        ? Appearance.colors.colTertiary
                        : Appearance.colors.colLayer2Hover
                    onClicked: QuickAgent.triggerVoiceCommand()

                    contentItem: MaterialSymbol {
                        anchors.centerIn: parent
                        text: QuickAgent.voiceListening ? "graphic_eq" : "mic"
                        fill: 1
                        iconSize: 18
                        color: QuickAgent.voiceListening
                            ? Appearance.colors.colOnTertiary
                            : Appearance.colors.colOnLayer1
                    }
                    StyledToolTip {
                        text: QuickAgent.voiceListening
                            ? Translation.tr("Finish & send voice command")
                            : Translation.tr("Speak a command")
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
                                QuickAgent.sendPrompt(txt);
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

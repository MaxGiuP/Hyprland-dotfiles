import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import qs.services
import qs.modules.common
import qs.modules.common.widgets

Item {
    id: root
    readonly property bool usePasswordChars: PolkitService.flow?.responseVisible !== true
    readonly property bool canSubmit: PolkitService.interactionAvailable && inputField.length > 0

    function cancel() {
        inputField.clear();
        PolkitService.cancel();
    }

    function submit() {
        if (!canSubmit) return;
        PolkitService.submit(inputField.text);
        inputField.clear();
    }

    function focusInput() {
        if (PolkitService.interactionAvailable) inputField.forceActiveFocus();
        else root.forceActiveFocus();
    }

    Keys.onEscapePressed: event => {
        event.accepted = true;
        root.cancel();
    }
    Component.onCompleted: focusInput()
    Connections {
        target: PolkitService
        function onInteractionAvailableChanged() {
            inputField.clear();
            root.focusInput();
        }
    }

    Rectangle {
        id: bg
        anchors.fill: parent
        color: Appearance.colors.colScrim
        opacity: 0
        Component.onCompleted: {
            opacity = 1
        }
        Behavior on opacity {
            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
        }
    }

    WindowDialog {
        anchors.centerIn: parent
        backgroundWidth: Math.max(0, Math.min(450, root.width - 24))
        onDismiss: root.cancel()
        show: false
        Component.onCompleted: {
            show = true
        }

        MaterialSymbol {
            Layout.alignment: Qt.AlignHCenter
            iconSize: 26
            text: "security"
            color: Appearance.colors.colSecondary
        }

        WindowDialogTitle {
            id: titleText
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            text: Translation.tr("Authentication")
        }

        WindowDialogParagraph {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignLeft
            textFormat: Text.PlainText
            text: PolkitService.cleanMessage
        }

        WindowDialogParagraph {
            Layout.fillWidth: true
            textFormat: Text.PlainText
            text: PolkitService.flow?.actionId ?? ""
            visible: text.length > 0
            font.pixelSize: Appearance.font.pixelSize.smaller
        }

        MaterialTextField {
            id: inputField
            objectName: "polkitInput"
            inputMethodHints: Qt.ImhSensitiveData | Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase
                | (root.usePasswordChars ? Qt.ImhHiddenText : Qt.ImhNone)
            passwordMaskDelay: 0
            Layout.fillWidth: true
            focus: true
            enabled: PolkitService.interactionAvailable
            placeholderText: PolkitService.cleanPrompt
            echoMode: root.usePasswordChars ? TextInput.Password : TextInput.Normal
            onAccepted: root.submit()
        }

        WindowDialogParagraph {
            Layout.fillWidth: true
            visible: PolkitService.failureMessage.length > 0
            horizontalAlignment: Text.AlignLeft
            color: Appearance.colors.colError
            text: PolkitService.failureMessage
        }

        WindowDialogButtonRow {
            Layout.bottomMargin: 10
            Item {
                Layout.fillWidth: true
            }
            DialogButton {
                objectName: "polkitCancel"
                buttonText: Translation.tr("Cancel")
                onClicked: root.cancel()
            }
            DialogButton {
                enabled: root.canSubmit
                buttonText: Translation.tr("OK")
                onClicked: root.submit();
            }
        }
    }
}

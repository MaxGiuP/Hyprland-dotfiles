pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets
import qs.services

Rectangle {
    id: root
    property bool floating: false
    property bool available: true
    readonly property var choices: available && TypingAssistant.enabled ? TypingAssistant.suggestions : []
    readonly property int count: Math.min(3, choices.length)
    readonly property bool autofill: available && TypingAssistant.enabled && TypingAssistant.autofill
    readonly property bool canUndo: available && TypingAssistant.enabled && TypingAssistant.undoAvailable
    readonly property bool active: count > 0 || canUndo

    implicitHeight: Math.max(44, Appearance.font.pixelSize.normal + 26)
    radius: height / 2
    color: floating ? Appearance.colors.colLayer3Base : Appearance.colors.colLayer1
    border.width: floating ? 1 : 0
    border.color: Appearance.colors.colOutlineVariant

    component Chip: Button {
        id: chip
        property bool primary: false
        property string symbol: ""
        Layout.fillHeight: true
        Layout.minimumWidth: 0
        focusPolicy: Qt.NoFocus
        hoverEnabled: true
        padding: 0
        Accessible.name: text
        background: Rectangle {
            radius: height / 2
            color: chip.primary
                ? chip.down ? Appearance.colors.colPrimaryContainerActive
                    : chip.hovered ? Appearance.colors.colPrimaryContainerHover : Appearance.colors.colPrimaryContainer
                : chip.down ? Appearance.colors.colLayer4Active
                    : chip.hovered ? Appearance.colors.colLayer4Hover : "transparent"
            Behavior on color { ColorAnimation { duration: Appearance.reduceMotion ? 0 : 85 } }
        }
        contentItem: StyledText {
            text: chip.symbol || chip.text
            textFormat: Text.PlainText
            leftPadding: 5
            rightPadding: 5
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            font.family: chip.symbol ? Appearance.font.family.iconMaterial : Appearance.font.family.main
            font.pixelSize: chip.symbol ? 20 : Appearance.font.pixelSize.small
            font.weight: chip.primary ? Font.DemiBold : Font.Normal
            color: chip.primary ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colOnLayer3
        }
        HoverHandler { cursorShape: Qt.PointingHandCursor }
    }

    // Keep the row's height and the key locations fixed between words.
    MaterialSymbol {
        anchors.centerIn: parent
        visible: !root.active && !root.floating
        text: "spellcheck"
        iconSize: 20
        color: Appearance.colors.colSubtext
    }

    RowLayout {
        anchors.fill: parent
        anchors.margins: 4
        spacing: 3
        visible: root.active

        Chip {
            objectName: "undo"
            visible: root.canUndo
            Layout.preferredWidth: root.count ? height : 112
            Layout.fillWidth: root.count === 0
            text: Translation.tr("Undo")
            symbol: root.count ? "undo" : ""
            primary: root.count === 0
            onClicked: TypingAssistant.undo()
        }

        Repeater {
            model: 3
            delegate: Chip {
                required property int index
                // The best match occupies the middle slot when all three are present.
                readonly property int choice: root.count === 3 && index < 2 ? 1 - index : index
                objectName: "candidate" + choice
                visible: choice < root.count
                Layout.preferredWidth: 1
                Layout.fillWidth: true
                primary: choice === 0 && root.autofill
                text: root.choices[choice] ?? ""
                onClicked: TypingAssistant.choose(choice)
            }
        }

        Chip {
            objectName: "dismiss"
            Layout.preferredWidth: height
            symbol: "close"
            text: Translation.tr("Close")
            onClicked: TypingAssistant.dismiss()
        }
    }
}

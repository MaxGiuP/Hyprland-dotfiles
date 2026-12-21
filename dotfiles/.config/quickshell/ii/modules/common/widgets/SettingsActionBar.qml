import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets

Rectangle {
    id: root

    property bool pending: false
    property bool resetVisible: true
    property string applyText: Translation.tr("Apply changes")
    property string applyIcon: "check"
    property string cleanText: Translation.tr("Up to date")
    property string pendingText: Translation.tr("Changes not applied")

    signal applyRequested()
    signal resetRequested()

    Layout.fillWidth: true
    Layout.minimumWidth: 0
    implicitHeight: actionRow.implicitHeight + 20
    radius: Appearance.rounding.small
    color: root.pending ? Appearance.colors.colSecondaryContainer : Appearance.colors.colLayer1

    Behavior on color {
        animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
    }

    GridLayout {
        id: actionRow
        anchors.fill: parent
        anchors.margins: 10
        columns: root.width < status.implicitWidth + controls.implicitWidth + 34 ? 1 : 2
        columnSpacing: 10
        rowSpacing: 10

        RowLayout {
            id: status
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            spacing: 8
            MaterialSymbol {
                text: root.pending ? "pending" : "check_circle"
                iconSize: 20
                fill: 1
                color: root.pending ? Appearance.colors.colOnSecondaryContainer : Appearance.m3colors.m3onSurfaceVariant
            }
            StyledText {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                text: root.pending ? root.pendingText : root.cleanText
                color: root.pending ? Appearance.colors.colOnSecondaryContainer : Appearance.m3colors.m3onSurfaceVariant
                font.pixelSize: Appearance.font.pixelSize.small
                font.weight: root.pending ? Font.Medium : Font.Normal
                wrapMode: Text.Wrap
            }
        }
        RowLayout {
            id: controls
            Layout.alignment: Qt.AlignRight
            Layout.minimumWidth: 0
            Layout.maximumWidth: Math.max(0, root.width - 20)
            spacing: 6

            IconToolbarButton {
                visible: root.resetVisible
                Layout.preferredWidth: 36
                Layout.preferredHeight: 36
                text: "restart_alt"
                Accessible.name: Translation.tr("Reset to defaults")
                enabled: root.enabled
                onClicked: root.resetRequested()
                StyledToolTip { text: Translation.tr("Reset to defaults") }
            }
            RippleButton {
                Layout.minimumWidth: 0
                Layout.fillWidth: true
                Layout.preferredWidth: Math.max(140, implicitWidth)
                implicitHeight: Math.max(36, label.implicitHeight + 14)
                horizontalPadding: 12
                enabled: root.enabled && root.pending
                buttonText: root.applyText
                colBackground: root.pending ? Appearance.colors.colPrimary : Appearance.colors.colLayer2
                colBackgroundHover: Appearance.colors.colPrimaryHover
                colRipple: Appearance.colors.colPrimaryActive
                onClicked: root.applyRequested()
                contentItem: RowLayout {
                    spacing: 6
                    MaterialSymbol {
                        visible: !!root.applyIcon
                        text: root.applyIcon
                        iconSize: 18
                        color: label.color
                    }
                    StyledText {
                        id: label
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: root.applyText
                        font.weight: Font.Medium
                        color: root.pending ? Appearance.colors.colOnPrimary : Appearance.colors.colOnLayer2
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.Wrap
                    }
                }
            }
        }
    }
}

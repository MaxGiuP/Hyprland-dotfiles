import QtQuick
import QtQuick.Controls.Basic as Basic
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets

Basic.Button {
    id: root
    property string caption
    Layout.fillWidth: true
    Layout.minimumWidth: 0
    implicitWidth: 160
    implicitHeight: 58
    horizontalPadding: 12
    hoverEnabled: true
    Accessible.name: caption + " · " + text
    HoverHandler { cursorShape: Qt.PointingHandCursor }
    background: Rectangle {
        radius: 15
        color: root.down || root.hovered ? Appearance.colors.colLayer2Hover : Appearance.colors.colLayer2
        border.width: root.visualFocus ? 2 : 0
        border.color: Appearance.colors.colPrimary
    }
    contentItem: RowLayout {
        spacing: 2
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 0
            StyledText {
                text: root.caption
                font.pixelSize: 12
                Layout.fillWidth: true
                elide: Text.ElideRight
                color: Appearance.m3colors.m3onSurfaceVariant
            }
            StyledText {
                text: root.text
                font.pixelSize: 16
                font.weight: Font.DemiBold
                Layout.fillWidth: true
                elide: Text.ElideRight
                color: Appearance.m3colors.m3onSurface
            }
        }
        MaterialSymbol {
            text: "expand_more"
            iconSize: 19
            color: Appearance.colors.colPrimary
        }
    }
}

import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import qs.modules.common
import qs.modules.common.widgets

T.AbstractButton {
    id: root
    property string buttonText: ""
    property string iconName: ""
    property bool selected: false
    property bool horizontal: false
    property int badgeCount: 0
    property bool badgeHighlight: false
    signal stepRequested(int delta)
    implicitWidth: 68
    implicitHeight: horizontal ? 54 : 64
    hoverEnabled: true
    activeFocusOnTab: true
    Accessible.role: Accessible.PageTab
    Accessible.name: buttonText
    Accessible.selected: selected
    HoverHandler { cursorShape: Qt.PointingHandCursor }
    Keys.onUpPressed: stepRequested(-1)
    Keys.onDownPressed: stepRequested(1)
    Keys.onLeftPressed: stepRequested(-1)
    Keys.onRightPressed: stepRequested(1)
    Keys.onPressed: event => {
        if (event.key === Qt.Key_Home || event.key === Qt.Key_End) {
            stepRequested(event.key === Qt.Key_Home ? -99 : 99);
            event.accepted = true;
        }
    }
    background: Rectangle {
        radius: Appearance.rounding.normal
        color: !root.horizontal ? "transparent"
             : root.selected ? Appearance.colors.colSecondaryContainer
             : root.hovered || root.down ? Appearance.colors.colLayer2Hover : "transparent"
        border.width: root.horizontal && root.visualFocus ? 2 : 0
        border.color: Appearance.colors.colPrimary
        Behavior on color { ColorAnimation { duration: Appearance.reduceMotion ? 0 : 125 } }
    }
    contentItem: ColumnLayout {
        spacing: root.horizontal ? 1 : 3
        Item { Layout.fillHeight: true }
        Rectangle {
            Layout.alignment: Qt.AlignHCenter
            implicitWidth: Math.min(56, root.width)
            implicitHeight: root.horizontal ? 24 : 32
            radius: 16
            border.width: !root.horizontal && root.visualFocus ? 2 : 0
            border.color: Appearance.colors.colPrimary
            color: root.horizontal ? "transparent"
                 : root.selected ? Appearance.colors.colSecondaryContainer
                 : root.hovered || root.down ? Appearance.colors.colLayer2Hover : "transparent"
            Behavior on color { ColorAnimation { duration: Appearance.reduceMotion ? 0 : 125 } }
            MaterialSymbol {
                anchors.centerIn: parent
                text: root.iconName
                iconSize: root.horizontal ? 21 : 23
                color: root.selected ? Appearance.colors.colOnSecondaryContainer : Appearance.m3colors.m3onSurfaceVariant
            }
            Rectangle {
                visible: root.badgeCount > 0
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.rightMargin: 2
                anchors.topMargin: 0
                implicitWidth: Math.max(22, badgeTxt.implicitWidth + 8)
                implicitHeight: 22
                radius: 11
                color: root.badgeHighlight
                    ? (Appearance.m3colors.darkmode ? "#4ade80" : "#15803d")
                    : Appearance.colors.colPrimary

                StyledText {
                    id: badgeTxt
                    anchors.centerIn: parent
                    text: root.badgeCount > 9 ? "9+" : `${root.badgeCount}`
                    font.pixelSize: Appearance.font.pixelSize.small
                    font.weight: Font.Bold
                    color: root.badgeHighlight
                        ? (Appearance.m3colors.darkmode ? "#052e16" : "#ffffff")
                        : Appearance.colors.colOnPrimary
                }
            }
        }
        StyledText {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            text: root.buttonText
            font.pixelSize: Appearance.font.pixelSize.small
            font.weight: root.selected ? Font.DemiBold : Font.Medium
            color: root.selected ? (root.horizontal ? Appearance.colors.colOnSecondaryContainer : Appearance.m3colors.m3onSurface) : Appearance.m3colors.m3onSurfaceVariant
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
        }
        Item { Layout.fillHeight: true }
    }
}

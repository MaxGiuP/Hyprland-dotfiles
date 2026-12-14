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
    signal stepRequested(int delta)
    implicitWidth: 68
    implicitHeight: 64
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
    contentItem: ColumnLayout {
        spacing: 3
        Item { Layout.fillHeight: true }
        Rectangle {
            Layout.alignment: Qt.AlignHCenter
            implicitWidth: Math.min(56, root.width)
            implicitHeight: 32
            radius: 16
            border.width: root.visualFocus ? 2 : 0
            border.color: Appearance.colors.colPrimary
            color: root.selected ? Appearance.colors.colSecondaryContainer
                 : root.hovered || root.down ? Appearance.colors.colLayer2Hover : "transparent"
            Behavior on color { ColorAnimation { duration: Appearance.reduceMotion ? 0 : 125 } }
            MaterialSymbol {
                anchors.centerIn: parent
                text: root.iconName
                iconSize: 23
                color: root.selected ? Appearance.colors.colOnSecondaryContainer : Appearance.m3colors.m3onSurfaceVariant
            }
        }
        StyledText {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            text: root.buttonText
            font.pixelSize: 12
            font.weight: root.selected ? Font.DemiBold : Font.Medium
            color: root.selected ? Appearance.m3colors.m3onSurface : Appearance.m3colors.m3onSurfaceVariant
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
        }
        Item { Layout.fillHeight: true }
    }
}

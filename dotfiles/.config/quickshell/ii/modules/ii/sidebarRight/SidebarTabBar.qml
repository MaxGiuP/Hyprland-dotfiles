import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

SecondaryTabBar {
    id: bar
    required property var tabs
    Layout.preferredHeight: 42
    Layout.minimumHeight: 42
    Layout.maximumHeight: 42
    Layout.minimumWidth: 0
    implicitHeight: 42
    spacing: 0
    padding: 0

    Repeater {
        model: bar.tabs
        delegate: TabButton {
            id: tab
            required property var modelData
            text: modelData.name
            implicitHeight: 42
            padding: 4
            hoverEnabled: true
            HoverHandler { cursorShape: Qt.PointingHandCursor }

            background: Rectangle {
                radius: Appearance.rounding.small
                color: tab.hovered || tab.down ? Appearance.colors.colLayer2Hover : "transparent"
                border.color: Appearance.colors.colPrimary
                border.width: tab.visualFocus ? 2 : 0
            }

            contentItem: StyledText {
                text: tab.text
                font.pixelSize: Appearance.font.pixelSize.small
                font.weight: Font.Medium
                color: tab.checked ? Appearance.colors.colPrimary : Appearance.colors.colOnLayer1
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                elide: Text.ElideRight
            }
            StyledToolTip {
                text: tab.text
                extraVisibleCondition: tab.contentItem.truncated
            }
        }
    }
}

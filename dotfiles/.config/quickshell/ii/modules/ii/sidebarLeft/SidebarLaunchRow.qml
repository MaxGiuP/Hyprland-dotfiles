import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets

SidebarActionButton {
    property string subtitle: ""
    property string shortcutLabel: ""
    Accessible.description: shortcutLabel || subtitle
    Keys.onReturnPressed: clicked()
    Keys.onEnterPressed: clicked()
    property bool external: false
    id: button
    Layout.fillWidth: true
    Layout.minimumWidth: 0
    implicitHeight: Math.max(52, labels.implicitHeight + 20)
    actionStyle: "row"
    colBackground: Appearance.colors.colLayer2
    contentItem: RowLayout {
        spacing: 12
        MaterialSymbol { text: button.iconName; iconSize: 22; color: Appearance.colors.colPrimary }
        ColumnLayout {
            id: labels
            Layout.fillWidth: true
            spacing: 2
            StyledText {
                Layout.fillWidth: true
                text: button.buttonText
                font.weight: Font.Medium
                elide: Text.ElideRight
                color: Appearance.m3colors.m3onSurface
            }
            StyledText {
                Layout.fillWidth: true
                visible: button.subtitle !== ""
                text: button.subtitle
                font.pixelSize: 13
                wrapMode: Text.Wrap
                color: Appearance.m3colors.m3onSurfaceVariant
            }
        }
        Rectangle {
            visible: button.shortcutLabel !== "" && button.width >= 236
            implicitWidth: shortcutText.implicitWidth + 14
            implicitHeight: 23
            radius: 7
            color: Qt.alpha(Appearance.m3colors.m3outline, 0.12)
            StyledText {
                id: shortcutText
                anchors.centerIn: parent
                text: button.shortcutLabel
                font.pixelSize: 12
                color: Appearance.m3colors.m3onSurfaceVariant
            }
        }
        MaterialSymbol {
            text: button.external ? "open_in_new" : "chevron_right"
            iconSize: 18
            color: Appearance.m3colors.m3onSurfaceVariant
        }
    }
}

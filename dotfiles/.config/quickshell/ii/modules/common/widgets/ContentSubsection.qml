import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets

ColumnLayout {
    id: root
    property string title: ""
    property string tooltip: ""
    override default property alias contentChildren: sectionContent.children

    Layout.fillWidth: true
    Layout.minimumWidth: 0
    Layout.topMargin: 6
    spacing: 6

    RowLayout {
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        visible: root.title.length > 0 || root.tooltip.length > 0
        ContentSubsectionLabel {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            wrapMode: Text.Wrap
            visible: root.title && root.title.length > 0
            text: root.title
        }
        MaterialSymbol {
            visible: root.tooltip && root.tooltip.length > 0
            activeFocusOnTab: true
            Accessible.name: root.tooltip
            Accessible.role: Accessible.StaticText
            text: "info"
            iconSize: Appearance.font.pixelSize.normal
            
            color: activeFocus ? Appearance.colors.colPrimary : Appearance.m3colors.m3onSurfaceVariant
            MouseArea {
                id: infoMouseArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.WhatsThisCursor
                StyledToolTip {
                    extraVisibleCondition: false
                    alternativeVisibleCondition: infoMouseArea.containsMouse || infoMouseArea.parent.activeFocus
                    text: root.tooltip
                }
            }
        }
    }
    ColumnLayout {
        id: sectionContent
        Layout.minimumWidth: 0
        Layout.fillWidth: true
        spacing: 6
    }
}

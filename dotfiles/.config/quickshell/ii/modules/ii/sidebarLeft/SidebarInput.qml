import QtQuick
import QtQuick.Controls.Basic as Basic
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets

// A single surface keeps the label and cursor on the same baseline in every style.
Basic.TextField {
    id: field
    property string iconName: ""
    property bool clearable: true
    readonly property color outline: Appearance.m3colors.m3outline

    Layout.fillWidth: true
    Layout.fillHeight: false
    Layout.minimumWidth: 0
    implicitHeight: 42
    implicitWidth: 180
    leftPadding: leading.visible ? 41 : 13
    rightPadding: erase.visible ? 40 : 13
    verticalAlignment: TextInput.AlignVCenter
    selectByMouse: true
    hoverEnabled: true
    Accessible.name: placeholderText
    font.family: Appearance.font?.family?.main ?? Qt.application.font.family
    font.pixelSize: Appearance.font?.pixelSize?.small ?? 15
    color: Appearance.m3colors.m3onSurface
    placeholderTextColor: Appearance.m3colors.m3onSurfaceVariant
    selectionColor: Appearance.colors.colPrimary
    selectedTextColor: Appearance.colors.colOnPrimary

    background: Rectangle {
        radius: 13
        color: Appearance.colors.colLayer0
        border.width: 1
        border.color: field.activeFocus ? Appearance.colors.colPrimary :
            Qt.rgba(field.outline.r, field.outline.g, field.outline.b, field.hovered ? 0.6 : 0.28)
        Behavior on border.color { ColorAnimation { duration: Appearance.reduceMotion ? 0 : 100 } }
    }
    MaterialSymbol {
        id: leading
        visible: field.iconName.length > 0
        anchors.left: parent.left
        anchors.leftMargin: 13
        anchors.verticalCenter: parent.verticalCenter
        text: field.iconName
        iconSize: 19
        color: field.activeFocus ? Appearance.colors.colPrimary : Appearance.m3colors.m3onSurfaceVariant
    }
    SidebarActionButton {
        id: erase
        objectName: field.objectName + "Clear"
        anchors.right: parent.right
        anchors.rightMargin: 4
        anchors.verticalCenter: parent.verticalCenter
        width: 34
        height: 34
        visible: field.clearable && !field.readOnly && field.length > 0
        iconOnly: true
        actionStyle: "row"
        iconName: "close"
        buttonText: Translation.tr("Clear")
        onClicked: {
            field.clear();
            field.forceActiveFocus(Qt.MouseFocusReason);
        }
    }
}

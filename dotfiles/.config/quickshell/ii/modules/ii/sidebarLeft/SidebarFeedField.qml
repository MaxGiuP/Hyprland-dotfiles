import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets

ToolbarTextField {
    id: field
    Layout.fillWidth: true
    Layout.fillHeight: false
    Layout.minimumWidth: 0
    implicitHeight: 44
    placeholderText: Translation.tr("https://…/rss.xml")
    color: Appearance.m3colors.m3onSurface
    placeholderTextColor: Appearance.m3colors.m3onSurfaceVariant
    selectByMouse: true
    maximumLength: 2048
    background: Rectangle {
        color: Appearance.m3colors.m3surfaceContainerHighest
        radius: Appearance.rounding.small
        border.width: field.activeFocus ? 2 : 1
        border.color: field.activeFocus ? Appearance.colors.colPrimary : Appearance.m3colors.m3outline
    }
}

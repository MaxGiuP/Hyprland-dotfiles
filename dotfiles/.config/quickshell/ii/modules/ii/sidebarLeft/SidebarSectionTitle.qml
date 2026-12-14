import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets

StyledText {
    Layout.fillWidth: true
    Layout.minimumWidth: 0
    font.pixelSize: 15
    font.weight: Font.DemiBold
    color: Appearance.m3colors.m3onSurface
    elide: Text.ElideRight
}

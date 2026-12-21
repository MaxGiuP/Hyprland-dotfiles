import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.modules.common

Button {
    id: control
    Layout.minimumWidth: 0
    font.pixelSize: Math.round(14 * (Appearance.accessibilityTextScale ?? 1))
    font.weight: Font.Medium
    horizontalPadding: 14
    verticalPadding: 9
    opacity: !enabled ? 0.68 : down ? 0.85 : 1
    background: Rectangle {
        implicitHeight: 38
        radius: 12
        color: control.enabled && control.highlighted ? Appearance.colors.colPrimary : Appearance.colors.colLayer1
        border.color: control.visualFocus ? Appearance.colors.colOnLayer0 : Appearance.colors.colPrimary
        border.width: control.visualFocus ? 2 : control.hovered ? 1 : 0
    }
    contentItem: Text {
        text: control.text
        font: control.font
        color: control.enabled && control.highlighted ? Appearance.colors.colOnPrimary : control.palette.buttonText
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
    }
}

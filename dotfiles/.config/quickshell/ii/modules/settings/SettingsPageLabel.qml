import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.modules.common

Label {
    property bool heading: false

    Layout.fillWidth: true
    Layout.minimumWidth: 0
    Layout.topMargin: heading ? 10 : 0
    font.pixelSize: Math.round((heading ? 17 : 14) * (Appearance.accessibilityTextScale ?? 1))
    font.weight: heading ? Font.DemiBold : Font.Normal
    wrapMode: Text.Wrap
    textFormat: Text.PlainText
    Accessible.role: heading ? Accessible.Heading : Accessible.StaticText
}

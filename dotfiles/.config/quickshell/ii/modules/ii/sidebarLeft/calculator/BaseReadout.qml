import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import "Keys.js" as Keymap

Column {
    id: root
    required property var value
    signal select(int base)
    spacing: 2
    Repeater {
        model: [16, 10, 8, 2]
        delegate: CalcKey {
            id: row
            required property int modelData
            readonly property bool current: root.value.base === modelData
            readonly property string code: Keymap.radix(modelData)
            readonly property string number: Keymap.baseValue(root.value, modelData)
            objectName: "base_" + modelData
            width: root.width
            height: (root.height - 3 * root.spacing) / 5 * (modelData === 2 ? 2 : 1)
            tone: current ? "operator" : "flat"
            rounding: 10
            Accessible.name: code + " " + number
            Accessible.selected: current
            onClicked: root.select(modelData)
            contentItem: RowLayout {
                spacing: 8
                Rectangle {
                    Layout.leftMargin: 3
                    implicitWidth: 3
                    implicitHeight: 15
                    radius: 2
                    color: row.current ? Appearance.colors.colPrimary : "transparent"
                }
                StyledText {
                    Layout.preferredWidth: 36
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                    color: row.current ? Appearance.colors.colOnSecondaryContainer : Appearance.m3colors.m3onSurfaceVariant
                    text: row.code
                }
                StyledText {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.minimumWidth: 0
                    Layout.minimumHeight: 0
                    Layout.rightMargin: 8
                    text: row.modelData === 2 && row.number.length > 39
                        ? row.number.slice(0, 39) + "\n" + row.number.slice(40) : row.number
                    textFormat: Text.PlainText
                    font.family: Appearance.font.family.monospace
                    font.pixelSize: row.modelData === 2 ? 13 : 15
                    fontSizeMode: Text.Fit
                    minimumPixelSize: 8
                    horizontalAlignment: Text.AlignRight
                    verticalAlignment: Text.AlignVCenter
                    color: row.current ? Appearance.colors.colOnSecondaryContainer : Appearance.m3colors.m3onSurface
                }
            }
        }
    }
}

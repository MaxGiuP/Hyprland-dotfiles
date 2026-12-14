import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets
import qs.services

// Number the bits from the right, most significant byte first.
Column {
    id: root
    required property var value
    signal flip(int position)
    spacing: 4
    Repeater {
        model: 8
        delegate: Row {
            id: byteRow
            required property int index
            readonly property int topBit: 63 - index * 8
            readonly property bool activeByte: topBit < root.value.width
            readonly property real bitWidth: (width - 42 - 8 * spacing - 6) / 8
            spacing: 3
            width: root.width
            height: (root.height - 7 * root.spacing) / 8
            StyledText {
                width: 42
                height: parent.height
                text: byteRow.topBit + "–" + (byteRow.topBit - 7)
                font.pixelSize: 11
                font.weight: Font.Medium
                verticalAlignment: Text.AlignVCenter
                color: Appearance.m3colors.m3onSurfaceVariant
                opacity: byteRow.activeByte ? 1 : 0.5
            }
            Repeater {
                model: 8
                delegate: Item {
                    id: cell
                    required property int index
                    readonly property int bit: byteRow.topBit - index
                    width: byteRow.bitWidth + (index === 4 ? 6 : 0)
                    height: byteRow.height
                    CalcKey {
                        anchors.right: parent.right
                        width: byteRow.bitWidth
                        height: parent.height
                        rounding: 9
                        compact: true
                        objectName: "bit_" + cell.bit
                        label: byteRow.activeByte ? root.value.bin.charAt(root.value.width - cell.bit - 1) : "0"
                        selected: label === "1"
                        enabled: byteRow.activeByte
                        hint: Translation.tr("Bit %1").arg(cell.bit) + " · " + label
                        onClicked: root.flip(cell.bit)
                    }
                }
            }
        }
    }
}

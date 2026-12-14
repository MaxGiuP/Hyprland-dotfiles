import QtQuick
import qs.modules.common
import qs.services
import "Keys.js" as Keymap

Item {
    id: root
    required property string mode
    required property int base
    required property bool second
    required property int shift
    required property string decimal
    signal activate(string token)
    readonly property var tokens: Keymap.keys(mode, second, shift)
    readonly property int columns: mode === "standard" ? 4 : mode === "scientific" ? 5 : 6
    readonly property int spacing: width < 390 || height < 320 ? 5 : 7
    readonly property real textScale: Math.min(1.55, Math.max(1, Math.min(keyWidth, keyHeight) / 84))
    readonly property real keyWidth: (width - (columns - 1) * spacing) / columns
    readonly property int rowCount: tokens.length / columns
    readonly property real keyHeight: (height - (rowCount - 1) * spacing) / rowCount
    readonly property var descriptions: ({
        clear: Translation.tr("Clear"), ce: Translation.tr("Clear entry"), bs: Translation.tr("Backspace"),
        second: Translation.tr("Second functions"), exp: Translation.tr("Enter exponent"),
        inv: Translation.tr("Reciprocal"), abs: Translation.tr("Absolute value"), fact: Translation.tr("Factorial"),
        sqrt: Translation.tr("Square root"), cbrt: Translation.tr("Cube root"), root: Translation.tr("Nth root"),
        mod: Translation.tr("Remainder"), sign: Translation.tr("Change sign"),
        shl: Translation.tr("Shift left"), shr: Translation.tr("Arithmetic right shift"),
        ushr: Translation.tr("Logical right shift"), rol: Translation.tr("Rotate left"),
        ror: Translation.tr("Rotate right"), rcl: Translation.tr("Rotate left through carry"),
        rcr: Translation.tr("Rotate right through carry")
    })

    Repeater {
        model: root.tokens
        delegate: CalcKey {
            required property string modelData
            required property int index
            readonly property bool digit: /^[0-9A-F]$/.test(modelData)
            objectName: modelData === "second" ? "second" : "key_" + modelData
            // Calculate cell edges from the available area. Rounding the edges
            // keeps gaps uniform without a second pass from a positioner.
            readonly property int column: index % root.columns
            readonly property int row: Math.floor(index / root.columns)
            x: Math.round(column * (root.keyWidth + root.spacing))
            y: Math.round(row * (root.keyHeight + root.spacing))
            width: Math.round((column + 1) * (root.keyWidth + root.spacing)) - x - root.spacing
            height: Math.round((row + 1) * (root.keyHeight + root.spacing)) - y - root.spacing
            tone: Keymap.tone(modelData)
            rounding: Math.min(21, height * 0.34)
            label: modelData === "bs" ? "" :
                modelData === "clear" && root.mode === "programmer" ? "AC" :
                modelData === "mod" && root.mode === "programmer" ? "%" : Keymap.label(modelData, root.decimal)
            symbol: modelData === "bs" ? "backspace" : ""
            hint: root.descriptions[modelData] || label
            size: Math.round(root.textScale * (label.length > 2 ? 15 : digit || modelData === "=" || tone === "operator" ? 22 : 18))
            enabled: !digit || root.mode !== "programmer" || parseInt(modelData, 16) < root.base
            selected: modelData === "second" && root.second
            onClicked: root.activate(modelData)
        }
    }
}

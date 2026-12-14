import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import "Keys.js" as Keymap

ColumnLayout {
    id: root
    required property string page
    required property var shiftNames
    required property int shift
    required property var history
    required property var modeNames
    property bool docked: false
    property bool inverse: false
    property bool hyperbolic: false
    signal activate(string token)
    signal recall(int index)
    signal back()

    spacing: 7
    RowLayout {
        Layout.fillWidth: true
        Layout.preferredHeight: 38
        CalcKey {
            objectName: root.docked ? "closeHistory" : "back"
            symbol: root.docked ? "close" : "arrow_back"
            size: 20
            tone: "flat"
            hint: root.docked ? Translation.tr("Close") : Translation.tr("Back")
            onClicked: root.back()
        }
        StyledText {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            text: root.page === "trig" ? Translation.tr("Trigonometry")
                : root.page === "functions" ? Translation.tr("Functions")
                : root.page === "shift" ? Translation.tr("Shift mode") : Translation.tr("Calculation history")
            font.pixelSize: 16
            font.weight: Font.DemiBold
            elide: Text.ElideRight
        }
        CalcKey {
            objectName: "clearHistory"
            visible: root.page === "history"
            enabled: root.history.length > 0
            symbol: "delete"
            size: 20
            tone: "flat"
            hint: Translation.tr("Clear calculations") + "  ·  Ctrl+Shift+D"
            onClicked: root.activate("clearHistory")
        }
    }

    ListView {
        id: list
        visible: root.page === "history"
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        spacing: 5
        boundsBehavior: Flickable.StopAtBounds
        model: visible ? root.history : []
        Column {
            anchors.centerIn: parent
            visible: !list.count
            spacing: 8
            MaterialSymbol {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "history"
                iconSize: 32
                color: Appearance.m3colors.m3onSurfaceVariant
            }
            StyledText {
                text: Translation.tr("No calculations yet")
                color: Appearance.m3colors.m3onSurfaceVariant
            }
        }
        delegate: CalcKey {
            required property int index
            required property var modelData
            objectName: "history_" + index
            width: list.width
            height: 68
            hint: modelData.expr + " = " + modelData.out
            onClicked: root.recall(index)
            contentItem: ColumnLayout {
                spacing: 1
                StyledText {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    Layout.rightMargin: 10
                    text: modelData.expr.replace(/\./g, Translation.locale.decimalPoint) + " ="
                    textFormat: Text.PlainText
                    horizontalAlignment: Text.AlignRight
                    font.pixelSize: 14
                    elide: Text.ElideLeft
                    color: Appearance.m3colors.m3onSurfaceVariant
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: 10
                    Layout.rightMargin: 10
                    StyledText {
                        text: modelData.mode === "programmer" ? Keymap.radix(modelData.session.base) + " · " + modelData.session.width
                            : modelData.mode === "scientific" ? modelData.session.angle : root.modeNames[0]
                        font.pixelSize: 12
                        color: Appearance.colors.colPrimary
                    }
                    StyledText {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: modelData.out.replace(".", Translation.locale.decimalPoint)
                        textFormat: Text.PlainText
                        horizontalAlignment: Text.AlignRight
                        font.pixelSize: 21
                        font.weight: Font.Medium
                        fontSizeMode: Text.Fit
                        minimumPixelSize: 10
                        elide: Text.ElideLeft
                    }
                }
            }
        }
    }

    GridLayout {
        visible: root.page !== "history"
        Layout.fillWidth: true
        Layout.fillHeight: true
        columns: root.page === "shift" ? 1 : root.page === "trig" ? 2 : 3
        columnSpacing: 6
        rowSpacing: 6
        uniformCellWidths: true
        uniformCellHeights: true
        Repeater {
            model: root.page === "trig" ? ["inverse", "hyp", "sin", "cos", "tan", "sec", "csc", "cot"]
                : root.page === "shift" ? ["shift:0", "shift:1", "shift:2", "shift:3"]
                : root.page === "functions" ? ["abs", "floor", "ceil", "round", "rand", "ce", "dms", "degrees", "%"] : []
            delegate: CalcKey {
                required property string modelData
                required property int index
                readonly property bool trig: root.page === "trig" && index >= 2
                readonly property string token: trig ? (root.inverse ? "a" : "") + modelData + (root.hyperbolic ? "h" : "") : modelData
                objectName: "key_" + token
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.minimumWidth: 0
                Layout.minimumHeight: 0
                size: root.page === "shift" ? 16 : 19
                label: root.page === "shift" ? root.shiftNames[index] || ""
                    : modelData === "inverse" ? "2nd" : trig ? modelData + (root.hyperbolic ? "h" : "") + (root.inverse ? "⁻¹" : "")
                    : Keymap.label(token, ".")
                selected: root.page === "shift" ? root.shift === index
                    : modelData === "inverse" ? root.inverse : modelData === "hyp" && root.hyperbolic
                tone: root.page === "trig" && index < 2 ? "operator" : Keymap.tone(token)
                onClicked: {
                    if (modelData === "inverse") root.inverse = !root.inverse
                    else if (modelData === "hyp") root.hyperbolic = !root.hyperbolic
                    else root.activate(token)
                }
            }
        }
    }
}

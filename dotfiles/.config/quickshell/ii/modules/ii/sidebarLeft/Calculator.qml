import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import "calculator"
import "calculator/Keys.js" as Keymap
import "calculator/Shortcuts.js" as Shortcuts
import "calculator/Programmer.js" as Programmer
import "calculator/Scientific.js" as Scientific

FocusScope {
    id: root
    focus: true
    activeFocusOnTab: true
    property bool autoFocusOnCompleted: true
    property bool clearOnEscape: true

    property string mode: "standard"
    property var sessions: ({
        standard: Scientific.create(false),
        scientific: Scientific.create(true),
        programmer: Programmer.create()
    })
    property var display: Scientific.view(sessions.standard)
    readonly property string result: display.result
    readonly property string expression: display.expression
    readonly property bool programmer: mode === "programmer"
    readonly property bool scientific: mode === "scientific"
    readonly property string decimal: Translation.locale.decimalPoint
    readonly property bool compact: height < 680
    property var history: []
    property bool second: false
    property bool bits: false
    property int shift: 0
    property string sheet: ""
    property bool historyHidden: false
    readonly property bool wide: width >= 780
    readonly property bool roomForHistory: wide || height >= 900
    readonly property bool dockedHistory: roomForHistory && !historyHidden
    readonly property int inset: compact ? 8 : 12
    readonly property int historyWidth: wide ? Math.min(440, Math.round(width * 0.33)) : width - 2 * inset
    readonly property int rightPane: dockedHistory && wide ? historyWidth + 12 : 0
    readonly property int keypadLimit: Math.max(670, Math.min(1120, Math.round(height * 1.25)))
    readonly property int sideInset: wide ? Math.max(inset, Math.floor((width - rightPane - keypadLimit) / 2)) : inset
    onRoomForHistoryChanged: if (roomForHistory && sheet === "history") sheet = ""

    readonly property var shiftNames: [Translation.tr("Arithmetic shift"), Translation.tr("Logical shift"),
                                      Translation.tr("Rotate"), Translation.tr("Rotate through carry")]
    readonly property var modes: ["standard", "scientific", "programmer"]
    readonly property var modeNames: [Translation.tr("Standard"), Translation.tr("Scientific"), Translation.tr("Programmer")]

    function snapshot() {
        return JSON.parse(JSON.stringify({mode, sessions, history, second, bits, shift, historyHidden}))
    }
    function restore(saved) {
        if (!saved) return
        const state = JSON.parse(JSON.stringify(saved))
        sessions = state.sessions
        history = state.history
        second = state.second
        bits = state.bits
        shift = state.shift
        historyHidden = !!state.historyHidden
        selectMode(state.mode)
    }
    function refresh() {
        display = programmer ? Programmer.view(sessions.programmer) : Scientific.view(sessions[mode])
        copied.stop()
    }
    function selectMode(name) {
        if (!modes.includes(name)) return
        sheet = ""
        mode = name
        refresh()
    }
    function toggleSheet(name) {
        sheet = sheet === name ? "" : name
    }
    function press(token) {
        if (!token) return
        if (token.startsWith("mode:")) return selectMode(token.slice(5))
        if (token === "history") {
            if (roomForHistory) historyHidden = !historyHidden
            else toggleSheet("history")
            return
        }
        if (token === "clearHistory") { history = []; return }
        if (token === "copy") {
            if (!display.error) {
                Quickshell.clipboardText = result
                copied.restart()
            }
            return
        }
        if (token === "escape") {
            if (sheet) { sheet = ""; return }
            token = "clear"
        }
        sheet = ""
        if (token === "paste") token = "paste:" + Quickshell.clipboardText.slice(0, 513)
        if (token === "second") { second = !second; return }
        if (token.startsWith("shift:")) { shift = Number(token.slice(6)); return }
        const session = sessions[mode]
        if (scientific && token.startsWith("angle:")) { session.angle = token.slice(6); refresh(); return }
        const record = programmer ? Programmer.press(session, token) : Scientific.press(session, token)
        refresh()
        if (record) {
            const saved = {mode, expr: record.expr, out: record.out, session: JSON.parse(JSON.stringify(session))}
            history = [saved, ...history.slice(0, 31)]
        }
    }
    function recall(index) {
        const record = history[index]
        const memory = sessions[record.mode].memory
        sessions[record.mode] = JSON.parse(JSON.stringify(record.session))
        sessions[record.mode].memory = memory
        selectMode(record.mode)
    }
    function focusActiveItem() { forceActiveFocus() }
    Component.onCompleted: if (autoFocusOnCompleted) forceActiveFocus()

    // Let the overlay own Escape, and keep calculator shortcuts local to its focus scope.
    function shortcut(event) {
        if (event.key === Qt.Key_Escape && !clearOnEscape && !sheet) return ""
        return Shortcuts.token(event, mode, shift)
    }
    Keys.onShortcutOverride: event => {
        if (shortcut(event)) event.accepted = true
    }
    Keys.onPressed: event => {
        const key = shortcut(event)
        event.accepted = !!key
        if (key) press(key)
    }

    Timer { id: copied; interval: 1150 }

    ColumnLayout {
        id: layout
        anchors.fill: parent
        anchors.topMargin: root.inset
        anchors.leftMargin: root.sideInset
        anchors.rightMargin: root.sideInset + root.rightPane
        anchors.bottomMargin: root.inset + (root.dockedHistory && !root.wide ? dock.height + 12 : 0)
        spacing: root.compact ? 5 : 8

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: root.compact ? 38 : 44
            radius: height / 2
            color: Appearance.colors.colLayer2

            RowLayout {
                anchors.fill: parent
                anchors.margins: 3
                spacing: 2
                Repeater {
                    model: root.modes
                    delegate: CalcKey {
                        required property string modelData
                        required property int index
                        objectName: "mode_" + modelData
                        Layout.fillHeight: true
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        Layout.preferredWidth: index === 0 ? 78 : 108
                        label: root.modeNames[index]
                        hint: label + "  ·  Alt+" + (index + 1)
                        size: 14
                        tone: "flat"
                        selected: root.mode === modelData
                        rounding: height / 2
                        onClicked: root.selectMode(modelData)
                    }
                }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: root.compact ? 74 : Math.min(root.height * 0.14, 136)
            radius: 20
            color: Appearance.colors.colLayer2
            CalcKey {
                id: copyKey
                objectName: "copyDisplay"
                anchors.left: parent.left
                anchors.leftMargin: 6
                anchors.verticalCenter: parent.verticalCenter
                width: 36
                height: 36
                tone: "flat"
                size: 19
                symbol: copied.running ? "check" : "content_copy"
                hint: Translation.tr("Copy result") + "  ·  Ctrl+C"
                enabled: !root.display.error
                onClicked: root.press("copy")
            }
            ColumnLayout {
                anchors.left: copyKey.right
                anchors.top: parent.top
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: root.compact ? 7 : 12
                anchors.leftMargin: 3
                spacing: 1
                StyledText {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    visible: !!root.expression
                    text: root.programmer ? root.expression : root.expression.replace(/\./g, root.decimal)
                    textFormat: Text.PlainText
                    font.pixelSize: 15
                    horizontalAlignment: Text.AlignRight
                    elide: Text.ElideLeft
                    color: Appearance.m3colors.m3onSurfaceVariant
                }
                StyledText {
                    objectName: "readout"
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.minimumWidth: 0
                    Layout.minimumHeight: 0
                    text: root.display.error ? Translation.tr(root.display.error) : root.programmer
                        ? Keymap.resultLines(root.result, root.display.base) : root.result.replace(".", root.decimal)
                    textFormat: Text.PlainText
                    font.pixelSize: root.display.error ? 25 : root.compact ? 38 : root.wide ? 64 : 50
                    fontSizeMode: Text.Fit
                    minimumPixelSize: 9
                    font.weight: Font.Medium
                    horizontalAlignment: Text.AlignRight
                    verticalAlignment: Text.AlignVCenter
                    color: root.display.error ? Appearance.colors.colError : Appearance.m3colors.m3onSurface
                    Accessible.role: Accessible.StaticText
                    Accessible.name: text
                }
            }
        }

        Loader {
            Layout.fillWidth: true
            Layout.preferredHeight: root.compact ? 118 : Math.min(168, root.height * 0.2)
            active: root.programmer
            visible: active
            sourceComponent: BaseReadout {
                value: root.display
                onSelect: base => root.press("base:" + base)
            }
        }
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: false
            Layout.preferredHeight: root.compact ? 30 : 36
            spacing: 2
            Repeater {
                model: ["mc", "mr", "m+", "m-", "ms", "paste", "history"]
                delegate: CalcKey {
                    required property string modelData
                    required property int index
                    objectName: modelData === "history" ? "historyToggle" : modelData === "paste" ? "pasteDisplay" : "key_" + modelData
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.minimumWidth: 0
                    enabled: index > 1 || !!root.display.memory
                    tone: "flat"
                    selected: modelData === "history" && (root.sheet === "history" || root.dockedHistory)
                    size: index < 5 ? 14 : 20
                    label: index < 5 ? Keymap.label(modelData, root.decimal) : ""
                    symbol: index < 5 ? "" : index === 5 ? "content_paste" : "history"
                    hint: [Translation.tr("Clear memory"), Translation.tr("Recall memory"), Translation.tr("Add to memory"),
                           Translation.tr("Subtract from memory"), Translation.tr("Store in memory"), Translation.tr("Paste value"),
                           Translation.tr("Calculation history")][index] + "  ·  Ctrl+" + "LRPQMVH"[index]
                    onClicked: root.press(modelData)
                }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: false
            Layout.preferredHeight: root.compact ? 34 : 40
            visible: root.scientific
            spacing: 5
            Repeater {
                model: ["angle", "fe", "trig", "functions"]
                delegate: CalcKey {
                    required property int index
                    required property string modelData
                    objectName: modelData
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.minimumWidth: 0
                    Layout.preferredWidth: [62, 48, 78, 105][index]
                    label: [root.display.angle || "DEG", "F-E", "Trig ▾", Translation.tr("Functions") + " ▾"][index]
                    hint: [Translation.tr("Angle unit"), Translation.tr("Scientific notation"), Translation.tr("Trigonometry"),
                           Translation.tr("Functions")][index]
                    selected: modelData === "fe" ? !!root.display.fe : root.sheet === modelData
                    size: 14
                    onClicked: index < 2 ? root.press(modelData) : root.toggleSheet(modelData)
                }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: false
            Layout.preferredHeight: root.compact ? 34 : 40
            visible: root.programmer
            spacing: 5
            CalcKey {
                objectName: "wordSize"
                Layout.fillHeight: true
                Layout.fillWidth: true
                Layout.preferredWidth: 94
                label: Keymap.word(root.display.width || 64) + " " + (root.display.width || 64)
                hint: Translation.tr("Word size") + "  ·  F2–F4, F12"
                size: 14
                onClicked: root.press("width:" + (root.display.width === 8 ? 64 : root.display.width / 2))
            }
            CalcKey {
                objectName: "shiftMenu"
                Layout.fillHeight: true
                Layout.fillWidth: true
                Layout.preferredWidth: 148
                Layout.minimumWidth: 0
                label: root.shiftNames[root.shift] + " ▾"
                hint: root.shiftNames[root.shift]
                selected: root.sheet === "shift"
                size: 14
                onClicked: root.toggleSheet("shift")
            }
            CalcKey {
                objectName: "carry"
                Layout.fillHeight: true
                visible: root.shift === 3
                label: "C " + (root.display.carry || 0)
                selected: !!root.display.carry
                hint: Translation.tr("Carry bit")
                onClicked: root.press("carry")
            }
            CalcKey {
                objectName: "bitsToggle"
                Layout.fillHeight: true
                Layout.preferredWidth: 54
                label: root.bits ? "" : "Bits"
                symbol: root.bits ? "dialpad" : ""
                hint: root.bits ? Translation.tr("Keypad") : Translation.tr("Bit panel")
                selected: root.bits
                onClicked: { root.sheet = ""; root.bits = !root.bits }
            }
        }

        Loader {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumHeight: 0
            Layout.preferredHeight: 320
            Layout.minimumWidth: 0
            sourceComponent: root.sheet ? sheetPage : root.programmer && root.bits ? bitsPage : keyPage
        }
    }

    // Keep the keypad usable beside the history on tiled windows, or above it on tall sidebars.
    Loader {
        id: dock
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.rightMargin: root.sideInset
        anchors.bottomMargin: root.inset
        width: root.historyWidth
        height: root.wide ? root.height - 2 * root.inset : Math.max(132, Math.min(430, root.height - 800))
        active: root.dockedHistory
        visible: active
        sourceComponent: CalcSheet {
            page: "history"
            docked: true
            shiftNames: root.shiftNames
            shift: root.shift
            history: root.history
            modeNames: root.modeNames
            onActivate: token => root.press(token)
            onRecall: index => root.recall(index)
            onBack: root.historyHidden = true
        }
    }

    Component {
        id: keyPage
        Keypad {
            mode: root.mode
            base: root.display.base || 10
            second: root.second
            shift: root.shift
            decimal: root.decimal
            onActivate: token => root.press(token)
        }
    }
    Component {
        id: bitsPage
        BitPanel {
            value: root.display
            onFlip: position => root.press("bit:" + position)
        }
    }
    Component {
        id: sheetPage
        CalcSheet {
            page: root.sheet
            shiftNames: root.shiftNames
            shift: root.shift
            history: root.history
            modeNames: root.modeNames
            onActivate: token => root.press(token)
            onRecall: index => root.recall(index)
            onBack: root.sheet = ""
        }
    }
}

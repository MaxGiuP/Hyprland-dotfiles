pragma ComponentBehavior: Bound

import qs.services
import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import "ShortcutLabels.js" as Labels

Item {
    id: root
    readonly property var keybinds: HyprlandKeybinds.keybinds
    property real spacing: 20
    property real titleSpacing: 7
    property real padding: 4
    // Filtering must not move the text field or shrink the panel under the pointer.
    property real fullWidth: 360
    property real fullHeight: 0
    implicitWidth: Math.max(fullWidth, row.implicitWidth + padding * 2)
    implicitHeight: filter.height + spacing + Math.max(fullHeight, row.implicitHeight) + padding * 2

    function focusSearch() {
        filter.forceActiveFocus();
        filter.selectAll();
    }

    function clearSearch() {
        if (!filter.text.length) return false;
        filter.clear();
        return true;
    }

    readonly property var columns: {
        const terms = Labels.words(filter.text);
        const columns = [];
        for (const column of root.keybinds.children) {
            const sections = [];
            for (const section of column.children) {
                const title = Translation.tr(section.name);
                const bindings = section.keybinds.filter(binding => Labels.matches(binding, section.name, terms,
                    root.keySubstitutions, title + " " + Translation.tr(binding.comment)));
                if (bindings.length)
                    sections.push({ name: title, keybinds: bindings });
            }
            if (sections.length)
                columns.push(sections);
        }
        return columns;
    }

    MaterialTextField {
        id: filter
        anchors.top: parent.top
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(parent.width, 400)
        height: 44
        wrapMode: TextInput.NoWrap
        placeholderText: Translation.tr("Search shortcuts") + "  ·  Ctrl+F"
        Accessible.name: Translation.tr("Search shortcuts")
        Keys.onEscapePressed: event => event.accepted = root.clearSearch()
        Keys.onPressed: event => {
            if (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)) return
            const page = Math.max(40, viewport.height - 40)
            let delta
            switch (event.key) {
            case Qt.Key_Up: delta = -40; break
            case Qt.Key_Down: delta = 40; break
            case Qt.Key_PageUp: delta = -page; break
            case Qt.Key_PageDown: delta = page; break
            default: return
            }
            viewport.contentY = Math.max(0, Math.min(viewport.contentHeight - viewport.height, viewport.contentY + delta))
            event.accepted = true
        }
        onTextChanged: {
            if (!text.length) {
                root.fullWidth = 360;
                root.fullHeight = 0;
            } else if (!root.fullHeight) {
                root.fullWidth = Math.max(360, row.implicitWidth + root.padding * 2);
                root.fullHeight = row.implicitHeight;
            }
            viewport.contentX = 0;
            viewport.contentY = 0;
        }
    }

    StyledText {
        visible: !root.columns.length
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: filter.bottom
        anchors.topMargin: root.spacing
        text: Translation.tr("No matching shortcuts")
    }

    // Excellent symbol explaination and source :
    // http://xahlee.info/comp/unicode_computing_symbols.html
    // https://www.nerdfonts.com/cheat-sheet
    property var macSymbolMap: ({
        "Ctrl": "󰘴",
        "Alt": "󰘵",
        "Shift": "󰘶",
        "Space": "󱁐",
        "Tab": "↹",
        "Equal": "󰇼",
        "Minus": "",
        "Print": "",
        "BackSpace": "󰭜",
        "Delete": "⌦",
        "Return": "󰌑",
        "Period": ".",
        "Escape": "⎋"
      })
    property var functionSymbolMap: ({
        "F1":  "󱊫",
        "F2":  "󱊬",
        "F3":  "󱊭",
        "F4":  "󱊮",
        "F5":  "󱊯",
        "F6":  "󱊰",
        "F7":  "󱊱",
        "F8":  "󱊲",
        "F9":  "󱊳",
        "F10": "󱊴",
        "F11": "󱊵",
        "F12": "󱊶",
    })

    property var mouseSymbolMap: ({
        "mouse_up": "󱕐",
        "mouse_down": "󱕑",
        "mouse:272": "L󰍽",
        "mouse:273": "R󰍽",
        "Scroll ↑/↓": "󱕒",
        "Page_↑/↓": "⇞/⇟",
    })

    property var keySubstitutions: Object.assign({
        "Super": "",
        "mouse_up": "Scroll ↓",    // ikr, weird
        "mouse_down": "Scroll ↑",  // trust me bro
        "mouse:272": "LMB",
        "mouse:273": "RMB",
        "mouse:275": "MouseBack",
        "Slash": "/",
        "Hash": "#",
        "code:119": "Delete",
        "code:62": "Right Shift",
        "backspace": "BackSpace",
        "Return": "Enter",
        // "Shift": "",
      },
      !!Config.options.cheatsheet.superKey ? {
          "Super": Config.options.cheatsheet.superKey,
      }: {},
      Config.options.cheatsheet.useMacSymbol ? macSymbolMap : {},
      Config.options.cheatsheet.useFnSymbol ? functionSymbolMap : {},
      Config.options.cheatsheet.useMouseSymbol ? mouseSymbolMap : {},
    )

    Flickable {
        id: viewport
        anchors.top: filter.bottom
        anchors.topMargin: root.spacing
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        contentWidth: row.implicitWidth + root.padding * 2
        contentHeight: row.implicitHeight + root.padding * 2
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        ScrollBar.vertical: StyledScrollBar {}
        ScrollBar.horizontal: StyledScrollBar {}

        Row { // Keybind columns
            id: row
            x: Math.max(root.padding, (viewport.width - implicitWidth) / 2)
            y: root.padding
            spacing: root.spacing

            Repeater {
                model: root.columns

                delegate: Column { // Keybind sections
                    spacing: root.spacing
                    id: group
                    required property var modelData
                    anchors.top: row.top

                    Repeater {
                        model: group.modelData

                        delegate: Item { // Section with real keybinds
                            id: keybindSection
                            required property var modelData
                            implicitWidth: sectionColumn.implicitWidth
                            implicitHeight: sectionColumn.implicitHeight

                            Column {
                                id: sectionColumn
                                anchors.centerIn: parent
                                spacing: root.titleSpacing

                                StyledText {
                                    id: sectionTitle
                                    font {
                                        family: Appearance.font.family.title
                                        pixelSize: Appearance.font.pixelSize.title
                                        variableAxes: Appearance.font.variableAxes.title
                                    }
                                    color: Appearance.colors.colOnLayer0
                                    text: keybindSection.modelData.name
                                }

                                GridLayout {
                                    id: keybindGrid
                                    columns: 2
                                    columnSpacing: 4
                                    rowSpacing: 4

                                    Repeater {
                                        model: keybindSection.modelData.keybinds.length * 2
                                        delegate: Loader {
                                            id: cell
                                            required property int index
                                            readonly property var binding: keybindSection.modelData.keybinds[Math.floor(index / 2)]
                                            sourceComponent: index % 2 === 0 ? keysComponent : commentComponent

                                            Component {
                                                id: keysComponent
                                                Row {
                                                    spacing: 4
                                                    Repeater {
                                                        model: Labels.keyLabels(cell.binding, root.keySubstitutions, Config.options.cheatsheet.splitButtons)
                                                        delegate: KeyboardKey {
                                                            required property var modelData
                                                            key: modelData
                                                            pixelSize: Config.options.cheatsheet.fontSize.key
                                                        }
                                                    }
                                                }
                                            }

                                            Component {
                                                id: commentComponent
                                                StyledText {
                                                    leftPadding: 8
                                                    rightPadding: 8
                                                    font.pixelSize: Config.options.cheatsheet.fontSize.comment || Appearance.font.pixelSize.smaller
                                                    text: Translation.tr(cell.binding.comment)
                                                    textFormat: Text.PlainText
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                    }
                }

            }
        }
    }
}

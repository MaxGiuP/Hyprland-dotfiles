import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets

// Friendly view over xkb options: layout-switch shortcut and Caps Lock role.
// Unrecognised tokens are preserved untouched.
ColumnLayout {
    id: root
    property string value: ""
    signal edited(string next)
    readonly property var tokens: value.length ? value.split(",").filter(t => t.length) : []
    readonly property var switchChoices: [
        { value: "", label: Translation.tr("No shortcut") },
        { value: "grp:alt_altgr_toggle", label: Translation.tr("Alt + AltGr") },
        { value: "grp:alt_shift_toggle", label: Translation.tr("Alt + Shift") },
        { value: "grp:ctrl_shift_toggle", label: Translation.tr("Ctrl + Shift") },
        { value: "grp:win_space_toggle", label: Translation.tr("Super + Space") },
        { value: "grp:caps_toggle", label: Translation.tr("Caps Lock") },
        { value: "grp:alts_toggle", label: Translation.tr("Both Alt keys") }
    ]
    readonly property var capsChoices: [
        { value: "", label: Translation.tr("Caps Lock (normal)") },
        { value: "caps:escape", label: Translation.tr("Escape") },
        { value: "caps:swapescape", label: Translation.tr("Swap with Escape") },
        { value: "ctrl:nocaps", label: Translation.tr("Ctrl") },
        { value: "caps:backspace", label: Translation.tr("Backspace") },
        { value: "caps:super", label: Translation.tr("Super") },
        { value: "caps:none", label: Translation.tr("Disabled") }
    ]
    readonly property string currentSwitch: tokens.find(t => t.startsWith("grp:")) ?? ""
    readonly property string currentCaps: tokens.find(t => capsChoices.some(c => c.value && c.value === t)) ?? ""
    spacing: 8

    function replace(isMine, nextToken) {
        const kept = tokens.filter(t => !isMine(t))
        if (nextToken)
            kept.push(nextToken)
        edited(kept.join(","))
    }

    component ChoiceRow: RowLayout {
        id: choiceRow
        property string icon
        property string label
        property var choices: []
        property string current
        signal picked(string value)
        Layout.fillWidth: true
        spacing: 8
        Layout.leftMargin: 4
        MaterialSymbol { text: choiceRow.icon; iconSize: 19; color: Appearance.colors.colOnLayer1 }
        StyledText { Layout.fillWidth: true; text: choiceRow.label; color: Appearance.colors.colOnLayer1; wrapMode: Text.Wrap }
        StyledComboBox {
            Layout.preferredWidth: 220
            textRole: "label"
            model: choiceRow.choices
            currentIndex: Math.max(0, choiceRow.choices.findIndex(c => c.value === choiceRow.current))
            onActivated: index => choiceRow.picked(choiceRow.choices[index].value)
        }
    }

    ChoiceRow {
        icon: "swap_horiz"
        label: Translation.tr("Switch layouts with")
        choices: root.switchChoices
        current: root.currentSwitch
        onPicked: next => root.replace(t => t.startsWith("grp:"), next)
    }
    ChoiceRow {
        icon: "keyboard_capslock"
        label: Translation.tr("Caps Lock key acts as")
        choices: root.capsChoices
        current: root.currentCaps
        onPicked: next => root.replace(t => root.capsChoices.some(c => c.value && c.value === t), next)
    }
}

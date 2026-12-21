import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import "DesktopSettingsLists.js" as Lists

ColumnLayout {
    id: root
    property var value: []
    signal edited(var nextValue)
    Layout.fillWidth: true
    spacing: 8

    StyledText {
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        color: Appearance.m3colors.m3onSurfaceVariant
        text: Translation.tr("Match app IDs to hide from the dock. Each row is a JavaScript regular expression, for example ^steam_app_.*$.")
    }
    ColumnLayout {
        Layout.fillWidth: true
        enabled: !advanced.editing
        spacing: 8
        StyledText {
            Layout.fillWidth: true
            visible: root.value.length === 0
            text: Translation.tr("No exclusion rules. All apps can appear in the dock.")
            wrapMode: Text.Wrap
            color: Appearance.m3colors.m3onSurfaceVariant
        }
        Repeater {
            model: root.value
            delegate: ColumnLayout {
                id: ruleRow
                required property string modelData
                required property int index
                readonly property string validationError: Lists.validateRegex(ruleInput.text)
                readonly property bool dirty: ruleInput.text !== modelData
                Layout.fillWidth: true
                spacing: 4
                RowLayout {
                    Layout.fillWidth: true
                    MaterialTextField {
                        id: ruleInput
                        Accessible.name: Translation.tr("Exclusion regular expression") + " " + (ruleRow.index + 1)
                        Layout.fillWidth: true
                        text: ruleRow.modelData
                        font.family: Appearance.font.family.monospace
                        wrapMode: TextInput.NoWrap
                        selectByMouse: true
                        placeholderText: Translation.tr("App ID regular expression")
                        onAccepted: {
                            if (!ruleRow.validationError && ruleRow.dirty) {
                                const next = root.value.slice()
                                next[ruleRow.index] = text
                                root.edited(next)
                            }
                        }
                    }
                    RippleButtonWithIcon {
                        materialIcon: "undo"
                        Accessible.name: Translation.tr("Cancel row edit")
                        mainText: ""
                        enabled: ruleRow.dirty
                        onClicked: ruleInput.text = ruleRow.modelData
                        StyledToolTip { text: Translation.tr("Cancel row edit") }
                    }
                    RippleButtonWithIcon {
                        materialIcon: "check"
                        Accessible.name: Translation.tr("Apply rule")
                        mainText: ""
                        enabled: ruleRow.dirty && !ruleRow.validationError
                        onClicked: {
                            const next = root.value.slice()
                            next[ruleRow.index] = ruleInput.text
                            root.edited(next)
                        }
                        StyledToolTip { text: Translation.tr("Apply rule") }
                    }
                    RippleButtonWithIcon {
                        materialIcon: "delete"
                        Accessible.name: Translation.tr("Remove rule")
                        mainText: ""
                        onClicked: {
                            const next = root.value.slice()
                            next.splice(ruleRow.index, 1)
                            root.edited(next)
                        }
                        StyledToolTip { text: Translation.tr("Remove rule") }
                    }
                }
                StyledText {
                    Layout.fillWidth: true
                    visible: !!ruleRow.validationError || ruleRow.dirty
                    wrapMode: Text.Wrap
                    color: ruleRow.validationError ? Appearance.colors.colError : Appearance.m3colors.m3onSurfaceVariant
                    text: ruleRow.validationError || Translation.tr("Unsaved edit · press Enter or Apply rule to save.")
                }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            MaterialTextField {
                id: newRule
                Accessible.name: Translation.tr("New exclusion regular expression")
                Layout.fillWidth: true
                placeholderText: Translation.tr("Add exclusion, e.g. ^steam_app_.*$")
                font.family: Appearance.font.family.monospace
                wrapMode: TextInput.NoWrap
                selectByMouse: true
                readonly property string validationError: Lists.validateRegex(text)
                onAccepted: {
                    if (!validationError) {
                        root.edited(root.value.concat([text]))
                        text = ""
                    }
                }
            }
            RippleButtonWithIcon {
                materialIcon: "add"
                mainText: Translation.tr("Add")
                enabled: !newRule.validationError
                onClicked: {
                    root.edited(root.value.concat([newRule.text]))
                    newRule.text = ""
                }
            }
        }
        StyledText {
            Layout.fillWidth: true
            visible: newRule.text.length > 0 && !!newRule.validationError
            color: Appearance.colors.colError
            wrapMode: Text.Wrap
            text: newRule.validationError
        }
    }
    DesktopSettingsJsonEditor {
        id: advanced
        value: root.value
        regexes: true
        onApplied: nextValue => root.edited(nextValue)
    }
}

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets

// Custom window rules built from simple matches and toggles.
ColumnLayout {
    id: root
    required property var page
    Layout.fillWidth: true
    spacing: 16

    readonly property var rules: page.hyprState.rules ?? []
    readonly property var flags: [
        { key: "float", icon: "picture_in_picture", label: Translation.tr("Open floating") },
        { key: "center", icon: "center_focus_strong", label: Translation.tr("Centre on screen") },
        { key: "pin", icon: "push_pin", label: Translation.tr("Pin to all workspaces") },
        { key: "maximize", icon: "crop_square", label: Translation.tr("Open maximised") },
        { key: "fullscreen", icon: "fullscreen", label: Translation.tr("Open fullscreen") },
        { key: "noBlur", icon: "blur_off", label: Translation.tr("No background blur") },
        { key: "noInitialFocus", icon: "do_not_touch", label: Translation.tr("Don't take focus when opened") }
    ]
    readonly property var openWindows: {
        const seen = {}
        return (HyprlandData.windowList ?? []).filter(w => {
            const id = String(w.class ?? "")
            if (!id || seen[id]) return false
            seen[id] = true
            return true
        }).map(w => ({ label: `${w.class} — ${w.title}`, cls: String(w.class) }))
    }

    property int editIndex: -2
    property var draft: ({})

    function escapeRegex(text) { return text.replace(/[.*+?^${}()|[\]\\]/g, "\\$&") }
    function blankRule() {
        return { name: "", matchClass: "", matchTitle: "", enabled: true, float: false, center: false, pin: false,
                 fullscreen: false, maximize: false, noBlur: false, noInitialFocus: false, opacity: null,
                 workspace: "", silent: false, widthPercent: null, heightPercent: null }
    }
    function openEditor(index) {
        editIndex = index
        draft = Object.assign(blankRule(), index >= 0 ? rules[index] : {})
    }
    function setDraft(key, value) {
        const next = Object.assign({}, draft)
        next[key] = value
        draft = next
    }
    function summary(rule) {
        const parts = flags.filter(f => rule[f.key]).map(f => f.label)
        if (rule.opacity !== null && rule.opacity !== undefined)
            parts.push(Translation.tr("%1% opacity").arg(Math.round(rule.opacity * 100)))
        if (rule.workspace)
            parts.push(Translation.tr("workspace %1").arg(rule.workspace) + (rule.silent ? Translation.tr(" (in background)") : ""))
        if (rule.widthPercent)
            parts.push(Translation.tr("%1×%2% of screen").arg(rule.widthPercent).arg(rule.heightPercent))
        return parts.length ? parts.join(" · ") : Translation.tr("No effects")
    }
    function matchText(rule) {
        const parts = []
        if (rule.matchClass) parts.push(Translation.tr("App: %1").arg(rule.matchClass))
        if (rule.matchTitle) parts.push(Translation.tr("Title: %1").arg(rule.matchTitle))
        return parts.join("   ")
    }
    function draftValid() {
        return (draft.matchClass ?? "").trim().length > 0 || (draft.matchTitle ?? "").trim().length > 0
    }
    function commit() {
        const next = rules.slice()
        if (editIndex >= 0) next[editIndex] = draft; else next.push(draft)
        page.save("rules", next)
        editIndex = -2
    }

    ContentSection {
        icon: "rule"
        title: Translation.tr("Window rules")
        description: Translation.tr("Choose how specific apps open. %1 built-in rules also ship with the desktop.").arg(root.page.builtinRuleCount)

        StyledText {
            Layout.fillWidth: true
            visible: root.rules.length === 0 && root.editIndex === -2
            wrapMode: Text.Wrap
            color: Appearance.m3colors.m3onSurfaceVariant
            text: Translation.tr("No custom rules yet.")
        }

        Repeater {
            model: root.rules
            delegate: Rectangle {
                id: ruleRow
                required property var modelData
                required property int index
                Layout.fillWidth: true
                implicitHeight: ruleLayout.implicitHeight + 16
                radius: Appearance.rounding.normal
                color: Appearance.colors.colLayer2
                opacity: modelData.enabled ? 1 : 0.6
                RowLayout {
                    id: ruleLayout
                    anchors { fill: parent; leftMargin: 14; rightMargin: 6; topMargin: 8; bottomMargin: 8 }
                    spacing: 10
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2
                        StyledText {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            text: ruleRow.modelData.name || ruleRow.modelData.matchClass || ruleRow.modelData.matchTitle
                            color: Appearance.colors.colOnLayer2
                        }
                        StyledText {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            text: root.matchText(ruleRow.modelData)
                            font.family: Appearance.font.family.monospace
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: Appearance.m3colors.m3onSurfaceVariant
                        }
                        StyledText {
                            Layout.fillWidth: true
                            wrapMode: Text.Wrap
                            text: root.summary(ruleRow.modelData)
                            font.pixelSize: Appearance.font.pixelSize.small
                            color: Appearance.m3colors.m3onSurfaceVariant
                        }
                    }
                    StyledSwitch {
                        checked: ruleRow.modelData.enabled
                        Accessible.name: Translation.tr("Enable rule")
                        onClicked: {
                            const next = root.rules.slice()
                            next[ruleRow.index] = Object.assign({}, ruleRow.modelData, { enabled: checked })
                            root.page.save("rules", next)
                        }
                    }
                    RippleButtonWithIcon {
                        mainText: ""; materialIcon: "edit"
                        Accessible.name: Translation.tr("Edit rule")
                        onClicked: root.openEditor(ruleRow.index)
                    }
                    RippleButtonWithIcon {
                        mainText: ""; materialIcon: "delete"
                        Accessible.name: Translation.tr("Delete rule")
                        onClicked: {
                            const next = root.rules.slice()
                            next.splice(ruleRow.index, 1)
                            root.page.save("rules", next)
                            if (root.editIndex === ruleRow.index) root.editIndex = -2
                        }
                    }
                }
            }
        }

        RippleButtonWithIcon {
            visible: root.editIndex === -2
            materialIcon: "add"
            mainText: Translation.tr("Add window rule")
            onClicked: root.openEditor(-1)
        }

        Rectangle {
            visible: root.editIndex !== -2
            Layout.fillWidth: true
            implicitHeight: ruleEditor.implicitHeight + 28
            radius: Appearance.rounding.normal
            color: "transparent"
            border.width: 1
            border.color: Appearance.m3colors.m3outlineVariant

            ColumnLayout {
                id: ruleEditor
                anchors { fill: parent; margins: 14 }
                spacing: 10

                StyledText {
                    text: root.editIndex >= 0 ? Translation.tr("Edit window rule") : Translation.tr("New window rule")
                    font.weight: Font.DemiBold
                    color: Appearance.colors.colOnLayer1
                }

                MaterialTextField {
                    Layout.fillWidth: true
                    placeholderText: Translation.tr("Rule name (optional)")
                    text: root.draft.name ?? ""
                    onTextEdited: root.setDraft("name", text)
                }

                RowLayout {
                    Layout.fillWidth: true
                    visible: root.openWindows.length > 0
                    spacing: 8
                    StyledText { text: Translation.tr("Pick an open app"); color: Appearance.colors.colOnLayer1 }
                    StyledComboBox {
                        Layout.fillWidth: true
                        textRole: "label"
                        model: [{ label: Translation.tr("Choose…"), cls: "" }].concat(root.openWindows)
                        currentIndex: 0
                        onActivated: index => {
                            if (index > 0) {
                                const cls = root.openWindows[index - 1].cls
                                root.setDraft("matchClass", `^(${root.escapeRegex(cls)})$`)
                                if (!root.draft.name) root.setDraft("name", cls)
                            }
                        }
                    }
                }

                MaterialTextField {
                    Layout.fillWidth: true
                    font.family: Appearance.font.family.monospace
                    placeholderText: Translation.tr("App ID pattern, e.g. ^(pavucontrol)$")
                    text: root.draft.matchClass ?? ""
                    onTextEdited: root.setDraft("matchClass", text)
                }
                MaterialTextField {
                    Layout.fillWidth: true
                    font.family: Appearance.font.family.monospace
                    placeholderText: Translation.tr("Window title pattern (optional), e.g. ^(Picture-in-Picture)$")
                    text: root.draft.matchTitle ?? ""
                    onTextEdited: root.setDraft("matchTitle", text)
                }

                GridLayout {
                    Layout.fillWidth: true
                    columns: width > 520 ? 2 : 1
                    columnSpacing: 12
                    rowSpacing: 0
                    Repeater {
                        model: root.flags
                        delegate: ConfigSwitch {
                            required property var modelData
                            Layout.fillWidth: true
                            buttonIcon: modelData.icon
                            text: modelData.label
                            checked: root.draft[modelData.key] === true
                            onCheckedChanged: if (checked !== (root.draft[modelData.key] === true)) root.setDraft(modelData.key, checked)
                        }
                    }
                }

                ConfigSwitch {
                    Layout.fillWidth: true
                    buttonIcon: "opacity"
                    text: Translation.tr("Custom opacity")
                    checked: root.draft.opacity !== null && root.draft.opacity !== undefined
                    onCheckedChanged: if (checked !== (root.draft.opacity !== null && root.draft.opacity !== undefined)) root.setDraft("opacity", checked ? 0.9 : null)
                }
                ConfigSlider {
                    visible: root.draft.opacity !== null && root.draft.opacity !== undefined
                    text: Translation.tr("Opacity")
                    buttonIcon: "opacity"
                    from: 0.1
                    to: 1
                    stepSize: 0.05
                    value: root.draft.opacity ?? 0.9
                    onValueChanged: if (visible && Math.abs(value - (root.draft.opacity ?? 0)) > 0.001) root.setDraft("opacity", Math.round(value * 100) / 100)
                }

                ConfigSwitch {
                    Layout.fillWidth: true
                    buttonIcon: "aspect_ratio"
                    text: Translation.tr("Open at a set size")
                    checked: !!root.draft.widthPercent
                    onCheckedChanged: if (checked !== !!root.draft.widthPercent) {
                        root.setDraft("widthPercent", checked ? 60 : null)
                        root.setDraft("heightPercent", checked ? 60 : null)
                    }
                }
                ConfigRow {
                    visible: !!root.draft.widthPercent
                    uniform: true
                    ConfigSpinBox {
                        text: Translation.tr("Width (% of screen)")
                        from: 10; to: 100; stepSize: 5
                        value: root.draft.widthPercent ?? 60
                        onValueChanged: if (spinBoxReady && root.draft.widthPercent && value !== root.draft.widthPercent) root.setDraft("widthPercent", value)
                    }
                    ConfigSpinBox {
                        text: Translation.tr("Height (% of screen)")
                        from: 10; to: 100; stepSize: 5
                        value: root.draft.heightPercent ?? 60
                        onValueChanged: if (spinBoxReady && root.draft.heightPercent && value !== root.draft.heightPercent) root.setDraft("heightPercent", value)
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    MaterialTextField {
                        Layout.fillWidth: true
                        placeholderText: Translation.tr("Open on workspace (optional), e.g. 3")
                        text: root.draft.workspace ?? ""
                        onTextEdited: root.setDraft("workspace", text.trim())
                    }
                    ConfigSwitch {
                        visible: !!root.draft.workspace
                        Layout.fillWidth: true
                        buttonIcon: "visibility_off"
                        text: Translation.tr("Open in the background (stay on the current workspace)")
                        checked: root.draft.silent === true
                        onCheckedChanged: if (checked !== (root.draft.silent === true)) root.setDraft("silent", checked)
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    Item { Layout.fillWidth: true }
                    RippleButtonWithIcon {
                        materialIcon: "close"
                        mainText: Translation.tr("Cancel")
                        onClicked: root.editIndex = -2
                    }
                    RippleButtonWithIcon {
                        materialIcon: "check"
                        mainText: Translation.tr("Save rule")
                        enabled: root.draftValid()
                        onClicked: root.commit()
                    }
                }
            }
        }
    }
}

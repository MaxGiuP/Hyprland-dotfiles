import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets

// Custom shortcuts (editable) and the built-in shortcut list (read-only).
ColumnLayout {
    id: root
    required property var page
    Layout.fillWidth: true
    spacing: 16

    readonly property var binds: page.hyprState.binds ?? []
    readonly property var actions: [
        { id: "app", action: "exec", needs: "app", icon: "apps", label: Translation.tr("Open an app") },
        { id: "exec", action: "exec", needs: "command", icon: "terminal", label: Translation.tr("Run a command") },
        { id: "global", action: "global", needs: "global", icon: "widgets", label: Translation.tr("Shell action") },
        { id: "killactive", action: "killactive", needs: "", icon: "close", label: Translation.tr("Close window") },
        { id: "togglefloating", action: "togglefloating", needs: "", icon: "picture_in_picture", label: Translation.tr("Float or tile window") },
        { id: "fullscreen", action: "fullscreen", arg: "0", needs: "", icon: "fullscreen", label: Translation.tr("Fullscreen window") },
        { id: "maximize", action: "fullscreen", arg: "1", needs: "", icon: "crop_square", label: Translation.tr("Maximise window") },
        { id: "pin", action: "pin", needs: "", icon: "push_pin", label: Translation.tr("Pin window to all workspaces") },
        { id: "workspace", action: "workspace", needs: "workspace", icon: "view_carousel", label: Translation.tr("Go to workspace") },
        { id: "movetoworkspace", action: "movetoworkspace", needs: "workspace", icon: "move_item", label: Translation.tr("Move window to workspace") },
        { id: "movetoworkspacesilent", action: "movetoworkspacesilent", needs: "workspace", icon: "send", label: Translation.tr("Send window to workspace (stay here)") },
        { id: "togglespecialworkspace", action: "togglespecialworkspace", needs: "special", icon: "inventory_2", label: Translation.tr("Toggle scratchpad") }
    ]

    // Editor draft. editIndex: -2 closed, -1 new, >= 0 editing that row.
    property int editIndex: -2
    property var draftMods: ["Super"]
    property string draftKey: ""
    property string draftActionId: "app"
    property string draftArg: ""
    property string draftDescription: ""
    property bool recording: false
    readonly property var draftAction: actions.find(a => a.id === draftActionId) ?? actions[0]
    readonly property string conflict: conflictFor(draftMods, draftKey, editIndex)

    function actionIdFor(bind) {
        if (bind.action === "exec")
            return bind.arg.startsWith("gtk-launch ") ? "app" : "exec"
        if (bind.action === "fullscreen")
            return bind.arg === "1" ? "maximize" : "fullscreen"
        return bind.action
    }
    function describe(bind) {
        const action = actions.find(a => a.id === actionIdFor(bind))
        let detail = ""
        if (action?.needs === "app") {
            const id = bind.arg.replace(/^gtk-launch\s+/, "")
            detail = AppSearch.list.find(app => app.id === id)?.name ?? id
        } else if (action?.needs === "global") {
            detail = (page.shellActions ?? []).find(a => a.value === bind.arg)?.label ?? bind.arg
        } else if (action?.needs) {
            detail = bind.arg
        }
        return (action?.label ?? bind.action) + (detail ? ` · ${detail}` : "")
    }
    function sameMods(a, b) {
        const norm = list => list.map(m => String(m).toLowerCase()).sort().join("+")
        return norm(a) === norm(b)
    }
    function conflictFor(mods, key, ignoreIndex) {
        if (!key)
            return ""
        const lower = key.toLowerCase()
        const builtin = (page.existingBinds ?? []).find(b => sameMods(b.mods, mods) && String(b.key).toLowerCase() === lower)
        if (builtin)
            return builtin.description || Translation.tr("a built-in shortcut")
        const custom = binds.findIndex((b, i) => i !== ignoreIndex && b.enabled && sameMods(b.mods, mods) && b.key.toLowerCase() === lower)
        return custom >= 0 ? (binds[custom].description || describe(binds[custom])) : ""
    }
    function openEditor(index) {
        const bind = index >= 0 ? binds[index] : null
        editIndex = index
        draftMods = bind ? bind.mods.slice() : ["Super"]
        draftKey = bind ? bind.key : ""
        draftActionId = bind ? actionIdFor(bind) : "app"
        draftArg = bind ? bind.arg : ""
        draftDescription = bind ? bind.description : ""
        recording = false
    }
    function draftValid() {
        if (!draftKey)
            return false
        const needs = draftAction.needs
        return !needs || needs === "special" || draftArg.trim().length > 0
    }
    function commitDraft() {
        const action = draftAction
        const bind = {
            mods: draftMods, key: draftKey, action: action.action,
            arg: action.arg !== undefined ? action.arg : (action.needs ? draftArg.trim() : ""),
            description: draftDescription.trim(), enabled: true
        }
        const next = binds.slice()
        if (editIndex >= 0) {
            bind.enabled = binds[editIndex].enabled
            next[editIndex] = bind
        } else {
            next.push(bind)
        }
        page.save("binds", next)
        editIndex = -2
    }
    function toggleMod(mod) {
        const next = draftMods.slice()
        const at = next.indexOf(mod)
        if (at >= 0) next.splice(at, 1); else next.push(mod)
        draftMods = ["Super", "Ctrl", "Alt", "Shift"].filter(m => next.indexOf(m) >= 0)
    }
    function keyName(event) {
        const k = event.key
        if (k >= Qt.Key_A && k <= Qt.Key_Z) return String.fromCharCode(k)
        if (k >= Qt.Key_0 && k <= Qt.Key_9) return String.fromCharCode(k)
        if (k >= Qt.Key_F1 && k <= Qt.Key_F24) return "F" + (k - Qt.Key_F1 + 1)
        const named = {
            [Qt.Key_Return]: "Return", [Qt.Key_Enter]: "KP_Enter", [Qt.Key_Space]: "Space", [Qt.Key_Tab]: "Tab",
            [Qt.Key_Backspace]: "BackSpace", [Qt.Key_Delete]: "Delete", [Qt.Key_Insert]: "Insert",
            [Qt.Key_Home]: "Home", [Qt.Key_End]: "End", [Qt.Key_PageUp]: "Page_Up", [Qt.Key_PageDown]: "Page_Down",
            [Qt.Key_Left]: "Left", [Qt.Key_Right]: "Right", [Qt.Key_Up]: "Up", [Qt.Key_Down]: "Down",
            [Qt.Key_Print]: "Print", [Qt.Key_Minus]: "Minus", [Qt.Key_Equal]: "Equal", [Qt.Key_Plus]: "Plus",
            [Qt.Key_Comma]: "Comma", [Qt.Key_Period]: "Period", [Qt.Key_Slash]: "Slash", [Qt.Key_Backslash]: "Backslash",
            [Qt.Key_Semicolon]: "Semicolon", [Qt.Key_Apostrophe]: "Apostrophe", [Qt.Key_BracketLeft]: "BracketLeft",
            [Qt.Key_BracketRight]: "BracketRight", [Qt.Key_QuoteLeft]: "grave", [Qt.Key_Less]: "Less",
            [Qt.Key_VolumeUp]: "XF86AudioRaiseVolume", [Qt.Key_VolumeDown]: "XF86AudioLowerVolume",
            [Qt.Key_VolumeMute]: "XF86AudioMute", [Qt.Key_MediaPlay]: "XF86AudioPlay", [Qt.Key_MediaTogglePlayPause]: "XF86AudioPlay",
            [Qt.Key_MediaNext]: "XF86AudioNext", [Qt.Key_MediaPrevious]: "XF86AudioPrev"
        }
        return named[k] ?? ""
    }

    component KeyChip: Rectangle {
        property string label
        implicitWidth: chipText.implicitWidth + 14
        implicitHeight: 26
        radius: Appearance.rounding.verysmall
        color: Appearance.colors.colSecondaryContainer
        StyledText {
            id: chipText
            anchors.centerIn: parent
            text: parent.label
            font.pixelSize: Appearance.font.pixelSize.small
            font.family: Appearance.font.family.monospace
            color: Appearance.colors.colOnSecondaryContainer
        }
    }

    component Combo: Row {
        property var mods: []
        property string keyLabel: ""
        spacing: 4
        Repeater {
            model: ["Super", "Ctrl", "Alt", "Shift"].filter(m => parent.mods.some(x => String(x).toLowerCase() === m.toLowerCase()))
                .concat(parent.keyLabel ? [parent.keyLabel] : [])
            delegate: KeyChip { required property string modelData; label: modelData }
        }
    }

    // ---------------------------------------------------------------- custom
    ContentSection {
        icon: "keyboard_command_key"
        title: Translation.tr("Custom shortcuts")
        description: Translation.tr("Your own shortcuts, added on top of the desktop's built-in ones")

        StyledText {
            Layout.fillWidth: true
            visible: root.binds.length === 0 && root.editIndex === -2
            wrapMode: Text.Wrap
            color: Appearance.m3colors.m3onSurfaceVariant
            text: Translation.tr("No custom shortcuts yet.")
        }

        Repeater {
            model: root.binds
            delegate: Rectangle {
                id: bindRow
                required property var modelData
                required property int index
                Layout.fillWidth: true
                implicitHeight: bindLayout.implicitHeight + 16
                radius: Appearance.rounding.normal
                color: Appearance.colors.colLayer2
                opacity: modelData.enabled ? 1 : 0.6
                RowLayout {
                    id: bindLayout
                    anchors { fill: parent; leftMargin: 14; rightMargin: 6; topMargin: 8; bottomMargin: 8 }
                    spacing: 10
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 4
                        Combo { mods: bindRow.modelData.mods; keyLabel: bindRow.modelData.key }
                        StyledText {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            text: bindRow.modelData.description || root.describe(bindRow.modelData)
                            color: Appearance.colors.colOnLayer2
                        }
                        StyledText {
                            Layout.fillWidth: true
                            visible: !!bindRow.modelData.description
                            elide: Text.ElideRight
                            text: root.describe(bindRow.modelData)
                            font.pixelSize: Appearance.font.pixelSize.small
                            color: Appearance.m3colors.m3onSurfaceVariant
                        }
                    }
                    StyledSwitch {
                        checked: bindRow.modelData.enabled
                        Accessible.name: Translation.tr("Enable shortcut")
                        onClicked: {
                            const next = root.binds.slice()
                            next[bindRow.index] = Object.assign({}, bindRow.modelData, { enabled: checked })
                            root.page.save("binds", next)
                        }
                    }
                    RippleButtonWithIcon {
                        mainText: ""; materialIcon: "edit"
                        Accessible.name: Translation.tr("Edit shortcut")
                        onClicked: root.openEditor(bindRow.index)
                        StyledToolTip { text: Translation.tr("Edit") }
                    }
                    RippleButtonWithIcon {
                        mainText: ""; materialIcon: "delete"
                        Accessible.name: Translation.tr("Delete shortcut")
                        onClicked: {
                            const next = root.binds.slice()
                            next.splice(bindRow.index, 1)
                            root.page.save("binds", next)
                            if (root.editIndex === bindRow.index) root.editIndex = -2
                        }
                        StyledToolTip { text: Translation.tr("Delete") }
                    }
                }
            }
        }

        RippleButtonWithIcon {
            visible: root.editIndex === -2
            materialIcon: "add"
            mainText: Translation.tr("Add shortcut")
            onClicked: root.openEditor(-1)
        }

        // ---------------------------------------------------------- editor
        Rectangle {
            visible: root.editIndex !== -2
            Layout.fillWidth: true
            implicitHeight: editor.implicitHeight + 28
            radius: Appearance.rounding.normal
            color: "transparent"
            border.width: 1
            border.color: Appearance.m3colors.m3outlineVariant

            ColumnLayout {
                id: editor
                anchors { fill: parent; margins: 14 }
                spacing: 10

                StyledText {
                    text: root.editIndex >= 0 ? Translation.tr("Edit shortcut") : Translation.tr("New shortcut")
                    font.pixelSize: Appearance.font.pixelSize.normal
                    font.weight: Font.DemiBold
                    color: Appearance.colors.colOnLayer1
                }

                // Key combination
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    Repeater {
                        model: ["Super", "Ctrl", "Alt", "Shift"]
                        delegate: RippleButtonWithIcon {
                            required property string modelData
                            mainText: modelData
                            materialIcon: root.draftMods.indexOf(modelData) >= 0 ? "check" : "add"
                            toggled: root.draftMods.indexOf(modelData) >= 0
                            onClicked: root.toggleMod(modelData)
                        }
                    }
                    StyledText { text: "+"; color: Appearance.m3colors.m3onSurfaceVariant }
                    MaterialTextField {
                        id: keyField
                        Layout.preferredWidth: 150
                        placeholderText: Translation.tr("Key")
                        text: root.draftKey
                        onTextEdited: root.draftKey = text.trim()
                    }
                    RippleButtonWithIcon {
                        id: recordButton
                        materialIcon: root.recording ? "radio_button_checked" : "keyboard"
                        mainText: root.recording ? Translation.tr("Press keys…") : Translation.tr("Record")
                        toggled: root.recording
                        onClicked: {
                            root.recording = !root.recording
                            if (root.recording) recorder.forceActiveFocus()
                        }
                    }
                    Item { Layout.fillWidth: true }
                }

                Item {
                    id: recorder
                    width: 0; height: 0
                    focus: root.recording
                    onActiveFocusChanged: if (!activeFocus) root.recording = false
                    Keys.onPressed: event => {
                        event.accepted = true
                        if (event.key === Qt.Key_Escape && event.modifiers === Qt.NoModifier) {
                            root.recording = false
                            return
                        }
                        const name = root.keyName(event)
                        if (!name)
                            return // modifier on its own; wait for the real key
                        const super_ = (event.modifiers & Qt.MetaModifier) !== 0
                        let ctrl = (event.modifiers & Qt.ControlModifier) !== 0
                        let alt = (event.modifiers & Qt.AltModifier) !== 0
                        // keybinds.lua labels Super+Alt/Super+Ctrl the other way round;
                        // store the label that produces the combination just pressed.
                        if (super_ && ctrl !== alt) { const t = ctrl; ctrl = alt; alt = t }
                        root.draftMods = [super_ ? "Super" : "", ctrl ? "Ctrl" : "", alt ? "Alt" : "",
                                          (event.modifiers & Qt.ShiftModifier) ? "Shift" : ""].filter(m => m)
                        root.draftKey = name
                        root.recording = false
                    }
                }

                StyledText {
                    Layout.fillWidth: true
                    visible: root.recording
                    wrapMode: Text.Wrap
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: Appearance.m3colors.m3onSurfaceVariant
                    text: Translation.tr("Press the combination now. Combinations already taken by the desktop run their action instead; type the key above for those. Esc cancels.")
                }

                RowLayout {
                    visible: !!root.draftKey
                    spacing: 8
                    Combo { mods: root.draftMods; keyLabel: root.draftKey }
                    StyledText {
                        visible: !!root.conflict
                        text: Translation.tr("Already used by: %1").arg(root.conflict)
                        color: Appearance.colors.colError
                        font.pixelSize: Appearance.font.pixelSize.small
                    }
                }

                // Action
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    StyledText { text: Translation.tr("Action"); color: Appearance.colors.colOnLayer1; Layout.preferredWidth: 90 }
                    StyledComboBox {
                        Layout.fillWidth: true
                        textRole: "label"
                        model: root.actions
                        currentIndex: Math.max(0, root.actions.findIndex(a => a.id === root.draftActionId))
                        onActivated: index => {
                            root.draftActionId = root.actions[index].id
                            root.draftArg = ""
                        }
                    }
                }

                RowLayout {
                    visible: root.draftAction.needs === "app"
                    Layout.fillWidth: true
                    spacing: 8
                    StyledText { text: Translation.tr("App"); color: Appearance.colors.colOnLayer1; Layout.preferredWidth: 90 }
                    StyledComboBox {
                        id: appCombo
                        readonly property var apps: AppSearch.list.slice().sort((a, b) => String(a.name).localeCompare(String(b.name)))
                        Layout.fillWidth: true
                        textRole: "name"
                        model: [{ name: Translation.tr("Choose an app…"), id: "" }].concat(apps)
                        currentIndex: Math.max(0, apps.findIndex(app => `gtk-launch ${app.id}` === root.draftArg) + 1)
                        onActivated: index => root.draftArg = index > 0 ? `gtk-launch ${apps[index - 1].id}` : ""
                    }
                }

                RowLayout {
                    visible: root.draftAction.needs === "global"
                    Layout.fillWidth: true
                    spacing: 8
                    StyledText { text: Translation.tr("Shell action"); color: Appearance.colors.colOnLayer1; Layout.preferredWidth: 90 }
                    StyledComboBox {
                        readonly property var choices: [{ label: Translation.tr("Choose an action…"), value: "" }].concat(root.page.shellActions ?? [])
                        Layout.fillWidth: true
                        textRole: "label"
                        model: choices
                        currentIndex: Math.max(0, choices.findIndex(c => c.value === root.draftArg))
                        onActivated: index => root.draftArg = choices[index].value
                    }
                }

                MaterialTextField {
                    visible: ["command", "workspace", "special"].indexOf(root.draftAction.needs) >= 0
                    Layout.fillWidth: true
                    text: root.draftArg
                    font.family: root.draftAction.needs === "command" ? Appearance.font.family.monospace : Appearance.font.family.main
                    placeholderText: root.draftAction.needs === "command" ? Translation.tr("Command, e.g. kitty -e btop")
                        : root.draftAction.needs === "workspace" ? Translation.tr("Workspace number, e.g. 3")
                        : Translation.tr("Scratchpad name (optional)")
                    onTextEdited: root.draftArg = text
                }

                MaterialTextField {
                    Layout.fillWidth: true
                    text: root.draftDescription
                    placeholderText: Translation.tr("Label shown in the cheatsheet (optional)")
                    onTextEdited: root.draftDescription = text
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
                        mainText: Translation.tr("Save shortcut")
                        enabled: root.draftValid()
                        onClicked: root.commitDraft()
                    }
                }
            }
        }
    }

    // ---------------------------------------------------------------- built-in
    ContentSection {
        icon: "keyboard"
        title: Translation.tr("Built-in shortcuts")
        description: Translation.tr("Shortcuts that ship with the desktop")
        property bool expanded: false
        id: builtinSection

        MaterialTextField {
            id: bindSearch
            Layout.fillWidth: true
            placeholderText: Translation.tr("Search shortcuts, e.g. screenshot or Super+Q")
        }

        Repeater {
            id: builtinRepeater
            readonly property var filtered: {
                const q = bindSearch.text.trim().toLowerCase().replace(/\s*\+\s*/g, "+")
                const all = root.page.existingBinds ?? []
                const hits = q ? all.filter(b => `${b.description} ${b.section} ${b.mods.concat([b.key]).join("+")}`.toLowerCase().includes(q)) : all
                return (q || builtinSection.expanded) ? hits : hits.slice(0, 12)
            }
            model: filtered
            delegate: RowLayout {
                id: builtinRow
                required property var modelData
                Layout.fillWidth: true
                spacing: 10
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0
                    StyledText {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: builtinRow.modelData.description || Translation.tr("(no description)")
                        color: Appearance.colors.colOnLayer1
                    }
                    StyledText {
                        Layout.fillWidth: true
                        text: builtinRow.modelData.section
                        visible: !!text
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.m3colors.m3onSurfaceVariant
                    }
                }
                Combo { mods: builtinRow.modelData.mods; keyLabel: builtinRow.modelData.key }
            }
        }

        RippleButtonWithIcon {
            visible: !bindSearch.text && (root.page.existingBinds ?? []).length > 12
            materialIcon: builtinSection.expanded ? "expand_less" : "expand_more"
            mainText: builtinSection.expanded ? Translation.tr("Show fewer")
                : Translation.tr("Show all %1").arg((root.page.existingBinds ?? []).length)
            onClicked: builtinSection.expanded = !builtinSection.expanded
        }
    }
}

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets

// Startup programs and environment variables.
ColumnLayout {
    id: root
    required property var page
    Layout.fillWidth: true
    spacing: 16

    readonly property var autostart: page.hyprState.autostart ?? ({ disabled: [], extra: [] })
    readonly property var envOverrides: page.hyprState.env ?? []
    readonly property var coreHints: ["keyring", "kwallet", "dbus-update-activation-environment", "quickshell", "polkit"]

    function isCore(command) { return coreHints.some(hint => command.includes(hint)) }
    function setBuiltin(command, enabled) {
        const disabled = (autostart.disabled ?? []).filter(c => c !== command)
        if (!enabled) disabled.push(command)
        page.save("autostart", { disabled: disabled, extra: autostart.extra ?? [] })
    }
    function setExtra(next) {
        page.save("autostart", { disabled: autostart.disabled ?? [], extra: next })
    }
    function overrideFor(name) { return envOverrides.find(item => item.name === name) }
    function setEnv(name, value) {
        const next = envOverrides.filter(item => item.name !== name)
        if (value !== null) next.push({ name: name, value: value })
        page.save("env", next)
    }

    component CommandRow: Rectangle {
        id: commandRow
        property string title
        property string command
        property bool checked
        property bool removable: false
        property bool warn: false
        signal toggled(bool checked)
        signal removed()
        Layout.fillWidth: true
        implicitHeight: commandLayout.implicitHeight + 14
        radius: Appearance.rounding.small
        color: Appearance.colors.colLayer2
        RowLayout {
            id: commandLayout
            anchors { fill: parent; leftMargin: 14; rightMargin: 6; topMargin: 7; bottomMargin: 7 }
            spacing: 10
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 1
                StyledText {
                    Layout.fillWidth: true
                    visible: !!commandRow.title
                    text: commandRow.title
                    elide: Text.ElideRight
                    color: Appearance.colors.colOnLayer2
                }
                StyledText {
                    Layout.fillWidth: true
                    text: commandRow.command
                    elide: Text.ElideMiddle
                    font.family: Appearance.font.family.monospace
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.m3colors.m3onSurfaceVariant
                }
                StyledText {
                    Layout.fillWidth: true
                    visible: commandRow.warn && !commandRow.checked
                    wrapMode: Text.Wrap
                    text: Translation.tr("Core component · other parts of the desktop may stop working")
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colError
                }
            }
            StyledSwitch {
                checked: commandRow.checked
                Accessible.name: Translation.tr("Run at login")
                onClicked: commandRow.toggled(checked)
            }
            RippleButtonWithIcon {
                visible: commandRow.removable
                mainText: ""; materialIcon: "delete"
                Accessible.name: Translation.tr("Remove")
                onClicked: commandRow.removed()
            }
        }
    }

    ContentSection {
        icon: "rocket_launch"
        title: Translation.tr("Startup programs")
        description: Translation.tr("Programs started when you log in. Changes apply at the next login.")

        Repeater {
            model: root.page.autostartBuiltin ?? []
            delegate: CommandRow {
                required property var modelData
                title: modelData.group
                command: modelData.command
                checked: modelData.enabled
                warn: root.isCore(modelData.command)
                onToggled: value => root.setBuiltin(modelData.command, value)
            }
        }
    }

    ContentSection {
        icon: "playlist_add"
        title: Translation.tr("Your startup programs")

        StyledText {
            Layout.fillWidth: true
            visible: (root.autostart.extra ?? []).length === 0
            color: Appearance.m3colors.m3onSurfaceVariant
            text: Translation.tr("Nothing added yet.")
        }

        Repeater {
            model: root.autostart.extra ?? []
            delegate: CommandRow {
                required property var modelData
                required property int index
                readonly property string appId: modelData.command.startsWith("gtk-launch ") ? modelData.command.slice(11) : ""
                title: appId ? (AppSearch.list.find(app => app.id === appId)?.name ?? appId) : ""
                command: modelData.command
                checked: modelData.enabled
                removable: true
                onToggled: value => {
                    const next = (root.autostart.extra ?? []).slice()
                    next[index] = { command: modelData.command, enabled: value }
                    root.setExtra(next)
                }
                onRemoved: {
                    const next = (root.autostart.extra ?? []).slice()
                    next.splice(index, 1)
                    root.setExtra(next)
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            StyledComboBox {
                id: startupApp
                readonly property var apps: AppSearch.list.slice().sort((a, b) => String(a.name).localeCompare(String(b.name)))
                Layout.fillWidth: true
                textRole: "name"
                model: [{ name: Translation.tr("Add an app…"), id: "" }].concat(apps)
                currentIndex: 0
                onActivated: index => {
                    if (index > 0) {
                        root.setExtra((root.autostart.extra ?? []).concat([{ command: `gtk-launch ${apps[index - 1].id}`, enabled: true }]))
                        currentIndex = 0
                    }
                }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            MaterialTextField {
                id: newCommand
                Layout.fillWidth: true
                font.family: Appearance.font.family.monospace
                placeholderText: Translation.tr("…or a command, e.g. syncthing --no-browser")
                onAccepted: addCommand.clicked()
            }
            RippleButtonWithIcon {
                id: addCommand
                materialIcon: "add"
                mainText: Translation.tr("Add")
                enabled: newCommand.text.trim().length > 0
                onClicked: {
                    if (!enabled) return
                    root.setExtra((root.autostart.extra ?? []).concat([{ command: newCommand.text.trim(), enabled: true }]))
                    newCommand.text = ""
                }
            }
        }
    }

    ContentSection {
        icon: "data_object"
        title: Translation.tr("Environment variables")
        description: Translation.tr("Passed to every app started from the desktop. New values reach apps opened afterwards.")

        Repeater {
            model: root.page.envDefaults ?? []
            delegate: RowLayout {
                id: envRow
                required property var modelData
                readonly property var override: root.overrideFor(modelData.name)
                Layout.fillWidth: true
                spacing: 8
                StyledText {
                    Layout.preferredWidth: 230
                    text: envRow.modelData.name
                    elide: Text.ElideRight
                    font.family: Appearance.font.family.monospace
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: Appearance.colors.colOnLayer1
                }
                MaterialTextField {
                    id: envValue
                    Layout.fillWidth: true
                    enabled: !envRow.modelData.computed || !!envRow.override
                    font.family: Appearance.font.family.monospace
                    text: envRow.override ? envRow.override.value : envRow.modelData.value
                    placeholderText: envRow.modelData.computed ? Translation.tr("Set automatically") : ""
                    onAccepted: if (text !== (envRow.override?.value ?? envRow.modelData.value)) root.setEnv(envRow.modelData.name, text)
                }
                RippleButtonWithIcon {
                    mainText: ""; materialIcon: "check"
                    enabled: envValue.text !== (envRow.override?.value ?? envRow.modelData.value) && envValue.enabled
                    Accessible.name: Translation.tr("Apply")
                    onClicked: root.setEnv(envRow.modelData.name, envValue.text)
                    StyledToolTip { text: Translation.tr("Apply") }
                }
                RippleButtonWithIcon {
                    mainText: ""; materialIcon: "restart_alt"
                    opacity: envRow.override ? 1 : 0
                    enabled: !!envRow.override
                    Accessible.name: Translation.tr("Reset to default")
                    onClicked: root.setEnv(envRow.modelData.name, null)
                    StyledToolTip { text: Translation.tr("Reset to default") }
                }
            }
        }

        Repeater {
            model: root.envOverrides.filter(item => !(root.page.envDefaults ?? []).some(d => d.name === item.name))
            delegate: RowLayout {
                id: extraEnv
                required property var modelData
                Layout.fillWidth: true
                spacing: 8
                StyledText {
                    Layout.preferredWidth: 230
                    text: extraEnv.modelData.name
                    elide: Text.ElideRight
                    font.family: Appearance.font.family.monospace
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: Appearance.colors.colPrimary
                }
                MaterialTextField {
                    id: extraValue
                    Layout.fillWidth: true
                    font.family: Appearance.font.family.monospace
                    text: extraEnv.modelData.value
                    onAccepted: root.setEnv(extraEnv.modelData.name, text)
                }
                RippleButtonWithIcon {
                    mainText: ""; materialIcon: "check"
                    enabled: extraValue.text !== extraEnv.modelData.value
                    onClicked: root.setEnv(extraEnv.modelData.name, extraValue.text)
                }
                RippleButtonWithIcon {
                    mainText: ""; materialIcon: "delete"
                    Accessible.name: Translation.tr("Remove variable")
                    onClicked: root.setEnv(extraEnv.modelData.name, null)
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            readonly property bool nameValid: /^[A-Za-z_][A-Za-z0-9_]*$/.test(newEnvName.text.trim())
            id: newEnvRow
            MaterialTextField {
                id: newEnvName
                Layout.preferredWidth: 230
                font.family: Appearance.font.family.monospace
                placeholderText: Translation.tr("NEW_VARIABLE")
            }
            MaterialTextField {
                id: newEnvValue
                Layout.fillWidth: true
                font.family: Appearance.font.family.monospace
                placeholderText: Translation.tr("Value")
                onAccepted: addEnv.clicked()
            }
            RippleButtonWithIcon {
                id: addEnv
                materialIcon: "add"
                mainText: Translation.tr("Add")
                enabled: newEnvRow.nameValid
                onClicked: {
                    if (!enabled) return
                    root.setEnv(newEnvName.text.trim(), newEnvValue.text)
                    newEnvName.text = ""
                    newEnvValue.text = ""
                }
            }
        }
    }
}

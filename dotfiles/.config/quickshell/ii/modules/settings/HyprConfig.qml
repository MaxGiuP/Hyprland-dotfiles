import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

// Hyprland settings without hand-editing Lua. Choices are stored by
// scripts/hyprland/hypr_settings.py and rendered into generated modules that
// the hand-written config loads after its own defaults.
ContentPage {
    id: root
    forceWidth: true
    baseWidth: 860
    property var settingsHost: null
    property int currentSubTab: 0
    readonly property var tabs: [
        { name: Translation.tr("Look & feel"), icon: "palette", ids: ["layout", "gaps", "appearance", "behaviour"] },
        { name: Translation.tr("Keyboard & shortcuts"), icon: "keyboard", ids: ["keyboard", "workspaces"] },
        { name: Translation.tr("Windows & displays"), icon: "select_window", ids: [] },
        { name: Translation.tr("Startup"), icon: "rocket_launch", ids: [] }
    ]
    readonly property string helperPath: FileUtils.trimFileProtocol(`${Directories.scriptPath}/hyprland/hypr_settings.py`)

    property var schema: []
    property var liveValues: ({})
    property var hyprState: ({ options: {}, env: [], autostart: { disabled: [], extra: [] }, binds: [], rules: [] })
    property var envDefaults: []
    property var autostartBuiltin: []
    property var existingBinds: []
    property var shellActions: []
    property var xkbLayouts: []
    property int builtinRuleCount: 0
    property var wiring: ({ main: true, binds: true, autostart: true })
    property bool loaded: false
    property bool loadFailed: false
    property string statusText: ""
    property bool statusError: false
    property var pendingSave: ({})
    property var pendingOptions: ({})
    signal valuesRefreshed()

    function applySubTab(subTab, sectionId = "") {
        root.currentSubTab = Math.max(0, Math.min(subTab, root.tabs.length - 1))
        root.contentY = 0
    }
    function navigate(page, subTab = -1, sectionId = "") {
        if (root.settingsHost && typeof root.settingsHost.applyNavigation === "function")
            root.settingsHost.applyNavigation(typeof page === "string" ? SettingsCatalog.indexOf(page) : page, subTab, sectionId)
    }

    function optionValue(key) {
        const options = root.hyprState.options ?? {}
        if (key in root.pendingOptions) return root.pendingOptions[key]
        return key in options ? options[key] : root.liveValues[key]
    }
    function isOverridden(key) { return key in (root.hyprState.options ?? {}) }

    function save(section, value) {
        const next = Object.assign({}, root.hyprState)
        next[section] = value
        root.hyprState = next
        const pending = Object.assign({}, root.pendingSave)
        pending[section] = value
        root.pendingSave = pending
        root.statusText = Translation.tr("Saving…")
        root.statusError = false
        if (!saveProc.running)
            root.flushSave()
    }
    function flushSave() {
        if (Object.keys(root.pendingSave).length === 0)
            return
        saveProc.command = ["python3", root.helperPath, "save", "--data", JSON.stringify(root.pendingSave)]
        root.pendingSave = ({})
        saveProc.running = true
    }
    function queueOption(key, value) {
        if (value === root.optionValue(key))
            return
        const pending = Object.assign({}, root.pendingOptions)
        pending[key] = value
        root.pendingOptions = pending
        optionDebounce.restart()
    }
    function resetOption(key) {
        const next = Object.assign({}, root.hyprState.options)
        delete next[key]
        root.save("options", next)
    }
    function refresh() {
        if (!getProc.running)
            getProc.running = true
    }
    function applyData(text) {
        let data = null
        try { data = JSON.parse(text) } catch (e) { data = null }
        if (!data || !data.ok) {
            root.loadFailed = true
            return
        }
        if (root.schema.length === 0)
            root.schema = data.schema
        root.liveValues = data.values ?? {}
        if (Object.keys(root.pendingSave).length === 0 && !saveProc.running)
            root.hyprState = data.state
        root.envDefaults = data.envDefaults ?? []
        root.autostartBuiltin = data.autostartBuiltin ?? []
        root.existingBinds = data.existingBinds ?? []
        root.shellActions = data.shellActions ?? []
        root.xkbLayouts = data.layouts ?? []
        root.builtinRuleCount = data.builtinRuleCount ?? 0
        root.wiring = data.wiring ?? root.wiring
        root.loaded = true
        root.loadFailed = false
        root.valuesRefreshed()
    }

    Component.onCompleted: refresh()

    Timer {
        id: optionDebounce
        interval: 350
        onTriggered: {
            const next = Object.assign({}, root.hyprState.options, root.pendingOptions)
            root.pendingOptions = ({})
            root.save("options", next)
        }
    }
    Timer {
        id: statusClear
        interval: 4000
        onTriggered: if (!root.statusError) root.statusText = ""
    }

    Process {
        id: getProc
        command: ["python3", root.helperPath, "get"]
        stdout: StdioCollector { id: getOut }
        onExited: root.applyData(getOut.text)
    }
    Process {
        id: saveProc
        stdout: StdioCollector { id: saveOut }
        onExited: exitCode => {
            let result = null
            try { result = JSON.parse(saveOut.text) } catch (e) { result = null }
            root.statusError = !result || !result.ok
            root.statusText = result?.message ?? Translation.tr("Could not save Hyprland settings")
            statusClear.restart()
            if (Object.keys(root.pendingSave).length > 0)
                root.flushSave()
            else
                root.refresh()
        }
    }

    SecondaryTabBar {
        Layout.fillWidth: true
        currentIndex: root.currentSubTab
        onCurrentIndexChanged: {
            root.currentSubTab = currentIndex
            root.contentY = 0
        }
        Repeater {
            model: root.tabs
            delegate: SecondaryTabButton {
                required property var modelData
                buttonIcon: modelData.icon
                buttonText: modelData.name
            }
        }
    }

    NoticeBox {
        Layout.fillWidth: true
        visible: root.loaded && !(root.wiring.main && root.wiring.binds && root.wiring.autostart)
        materialIcon: "warning"
        text: Translation.tr("Hyprland isn't loading the settings generated by this page, so some changes won't take effect.")
    }
    NoticeBox {
        Layout.fillWidth: true
        visible: root.loadFailed
        materialIcon: "error"
        text: Translation.tr("Couldn't read the current Hyprland settings.")
    }
    RowLayout {
        Layout.fillWidth: true
        visible: root.statusText.length > 0
        spacing: 8
        MaterialSymbol {
            text: root.statusError ? "error" : (saveProc.running ? "sync" : "check_circle")
            iconSize: 18
            color: root.statusError ? Appearance.colors.colError : Appearance.colors.colPrimary
        }
        StyledText {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            text: root.statusText
            color: root.statusError ? Appearance.colors.colError : Appearance.m3colors.m3onSurfaceVariant
            font.pixelSize: Appearance.font.pixelSize.small
        }
    }

    MaterialLoadingIndicator {
        Layout.alignment: Qt.AlignHCenter
        visible: !root.loaded && !root.loadFailed
        loading: visible
    }

    // Schema-driven option sections for the first two tabs.
    Repeater {
        model: root.loaded ? root.schema : []
        delegate: ContentSection {
            id: optionSection
            required property var modelData
            visible: root.tabs[root.currentSubTab].ids.indexOf(modelData.section) >= 0
            icon: modelData.icon
            title: Translation.tr(modelData.title)
            description: modelData.section === "appearance"
                ? Translation.tr("Blur strength and the border colour follow Personalisation > Theme effects.")
                : ""

            Repeater {
                model: optionSection.modelData.options
                delegate: HyprOptionRow {
                    required property var modelData
                    page: root
                    spec: modelData
                }
            }
        }
    }

    HyprKeybindsSection {
        visible: root.loaded && root.currentSubTab === 1
        page: root
    }

    HyprWindowRulesSection {
        visible: root.loaded && root.currentSubTab === 2
        page: root
    }

    ContentSection {
        visible: root.loaded && root.currentSubTab === 2
        icon: "desktop_windows"
        title: Translation.tr("Displays")
        description: Translation.tr("Resolution, refresh rate, scale and arrangement")

        RippleButtonWithIcon {
            materialIcon: "open_in_new"
            mainText: Translation.tr("Open Displays & power")
            onClicked: root.navigate("display")
        }
    }

    HyprStartupSection {
        visible: root.loaded && root.currentSubTab === 3
        page: root
    }
}

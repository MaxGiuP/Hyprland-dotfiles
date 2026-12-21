import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import QtQuick.Controls.Material as MaterialStyle
import qs.modules.common
import qs.modules.common.widgets
import qs.services

Pane {
    id: root
    padding: 0
    background: null
    // Basic-style native controls use Qt palettes, not Material attached colours.
    palette.window: Appearance.colors.colLayer0
    palette.windowText: Appearance.colors.colOnLayer0
    palette.base: Appearance.colors.colLayer1
    palette.alternateBase: Appearance.colors.colLayer0
    palette.text: Appearance.colors.colOnLayer1
    palette.button: Appearance.colors.colLayer1
    palette.buttonText: Appearance.colors.colOnLayer1
    palette.highlight: Appearance.colors.colPrimary
    palette.highlightedText: Appearance.colors.colOnPrimary
    palette.toolTipBase: Appearance.colors.colLayer1
    palette.toolTipText: Appearance.colors.colOnLayer1
    palette.light: Appearance.colors.colLayer1
    palette.midlight: Appearance.colors.colLayer1
    palette.mid: Appearance.colors.colOutline
    palette.dark: Appearance.colors.colOutline
    palette.shadow: Appearance.colors.colOutline
    palette.placeholderText: Appearance.m3colors.m3onSurfaceVariant
    palette.disabled.text: Appearance.m3colors.m3onSurfaceVariant
    palette.disabled.buttonText: Appearance.m3colors.m3onSurfaceVariant
    palette.disabled.windowText: Appearance.m3colors.m3onSurfaceVariant
    property bool panelActive: true
    property var settingsHost: null
    property int currentSubTab: 0
    readonly property bool active: panelActive && visible
    MaterialStyle.Material.theme: Appearance.m3colors.darkmode ? MaterialStyle.Material.Dark : MaterialStyle.Material.Light
    MaterialStyle.Material.accent: Appearance.colors.colPrimary
    MaterialStyle.Material.background: Appearance.colors.colLayer0
    MaterialStyle.Material.foreground: Appearance.colors.colOnLayer0
    function applySubTab(subTab, sectionId = "") { currentSubTab = subTab; }
    function lines(text) { return text.split("\n").map(s => s.trim()).filter(s => s.length); }
    onActiveChanged: { if (active && FileSearch.enabled) FileSearch.refreshStatus(); }
    ScrollView {
        id: pageScroll
        objectName: "pageScroll"
        anchors.fill: parent
        anchors.margins: 20
        contentWidth: availableWidth
        contentHeight: form.implicitHeight
        clip: true
        ColumnLayout {
            id: form
            width: pageScroll.availableWidth
            spacing: 14
            Label { text: Translation.tr("Scoped file search"); font.pixelSize: 24; font.bold: true }
            Label {
                Layout.fillWidth: true; wrapMode: Text.Wrap
                text: Translation.tr("Off by default. Only directories you explicitly select are indexed, and only when you press Rebuild. There is no whole-home crawl, file watcher or periodic scan. Search and status use a local SQLite index; no network requests.")
            }
            Switch {
                objectName: "enableFileSearch"
                text: Translation.tr("Enable local indexed search")
                checked: FileSearch.enabled
                onClicked: FileSearch.setPreference("enabled", checked)
            }
            Label {
                Layout.fillWidth: true; wrapMode: Text.Wrap
                text: Translation.tr("Privacy: content and filenames are stored unencrypted in a private cache (directory 0700, database 0600). Hidden directories, symlinks, credential/token/password/key filenames, unsupported or oversized files and common secret assignments are skipped. Detection is conservative but cannot identify every secret. Select only public/non-sensitive folders, or use filename-only mode. Disabling stops work and hides results; it does not delete the cache. Remove the index before disabling if you want the stored data removed.")
            }
            Switch {
                objectName: "filenameOnly"
                text: Translation.tr("Filename-only index (no file content)")
                checked: FileSearch.preferences.filenameOnly ?? false
                onClicked: FileSearch.setPreference("filenameOnly", checked)
            }
            Label { text: Translation.tr("Selected directories — one absolute path per line"); font.bold: true; Layout.fillWidth: true; wrapMode: Text.Wrap }
            TextArea {
                id: roots; objectName: "searchRoots"; Layout.fillWidth: true; Layout.preferredHeight: 115
                text: (FileSearch.preferences.roots ?? []).join("\n"); placeholderText: Translation.tr("No directories selected")
                wrapMode: TextEdit.Wrap; Accessible.name: Translation.tr("Selected search directories")
            }
            Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: Translation.tr("Select specific existing non-hidden directories (maximum 20). Home, / and symlink roots are rejected. Paths are passed as arguments, never shell commands.") }
            Label { text: Translation.tr("Additional exclusion globs — one per line"); font.bold: true }
            TextArea {
                id: excludes; objectName: "searchExclusions"; Layout.fillWidth: true; Layout.preferredHeight: 100
                text: (FileSearch.preferences.exclusions ?? []).join("\n"); placeholderText: "*private*\narchive/*"
                wrapMode: TextEdit.Wrap; Accessible.name: Translation.tr("Search exclusion globs")
            }
            Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: Translation.tr("Case-insensitive glob matches apply to basename, relative path and absolute path. Built-in safety exclusions cannot be disabled. Supported UTF-8 text includes txt, md, rst, csv, log, HTML/CSS and common source files; binary, JSON/YAML, env and key files are not indexed.") }
            RowLayout {
                Layout.fillWidth: true
                Label { text: Translation.tr("Maximum files") }
                SpinBox { id: maxFiles; objectName: "indexMaxFiles"; from: 1; to: 20000; value: FileSearch.preferences.maxFiles ?? 5000; editable: true; Accessible.name: Translation.tr("Maximum indexed files") }
            }
            RowLayout {
                Label { text: Translation.tr("Maximum bytes per file") }
                SpinBox { id: maxBytes; objectName: "indexMaxBytes"; from: 1; to: 1048576; value: FileSearch.preferences.maxBytes ?? 262144; editable: true; Accessible.name: Translation.tr("Maximum bytes per indexed file") }
            }
            RippleButton {
                objectName: "saveScope"; text: Translation.tr("Save scope and limits"); enabled: root.active
                onClicked: FileSearch.saveScope(root.lines(roots.text), root.lines(excludes.text), maxFiles.value, maxBytes.value)
            }
            Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: Translation.tr("Scope changes immediately hide old results. Rebuild to apply updates, renames and deletions. Changed or missing files are filtered from results until rebuilt. A rebuild is bounded to 100,000 visited entries / 15 seconds and the file limit. Cancel or timeout keeps the previous completed index; a limit-reaching rebuild replaces it with the bounded subset.") }
            RowLayout {
                Label { text: Translation.tr("Operation timeout (seconds)") }
                SpinBox { objectName: "indexTimeout"; from: 1; to: 120; value: FileSearch.preferences.timeoutSeconds ?? 20; editable: true; Accessible.name: Translation.tr("Index operation timeout in seconds"); onValueModified: FileSearch.setPreference("timeoutSeconds", value) }
            }
            Label { objectName: "indexStatus"; text: FileSearch.status + " · " + FileSearch.indexedCount + Translation.tr(" indexed files"); Layout.fillWidth: true; wrapMode: Text.Wrap }
            Label { text: FileSearch.lastError; visible: text.length > 0; color: Appearance.m3colors.m3error; wrapMode: Text.Wrap; Layout.fillWidth: true; Accessible.role: Accessible.AlertMessage }
            RowLayout {
                BusyIndicator { running: root.active && FileSearch.busy; visible: running; implicitWidth: 32; implicitHeight: 32 }
                RippleButton { objectName: "rebuildIndex"; text: Translation.tr("Rebuild"); enabled: root.active && FileSearch.enabled && !FileSearch.busy; onClicked: FileSearch.rebuild() }
                RippleButton { objectName: "cancelIndex"; text: Translation.tr("Cancel"); enabled: root.active && FileSearch.busy; onClicked: FileSearch.cancel() }
                RippleButton { objectName: "refreshIndexStatus"; text: Translation.tr("Status"); enabled: root.active && FileSearch.enabled && !FileSearch.busy; onClicked: FileSearch.refreshStatus() }
            }
            RippleButton { objectName: "removeIndex"; text: Translation.tr("Remove stored index"); enabled: root.active && FileSearch.enabled && !FileSearch.busy; onClicked: removeDialog.open() }
            Item { Layout.preferredHeight: 20 }
        }
    }
    Dialog {
        palette: root.palette
        MaterialStyle.Material.theme: root.MaterialStyle.Material.theme
        MaterialStyle.Material.background: Appearance.colors.colLayer0
        MaterialStyle.Material.foreground: Appearance.colors.colOnLayer0
        MaterialStyle.Material.accent: Appearance.colors.colPrimary
        id: removeDialog
        anchors.centerIn: parent
        width: Math.min(root.width - 40, 500)
        modal: true
        implicitHeight: 240
        title: Translation.tr("Remove local index?")
        standardButtons: Dialog.Ok | Dialog.Cancel
        contentItem: Label { palette: root.palette; text: Translation.tr("Only the cached index is removed. Your selected files remain untouched. Rebuild to search again."); wrapMode: Text.Wrap }
        onAccepted: FileSearch.clearIndex()
    }
}

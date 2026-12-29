import QtQuick
import QtQuick.Dialogs
import QtQuick.Layouts
import QtQuick.Controls
import QtQuick.Controls.Material as MaterialStyle
import qs.modules.common
import qs.modules.common.functions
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
    function tr(text) { return typeof Translation !== "undefined" ? Translation.tr(text) : text; }
    function lines(text) { return text.split("\n").map(s => s.trim()).filter(s => s.length); }
    onActiveChanged: { if (active && FileSearch.enabled) FileSearch.refreshStatus(); }

    component M3Switch: Switch {
        id: sw
        Layout.fillWidth: true
        implicitHeight: Math.max(32, labelTxt.implicitHeight + 8)
        spacing: 12
        indicator: Rectangle {
            implicitWidth: 46
            implicitHeight: 26
            x: sw.leftPadding
            y: parent.height / 2 - height / 2
            radius: 13
            color: sw.checked ? Appearance.colors.colPrimary : Appearance.colors.colLayer1
            border.width: sw.checked ? 0 : 2
            border.color: Appearance.colors.colOutline

            Rectangle {
                width: sw.checked ? 18 : 14
                height: width
                radius: width / 2
                anchors.verticalCenter: parent.verticalCenter
                x: sw.checked ? parent.width - width - 4 : 6
                color: sw.checked ? Appearance.colors.colOnPrimary : Appearance.colors.colOutline
                Behavior on x { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
            }
        }
        contentItem: Text {
            id: labelTxt
            leftPadding: sw.indicator.width + sw.spacing
            text: sw.text
            font.pixelSize: 14
            font.weight: Font.Medium
            color: Appearance.colors.colOnLayer1
            verticalAlignment: Text.AlignVCenter
            wrapMode: Text.Wrap
        }
    }

    FolderDialog {
        id: addRootDialog
        title: root.tr("Choose folder to index")
        onAccepted: {
            const path = FileUtils.trimFileProtocol(selectedFolder.toString())
            if (path.length)
                roots.addItem(path)
        }
    }

    component M3SpinBox: SpinBox {
        id: sp
        implicitHeight: 38
        implicitWidth: 156
        leftPadding: 40
        rightPadding: 40
        background: Rectangle {
            radius: 12
            color: Appearance.colors.colLayer1
            border.width: sp.activeFocus ? 2 : 1
            border.color: sp.activeFocus ? Appearance.colors.colPrimary : Qt.alpha(Appearance.colors.colOutline, 0.5)
        }
        down.indicator: Rectangle {
            x: 3
            anchors.verticalCenter: parent.verticalCenter
            width: 32
            height: 32
            radius: 9
            color: sp.down.pressed
                ? Appearance.colors.colPrimary
                : (Appearance.colors.colSecondaryContainer ?? Appearance.colors.colLayer0)
            Text {
                anchors.centerIn: parent
                text: "−"
                font.pixelSize: 16
                font.bold: true
                color: sp.down.pressed
                    ? Appearance.colors.colOnPrimary
                    : (Appearance.colors.colOnSecondaryContainer ?? Appearance.colors.colOnLayer1)
            }
        }
        up.indicator: Rectangle {
            x: parent.width - width - 3
            anchors.verticalCenter: parent.verticalCenter
            width: 32
            height: 32
            radius: 9
            color: sp.up.pressed
                ? Appearance.colors.colPrimary
                : (Appearance.colors.colSecondaryContainer ?? Appearance.colors.colLayer0)
            Text {
                anchors.centerIn: parent
                text: "+"
                font.pixelSize: 16
                font.bold: true
                color: sp.up.pressed
                    ? Appearance.colors.colOnPrimary
                    : (Appearance.colors.colOnSecondaryContainer ?? Appearance.colors.colOnLayer1)
            }
        }
    }

    component M3ActionBtn: RippleButton {
        id: actBtn
        property bool primary: false
        implicitHeight: 38
        implicitWidth: btnTxt.implicitWidth + 28
        buttonRadius: 12
        colBackground: primary
            ? Appearance.colors.colPrimary
            : (Appearance.colors.colSecondaryContainer ?? Appearance.colors.colLayer1)
        colBackgroundHover: primary
            ? (Appearance.colors.colPrimaryHover ?? Appearance.colors.colPrimary)
            : (Appearance.colors.colLayer1Hover ?? Appearance.colors.colLayer1)
        Rectangle {
            visible: !actBtn.enabled
            anchors.fill: parent
            radius: 12
            z: -1
            color: Appearance.colors.colLayer1
            border.width: 1
            border.color: Qt.alpha(Appearance.colors.colOutline, 0.35)
        }
        contentItem: Text {
            id: btnTxt
            text: actBtn.text
            font.pixelSize: 14
            font.weight: actBtn.primary ? Font.DemiBold : Font.Medium
            color: !actBtn.enabled
                ? Appearance.colors.colOnLayer1
                : actBtn.primary
                    ? Appearance.colors.colOnPrimary
                    : (Appearance.colors.colOnSecondaryContainer ?? Appearance.colors.colOnLayer1)
            opacity: actBtn.enabled ? 1.0 : 0.65
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
    }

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
            Label { text: root.tr("Scoped file search"); font.pixelSize: 22; font.weight: Font.DemiBold; color: Appearance.colors.colOnLayer0 }
            Label {
                Layout.fillWidth: true; wrapMode: Text.Wrap
                color: Appearance.m3colors.m3onSurfaceVariant
                text: root.tr("Off by default. Only directories you explicitly select are indexed, and only when you press Rebuild. There is no whole-home crawl, file watcher or periodic scan. Search and status use a local SQLite index; no network requests.")
            }
            M3Switch {
                objectName: "enableFileSearch"
                text: root.tr("Enable local indexed search")
                checked: FileSearch.enabled
                onClicked: FileSearch.setPreference("enabled", checked)
            }
            Label {
                Layout.fillWidth: true; wrapMode: Text.Wrap
                color: Appearance.m3colors.m3onSurfaceVariant
                text: root.tr("Privacy: content and filenames are stored unencrypted in a private cache (directory 0700, database 0600). Hidden directories, symlinks, credential/token/password/key filenames, unsupported or oversized files and common secret assignments are skipped. Detection is conservative but cannot identify every secret. Select only public/non-sensitive folders, or use filename-only mode. Disabling stops work and hides results; it does not delete the cache. Remove the index before disabling if you want the stored data removed.")
            }
            M3Switch {
                objectName: "filenameOnly"
                text: root.tr("Filename-only index (no file content)")
                checked: FileSearch.preferences.filenameOnly ?? false
                onClicked: FileSearch.setPreference("filenameOnly", checked)
            }
            Item {
                id: roots
                objectName: "searchRoots"
                visible: false
                width: 0
                height: 0
                property string text: (FileSearch.preferences.roots ?? []).join("\n")
                property var items: root.lines(text)
                function addItem(path) {
                    const list = items.slice()
                    if (list.indexOf(path) < 0) list.push(path)
                    text = list.join("\n")
                }
                function removeItem(index) {
                    const list = items.slice()
                    list.splice(index, 1)
                    text = list.join("\n")
                }
            }
            Item {
                id: excludes
                objectName: "searchExclusions"
                visible: false
                width: 0
                height: 0
                property string text: (FileSearch.preferences.exclusions ?? []).join("\n")
                property var items: root.lines(text)
                function addItem(pattern) {
                    const clean = pattern.trim()
                    if (!clean.length) return
                    const list = items.slice()
                    if (list.indexOf(clean) < 0) list.push(clean)
                    text = list.join("\n")
                }
                function removeItem(index) {
                    const list = items.slice()
                    list.splice(index, 1)
                    text = list.join("\n")
                }
            }
            Label { text: root.tr("Indexed folders"); font.weight: Font.DemiBold; color: Appearance.colors.colOnLayer0; Layout.fillWidth: true; wrapMode: Text.Wrap }
            Label { visible: roots.items.length === 0; color: Appearance.m3colors.m3onSurfaceVariant; text: root.tr("No folders selected yet.") }
            Repeater {
                model: roots.items
                delegate: Rectangle {
                    id: rootRow
                    required property string modelData
                    required property int index
                    Layout.fillWidth: true
                    implicitHeight: rootRowLayout.implicitHeight + 12
                    radius: 10
                    color: Appearance.colors.colLayer2 ?? Appearance.colors.colLayer1
                    RowLayout {
                        id: rootRowLayout
                        anchors { fill: parent; leftMargin: 12; rightMargin: 8; topMargin: 6; bottomMargin: 6 }
                        spacing: 8
                        Label { Layout.fillWidth: true; elide: Text.ElideMiddle; color: Appearance.colors.colOnLayer2 ?? Appearance.colors.colOnLayer1; text: rootRow.modelData }
                        M3ActionBtn { text: root.tr("Remove"); onClicked: roots.removeItem(rootRow.index) }
                    }
                }
            }
            M3ActionBtn { text: root.tr("Add folder…"); onClicked: addRootDialog.open() }
            Label { Layout.fillWidth: true; wrapMode: Text.Wrap; color: Appearance.m3colors.m3onSurfaceVariant; text: root.tr("Choose specific existing non-hidden folders (up to 20). Home, / and symlink roots are rejected.") }

            Label { text: root.tr("Excluded patterns"); font.weight: Font.DemiBold; color: Appearance.colors.colOnLayer0 }
            Label { visible: excludes.items.length === 0; color: Appearance.m3colors.m3onSurfaceVariant; text: root.tr("No extra exclusions.") }
            Repeater {
                model: excludes.items
                delegate: Rectangle {
                    id: exclItemRow
                    required property string modelData
                    required property int index
                    Layout.fillWidth: true
                    implicitHeight: exclItemLayout.implicitHeight + 12
                    radius: 10
                    color: Appearance.colors.colLayer2 ?? Appearance.colors.colLayer1
                    RowLayout {
                        id: exclItemLayout
                        anchors { fill: parent; leftMargin: 12; rightMargin: 8; topMargin: 6; bottomMargin: 6 }
                        spacing: 8
                        Label { Layout.fillWidth: true; elide: Text.ElideMiddle; color: Appearance.colors.colOnLayer2 ?? Appearance.colors.colOnLayer1; text: exclItemRow.modelData }
                        M3ActionBtn { text: root.tr("Remove"); onClicked: excludes.removeItem(exclItemRow.index) }
                    }
                }
            }
            Flow {
                Layout.fillWidth: true
                spacing: 8
                Repeater {
                    model: ["node_modules/*", "*private*", "archive/*", "*.tmp"]
                    delegate: M3ActionBtn {
                        required property string modelData
                        text: "+ " + modelData
                        enabled: excludes.items.indexOf(modelData) < 0
                        onClicked: excludes.addItem(modelData)
                    }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                TextField {
                    id: newExcludeField
                    Layout.fillWidth: true
                    padding: 10
                    font.pixelSize: 14
                    color: Appearance.colors.colOnLayer1
                    placeholderTextColor: Appearance.m3colors.m3onSurfaceVariant
                    placeholderText: root.tr("Add exclusion pattern, e.g. archive/*")
                    background: Rectangle {
                        radius: 12
                        color: Appearance.colors.colLayer1
                        border.width: newExcludeField.activeFocus ? 2 : 1
                        border.color: newExcludeField.activeFocus ? Appearance.colors.colPrimary : Qt.alpha(Appearance.colors.colOutline, 0.5)
                    }
                    onAccepted: {
                        if (text.trim().length) {
                            excludes.addItem(text)
                            text = ""
                        }
                    }
                }
                M3ActionBtn {
                    text: root.tr("Add")
                    enabled: newExcludeField.text.trim().length > 0
                    onClicked: {
                        excludes.addItem(newExcludeField.text)
                        newExcludeField.text = ""
                    }
                }
            }
            Label { Layout.fillWidth: true; wrapMode: Text.Wrap; color: Appearance.m3colors.m3onSurfaceVariant; text: root.tr("Built-in safety exclusions cannot be disabled. Binary, JSON/YAML, env and key files are never indexed.") }
            RowLayout {
                Layout.fillWidth: true
                spacing: 12
                Label { Layout.fillWidth: true; text: root.tr("Maximum files"); color: Appearance.colors.colOnLayer0 }
                M3SpinBox { id: maxFiles; objectName: "indexMaxFiles"; from: 1; to: 20000; value: FileSearch.preferences.maxFiles ?? 5000; editable: true; Accessible.name: root.tr("Maximum indexed files") }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 12
                Label { Layout.fillWidth: true; text: root.tr("Maximum bytes per file"); color: Appearance.colors.colOnLayer0 }
                M3SpinBox { id: maxBytes; objectName: "indexMaxBytes"; from: 1; to: 1048576; value: FileSearch.preferences.maxBytes ?? 262144; editable: true; Accessible.name: root.tr("Maximum bytes per indexed file") }
            }
            M3ActionBtn {
                primary: true
                objectName: "saveScope"; text: root.tr("Save scope and limits"); enabled: root.active
                onClicked: FileSearch.saveScope(root.lines(roots.text), root.lines(excludes.text), maxFiles.value, maxBytes.value)
            }
            Label { Layout.fillWidth: true; wrapMode: Text.Wrap; color: Appearance.m3colors.m3onSurfaceVariant; text: root.tr("Scope changes immediately hide old results. Rebuild to apply updates, renames and deletions. Changed or missing files are filtered from results until rebuilt. A rebuild is bounded to 100,000 visited entries / 15 seconds and the file limit. Cancel or timeout keeps the previous completed index; a limit-reaching rebuild replaces it with the bounded subset.") }
            RowLayout {
                Layout.fillWidth: true
                spacing: 12
                Label { Layout.fillWidth: true; text: root.tr("Operation timeout (seconds)"); color: Appearance.colors.colOnLayer0 }
                M3SpinBox { objectName: "indexTimeout"; from: 1; to: 120; value: FileSearch.preferences.timeoutSeconds ?? 20; editable: true; Accessible.name: root.tr("Index operation timeout in seconds"); onValueModified: FileSearch.setPreference("timeoutSeconds", value) }
            }
            Label { objectName: "indexStatus"; text: FileSearch.status + " · " + FileSearch.indexedCount + root.tr(" indexed files"); color: Appearance.colors.colOnLayer0; font.weight: Font.Medium; Layout.fillWidth: true; wrapMode: Text.Wrap }
            Item {
                id: indexProgressBar
                readonly property bool themeBoundary: true
                visible: root.active && FileSearch.busy
                Layout.fillWidth: true
                implicitHeight: 4
                clip: true
                property real phase: 0
                readonly property bool reduceMotion: Config.options?.accessibility?.reduceMotion ?? false
                readonly property bool animating: visible && (root.Window.window?.visible === true) && !reduceMotion
                NumberAnimation on phase {
                    from: 0; to: 1; duration: 1150; loops: Animation.Infinite
                    running: indexProgressBar.animating
                    easing.type: Easing.InOutCubic
                }
                Rectangle {
                    anchors.fill: parent
                    radius: height / 2
                    color: Qt.alpha(Appearance.colors.colPrimary, 0.18)
                }
                Rectangle {
                    height: parent.height
                    radius: height / 2
                    color: Appearance.colors.colPrimary
                    width: indexProgressBar.reduceMotion
                        ? parent.width * 0.45
                        : parent.width * (0.24 + 0.22 * Math.sin(indexProgressBar.phase * Math.PI))
                    x: indexProgressBar.reduceMotion
                        ? (parent.width - width) / 2
                        : -width + indexProgressBar.phase * (parent.width + width)
                }
            }
            Label { text: FileSearch.lastError; visible: text.length > 0; color: Appearance.m3colors.m3error; wrapMode: Text.Wrap; Layout.fillWidth: true; Accessible.role: Accessible.AlertMessage }
            RowLayout {
                spacing: 8
                BusyIndicator { running: root.active && FileSearch.busy; visible: running; implicitWidth: 32; implicitHeight: 32 }
                M3ActionBtn { primary: true; objectName: "rebuildIndex"; text: root.tr("Rebuild"); enabled: root.active && FileSearch.enabled && !FileSearch.busy; onClicked: FileSearch.rebuild() }
                M3ActionBtn { objectName: "cancelIndex"; text: root.tr("Cancel"); enabled: root.active && FileSearch.busy; onClicked: FileSearch.cancel() }
                M3ActionBtn { objectName: "refreshIndexStatus"; text: root.tr("Status"); enabled: root.active && FileSearch.enabled && !FileSearch.busy; onClicked: FileSearch.refreshStatus() }
            }
            M3ActionBtn { objectName: "removeIndex"; text: root.tr("Remove stored index"); enabled: root.active && FileSearch.enabled && !FileSearch.busy; onClicked: removeDialog.open() }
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
        title: root.tr("Remove local index?")
        standardButtons: Dialog.Ok | Dialog.Cancel
        background: Rectangle {
            radius: 16
            color: Appearance.colors.colLayer1
            border.width: 1
            border.color: Qt.alpha(Appearance.colors.colOutline, 0.5)
        }
        contentItem: Label { palette: root.palette; color: Appearance.colors.colOnLayer1; text: root.tr("Only the cached index is removed. Your selected files remain untouched. Rebuild to search again."); wrapMode: Text.Wrap }
        onAccepted: FileSearch.clearIndex()
    }
}

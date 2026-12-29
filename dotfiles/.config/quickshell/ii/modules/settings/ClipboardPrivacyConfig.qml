import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import QtQuick.Controls.Material as MaterialStyle
import qs.modules.common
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
    readonly property real textScale: Appearance.accessibilityTextScale ?? 1
    readonly property bool reduceMotion: Config.options.accessibility.reduceMotion
    readonly property var filteredEntries: Cliphist.entries.filter(e => e.toLowerCase().includes(search.text.toLowerCase()))
    readonly property var filteredFavourites: ClipboardPrivacy.favourites.filter(e => e.entry.toLowerCase().includes(search.text.toLowerCase()))
    MaterialStyle.Material.theme: Appearance.m3colors.darkmode ? MaterialStyle.Material.Dark : MaterialStyle.Material.Light
    MaterialStyle.Material.accent: Appearance.colors.colPrimary
    MaterialStyle.Material.background: Appearance.colors.colLayer0
    MaterialStyle.Material.foreground: Appearance.colors.colOnLayer0
    function applySubTab(subTab, sectionId = "") { currentSubTab = subTab; }
    function refresh() { ClipboardPrivacy.refresh(); Cliphist.refresh(); }
    function pinFor(entry) { return ClipboardPrivacy.favourites.find(p => p.entry === entry); }
    Component.onCompleted: root.refresh()

    component FieldSurface: Rectangle {
        radius: 12
        color: Appearance.colors.colLayer1
        border.width: parent.activeFocus ? 2 : 1
        border.color: parent.activeFocus ? Appearance.colors.colPrimary : Qt.alpha(Appearance.colors.colOutline, 0.5)
    }

    component M3SpinBox: SpinBox {
        id: sp
        implicitHeight: 38
        implicitWidth: 148
        leftPadding: 38
        rightPadding: 38
        editable: true
        background: Rectangle {
            radius: 12
            color: Appearance.colors.colLayer1
            border.width: sp.activeFocus ? 2 : 1
            border.color: sp.activeFocus ? Appearance.colors.colPrimary : Qt.alpha(Appearance.colors.colOutline, 0.5)
        }
        down.indicator: Rectangle {
            x: 3
            anchors.verticalCenter: parent.verticalCenter
            width: 30
            height: 30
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
            width: 30
            height: 30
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

    ScrollView {
        id: pageScroll
        objectName: "pageScroll"
        anchors.fill: parent
        anchors.margins: root.width < 480 ? 12 : 20
        contentWidth: availableWidth
        clip: true
        ColumnLayout {
            width: pageScroll.availableWidth
            spacing: 10
            RowLayout {
                Layout.fillWidth: true
                SettingsPageLabel { heading: true; text: Translation.tr("Clipboard capture"); Layout.topMargin: 0 }
                BusyIndicator { running: ClipboardPrivacy.busy; visible: running; implicitWidth: 32; implicitHeight: 32 }
                SettingsPageButton { text: Translation.tr("Refresh"); onClicked: root.refresh() }
            }
            Switch {
                id: captureSwitch
                objectName: "pauseCapture"
                Layout.fillWidth: true
                implicitHeight: Math.max(32, switchTxt.implicitHeight + 8)
                spacing: 12
                font.pixelSize: Math.round(15 * root.textScale)
                font.weight: Font.Medium
                text: Translation.tr("Pause new clipboard capture")
                indicator: Rectangle {
                    implicitWidth: 46
                    implicitHeight: 26
                    x: captureSwitch.leftPadding
                    y: parent.height / 2 - height / 2
                    radius: 13
                    color: captureSwitch.checked ? Appearance.colors.colPrimary : Appearance.colors.colLayer1
                    border.width: captureSwitch.checked ? 0 : 2
                    border.color: Appearance.colors.colOutline

                    Rectangle {
                        width: captureSwitch.checked ? 18 : 14
                        height: width
                        radius: width / 2
                        anchors.verticalCenter: parent.verticalCenter
                        x: captureSwitch.checked ? parent.width - width - 4 : 6
                        color: captureSwitch.checked ? Appearance.colors.colOnPrimary : Appearance.colors.colOutline
                        Behavior on x { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                    }
                }
                contentItem: Text {
                    id: switchTxt
                    leftPadding: captureSwitch.mirrored ? 0 : captureSwitch.indicator.width + captureSwitch.spacing
                    rightPadding: captureSwitch.mirrored ? captureSwitch.indicator.width + captureSwitch.spacing : 0
                    text: captureSwitch.text
                    font: captureSwitch.font
                    wrapMode: Text.Wrap
                    verticalAlignment: Text.AlignVCenter
                    color: Appearance.colors.colOnLayer1
                }
                checked: ClipboardPrivacy.preferences.paused ?? false
                onClicked: ClipboardPrivacy.setPreference("paused", checked)
            }
            SettingsPageLabel { color: Appearance.m3colors.m3onSurfaceVariant; text: Translation.tr("Best-effort privacy, not a security boundary. Exclusions use the foreground application at capture time, not the clipboard owner; focus changes can race. Pause/exclusions require the managed --capture watcher. Other clipboard managers, already-stored history and favourites are not cleared. Sensitive MIME hints are honoured when supplied by the watcher.") }
            SettingsPageLabel { color: Appearance.m3colors.m3error; visible: text.length > 0; text: ClipboardPrivacy.lastError; Accessible.role: Accessible.AlertMessage }
            SettingsPageLabel { heading: true; text: Translation.tr("Excluded applications") }
            SettingsPageLabel { color: Appearance.m3colors.m3onSurfaceVariant; text: Translation.tr("Clipboard items copied while these apps are focused are not saved. Unknown foreground apps are also excluded when this list is non-empty.") }
            Item {
                id: patterns
                objectName: "exclusionPatterns"
                visible: false
                width: 0
                height: 0
                property string text: (ClipboardPrivacy.preferences.excludedApps ?? []).join("\n")
                property var items: text.split("\n").map(p => p.trim()).filter(p => p.length)
                function addPattern(pattern) {
                    const clean = pattern.trim()
                    if (!clean.length) return
                    const list = items.slice()
                    if (list.indexOf(clean) < 0) list.push(clean)
                    text = list.join("\n")
                    ClipboardPrivacy.setPreference("excludedApps", list)
                }
                function removePattern(index) {
                    const list = items.slice()
                    list.splice(index, 1)
                    text = list.join("\n")
                    ClipboardPrivacy.setPreference("excludedApps", list)
                }
            }
            SettingsPageLabel {
                visible: patterns.items.length === 0
                color: Appearance.m3colors.m3onSurfaceVariant
                text: Translation.tr("No excluded apps yet.")
            }
            Repeater {
                model: patterns.items
                delegate: Rectangle {
                    id: exclRow
                    required property string modelData
                    required property int index
                    Layout.fillWidth: true
                    implicitHeight: exclContent.implicitHeight + 12
                    radius: 10
                    color: Appearance.colors.colLayer2
                    RowLayout {
                        id: exclContent
                        anchors { fill: parent; leftMargin: 12; rightMargin: 8; topMargin: 6; bottomMargin: 6 }
                        spacing: 8
                        SettingsPageLabel { Layout.fillWidth: true; text: exclRow.modelData }
                        SettingsPageButton {
                            text: Translation.tr("Remove")
                            onClicked: patterns.removePattern(exclRow.index)
                        }
                    }
                }
            }
            Flow {
                Layout.fillWidth: true
                spacing: 8
                Repeater {
                    model: [
                        { label: "KeePassXC", pattern: "*keepass*" },
                        { label: "Bitwarden", pattern: "*bitwarden*" },
                        { label: "1Password", pattern: "*1password*" },
                        { label: Translation.tr("Any password app"), pattern: "*password*" }
                    ]
                    delegate: SettingsPageButton {
                        required property var modelData
                        text: "+ " + modelData.label
                        enabled: patterns.items.indexOf(modelData.pattern) < 0
                        onClicked: patterns.addPattern(modelData.pattern)
                    }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                TextField {
                    id: newExclusionField
                    Layout.fillWidth: true
                    padding: 10
                    font.pixelSize: Math.round(14 * root.textScale)
                    background: FieldSurface {}
                    placeholderText: Translation.tr("Add app name or pattern, e.g. *keepass*")
                    Accessible.name: placeholderText
                    onAccepted: {
                        if (text.trim().length) {
                            patterns.addPattern(text)
                            text = ""
                        }
                    }
                }
                SettingsPageButton {
                    highlighted: true
                    objectName: "saveExclusions"
                    text: newExclusionField.text.trim().length ? Translation.tr("Add") : Translation.tr("Save exclusions")
                    onClicked: {
                        if (newExclusionField.text.trim().length) {
                            patterns.addPattern(newExclusionField.text)
                            newExclusionField.text = ""
                        } else {
                            ClipboardPrivacy.setPreference("excludedApps", patterns.text.split("\n").map(p => p.trim()).filter(p => p.length))
                        }
                    }
                }
            }
            SettingsPageLabel { heading: true; text: Translation.tr("Retention (unpinned history only)") }
            SettingsPageLabel { color: Appearance.m3colors.m3onSurfaceVariant; text: Translation.tr("Zero disables a limit. Age applies only to entries captured by the managed watcher; entries of unknown age are retained. Limits run after capture or when applied below. Favourites are always preserved.") }
            GridLayout {
                Layout.fillWidth: true
                columns: pageScroll.availableWidth < 620 * root.textScale ? 2 : 4
                columnSpacing: 10
                rowSpacing: 8
                SettingsPageLabel { text: Translation.tr("Maximum entries") }
                M3SpinBox { id: maxEntries; objectName: "maxEntries"; from: 0; to: 100000; value: ClipboardPrivacy.preferences.maxEntries ?? 0; Accessible.name: Translation.tr("Maximum unpinned entries") }
                SettingsPageLabel { text: Translation.tr("Age in days") }
                M3SpinBox { id: maxAge; from: 0; to: 36500; value: ClipboardPrivacy.preferences.maxAgeDays ?? 0; Accessible.name: Translation.tr("Maximum age in days") }
            }
            GridLayout {
                Layout.fillWidth: true
                columns: pageScroll.availableWidth < saveLimits.implicitWidth + applyLimits.implicitWidth + wipeHistory.implicitWidth + 2 * columnSpacing ? 1 : 3
                SettingsPageButton { id: saveLimits; highlighted: true; objectName: "saveRetention"; text: Translation.tr("Save limits"); onClicked: { ClipboardPrivacy.setPreference("maxEntries", maxEntries.value); ClipboardPrivacy.setPreference("maxAgeDays", maxAge.value); } }
                SettingsPageButton { id: applyLimits; objectName: "applyRetention"; text: Translation.tr("Apply limits now"); enabled: !ClipboardPrivacy.busy; onClicked: retainDialog.open() }
                SettingsPageButton { id: wipeHistory; objectName: "wipeUnpinned"; text: Translation.tr("Clear unpinned history"); enabled: !ClipboardPrivacy.busy; onClicked: wipeDialog.open() }
            }
            TextField {
                id: search
                Layout.topMargin: 12
                padding: 12
                font.pixelSize: Math.round(14 * root.textScale)
                background: FieldSurface {}
                objectName: "clipboardSearch"
                Layout.fillWidth: true
                placeholderText: Translation.tr("Search history and favourites")
                Accessible.name: placeholderText
            }
            SettingsPageLabel { heading: true; text: Translation.tr("Favourites") }
            SettingsPageLabel { visible: !root.filteredFavourites.length; text: Translation.tr("No matching favourites. Pin an item below to keep it independently of history.") }
            Repeater {
                model: root.filteredFavourites
                delegate: GridLayout {
                    columns: pageScroll.availableWidth < 530 * root.textScale ? 1 : 2
                    id: favouriteRow
                    required property var modelData
                    Layout.fillWidth: true
                    SettingsPageLabel { text: favouriteRow.modelData.entry.replace(/^\d+\t/, ""); wrapMode: Text.WrapAnywhere; maximumLineCount: 3; elide: Text.ElideRight }
                    RowLayout {
                        SettingsPageButton { text: Translation.tr("Copy"); onClicked: ClipboardPrivacy.copyPin(favouriteRow.modelData.key) }
                        SettingsPageButton { objectName: "unpin_" + favouriteRow.modelData.key; text: Translation.tr("Unpin"); onClicked: ClipboardPrivacy.unpin(favouriteRow.modelData.key) }
                    }
                }
            }
            SettingsPageLabel { heading: true; text: Translation.tr("History") }
            SettingsPageLabel { visible: !root.filteredEntries.length; text: Translation.tr("History is empty or no entries match.") }
            Repeater {
                model: root.filteredEntries.slice(0, 200)
                delegate: GridLayout {
                    columns: pageScroll.availableWidth < 530 * root.textScale ? 1 : 2
                    id: historyRow
                    required property var modelData
                    readonly property var pin: root.pinFor(modelData)
                    Layout.fillWidth: true
                    SettingsPageLabel { text: historyRow.modelData.replace(/^\d+\t/, ""); wrapMode: Text.WrapAnywhere; maximumLineCount: 3; elide: Text.ElideRight }
                    RowLayout {
                        SettingsPageButton { text: Translation.tr("Copy"); onClicked: Cliphist.copy(historyRow.modelData) }
                        SettingsPageButton { objectName: "pin_" + historyRow.modelData.split("\t")[0]; text: historyRow.pin ? Translation.tr("Unpin") : Translation.tr("Pin"); onClicked: historyRow.pin ? ClipboardPrivacy.unpin(historyRow.pin.key) : ClipboardPrivacy.pin(historyRow.modelData) }
                        SettingsPageButton { text: Translation.tr("Delete"); enabled: !historyRow.pin; onClicked: ClipboardPrivacy.deleteEntry(historyRow.modelData) }
                    }
                }
            }
            SettingsPageLabel { visible: root.filteredEntries.length > 200; Layout.fillWidth: true; wrapMode: Text.Wrap; text: Translation.tr("Showing the first 200 matches. Narrow the search to find older items.") }
            Item { Layout.preferredHeight: 20 }
        }
    }
    Dialog {
        palette: root.palette
        MaterialStyle.Material.theme: root.MaterialStyle.Material.theme
        MaterialStyle.Material.background: Appearance.colors.colLayer0
        MaterialStyle.Material.foreground: Appearance.colors.colOnLayer0
        MaterialStyle.Material.accent: Appearance.colors.colPrimary
        id: wipeDialog
        anchors.centerIn: parent
        width: Math.min(root.width - 40, 520)
        implicitHeight: 260
        modal: true
        title: Translation.tr("Clear unpinned history?")
        standardButtons: Dialog.Ok | Dialog.Cancel
        background: Rectangle {
            radius: 16
            color: Appearance.colors.colLayer3
            border.width: 1
            border.color: Appearance.colors.colOutlineVariant
        }
        contentItem: Label { palette: root.palette; text: Translation.tr("Unpinned history will be deleted permanently. Pinned content and favourites will be kept."); wrapMode: Text.Wrap }
        onAccepted: ClipboardPrivacy.wipeUnpinned()
        enter: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: root.reduceMotion ? 0 : 150 } }
        exit: Transition { NumberAnimation { property: "opacity"; from: 1; to: 0; duration: root.reduceMotion ? 0 : 150 } }
    }
    Dialog {
        palette: root.palette
        MaterialStyle.Material.theme: root.MaterialStyle.Material.theme
        MaterialStyle.Material.background: Appearance.colors.colLayer0
        MaterialStyle.Material.foreground: Appearance.colors.colOnLayer0
        MaterialStyle.Material.accent: Appearance.colors.colPrimary
        id: retainDialog
        anchors.centerIn: parent
        width: Math.min(root.width - 40, 520)
        implicitHeight: 260
        modal: true
        title: Translation.tr("Apply saved retention limits?")
        standardButtons: Dialog.Ok | Dialog.Cancel
        background: Rectangle {
            radius: 16
            color: Appearance.colors.colLayer3
            border.width: 1
            border.color: Appearance.colors.colOutlineVariant
        }
        contentItem: Label { palette: root.palette; text: Translation.tr("Unpinned entries beyond the saved count/age limits will be permanently deleted. Favourites are kept."); wrapMode: Text.Wrap }
        onAccepted: ClipboardPrivacy.retain()
        enter: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: root.reduceMotion ? 0 : 150 } }
        exit: Transition { NumberAnimation { property: "opacity"; from: 1; to: 0; duration: root.reduceMotion ? 0 : 150 } }
    }
}

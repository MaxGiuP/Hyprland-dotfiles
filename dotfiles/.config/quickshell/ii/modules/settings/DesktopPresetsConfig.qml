import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material as MaterialStyle
import QtQuick.Layouts
import QtQuick.Dialogs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
ContentPage {
    id: root
    // A local palette source keeps native controls independent of host style.
    Control {
        id: nativePalette
        visible: false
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
    }
    MaterialStyle.Material.theme: Appearance.m3colors.darkmode ? MaterialStyle.Material.Dark : MaterialStyle.Material.Light
    MaterialStyle.Material.accent: Appearance.colors.colPrimary
    MaterialStyle.Material.background: Appearance.colors.colLayer0
    MaterialStyle.Material.foreground: Appearance.colors.colOnLayer0
    property var settingsHost: null
    property bool panelActive: false
    property int currentSubTab: 0
    function applySubTab(index, sectionId) { currentSubTab = 0; }
    forceWidth: true
    baseWidth: 800
    Component.onCompleted: DesktopPresets.load()
    component Field: TextField {
        id: field
        palette: nativePalette.palette
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        implicitHeight: Math.max(42, contentHeight + 16)
        leftPadding: 13
        rightPadding: 13
        font.pixelSize: Math.round(14 * (Appearance.accessibilityTextScale ?? 1))
        selectByMouse: true
        Accessible.name: placeholderText
        background: Rectangle {
            radius: 12
            color: field.palette.base
            border.color: field.activeFocus ? field.palette.highlight : Qt.alpha(field.palette.mid,0.45)
            border.width: field.activeFocus ? 2 : 1
        }
    }
    component Action: SettingsPageButton {
        palette: nativePalette.palette
    }
    component Note: StyledText {
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        wrapMode: Text.Wrap
        textFormat: Text.PlainText
        font.pixelSize: Math.round(14 * (Appearance.accessibilityTextScale ?? 1))
        color: Appearance.m3colors.m3onSurfaceVariant
    }
    component FileRow: GridLayout {
        id: row
        required property bool exporting
        Layout.fillWidth: true
        columns: width < 560 ? 1 : 2
        columnSpacing: 8
        rowSpacing: 6
        Field {
            id: filePath
            placeholderText: row.exporting ? Translation.tr("Export to a new absolute .json filename") : Translation.tr("Import local .json filename")
            onAccepted: if (submit.enabled) submit.click()
        }
        RowLayout {
            spacing: 8
            Action {
                text: Translation.tr("Browse")
                onClicked: picker.open()
            }
            Action {
                id: submit
                text: row.exporting ? Translation.tr("Export selected") : Translation.tr("Import")
                enabled: !DesktopPresets.busy && filePath.text.startsWith("/") && (!row.exporting || !!presetPicker.currentText)
                onClicked: {
                    if (row.exporting) DesktopPresets.exportPreset(presetPicker.currentText,filePath.text)
                    else DesktopPresets.importPreset(filePath.text)
                }
            }
        }
        FileDialog {
            id: picker
            fileMode: row.exporting ? FileDialog.SaveFile : FileDialog.OpenFile
            nameFilters: ["JSON (*.json)"]
            defaultSuffix: "json"
            onAccepted: {
                const selected = selectedFile.toString()
                if (selected.startsWith("file:///")) filePath.text = decodeURIComponent(selected.slice(7))
            }
        }
    }

    ContentSection {
        icon: "save"
        title: Translation.tr("Save this desktop")
        Note {
            text: Translation.tr("Save your theme, effects, bar and desktop widgets. Credentials, commands and personal data are excluded.")
        }
        GridLayout {
            Layout.fillWidth: true
            columns: width < 435 ? 1 : 2
            columnSpacing: 8
            Field {
                id: presetName
                placeholderText: Translation.tr("New preset name")
                onAccepted: if (savePreset.enabled) savePreset.click()
            }
            Action {
                id: savePreset
                highlighted: true
                text: Translation.tr("Save current")
                enabled: !DesktopPresets.busy && !!presetName.text.trim()
                onClicked: DesktopPresets.save(presetName.text.trim(),includeWallpaper.checked)
            }
        }
        CheckBox {
            id: includeWallpaper
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            spacing: 10
            palette: nativePalette.palette
            text: Translation.tr("Include current wallpaper basename (image is not exported)")
            indicator: Rectangle {
                implicitWidth: 22
                implicitHeight: 22
                x: includeWallpaper.leftPadding
                y: parent.height / 2 - height / 2
                radius: 6
                color: includeWallpaper.checked ? Appearance.colors.colPrimary : Appearance.colors.colLayer1
                border.width: includeWallpaper.checked ? 0 : 1.5
                border.color: Appearance.colors.colOutline

                Text {
                    visible: includeWallpaper.checked
                    anchors.centerIn: parent
                    text: "✓"
                    font.pixelSize: 14
                    font.bold: true
                    color: Appearance.colors.colOnPrimary
                }
            }
            contentItem: Note {
                leftPadding: includeWallpaper.indicator.width + includeWallpaper.spacing
                text: includeWallpaper.text
                color: includeWallpaper.palette.text
            }
        }
        Note {
            visible: includeWallpaper.checked
            text: Translation.tr("Copy the matching image to Pictures/Wallpapers on the other computer.")
        }
    }
    ContentSection {
        icon: "preview"
        title: Translation.tr("Saved presets")
        GridLayout {
            Layout.fillWidth: true
            columns: width < 480 ? 1 : 2
            columnSpacing: 8
            ComboBox {
                id: presetPicker
                palette: nativePalette.palette
                popup.palette: nativePalette.palette
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                implicitHeight: Math.max(42, contentItem.implicitHeight + 14)
                font.pixelSize: Math.round(14 * (Appearance.accessibilityTextScale ?? 1))
                model: DesktopPresets.names
                displayText: count ? currentText : Translation.tr("No saved presets")
                Accessible.name: Translation.tr("Saved presets")
                background: Rectangle {
                    radius: 12
                    color: presetPicker.palette.base
                    border.width: presetPicker.visualFocus ? 2 : 1
                    border.color: presetPicker.visualFocus ? presetPicker.palette.highlight : Qt.alpha(presetPicker.palette.mid,0.45)
                }
                indicator: Text {
                    x: presetPicker.width - width - 12
                    anchors.verticalCenter: parent.verticalCenter
                    text: "▾"
                    font.pixelSize: 15
                    color: presetPicker.palette.text
                }
                contentItem: Text {
                    leftPadding: 14
                    rightPadding: 32
                    text: presetPicker.displayText
                    font: presetPicker.font
                    color: presetPicker.palette.text
                    verticalAlignment: Text.AlignVCenter
                    elide: Text.ElideRight
                }
                popup.background: Rectangle {
                    radius: 12
                    color: presetPicker.palette.base
                    border.width: 1
                    border.color: Qt.alpha(presetPicker.palette.mid, 0.5)
                }
            }
            RowLayout {
                spacing: 8
                Action {
                    text: Translation.tr("Refresh")
                    enabled: !DesktopPresets.busy
                    onClicked: DesktopPresets.load()
                }
                Action {
                    text: Translation.tr("Preview")
                    highlighted: true
                    enabled: !DesktopPresets.busy && !!presetPicker.currentText
                    onClicked: DesktopPresets.preview(presetPicker.currentText)
                }
            }
        }
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: previewRow.implicitHeight + 24
            radius: Appearance.rounding.small
            color: Appearance.colors.colSecondaryContainer
            visible: DesktopPresets.canRestore
            GridLayout {
                id: previewRow
                columns: width < 480 ? 1 : 2
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
                Note {
                    color: Appearance.colors.colOnSecondaryContainer
                    text: DesktopPresets.previewActive ? Translation.tr("Preview active — previous settings are saved, even if Settings closes.") : Translation.tr("Preset kept — previous settings are still available for undo.")
                }
                RowLayout {
                    spacing: 8
                    Action {
                        text: Translation.tr("Keep")
                        highlighted: true
                        enabled: DesktopPresets.previewActive && !DesktopPresets.busy
                        onClicked: DesktopPresets.keep()
                    }
                    Action {
                        text: DesktopPresets.previewActive ? Translation.tr("Restore") : Translation.tr("Undo")
                        enabled: !DesktopPresets.busy && DesktopPresets.safePaths.length > 0
                        onClicked: DesktopPresets.restore()
                    }
                }
            }
        }
        BusyIndicator { palette: nativePalette.palette; running: DesktopPresets.busy; visible: running; implicitHeight:32; implicitWidth:32 }
        Note { visible: !!text; text: DesktopPresets.status }
        Note { visible: !!text; text: DesktopPresets.error; color: Appearance.m3colors.m3error }
    }
    ContentSection {
        icon: "import_export"
        title: Translation.tr("Import and export")
        Note { text: Translation.tr("Choose a local JSON file. Export creates a new file.") }
        FileRow { exporting: true }
        FileRow { exporting: false }
        Note { text: DesktopPresets.storePath; font.pixelSize: Appearance.font.pixelSize.small }
    }
}

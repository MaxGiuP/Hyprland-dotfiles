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
    property string editingId: ""
    property var draftRoutes: []
    property bool editingStream: false
    readonly property var sinkNames: AudioRouting.sinks.map(s => s.name)
    readonly property real textScale: Appearance.accessibilityTextScale ?? 1
    readonly property bool reduceMotion: Config.options.accessibility.reduceMotion
    MaterialStyle.Material.theme: Appearance.m3colors.darkmode ? MaterialStyle.Material.Dark : MaterialStyle.Material.Light
    MaterialStyle.Material.accent: Appearance.colors.colPrimary
    MaterialStyle.Material.background: Appearance.colors.colLayer0
    MaterialStyle.Material.foreground: Appearance.colors.colOnLayer0
    function applySubTab(subTab, sectionId = "") { currentSubTab = subTab; }
    function editScene(scene) {
        editingId = scene.id; sceneName.text = scene.name;
        sceneOutput.currentIndex = sinkNames.indexOf(scene.output);
        scenePreset.currentIndex = scenePreset.model.indexOf(scene.preset ?? "");
        draftRoutes = JSON.parse(JSON.stringify(scene.routes ?? []));
    }
    function captureScene() {
        editScene({id: "", name: "", output: AudioRouting.defaultSink || sinkNames[0], routes: AudioRouting.streams.filter(s => AudioRouting.stableMatch(s)).map(s => ({match: AudioRouting.stableMatch(s), sink: AudioRouting.sinks.find(o => o.index === s.sink)?.name ?? sinkNames[0], volume: s.percent}))});
    }
    function updateRoute(index, key, value) {
        const copy = JSON.parse(JSON.stringify(draftRoutes)); copy[index][key] = value; draftRoutes = copy;
    }
    function saveEditor() {
        const id = editingId || "scene-" + Date.now();
        if (AudioScenes.save({id: id, name: sceneName.text.trim(), output: sceneOutput.currentText, preset: scenePreset.currentText, routes: draftRoutes})) editingId = id;
    }
    Component.onCompleted: AudioRouting.refresh()
    Timer { interval: 5000; running: root.visible && root.panelActive && !root.editingStream; repeat: true; onTriggered: AudioRouting.refresh() }

    component M3ComboBox: ComboBox {
        id: cb
        Layout.minimumWidth: 0
        implicitHeight: 40
        leftPadding: 14
        rightPadding: 34
        font.pixelSize: Math.round(14 * root.textScale)
        popup.palette: root.palette
        background: Rectangle {
            radius: 12
            color: Appearance.colors.colLayer1
            border.width: cb.visualFocus ? 2 : 1
            border.color: cb.visualFocus ? Appearance.colors.colPrimary : Qt.alpha(Appearance.colors.colOutline, 0.5)
        }
        indicator: Text {
            x: cb.width - width - 12
            anchors.verticalCenter: parent.verticalCenter
            text: "▾"
            font.pixelSize: 15
            color: Appearance.colors.colOnLayer1
        }
        contentItem: Text {
            text: cb.displayText
            font: cb.font
            color: Appearance.colors.colOnLayer1
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
        }
        popup.background: Rectangle {
            radius: 12
            color: Appearance.colors.colLayer1
            border.width: 1
            border.color: Qt.alpha(Appearance.colors.colOutline, 0.5)
        }
    }

    component M3SpinBox: SpinBox {
        id: sp
        implicitHeight: 38
        implicitWidth: 138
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
                SettingsPageLabel { heading: true; text: Translation.tr("Running applications"); Layout.topMargin: 0 }
                BusyIndicator { running: AudioRouting.busy; visible: running; implicitWidth: 32; implicitHeight: 32 }
                SettingsPageButton { text: Translation.tr("Refresh"); onClicked: AudioRouting.refresh() }
            }
            SettingsPageLabel { color: Appearance.m3colors.m3onSurfaceVariant; text: Translation.tr("Move one running application without changing other streams. Scenes save a default output and stable application routes/volumes; only applications running when applied are changed. Refresh after connecting devices.") }
            SettingsPageLabel { color: Appearance.m3colors.m3error; text: AudioRouting.lastError || AudioScenes.lastError; visible: text.length > 0; Accessible.role: Accessible.AlertMessage }
            SettingsPageLabel { visible: !AudioRouting.streams.length; text: Translation.tr("No running audio streams. Start playing audio, then refresh.") }
            Repeater {
                model: AudioRouting.streams
                delegate: Pane {
                    id: streamRow
                    required property var modelData
                    Layout.fillWidth: true
                    padding: 12
                    background: Rectangle { radius: 14; color: Appearance.colors.colLayer0; border.color: Qt.alpha(Appearance.colors.colOutline, 0.45) }
                    contentItem: ColumnLayout {
                        spacing: 8
                        GridLayout {
                            Layout.fillWidth: true
                            columns: width < 500 * root.textScale ? 1 : 2
                            SettingsPageLabel { text: streamRow.modelData.label; font.weight: Font.DemiBold }
                            SettingsPageButton {
                                objectName: "remember_" + streamRow.modelData.index
                                text: Translation.tr("Remember output and volume")
                                enabled: !AudioRouting.busy && !!AudioRouting.stableMatch(streamRow.modelData) && streamOutput.currentIndex >= 0
                                onClicked: AudioScenes.setRule(AudioRouting.stableMatch(streamRow.modelData),
                                    root.sinkNames[streamOutput.currentIndex], streamVolume.value, streamRow.modelData.label)
                            }
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            M3ComboBox {
                                id: streamOutput
                                popup.onVisibleChanged: root.editingStream = popup.visible
                                objectName: "streamOutput_" + streamRow.modelData.index
                                Layout.fillWidth: true
                                model: AudioRouting.sinks.map(s => s.description || s.name)
                                currentIndex: AudioRouting.sinks.findIndex(s => s.index === streamRow.modelData.sink)
                                Accessible.name: Translation.tr("Output for ") + streamRow.modelData.label
                                onActivated: index => AudioRouting.route(streamRow.modelData.index, root.sinkNames[index])
                            }
                            M3SpinBox {
                                id: streamVolume
                                objectName: "streamVolume_" + streamRow.modelData.index
                                from: 0; to: 154; value: streamRow.modelData.percent
                                Accessible.name: Translation.tr("Application volume percent")
                                onValueModified: AudioRouting.volume(streamRow.modelData.index, value)
                            }
                            SettingsPageLabel { Layout.fillWidth: false; text: "%" }
                        }
                    }
                }
            }
            SettingsPageLabel { heading: true; visible: AudioScenes.appRules.length > 0; text: Translation.tr("Remembered applications") }
            Repeater {
                model: AudioScenes.appRules
                delegate: RowLayout {
                    id: savedApp
                    required property var modelData
                    Layout.fillWidth: true
                    SettingsPageLabel {
                        text: savedApp.modelData.label + "  ·  " + savedApp.modelData.volume + "%  ·  "
                            + (AudioRouting.sinks.find(o => o.name === savedApp.modelData.sink)?.description || savedApp.modelData.sink)
                    }
                    SettingsPageButton {
                        text: Translation.tr("Forget")
                        onClicked: AudioScenes.setRule(savedApp.modelData.match, "", 0, "")
                    }
                }
            }
            SettingsPageLabel { heading: true; text: Translation.tr("Saved scenes") }
            Repeater {
                model: AudioScenes.scenes
                delegate: GridLayout {
                    columns: pageScroll.availableWidth < 530 * root.textScale ? 1 : 2
                    id: savedRow
                    required property var modelData
                    Layout.fillWidth: true
                    SettingsPageLabel { text: savedRow.modelData.name + (AudioScenes.lastScene === savedRow.modelData.id ? Translation.tr(" · Last applied") : "") }
                    RowLayout {
                        SettingsPageButton { highlighted: true; objectName: "apply_" + savedRow.modelData.id; text: Translation.tr("Apply"); enabled: !AudioRouting.busy; onClicked: AudioScenes.apply(savedRow.modelData.id) }
                        SettingsPageButton { text: Translation.tr("Edit"); enabled: !!savedRow.modelData.output; onClicked: root.editScene(savedRow.modelData) }
                        SettingsPageButton { text: Translation.tr("Reset / remove"); enabled: !!savedRow.modelData.output; onClicked: AudioScenes.remove(savedRow.modelData.id) }
                    }
                }
            }
            SettingsPageButton { Layout.topMargin: 6; objectName: "captureScene"; text: Translation.tr("New scene from running applications"); enabled: root.sinkNames.length > 0; onClicked: root.captureScene() }
            Pane {
                Layout.fillWidth: true
                padding: 14
                background: Rectangle { radius: 14; color: Appearance.colors.colLayer0; border.color: Qt.alpha(Appearance.colors.colOutline, 0.45) }
                contentItem: ColumnLayout {
                    spacing: 10
                    SettingsPageLabel { heading: true; Layout.topMargin: 0; text: root.editingId ? Translation.tr("Edit scene") : Translation.tr("Create scene") }
                    TextField {
                        id: sceneName
                        objectName: "sceneName"
                        Layout.fillWidth: true
                        implicitHeight: 42
                        leftPadding: 13
                        rightPadding: 13
                        color: Appearance.colors.colOnLayer1
                        placeholderTextColor: Appearance.m3colors.m3onSurfaceVariant
                        selectionColor: Appearance.colors.colPrimary
                        selectedTextColor: Appearance.colors.colOnPrimary
                        font.pixelSize: Math.round(14 * root.textScale)
                        placeholderText: Translation.tr("Scene name")
                        Accessible.name: placeholderText
                        background: Rectangle {
                            radius: 12
                            color: Appearance.colors.colLayer1
                            border.width: sceneName.activeFocus ? 2 : 1
                            border.color: sceneName.activeFocus ? Appearance.colors.colPrimary : Qt.alpha(Appearance.colors.colOutline, 0.5)
                        }
                    }
                    SettingsPageLabel { text: Translation.tr("Default output") }
                    M3ComboBox { id: sceneOutput; objectName: "sceneOutput"; Layout.fillWidth: true; model: root.sinkNames; Accessible.name: Translation.tr("Scene default output") }
                    SettingsPageLabel { text: Translation.tr("Effects preset (optional)") }
                    M3ComboBox { id: scenePreset; Layout.fillWidth: true; model: [""].concat(AudioRouting.effects.presets ?? []); enabled: AudioRouting.effects.available; Accessible.name: Translation.tr("Scene effects preset") }
                    Repeater {
                        model: root.draftRoutes
                        delegate: ColumnLayout {
                            id: draftRow
                            required property int index
                            required property var modelData
                            Layout.fillWidth: true
                            SettingsPageLabel { text: Object.values(draftRow.modelData.match).join(" / ") }
                            GridLayout {
                                Layout.fillWidth: true
                                columns: width < 500 * root.textScale ? 1 : 3
                                columnSpacing: 8
                                M3ComboBox { Layout.fillWidth: true; model: root.sinkNames; currentIndex: root.sinkNames.indexOf(draftRow.modelData.sink); Accessible.name: Translation.tr("Saved application output"); onActivated: root.updateRoute(draftRow.index, "sink", currentText) }
                                M3SpinBox { from: 0; to: 154; value: draftRow.modelData.volume ?? 100; Accessible.name: Translation.tr("Saved volume percent"); onValueModified: root.updateRoute(draftRow.index, "volume", value) }
                                SettingsPageButton { text: Translation.tr("Remove route"); onClicked: root.draftRoutes = root.draftRoutes.filter((r,i) => i !== draftRow.index) }
                            }
                        }
                    }
                    SettingsPageButton { highlighted: true; objectName: "saveScene"; text: Translation.tr("Save scene"); enabled: sceneName.text.trim().length > 0 && sceneOutput.currentIndex >= 0; onClicked: root.saveEditor() }
                }
            }
            SettingsPageLabel { heading: true; text: Translation.tr("Device profiles") }
            Repeater {
                model: AudioRouting.cards
                delegate: ColumnLayout {
                    id: cardRow
                    required property var modelData
                    readonly property var profiles: Array.isArray(modelData.profiles) ? modelData.profiles : Object.entries(modelData.profiles ?? {}).map(([name,p]) => Object.assign({name: name},p))
                    readonly property var availableProfiles: profiles.filter(p => p.available !== "no").map(p => p.name)
                    Layout.fillWidth: true
                    SettingsPageLabel { text: cardRow.modelData.name }
                    M3ComboBox { objectName: "profile_" + cardRow.modelData.name; Layout.fillWidth: true; model: cardRow.availableProfiles; currentIndex: model.indexOf(typeof cardRow.modelData.active_profile === "object" ? cardRow.modelData.active_profile.name : cardRow.modelData.active_profile); Accessible.name: Translation.tr("Device profile"); onActivated: AudioRouting.profile(cardRow.modelData.name,currentText) }
                }
            }
            SettingsPageLabel { heading: true; text: Translation.tr("EasyEffects") }
            SettingsPageLabel { Layout.fillWidth: true; wrapMode: Text.Wrap; text: !AudioRouting.effects.available ? Translation.tr("Unavailable: install EasyEffects to enable output presets.") : !(AudioRouting.effects.presets ?? []).length ? Translation.tr("No output presets found. Save an output preset in EasyEffects first.") : Translation.tr("Preset readback: ") + (AudioRouting.effects.currentPreset ?? Translation.tr("unavailable — applying will report an unverified result")) }
            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                M3ComboBox { id: effectPreset; Layout.fillWidth: true; model: AudioRouting.effects.presets ?? []; enabled: AudioRouting.effects.available; Accessible.name: Translation.tr("EasyEffects output preset") }
                SettingsPageButton { highlighted: true; objectName: "applyEffects"; text: Translation.tr("Load preset"); enabled: AudioRouting.effects.available && effectPreset.currentIndex >= 0 && !AudioRouting.busy; onClicked: AudioRouting.preset(effectPreset.currentText) }
            }
            Item { Layout.preferredHeight: 20 }
        }
    }
}

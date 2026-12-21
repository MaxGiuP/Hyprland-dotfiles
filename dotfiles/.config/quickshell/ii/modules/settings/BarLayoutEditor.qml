import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets
ContentPage {
    id: root
    property var settingsHost: null
    property bool panelActive: false
    property int currentSubTab: 0
    function applySubTab(index, sectionId) { currentSubTab = 0; }
    forceWidth: true
    property string targetScreen: ""
    property var draft: BarLayouts.starter()
    property string selectedModule: "clock"
    readonly property var laneLabels: ({
        left: Translation.tr("Left"), center: Translation.tr("Center"), right: Translation.tr("Right")
    })
    readonly property var moduleLabels: ({
        sidebar: Translation.tr("Sidebar"), media: Translation.tr("Media"),
        activeWindow: Translation.tr("Active window"), resources: Translation.tr("Resources"),
        workspaces: Translation.tr("Workspaces"), utilities: Translation.tr("Utilities"),
        battery: Translation.tr("Battery"), clock: Translation.tr("Clock"), weather: Translation.tr("Weather"),
        tray: Translation.tr("System tray"), network: Translation.tr("Network"), volume: Translation.tr("Volume"),
        notifications: Translation.tr("Notifications"), keyboard: Translation.tr("Keyboard")
    })
    function reload() { draft = BarLayouts.effective(targetScreen) || BarLayouts.starter(); }
    function move(id, lane, index) {
        try { draft = BarLayouts.move(draft,id,lane,index); } catch(e) { BarLayouts.error = String(e); }
    }
    Component.onCompleted: reload()
    ContentSection {
        icon: "view_quilt"
        title: Translation.tr("Visual bar layout")
        StyledText { Layout.fillWidth: true; wrapMode: Text.WordWrap; text: Translation.tr("Drag modules between three lanes or use the arrows. Changes apply only when saved. Reset restores the untouched rich legacy bar; monitor reset inherits the global layout. Horizontal bars only.") }
        ComboBox {
            Layout.fillWidth: true
            model: [{name:Translation.tr("Global / all monitors"),value:""}].concat(Quickshell.screens.map(s => ({name:s.name,value:s.name})))
            textRole: "name"
            onActivated: { root.targetScreen = model[currentIndex].value; root.reload(); }
        }
        Repeater {
            model: ["left","center","right"]
            delegate: Rectangle {
                id: lane
                required property string modelData
                Layout.fillWidth: true
                implicitHeight: laneContent.implicitHeight + 20
                radius: Appearance.rounding.small
                color: laneDrop.containsDrag ? Appearance.colors.colSecondaryContainer : Appearance.colors.colLayer1
                border.color: Appearance.colors.colOutlineVariant
                border.width: 1
                DropArea {
                    id: laneDrop
                    anchors.fill: parent
                    keys: ["bar-module"]
                    onDropped: drop => { root.move(drop.source.moduleId,lane.modelData,root.draft[lane.modelData].length); drop.acceptProposedAction(); }
                }
                ColumnLayout {
                    id: laneContent
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10 }
                    StyledText { text: root.laneLabels[lane.modelData]; font.bold: true }
                    Flow {
                        Layout.fillWidth: true
                        spacing: 6
                        Repeater {
                            model: root.draft[lane.modelData]
                            delegate: Rectangle {
                                id: chip
                                required property string modelData
                                required property int index
                                property string moduleId: modelData
                                readonly property string moduleLabel: root.moduleLabels[moduleId] ?? moduleId
                                width: chipRow.implicitWidth + 12
                                height: 40
                                radius: 8
                                color: Appearance.colors.colSecondaryContainer
                                // Drag a root-level proxy, not a Flow child: moving
                                // the child changes Flow height and shifts drop lanes.
                                Rectangle {
                                    id: dragProxy
                                    parent: root
                                    z: 1000
                                    width: chip.width; height: chip.height
                                    radius: chip.radius; color: chip.color; opacity: 0.8
                                    visible: dragMouse.drag.active
                                    Drag.active: dragMouse.drag.active
                                    Drag.source: chip
                                    Drag.keys: ["bar-module"]
                                    Drag.hotSpot.x: 10
                                    Drag.hotSpot.y: height/2
                                    Text { anchors.centerIn: parent; text: chip.moduleLabel; color: Appearance.colors.colOnSecondaryContainer }
                                }
                                DropArea {
                                    anchors.fill: parent
                                    keys: ["bar-module"]
                                    // The moving chip must not catch its own drop.
                                    onEntered: drag => { if (drag.source === chip) drag.accepted = false; }
                                    onDropped: drop => { root.move(drop.source.moduleId,lane.modelData,chip.index); drop.acceptProposedAction(); }
                                }
                                RowLayout {
                                    id: chipRow
                                    anchors.centerIn: parent
                                    spacing: 0
                                    StyledText { text: "⠿ " + chip.moduleLabel; color: Appearance.colors.colOnSecondaryContainer }
                                    ToolButton { text: "‹"; Accessible.name: Translation.tr("Move earlier"); onClicked: root.move(chip.moduleId,lane.modelData,Math.max(0,chip.index-1)) }
                                    ToolButton { text: "›"; Accessible.name: Translation.tr("Move later"); onClicked: root.move(chip.moduleId,lane.modelData,chip.index+1) }
                                    ToolButton { text: "×"; Accessible.name: Translation.tr("Remove module"); onClicked: root.draft = BarLayouts.remove(root.draft,chip.moduleId) }
                                }
                                MouseArea {
                                    id: dragMouse
                                    width: Math.max(20,chip.width-120); height: parent.height
                                    cursorShape: Qt.OpenHandCursor
                                    preventStealing: true
                                    drag.target: dragProxy
                                    onPressed: {
                                        const p=chip.mapToItem(root,0,0);
                                        dragProxy.x=p.x; dragProxy.y=p.y;
                                        dragProxy.Drag.hotSpot.x=mouseX;
                                        dragProxy.Drag.hotSpot.y=mouseY;
                                    }
                                    onReleased: dragProxy.Drag.drop()
                                }
                            }
                        }
                    }
                    RowLayout {
                        ComboBox {
                            id: modulePicker
                            model: BarLayouts.availableModules.map(id => ({ id, label: root.moduleLabels[id] ?? id }))
                            textRole: "label"
                            valueRole: "id"
                            Layout.fillWidth: true
                        }
                        Button { text: Translation.tr("Add here"); onClicked: root.move(modulePicker.currentValue,lane.modelData,root.draft[lane.modelData].length) }
                    }
                }
            }
        }
        RowLayout {
            StyledText { text: Translation.tr("Font / module scale") }
            Slider { from: 0.75; to: 1.35; stepSize: 0.05; value: root.draft.fontScale; Layout.fillWidth: true; onMoved: { let d=JSON.parse(JSON.stringify(root.draft)); d.fontScale=value; root.draft=d; } }
            StyledText { text: root.draft.fontScale.toFixed(2) }
        }
        RowLayout {
            StyledText { text: Translation.tr("Module spacing") }
            SpinBox { from: 0; to: 24; value: root.draft.spacing; onValueModified: { let d=JSON.parse(JSON.stringify(root.draft)); d.spacing=value; root.draft=d; } }
        }
        RowLayout {
            Button { text: Translation.tr("Save layout"); onClicked: BarLayouts.save(root.targetScreen,root.draft) }
            Button { text: Translation.tr("Discard draft"); onClicked: root.reload() }
            Button { text: Translation.tr("Reset / inherit"); onClicked: { BarLayouts.reset(root.targetScreen); root.reload(); } }
        }
        StyledText { Layout.fillWidth: true; wrapMode: Text.WordWrap; visible: text.length>0; text: BarLayouts.error; color: Appearance.m3colors.m3error }
    }
}

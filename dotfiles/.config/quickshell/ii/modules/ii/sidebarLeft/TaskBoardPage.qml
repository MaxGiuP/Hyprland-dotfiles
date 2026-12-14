import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets

ScrollView {
    id: root

    function focusActiveItem() {
        capture.forceActiveFocus();
    }

    objectName: "taskBoardPage"
    clip: true
    contentWidth: availableWidth
    readonly property bool stacked: availableWidth < 600

    ColumnLayout {
        width: root.availableWidth
        spacing: 8

        RowLayout {
            Layout.margins: 12
            Layout.fillWidth: true

            ToolbarTextField {
                Material.containerStyle: Material.Filled
                topPadding: 20
                bottomPadding: 6
                color: Appearance.m3colors.m3onSurface
                placeholderTextColor: Appearance.m3colors.m3onSurfaceVariant
                selectionColor: Appearance.colors.colPrimary
                selectedTextColor: Appearance.colors.colOnPrimary
                background: Rectangle {
                    color: Appearance.m3colors.m3surfaceContainerHighest
                    radius: Appearance.rounding.normal
                    border.width: capture.activeFocus ? 2 : 0
                    border.color: Appearance.colors.colPrimary
                }
                id: capture

                Layout.fillHeight: false
                Layout.minimumWidth: 0
                implicitHeight: 52
                objectName: "taskCapture"
                Layout.fillWidth: true
                placeholderText: Translation.tr("Add a task…")
                onAccepted: add.clicked()
            }

            SidebarActionButton {
                id: add
                actionStyle: "filled"
                iconName: "add"
                iconOnly: root.availableWidth < 385
                objectName: "addTask"
                buttonText: Translation.tr("Add")
                onClicked: if (TaskBoard.addTask(capture.text)) capture.clear()
            }
        }

        JevTaskCheck {
            id: check
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            Layout.fillWidth: true
            draftText: capture.text
        }

        StyledText {
            text: Translation.tr(TaskBoard.error || UnifiedAgenda.mutationError)
            visible: text.length > 0
            wrapMode: Text.Wrap
            Layout.fillWidth: true
            color: Appearance.colors.colPrimary
        }

        GridLayout {
            Layout.fillWidth: true
            Layout.margins: 12
            columns: root.stacked ? 1 : 3
            uniformCellWidths: true
            columnSpacing: 10
            rowSpacing: 10

            Repeater {
                model: [{
                    "id": "todo",
                    "label": Translation.tr("To do")
                }, {
                    "id": "doing",
                    "label": Translation.tr("Doing")
                }, {
                    "id": "done",
                    "label": Translation.tr("Done")
                }]

                delegate: Rectangle {
                    id: laneColumn

                    required property var modelData

                    Layout.fillWidth: true
                    objectName: "lane_" + modelData.id
                    readonly property var cards: TaskBoard.cards.filter(card => TaskBoard.lane(card) === modelData.id)
                    Layout.minimumWidth: 0
                    Layout.preferredHeight: root.stacked
                        ? Math.max(92, Math.min(Math.max(300, root.availableHeight - 380), laneContent.implicitHeight + 60))
                        : Math.max(240, root.availableHeight - 112 - (check.visible ? check.implicitHeight + 8 : 0))
                    color: drop.containsDrag ? Appearance.colors.colLayer2Hover : Appearance.colors.colLayer2
                    radius: Appearance.rounding.small

                    DropArea {
                        id: drop

                        objectName: "drop_" + laneColumn.modelData.id
                        anchors.fill: parent
                        keys: ["hermes-task"]
                        onDropped: (event) => {
                            if (TaskBoard.move(event.source.taskKey, laneColumn.modelData.id))
                                event.acceptProposedAction();

                        }
                    }

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 12

                        RowLayout {
                            Layout.fillWidth: true
                            StyledText {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: laneColumn.modelData.label
                                color: Appearance.m3colors.m3onSurface
                                font.weight: Font.DemiBold
                                elide: Text.ElideRight
                            }
                            Rectangle {
                                implicitHeight: 24
                                implicitWidth: Math.max(26, count.implicitWidth + 12)
                                radius: 12
                                color: Appearance.colors.colSecondaryContainer
                                StyledText {
                                    id: count
                                    objectName: "laneCount_" + laneColumn.modelData.id
                                    anchors.centerIn: parent
                                    color: Appearance.colors.colOnSecondaryContainer
                                    text: laneColumn.cards.length
                                    font.pixelSize: 13
                                    font.weight: Font.Medium
                                }
                            }
                        }

                        ScrollView {
                            id: laneScroll

                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            contentWidth: availableWidth

                            Column {
                                id: laneContent
                                width: laneScroll.availableWidth
                                spacing: 6

                                Repeater {
                                    model: laneColumn.cards

                                    delegate: Item {
                                        id: holder

                                        required property var modelData

                                        width: laneScroll.availableWidth
                                        height: cardBody.implicitHeight

                                        Rectangle {
                                            id: cardBody

                                            property string taskKey: holder.modelData.key

                                            objectName: "card_" + holder.modelData.key
                                            width: holder.width
                                            implicitHeight: cardContent.implicitHeight + 14
                                            color: Appearance.colors.colLayer3
                                            radius: Appearance.rounding.small
                                            z: mouse.drag.active ? 100 : 0
                                            Drag.active: mouse.drag.active
                                            Drag.source: cardBody
                                            Drag.keys: ["hermes-task"]
                                            Drag.hotSpot.x: width / 2
                                            Drag.hotSpot.y: 15

                                            // Lift the real Drag.source above both clipped ScrollViews.
                                            // ParentChange preserves scene coordinates and restores the holder.
                                            states: State {
                                                when: mouse.drag.active
                                                ParentChange { target: cardBody; parent: root.Window.window.contentItem }
                                            }

                                            MouseArea {
                                                id: mouse

                                                objectName: "drag_" + holder.modelData.key
                                                anchors.fill: parent
                                                enabled: !holder.modelData.remote || (!!holder.modelData.writable && !holder.modelData.readOnly)
                                                drag.target: cardBody
                                                onReleased: {
                                                    cardBody.Drag.drop();
                                                    cardBody.x = 0;
                                                    cardBody.y = 0;
                                                }
                                                onCanceled: {
                                                    cardBody.x = 0;
                                                    cardBody.y = 0;
                                                }
                                            }

                                            ColumnLayout {
                                                id: cardContent

                                                anchors.left: parent.left
                                                anchors.right: parent.right
                                                anchors.top: parent.top
                                                anchors.margins: 7

                                                StyledText {
                                                    text: holder.modelData.title
                                                    textFormat: Text.PlainText
                                                    Layout.fillWidth: true
                                                    wrapMode: Text.Wrap
                                                    color: Appearance.m3colors.m3onSurface
                                                }

                                                StyledText {
                                                    visible: !!holder.modelData.remote
                                                    text: holder.modelData.readOnly || !holder.modelData.writable ? Translation.tr("Read only") : Translation.tr("Synced task")
                                                    font.pixelSize: 10
                                                    color: Appearance.m3colors.m3onSurfaceVariant
                                                    Layout.fillWidth: true
                                                    wrapMode: Text.Wrap
                                                }

                                                StyledComboBox {
                                                    buttonRadius: 8
                                                    objectName: "laneSelect_" + holder.modelData.key
                                                    Layout.fillWidth: true
                                                    model: [Translation.tr("To do"), Translation.tr("Doing"), Translation.tr("Done")]
                                                    currentIndex: ["todo", "doing", "done"].indexOf(TaskBoard.lane(holder.modelData))
                                                    enabled: !holder.modelData.remote || (!!holder.modelData.writable && !holder.modelData.readOnly)
                                                    onActivated: (index) => {
                                                        return TaskBoard.move(holder.modelData.key, ["todo", "doing", "done"][index]);
                                                    }
                                                }

                                            }

                                        }

                                    }

                                }

                                StyledText {
                                    visible: laneColumn.cards.length === 0
                                    text: Translation.tr("No tasks")
                                    color: Appearance.m3colors.m3onSurfaceVariant
                                }

                            }

                        }

                    }

                }

            }

        }

    }

}

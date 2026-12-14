import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import "../sidebarRight/calendar/agenda_dates.js" as AgendaDates

ColumnLayout {
    id: root
    objectName: "taskBoardPage"
    spacing: 6
    property string currentTab: "board"
    property var selectedEvent: null
    readonly property bool stacked: scroll.availableWidth < 600
    readonly property int completed: TaskBoard.cards.filter(card => card.done).length
    readonly property var tabs: [
        {name:"board", label:Translation.tr("Board"), icon:"view_kanban"},
        {name:"activity", label:Translation.tr("Activity"), icon:"history"},
        {name:"events", label:Translation.tr("Events"), icon:"event"}
    ]
    readonly property var lanes: [
        {name:"todo", label:Translation.tr("To do")},
        {name:"doing", label:Translation.tr("Doing")},
        {name:"done", label:Translation.tr("Done")}
    ]
    property date now: new Date()
    Timer { interval: 60000; running: root.visible; repeat: true; onTriggered: root.now = new Date() }

    function focusActiveItem() {
        if (currentTab !== "board") tabButtons.itemAt(tabs.findIndex(tab => tab.name === currentTab))?.forceActiveFocus();
        else if (editor.visible) editor.focusTitle();
        else capture.forceActiveFocus();
    }
    function showTab(name, item) {
        if (!tabs.some(tab => tab.name === name)) return false;
        selectedEvent = item ?? null;
        currentTab = name;
        scroll.contentItem.contentY = 0;
        return true;
    }
    function editTask(card) {
        showTab("board");
        editor.begin(card, capture.text);
    }
    function dateLabel(card) {
        if (!card.dueAt) return "";
        const overdue = !card.done && (card.dateOnly
            ? AgendaDates.utcCalendarDay(card.dueAt) < AgendaDates.localCalendarDay(root.now)
            : card.dueAt < root.now.getTime());
        const due = AgendaDates.displayDate(card.dueAt, card.dateOnly);
        const dateFormat = due.getFullYear() === now.getFullYear() ? "ddd d MMM" : "ddd d MMM yyyy";
        return (overdue ? Translation.tr("Overdue: %1") : Translation.tr("Due: %1"))
            .arg(due.toLocaleString(Translation.locale, card.dateOnly ? dateFormat : dateFormat + " HH:mm"));
    }

    GridLayout {
        Layout.fillWidth: true
        Layout.margins: 10
        Layout.bottomMargin: 0
        columns: 3
        uniformCellWidths: true
        columnSpacing: 4
        Repeater {
            id: tabButtons
            model: root.tabs
            delegate: SidebarActionButton {
                required property var modelData
                objectName: "taskTab_" + modelData.name
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                horizontalPadding: 4
                buttonText: modelData.label
                actionStyle: "row"
                iconName: root.width > 424 ? modelData.icon : ""
                toggled: root.currentTab === modelData.name
                onClicked: root.showTab(modelData.name)
            }
        }
    }
    SidebarDetail {
        Layout.leftMargin: 12
        Layout.rightMargin: 12
        text: Translation.tr(TaskBoard.error || UnifiedAgenda.mutationError)
        visible: !!text
        color: Appearance.colors.colPrimary
    }
    ScrollView {
        id: scroll
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.minimumHeight: 0
        clip: true
        padding: 12
        contentWidth: availableWidth

        ColumnLayout {
            width: scroll.availableWidth
            spacing: 10

            Loader {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                visible: active
                active: root.currentTab !== "board"
                sourceComponent: TaskTimeline {
                    events: root.currentTab === "events"
                    now: root.now
                    selectedEvent: root.selectedEvent
                    onSelectEvent: event => root.selectedEvent = event
                    onEditTask: card => root.editTask(card)
                }
            }

            TaskEditor {
                id: editor
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                visible: editing && root.currentTab === "board"
                onClosed: created => {
                    editing = false;
                    if (created) capture.clear();
                    capture.forceActiveFocus();
                }
            }

            RowLayout {
                visible: root.currentTab === "board" && !editor.visible
                Layout.fillWidth: true
                spacing: 4
                ToolbarTextField {
                    id: capture
                    objectName: "taskCapture"
                    Layout.fillHeight: false
                    Layout.minimumWidth: 0
                    Layout.fillWidth: true
                    implicitHeight: 48
                    Material.containerStyle: Material.Filled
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
                    placeholderText: Translation.tr("Add a task…")
                    onAccepted: add.clicked()
                }
                SidebarActionButton {
                    objectName: "newTaskDetails"
                    iconOnly: true
                    iconName: "edit_calendar"
                    actionStyle: "tonal"
                    buttonText: Translation.tr("Add notes and a due date")
                    onClicked: root.editTask(null)
                }
                SidebarActionButton {
                    id: add
                    objectName: "addTask"
                    actionStyle: "filled"
                    iconName: "add"
                    iconOnly: root.width < 420
                    buttonText: Translation.tr("Add")
                    onClicked: if (TaskBoard.addTask(capture.text)) capture.clear()
                }
            }
            JevTaskCheck {
                id: check
                Layout.fillWidth: true
                draftText: capture.visible ? capture.text : ""
            }
            RowLayout {
                visible: root.currentTab === "board" && !editor.visible && TaskBoard.cards.length > 0
                Layout.fillWidth: true
                spacing: 12
                SidebarDetail {
                    Layout.fillWidth: false
                    text: Translation.tr("%1 of %2 done").arg(root.completed).arg(TaskBoard.cards.length)
                }
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 6
                    radius: 3
                    color: Appearance.colors.colLayer3
                    Rectangle {
                        height: parent.height
                        width: parent.width * root.completed / Math.max(1, TaskBoard.cards.length)
                        radius: 3
                        color: Appearance.colors.colPrimary
                    }
                }
            }
            GridLayout {
                visible: root.currentTab === "board" && !editor.visible
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                columns: root.stacked ? 1 : 3
                uniformCellWidths: true
                columnSpacing: 10
                rowSpacing: 10

                Repeater {
                    model: root.lanes
                    delegate: Rectangle {
                        id: laneColumn
                        required property var modelData
                        objectName: "lane_" + modelData.name
                        readonly property var cards: TaskBoard.cards.filter(card => TaskBoard.lane(card) === modelData.name)
                            .sort((a,b) => modelData.name === "done" ? (b.updatedAt || 0) - (a.updatedAt || 0)
                                : AgendaDates.sortTime(a.dueAt, a.dateOnly) - AgendaDates.sortTime(b.dueAt, b.dateOnly))
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        Layout.alignment: Qt.AlignTop
                        Layout.preferredHeight: root.stacked
                            ? Math.max(84, laneContent.implicitHeight + 56)
                            : Math.max(232, scroll.availableHeight - 100 - (check.visible ? check.implicitHeight + 10 : 0))
                        color: drop.containsDrag ? Appearance.colors.colLayer2Hover : Appearance.colors.colLayer2
                        radius: Appearance.rounding.normal

                        DropArea {
                            id: drop
                            objectName: "drop_" + laneColumn.modelData.name
                            anchors.fill: parent
                            keys: ["hermes-task"]
                            onDropped: event => {
                                if (TaskBoard.move(event.source.taskKey, laneColumn.modelData.name))
                                    event.acceptProposedAction();
                            }
                        }

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 8
                            spacing: 8
                            RowLayout {
                                Layout.leftMargin: 4
                                Layout.rightMargin: 4
                                Layout.fillWidth: true
                                SidebarSectionTitle { text: laneColumn.modelData.label }
                                Rectangle {
                                    implicitHeight: 24
                                    implicitWidth: Math.max(26, count.implicitWidth + 12)
                                    radius: 12
                                    color: Appearance.colors.colSecondaryContainer
                                    StyledText {
                                        id: count
                                        objectName: "laneCount_" + laneColumn.modelData.name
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
                                Layout.minimumHeight: 0
                                clip: true
                                contentWidth: availableWidth
                                Binding { target: laneScroll.contentItem; property: "interactive"; value: !root.stacked }
                                Column {
                                    id: laneContent
                                    width: laneScroll.availableWidth
                                    spacing: 6
                                    Repeater {
                                        model: laneColumn.cards
                                        delegate: Item {
                                            id: holder
                                            required property var modelData
                                            readonly property bool writable: !modelData.remote ||
                                                (!!modelData.writable && !modelData.readOnly && !UnifiedAgenda.mutationBusy)
                                            width: laneScroll.availableWidth
                                            height: cardBody.implicitHeight
                                            Rectangle {
                                                id: cardBody
                                                property string taskKey: holder.modelData.key
                                                objectName: "card_" + taskKey
                                                width: holder.width
                                                implicitHeight: cardContent.implicitHeight + 12
                                                color: Appearance.colors.colLayer3
                                                radius: Appearance.rounding.small
                                                z: mouse.drag.active ? 100 : 0
                                                Drag.active: mouse.drag.active
                                                Drag.source: cardBody
                                                Drag.keys: ["hermes-task"]
                                                Drag.hotSpot.x: width / 2
                                                Drag.hotSpot.y: 15

                                                // Lift the drag source out of the clipped scroll views.
                                                states: State {
                                                    when: mouse.drag.active
                                                    ParentChange { target: cardBody; parent: root.Window.window.contentItem }
                                                }

                                                MouseArea {
                                                    id: mouse
                                                    objectName: "drag_" + cardBody.taskKey
                                                    anchors.fill: parent
                                                    enabled: holder.writable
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

                                                GridLayout {
                                                    id: cardContent
                                                    readonly property bool compact: width < 240
                                                    anchors.left: parent.left
                                                    anchors.right: parent.right
                                                    anchors.top: parent.top
                                                    anchors.margins: 6
                                                    columns: compact ? 2 : 3
                                                    columnSpacing: 4
                                                    rowSpacing: 0
                                                    SidebarActionButton {
                                                        objectName: "toggle_" + cardBody.taskKey
                                                        actionStyle: "text"
                                                        iconOnly: true
                                                        iconName: holder.modelData.done ? "check_circle" : "radio_button_unchecked"
                                                        buttonText: holder.modelData.done ? Translation.tr("Reopen") : Translation.tr("Mark as done")
                                                        enabled: holder.writable
                                                        onClicked: TaskBoard.move(cardBody.taskKey, holder.modelData.done ? "todo" : "done")
                                                    }
                                                    ColumnLayout {
                                                        Layout.fillWidth: true
                                                        Layout.minimumWidth: 0
                                                        Layout.topMargin: 4
                                                        Layout.bottomMargin: 4
                                                        spacing: 3
                                                        SidebarSectionTitle {
                                                            text: holder.modelData.title
                                                            textFormat: Text.PlainText
                                                            wrapMode: Text.Wrap
                                                            font.strikeout: !!holder.modelData.done
                                                            font.weight: Font.Medium
                                                        }
                                                        SidebarDetail {
                                                            visible: !!text
                                                            text: holder.modelData.description || ""
                                                            maximumLineCount: 3
                                                            elide: Text.ElideRight
                                                        }
                                                        SidebarDetail {
                                                            visible: !!text
                                                            text: [root.dateLabel(holder.modelData), !holder.modelData.remote ? ""
                                                                : holder.modelData.readOnly || !holder.modelData.writable
                                                                ? Translation.tr("Read only") : Translation.tr("Synced task")].filter(Boolean).join(" · ")
                                                        }
                                                    }
                                                    RowLayout {
                                                        Layout.columnSpan: cardContent.compact ? 2 : 1
                                                        Layout.alignment: Qt.AlignRight
                                                        spacing: 0
                                                        SidebarActionButton {
                                                            objectName: "edit_" + cardBody.taskKey
                                                            visible: !holder.modelData.remote
                                                            actionStyle: "row"
                                                            iconOnly: true
                                                            iconName: "edit"
                                                            buttonText: Translation.tr("Edit task")
                                                            onClicked: root.editTask(holder.modelData)
                                                        }
                                                        ComboBox {
                                                            id: lanePicker
                                                            objectName: "laneSelect_" + cardBody.taskKey
                                                            implicitWidth: 40
                                                            implicitHeight: 40
                                                            padding: 0
                                                            model: root.lanes.map(lane => lane.label)
                                                            currentIndex: root.lanes.findIndex(lane => lane.name === laneColumn.modelData.name)
                                                            enabled: holder.writable
                                                            visible: !holder.modelData.remote || (!!holder.modelData.writable && !holder.modelData.readOnly)
                                                            onActivated: index => TaskBoard.move(cardBody.taskKey, root.lanes[index].name)
                                                            Accessible.name: Translation.tr("Move task")
                                                            ToolTip.text: Accessible.name
                                                            ToolTip.delay: 450
                                                            ToolTip.visible: hovered && !down
                                                            hoverEnabled: true
                                                            wheelEnabled: false
                                                            popup.width: 160
                                                            popup.x: width - popup.width
                                                            indicator: null
                                                            contentItem: MaterialSymbol {
                                                                iconSize: 21
                                                                text: "drive_file_move"
                                                                color: Appearance.colors.colPrimary
                                                                horizontalAlignment: Text.AlignHCenter
                                                                verticalAlignment: Text.AlignVCenter
                                                            }
                                                            background: Rectangle {
                                                                radius: 12
                                                                color: lanePicker.hovered || lanePicker.down ? Appearance.colors.colLayer2Hover : "transparent"
                                                                border.width: lanePicker.visualFocus ? 2 : 0
                                                                border.color: Appearance.colors.colPrimary
                                                            }
                                                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    SidebarDetail {
                                        visible: laneColumn.cards.length === 0
                                        width: parent.width - 8
                                        x: 4
                                        text: Translation.tr("No tasks")
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import "../sidebarRight/calendar/agenda_dates.js" as AgendaDates

ColumnLayout {
    id: root
    objectName: "taskBoardPage"
    spacing: 6
    property alias quickDraft: capture.text
    property string currentTab: "board"
    property var selectedEvent: null
    property bool searchOpen: false
    readonly property string query: search.text.trim().toLowerCase()
    readonly property var results: query ? TaskBoard.cards.filter(card =>
        [card.title, card.description].join(" ").toLowerCase().includes(query)) : TaskBoard.cards
    readonly property color cardFill: Appearance.m3colors.darkmode
        ? Appearance.colors.colLayer2 : Qt.tint(Appearance.colors.colLayer0, "#d9ffffff")
    function focusSearch() {
        searchOpen = true;
        search.forceActiveFocus(Qt.ShortcutFocusReason);
        search.selectAll();
    }
    function closeSearch() {
        searchOpen = false;
        search.clear();
        focusActiveItem();
    }
    Keys.onShortcutOverride: event => {
        if (searchOpen && event.key === Qt.Key_Escape) event.accepted = true;
    }
    Keys.onEscapePressed: event => {
        event.accepted = searchOpen;
        if (searchOpen) closeSearch();
    }
    onQueryChanged: scroll.contentItem.contentY = 0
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
        if (searchOpen) search.forceActiveFocus();
        else if (currentTab !== "board") tabButtons.itemAt(tabs.findIndex(tab => tab.name === currentTab))?.forceActiveFocus();
        else if (editor.visible) editor.focusTitle();
        else capture.forceActiveFocus();
    }
    function showTab(name, item) {
        if (!tabs.some(tab => tab.name === name)) return false;
        if (searchOpen) closeSearch();
        selectedEvent = item ?? null;
        currentTab = name;
        scroll.contentItem.contentY = 0;
        return true;
    }
    function editTask(card) {
        showTab("board");
        editor.begin(card, capture.text);
    }
    // Keep the full board searchable while putting distant deadlines below
    // work that has no fixed date.
    readonly property double later: AgendaDates.dayWindow(now, 30).end
    function taskOrder(card) {
        return card.dueAt ? AgendaDates.sortTime(card.dueAt, card.dateOnly) : later - 1;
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

    RowLayout {
        Layout.fillWidth: true
        Layout.leftMargin: 10
        Layout.rightMargin: 10
        Layout.topMargin: 10
        spacing: 5
        Rectangle {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            implicitHeight: 42
            color: Qt.alpha(Appearance.m3colors.m3outline, 0.12)
            radius: 14
            GridLayout {
                anchors.fill: parent
                anchors.margins: 3
                columns: 3
                uniformCellWidths: true
                columnSpacing: 2
                Repeater {
                    id: tabButtons
                    model: root.tabs
                    delegate: SidebarActionButton {
                        required property var modelData
                        objectName: "taskTab_" + modelData.name
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        implicitHeight: 36
                        horizontalPadding: 2
                        buttonText: modelData.label
                        actionStyle: "row"
                        iconName: root.width > 480 ? modelData.icon : ""
                        toggled: root.currentTab === modelData.name
                        onClicked: root.showTab(modelData.name)
                    }
                }
            }
        }
        SidebarActionButton {
            objectName: "toggleTaskSearch"
            actionStyle: "text"
            iconName: root.searchOpen ? "close" : "search"
            buttonText: root.searchOpen ? Translation.tr("Close") : Translation.tr("Search")
            iconOnly: true
            onClicked: root.searchOpen ? root.closeSearch() : root.focusSearch()
        }
    }
    SidebarInput {
        id: search
        objectName: "taskSearch"
        visible: root.searchOpen
        Layout.leftMargin: 12
        Layout.rightMargin: 12
        iconName: "search"
        placeholderText: root.currentTab === "events" ? Translation.tr("Search events…") : Translation.tr("Search tasks…")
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
                    query: root.query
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
                visible: root.currentTab === "board" && !editor.visible && !root.searchOpen
                Layout.fillWidth: true
                spacing: 6
                SidebarInput {
                    id: capture
                    objectName: "taskCapture"
                    iconName: "add_task"
                    placeholderText: Translation.tr("Add a task…")
                    onAccepted: if (add.enabled) add.clicked()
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
                    enabled: capture.text.trim().length > 0
                    actionStyle: "filled"
                    iconName: "add"
                    iconOnly: root.width < 500
                    buttonText: Translation.tr("Add")
                    onClicked: if (TaskBoard.addTask(capture.text)) capture.clear()
                }
            }
            JevTaskCheck {
                id: check
                Layout.fillWidth: true
                draftText: capture.visible ? capture.text : ""
            }
            SidebarDetail {
                objectName: "noMatchingTasks"
                visible: root.currentTab === "board" && !!root.query && !root.results.length
                text: Translation.tr("No matching tasks")
                horizontalAlignment: Text.AlignHCenter
                Layout.topMargin: 12
            }
            RowLayout {
                visible: root.currentTab === "board" && !editor.visible && !root.query && TaskBoard.cards.length > 0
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
                visible: root.currentTab === "board" && !editor.visible && (!root.query || root.results.length > 0)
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
                        readonly property var cards: root.results.filter(card => TaskBoard.lane(card) === modelData.name)
                            .sort((a,b) => modelData.name === "done" ? (b.updatedAt || 0) - (a.updatedAt || 0)
                                : root.taskOrder(a) - root.taskOrder(b))
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        Layout.alignment: Qt.AlignTop
                        Layout.preferredHeight: root.stacked
                            ? Math.max(68, laneContent.implicitHeight + 40)
                            : Math.max(232, scroll.availableHeight - 100 - (check.visible ? check.implicitHeight + 10 : 0))
                        color: drop.containsDrag ? Appearance.colors.colLayer2Hover : root.stacked ? "transparent" : Appearance.colors.colLayer1
                        readonly property color accent: modelData.name === "doing" ? (Appearance.m3colors.darkmode ? "#edbc82" : "#92550b")
                            : modelData.name === "done" ? (Appearance.m3colors.darkmode ? "#80deba" : "#0d7451") : Appearance.colors.colPrimary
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
                            anchors.margins: root.stacked ? 0 : 8
                            spacing: 8
                            RowLayout {
                                Layout.leftMargin: 4
                                Layout.rightMargin: 4
                                Layout.fillWidth: true
                                spacing: 8
                                MaterialSymbol {
                                    iconSize: 19
                                    color: laneColumn.accent
                                    text: laneColumn.modelData.name === "done" ? "task_alt"
                                        : laneColumn.modelData.name === "doing" ? "pending" : "format_list_bulleted"
                                }
                                SidebarSectionTitle {
                                    text: laneColumn.modelData.label
                                    font.pixelSize: 16
                                }
                                Rectangle {
                                    implicitHeight: 24
                                    implicitWidth: Math.max(26, count.implicitWidth + 12)
                                    radius: 12
                                    color: Qt.alpha(laneColumn.accent, 0.12)
                                    StyledText {
                                        id: count
                                        objectName: "laneCount_" + laneColumn.modelData.name
                                        anchors.centerIn: parent
                                        color: laneColumn.accent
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
                                                color: root.cardFill
                                                radius: 14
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
                                                            color: holder.modelData.done ? Appearance.m3colors.m3onSurfaceVariant : Appearance.m3colors.m3onSurface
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
                                                            font.pixelSize: 12
                                                            text: [root.dateLabel(holder.modelData),
                                                                holder.modelData.remote && (holder.modelData.readOnly || !holder.modelData.writable)
                                                                    ? Translation.tr("Read only") : ""].filter(Boolean).join(" · ")
                                                        }
                                                    }
                                                    RowLayout {
                                                        Layout.columnSpan: cardContent.compact ? 2 : 1
                                                        Layout.alignment: Qt.AlignRight
                                                        spacing: 0
                                                        MaterialSymbol {
                                                            visible: !!holder.modelData.remote
                                                            text: "cloud_done"
                                                            iconSize: 18
                                                            color: Appearance.m3colors.m3onSurfaceVariant
                                                            Accessible.name: Translation.tr("Synced task")
                                                        }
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
                                                            ToolTip {
                                                                id: laneToolTip
                                                                visible: lanePicker.hovered && !lanePicker.down
                                                                delay: 450
                                                                padding: 0
                                                                margins: 6
                                                                implicitWidth: laneTipBg.implicitWidth
                                                                implicitHeight: laneTipBg.implicitHeight
                                                                background: Rectangle {
                                                                    id: laneTipBg
                                                                    implicitWidth: laneTipLabel.implicitWidth + 20
                                                                    implicitHeight: laneTipLabel.implicitHeight + 10
                                                                    radius: Appearance.rounding?.verysmall ?? 8
                                                                    color: {
                                                                        const c = Qt.color(Appearance.colors?.colTooltip ?? "#e2e2e9");
                                                                        return Qt.rgba(c.r, c.g, c.b, 1);
                                                                    }
                                                                }
                                                                contentItem: StyledText {
                                                                    id: laneTipLabel
                                                                    horizontalAlignment: Text.AlignHCenter
                                                                    verticalAlignment: Text.AlignVCenter
                                                                    text: lanePicker.Accessible.name
                                                                    font.pixelSize: Appearance.font?.pixelSize?.smaller ?? 12
                                                                    color: Appearance.colors?.colOnTooltip ?? "#2e3036"
                                                                }
                                                            }
                                                            hoverEnabled: true
                                                            wheelEnabled: false
                                                            popup.width: 160
                                                            popup.x: width - popup.width
                                                            palette.window: Appearance.m3colors.m3surfaceContainerHigh
                                                            palette.windowText: Appearance.m3colors.m3onSurface
                                                            palette.base: Appearance.m3colors.m3surfaceContainerHigh
                                                            palette.text: Appearance.m3colors.m3onSurface
                                                            palette.button: Appearance.m3colors.m3surfaceContainerHighest
                                                            palette.buttonText: Appearance.m3colors.m3onSurface
                                                            palette.highlight: Appearance.m3colors.m3secondaryContainer
                                                            palette.highlightedText: Appearance.m3colors.m3onSecondaryContainer
                                                            popup.background: Rectangle {
                                                                radius: Appearance.rounding.small
                                                                color: Appearance.m3colors.m3surfaceContainerHigh
                                                                border.width: 1
                                                                border.color: Appearance.colors.colOutlineVariant
                                                            }
                                                            delegate: ItemDelegate {
                                                                required property var modelData
                                                                required property int index
                                                                width: lanePicker.popup.width
                                                                highlighted: lanePicker.highlightedIndex === index
                                                                contentItem: StyledText {
                                                                    text: modelData
                                                                    font.pixelSize: Appearance.font.pixelSize.small
                                                                    color: parent.highlighted ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnLayer1
                                                                    elide: Text.ElideRight
                                                                    verticalAlignment: Text.AlignVCenter
                                                                }
                                                                background: Rectangle {
                                                                    radius: Appearance.rounding.verysmall
                                                                    color: parent.highlighted ? Appearance.colors.colSecondaryContainer : "transparent"
                                                                }
                                                            }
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

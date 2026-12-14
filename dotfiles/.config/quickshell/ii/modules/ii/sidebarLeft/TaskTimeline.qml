import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import "../sidebarRight/calendar/agenda_dates.js" as AgendaDates

ColumnLayout {
    id: root
    required property bool events
    property var selectedEvent: null
    required property date now
    property int rangeDays: 30
    property string query: ""
    spacing: 9
    readonly property var entries: {
        const rows = events ? AgendaDates.upcomingEvents(UnifiedAgenda.eventItems, now, rangeDays)
            : TaskBoard.cards.filter(card => !card.remote && card.updatedAt > 0)
                .sort((a, b) => b.updatedAt - a.updatedAt);
        return !query ? rows : rows.filter(row =>
            [row.title, row.description, row.account].join(" ").toLowerCase().includes(query));
    }
    signal selectEvent(var event)
    signal editTask(var task)

    function activityLabel(task) {
        const labels = {
            edited: Translation.tr("Edited"),
            completed: Translation.tr("Completed"),
            started: Translation.tr("Started"),
            paused: Translation.tr("Moved to To do"),
            reopened: Translation.tr("Reopened")
        };
        return labels[task.lastAction] ?? Translation.tr("Created");
    }

    function eventLabel(item) {
        const start = AgendaDates.displayDate(item.timestamp, item.allDay);
        const weekday = start.toLocaleString(Translation.locale, "ddd");
        const label = weekday + " · " + (item.allDay ? Translation.tr("All day") : start.toLocaleString(Translation.locale, "HH:mm"));
        if (item.allDay) return label;
        if (!item.endAt || item.endAt <= item.timestamp) return label;
        const end = new Date(item.endAt);
        return label + " – " + end.toLocaleString(Translation.locale,
            start.toDateString() === end.toDateString() ? "HH:mm" : "ddd d MMM HH:mm");
    }

    RowLayout {
        Layout.fillWidth: true
        SidebarSectionTitle {
            font.pixelSize: 17
            text: root.events ? Translation.tr("Upcoming events") : Translation.tr("Recent changes")
        }
        SidebarActionButton {
            objectName: "refreshEvents"
            visible: root.events
            actionStyle: "text"
            iconOnly: true
            iconName: "refresh"
            enabled: !UnifiedAgenda.loading
            buttonText: Translation.tr("Refresh")
            onClicked: UnifiedAgenda.refresh(true)
        }
        SidebarActionButton {
            visible: root.events
            actionStyle: "tonal"
            iconName: "open_in_new"
            iconOnly: root.width < 362
            buttonText: iconOnly ? Translation.tr("Open QuickMail calendar") : "QuickMail"
            onClicked: UnifiedAgenda.openCalendarApp()
        }
    }
    RowLayout {
        visible: root.events
        Layout.fillWidth: true
        spacing: 6
        Repeater {
            model: [7, 30, 90]
            delegate: SidebarActionButton {
                required property int modelData
                objectName: "eventRange_" + modelData
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                Layout.preferredWidth: 1
                implicitHeight: 36
                horizontalPadding: 4
                actionStyle: "row"
                toggled: root.rangeDays === modelData
                Accessible.role: Accessible.RadioButton
                Accessible.checked: toggled
                buttonText: Translation.tr("%1 days").arg(modelData)
                onClicked: root.rangeDays = modelData
            }
        }
    }
    SidebarDetail {
        visible: root.events && (!!UnifiedAgenda.lastError || !UnifiedAgenda.serviceAvailable)
        text: UnifiedAgenda.loading ? Translation.tr("Syncing…")
            : UnifiedAgenda.lastError || Translation.tr("QuickMail is unavailable.")
    }
    SidebarDetail {
        objectName: "noMatchingTimeline"
        visible: !!root.query && root.entries.length === 0
        horizontalAlignment: Text.AlignHCenter
        text: root.events ? Translation.tr("No matching events") : Translation.tr("No matching tasks")
    }
    Rectangle {
        Layout.fillWidth: true
        visible: !root.query && root.entries.length === 0
        implicitHeight: placeholder.implicitHeight + 32
        color: Appearance.colors.colLayer2
        radius: Appearance.rounding.normal
        ColumnLayout {
            id: placeholder
            anchors.centerIn: parent
            width: parent.width - 24
            spacing: 8
            MaterialSymbol {
                Layout.alignment: Qt.AlignHCenter
                iconSize: 32
                color: Appearance.colors.colPrimary
                text: !root.events ? "history" : UnifiedAgenda.loading ? "sync" : "event_available"
            }
            SidebarDetail {
                horizontalAlignment: Text.AlignHCenter
                text: !root.events ? Translation.tr("Add or complete a task to see your activity.")
                    : UnifiedAgenda.loading ? Translation.tr("Loading events…")
                    : Translation.tr("No events in the next %1 days").arg(root.rangeDays)
            }
            SidebarActionButton {
                Layout.alignment: Qt.AlignHCenter
                visible: root.events && !UnifiedAgenda.loading
                iconName: "date_range"
                buttonText: Translation.tr("Browse calendar")
                onClicked: UnifiedAgenda.openSidebarCalendar()
            }
        }
    }
    SidebarActionButton {
        visible: root.events && !UnifiedAgenda.loading && !UnifiedAgenda.accounts?.length && !root.entries.length && !root.query
        iconName: "manage_accounts"
        buttonText: Translation.tr("Connect a calendar")
        onClicked: UnifiedAgenda.openAccountSettings()
    }

    Repeater {
        model: root.entries
        delegate: Rectangle {
            id: row
            required property var modelData
            required property int index
            objectName: root.events ? "event_" + index : "activity_" + modelData.key
            readonly property bool selected: root.events && !!root.selectedEvent
                && modelData.externalId === root.selectedEvent.externalId
                && modelData.calId === root.selectedEvent.calId
                && modelData.timestamp === root.selectedEvent.timestamp
            readonly property bool linked: root.events && UnifiedAgenda.hasTaskForExternalId("event:" + modelData.externalId)

            Layout.fillWidth: true
            Layout.minimumWidth: 0
            implicitHeight: body.implicitHeight + 16
            color: Appearance.m3colors.darkmode ? Appearance.colors.colLayer2 : Qt.tint(Appearance.colors.colLayer0, "#d9ffffff")
            radius: 16
            border.width: selected ? 1 : 0
            border.color: Appearance.colors.colPrimary

            ColumnLayout {
                id: body
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 8
                spacing: 4
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    SidebarActionButton {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        actionStyle: "row"
                        implicitHeight: headline.implicitHeight + 10
                        buttonText: row.modelData.title
                        horizontalPadding: 6
                        onClicked: {
                            if (root.events) root.selectEvent(row.selected ? null : row.modelData);
                            else root.editTask(row.modelData);
                        }
                        contentItem: RowLayout {
                            id: headline
                            spacing: 12
                            Rectangle {
                                id: dateTile
                                implicitWidth: 48
                                implicitHeight: 52
                                radius: 13
                                color: Qt.alpha(Appearance.colors.colPrimary, 0.10)
                                readonly property date start: root.events
                                    ? AgendaDates.displayDate(row.modelData.timestamp, row.modelData.allDay)
                                    : new Date(row.modelData.updatedAt)
                                Column {
                                    anchors.centerIn: parent
                                    StyledText {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        text: dateTile.start.toLocaleString(Translation.locale, "MMM").toUpperCase()
                                        font.pixelSize: 11
                                        font.weight: Font.DemiBold
                                        color: Appearance.colors.colPrimary
                                    }
                                    StyledText {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        text: dateTile.start.getDate()
                                        font.pixelSize: 20
                                        font.weight: Font.DemiBold
                                        color: Appearance.colors.colPrimary
                                    }
                                }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                spacing: 4
                                SidebarSectionTitle {
                                    text: row.modelData.title
                                    textFormat: Text.PlainText
                                    wrapMode: Text.Wrap
                                }
                                SidebarDetail {
                                    text: root.events ? root.eventLabel(row.modelData)
                                        : root.activityLabel(row.modelData) + " · " +
                                            new Date(row.modelData.updatedAt).toLocaleString(Translation.locale, "HH:mm")
                                }
                            }
                        }
                    }
                    SidebarActionButton {
                        objectName: root.events ? "eventTask_" + row.index : "activityToggle_" + row.modelData.key
                        actionStyle: "text"
                        iconOnly: true
                        iconName: root.events ? row.linked ? "task_alt" : "add_task"
                            : row.modelData.done ? "undo" : "check_circle"
                        buttonText: root.events ? row.linked ? Translation.tr("Task added") : Translation.tr("Add as task")
                            : row.modelData.done ? Translation.tr("Reopen") : Translation.tr("Mark as done")
                        enabled: !row.linked
                        onClicked: {
                            if (!root.events) {
                                TaskBoard.move(row.modelData.key, row.modelData.done ? "todo" : "done");
                                return;
                            }
                            UnifiedAgenda.addEventAsTask(row.modelData);
                        }
                    }
                }
                SidebarDetail {
                    objectName: "eventDetails_" + row.index
                    visible: row.selected
                    Layout.leftMargin: 6
                    Layout.rightMargin: 6
                    text: [row.modelData.account, row.modelData.description].filter(Boolean).join("\n")
                        || Translation.tr("No additional details")
                }
            }
        }
    }
}

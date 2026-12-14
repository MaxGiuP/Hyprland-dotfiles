import ".."
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Item {
    id: root
    property var tabButtonList: [
        {"icon": "event_upcoming", "name": Translation.tr("Agenda")},
        {"name": Translation.tr("Tasks"), "icon": "assignment"},
        {"name": Translation.tr("Mail"), "icon": "mail"}
    ]
    property var remoteEvents: UnifiedAgenda.remoteEvents ?? []
    property string lastError: UnifiedAgenda.mutationError || UnifiedAgenda.lastError
    readonly property bool loading: UnifiedAgenda.loading
    readonly property bool hasAnyData: UnifiedAgenda.agendaItems.length > 0
        || root.remoteEvents.length > 0
        || tasks.all.length > 0
        || UnifiedAgenda.recentMail.length > 0
    property real focusedDayStartMs: UnifiedAgenda.focusedDayStartMs
    property real focusedDayEndMs: UnifiedAgenda.focusedDayEndMs
    property string selectedEventExternalId: UnifiedAgenda.selectedEventExternalId
    property string selectedEventCalId: UnifiedAgenda.selectedEventCalId
    property bool showAllTasks: false
    readonly property bool hasFocusedDay: focusedDayStartMs >= 0 && focusedDayEndMs > focusedDayStartMs

    // A background sync must not switch tabs or replace the user's selection.
    onFocusedDayStartMsChanged: if (focusedDayStartMs >= 0) Qt.callLater(() => tabBar.setCurrentIndex(0))

    SidebarTasks { id: tasks }
    readonly property var sortedTaskList: root.showAllTasks ? tasks.all : tasks.pending

    readonly property var unifiedAgendaList: {
        const items = root.hasFocusedDay
            ? UnifiedAgenda.itemsInRange(root.focusedDayStartMs, root.focusedDayEndMs, false)
            : UnifiedAgenda.agendaItems;
        return items.map(item => ({
            content: item.title,
            title: item.title,
            description: item.description || "",
            dueAt: Number(item.timestamp) || 0,
            endAt: Number(item.endAt) || 0,
            allDay: !!item.allDay,
            done: !!item.done,
            readOnly: item.source === "quickmail-task" ? !tasks.canEditRemote(item) : !!item.readOnly,
            source: item.source,
            kind: item.kind,
            originalIndex: item.originalIndex,
            id: item.id || "",
            externalId: item.externalId || "",
            calId: item.calId || "",
            calendarName: item.account || "",
            account: item.account || "",
            accountId: item.accountId || "",
            provider: item.provider || "QuickMail",
            writable: !!item.writable,
            dateOnly: !!item.dateOnly,
        }));

    }

    readonly property var mailList: UnifiedAgenda.recentMail.map(message => ({
        content: message.title || Translation.tr("Untitled message"),
        title: message.title || Translation.tr("Untitled message"),
        description: message.author ? Translation.tr("From %1").arg(message.author) : "",
        dueAt: Number(message.timestamp) || 0,
        done: !!message.read,
        readOnly: true,
        source: "mail",
        kind: "mail",
        originalIndex: -1,
        externalId: `mail:${message.accountId}:${message.id}`,
        account: message.account || message.provider || "QuickMail",
        mailMessage: message,
    }))

    component AgendaAction: TodoItemActionButton {
        id: actionButton
        required property string symbol
        Accessible.name: tooltipText
        contentItem: MaterialSymbol {
            text: actionButton.symbol
            iconSize: 19
            horizontalAlignment: Text.AlignHCenter
            color: Appearance.colors.colOnLayer1
        }
    }

    Keys.onPressed: (event) => {
        if ((event.key === Qt.Key_PageDown || event.key === Qt.Key_PageUp) && event.modifiers === Qt.NoModifier) {
            if (event.key === Qt.Key_PageDown)
                tabBar.incrementCurrentIndex();
            else if (event.key === Qt.Key_PageUp)
                tabBar.decrementCurrentIndex();
            event.accepted = true;
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        SidebarTabBar {
            id: tabBar
            tabs: root.tabButtonList
            currentIndex: swipeView.currentIndex
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: 4
            spacing: 4

            StyledText {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                elide: Text.ElideRight
                color: Appearance.m3colors.m3onSurfaceVariant
                font.pixelSize: Appearance.font.pixelSize.small
                text: swipeView.currentIndex === 2 ? Translation.tr("Inbox")
                    : swipeView.currentIndex === 1
                        ? (root.showAllTasks ? Translation.tr("All tasks") : Translation.tr("Open tasks"))
                    : root.hasFocusedDay
                        ? new Date(root.focusedDayStartMs).toLocaleDateString(Translation.locale, "ddd d MMM")
                        : Translation.tr("Next 7 days")
            }
            AgendaAction {
                visible: swipeView.currentIndex === 0 && root.hasFocusedDay
                symbol: "date_range"
                tooltipText: Translation.tr("Next 7 days")
                onClicked: UnifiedAgenda.clearFocusedDay()
            }
            AgendaAction {
                visible: swipeView.currentIndex === 1
                symbol: root.showAllTasks ? "filter_alt_off" : "filter_alt"
                tooltipText: root.showAllTasks ? Translation.tr("Open tasks") : Translation.tr("All tasks")
                onClicked: root.showAllTasks = !root.showAllTasks
            }
            AgendaAction {
                visible: swipeView.currentIndex !== 2
                objectName: "agendaNewTask"
                symbol: "add_task"
                tooltipText: Translation.tr("New task")
                onClicked: GlobalStates.openNewTask()
            }
            AgendaAction {
                visible: swipeView.currentIndex !== 1
                symbol: "open_in_new"
                tooltipText: swipeView.currentIndex === 2 ? Translation.tr("Open QuickMail") : Translation.tr("Open QuickMail calendar")
                onClicked: swipeView.currentIndex === 2 ? UnifiedAgenda.openMail() : UnifiedAgenda.openCalendarApp()
            }
            AgendaAction {
                enabled: !root.loading && !UnifiedAgenda.mutationBusy
                symbol: enabled ? "refresh" : "hourglass_top"
                tooltipText: Translation.tr("Refresh QuickMail agenda")
                onClicked: UnifiedAgenda.refresh()
            }
        }

        StyledText {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            visible: root.lastError.length > 0 || UnifiedAgenda.mutationBusy
            text: root.lastError || Translation.tr("Syncing QuickMail task…")
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
            color: root.lastError ? Appearance.colors.colError : Appearance.colors.colSubtext
            font.pixelSize: Appearance.font.pixelSize.smaller
        }

        SwipeView {
            id: swipeView
            Layout.topMargin: 10
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 10
            clip: true
            currentIndex: tabBar.currentIndex
            visible: !root.loading || root.hasAnyData

            TaskList {
                listBottomPadding: 16
                emptyPlaceholderIcon: "event_available"
                emptyPlaceholderText: Translation.tr("Your agenda is clear")
                taskList: root.unifiedAgendaList
                highlightDayStartMs: root.focusedDayStartMs
                highlightDayEndMs: root.focusedDayEndMs
                autoScrollToHighlight: true
                accentHighlightMatches: true
                selectionEnabled: true
                readOnlyActionIcon: "add_task"
                selectedExternalId: root.selectedEventExternalId
                selectedCalId: root.selectedEventCalId
                onItemActivated: item => {
                    if (item.kind === "event")
                        UnifiedAgenda.selectEvent(item);
                }
                onReadOnlyAction: item => tasks.importReadOnlyItem(item)
            }

            TaskList {
                listBottomPadding: 16
                emptyPlaceholderIcon: "assignment"
                emptyPlaceholderText: Translation.tr("No tasks")
                taskList: root.sortedTaskList
                readOnlyActionIcon: "add_task"
                onReadOnlyAction: item => tasks.importReadOnlyItem(item)
            }

            TaskList {
                listBottomPadding: 16
                emptyPlaceholderIcon: "mark_email_read"
                emptyPlaceholderText: Translation.tr("No recent inbox messages")
                taskList: root.mailList
                readOnlyActionIcon: "add_task"
                onReadOnlyAction: item => UnifiedAgenda.addMailAsTask(item.mailMessage)
            }
        }

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
            visible: root.loading && !root.hasAnyData
        }
    }
}

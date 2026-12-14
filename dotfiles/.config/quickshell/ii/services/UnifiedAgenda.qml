pragma Singleton
pragma ComponentBehavior: Bound

import qs
import qs.modules.common
import "../modules/ii/sidebarRight/calendar/agenda_dates.js" as AgendaDates
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    readonly property string bridgeScriptPath: `${Directories.scriptPath}/accounts/fetch-quickmail-snapshot.py`.replace(/file:\/\//, "")
    readonly property string mutationScriptPath: `${Directories.scriptPath}/accounts/mutate-quickmail-task.py`.replace(/file:\/\//, "")
    readonly property string launcherScriptPath: `${Directories.scriptPath}/accounts/open-quickmail.sh`.replace(/file:\/\//, "")
    property list<var> accounts: []
    property list<var> recentMail: []
    property list<var> remoteTasks: []
    property list<var> remoteEvents: []
    property var syncStatus: ({})
    property bool serviceAvailable: false
    property bool syncRequested: false
    property bool refreshQueued: false
    property bool syncQueued: false
    property int agendaWatchRetryAttempt: 0
    property string lastError: ""
    readonly property string mailError: lastError
    property date lastRefresh: new Date(0)
    property real focusedDayStartMs: -1
    property real focusedDayEndMs: -1
    property string selectedEventExternalId: ""
    property string selectedEventCalId: ""
    property var mutationQueue: []
    property var activeMutation: null
    property string mutationError: ""
    readonly property bool loading: snapshotProcess.running
    readonly property bool mutationBusy: mutationProcess.running || !!activeMutation || mutationQueue.length > 0
    readonly property int unreadCount: accounts.reduce((sum, account) => sum + (Number(account.unread) || 0), 0)
    readonly property int openLocalTaskCount: Todo.list.filter(item => !item.done).length
    readonly property int openRemoteTaskCount: remoteTasks.filter(item => !item.done).length
    readonly property var writableTaskDestinations: accounts
        .filter(account => !!account.taskWritable && `${account.id ?? ""}`.length > 0)
        .map(account => ({
            id: `${account.id}`,
            displayName: `${account.provider || "QuickMail"} · ${account.address || account.displayName || account.id}`,
            provider: `${account.provider || "QuickMail"}`,
            icon: `${account.provider || ""}`.toLowerCase().includes("outlook") ? "business_center" : "mail",
            dateOnlyDue: !!account.taskDateOnly || /gmail|google/.test(`${account.provider || ""}`.toLowerCase()),
            remote: true,
        }))

    readonly property int upcomingDays: 7
    property date referenceTime: DateTime.clock.date
    readonly property var openTaskItems: {
        const local = Todo.list
            .map((item, index) => ({
                kind: "task", source: item.source || "local", title: item.title || item.content || "",
                description: item.description || "", timestamp: Number(item.dueAt) || 0,
                done: !!item.done, readOnly: false, originalIndex: index,
                account: item.account || "", externalId: item.externalId || ""
            }))
            .filter(item => !item.done);
        const importedTasks = root.remoteTasks
            .map(item => ({
                kind: "task", source: "quickmail-task", title: item.content || item.title || "",
                description: item.description || "", timestamp: Number(item.dueAt) || 0,
                allDay: !!item.dateOnly, done: !!item.done, readOnly: !!item.readOnly, originalIndex: -1,
                account: item.calendarName || "QuickMail", externalId: item.externalId || item.id || "",
                accountId: item.accountId || "", provider: item.provider || "QuickMail",
                writable: !!item.writable, dateOnly: !!item.dateOnly,
                id: item.id || "", calId: item.calId || ""
            }))
            .filter(item => !item.done && item.title.length > 0);
        return local.concat(importedTasks);
    }

    readonly property var eventItems: root.remoteEvents
        .filter(item => Number.isFinite(AgendaDates.eventStart(item)))
        .map(item => ({
            kind: "event", source: "quickmail-event", title: String(item.title ?? "").trim(),
            description: item.description || "", timestamp: Number(item.startAt) || 0,
            endAt: Number(item.endAt) || 0, allDay: !!item.allDay,
            done: false, readOnly: true, originalIndex: -1,
            account: item.calendarName || "QuickMail", externalId: item.externalId || item.id || "",
            accountId: item.accountId || "", provider: item.provider || "QuickMail",
            writable: !!item.writable, id: item.id || "", calId: item.calId || ""
        }))
        .filter(item => item.title.length > 0 && item.timestamp > 0)

    // Calendar views use appointments only. Dashboard summaries may combine
    // scheduled work and appointments using the separate agendaItems feed.
    readonly property var upcomingEvents: AgendaDates.upcomingEvents(root.eventItems, root.referenceTime, root.upcomingDays)

    function isUpcomingTask(item) {
        const range = AgendaDates.dayWindow(root.referenceTime, root.upcomingDays);
        return AgendaDates.taskIntersectsRange(item, range.start, range.end, true);
    }

    function itemsInRange(start, end, includeUndated, eventStart = start) {
        const tasks = root.openTaskItems.filter(item => AgendaDates.taskIntersectsRange(item, start, end, includeUndated));
        const events = root.eventItems.filter(item => AgendaDates.eventIntersectsRange(item, eventStart, end));
        return tasks.concat(events).sort((a, b) => {
            const aTime = AgendaDates.sortTime(a.timestamp, a.allDay || a.dateOnly);
            const bTime = AgendaDates.sortTime(b.timestamp, b.allDay || b.dateOnly);
            return aTime - bTime || a.title.localeCompare(b.title);
        });
    }

    readonly property var agendaItems: {
        const range = AgendaDates.dayWindow(root.referenceTime, root.upcomingDays);
        return root.itemsInRange(range.start, range.end, true, root.referenceTime.getTime());
    }
    readonly property var todayItems: {
        const range = AgendaDates.dayWindow(root.referenceTime, 1);
        return root.itemsInRange(range.start, range.end, true);
    }

    function refresh(requestSync = true) {
        if (snapshotProcess.running) {
            root.refreshQueued = true;
            root.syncQueued = root.syncQueued || requestSync;
            return;
        }
        root.syncRequested = requestSync === true;
        snapshotProcess.running = true;
    }

    function enqueueMutation(method, payload, action, taskId = "") {
        root.mutationError = "";
        const nextQueue = root.mutationQueue.slice();
        nextQueue.push({
            method: method,
            payload: payload,
            action: action,
            taskId: `${taskId || ""}`,
        });
        root.mutationQueue = nextQueue;
        root.runNextMutation();
        return true;
    }

    function runNextMutation() {
        if (mutationProcess.running || root.activeMutation || root.mutationQueue.length === 0)
            return;
        const nextQueue = root.mutationQueue.slice();
        root.activeMutation = nextQueue.shift();
        root.mutationQueue = nextQueue;
        mutationProcess.command = [
            "python3",
            root.mutationScriptPath,
            root.activeMutation.method,
            JSON.stringify(root.activeMutation.payload),
        ];
        mutationProcess.running = true;
    }

    function createRemoteTask(accountId, title, description = "", dueAt = 0) {
        const cleanAccountId = `${accountId || ""}`.trim();
        const cleanTitle = `${title || ""}`.trim();
        if (cleanAccountId.length === 0) {
            root.mutationError = Translation.tr("No writable QuickMail account is selected");
            return false;
        }
        if (cleanTitle.length === 0)
            return false;
        const dueTimestamp = Math.max(0, parseInt(dueAt) || 0);
        return root.enqueueMutation("task.create", {
            id: "",
            title: cleanTitle,
            description: `${description || ""}`.trim(),
            done: false,
            dueAt: dueTimestamp > 0 ? dueTimestamp : null,
            createdAt: Date.now(),
            source: "quickmail-task",
            externalId: "",
            account: cleanAccountId,
        }, "create");
    }

    function completeRemoteTask(taskId, done) {
        const cleanTaskId = `${taskId || ""}`.trim();
        if (cleanTaskId.length === 0)
            return false;
        return root.enqueueMutation("task.complete", {
            taskId: cleanTaskId,
            done: !!done,
        }, "complete", cleanTaskId);
    }

    function deleteRemoteTask(taskId) {
        const cleanTaskId = `${taskId || ""}`.trim();
        if (cleanTaskId.length === 0)
            return false;
        return root.enqueueMutation("task.delete", {
            taskId: cleanTaskId,
        }, "delete", cleanTaskId);
    }

    function focusDay(dayDate) {
        const start = new Date(dayDate);
        start.setHours(0, 0, 0, 0);
        const end = new Date(start);
        end.setDate(end.getDate() + 1);
        root.focusedDayStartMs = start.getTime();
        root.focusedDayEndMs = end.getTime();
        root.selectedEventExternalId = "";
        root.selectedEventCalId = "";
    }

    function clearFocusedDay() {
        root.focusedDayStartMs = -1;
        root.focusedDayEndMs = -1;
        root.selectedEventExternalId = "";
        root.selectedEventCalId = "";
    }

    function selectEvent(eventItem) {
        const nextExternalId = `${eventItem?.externalId ?? ""}`;
        const nextCalId = `${eventItem?.calId ?? ""}`;
        if (root.selectedEventExternalId === nextExternalId && root.selectedEventCalId === nextCalId) {
            root.selectedEventExternalId = "";
            root.selectedEventCalId = "";
            return;
        }
        root.selectedEventExternalId = nextExternalId;
        root.selectedEventCalId = nextCalId;
    }

    function addMailAsTask(message) {
        const externalId = `mail:${message.accountId}:${message.id}`;
        if (Todo.list.some(item => item.externalId === externalId))
            return;
        Todo.addTask(
            `Reply: ${message.title}`,
            message.author ? `From ${message.author}` : `From ${message.account}`,
            0,
            "mail",
            { externalId, account: message.account }
        );
    }

    function addEventAsTask(eventItem) {
        const externalId = `event:${eventItem.externalId}`;
        if (Todo.list.some(item => item.externalId === externalId))
            return;
        const account = eventItem.account || eventItem.calendarName || "Calendar";
        const timestamp = Number(eventItem.timestamp || eventItem.dueAt) || 0;
        Todo.addTask(eventItem.title, `From ${account}`, timestamp, "calendar", { externalId, account });
    }

    function hasTaskForExternalId(externalId) {
        return Todo.list.some(item => item.externalId === externalId);
    }

    function launch(view) {
        Quickshell.execDetached(["bash", root.launcherScriptPath, view || "mail"]);
    }

    function openMail() { root.launch("show"); }
    function openCompose() { root.launch("compose"); }
    function openCalendarApp() { root.launch("calendar"); }
    function openSidebarCalendar() { GlobalStates.openCalendar(); }
    function openCalendar() { root.openCalendarApp(); }
    function openAccountSettings() { root.launch("accounts"); }

    signal taskMutationFinished(string action, string taskId, bool success, string errorMessage)

    function scheduleAgendaWatchRestart() {
        root.agendaWatchRetryAttempt += 1
        agendaWatchRestart.interval = Math.min(
            60000,
            1000 * Math.pow(2, Math.min(root.agendaWatchRetryAttempt - 1, 6))
        )
        agendaWatchRestart.restart()
    }

    Connections {
        target: GlobalStates
        function onSidebarRightOpenChanged() {
            if (!GlobalStates.sidebarRightOpen)
                root.clearFocusedDay();
        }
    }

    Component.onCompleted: root.refresh(false)

    Timer {
        // The watcher keeps local snapshots current. Remote calendar discovery
        // is comparatively expensive, so perform it periodically and on the
        // existing explicit refresh actions instead of on every shell reload.
        interval: 30 * 60 * 1000
        repeat: true
        running: true
        onTriggered: root.refresh(true)
    }

    Timer {
        id: agendaWatchRefresh
        interval: 150
        repeat: false
        onTriggered: root.refresh(false)
    }

    Timer {
        id: agendaWatchRestart
        interval: 1000
        repeat: false
        onTriggered: {
            if (!agendaWatchProcess.running)
                agendaWatchProcess.running = true;
        }
    }

    Timer {
        id: agendaWatchStable
        interval: 30000
        repeat: false
        onTriggered: root.agendaWatchRetryAttempt = 0
    }

    Process {
        id: agendaWatchProcess
        running: true
        // quickmailctl performs one local socket read here. A single Tokio
        // worker avoids reserving one worker per CPU for this tiny watcher.
        environment: ({ TOKIO_WORKER_THREADS: "1" })
        command: ["python3", root.bridgeScriptPath, "--watch"]

        stdout: SplitParser {
            splitMarker: "\n"
            onRead: line => {
                root.agendaWatchRetryAttempt = 0
                try {
                    const message = JSON.parse(line);
                    if (`${message?.method ?? ""}` === "agenda.changed")
                        agendaWatchRefresh.restart();
                } catch (error) {
                    // A malformed notification must not stop cache polling.
                }
            }
        }

        onRunningChanged: {
            if (running)
                agendaWatchStable.restart()
            else
                agendaWatchStable.stop()
        }
        onExited: root.scheduleAgendaWatchRestart()
    }

    Process {
        id: snapshotProcess
        environment: ({ TOKIO_WORKER_THREADS: "1" })
        command: root.syncRequested
            ? ["python3", root.bridgeScriptPath, "--sync"]
            : ["python3", root.bridgeScriptPath]

        stdout: StdioCollector {
            id: snapshotOutput
            onStreamFinished: {
                try {
                    const payload = JSON.parse(snapshotOutput.text || "{}");
                    const available = !!payload.available;
                    if (available) {
                        root.accounts = payload.accounts ?? [];
                        root.recentMail = payload.messages ?? [];
                        root.remoteTasks = payload.tasks ?? [];
                        root.remoteEvents = payload.events ?? [];
                        root.syncStatus = payload.sync ?? ({});
                        root.lastRefresh = new Date();
                    }
                    root.serviceAvailable = available;
                    root.lastError = payload.error ?? "";
                } catch (error) {
                    root.serviceAvailable = false;
                    root.lastError = `${error}`;
                }
            }
        }

        onExited: {
            const shouldRefresh = root.refreshQueued;
            const shouldSync = root.syncQueued;
            root.syncRequested = false;
            root.refreshQueued = false;
            root.syncQueued = false;
            if (shouldRefresh)
                Qt.callLater(() => root.refresh(shouldSync));
        }
    }

    Timer {
        id: mutationRefreshTimer
        interval: 250
        repeat: false
        onTriggered: {
            if (snapshotProcess.running || mutationProcess.running || root.activeMutation || root.mutationQueue.length > 0)
                mutationRefreshTimer.restart();
            else
                root.refresh(false);
        }
    }

    Process {
        id: mutationProcess
        environment: ({ TOKIO_WORKER_THREADS: "1" })

        stdout: StdioCollector {
            id: mutationOutput
        }
        stderr: StdioCollector {
            id: mutationErrorOutput
        }
        onExited: (exitCode, exitStatus) => {
            const finished = root.activeMutation || ({});
            const success = exitCode === 0;
            let errorMessage = "";
            if (!success) {
                const detail = `${mutationErrorOutput.text || mutationOutput.text || ""}`.trim()
                    || Translation.tr("Unknown QuickMail error");
                errorMessage = Translation.tr("QuickMail task update failed: %1").arg(detail);
                root.mutationError = errorMessage;
            } else {
                root.mutationError = "";
                mutationRefreshTimer.restart();
            }
            root.taskMutationFinished(
                `${finished.action || ""}`,
                `${finished.taskId || ""}`,
                success,
                errorMessage
            );
            root.activeMutation = null;
            Qt.callLater(() => root.runNextMutation());
        }
    }

    IpcHandler {
        target: "quickMail"

        function open(): void { root.openMail(); }
        function show(): void { root.openMail(); }
        function compose(): void { root.openCompose(); }
        function calendar(): void { root.openCalendarApp(); }
        function sidebarCalendar(): void { root.openSidebarCalendar(); }
        function accounts(): void { root.openAccountSettings(); }
        function refresh(): void { root.refresh(true); }
    }
}

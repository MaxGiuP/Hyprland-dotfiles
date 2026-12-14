import QtQuick
import qs.services
import qs.modules.common
import "../calendar/agenda_dates.js" as AgendaDates

// Both right sidebar pages use the same task order and mutation permissions.
// Keep local indices before sorting, and only edit remote rows via QuickMail.
QtObject {
    id: root
    readonly property var all: {
        const local = Todo.list.map((item, index) => Object.assign({}, item, {
            originalIndex: index,
            title: item.title || item.content || "",
            readOnly: false,
            source: item.source || "local"
        }));
        const remote = (UnifiedAgenda.remoteTasks ?? []).map(item => Object.assign({}, item, {
            originalIndex: -1,
            createdAt: item.createdAt || item.entryAt || 0,
            title: item.title || item.content || "",
            readOnly: !root.canEditRemote(item),
            source: "quickmail-task",
            kind: "task"
        }));
        return local.concat(remote).sort((a, b) => {
            if (!!a.done !== !!b.done) return a.done ? 1 : -1;
            if (!a.done) {
                const due = AgendaDates.sortTime(a.dueAt, a.dateOnly) - AgendaDates.sortTime(b.dueAt, b.dateOnly);
                if (due) return due;
            }
            return (Number(b.createdAt) || 0) - (Number(a.createdAt) || 0) || a.title.localeCompare(b.title);
        });
    }
    readonly property var pending: all.filter(item => !item.done)
    readonly property var completed: all.filter(item => item.done)

    function canEditRemote(item) {
        return item.writable === true && item.readOnly === false && String(item.id ?? "").trim().length > 0;
    }

    function importReadOnlyItem(item) {
        if (item.kind === "event") {
            UnifiedAgenda.addEventAsTask(item);
            return;
        }
        const id = item.externalId || item.id;
        if (!id || UnifiedAgenda.hasTaskForExternalId("task:" + id)) return;
        const account = item.calendarName || item.account || "";
        Todo.addTask(item.title || item.content, account ? Translation.tr("From %1").arg(account) : "",
            item.dueAt, "calendar", { externalId: "task:" + id, account });
    }
}

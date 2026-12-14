pragma Singleton
import QtQuick
import Quickshell
import qs.modules.common

// Only lane metadata lives here. Todo and UnifiedAgenda remain task authorities.
Singleton {
    id: root
    property string error: ""
    readonly property var preferences: Config.options?.desktopExpansion?.kanban ?? ({lanes: {}})
    readonly property var cards: Todo.list.map(item => Object.assign({}, item, {
        key: `local:${item.id}`, remote: false
    })).concat(UnifiedAgenda.remoteTasks.map(item => Object.assign({}, item, {
        key: `remote:${item.id}`, title: item.title || item.content || "", remote: true
    })))
    function lane(card) {
        if (card.done) return "done";
        return preferences.lanes?.[card.key] === "doing" ? "doing" : "todo";
    }
    function saveLane(key, value) {
        const lanes = Object.assign({}, preferences.lanes ?? {});
        lanes[key] = value;
        Config.options.desktopExpansion = Object.assign({}, Config.options.desktopExpansion ?? {}, {
            kanban: Object.assign({}, preferences, {lanes: lanes})
        });
    }
    function move(key, destination) {
        error = "";
        if (!["todo", "doing", "done"].includes(destination)) return false;
        const card = cards.find(item => item.key === key);
        if (!card) return false;
        if (lane(card) === destination) return true;
        if (card.remote) {
            if (card.readOnly || !card.writable) { error = Translation.tr("This task is read only"); return false; }
            // Wait for authoritative refreshed remote state; never fake a successful completion.
            if (!!card.done !== (destination === "done")) {
                if (!UnifiedAgenda.completeRemoteTask(card.id, destination === "done")) return false;
            }
        } else {
            const index = Todo.list.findIndex(item => `local:${item.id}` === key);
            if (destination === "done") Todo.markDone(index);
            else Todo.markUnfinished(index, destination === "doing" ? "started" : card.done ? "reopened" : "paused");
        }
        saveLane(key, destination);
        return true;
    }
    function addTask(text, notes = "", dueAt = 0) {
        const title = `${text ?? ""}`.trim();
        if (!title || !Number.isFinite(dueAt) || dueAt < 0) return false;
        error = "";
        Todo.addTask(title, notes, dueAt);
        return true;
    }
    function addNoteText(text) {
        const lines = `${text ?? ""}`.trim().split(/\r?\n/);
        const title = (lines.shift() || "").replace(/^\s*(?:-\s+|\*\s+|\[[ xX]\]\s*)/, "").trim();
        if (!title) return false;
        Todo.addTask(title, lines.join("\n").trim(), 0, "note");
        return true;
    }
    Connections {
        target: UnifiedAgenda
        function onTaskMutationFinished(action, taskId, success, errorMessage) {
            if (action === "complete" && !success) root.error = errorMessage;
        }
    }
}

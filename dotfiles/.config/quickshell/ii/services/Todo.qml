pragma Singleton
pragma ComponentBehavior: Bound

import qs.modules.common
import Quickshell;
import Quickshell.Io;
import QtQuick;

/**
 * Simple to-do list manager.
 * Each item is an object with "title", "description" and "done" properties.
 */
Singleton {
    id: root
    property var filePath: Directories.todoPath
    property var list: []
    
    function normalizeItem(item) {
        const title = `${item?.title ?? item?.content ?? ""}`.trim();
        const description = `${item?.description ?? ""}`.trim();
        const createdAt = Math.max(0, parseInt(item?.createdAt ?? Date.now()) || Date.now());
        return {
            "id": `${item?.id ?? `${createdAt}-${title}`}`,
            "title": title,
            "description": description,
            "content": title,
            "done": !!item?.done,
            "dueAt": Math.max(0, parseInt(item?.dueAt ?? 0) || 0),
            "createdAt": createdAt,
            "updatedAt": Math.max(0, Number(item?.updatedAt ?? item?.createdAt) || 0),
            "lastAction": item?.lastAction || "created",
            "source": `${item?.source ?? "local"}`,
            "externalId": `${item?.externalId ?? ""}`,
            "account": `${item?.account ?? ""}`,
        };
    }
    
    function addItem(item) {
        const normalized = normalizeItem(item);
        if (normalized.title.length === 0) return;
        list.push(normalized)
        // Reassign to trigger onListChanged
        root.list = list.slice(0)
        todoFileView.setText(JSON.stringify(root.list))
    }

    function addTask(title, description = "", dueAt = 0, source = "local", metadata = ({})) {
        const createdAt = Date.now();
        const item = {
            "id": `${createdAt}-${title}`,
            "title": title,
            "description": description,
            "done": false,
            "dueAt": Math.max(0, parseInt(dueAt) || 0),
            "createdAt": createdAt,
            "source": source,
            "externalId": `${metadata?.externalId ?? ""}`,
            "account": `${metadata?.account ?? ""}`,
        }
        addItem(item)
    }

    // Keep the latest change with the task. No separate copies of titles or notes.
    function saveChange(index, fields, action) {
        if (index < 0 || index >= list.length) return false;
        const next = list.slice();
        next[index] = Object.assign({}, next[index], fields, {updatedAt: Date.now(), lastAction: action});
        root.list = next;
        todoFileView.setText(JSON.stringify(root.list));
        return true;
    }

    function updateTask(id, title, description, dueAt) {
        const index = list.findIndex(task => task.id === id);
        const clean = `${title ?? ""}`.trim();
        if (!clean || !Number.isFinite(dueAt) || dueAt < 0) return false;
        return saveChange(index, {
            title: clean, content: clean, description: `${description ?? ""}`.trim(), dueAt
        }, "edited");
    }

    function markDone(index) {
        return saveChange(index, {done: true}, "completed");
    }

    function markUnfinished(index, action = "reopened") {
        return saveChange(index, {done: false}, action);
    }

    function deleteItem(index) {
        if (index >= 0 && index < list.length) {
            list.splice(index, 1)
            // Reassign to trigger onListChanged
            root.list = list.slice(0)
            todoFileView.setText(JSON.stringify(root.list))
        }
    }

    function refresh() {
        todoFileView.reload()
    }

    Component.onCompleted: {
        refresh()
    }

    FileView {
        id: todoFileView
        path: Qt.resolvedUrl(root.filePath)
        onLoaded: {
            const fileContents = todoFileView.text()
            const parsed = JSON.parse(fileContents)
            root.list = Array.isArray(parsed) ? parsed.map(item => root.normalizeItem(item)).filter(item => item.title.length > 0) : []
            console.log("[To Do] File loaded")
        }
        onLoadFailed: (error) => {
            if(error == FileViewError.FileNotFound) {
                console.log("[To Do] File not found, creating new file.")
                root.list = []
                todoFileView.setText(JSON.stringify(root.list))
            } else {
                console.log("[To Do] Error loading file: " + error)
            }
        }
    }
}

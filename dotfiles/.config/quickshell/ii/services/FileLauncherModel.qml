import QtQuick
import qs.services

Item {
    id: root
    property string query: ""
    property var prefixes: []
    property string lastRequest: ""
    readonly property string searchText: {
        const text = query.trim();
        if (text.startsWith("file:")) return text.slice(5).trim();
        if (text.startsWith("window:") || text.startsWith("setting:")) return "";
        if (prefixes.some(prefix => prefix && text.startsWith(prefix))) return "";
        return text.length >= 2 ? text : "";
    }
    readonly property var results: FileSearch.enabled && searchText.length > 0 && lastRequest === searchText ? FileSearch.results : []
    function schedule() {
        debounce.stop();
        lastRequest = "";
        if (!FileSearch.enabled) return;
        // Invalidate earlier asynchronous results immediately, before debounce.
        FileSearch.query("");
        if (searchText.length > 0) debounce.restart();
    }
    onSearchTextChanged: schedule()
    Connections { target: FileSearch; function onEnabledChanged() { root.schedule(); } }
    Timer {
        id: debounce
        interval: 180
        onTriggered: {
            if (!FileSearch.enabled || !root.searchText.length) return;
            root.lastRequest = root.searchText;
            FileSearch.query(root.searchText);
        }
    }
}

import QtQuick

QtObject {
    id: root
    required property var sidebarState
    property string surface: "today"
    property string subpage: ""
    readonly property var surfaces: ["today", "tasks", "news", "tools", "assist"]
    function restore() {
        const saved = sidebarState.leftTab;
        if (["calculator", "translator", "kde-connect"].includes(saved)) {
            open("tools", saved);
        } else if (["agents", "ai"].includes(saved)) {
            open("assist", saved);
        } else {
            select(saved);
        }
    }
    function select(id) {
        open(id, "");
    }
    function open(id, page) {
        surface = surfaces.includes(id) ? id : "today";
        subpage = page;
        const destination = page || surface;
        if (sidebarState.leftTab !== destination) sidebarState.leftTab = destination;
    }
    function back() {
        select(surface);
    }
    function step(delta) {
        select(surfaces[Math.max(0, Math.min(surfaces.length - 1, surfaces.indexOf(surface) + delta))]);
    }
}

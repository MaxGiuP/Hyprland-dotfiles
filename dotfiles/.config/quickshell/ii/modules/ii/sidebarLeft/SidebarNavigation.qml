import QtQuick

QtObject {
    id: root
    required property var sidebarState
    property string surface: "agent"
    property string subpage: ""
    readonly property var surfaces: ["agent", "today", "tasks", "tools"]
    function restore() {
        const saved = sidebarState.leftTab;
        if (["calculator", "translator", "practice", "kde-connect", "finance", "recall"].includes(saved)) {
            open("tools", saved);
        } else if (saved === "news") {
            select("today");
        } else if (["assist", "agents", "ai"].includes(saved)) {
            select("agent");
        } else {
            select(saved);
        }
    }
    Component.onCompleted: {
        if (sidebarState && sidebarState.leftTab !== undefined)
            restore();
    }
    function select(id) {
        open(id, "");
    }
    function open(id, page) {
        surface = surfaces.includes(id) ? id : "agent";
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

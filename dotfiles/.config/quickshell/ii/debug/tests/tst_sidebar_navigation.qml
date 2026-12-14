import QtQuick
import QtTest
import "../../modules/ii/sidebarLeft" as Sidebar

TestCase {
    name: "SidebarNavigation"

    QtObject {
        id: savedState
        property string leftTab: "today"
    }

    Component {
        id: navigationComponent
        Sidebar.SidebarNavigation {}
    }

    function init() {
        savedState.leftTab = "today";
    }

    function navigation() {
        return createTemporaryObject(navigationComponent, null, { sidebarState: savedState });
    }

    function test_reopeningRestoresSelectedPage_data() {
        return [
            { tag: "calculator", surface: "tools", page: "calculator" },
            { tag: "translator", surface: "tools", page: "translator" },
            { tag: "kde-connect", surface: "tools", page: "kde-connect" },
            { tag: "agent desk", surface: "assist", page: "agents" },
            { tag: "ai workspace", surface: "assist", page: "ai" }
        ];
    }

    function test_reopeningRestoresSelectedPage(data) {
        navigation().open(data.surface, data.page);
        compare(savedState.leftTab, data.page);

        const reopened = navigation();
        reopened.restore();
        compare(reopened.surface, data.surface);
        compare(reopened.subpage, data.page);
        compare(savedState.leftTab, data.page);
    }

    function test_newsAndKeyboardOrder() {
        const nav = navigation();
        nav.select("tasks");
        nav.step(1);
        compare(nav.surface, "news");
        const restored = navigation();
        restored.restore();
        compare(restored.surface, "news");
        restored.step(1);
        compare(restored.surface, "tools");
        restored.step(1);
        compare(restored.surface, "assist");
        restored.step(1);
        compare(restored.surface, "assist");
    }

    function test_backAndSwitchClearSelectedPage() {
        const sidebar = navigation();
        sidebar.open("tools", "calculator");
        sidebar.back();
        compare(savedState.leftTab, "tools");
        compare(sidebar.subpage, "");

        sidebar.open("tools", "calculator");
        sidebar.select("tasks");
        compare(savedState.leftTab, "tasks");

        const reopened = navigation();
        reopened.restore();
        compare(reopened.surface, "tasks");
        compare(reopened.subpage, "");
    }

    function test_restoreTopLevelPageClearsPreviousSubpage() {
        const sidebar = navigation();
        sidebar.open("tools", "calculator");
        savedState.leftTab = "tools";
        sidebar.restore();
        compare(sidebar.surface, "tools");
        compare(sidebar.subpage, "");
    }
}

"""Exercise keyboard, mouse, focus and geometry of the actual sidebar inputs."""
import os
import subprocess
import tempfile
from pathlib import Path

from sidebar_left_layout import create_fixture

TESTS = '''import QtQuick
import QtTest
import qs
import qs.services
import qs.modules.common
import "modules/ii/sidebarLeft"

Item {
    width: 750
    height: 850
    QtObject {
        id: scope
        property bool panelActive: true
        property bool extend: false
        property bool pin: false
        property bool detach: false
    }
    Item {
        id: panel
        width: 460
        height: 780
        SidebarLeftContent { id: sidebar; scopeRoot: scope }
    }
    SidebarFeedField {
        id: feed
        objectName: "feed"
        width: 250
        y: 790
    }
    TestCase {
        name: "SidebarFields"
        when: windowShown
        function get(name) {
            const item = findChild(sidebar, name)
            verify(!!item, "Missing " + name)
            return item
        }
        function page(name) {
            sidebar.selectSurface(name)
            tryCompare(get("sidebarPageLoader"), "status", Loader.Ready)
            wait(50)
        }
        function checkField(field) {
            const clear = findChild(field, field.objectName + "Clear")
            verify(!!clear, "No clear action on " + field.objectName)
            field.clear()
            verify(!clear.visible)
            verify(field.height >= 40)
            verify(field.leftPadding >= 36)
            field.forceActiveFocus()
            keyClick(Qt.Key_A)
            tryCompare(clear, "visible", true)
            compare(field.text, "a")
            verify(field.width - field.rightPadding <= clear.x)
            verify(clear.x + clear.width <= field.width)
            mouseClick(clear)
            tryCompare(field, "text", "")
            verify(field.activeFocus)
            verify(!clear.visible)
        }
        function test_palette() {
            const dark = Appearance.m3colors
            const colors = Appearance.colors
            try {
                for (const light of [true, false]) {
                    Appearance.m3colors = light ? Object.assign({}, dark, {
                        darkmode:false, m3onSurface:"#242628", m3onSurfaceVariant:"#464e59", m3outline:"#69727d"
                    }) : dark
                    Appearance.colors = light ? Object.assign({}, colors, {colLayer0:"#f3f7ff", colPrimary:"#305b96"}) : colors
                    feed.forceActiveFocus()
                    compare(feed.color, Appearance.m3colors.m3onSurface)
                    compare(feed.placeholderTextColor, Appearance.m3colors.m3onSurfaceVariant)
                    compare(feed.background.color, Appearance.colors.colLayer0)
                    compare(feed.background.border.color, Appearance.colors.colPrimary)
                }
            } finally {
                Appearance.m3colors = dark
                Appearance.colors = colors
            }
        }
        function test_board_filter() {
            page("tasks")
            const board = get("taskBoardPage")
            get("taskCapture").text = "Keep this draft"
            get("taskCapture").forceActiveFocus()
            keyClick(Qt.Key_F, Qt.ControlModifier)
            const input = get("taskSearch")
            tryCompare(input, "activeFocus", true)
            input.text = "missing-task"
            verify(get("noMatchingTasks").visible)
            input.text = "long TASK"
            verify(!get("noMatchingTasks").visible)
            keyClick(Qt.Key_Escape)
            tryCompare(input, "visible", false)
            compare(get("taskCapture").text, "Keep this draft")
            board.showTab("events")
            get("toggleTaskSearch").clicked()
            input.text = "missing-event"
            verify(get("noMatchingTimeline").visible)
            input.text = "long event"
            verify(!get("noMatchingTimeline").visible)
            keyClick(Qt.Key_Escape)
            page("today")
        }
        function shortcut(key, surface, subpage = "") {
            keyClick(key, Qt.ControlModifier)
            tryCompare(sidebar, "currentSurface", surface, 600)
            tryCompare(sidebar, "currentSubpage", subpage, 600)
            tryCompare(get("sidebarPageLoader"), "status", Loader.Ready)
            wait(30)
        }
        function test_navigationKeys() {
            page("today")
            get("todayCapture").text = "Today draft"
            get("todayCapture").forceActiveFocus()
            shortcut(Qt.Key_2, "tasks")
            get("taskCapture").text = "Task draft"
            shortcut(Qt.Key_3, "news")
            shortcut(Qt.Key_4, "tools")
            shortcut(Qt.Key_5, "assist")
            shortcut(Qt.Key_1, "today")
            compare(get("todayCapture").text, "Today draft")
            shortcut(Qt.Key_2, "tasks")
            compare(get("taskCapture").text, "Task draft")
        }
        function test_finder() {
            page("tasks")
            const capture = get("taskCapture")
            capture.text = "Write later"
            capture.forceActiveFocus()
            keyClick(Qt.Key_K, Qt.ControlModifier)
            tryVerify(() => !!findChild(sidebar, "toolsSearch"), 600)
            const field = get("toolsSearch")
            tryCompare(field, "activeFocus", true)
            for (const needle of ["Deutsch", "GERMAN", "Vokabeln", "practice"]) {
                field.text = needle
                verify(get("tool_practice").visible)
            }
            compare(sidebar.currentSurface, "tasks")
            keyClick(Qt.Key_Down)
            tryCompare(get("tool_practice"), "activeFocus", true)
            keyClick(Qt.Key_Up)
            tryCompare(field, "activeFocus", true)
            keyClick(Qt.Key_Escape)
            tryCompare(capture, "activeFocus", true)
            compare(capture.text, "Write later")
            keyClick(Qt.Key_K, Qt.ControlModifier)
            tryVerify(() => !!findChild(sidebar, "toolsSearch"))
            get("toolsSearch").text = "pract"
            keyClick(Qt.Key_Return)
            tryCompare(sidebar, "currentSubpage", "practice")
            shortcut(Qt.Key_2, "tasks")
            compare(get("taskCapture").text, "Write later")
        }
        function test_languageTools() {
            page("today")
            shortcut(Qt.Key_T, "tools", "translator")
            const translator = get("translatorFixture")
            translator.draft = "der Garten"
            translator.savePhrase("Baum", "tree", "de", "en")
            compare(translator.saveFeedback, "Baum|tree|de|en")
            translator.openPractice()
            tryCompare(sidebar, "currentSubpage", "practice")
            tryCompare(get("sidebarPageLoader"), "status", Loader.Ready)
            get("practiceFixture").openTranslator()
            tryCompare(sidebar, "currentSubpage", "translator")
            tryCompare(get("sidebarPageLoader"), "status", Loader.Ready)
            compare(get("translatorFixture").draft, "der Garten")
            shortcut(Qt.Key_G, "tools", "practice")
            keyClick(Qt.Key_K, Qt.ControlModifier)
            tryVerify(() => !!findChild(sidebar, "toolsSearch"))
            get("toolsSearch").text = "practice"
            keyClick(Qt.Key_Return)
            tryCompare(get("practiceFixture"), "activeFocus", true, 500)
            Config.options.sidebar = {translator:{enable:false}}
            verify(!sidebar.selectSurface("translator"))
            compare(sidebar.currentSubpage, "practice")
            Config.options.sidebar = {translator:{enable:true}}
            verify(sidebar.selectSurface("translator"))
            compare(sidebar.currentSubpage, "translator")
            page("today")
        }
        function test_gridKeys() {
            for (const width of [320,750]) {
                panel.width = width
                page("tools")
                get("tool_calculator").forceActiveFocus()
                keyClick(width === 320 ? Qt.Key_Down : Qt.Key_Right)
                tryCompare(get("tool_translator"), "activeFocus", true, 600)
                keyClick(Qt.Key_End)
                tryCompare(get("tool_settings"), "activeFocus", true)
                keyClick(Qt.Key_Home)
                tryCompare(get("tool_calculator"), "activeFocus", true)
                keyClick(Qt.Key_Return)
                tryCompare(sidebar, "currentSubpage", "calculator")
            }
            panel.width = 460
            page("today")
        }
        function test_search() {
            page("tools")
            const field = get("toolsSearch")
            verify(!field.visible)
            mouseClick(get("toggleToolSearch"))
            tryCompare(field, "activeFocus", true)
            checkField(field)
            keyClick(Qt.Key_Return)
            compare(sidebar.currentSubpage, "")
            keyClick(Qt.Key_Down)
            tryCompare(get("tool_calculator"), "activeFocus", true)
            keyClick(Qt.Key_Escape)
            tryCompare(field, "visible", false)
            keyClick(Qt.Key_F, Qt.ControlModifier)
            tryCompare(field, "activeFocus", true)
            field.text = "  cLiP  "
            tryVerify(() => !findChild(sidebar, "tool_calculator"))
            verify(get("tool_clipboard").visible)
            keyClick(Qt.Key_Return)
            compare(GlobalStates.action, "clipboard")
            field.text = "missing-tool"
            verify(get("noMatchingTools").visible)
            keyClick(Qt.Key_Return)
            compare(sidebar.currentSubpage, "")
            keyClick(Qt.Key_Escape)
            tryCompare(field, "visible", false)
            verify(get("tool_calculator").visible)
            get("tool_calculator").forceActiveFocus()
            keyClick(Qt.Key_F, Qt.ControlModifier)
            tryCompare(field, "activeFocus", true)
            field.text = "calcu"
            keyClick(Qt.Key_Return)
            tryCompare(sidebar, "currentSubpage", "calculator")
        }
        function test_inputs() {
            page("tasks")
            for (const w of [320,460,750]) {
                panel.width = w
                wait(50)
                const field = get("taskCapture")
                checkField(field)
                field.text = "   "
                verify(!get("addTask").enabled)
                field.text = "Check the input"
                keyClick(Qt.Key_Return)
                compare(TaskBoard.lastTask, "Check the input")
                compare(field.text, "")
            }
            panel.width = 320
            get("newTaskDetails").clicked()
            wait(50)
            checkField(get("editorTitle"))
            for (const name of ["editorTime", "editorDate"]) {
                const field = get(name)
                const clear = findChild(field, name + "Clear")
                field.text = field.placeholderText
                verify(!clear.visible)
                verify(field.contentWidth <= field.width - field.leftPadding - field.rightPadding + 1)
            }
            checkField(feed)
            feed.text = "https://example.org/feed"
            compare(feed.maximumLength, 2048)
            feed.readOnly = true
            verify(!findChild(feed, "feedClear").visible)
            panel.width = 460
            page("today")
            checkField(get("todayCapture"))
        }
    }
}
'''

if __name__ == '__main__':
    with tempfile.TemporaryDirectory(prefix='sidebar-fields-') as temp:
        root = Path(temp)
        create_fixture(root)
        (root / 'tst_fields.qml').write_text(TESTS)
        for style in ('Basic', 'Material'):
            env = dict(os.environ, QT_QPA_PLATFORM='offscreen', QT_QUICK_BACKEND='software',
                       QT_QUICK_CONTROLS_STYLE=style, QML_IMPORT_PATH=temp)
            result = subprocess.run(['/usr/lib/qt6/bin/qmltestrunner', '-input', temp],
                                    env=env, capture_output=True, text=True, timeout=20)
            output = result.stdout + result.stderr
            print(output)
            if result.returncode or 'QWARN' in output:
                raise SystemExit(1)

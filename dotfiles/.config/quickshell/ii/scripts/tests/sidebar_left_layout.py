"""Exercise the live sidebar components offscreen with private services replaced."""
import os
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
LEFT = Path('modules/ii/sidebarLeft')


def create_fixture(root):
    def put(path, value):
        target = root / path
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(value)

    def module(path, singletons, components=None):
        lines = ['module ' + path.replace('/', '.')]
        for key, body in singletons.items():
            lines.append(f'singleton {key} 1.0 {key}.qml')
            put(f'{path}/{key}.qml', 'pragma Singleton\nimport QtQuick\nQtObject { ' + body + ' }')
        for key, body in (components or {}).items():
            lines.append(f'{key} 1.0 {key}.qml')
            put(f'{path}/{key}.qml', 'import QtQuick\nimport QtQuick.Controls\n' + body)
        put(path + '/qmldir', '\n'.join(lines) + '\n')

    for name in ['SidebarLeftContent', 'SidebarLaunchRow', 'SidebarSectionTitle', 'SidebarDetail', 'SidebarNavigation', 'SidebarRailDestination',
                 'SidebarTodayHero', 'TodayPage', 'SidebarActionButton', 'TaskBoardPage', 'TaskEditor', 'TaskTimeline', 'SidebarFeedField', 'SidebarInput']:
        path = LEFT / (name + '.qml')
        put(path, (ROOT / path).read_text())
    dates = Path('modules/ii/sidebarRight/calendar/agenda_dates.js')
    put(dates, (ROOT / dates).read_text())
    put(LEFT / 'Calculator.qml', '''import QtQuick
Item {
    objectName: "testCalculator"
    property string result: "0"
    function snapshot() { return {result} }
    function restore(saved) { result = saved.result }
}''')
    put(LEFT / 'Translator.qml', """import QtQuick
Item {
    objectName: "translatorFixture"
    signal savePhrase(string source, string translation, string sourceLang, string targetLang)
    signal openPractice()
    property string saveFeedback
    property string draft
    function snapshot() { return {draft} }
    function restore(saved) {draft = saved.draft}
}""")
    put(LEFT / 'StudyPage.qml', 'import QtQuick\nItem {objectName:"practiceFixture"; signal openTranslator()}')
    for name in ['KdeConnect', 'AiHarness', 'AgentDesk']:
        put(LEFT / (name + '.qml'), 'import QtQuick\nItem { property var scopeRoot }')
    put(LEFT / 'DashboardWidgets.qml', 'import QtQuick\nItem { property bool panelActive; property var cardIds: []; property bool featured; signal showNews() }')
    put(LEFT / 'SidebarNewsCard.qml', 'import QtQuick\nItem { property bool panelActive; property bool expanded }')
    put(LEFT / 'JevTaskCheck.qml', 'import QtQuick\nItem { property string draftText; visible: false }')

    module('qs', {'GlobalStates': '''
        property string action
        function openSettingsPage(id, sub) { action = id }
        function openOverlayWidget(id) { action = id }
    '''})
    module('qs/modules/common', {
        "SettingsCatalog": "property var pages: [{id:'clipboard'},{id:'system-tools'}]",
        'Appearance': '''
            property bool reduceMotion: true
            property var animationCurves: ({})
            property var colors: ({colLayer0:"#202126",colLayer1:"#27282c",colLayer2:"#33343a",
                colLayer3:"#45464a",colLayer2Hover:"#404244",colPrimary:"#94bbff",
                colPrimaryHover:"#78affe",colPrimaryActive:"#81b0f4",colOnPrimary:"#092443",
                colSecondaryContainer:"#384762",colOnSecondaryContainer:"#d8e4ff",
                colSecondaryContainerHover:"#435574"})
            property var m3colors: ({darkmode:true,m3onSurface:"#fafafa",m3onSurfaceVariant:"#cccccc",
                m3outline:"#aaaab0",m3surfaceContainerHigh:"#27282c",m3surfaceContainerHighest:"#33343a"})
            property var rounding: ({normal:16,small:10})
        ''',
        'Config': '''property QtObject options: QtObject {
            property var desktopExpansion: ({sidebar:{todayActions:["calculator","settings","clipboard"]}})
            property var sidebar: ({translator:{enable:true}})
            property var policies: ({ai:1})
            property var background: ({})
        }''',
        'Translation': 'property var locale: Qt.locale("en_GB"); function tr(s) {return s}',
        'Persistent': '''property bool ready:true
            property QtObject states: QtObject { property QtObject sidebar: QtObject { property string leftTab:"today" }}''',
    })
    module('qs/services', {
        'StudyDeck': '''
            property int dueCount:5
            property int reviewedToday:0
            property string feedback
            function savePhrase(a,b,c,d){feedback = [a,b,c,d].join("|"); return true}
        ''',
        'TaskBoard': '''
            property var cards:[{title:"Long task ".repeat(15),key:"local:1",updatedAt:Date.now()}]
            property string error
            property string lastTask
            function addTask(value) {lastTask=value; return true}
            function lane(card) { return "todo" }
        ''',
        'UnifiedAgenda': '''
            property var agendaItems:[{kind:"event",title:"Long event ".repeat(25),timestamp:Date.now()+60000}]
            property var eventItems: agendaItems.filter(item => item.kind === "event")
            property int openLocalTaskCount: 1
            property int openRemoteTaskCount: 0
            property string mutationError
            property bool loading
            property bool mutationBusy
            property string lastError
            property bool serviceAvailable: true
            property var accounts: []
            function hasTaskForExternalId(key) {return false}
            property bool calendarOpened
            function openSidebarCalendar(){ calendarOpened = true }
            function isUpcomingTask(item) { return true }
        ''',
        'TimerService': '''property int countdownSecondsLeft:300; property bool countdownRunning
            function toggleCountdown(){countdownRunning=!countdownRunning}
            function resetCountdown(){countdownRunning=false}''',
    })
    module('qs/modules/common/widgets', {}, {
        'WritingField': 'QtObject {required property var editor}',
        'StyledText': 'Text {color:"#e4e4e4"; font.pixelSize:14; verticalAlignment: Text.AlignVCenter}',
        'ToolbarTextField': 'TextField {implicitWidth:200; padding:10}',
        'StyledComboBox': 'ComboBox { property real buttonRadius }',
        'MaterialSymbol': '''Text {property int iconSize; font.pixelSize: iconSize; font.family:"Material Symbols Rounded"}''',
    })


def exercise(root):
    create_fixture(root)
    (root / 'tst_left.qml').write_text('''import QtQuick
import QtTest
import qs
import qs.services
import qs.modules.common
import "modules/ii/sidebarLeft"
Item {
    width:750; height:830
    QtObject {
        id: scope
        property bool panelActive:true
        property var calculatorState: null
        property bool pin
        property bool detach
        property bool extend
        function togglePin(){pin=!pin}
        function toggleDetach(){detach=!detach}
        function toggleExtend(){extend=!extend}
    }
    Item {
        id: window
        width:460; height:820
        SidebarLeftContent {id: sidebar; scopeRoot:scope}
    }
    TestCase {
        name: "LeftSidebar"
        when: windowShown
        function get(id) {
            const item = findChild(sidebar, id)
            verify(!!item, "Missing " + id)
            return item
        }
        function fits(item) {
            const x = item.mapToItem(window,0,0).x
            verify(x >= 0 && x + item.width <= window.width + 1, item.objectName + " exceeded width " + window.width)
        }
        function page(name) {
            sidebar.selectSurface(name)
            tryCompare(get("sidebarPageLoader"),"status",Loader.Ready)
            wait(55)
        }
        function test_calculator_restore() {
            page("tools")
            get("tool_calculator").clicked()
            tryCompare(sidebar, "currentSubpage", "calculator")
            wait(60)
            get("testCalculator").result = "23"
            page("today")
            page("tools")
            get("tool_calculator").clicked()
            wait(60)
            compare(get("testCalculator").result, "23")
            page("today")
        }
        function test_keyboard() {
            page("today")
            window.width = 320
            get("nav_today").forceActiveFocus()
            keyClick(Qt.Key_Right)
            tryCompare(sidebar, "currentSurface", "tasks")
            wait(60)
            verify(get("nav_tasks").activeFocus, "Navigation lost focus")
            keyClick(Qt.Key_Home)
            wait(60)
            verify(get("nav_today").activeFocus)
            keyClick(Qt.Key_PageDown, Qt.ControlModifier)
            tryCompare(sidebar,"currentSurface","tasks")
            wait(60)
            window.width = 460
            page("tools")
            get("tool_calculator").forceActiveFocus()
            keyClick(Qt.Key_Space)
            tryCompare(sidebar,"currentSubpage","calculator")
            wait(60)
            get("sidebarBack").forceActiveFocus()
            keyClick(Qt.Key_Left, Qt.AltModifier)
            tryCompare(sidebar,"currentSubpage","")
            page("today")
        }
        function test_layout() {
            page("today")
            for (let width of [320,460,750]) {
                window.width = width
                wait(60)
                const a = get("nav_today"), b = get("nav_tasks")
                compare(a.y === b.y, width < 560)
                for (const name of ["today","tasks","news","tools","assist"])
                    fits(get("nav_" + name))
                for (let key of ["todayCapture","todayAdd","todayNotes","todayTimer","pinEdit","todayEvent_0"]) fits(get(key))
                verify(get("todayCapture").width > 120)
                verify(get("todayEvent_0").height >= 48)
            }
            window.width=460
        }
        function test_actions() {
            page("today")
            get("todayCapture").text = "Test"
            get("todayAdd").clicked()
            compare(TaskBoard.lastTask, "Test")
            compare(get("todayCapture").text,"")
            get("todayNotes").clicked()
            compare(GlobalStates.action,"notes")
            get("todayTimer").clicked()
            verify(TimerService.countdownRunning)
            const today = get("todayPage")
            verify(today.openTasks.length === 1)
            TaskBoard.cards = [{title:"Missed",dueAt:Date.now()-86400000*2},{title:"Later",dueAt:Date.now()+86400000*10}]
            compare(today.openTasks.length,1)
            compare(get("todayTaskCount").text, "Tasks")
            compare(today.openTasks[0].title,"Missed")
            TaskBoard.cards = [{title:"Long task ".repeat(15),key:"local:1",updatedAt:Date.now()}]
            today.togglePin("calculator")
            compare(today.pinnedActions.length,2)
            today.togglePin("calculator")
            compare(today.pinnedActions.length,3)
            today.togglePin("kde-connect")
            compare(today.pinnedActions.length,3)
            get("todayCalendar").clicked()
            verify(UnifiedAgenda.calendarOpened)
            get("sidebarPin").clicked()
            verify(scope.pin)
            get("sidebarExtend").clicked()
            verify(scope.extend)
            get("sidebarDetach").clicked()
            verify(scope.detach)
        }
        function test_news() {
            page("today")
            get("todayDashboard").showNews()
            tryCompare(sidebar,"currentSurface","news")
            tryCompare(get("sidebarPageLoader"), "status", Loader.Ready)
            const news = get("sidebarNews")
            verify(news.expanded)
            verify(news.panelActive)
            scope.panelActive = false
            verify(!news.panelActive)
            scope.panelActive = true
            page("tools")
            get("nav_news").clicked()
            tryCompare(sidebar,"currentSurface","news")
        }
        function test_agenda() {
            page("today")
            const original = UnifiedAgenda.agendaItems
            const now = Date.now()
            UnifiedAgenda.agendaItems = [30, 15, 10, 5].map(minutes => ({
                kind:"event", title: String(minutes), externalId: String(minutes), calId:"work", timestamp: now + minutes*60000
            }))
            compare(get("todayPage").nextEvents[0].title, "5")
            compare(get("todayPage").nextEvents.length, 3)
            get("todayEvent_0").clicked()
            tryCompare(sidebar,"currentSurface","tasks")
            tryCompare(get("sidebarPageLoader"), "status", Loader.Ready)
            tryCompare(get("taskBoardPage"), "currentTab", "events")
            verify(get("eventDetails_0").visible)
            UnifiedAgenda.agendaItems = [-1, 10, 45, 100].map(days => ({
                kind:"event", title:String(days), externalId:String(days), calId:"work", timestamp:now+days*86400000
            }))
            get("eventRange_30").clicked()
            compare(get("event_0").modelData.title,"10")
            verify(!findChild(sidebar,"event_1"))
            get("eventRange_90").clicked()
            compare(get("event_1").modelData.title,"45")
            verify(!findChild(sidebar,"event_2"))
            get("eventRange_7").clicked()
            verify(!findChild(sidebar,"event_0"))
            UnifiedAgenda.agendaItems = original
            page("today")
        }
        function test_routes() {
            page("tools")
            for (let tool of sidebar.tools) fits(get("tool_"+tool.id))
            verify(!findChild(sidebar, "tool_audio-scenes"))
            get("tool_settings").clicked()
            compare(GlobalStates.action, "home")
            get("tool_calculator").clicked()
            compare(sidebar.currentSubpage,"calculator")
            get("sidebarBack").clicked()
            compare(sidebar.currentSubpage,"")
            page("assist")
            Config.options.policies = {ai:0}
            verify(!get("assistantAi").visible)
            page("tasks")
            fits(get("taskCapture"))
            window.width = 460
            wait(60)
            verify(get("lane_done").height <= 124, "An empty lane took a full column")
            compare(get("laneCount_todo").text, "1")
            window.width = 750
            wait(60)
            verify(get("lane_done").height >= 220)
            window.width = 460
            Config.options.policies = {ai:1}
            page("today")
            scope.panelActive = false
            verify(!get("todayPage").dashboardActive)
            scope.panelActive = true
        }
    }
}''')
    env = dict(os.environ, QT_QPA_PLATFORM='offscreen', QT_QUICK_BACKEND='software',
               QT_QUICK_CONTROLS_STYLE='Basic', QML_IMPORT_PATH=str(root))
    result = subprocess.run(['/usr/lib/qt6/bin/qmltestrunner', '-input', str(root), '-o', '-,txt'],
                            env=env, capture_output=True, text=True, timeout=15)
    out = result.stdout + result.stderr
    print(out)
    if result.returncode or any(token in out for token in ['TypeError:', 'ReferenceError:', 'Binding loop', 'QWARN']):
        raise SystemExit(1)


if __name__ == '__main__':
    with tempfile.TemporaryDirectory(prefix='sidebar-layout-') as temp:
        exercise(Path(temp))

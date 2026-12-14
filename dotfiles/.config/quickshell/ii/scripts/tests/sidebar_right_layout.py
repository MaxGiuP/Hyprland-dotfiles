"""Check the real right sidebar pages against isolated agenda and settings data."""
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
RIGHT = ROOT / 'modules/ii/sidebarRight'


def exercise(folder):
    def put(name, text):
        (folder / name).write_text(text)

    def copy(path):
        qml = '\n'.join(line for line in path.read_text().splitlines()
                        if not line.startswith(('import qs', 'import Quickshell', 'import ".."', 'import "../sidebarLeft"')))
        qml = qml.replace('../calendar/agenda_dates.js', 'agenda_dates.js')
        qml = re.sub(r'model: ScriptModel \{\s*values: (.*)\s*\}', r'model: \1', qml)
        for prefix in ('todo/', 'calendar/', 'pomodoro/'):
            qml = qml.replace('"' + prefix, '"')
        put(path.name, qml)

    for source in ('BottomWidgetGroup.qml', 'calendar/CalendarWidget.qml',
                   'calendar/CalendarHeaderButton.qml', 'calendar/CalendarDayButton.qml',
                   'calendar/agenda_dates.js', 'calendar/calendar_layout.js',
                   'todo/TodoWidget.qml', 'todo/SidebarTasks.qml', 'todo/TaskList.qml', 'todo/TodoItemActionButton.qml',
                   'todo/EventsTasksWidget.qml', 'pomodoro/PomodoroWidget.qml',
                   '../sidebarLeft/SidebarRailDestination.qml', 'SidebarTabBar.qml'):
        copy(RIGHT / source)
    widgets = {
        'StyledText': 'Text {font.pixelSize:15; verticalAlignment: Text.AlignVCenter}',
        'MaterialSymbol': 'Text {property real iconSize; property real fill; font.pixelSize:iconSize; font.family:"Material Symbols Rounded"}',
        'StyledToolTip': 'QtObject {property string text;property bool extraVisibleCondition}',
        'SecondaryTabBar': 'TabBar {Layout.fillWidth:true}',
        'StyledListView': 'ListView {property bool animateAppearance}',
        'StyledComboBox': 'ComboBox {}',
        'StyledRectangularShadow': 'Item {property Item target; property real blur; property real radius}',
        'FloatingActionButton': 'Button {property real buttonRadius; property string iconText}',
        'GroupButton': 'Button {property real buttonRadius; property bool bounce}',
        'DialogButton': 'Button {property string buttonText; text:buttonText}',
        'MaterialLoadingIndicator': 'Item {property real implicitSize;property bool loading}',
        'RippleButton': '''Button {property bool toggled;property real buttonRadius;property var downAction
            property color colBackground;property color colBackgroundHover;property color colRipple
            onPressed: if (downAction) downAction()}''',
        'CountdownTimer': 'Item {property bool showSettingsDialog}',
        'PomodoroTimer': 'Item {property bool showSettingsDialog}',
        'Stopwatch': 'Item {}',
    }
    for key, body in widgets.items():
        put(key + '.qml', 'import QtQuick\nimport QtQuick.Controls\nimport QtQuick.Layouts\n' + body)
    de = json.loads((ROOT / 'translations/de_DE.json').read_text())
    translations = {key: de[key] for key in ('Calendar', 'Hub', 'To Do', 'Tasks', 'Timer',
                    'Open tasks', 'Completed', 'Stopwatch', 'Countdown', 'Pomodoro', 'Add', 'Tomorrow', 'Next week', 'Today')}
    models = {
        'Translation': 'property var locale:Qt.locale("de_DE"); function tr(s){return (' + json.dumps(translations) + ')[s] || s}',
        'Persistent': '''property QtObject states: QtObject {property QtObject sidebar: QtObject {
            property QtObject bottomGroup: QtObject {property int tab:0; property bool collapsed:false} }}''',
        'DateTime': 'property string collapsedCalendarFormat:"Mo"',
        'GlobalStates': 'property bool newTaskRequested; function openNewTask(){newTaskRequested=true; Persistent.states.sidebar.bottomGroup.tab=2}',
        'Todo': '''property var list: [{title:"Past", dueAt:1, done:false}, {title:"New",done:false}, {title:"Done",done:true}]''',
        'UnifiedAgenda': '''
            property date referenceTime:new Date()
            property int upcomingDays:7
            property var agendaItems:[]
            property var eventItems:remoteEvents.map(e=>Object.assign({},e,{kind:"event",timestamp:e.startAt}))
            property var upcomingEvents:eventItems
            property var remoteTasks:[]
            property var remoteEvents:[]
            property var recentMail:[]
            property var writableTaskDestinations:[{id:"account",displayName:"Work",remote:true}]
            function createRemoteTask(account,title,description,dueAt) {
                remoteTasks=remoteTasks.concat([{id:"saved",account:account,content:title,done:false,
                    description:description,dueAt:dueAt,entryAt:Date.now(),readOnly:false,writable:true}])
                return true
            }
            function completeRemoteTask(id,done) {
                remoteTasks=remoteTasks.map(t=>t.id===id ? Object.assign({},t,{done:done}) : t)
            }
            property int openLocalTaskCount:2
            property int openRemoteTaskCount:0
            property int unreadCount:0
            property bool loading
            property bool mutationBusy
            property string mutationError
            property string lastError
            property double focusedDayStartMs:-1
            property double focusedDayEndMs:-1
            property string selectedEventExternalId
            property string selectedEventCalId
            function itemsInRange(){return agendaItems}
            function selectEvent(e){selectedEventExternalId=e.externalId;selectedEventCalId=e.calId}
            function hasTaskForExternalId(id){return false}
            function clearFocusedDay(){focusedDayStartMs=-1;focusedDayEndMs=-1}
        ''',
        'Appearance': '''
            property bool reduceMotion:false
            property var colors:({colLayer1:"#222",colLayer2:"#333",colOnLayer1:"white",colPrimary:"blue",
                colLayer1Hover:"#111",colLayer2Hover:"#444",colLayer2Active:"#555",colScrim:"#777",
                colPrimaryContainer:"#666",colOnPrimaryContainer:"#eee",colOnPrimary:"white",
                colSecondaryContainer:"navy",colOnSecondaryContainer:"white",colOnLayer2:"white",
                colError:"red",colSubtext:"grey",colOutlineVariant:"grey",colSecondary:"yellow",colTertiary:"red"})
            property var m3colors:({m3onSurface:"white",m3onSurfaceVariant:"#ccc",m3outline:"#888",
                m3surfaceContainerHigh:"#333",m3onSecondaryContainer:"white"})
            property var font:({pixelSize:{smaller:12,small:14,normal:16,large:18,larger:20}})
            property var sizes:({elevationMargin:10})
            property var rounding:({normal:16,small:10,verysmall:6,full:99})
            property var animationCurves:({expressiveFastSpatialDuration:50,expressiveFastSpatial:[0,0,1,1,1,1]})
            property QtObject animation:QtObject {
                property QtObject elementMoveFast:QtObject {
                    property int duration:100; property int type:Easing.Linear; property real velocity:180
                    property var bezierCurve:[0,0,1,1,1,1]
                    property Component colorAnimation:Component {ColorAnimation{duration:50}}
                    property Component numberAnimation:Component {NumberAnimation{duration:50}}
                }
                property QtObject elementMove:elementMoveFast
                property QtObject elementMoveEnter:elementMoveFast
            }
        ''',
    }
    for name, body in models.items():
        put(name + '.qml', 'pragma Singleton\nimport QtQuick\nQtObject {\n' + body + '\n}')
    put('qmldir', ''.join(f'singleton {name} 1.0 {name}.qml\n' for name in models))
    put('tst_right.qml', TEST)
    result = subprocess.run(['/usr/lib/qt6/bin/qmltestrunner', '-input', str(folder), '-o', '-,txt'],
                            env=dict(os.environ, QT_QPA_PLATFORM='offscreen', QT_QUICK_BACKEND='software'),
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=20)
    print(result.stdout)
    assert result.returncode == 0 and 'QWARN' not in result.stdout


TEST = '''import QtQuick
import QtTest
import "."
TestCase {
    name:"RightSidebar";visible:true;when:windowShown;width:425;height:350
    BottomWidgetGroup {id:group;anchors.fill:parent}
    function lookup(parent,match) {
        if (match(parent)) return parent
        for (const c of parent.children ?? []) {
            const result=lookup(c,match)
            if (result) return result
        }
        return null
    }
    function page() {return lookup(group, o=>o.source!==undefined && o.item!==undefined)?.item}
    function select(index) {
        Persistent.states.sidebar.bottomGroup.tab=index
        wait(270)
        verify(!!page(),"load page " + index)
    }
    function cleanup() {
        UnifiedAgenda.clearFocusedDay()
        UnifiedAgenda.agendaItems=[]
        UnifiedAgenda.remoteEvents=[]
        UnifiedAgenda.remoteTasks=[]
        select(0)
    }
    function test_railAndHeaderStayFixed() {
        select(0)
        const labels=["Kalender","Hub","Aufgaben","Timer"]
        const coords=()=>labels.map(t=>lookup(group,o=>o.text===t).mapToItem(group,0,0))
        const start=coords()
        const origin=page().mapToItem(group,0,0)
        for(const index of [1,2,3,0]) {
            Persistent.states.sidebar.bottomGroup.tab=index
            for(let t=0;t<6;t++){
                wait(45)
                const here=page().mapToItem(group,0,0)
                fuzzyCompare(here.x,origin.x,1,"page left edge")
                fuzzyCompare(here.y,origin.y,1,"page top edge")
                coords().forEach((p,i)=>{
                    fuzzyCompare(p.x,start[i].x,1,"rail label x")
                    fuzzyCompare(p.y,start[i].y,1,"rail label y")
                })
            }
        }
    }
    function test_calendarSummaryFitsAndOpensAgenda() {
        select(0)
        const summary = findChild(page(), "calendarWeek")
        verify(summary !== null)
        verify(summary.mapToItem(group,0,summary.height).y <= group.height)
        UnifiedAgenda.focusedDayStartMs = 1
        UnifiedAgenda.focusedDayEndMs = 5000
        mouseClick(summary)
        wait(50)
        compare(group.selectedTab,1)
        verify(!page().hasFocusedDay)
    }
    function test_taskDueDatesStayInTasks() {
        const day = new Date(UnifiedAgenda.referenceTime)
        day.setHours(0,0,0,0)
        const time = day.getTime()+12*3600000
        UnifiedAgenda.remoteTasks = [{title:"Deadline",id:"task",dueAt:time}]
        UnifiedAgenda.agendaItems = [{title:"Deadline",kind:"task",timestamp:time}]
        select(0)
        const today = lookup(page(),o=>o.parsedDate && o.isToday===1)
        compare(today.eventCount,0)
        compare(today.taskCount ?? 0,0)
        const summary = findChild(page(),"calendarWeek")
        verify(summary.buttonText.endsWith("0"))
        UnifiedAgenda.remoteEvents = [{title:"Meeting",startAt:time,externalId:"one",calId:"c"}]
        compare(today.eventCount,1)
        verify(summary.buttonText.endsWith("1"))
        select(1)
        compare(page().unifiedAgendaList.map(e=>e.title),["Meeting"])
        UnifiedAgenda.focusedDayStartMs=day.getTime()
        UnifiedAgenda.focusedDayEndMs=day.getTime()+86400000
        compare(page().unifiedAgendaList.map(e=>e.title),["Meeting"])
        verify(page().sortedTaskList.some(t=>t.title==="Deadline"))
    }
    function test_newTaskFromAgenda() {
        select(1)
        const add = findChild(page(), "agendaNewTask")
        mouseClick(add)
        wait(90)
        compare(group.selectedTab,2)
        verify(page().showAddDialog)
    }
    function test_equalSubtabWidthsAndHeaderBaseline() {
        let baseline = null
        for (const index of [1, 2, 3]) {
            select(index)
            const bar = lookup(page(),o=>o.setCurrentIndex && o.incrementCurrentIndex)
            const width=bar.width/bar.count
            for (let i=0;i<bar.count;i++) {
                const button = bar.itemAt(i)
                mouseClick(button)
                compare(bar.currentIndex,i)
                fuzzyCompare(button.width,width,1)
                const center=button.mapToItem(group, button.width/2, button.height/2).y
                if (baseline === null) baseline = center
                fuzzyCompare(center,baseline,1,"headers share one baseline")
                verify(!button.contentItem.truncated,button.text)
            }
        }
    }
    function test_pendingTasksIncludeOverdue() {
        select(1)
        compare(page().sortedTaskList.map(t=>t.title),["Past","New"])
    }
    function test_remoteComposerAndSharedTaskLists() {
        select(2)
        page().openAddDialog()
        page().selectedDestinationIndex=1
        const title=lookup(page(),o=>o.placeholderText==="Task title")
        title.text="New remote task"
        lookup(page(),o=>o.buttonText==="Hinzufügen").clicked()
        verify(!page().showAddDialog)
        const pending=lookup(page(),o=>o.emptyPlaceholderIcon==="checklist")
        const completed=lookup(page(),o=>o.emptyPlaceholderIcon==="done_all")
        const remote=pending.taskList.find(t=>t.id==="saved")
        verify(!!remote, "synced task must be visible after saving")
        compare(remote.title,"New remote task")
        compare(pending.taskList[1].id,"saved")
        compare(remote.originalIndex,-1)
        verify(!remote.readOnly)
        UnifiedAgenda.completeRemoteTask("saved",true)
        verify(!pending.taskList.some(t=>t.id==="saved"))
        verify(completed.taskList.some(t=>t.id==="saved"))
        UnifiedAgenda.remoteTasks=UnifiedAgenda.remoteTasks.concat([
            {id:"locked",content:"Read only",readOnly:true,writable:true},
            {id:"disabled",content:"Not writable",readOnly:false,writable:false},
            {content:"Missing ID",readOnly:false,writable:true}
        ])
        verify(pending.taskList.filter(t=>t.originalIndex===-1).every(t=>t.readOnly))
        compare(pending.taskList.find(t=>t.title==="New").originalIndex,1)
        const titles=pending.taskList.map(t=>t.title)
        const all=titles.concat(completed.taskList.map(t=>t.title))
        select(1)
        compare(page().sortedTaskList.map(t=>t.title),titles)
        page().showAllTasks=true
        compare(page().sortedTaskList.map(t=>t.title),all)
    }
    function test_noPhantomSelection() {
        select(1)
        const tasks=lookup(page(),o=>o.selectionEnabled===true)
        verify(!tasks.itemMatchesSelection({kind:"task"}))
        UnifiedAgenda.selectedEventExternalId="one"
        UnifiedAgenda.selectedEventCalId="calendar"
        verify(!tasks.itemMatchesSelection({kind:"task",externalId:"one",calId:"calendar"}))
        verify(tasks.itemMatchesSelection({kind:"event",externalId:"one",calId:"calendar"}))
    }
    function test_refreshKeepsCurrentTabAndEvent() {
        UnifiedAgenda.focusedDayStartMs=1
        UnifiedAgenda.focusedDayEndMs=5000
        UnifiedAgenda.selectedEventExternalId="two"
        UnifiedAgenda.selectedEventCalId="c"
        select(1)
        const header=lookup(page(),o=>o.setCurrentIndex && o.incrementCurrentIndex)
        header.setCurrentIndex(1)
        UnifiedAgenda.remoteEvents=[{startAt:100,externalId:"one",calId:"c"},{startAt:200,externalId:"two",calId:"c"}]
        wait(80)
        compare(header.currentIndex,1)
        compare(UnifiedAgenda.selectedEventExternalId,"two")
    }
    function test_addTaskDoesNotCoverListActions() {
        select(2)
        const add=findChild(page(),"newTaskButton")
        const list=lookup(page(),o=>o.emptyPlaceholderIcon==="checklist")
        verify(add.mapToItem(page(),0,add.height).y <= list.mapToItem(page(),0,0).y,
               "Add must stay clear of the scrolling task actions")
        mouseClick(add)
        verify(page().showAddDialog)
    }
    function test_newTaskFits() {
        select(2)
        page().openAddDialog()
        page().setDuePreset(1)
        wait(140)
        const add=lookup(page(),o=>o.buttonText==="Hinzufügen")
        verify(add.mapToItem(group,0,add.height).y<=group.height,"save must fit with date fields")
        verify(add.mapToItem(group,add.width,0).x<=group.width,"save must fit in width")
    }
}
'''

if __name__ == '__main__':
    with tempfile.TemporaryDirectory(prefix="right-sidebar-") as tmp:
        exercise(Path(tmp))

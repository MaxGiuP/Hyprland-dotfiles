"""Scoped, private-state-free real Qt navigation and board action checks."""
from pathlib import Path
import os, shutil, subprocess, tempfile
BASE=Path(__file__).resolve().parents[2]

def run(body, files):
 with tempfile.TemporaryDirectory(prefix='expansion-sidebar-') as tmp:
  r=Path(tmp)
  for f in files:
   src=BASE/f
   assert src.exists(), f+' missing'
   dst=r/f;dst.parent.mkdir(parents=True,exist_ok=True);shutil.copy2(src,dst)
  (r/'modules/common').mkdir(parents=True,exist_ok=True)
  (r/'services').mkdir(exist_ok=True)
  (r/'modules/common/Config.qml').write_text('pragma Singleton\nimport QtQuick\nimport Quickshell\nSingleton {property QtObject options: QtObject {property var desktopExpansion: ({other:{keep:true}})}}')
  (r/'modules/common/Appearance.qml').write_text('pragma Singleton\nimport QtQuick\nimport Quickshell\nSingleton {property var m3colors: ({darkmode:true});property var colors: ({colLayer0:"#181818",colLayer1:"#202020",colLayer2:"#303030",colOnLayer1:"#ffffff",colSubtext:"#aaaaaa",colPrimary:"#aabbff"});property var font: ({pixelSize:{normal:14,large:18}});property var rounding: ({normal:12,small:8})}')
  if 'modules/ii/sidebarLeft/TodayPage.qml' in files:
   (r/'services/StudyDeck.qml').write_text('pragma Singleton\nimport QtQuick\nimport Quickshell\nSingleton {property int dueCount:5;property int reviewedToday:0;property string feedback;function savePhrase(a,b,c,d){return true;}}')
   # Legacy action fixtures isolate feeds; the combined real-card test owns
   # their service/lifecycle verification.
   (r/'modules/ii/sidebarLeft/DashboardWidgets.qml').write_text('import QtQuick.Layouts\nColumnLayout {property bool panelActive:false;readonly property var cardIds:[];property bool featured;signal showNews()}')
  (r/'modules/common/Directories.qml').write_text('pragma Singleton\nimport QtQuick\nimport Quickshell\nSingleton {property string todoPath: "'+str(r/'todo.json')+'"}')
  (r/'todo.json').write_text('[{"id":"a","title":"Fixture A","done":false},{"id":"b","title":"Fixture B","done":false}]')
  (r/'services/UnifiedAgenda.qml').write_text('pragma Singleton\nimport QtQuick\nimport Quickshell\nSingleton {property var remoteTasks: [{id:"remote-1",content:"Remote fixture",done:false,writable:true},{id:"locked",content:"Read only",done:false,readOnly:true}];property var agendaItems: [];property string mutationError:"";property var calls: [];signal taskMutationFinished(string action,string taskId,bool success,string errorMessage);function completeRemoteTask(id,done){calls=calls.concat([{id:id,done:done}]);return true;}}')
  if 'modules/ii/sidebarLeft/SidebarLeftContent.qml' in files:
   (r/'modules/common/Persistent.qml').write_text('pragma Singleton\nimport QtQuick\nimport Quickshell\nSingleton {property bool ready:true;property QtObject states: QtObject {property QtObject sidebar: QtObject {property string leftTab:"calculator"}}}')
   for name in ['AgentDesk','AiHarness','Calculator','Translator','StudyPage','KdeConnect','ShellConsole']:
    extra='property var scopeRoot;' if name=='AgentDesk' else ''
    if name=='StudyPage':extra='signal openTranslator();'
    if name=='Translator':extra='property string saveFeedback;signal savePhrase(string source,string translated,string from,string to);signal openPractice();function snapshot(){return null} function restore(saved){}'
    (r/f'modules/ii/sidebarLeft/{name}.qml').write_text('import QtQuick\nItem {'+extra+' objectName:"legacy'+name+'";function focusActiveItem(){forceActiveFocus();}}')
   widgets=r/'modules/common/widgets';widgets.mkdir(exist_ok=True)
   for name,code in {'Toolbar':'import QtQuick\nItem {property bool enableShadow:false}', 'ToolbarTabBar':'import QtQuick\nItem {property var tabButtonList:[];property int currentIndex:0;property Component delegate;function setCurrentIndex(i){currentIndex=i;}}', 'ToolbarTabButton':'import QtQuick.Controls\nButton {property bool current:false;property string materialSymbol:""}', 'StyledText':'import QtQuick\nText {}', 'StyledToolTip':'import QtQuick.Controls\nToolTip {}', 'MaterialSymbol':'import QtQuick\nText {property real iconSize:12}'}.items():
    (widgets/f'{name}.qml').write_text(code)
   (r/'modules/common/Translation.qml').write_text('pragma Singleton\nimport QtQuick\nimport Quickshell\nSingleton {function tr(text){return text;}}')
  if 'modules/ii/overlay/notes/NotesContent.qml' in files:
   overlay=r/'modules/ii/overlay';overlay.mkdir(parents=True,exist_ok=True)
   (overlay/'OverlayBackground.qml').write_text('import QtQuick\nRectangle {}')
   widgets=r/'modules/common/widgets';widgets.mkdir(exist_ok=True)
   for name,code in {'StyledTextArea':'import QtQuick.Controls\nTextArea {}','StyledText':'import QtQuick\nText {}','RippleButton':'import QtQuick.Controls\nButton {property real buttonRadius:0}','MaterialSymbol':'import QtQuick\nText {property real iconSize:12}','WritingField':'import QtQuick\nQtObject {property var editor}'}.items(): (widgets/f'{name}.qml').write_text(code)
   (r/'modules/common/Translation.qml').write_text('pragma Singleton\nimport QtQuick\nimport Quickshell\nSingleton {function tr(text){return text;}}')
   (r/'modules/common/Directories.qml').write_text('pragma Singleton\nimport QtQuick\nimport Quickshell\nSingleton {property string todoPath:"'+str(r/'todo.json')+'";property string notesPath:"'+str(r/'notes.txt')+'"}')
   (r/'notes.txt').write_text('First line\n- fixture bullet\nUntouched line')
  if 'services/TaskBoard.qml' in files:
   (r/'modules/common/Translation.qml').write_text('pragma Singleton\nimport QtQuick\nimport Quickshell\nSingleton {property var locale: Qt.locale("en_GB");function tr(text){return text;}}')
  if 'modules/ii/sidebarLeft/TaskBoardPage.qml' in files or 'modules/ii/sidebarLeft/TodayPage.qml' in files:
   left = r/'modules/ii/sidebarLeft'
   if 'modules/ii/sidebarLeft/TodayPage.qml' in files:
    (r/'modules/common/SettingsCatalog.qml').write_text('pragma Singleton\nimport QtQuick\nimport Quickshell\nSingleton {property var pages: [{id:"clipboard"},{id:"system-tools"}]}')
    (left/'SidebarNewsCard.qml').write_text('import QtQuick\nItem {property bool panelActive; property bool expanded}')
   for name in ['SidebarActionButton', 'SidebarDetail', 'SidebarSectionTitle', 'TaskEditor', 'TaskTimeline', 'SidebarFeedField', 'SidebarInput',
                'SidebarLaunchRow', 'SidebarRailDestination', 'SidebarTodayHero']:
    src = BASE/'modules/ii/sidebarLeft'/f'{name}.qml'
    if src.is_file():
     shutil.copy2(src,left/src.name)
   dates = Path('modules/ii/sidebarRight/calendar/agenda_dates.js')
   (r/dates).parent.mkdir(parents=True,exist_ok=True)
   shutil.copy2(BASE/dates,r/dates)
   (left/'JevTaskCheck.qml').write_text('import QtQuick\nItem {property string draftText; visible: false}')
   widgets=r/'modules/common/widgets';widgets.mkdir(exist_ok=True)
   (widgets/'WritingField.qml').write_text('import QtQuick\nQtObject {required property var editor}')
   for name,code in {'StyledText':'Text {font.pixelSize:14}', 'MaterialSymbol':'Text {property real iconSize:16; font.family:"Material Symbols Rounded"; font.pixelSize:iconSize}', 'ToolbarTextField':'TextField {}','StyledComboBox':'ComboBox {property int buttonRadius}'}.items():
    (widgets/f'{name}.qml').write_text('import QtQuick\nimport QtQuick.Controls\n'+code)
   (r/'modules/common/Appearance.qml').write_text('''pragma Singleton
import QtQuick
import Quickshell
Singleton {
 property bool reduceMotion:true
 property var m3colors: ({darkmode:true,m3onSurface:"#ddd",m3onSurfaceVariant:"#bbb",m3outline:"#aaa",m3surfaceContainerHigh:"#333",m3surfaceContainerHighest:"#444"})
 property var colors: ({colLayer0:"#181818",colLayer1:"#222",colLayer2:"#333",colLayer3:"#444",colLayer2Hover:"#484848",
  colOnLayer1:"#fff",colSubtext:"#aaa",colPrimary:"#abc",colPrimaryHover:"#abd",colPrimaryActive:"#cde",colOnPrimary:"#111",
  colSecondaryContainer:"#345",colSecondaryContainerHover:"#456",colOnSecondaryContainer:"#def"})
 property var font: ({pixelSize:{normal:14,large:18}})
 property var rounding: ({normal:12,small:8})
}''')
   agenda = r/'services/UnifiedAgenda.qml'
   agenda.write_text(agenda.read_text().rstrip()[:-1]+'''
 property var eventItems: agendaItems.filter(item => item.kind === "event")
 property int openLocalTaskCount: Todo.list.length
 property int openRemoteTaskCount: remoteTasks.length
 property bool mutationBusy:false
 property bool serviceAvailable:true
 property bool loading:false
 property string lastError:""
 property var accounts:[{id:"test"}]
 property int refreshCount:0
 function refresh(){refreshCount++}
 function hasTaskForExternalId(key){return Todo.list.some(item=>item.externalId===key)}
 function addEventAsTask(item){Todo.addTask(item.title, "Calendar", item.timestamp, "calendar", {externalId:"event:"+item.externalId})}
}''')
  (r/'GlobalStates.qml').write_text('pragma Singleton\nimport QtQuick\nimport Quickshell\nSingleton {property string lastOverlay:"";property string lastPage:"";function openOverlayWidget(id){lastOverlay=id;}function openSettingsPage(id,sub){lastPage=id;}}')
  (r/'services/TimerService.qml').write_text('pragma Singleton\nimport QtQuick\nimport Quickshell\nSingleton {property bool countdownRunning:false;property int countdownSecondsLeft:300;function toggleCountdown(){countdownRunning=!countdownRunning;}function resetCountdown(){countdownRunning=false;}}')
  (r/'shell.qml').write_text('import QtQuick\nimport Quickshell\nimport qs\nimport qs.services\nimport qs.modules.common\nimport "modules/ii/sidebarLeft"\n'+('import "modules/ii/overlay/notes"\n' if 'modules/ii/overlay/notes/NotesContent.qml' in files else '')+'ShellRoot {\n'+body+'\n}')
  env={**os.environ,'QT_QPA_PLATFORM':'offscreen','QSG_RHI_BACKEND':'software','XDG_STATE_HOME':str(r/'state'),'XDG_CONFIG_HOME':str(r/'config'),'XDG_CACHE_HOME':str(r/'cache')}
  env.pop('WAYLAND_DISPLAY',None)
  try:
   out=subprocess.run(['qs','-p',str(r),'--no-color'],env=env,capture_output=True,text=True,timeout=10)
  except subprocess.TimeoutExpired as exc:
   raise AssertionError((exc.stdout or b'').decode()+(exc.stderr or b'').decode()) from exc
  text=out.stdout+out.stderr;print(text)
  assert out.returncode==0 and 'EXPANSION_PASS' in text,text
  assert not any(x in text for x in ['TypeError','ReferenceError','Binding loop','Failed to load configuration']),text

if __name__=='__main__':
 run('''
 QtObject {id: saved; property string leftTab: "calculator"}
 SidebarNavigation {id: nav; sidebarState:saved}
 Timer {interval:100;running:true;onTriggered: {
  nav.restore();if(nav.surface!=="tools"||nav.subpage!=="calculator"||saved.leftTab!=="calculator")throw Error("selected tool restoration");
  nav.back();if(nav.subpage!=="")throw Error("back");nav.select("tasks");nav.restore();if(nav.surface!=="tasks")throw Error("reopen reset");
  saved.leftTab="unknown";nav.restore();if(nav.surface!=="today")throw Error("unknown default");
  saved.leftTab="practice";nav.restore();if(nav.surface!=="tools"||nav.subpage!=="practice")throw Error("practice restoration");
  nav.select("today");nav.step(1);if(saved.leftTab!=="tasks")throw Error("keyboard persistence");nav.step(-1);if(saved.leftTab!=="today")throw Error("keyboard back");
  console.log("EXPANSION_PASS navigation");Qt.quit();
 }}
 ''',['modules/ii/sidebarLeft/SidebarNavigation.qml'])

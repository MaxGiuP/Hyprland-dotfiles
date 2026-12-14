from expansion_sidebar_runtime import run
run('''
 function find(o,n){if(o.objectName===n)return o;for(let c of o.children??[]){let v=find(c,n);if(v)return v;}return null;}
 QtObject {id:scope;property bool pin:false;property bool extend:false;property bool detach:false;property bool panelActive:true}
 Window {visible:true;width:400;height:680;SidebarLeftContent {id:sidebar;anchors.fill:parent;scopeRoot:scope}}
 property int phase:0
 Timer {interval:300;running:true;repeat:true;onTriggered:{
  if(phase===0){
   if(sidebar.currentSurface!=="tools"||sidebar.currentSubpage!=="calculator"||!find(sidebar,"legacyCalculator"))throw Error("shortcut migration and loaded page");
   find(sidebar,"sidebarBack").clicked();if(sidebar.currentSubpage!=="")throw Error("clear Back");phase++;return;
  }
  if(phase===1){
   if(find(sidebar,"toolsSearch")?.visible)throw Error("Tools search should start collapsed");
   if(!sidebar.tools.every(tool=>find(sidebar,"tool_"+tool.id)))throw Error("Entire tools list is visible without a filter");
   phase++;return;
  }
  find(sidebar,"tool_clipboard").clicked();if(GlobalStates.lastPage!=="clipboard")throw Error("settings routing");
  find(sidebar,"nav_today").clicked();if(Persistent.states.sidebar.leftTab!=="today")throw Error("persist nav");
  Persistent.states.sidebar.leftTab="calculator";if(sidebar.currentSurface!=="tools"||sidebar.currentSubpage!=="calculator")throw Error("calculator shortcut");
  sidebar.step(1);if(sidebar.currentSurface!=="assist")throw Error("step");
  if(!sidebar.selectSurface("today")||sidebar.currentSurface!=="today"||Persistent.states.sidebar.leftTab!=="today")throw Error("direct dashboard navigation");
  if(sidebar.selectSurface("invalid")||sidebar.currentSurface!=="today")throw Error("reject invalid surface");
  console.log("EXPANSION_PASS sidebar page");Qt.quit();
 }}
''',['modules/ii/sidebarLeft/SidebarNavigation.qml','modules/ii/sidebarLeft/SidebarLeftContent.qml','modules/ii/sidebarLeft/TodayPage.qml','modules/ii/sidebarLeft/TaskBoardPage.qml','modules/ii/sidebarRight/calendar/agenda_dates.js','services/Todo.qml','services/TaskBoard.qml'])

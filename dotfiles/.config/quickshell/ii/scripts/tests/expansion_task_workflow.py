"""Exercise local task and agenda workflows using an isolated QuickShell profile."""
from expansion_sidebar_runtime import run

run('''
 Window { visible:true; width:320; height:700
  TaskBoardPage { id:board; anchors.fill:parent }
 }
 function find(o,n){
  if(o.objectName===n)return o;
  for(let c of o.children??[]){let v=find(c,n);if(v)return v;}
  return null;
 }
 function get(name) {
  const item = find(board, name);
  if (!item) throw Error("Missing " + name);
  return item;
 }
 function check(value, label){ if (!value) throw Error(label); }
 property var preload: TaskBoard.cards
 property int phase: 0
 Timer { interval: 150; running:true; repeat:true; onTriggered:{
  try {
   if(phase===0) {
    check(get("taskTab_board").toggled, "board default");
    get("taskCapture").text = "  A draft  ";
    get("edit_local:a").clicked();
    get("editorTitle").text = "Review";
    get("editorNotes").text = "Check layout";
    get("editorDate").text = "2029-02-29";
    get("editorTime").text = "12:15";
    check(!get("saveTask").enabled, "bad date");
    get("editorDate").text = "2028-02-29";
    get("editorTime").text = "24:00";
    check(!get("saveTask").enabled, "bad time");
    get("editorTime").text = "12:15";
    check(get("saveTask").enabled, "valid due date");
    get("saveTask").clicked();
    const item=Todo.list.find(x=>x.id==="a");
    check(item.title==="Review" && item.description==="Check layout" && item.content==="Review", "edit in place");
    check(item.dueAt===new Date(2028,1,29,12,15).getTime(), "local due time");
    check(get("taskCapture").text.trim()==="A draft", "keep draft through editing");
    get("addTask").clicked();
    check(Todo.list.some(x=>x.title==="A draft"), "capture");
    check(!get("toggle_remote:locked").enabled, "read only");
    get("toggle_local:a").clicked();
    check(Todo.list.find(x=>x.id==="a").done, "one-click completion");
    get("taskTab_activity").clicked();
   } else if(phase===1) {
    check(board.currentTab==="activity","activity route");
    check(get("activity_local:a").visible,"show actual task");
    check(Todo.list.find(x=>x.id==="a").lastAction==="completed", "completion recorded");
    get("activityToggle_local:a").clicked();
    check(Todo.list.find(x=>x.id==="a").lastAction==="reopened", "activity action");
    const event={kind:"event",externalId:"meeting",calId:"work",title:"Call",timestamp:Date.now()+1800000,description:"Agenda"};
    UnifiedAgenda.agendaItems=[event,{kind:"task",title:"Wrong type"}];
    board.showTab("events",event);
   } else if(phase===2) {
    check(board.currentTab==="events", "event route");
    check(get("eventDetails_0").visible && !find(board,"eventDetails_1"),"selected event");
    get("eventTask_0").clicked();
    check(Todo.list.some(x=>x.title==="Call" && x.externalId==="event:meeting"),"event action");
    check(!get("eventTask_0").enabled, "duplicate prevention");
    get("refreshEvents").clicked();
    check(UnifiedAgenda.refreshCount===1, "explicit refresh");
    board.showTab("board");
    Todo.refresh();
   } else {
    const item=Todo.list.find(x=>x.id==="a");
    check(item.title==="Review" && item.lastAction==="reopened" && !item.done, "disk roundtrip");
    check(!Todo.updateTask("missing","stale","",0), "no accidental create");
    check(!Todo.updateTask("a","  ","",0), "blank title");
    get("newTaskDetails").clicked();
    get("editorTitle").text="Schedule";
    get("dueTomorrow").clicked();
    get("saveTask").clicked();
    check(Todo.list.some(x=>x.title==="Schedule" && x.dueAt>Date.now()), "date preset");
    console.log("EXPANSION_PASS task workflows");
    Qt.quit();
   }
   phase++;
  } catch(error){ console.error(error);Qt.quit(); }
 }}
''', ['modules/ii/sidebarLeft/TaskBoardPage.qml', 'services/Todo.qml', 'services/TaskBoard.qml'])

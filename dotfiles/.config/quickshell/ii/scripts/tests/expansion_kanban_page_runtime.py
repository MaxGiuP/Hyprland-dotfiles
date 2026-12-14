from expansion_sidebar_runtime import run
run('''
 function find(o,n){if(o.objectName===n)return o;for(let c of o.children??[]){let v=find(c,n);if(v)return v;}return null;}
 Window {id: win;visible:true;width:400;height:680;TaskBoardPage {id:board;anchors.fill:parent}}
 Timer {interval:600;running:true;onTriggered:{
  find(board,"taskCapture").text="Captured fixture";find(board,"addTask").clicked();
  if(!Todo.list.some(x=>x.title==="Captured fixture"))throw Error("capture action");
  find(board,"laneSelect_local:a").currentIndex=1;find(board,"laneSelect_local:a").activated(1);
  if(TaskBoard.preferences.lanes["local:a"]!=="doing")throw Error("lane control");
  console.log("EXPANSION_PASS board page");Qt.quit();
 }}
''',['modules/ii/sidebarLeft/SidebarNavigation.qml','modules/ii/sidebarLeft/TaskBoardPage.qml','services/Todo.qml','services/TaskBoard.qml'])

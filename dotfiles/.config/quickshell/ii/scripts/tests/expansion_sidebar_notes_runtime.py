from expansion_sidebar_runtime import run
run('''
 property var preload: Todo.list
 function find(o,n){if(o.objectName===n)return o;for(let c of o.children??[]){let v=find(c,n);if(v)return v;}return null;}
 Window {visible:true;width:400;height:400;NotesContent {id:notes;anchors.fill:parent}}
 Timer {interval:600;running:true;onTriggered:{
  const page=notes;const before=page.content;page.applySelection(27,11);
  find(page,"noteToTask").clicked();
  if(Todo.list[2].title!=="fixture bullet"||page.content!==before)throw Error("selected note task preserves notes "+JSON.stringify({task:Todo.list[2],before:before,after:page.content}));
  page.applySelection(0,0);find(page,"noteToTask").clicked();if(Todo.list[3].title!=="First line")throw Error("current line capture");
  console.log("EXPANSION_PASS notes page");Qt.quit();
 }}
''',['modules/ii/sidebarLeft/SidebarNavigation.qml','modules/ii/overlay/notes/NotesContent.qml','services/Todo.qml','services/TaskBoard.qml'])

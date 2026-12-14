from expansion_sidebar_runtime import run
run('''
 property var preload: TaskBoard.cards
 Timer {interval:500;running:true;onTriggered:{
  if(TaskBoard.cards.length!==4)throw Error("preserve local + remote");
  TaskBoard.move("local:a","doing");if(TaskBoard.lane(TaskBoard.cards[0])!=="doing"||Todo.list[0].done)throw Error("doing");
  Todo.list=Todo.list.slice().reverse();TaskBoard.move("local:a","done");if(!Todo.list.find(x=>x.id==="a").done||Todo.list.find(x=>x.id==="b").done)throw Error("stable identity");
  TaskBoard.move("local:a","todo");if(Todo.list.find(x=>x.id==="a").done)throw Error("reopen");
  if(TaskBoard.move("remote:locked","done"))throw Error("read only");
  TaskBoard.move("remote:remote-1","done");if(UnifiedAgenda.calls.length!==1||!UnifiedAgenda.calls[0].done)throw Error("remote API");
  if(TaskBoard.lane(TaskBoard.cards.find(x=>x.key==="remote:remote-1"))!=="todo")throw Error("optimistic remote success");
  UnifiedAgenda.taskMutationFinished("complete","remote-1",false,"fixture failure");if(!TaskBoard.error)throw Error("failure feedback");
  TaskBoard.move("local:a","doing");const stored=Config.options.desktopExpansion.kanban;
  if(stored.lanes["local:a"]!=="doing"||!Config.options.desktopExpansion.other.keep)throw Error("persist/isolation");
  if(!TaskBoard.addNoteText(" - Follow up\\nfixture detail")||TaskBoard.addNoteText("  "))throw Error("notes capture");
  if(Todo.list[2].title!=="Follow up"||Todo.list[2].description!=="fixture detail")throw Error("note content");
  console.log("EXPANSION_PASS board");Qt.quit();
 }}
''',['modules/ii/sidebarLeft/SidebarNavigation.qml','services/Todo.qml','services/TaskBoard.qml'])

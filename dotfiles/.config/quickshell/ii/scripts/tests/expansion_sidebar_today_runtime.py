from expansion_sidebar_runtime import run
run('''
 function find(o,n){if(o.objectName===n)return o;for(let c of o.children??[]){let v=find(c,n);if(v)return v;}return null;}
 Window {visible:true;width:400;height:680;TodayPage {id:today;anchors.fill:parent;onOpenTool: (id)=> {if(id!=="calculator")throw Error("tool routing");}}}
 Timer {interval:600;running:true;onTriggered:{
  find(today,"todayCapture").text="Today fixture";find(today,"todayAdd").clicked();if(!Todo.list.some(x=>x.title==="Today fixture"))throw Error("today capture");
  find(today,"todayNotes").clicked();if(GlobalStates.lastOverlay!=="notes")throw Error("notes route");
  find(today,"todayTimer").clicked();if(!TimerService.countdownRunning)throw Error("timer API");
  today.togglePin("calculator");if(!today.pinnedActions.includes("calculator"))throw Error("pin persistence");
  const now=Date.now();UnifiedAgenda.agendaItems=[{kind:"event",title:"Late",timestamp:now+900000},{kind:"event",title:"Early",timestamp:now+300000},{kind:"event",title:"Middle",timestamp:now+600000}];
  if(today.nextEvents.map(e=>e.title).join(",")!=="Early,Middle,Late")throw Error("upcoming agenda chronological order");
  console.log("EXPANSION_PASS today");Qt.quit();
 }}
''',['modules/ii/sidebarLeft/SidebarNavigation.qml','modules/ii/sidebarLeft/TodayPage.qml','services/Todo.qml','services/TaskBoard.qml'])

from expansion_markets_runtime import run
run('''
 Window {visible:true;width:400;height:650;SidebarMarketsCard {id:card;width:400}}
 Timer {interval:100;running:true;onTriggered:{
 SidebarMarkets.backendCommand=["python","-c","import time;time.sleep(3)"];
 card.setPreferences({enabled:true});card.panelActive=true;
 started.start();}}
 Timer {id:started;interval:100;onTriggered:{if(!SidebarMarkets.busy)throw Error("start failed");card.panelActive=false;reopen.start();}}
 Timer {id:reopen;interval:200;onTriggered:{card.panelActive=true;verified.start();}}
 Timer {id:verified;interval:100;onTriggered:{if(!SidebarMarkets.busy)throw Error("aborted request suppressed reopen");card.panelActive=false;console.log("EXPANSION_PASS cancellation");Qt.quit();}}
''')

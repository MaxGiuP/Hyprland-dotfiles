from expansion_markets_runtime import run
run('''
 Window {visible:true;width:400;height:600;SidebarMarketsCard {id:card;width:400}}
 Timer {interval:100;running:true;onTriggered:{SidebarMarkets.backendCommand=["python","-c","print('not json')"];card.setPreferences({enabled:true});card.panelActive=true;check.start();}}
 Timer {id:check;interval:500;onTriggered:{if(SidebarMarkets.error!=="Market data unavailable"||SidebarMarkets.quotes.length!==0)throw Error("false success on bad transport");card.setPreferences({enabled:false});card.panelActive=false;if(SidebarMarkets.active)throw Error("disabled demands network");console.log("EXPANSION_PASS unavailable");Qt.quit();}}
''')

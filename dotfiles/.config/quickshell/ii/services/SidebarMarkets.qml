pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
Singleton {
 id: root
 readonly property var preferences: Config.options?.desktopExpansion?.sidebarWidgets?.markets ?? ({})
 readonly property bool enabled: preferences.enabled === true
 readonly property var symbols: preferences.symbols ?? ["^FTSE", "^GSPC"]
 property var consumers: ({})
 readonly property bool active: enabled && Object.keys(consumers).length > 0
 property var quotes: []
 property string error: ""
 property string provider: "Yahoo Finance (public chart)"
 property double updatedAt: 0
 property double attemptedAt: 0
 property var backendCommand: ["python3", Qt.resolvedUrl("../scripts/desktop_expansion/markets.py").toString().replace("file://", "")]
 readonly property bool busy: fetcher.running
 function acquire(token) { consumers = Object.assign({}, consumers, {[token]:true}); }
 function release(token) { let next=Object.assign({},consumers);delete next[token];consumers=next; }
 function refresh() {
  if (!active || busy) return;
  attemptedAt=Date.now(); error="";
  fetcher.command=backendCommand.concat(["--symbols", symbols.join(",")]);fetcher.running=true;
 }
 onActiveChanged: { if(active && Date.now()-attemptedAt>=900000)refresh();else if(!active && fetcher.running){attemptedAt=0;fetcher.running=false;} }
 onSymbolsChanged: {quotes=[];attemptedAt=0;if(active)refresh();}
 Timer {interval:900000;repeat:true;running:root.active;onTriggered:root.refresh()}
 Process {
  id:fetcher
  property string requestedSymbols: ""
  onRunningChanged: if(running)requestedSymbols=root.symbols.join(",")
  stdout:StdioCollector {onStreamFinished:{
   if(!root.active || fetcher.requestedSymbols!==root.symbols.join(","))return;
   try {let data=JSON.parse(text);root.quotes=data.quotes??[];root.error=data.error??"";root.provider=data.provider??root.provider;root.updatedAt=data.updatedAt??0;}
   catch(e){root.error="Market data unavailable";}
  }}
  onExited: code => {if(root.active && code!==0)root.error="Market provider unavailable";if(root.active && requestedSymbols!==root.symbols.join(","))Qt.callLater(root.refresh);}
 }
}

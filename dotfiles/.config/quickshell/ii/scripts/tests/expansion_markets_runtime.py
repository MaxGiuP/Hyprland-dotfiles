"""Actual offscreen Qt cards + Process transport; isolated preferences/cache."""
from pathlib import Path
import os,shutil,subprocess,tempfile
BASE=Path(__file__).resolve().parents[2]
def run(body, weather=False):
 with tempfile.TemporaryDirectory(prefix='expansion-market-') as d:
  r=Path(d)
  files=['modules/ii/sidebarLeft/SidebarWeatherCard.qml'] if weather else ['modules/ii/sidebarLeft/SidebarMarketsCard.qml','services/SidebarMarkets.qml','scripts/desktop_expansion/markets.py']
  for f in files:
   assert (BASE/f).exists(),f+' missing'
   p=r/f;p.parent.mkdir(parents=True,exist_ok=True);shutil.copy2(BASE/f,p)
  def put(f,s):
   p=r/f;p.parent.mkdir(parents=True,exist_ok=True);p.write_text(s)
  put('modules/common/Config.qml','pragma Singleton\nimport QtQuick\nimport Quickshell\nSingleton {property QtObject options: QtObject {property var desktopExpansion: ({keep:42})}}')
  put('modules/common/Appearance.qml','pragma Singleton\nimport QtQuick\nimport Quickshell\nSingleton {property var colors: ({colLayer1:"#202020",colOnLayer1:"white",colSubtext:"#aaa",colPrimary:"#abcdef"});property var rounding: ({normal:12})}')
  put('modules/common/SettingsCatalog.qml','pragma Singleton\nimport QtQuick\nimport Quickshell\nSingleton {function indexOf(s){return s==="services"?7:-1;}}')
  put('modules/common/widgets/MaterialSymbol.qml','import QtQuick\nText {property int iconSize:24}')
  put('GlobalStates.qml','pragma Singleton\nimport QtQuick\nimport Quickshell\nSingleton {property int page:-1;property int sub:-1;function openSettingsPage(p,s){page=p===\"services\"?7:-1;sub=s;}}')
  put('services/Weather.qml','pragma Singleton\nimport QtQuick\nimport Quickshell\nSingleton {property string city:"London";property int calls:0;property var data: ({temp:"12°C",tempFeelsLike:"10°C",precip:"0 mm",wind:"8 km/h",humidity:"70%",wCode:3,hourly:[{time:"12:00",temp:"13°C",wCode:3},{time:"13:00",temp:"14°C",wCode:0},{time:"14:00",temp:"15°C",wCode:0},{time:"15:00",temp:"16°C"}]});function getData(){calls++;}}')
  put('fixture.py','import json\nprint(json.dumps({"provider":"fixture","quotes":[{"symbol":"^FTSE","name":"FTSE 100","price":10552.05,"currency":"GBP","unit":"points","quotedAt":1791560129,"fetchedAt":1791749775,"stale":True}],"error":"","updatedAt":1791749775}))')
  put('shell.qml','import QtQuick\nimport Quickshell\nimport qs\nimport qs.services\nimport qs.modules.common\nimport "modules/ii/sidebarLeft"\nShellRoot {function find(o,n){if(o.objectName===n)return o;for(let c of o.children??[]){let v=find(c,n);if(v)return v;}return null;}\n'+body+'\n}')
  env={**os.environ,'QT_QPA_PLATFORM':'offscreen','QSG_RHI_BACKEND':'software','XDG_CONFIG_HOME':d+'/config','XDG_CACHE_HOME':d+'/cache','XDG_STATE_HOME':d+'/state'};env.pop('WAYLAND_DISPLAY',None)
  try:p=subprocess.run(['qs','-p',d,'--no-color'],env=env,capture_output=True,text=True,timeout=12)
  except subprocess.TimeoutExpired as exc:raise AssertionError(str(exc.stdout)+str(exc.stderr)) from exc
  text=p.stdout+p.stderr;print(text)
  assert p.returncode==0 and 'EXPANSION_PASS' in text,text
  assert not any(x in text for x in ['ReferenceError','TypeError','Binding loop','Failed to load']),text
if __name__=='__main__':
 run('''
 Window {visible:true;width:400;height:650;SidebarMarketsCard {id:card;anchors.fill:parent}}
 Timer {interval:100;running:true;onTriggered:{
 if(SidebarMarkets.enabled||SidebarMarkets.active)throw Error("default network opt-out");
 SidebarMarkets.backendCommand=["python",Qt.resolvedUrl("fixture.py").toString().replace("file://","")];
 card.setPreferences({enabled:true,symbols:["^FTSE","^GSPC"]});if(Config.options.desktopExpansion.keep!==42)throw Error("clone lost unrelated prefs");
 card.panelActive=true; SidebarMarkets.acquire("second");SidebarMarkets.release("second");if(!SidebarMarkets.active)throw Error("shared demand lost");check.start();}}
 Timer {id:check;interval:800;onTriggered:{if(SidebarMarkets.quotes.length!==1)throw Error("Process data absent");if(find(card,"marketRow0").text.indexOf(" local")<0)throw Error("timestamp timezone absent");if(find(card,"marketRow0").text.indexOf("10552.05")<0)throw Error("real quote not rendered");card.panelActive=false;if(SidebarMarkets.active)throw Error("closed polling");console.log("EXPANSION_PASS markets");Qt.quit();}}
 ''')

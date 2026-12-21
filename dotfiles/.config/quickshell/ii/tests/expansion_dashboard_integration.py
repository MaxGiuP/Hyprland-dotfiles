"""Real Today/navigation/cards/Material fixture; only services and preferences faked.
No live shell or live state. Screenshots are written to an explicit evidence directory.
"""
from pathlib import Path
import os
import subprocess
import tempfile
import re

ROOT = Path(__file__).resolve().parents[1]
EVIDENCE = Path(os.environ.get('DASHBOARD_EVIDENCE', '/tmp/expansion-dashboard-evidence'))


def run():
    EVIDENCE.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix='dashboard-integration-') as temporary:
        r = Path(temporary)
        def put(path, text):
            target = r / path
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_text(text)
        files = ['TodayPage', 'DashboardWidgets', 'SidebarLeftContent', 'SidebarNavigation']
        files += ['SidebarWeatherCard', 'SidebarNewsCard', 'SidebarMarketsCard']
        for name in files:
            path = f'modules/ii/sidebarLeft/{name}.qml'
            put(path, (ROOT / path).read_text())
        for path in ['modules/common/Appearance.qml', 'modules/common/functions/ColorUtils.qml',
                     'modules/common/widgets/StyledText.qml', 'modules/common/widgets/MaterialSymbol.qml',
                     'modules/common/widgets/RippleButton.qml', 'scripts/desktop_expansion/sidebar_widgets.js']:
            put(path, (ROOT / path).read_text())
        put('modules/common/Config.qml', '''pragma Singleton
import QtQuick
import Quickshell
Singleton {
 property QtObject options: QtObject {
  property QtObject accessibility: QtObject {property bool reduceMotion:false;property real textScale:1;property string cursorTheme:"";property int cursorSize:24}
  property var appearance: ({transparency:{enable:false,automatic:false,contentTransparency:0,backgroundTransparency:0},fonts:{}})
  property var background: ({wallpaperPath:"",thumbnailPath:""})
  property var bar: ({cornerStyle:0,bottom:false})
  property var sidebar: ({translator:{enable:false}})
  property var policies: ({ai:0})
  property var desktopExpansion: ({sidebar:{todayActions:["calculator"]},sidebarWidgets:{order:["weather","news","markets"],markets:{enabled:true}}})
 }
}''')
        put('modules/common/Persistent.qml', '''pragma Singleton
import QtQuick
import Quickshell
Singleton {property bool ready:true;property QtObject states:QtObject {property QtObject sidebar:QtObject {property string leftTab:"today"}}}''')
        put('GlobalStates.qml', '''pragma Singleton
import QtQuick
import Quickshell
Singleton {property bool sidebarLeftOpen:false;function openSettingsPage(id,sub){} function openOverlayWidget(id){}}''')
        for name in ['Calculator', 'Translator', 'KdeConnect', 'AgentDesk', 'AiHarness', 'TaskBoardPage']:
            put(f'modules/ii/sidebarLeft/{name}.qml', 'import QtQuick\nItem {property var scopeRoot;function focusActiveItem(){}}')
        put('services/TaskBoard.qml', '''pragma Singleton
import QtQuick
import Quickshell
Singleton {property string error:"";property var cards:[{key:"one",title:"Review tomorrow’s priorities",done:false},{key:"two",title:"Prepare notes for the weekly check-in",done:false}];function addTask(text){return false} function move(key,column){}}''')
        put('services/UnifiedAgenda.qml', '''pragma Singleton
import QtQuick
import Quickshell
Singleton {property string mutationError:"";property var agendaItems:[{kind:"event",title:"Team check-in",timestamp:Date.now()+3600000,endAt:Date.now()+7200000}];function openSidebarCalendar(){}}''')
        put('services/TimerService.qml', '''pragma Singleton
import QtQuick
import Quickshell
Singleton {property int countdownSecondsLeft:1500;property bool countdownRunning:false;function toggleCountdown(){} function resetCountdown(){}}''')
        put('services/Weather.qml', '''pragma Singleton
import QtQuick
import Quickshell
Singleton {property string city:"London";property var data:({city:"London",temp:"14°C",tempFeelsLike:"12°C",wCode:2,precip:"10%",wind:"12 km/h",humidity:"68%",lastRefresh:"10:20",hourly:[{time:"11:00",temp:"15°C",wCode:2},{time:"12:00",temp:"16°C",wCode:0},{time:"13:00",temp:"16°C",wCode:3}]});function getData(){}}''')
        demand = '''property var consumers:[];property int requests:0;
 function acquire(token){if(!consumers.includes(token)){consumers=consumers.concat([token]);requests++;}}
 function release(token){consumers=consumers.filter(x=>x!==token);}
 function refresh(){requests++;}'''
        put('services/SidebarNews.qml', '''pragma Singleton
import QtQuick
import Quickshell
Singleton {property bool enabled:true;property bool busy:false;property string error:"";
 property var items:[{title:"Public transport improvements announced for UK cities",source:"BBC UK",url:"https://example.org/one",published:"2026-10-11T10:00:00Z"},{title:"New research explores lower-energy computing",source:"BBC Technology",url:"https://example.org/two",published:"2026-10-11T09:30:00Z"}];
 property var feeds:["https://example.org/rss"];property var feedStates:[];
 function openArticle(url){} function save(p){} function setFeed(i,url){return true} function removeFeed(i){} function reset(){}
 ''' + demand + '}')
        put('services/SidebarMarkets.qml', '''pragma Singleton
import QtQuick
import Quickshell
Singleton {property bool enabled:true;property bool busy:false;property string error:"";property string provider:"Public fixture quotes";property real updatedAt:1791714000;
 property var symbols:["^FTSE","^GSPC"];property var quotes:[{name:"FTSE 100",price:8200.12,unit:"points",currency:"GBP",quotedAt:1791714000,stale:true},{name:"S&P 500",price:5600.34,unit:"points",currency:"USD",quotedAt:1791714000,stale:true}];
 ''' + demand + '}')
        # Exercise the actual production activity bindings without loading its
        # Hyprland controllers or registering global shortcuts.
        window_source = (ROOT/'modules/ii/sidebarLeft/SidebarLeft.qml').read_text()
        def binding(pattern):
            match = re.search(pattern, window_source)
            assert match is not None, f'Activity contract missing: {pattern}'
            return match.group(1)
        scope_binding = binding(r'readonly property bool panelActive: (sidebarContent[^\n]+)')
        attached_binding = binding(r'readonly property bool panelActive: (panelWindow.visible\s*&&[^\n]+)')
        detached_binding = binding(r'readonly property bool panelActive: (detachedSidebarWindow.visible)')
        put('shell.qml', SHELL.replace('EVIDENCE_DIR', str(EVIDENCE)).replace('SCOPE_ACTIVITY',scope_binding).replace('ATTACHED_ACTIVITY',attached_binding).replace('DETACHED_ACTIVITY',detached_binding))
        env = {**os.environ, 'QT_QPA_PLATFORM':'offscreen', 'QSG_RHI_BACKEND':'software',
               'QT_QUICK_CONTROLS_STYLE':'Material', 'II_STANDALONE_APP':'1',
               'XDG_CONFIG_HOME':str(r/'config'), 'XDG_STATE_HOME':str(r/'state'),
               'XDG_CACHE_HOME':str(r/'cache')}
        env.pop('WAYLAND_DISPLAY', None)
        try:
            result = subprocess.run(['qs', '-p', str(r), '--no-color'], env=env, capture_output=True, text=True, timeout=25)
        except subprocess.TimeoutExpired as error:
            raise AssertionError((error.stdout or b'').decode() + (error.stderr or b'').decode()) from error
        output = result.stdout + result.stderr
        print(output)
        (EVIDENCE/'runtime.log').write_text(output)
        assert result.returncode == 0 and 'DASHBOARD_INTEGRATION_PASS' in output, output
        assert not any(term in output for term in ['TypeError', 'ReferenceError', 'Binding loop', 'Unable to assign', 'Failed to load', 'Cannot assign']), output
        for size in ['1080', '1440']:
            for position in ['top', 'feeds']:
                assert (EVIDENCE/f'today-{size}-{position}.png').stat().st_size > 1000


SHELL = '''import QtQuick
import QtQuick.Controls.Material
import Quickshell
import qs
import qs.modules.common
import qs.services
import "modules/ii/sidebarLeft"
ShellRoot {
 id: test
 property int phase:0
 property int shots:0
 property bool capturing:false
 property bool normalMotionSeen:false
 function check(value,message){if(!value)throw Error(message);}
 function find(o,n){if(o.objectName===n)return o;for(let c of o.children??[]){let v=find(c,n);if(v)return v;}return null;}
 function shot(size,position,after){capturing=true;host.contentItem.grabToImage(result=>{check(result.saveToFile("EVIDENCE_DIR/today-"+size+"-"+position+".png"),"screenshot");shots++;capturing=false;after();});}
 QtObject {id:screenScope;property bool flyoutOpen:false;property bool pinnedWindowOpen:false}
 QtObject {id:panelWindow;property bool visible:true}
 QtObject {id:detachedSidebarWindow;property bool visible:false}
 QtObject {id:scope;property bool pin:false;property Item sidebarContent:sidebar;readonly property bool panelActive:SCOPE_ACTIVITY}
 Window {
  id:host;visible:true;width:Appearance.sizes.sidebarWidth;height:1025;color:Appearance.colors.colLayer0
  Item {id:attachedHost;anchors.fill:parent;readonly property bool panelActive:ATTACHED_ACTIVITY}
  Item {id:detachedHost;anchors.fill:parent;readonly property bool panelActive:DETACHED_ACTIVITY}
  SidebarLeftContent {id:sidebar;parent:attachedHost;scopeRoot:scope;anchors.fill:parent}
 }
 Timer {interval:10;running:true;repeat:true;onTriggered:{
  let page=find(sidebar,"sidebarPageLoader");
  if(!Appearance.reduceMotion&&page&&page.opacity>0&&page.opacity<1)test.normalMotionSeen=true;
 }}
 Timer {interval:350;running:true;repeat:true;onTriggered:{
  if(capturing)return;
  let today=find(sidebar,"todayPage");
  if(phase===0){
   check(today!==null,"Today loaded");check(!today.panelActive,"closed panel inactive");
   check(SidebarNews.requests===0&&SidebarMarkets.requests===0,"no hidden requests");
   screenScope.flyoutOpen=true;phase++;return;
  }
  let weather=find(sidebar,"dashboardLoader_weather"), news=find(sidebar,"dashboardLoader_news"), markets=find(sidebar,"dashboardLoader_markets");
  if(phase===1){
   check(weather?.item&&news?.item&&markets?.item,"three real cards");
   check(weather.item.panelActive&&news.item.panelActive&&markets.item.panelActive,"activity propagation");
   check(SidebarNews.consumers.length===1&&SidebarMarkets.consumers.length===1,"one visible consumer");
   check(today.Material.theme===Material.Dark,"real Material dark theme");
   check(today.contentWidth<=today.width,"no horizontal overflow");
   for(let card of [weather,news,markets])check(card.width<=today.availableWidth&&card.height>0,"real card geometry");
   check(today.contentHeight>today.availableHeight,"scrollable secondary feeds");
   shot("1080","top",()=>{today.contentItem.contentY=today.contentHeight-today.availableHeight;phase++;});return;
  }
  if(phase===2){
   check(markets.mapToItem(host.contentItem,0,markets.height).y<=host.height+1,"last market option reachable");
   shot("1080","feeds",()=>{host.height=1390;today.contentItem.contentY=0;phase++;});return;
  }
  if(phase===3){shot("1440","top",()=>{today.contentItem.contentY=today.contentHeight-today.availableHeight;phase++;});return;}
  if(phase===4){shot("1440","feeds",()=>{screenScope.flyoutOpen=false;phase++;});return;}
  if(phase===5){
   check(!weather.item&&!news.item&&!markets.item,"closed unloads cards");
   check(SidebarNews.consumers.length===0&&SidebarMarkets.consumers.length===0,"closed releases demand");
   // The actual hosting window, not the unrelated global flyout flag, is authoritative.
   check(!GlobalStates.sidebarLeftOpen,"global closed fixture");scope.pin=true;screenScope.pinnedWindowOpen=true;phase++;return;
  }
  if(phase===6){check(news.item.panelActive&&markets.item.panelActive,"pinned visible demand");scope.pin=false;screenScope.pinnedWindowOpen=false;phase++;return;}
  if(phase===7){check(!news.item&&!markets.item,"pin hidden release");sidebar.parent=detachedHost;detachedSidebarWindow.visible=true;phase++;return;}
  if(phase===8){check(news.item.panelActive&&markets.item.panelActive,"detached window visible demand");find(sidebar,"nav_tools").clicked();phase++;return;}
  if(phase===9){check(SidebarNews.consumers.length===0&&SidebarMarkets.consumers.length===0,"navigation releases consumers");
   Config.options.accessibility.reduceMotion=true;find(sidebar,"nav_today").clicked();phase++;return;}
  if(phase===10){check(find(sidebar,"sidebarPageLoader").opacity===1,"reduce motion immediate");
   check(Appearance.animationCurves.expressiveEffectsDuration===0,"real reduce-motion animation");
   check(normalMotionSeen,"normal Material page fade really ran");
   Appearance.m3colors.darkmode=false;check(today.Material.theme===Material.Light,"light theme follows Appearance");
   Config.options.desktopExpansion={sidebarWidgets:{order:["markets","weather","news"],markets:{enabled:true},news:{enabled:false}}};phase++;return;
  }
  if(phase===11){
   check(SidebarNews.consumers.length===0,"disabled card releases consumers");
   check(find(sidebar,"todayDashboard").cardIds.join(",")==="markets,weather","enabled preference order");
   Config.options.desktopExpansion={sidebarWidgets:{order:["markets","weather","news"],markets:{enabled:true},news:{enabled:true}}};phase++;return;
  }
  if(phase===12){check(SidebarNews.consumers.length===1,"reenabled card acquires once");
   check(find(sidebar,"todayDashboard").cardIds.join(",")==="markets,weather,news","restored preference order");
   detachedSidebarWindow.visible=false;phase++;return;
  }
  if(phase===13){check(SidebarNews.consumers.length===0&&SidebarMarkets.consumers.length===0,"detached hidden releases demand");
   check(shots===4,"all screenshot callbacks complete");console.log("DASHBOARD_INTEGRATION_PASS");Qt.quit();
  }
 }}
}'''

if __name__ == '__main__':
    run()

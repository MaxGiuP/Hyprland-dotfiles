"""Load the real bar routing/content and badge with isolated boundary widgets."""
import os
from pathlib import Path
import subprocess
import tempfile
ROOT=Path(__file__).resolve().parents[2]
with tempfile.TemporaryDirectory(prefix='bar-render-') as tmp:
    stage=Path(tmp)
    def put(path,text):
        p=stage/path; p.parent.mkdir(parents=True,exist_ok=True); p.write_text(text)
    def module(name,names,singletons=()):
        put(name+'/qmldir','module '+name.replace('/','.')+'\n'+'\n'.join(('singleton ' if n in singletons else '')+n+' 1.0 '+n+'.qml' for n in names)+'\n')
    put('Quickshell/Singleton.qml','import QtQuick\nQtObject {}')
    module('Quickshell',['Singleton'])
    for n in ['BarLayouts']:
        put('qs/services/'+n+'.qml',(ROOT/('services/'+n+'.qml')).read_text().replace('../scripts/','../../scripts/'))
    put('scripts/desktop_expansion/bar_layout.js',(ROOT/'scripts/desktop_expansion/bar_layout.js').read_text())
    service_bodies={
      'Audio':'property bool muted:false; property bool micMuted:false; function toggleMute(){ muted=!muted } function incrementVolume(){} function decrementVolume(){}',
      'Notifications':'property bool silent:false; property bool automatedQuiet:false; readonly property bool effectiveSilent:silent || automatedQuiet; property int unread:0',
      'Brightness':'function getMonitorForScreen(screen){return {brightness:0.5,setBrightness:function(v){}}}',
      'Battery':'property bool available:true',
      'BluetoothStatus':'property bool available:true; property bool enabled:true; property bool connected:false',
      'Network':'property string materialSymbol:"wifi"',
    }
    for n,body in service_bodies.items(): put('qs/services/'+n+'.qml','pragma Singleton\nimport QtQuick\nQtObject { '+body+' }')
    module('qs/services',['BarLayouts']+list(service_bodies),['BarLayouts']+list(service_bodies))
    put('qs/GlobalStates.qml','pragma Singleton\nimport QtQuick\nQtObject { property bool overviewOpen:false; property bool sidebarRightOpen:false; property string sidebarRightScreen:""; property bool osdBrightnessOpen:false; property bool osdVolumeOpen:false; function toggleSidebarLeft(screen){} function toggleSidebarRight(screen){sidebarRightScreen=screen;sidebarRightOpen=!sidebarRightOpen} }')
    module('qs',['GlobalStates'],['GlobalStates'])
    put('qs/modules/common/Config.qml','''pragma Singleton
import QtQuick
QtObject { property QtObject options: QtObject {
 property var desktopExpansion: ({})
 property var bar: ({cornerStyle:0,borderless:false,showBackground:true,backgroundOpacity:0,floatStyleShadow:false,verbose:true,bottom:false,weather:{enable:true},indicators:{notifications:{showUnreadCount:true}}})
} }''')
    put('qs/modules/common/Translation.qml','pragma Singleton\nimport QtQuick\nQtObject { function tr(x){return x} }')
    put('qs/modules/common/Appearance.qml','''pragma Singleton
import QtQuick
QtObject {
 property bool reduceTransparency:false
 property var sizes: ({barHeight:48,baseBarHeight:48,hyprlandGapsOut:0,barHellaShortenScreenWidthThreshold:1000,barShortenScreenWidthThreshold:1600,barCenterSideModuleWidthHellaShortened:100,barCenterSideModuleWidthShortened:150,barCenterSideModuleWidth:200})
 property var rounding: ({small:8,full:99,screenRounding:8,windowRounding:8})
 property var font: ({pixelSize:{large:20,larger:24,smallest:10}})
 property var m3colors: ({darkmode:true,m3onSecondaryContainer:"white"})
 property var colors: ({colLayer0:"#202020",colLayer0Base:"#202020",colLayer1:"#404040",colLayer1Hover:"#505050",colOnLayer0:"white",colOutline:"gray",colOutlineVariant:"gray",colLayer0Border:"gray",colSecondaryContainer:"#606060",colOnSecondaryContainer:"white",colSecondaryContainerHover:"gray",colLayer1Active:"gray",colSecondaryContainerActive:"gray",colPrimary:"blue",colOnPrimary:"white"})
 property QtObject animation: QtObject { property QtObject elementMoveFast: QtObject { property Component colorAnimation: Component { ColorAnimation {duration:0} }; property Component numberAnimation: Component { NumberAnimation {duration:0} } } }
}''')
    module('qs/modules/common',['Config','Translation','Appearance'],['Config','Translation','Appearance'])
    put('qs/modules/common/functions/ColorUtils.qml','pragma Singleton\nimport QtQuick\nQtObject { function mix(a,b,c){return a} function applyAlpha(a,b){return a} function transparentize(a,b){return a} }')
    module('qs/modules/common/functions',['ColorUtils'],['ColorUtils'])
    basic='''import QtQuick
Item { implicitWidth:60; implicitHeight:30; property var shellScreen; property string preferredScreen; property bool alwaysShowAllResources:false; property bool showDate:true; property bool invertSide:false; property bool reveal:true; property var target; property var hoverTarget; property string icon; property string tooltipText; property string side; property color colBackground; property color colBackgroundHover; property color colBackgroundToggled; property color colBackgroundToggledHover; property color colRipple; property color colRippleToggled; property bool toggled:false; property real buttonRadius:0; property bool hovered:false; signal scrollDown(); signal scrollUp(); signal scrollClick(); signal movedAway(); signal pressed(var event) }'''
    widgets=['StyledRectangularShadow','FocusedScrollMouseArea','ScrollHint','RippleButton','Revealer','MaterialSymbol','StyledText']
    for n in widgets:
        text=basic
        if n=='FocusedScrollMouseArea': text=text.replace('Item {', 'Item { property int acceptedButtons;')
        if n=='Revealer': text=text.replace('Item {','Item { visible:reveal;')
        if n=='RippleButton': text=text.replace('signal scrollDown();','signal clicked(); MouseArea { anchors.fill:parent; onClicked:parent.clicked() } signal scrollDown();')
        if n=='MaterialSymbol': text='import QtQuick\nText { property real iconSize:20; font.pixelSize:iconSize }'
        if n=='StyledText': text='import QtQuick\nText {}'
        put('qs/modules/common/widgets/'+n+'.qml',text)
    module('qs/modules/common/widgets',widgets)
    bars=['LeftSidebarButton','Media','ActiveWindow','Resources','Workspaces','UtilButtons','BatteryIndicator','ClockWidget','SysTray','HyprlandXkbIndicator','BarGroup','ConnectionsPopup']
    for n in bars:
        text=basic
        if n=='Resources': text=text.replace('Item {','Item { property bool compact: false;')
        if n=='UtilButtons': text=text.replace('Item {','Item { property bool barHideOnly: false;')
        put(n+'.qml',text)
    put('weather/WeatherBar.qml',basic)
    put('weather/qmldir','WeatherBar 1.0 WeatherBar.qml\n')
    put('qs/modules/ii/bar/weather/WeatherBar.qml',basic)
    module('qs/modules/ii/bar/weather',['WeatherBar'])
    for n in ['BarContent','BarScrollControls','ConfigurableBarContent','NotificationUnreadCount']:
        text=(ROOT/('modules/ii/bar/'+n+'.qml')).read_text()
        if n=='BarContent': text=text.replace('import Quickshell.Services.UPower','').replace('root.QsWindow.window?.screen','null')
        put(n+'.qml',text)
    put('tst_render.qml','''import QtQuick
import QtTest
import qs.services
import qs.modules.common
Item {
 width:1920; height:200
 BarContent { id:bar; width:parent.width; height:48; screen:({name:"DP-1",width:1920}) }
 TestCase {
  name:"ActualBarRouting"; when:windowShown
  function all(item,predicate) { let a=[]; for(let c of item.children||[]) { if(predicate(c)) a.push(c); a=a.concat(all(c,predicate)); } return a; }
  function init() { Config.options.desktopExpansion={}; Notifications.silent=false; Notifications.automatedQuiet=false; Notifications.unread=0; wait(30); }
  function test_legacy_default_and_reset() {
   compare(bar.customLayout,null);
   let original=all(bar,x=>String(x).indexOf("Media_QML")>=0); compare(original.length,1); verify(original[0].visible);
   verify(all(bar,x=>String(x).indexOf("UtilButtons_QML")>=0)[0].visible);
   verify(all(bar,x=>String(x).indexOf("SysTray_QML")>=0)[0].visible);
   verify(all(bar,x=>String(x).indexOf("Resources_QML")>=0).length>0);
   let wsWide=all(bar,x=>String(x).indexOf("Workspaces_QML")>=0)[0];
   let wsWideStart=wsWide.mapToItem(bar,0,0).x;
   let wsWideEnd=wsWide.mapToItem(bar,wsWide.width,0).x;
   verify(Math.abs((wsWideStart+wsWideEnd)/2-bar.width/2)<=1,"Workspaces midpoint centered on wide bar");
   BarLayouts.save("",BarLayouts.starter()); wait(30); verify(bar.customLayout!==null);
   BarLayouts.reset(""); wait(30); compare(bar.customLayout,null); verify(all(bar,x=>String(x).indexOf("Media_QML")>=0)[0].visible);
  }
  function test_effective_quiet_badge() {
   Notifications.automatedQuiet=true; wait(30);
   verify(all(bar,x=>x.text==="notifications_paused").some(x=>x.visible),"automated quiet renders paused icon");
   compare(Notifications.silent,false,"manual DND unchanged");
   BarLayouts.save("",{left:["notifications"],center:[],right:["clock"],fontScale:1,spacing:4}); wait(30);
   verify(all(bar,x=>x.text==="notifications_paused").some(x=>x.visible),"custom quiet icon");
  }
  function test_every_custom_module_and_monitor_geometry() {
   let layout={left:BarLayouts.availableModules.slice(0,5),center:BarLayouts.availableModules.slice(5,10),right:BarLayouts.availableModules.slice(10),fontScale:1.2,spacing:9};
   BarLayouts.save("DP-1",layout); wait(30);
   let loaders=all(bar,x=>x.modelData!==undefined && x.sourceComponent!==undefined);
   compare(loaders.length,14); verify(loaders.every(x=>x.item!==null),"every existing module loads");
   bar.width=1280; wait(30);
   for(let loader of loaders) { let p=loader.mapToItem(bar,0,0); verify(p.x>=-1 && p.x<bar.width,"module contained on smaller monitor"); }
   compare(bar.customLayout.fontScale,1.2); compare(bar.customLayout.spacing,9);
   bar.screen={name:"DP-2",width:1280}; wait(30); compare(bar.customLayout,null);
   bar.screen={name:"DP-1",width:1920}; bar.width=1920;
  }
  function test_compact_bar_keeps_full_utilities_without_overlap() {
   bar.screen={name:"HDMI-A-1",width:1080}; bar.width=1080; wait(30);
   verify(bar.compactBar,"compactBar active on 1080px portrait monitor");
   let util=all(bar,x=>String(x).indexOf("UtilButtons_QML")>=0)[0];
   let ws=all(bar,x=>String(x).indexOf("Workspaces_QML")>=0)[0];
   let res=all(bar,x=>String(x).indexOf("Resources_QML")>=0)[0];
   let leftBtn=all(bar,x=>String(x).indexOf("LeftSidebarButton_QML")>=0)[0];
   let rightBtn=all(bar,x=>String(x).indexOf("RippleButton_QML")>=0)[0];
   verify(util.visible,"UtilButtons stays visible on compactBar");
   compare(util.barHideOnly,false,"UtilButtons keeps all buttons on compactBar");
   let wsDefaultStart=ws.mapToItem(bar,0,0).x;
   let wsDefaultEnd=ws.mapToItem(bar,ws.width,0).x;
   verify(Math.abs((wsDefaultStart+wsDefaultEnd)/2-bar.width/2)<=1,"Workspaces midpoint centered on compactBar default");
   let origUtilW=util.implicitWidth, origWsW=ws.implicitWidth, origResW=res.implicitWidth;
   util.implicitWidth=280; ws.implicitWidth=260; res.implicitWidth=180; wait(30);
   let leftEdge=leftBtn.mapToItem(bar,leftBtn.width,0).x;
   let rightEdge=rightBtn.mapToItem(bar,0,0).x;
   let utilStart=util.mapToItem(bar,0,0).x;
   let utilEnd=util.mapToItem(bar,util.width,0).x;
   let wsStart=ws.mapToItem(bar,0,0).x;
   let wsEnd=ws.mapToItem(bar,ws.width,0).x;
   verify(utilStart>=leftEdge && utilEnd<=rightEdge,"UtilButtons contained between side buttons");
   verify(wsStart>=leftEdge && wsEnd<=rightEdge,"Workspaces contained between side buttons");
   verify(Math.abs((wsStart+wsEnd)/2-bar.width/2)<=1,"Workspaces midpoint centered on compactBar widened");
   util.implicitWidth=origUtilW; ws.implicitWidth=origWsW; res.implicitWidth=origResW;
   bar.width=1920; bar.screen={name:"DP-1",width:1920}; wait(30);
  }
 }
}''')
    env={**os.environ,'QT_QPA_PLATFORM':'offscreen','QT_FORCE_STDERR_LOGGING':'1'}
    env.pop('QT_QPA_PLATFORMTHEME',None); env.pop('WAYLAND_DISPLAY',None)
    result=subprocess.run(['/usr/lib/qt6/bin/qmltestrunner','-input',str(stage/'tst_render.qml'),'-import',str(stage)],env=env,capture_output=True,text=True,timeout=30)
    print(result.stdout+result.stderr)
    assert result.returncode==0,'Actual bar render fixture failed'

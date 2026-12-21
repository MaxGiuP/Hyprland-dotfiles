"""Real offscreen settings controls with isolated disk-backed Config fixture."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

STAGE = Path(__file__).resolve().parents[1]
INITIAL = {'sidebarWidgets': {'news': {'feeds': ['https://example.org/rss']}, 'markets': {'symbols': ['ABC']}, 'extra': {'keep': 5}}, 'other': {'keep': True}}

class SidebarWidgetsUI(unittest.TestCase):
    def test_controls_persist_reopen_and_reset_without_losing_card_config(self):
        self.assertTrue((STAGE/'modules/settings/SidebarWidgetsConfig.qml').exists(), 'daily dashboard page missing')
        with tempfile.TemporaryDirectory() as temp:
            r = Path(temp)
            (r/'modules/settings').mkdir(parents=True)
            (r/'modules/common').mkdir()
            (r/'scripts/desktop_expansion').mkdir(parents=True)
            shutil.copy(STAGE/'modules/settings/SidebarWidgetsConfig.qml', r/'modules/settings')
            shutil.copy(STAGE/'scripts/desktop_expansion/sidebar_widgets.js', r/'scripts/desktop_expansion')
            # Keep optional task-decision integration inert during UI/persistence tests.
            (r/"services").mkdir()
            (r/"services/qmldir").write_text("module qs.services\nsingleton Jev 1.0 Jev.qml\n")
            (r/"services/Jev.qml").write_text('pragma Singleton\nimport QtQuick\nQtObject {property bool enabled:false;property bool configured:false;function probe() {} function setEnabled(value) {enabled=value}}')
            # Actual production widget implementations, not simplified substitute controls.
            (r/'modules/common/widgets').mkdir()
            for name in ['ContentPage', 'ContentSection', 'StyledFlickable', 'StyledScrollBar', 'ConfigSwitch', 'RippleButton', 'AnimatedValue', 'StyledSwitch', 'StyledText', 'MaterialSymbol', 'PointingHandInteraction']:
                shutil.copy(STAGE/f'modules/common/widgets/{name}.qml', r/'modules/common/widgets')
            (r/'modules/common/functions').mkdir()
            shutil.copy(STAGE/'modules/common/functions/ColorUtils.qml', r/'modules/common/functions')
            (r/'modules/common/functions/qmldir').write_text('module qs.modules.common.functions\nsingleton ColorUtils 1.0 ColorUtils.qml\n')
            (r/'modules/common/qmldir').write_text('module qs.modules.common\nsingleton Config 1.0 Config.qml\nsingleton Appearance 1.0 Appearance.qml\nsingleton Translation 1.0 Translation.qml\n')
            (r/'modules/common/Translation.qml').write_text('pragma Singleton\nimport QtQuick\nQtObject {function tr(s) {return s;}}')
            # Keep the real JsonAdapter/FileView persistence and debounce path.
            shutil.copy(STAGE/'modules/common/Config.qml', r/'modules/common/Config.qml')
            with (r/'modules/common/qmldir').open('a') as module:
                module.write('singleton Directories 1.0 Directories.qml\n')
            (r/'modules/common/Directories.qml').write_text('pragma Singleton\nimport QtQuick\nQtObject {property string shellConfigPath: "'+str(r/'prefs.json')+'";property string pictures: "'+str(r)+'";property string videos: "'+str(r)+'"}')
            (r/'modules/common/Appearance.qml').write_text('''pragma Singleton
import QtQuick
QtObject {
 property bool reduceMotion:true
 property bool disableVariableFonts:true
 property var colors: ({colPrimary:'#aabbff',colLayer1:'#202128',colLayer1Hover:'#303138',colLayer1Active:'#404148',colPrimaryHover:'#bbccff',colPrimaryActive:'#ccddff',colOnLayer1:'#eeeeee',colOnSecondaryContainer:'#eeeeee',colOnSurfaceVariant:'#bbbbbb',colSurfaceContainerHighest:'#333333',colSubtext:'#bbbbbb'})
 property var m3colors: ({darkmode:true,m3onBackground:'#eeeeee',m3primary:'#aabbff',m3outline:'#999999',m3onSurfaceVariant:'#bbbbbb',m3error:'#ffb4ab'})
 property var rounding: ({small:8,normal:12,full:999})
 property var font: ({family:{main:'Sans Serif',numbers:'Sans Serif',iconMaterial:'Sans Serif'},pixelSize:{small:14,smaller:12,larger:20},variableAxes:{main:{}}})
 property Component colorAnimation: ColorAnimation {duration:0}
 property var animation: ({scroll:{duration:0,type:0,bezierCurve:[]},elementMoveEnter:{duration:0,type:0},elementMoveFast:{duration:0,type:0,bezierCurve:[],colorAnimation:colorAnimation}})
 property var animationCurves: ({standardDecel:[],expressiveFastSpatial:[],expressiveFastSpatialDuration:0})
}''')
            (r/'prefs.json').write_text(json.dumps({'desktopExpansion': INITIAL}))
            for mode in ['edit', 'reopen', 'reset']:
                (r/'shell.qml').write_text('''import QtQuick
import Quickshell
import qs.modules.common
import "modules/settings"
ShellRoot {
 function find(o,n) {if(o.objectName===n)return o;for(let c of o.children??[]){let v=find(c,n);if(v)return v;}return null;}
 function check(v,m) {if(!v)throw Error(m);}
 function toggle(id,value) {
  let c=find(page,"widgetEnabled_"+id);check(!!c,"missing toggle "+id);
  check(c.checked!==value,"toggle must change value");
  let button=c.children[0];check(typeof button.click==="function","real ConfigSwitch button missing");
  button.click();check(c.checked===value,"actual ConfigSwitch click did not toggle");
 }
 Window {visible:true;width:WIDTH;height:360
  SidebarWidgetsConfig {id:page;anchors.fill:parent}
 }
 Timer {interval:400;running:true;onTriggered:{
  check(Config.ready,"config not read");
  check(page.contentHeight>page.height,"page not scrollable");
  for(let name of ["widgetEnabled_weather","widgetEnabled_news","widgetEnabled_markets","resetSidebarWidgets"]) {
   let control=find(page,name), point=control.mapToItem(page,0,0);
   check(control.width>0 && point.x>=0 && point.x+control.width<=page.width,"control outside viewport: "+name);
  }
  let before=Config.options.desktopExpansion;
  if("MODE"==="edit") {
   check(find(page,"widgetEnabled_weather").checked,"weather default");
   check(find(page,"widgetEnabled_news").checked,"news default");
   check(!find(page,"widgetEnabled_markets").checked,"markets default");
   check(!find(page,"widgetMoveUp_weather").enabled,"first arrow boundary");
   toggle("weather",false);toggle("news",false);toggle("markets",true);
   find(page,"widgetMoveUp_markets").click();
   check(page.widgetOrder.join(",")==="weather,markets,news","first reorder");
   find(page,"widgetMoveUp_markets").click();
   check(page.widgetOrder.join(",")==="markets,weather,news","second reorder");
   check(before.sidebarWidgets.weather===undefined,"input mutated");
   find(page,"widgetMoveDown_markets").click();
   check(page.widgetOrder.join(",")==="weather,markets,news","move down");
   find(page,"widgetMoveUp_markets").click();
   check(!find(page,"widgetMoveDown_news").enabled,"last arrow boundary");
  } else {
   check(page.widgetOrder.join(",")==="markets,weather,news","order did not survive process restart: "+page.widgetOrder.join(",")+" / "+JSON.stringify(Config.options.desktopExpansion));
   check(!find(page,"widgetEnabled_weather").checked,"weather did not persist");
   check(!find(page,"widgetEnabled_news").checked,"news did not persist");
   check(find(page,"widgetEnabled_markets").checked,"markets did not persist");
   if("MODE"==="reset") {
    find(page,"resetSidebarWidgets").click();
    check(page.widgetOrder.join(",")==="weather,news,markets","reset order");
    check(find(page,"widgetEnabled_weather").checked,"reset weather binding");
    check(find(page,"widgetEnabled_news").checked,"reset news binding");
    check(!find(page,"widgetEnabled_markets").checked,"reset markets binding");
   }
  }
  check(Config.options.desktopExpansion.other.keep,"sibling lost");
  check(Config.options.desktopExpansion.sidebarWidgets.news.feeds[0]==="https://example.org/rss","feeds lost");
  console.log("SIDEBAR_WIDGET_UI_PASS");
  exitTimer.start();
 }}
 Timer {id:exitTimer;interval:400;onTriggered:Qt.quit()}
}'''.replace('MODE',mode).replace('WIDTH','1080' if mode=='reopen' else '400'))
                env = {**os.environ, 'QT_QPA_PLATFORM':'offscreen','XDG_CONFIG_HOME':str(r/'config'),'XDG_STATE_HOME':str(r/'state'),'XDG_CACHE_HOME':str(r/'cache')}
                try:
                    result = subprocess.run(['quickshell','-p',str(r),'--no-color'],env=env,text=True,capture_output=True,timeout=10)
                    output = result.stdout+result.stderr
                except subprocess.TimeoutExpired as error:
                    self.fail('QML fixture timed out: '+(error.stdout or b'').decode()+(error.stderr or b'').decode())
                self.assertIn('SIDEBAR_WIDGET_UI_PASS',output,output)
                for error in ['TypeError','ReferenceError','WARN scene:','Binding loop','Error:']:
                    self.assertNotIn(error,output,output)
                saved=json.loads((r/'prefs.json').read_text())['desktopExpansion']
                self.assertEqual(saved['other'],INITIAL['other'])
                self.assertEqual(saved['sidebarWidgets']['news']['feeds'],INITIAL['sidebarWidgets']['news']['feeds'])
                self.assertEqual(saved['sidebarWidgets']['markets']['symbols'],['ABC'])
                self.assertEqual(saved['sidebarWidgets']['extra'],{'keep':5})
                self.assertEqual(saved['sidebarWidgets']['order'],['weather','news','markets'] if mode=='reset' else ['markets','weather','news'])
                self.assertEqual([saved['sidebarWidgets'][id]['enabled'] for id in ['weather','news','markets']], [True,True,False] if mode=='reset' else [False,False,True])

if __name__=='__main__':
    unittest.main()

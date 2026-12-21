"""Real offscreen Quickshell card/service/Process with isolated RSS transport fixture."""
import json, os, shutil, subprocess, tempfile, unittest
from pathlib import Path
STAGE=Path(__file__).resolve().parents[1]
class NewsUI(unittest.TestCase):
 def test_real_controls_demand_stale_and_safe_argv(self):
  for name in ['services/SidebarNews.qml','modules/ii/sidebarLeft/SidebarNewsCard.qml']:
   self.assertTrue((STAGE/name).exists(),name+' missing')
  with tempfile.TemporaryDirectory() as d:
   r=Path(d)
   (r/'runtime').mkdir(mode=0o700)
   for directory in ['services','modules/common/widgets','modules/common/functions','modules/ii/sidebarLeft','scripts/desktop_expansion','bin']:(r/directory).mkdir(parents=True)
   for name in ['services/SidebarNews.qml','modules/common/Appearance.qml']:
    shutil.copy(STAGE/name,r/name)
   for name in ('SidebarNewsCard.qml','news_stories.js','SidebarActionButton.qml','SidebarFeedField.qml','SidebarInput.qml','SidebarSectionTitle.qml','SidebarDetail.qml'):
    shutil.copy(STAGE/'modules/ii/sidebarLeft'/name,r/'modules/ii/sidebarLeft'/name)
   widgets=['StyledText','MaterialSymbol','StyledSwitch','AnimatedValue','PointingHandInteraction']
   for name in widgets:shutil.copy(STAGE/f'modules/common/widgets/{name}.qml',r/'modules/common/widgets')
   shutil.copytree(STAGE/'modules/common/functions',r/'modules/common/functions',dirs_exist_ok=True)
   (r/'services/Translation.qml').write_text('pragma Singleton\nimport QtQuick\nQtObject {property var locale:Qt.locale("en_GB"); function tr(s){return s}}')
   (r/'services/SmartGameMode.qml').write_text('pragma Singleton\nimport QtQuick\nQtObject {property bool deferBackgroundWork:false}')
   (r/'services/qmldir').write_text('module qs.services\nsingleton SidebarNews 1.0 SidebarNews.qml\nsingleton Translation 1.0 Translation.qml\nsingleton SmartGameMode 1.0 SmartGameMode.qml\n')
   (r/'modules/common/widgets/qmldir').write_text('module qs.modules.common.widgets\n'+''.join(f'{name} 1.0 {name}.qml\n' for name in widgets))
   (r/'modules/common/qmldir').write_text('module qs.modules.common\nsingleton Config 1.0 Config.qml\nsingleton Appearance 1.0 Appearance.qml\n')
   shutil.copy(STAGE/'modules/common/Config.qml',r/'modules/common/Config.qml')
   with (r/'modules/common/qmldir').open('a') as f:f.write('singleton Directories 1.0 Directories.qml\n')
   (r/'modules/common/Directories.qml').write_text('pragma Singleton\nimport QtQuick\nimport Quickshell\nQtObject {property string shellConfigPath: Quickshell.env("FIXTURE_CONFIG");property string pictures: Quickshell.env("XDG_STATE_HOME");property string videos: Quickshell.env("XDG_STATE_HOME")}')
   (r/'preferences.json').write_text(json.dumps({'desktopExpansion':{'sidebarWidgets':{'news':{'enabled':True,'feeds':['https://example.com/persisted','https://example.com/second']},'weather':{'keep':True}},'other':{'keep':True}}}))
   shutil.copy(STAGE/'scripts/desktop_expansion/news_feed.py',r/'scripts/desktop_expansion/real_news_feed.py')
   (r/'scripts/desktop_expansion/news_feed.py').write_text('''import real_news_feed as n
import os,json,sys
from pathlib import Path
p=Path(os.environ['FIXTURE_CALLS'])
with p.open('a') as f:f.write(json.dumps(sys.argv[1:])+'\\n')
def fixture(url):
 if Path(os.environ['FIXTURE_FAIL']).exists():raise TimeoutError('Fixture provider timed out')
 return n.parse_feed(('<rss><channel><title>BBC fixture</title>'+''.join('<item><title>UK &amp; tech headline'+('' if i==0 else ' '+str(i))+'</title><link>https://example.com/article?x='+str(i+1)+'&amp;y=2</link><pubDate>Sun, 11 Oct 2026 10:00:00 GMT</pubDate></item>' for i in range(5))+'</channel></rss>').encode(),url)
n.fetch=fixture
print(json.dumps(n.collect(json.loads(sys.argv[1]),'--force' in sys.argv[2:])))
''')
   (r/'bin/xdg-open').write_text('#!/usr/bin/env python3\nimport json,os,sys\nopen(os.environ["FIXTURE_OPEN"],"w").write(json.dumps(sys.argv[1:]))\n');(r/'bin/xdg-open').chmod(0o755)
   (r/'shell.qml').write_text('''import QtQuick
import Quickshell
import Quickshell.Io
import qs.services
import qs.modules.common
import "modules/ii/sidebarLeft"
ShellRoot {
 property int phase:0
 property int ticks:0
 Connections {target:SidebarNews;function onErrorChanged(){if(SidebarNews.error.includes("failed (15)"))throw Error("Cancellation surfaced as failure");}}
 function check(ok,msg){if(!ok)throw Error(msg);}
 function find(o,n){if(o.objectName===n)return o;for(let c of o.children??[]){let v=find(c,n);if(v)return v;}return null;}
 function labeled(button) {
  const text = button.iconOnly ? button.iconName : button.buttonText;
  const row = button.contentItem.children[0];
  return button.Accessible.name.length > 0 && !!text && row.children.some(child => child.visible && child.text === text);
 }
 Window {visible:true;width:400;height:650
 SidebarNewsCard {id:card;width:400;panelActive:false}
 }
 Process {id:fail;command:["touch",Quickshell.env("FIXTURE_FAIL")]}
 Timer {interval:120;running:true;repeat:true;onTriggered:{
  ticks++;if(ticks>30){console.log("NEWS_TIMEOUT_PHASE",phase);Qt.quit();running=false;return;}
  if(phase===0){if(ticks<4||!Config.ready)return;check(SidebarNews.feeds[0]==="https://example.com/persisted","persisted feed ignored");check(!SidebarNews.active&&!SidebarNews.busy&&!SidebarNews.items.length,"closed import fetched");if(Quickshell.env("CLOSED_ONLY")==="1"){console.log("EXPANSION_NEWS_CLOSED_PASS");Qt.quit();running=false;return;}card.panelActive=true;phase++;}
  else if(phase===1){if(SidebarNews.busy||!SidebarNews.items.length)return;check(labeled(find(card,"newsConfigure")),"Feed button label invisible");check(labeled(find(card,"newsRefresh")),"Refresh button label invisible");check(SidebarNews.items[0].title==="UK & tech headline","real RSS parse");check(SidebarNews.items.length===5,"five-item cap");check(find(card,"newsHeadline_0").width<=card.width-16,"400px geometry");card.visible=false;check(!SidebarNews.active,"invisible card demand");card.visible=true;find(card,"newsConfigure").clicked();check(card.editing,"expand");for(let name of ["newsSave_0","newsRemove_0","newsReset"]){check(labeled(find(card,name)),"Editor button label invisible: "+name);}find(card,"newsFeed_0").text="https://example.com/custom";find(card,"newsSave_0").clicked();check(SidebarNews.feeds[0]==="https://example.com/custom","edit");check(Config.options.desktopExpansion.other.keep&&Config.options.desktopExpansion.sidebarWidgets.weather.keep,"siblings lost");phase++;}
  else if(phase===2){if(SidebarNews.busy)return;find(card,"newsRemove_1").clicked();find(card,"newsAddURL").text="https://example.com/tech";find(card,"newsAdd").clicked();check(SidebarNews.feeds.length===2,"add/remove");find(card,"newsEnabled").checked=false;find(card,"newsEnabled").clicked();check(!SidebarNews.enabled&&!SidebarNews.active,"hide does not stop demand");find(card,"newsEnabled").checked=true;find(card,"newsEnabled").clicked();phase++;}
  else if(phase===3){if(SidebarNews.busy)return;find(card,"newsReset").clicked();check(SidebarNews.feeds[0].includes("bbci.co.uk"),"reset");phase++;}
  else if(phase===4){if(SidebarNews.busy||!SidebarNews.items.length)return;fail.running=true;phase++;}
  else if(phase===5){if(fail.running)return;find(card,"newsConfigure").clicked();check(!card.editing,"return to headlines");find(card,"newsRefresh").clicked();phase++;}
  else if(phase===6){if(SidebarNews.busy)return;check(SidebarNews.feedStates.some(f=>f.stale&&f.error.includes("timed out")),"stale/error");check(find(card,"newsErrors").text.includes("timed out"),"error hidden");find(card,"newsHeadline_0").clicked();card.panelActive=false;check(!SidebarNews.active&&!SidebarNews.busy,"closed demand");SidebarNews.save({feeds:["https://example.com/restored"],enabled:false});phase++;}
  else if(phase===7){if(ticks<16)return;console.log("EXPANSION_NEWS_PASS");Qt.quit();running=false;}
 }}
}''')
   env={**os.environ,'QT_QPA_PLATFORM':'offscreen','XDG_RUNTIME_DIR':str(r/'runtime'),'PATH':str(r/'bin')+':'+os.environ['PATH'],'FIXTURE_CALLS':str(r/'calls'),'FIXTURE_FAIL':str(r/'fail'),'FIXTURE_OPEN':str(r/'open'),'FIXTURE_CONFIG':str(r/'preferences.json'),'XDG_CACHE_HOME':str(r/'cache'),'XDG_CONFIG_HOME':str(r/'config'),'XDG_STATE_HOME':str(r/'state')}
   closed=subprocess.run(['quickshell','-p',str(r),'--no-color'],capture_output=True,text=True,env={**env,'CLOSED_ONLY':'1'},timeout=5)
   self.assertIn('EXPANSION_NEWS_CLOSED_PASS',closed.stdout+closed.stderr)
   self.assertFalse((r/'calls').exists(),'Closed singleton import launched a fetch process')
   try:
    result=subprocess.run(['quickshell','-p',str(r),'--no-color'],capture_output=True,text=True,env=env,timeout=12);output=result.stdout+result.stderr
   except subprocess.TimeoutExpired as e:output=(e.stdout or b'').decode()+(e.stderr or b'').decode()
   self.assertIn('EXPANSION_NEWS_PASS',output,output)
   for bad in ['TypeError','WARN scene:','Binding loop','ReferenceError']:self.assertNotIn(bad,output,output)
   self.assertEqual(json.loads((r/'open').read_text()),['https://example.com/article?x=1&y=2'])
   self.assertGreater(len((r/'calls').read_text().splitlines()),1)
   saved=json.loads((r/'preferences.json').read_text())['desktopExpansion']
   self.assertEqual(saved['sidebarWidgets']['news'],{'feeds':['https://example.com/restored'],'enabled':False})
   self.assertTrue(saved['other']['keep']);self.assertTrue(saved['sidebarWidgets']['weather']['keep'])
   (r/'shell.qml').write_text('''import QtQuick
import Quickshell
import qs.services
import qs.modules.common
import "modules/ii/sidebarLeft"
ShellRoot {
 Window {visible:true;width:400;height:650;SidebarNewsCard {width:400;panelActive:true}}
 Timer {interval:120;running:true;repeat:true;onTriggered:{
  if(!Config.ready)return;
  if(SidebarNews.feeds[0]!=="https://example.com/restored"||SidebarNews.enabled||SidebarNews.active||SidebarNews.busy)throw Error("restart persistence");
  console.log("NEWS_RESTORE_PASS");Qt.quit();running=false;
 }}
}''')
   restore_calls=(r/'calls').read_text()
   restored=subprocess.run(['quickshell','-p',str(r),'--no-color'],capture_output=True,text=True,env=env,timeout=5)
   self.assertIn('NEWS_RESTORE_PASS',restored.stdout+restored.stderr)
   self.assertEqual((r/'calls').read_text(),restore_calls,'Disabled persisted card fetched during startup')
   (r/'fail').unlink()
   (r/'preferences.json').write_text(json.dumps({'desktopExpansion':{'sidebarWidgets':{'news':{'feeds':['https://example.com/cancel'],'enabled':True}}}}))
   helper=r/'scripts/desktop_expansion/news_feed.py'
   helper.write_text(helper.read_text().replace('def fixture(url):','def fixture(url):\n import time;time.sleep(0.8)'))
   (r/'shell.qml').write_text('''import QtQuick
import Quickshell
import qs.services
import qs.modules.common
import "modules/ii/sidebarLeft"
ShellRoot {
 property int phase:0
 property int ticks:0
 Window {visible:true;width:400;height:650;SidebarNewsCard {id:card;width:400;panelActive:false}}
 Timer {interval:120;running:true;repeat:true;onTriggered:{
  ticks++;if(ticks>40){Qt.quit();running=false;return;}
  if(!Config.ready)return;
  if(phase===0){card.panelActive=true;phase++;}
  else if(phase===1&&SidebarNews.busy){card.panelActive=false;card.panelActive=true;phase++;}
  else if(phase===2&&!SidebarNews.busy&&SidebarNews.items.length){
   card.panelActive=false;
   if(SidebarNews.active||SidebarNews.busy)throw Error("cancel demand");
   console.log("NEWS_CANCEL_REOPEN_PASS");Qt.quit();running=false;
  }
 }}
}''')
   before=len((r/'calls').read_text().splitlines())
   canceled=subprocess.run(['quickshell','-p',str(r),'--no-color'],capture_output=True,text=True,env=env,timeout=7)
   cancel_output=canceled.stdout+canceled.stderr
   self.assertIn('NEWS_CANCEL_REOPEN_PASS',cancel_output,cancel_output)
   self.assertGreaterEqual(len((r/'calls').read_text().splitlines())-before,2)
   self.assertNotIn('WARN scene:',cancel_output,cancel_output)
   if os.environ.get('NEWS_PUBLIC')=='1':
    shutil.copy(STAGE/'scripts/desktop_expansion/news_feed.py',helper)
    (r/'preferences.json').write_text(json.dumps({'desktopExpansion':{'sidebarWidgets':{'news':{'feeds':['https://feeds.bbci.co.uk/news/uk/rss.xml','https://feeds.bbci.co.uk/news/technology/rss.xml'],'enabled':True}}}}))
    (r/'shell.qml').write_text('''import QtQuick
import Quickshell
import qs.services
import qs.modules.common
import "modules/ii/sidebarLeft"
ShellRoot {
 property bool started:false
 property int ticks:0
 Window {visible:true;width:400;height:650;SidebarNewsCard {id:card;width:400;panelActive:false}}
 Timer {interval:120;running:true;repeat:true;onTriggered:{
  ticks++;if(ticks>170){console.log("PUBLIC_TIMEOUT",JSON.stringify(SidebarNews.feedStates));Qt.quit();running=false;return;}
  if(!Config.ready)return;
  if(!started){started=true;card.panelActive=true;return;}
  if(SidebarNews.busy||!SidebarNews.feedStates.length)return;
  console.log("NEWS_PUBLIC_RESULT",JSON.stringify({items:SidebarNews.items,feeds:SidebarNews.feedStates,error:SidebarNews.error}));
  if(SidebarNews.items.length!==5||SidebarNews.items.some(i=>!i.url.startsWith("https://www.bbc.co.uk/"))||SidebarNews.feedStates.some(f=>f.error||f.stale))throw Error("Public BBC request failed");
  console.log("NEWS_PUBLIC_PASS");running=false;
  if(Quickshell.env("NEWS_PUBLIC_SCREENSHOT"))card.grabToImage(result=>{result.saveToFile(Quickshell.env("NEWS_PUBLIC_SCREENSHOT"));Qt.quit();});else Qt.quit();
 }}
}''')
    public=subprocess.run(['quickshell','-p',str(r),'--no-color'],capture_output=True,text=True,env={**env,'XDG_CACHE_HOME':str(r/'public-cache')},timeout=24)
    public_output=public.stdout+public.stderr
    print(public_output)
    self.assertIn('NEWS_PUBLIC_PASS',public_output,public_output)
    self.assertNotIn('WARN scene:',public_output,public_output)
if __name__=='__main__':unittest.main()

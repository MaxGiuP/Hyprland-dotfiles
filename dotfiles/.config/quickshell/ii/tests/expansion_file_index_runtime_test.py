"""Real offscreen page + Process + SQLite; disposable data only."""
import json, os, shutil, subprocess, sys, tempfile, unittest
from pathlib import Path
STAGE=Path(__file__).resolve().parents[1]
class Runtime(unittest.TestCase):
 def test_disabled_and_enabled_page_process_contract(self):
  self.assertTrue((STAGE/'services/FileSearch.qml').exists(),'FileSearch missing')
  self.assertTrue((STAGE/'modules/settings/FileSearchConfig.qml').exists(),'File search page missing')
  with tempfile.TemporaryDirectory() as d:
   r=Path(d)
   for f in ['services','modules/settings','modules/common','scripts/desktop_expansion','bin','selected']: (r/f).mkdir(parents=True,exist_ok=True)
   (r/'selected/notes.md').write_text('fixture telescope content')
   shutil.copy(STAGE/'services/FileSearch.qml',r/'services/FileSearch.qml')
   shutil.copy(STAGE/'services/FileLauncherModel.qml',r/'services/FileLauncherModel.qml')
   shutil.copy(STAGE/'modules/settings/FileSearchConfig.qml',r/'modules/settings/FileSearchConfig.qml')
   shutil.copy(STAGE/'scripts/desktop_expansion/file_index.py',r/'scripts/desktop_expansion/file_index.py')
   shutil.copytree(STAGE/'modules/common/widgets',r/'modules/common/widgets')
   shutil.copytree(STAGE/'modules/common/functions',r/'modules/common/functions')
   (r/'services/qmldir').write_text('module qs.services\nsingleton FileSearch 1.0 FileSearch.qml\nFileLauncherModel 1.0 FileLauncherModel.qml\n')
   (r/'modules/common/qmldir').write_text('module qs.modules.common\nsingleton Config 1.0 Config.qml\nsingleton Appearance 1.0 Appearance.qml\n')
   (r/'modules/common/Config.qml').write_text('pragma Singleton\nimport QtQuick\nQtObject {property QtObject options: QtObject {property var desktopExpansion: ({other:{keep:true},fileSearch:{enabled:false,roots:[]}});property var accessibility: ({reduceMotion:true})}}')
   (r/'modules/common/Appearance.qml').write_text('''pragma Singleton
import QtQuick
QtObject {
 property bool reduceMotion:true
 property bool disableVariableFonts:true
 property var font: ({family:{main:'Sans',numbers:'Sans'},pixelSize:{small:15},variableAxes:{main:{}}})
 property var m3colors: ({darkmode:true,m3onBackground:'#eeeeee',m3primary:'#aabbff',m3onSurfaceVariant:'#cccccc',m3error:'#ffb4ab'})
 property var colors: ({colPrimary:'#aabbff',colOnPrimary:'#111133',colLayer0:'#111111',colLayer1:'#222222',colOutline:'#999999',colOnLayer0:'#eeeeee',colOnLayer1:'#eeeeee',colLayer1Hover:'#333333',colPrimaryHover:'#bbccff',colLayer1Active:'#444444',colPrimaryActive:'#8899dd'})
 property var rounding: ({small:8})
 property var animation: ({elementMoveEnter:{type:Easing.Linear},elementMoveFast:{duration:0,type:Easing.Linear},elementMove:{duration:0,type:Easing.Linear}})
 property var animationCurves: ({standardDecel:[0,0,1,1,1,1]})
}''')
   (r/'bin/python3').write_text('#!'+sys.executable+'\nimport os,sys,time,json\nwith open(os.environ["CALLS"],"a") as f:f.write(json.dumps(sys.argv[1:])+"\\n")\nif sys.argv[-1]=="SLOW":time.sleep(3)\nos.execv('+repr(sys.executable)+',["python"]+sys.argv[1:])\n');(r/'bin/python3').chmod(0o755)
   (r/'shell.qml').write_text('''import QtQuick
import Quickshell
import qs.services
import qs.modules.common
import "modules/settings"
ShellRoot {
 property int phase:0
 property int ticks:0
 property int completed:0
 FileLauncherModel {id:files;prefixes:[]}
 Connections {target:FileSearch;function onSearchFinished(){completed++;}}
 function find(o,n){if(o.objectName===n)return o;for(let c of o.children??[]){let x=find(c,n);if(x)return x;}return null;}
 Window {visible:true;width:900;height:700;FileSearchConfig{id:page;anchors.fill:parent}}
 Timer {interval:100;repeat:true;running:true;onTriggered:{
  ticks++;
  if(phase===0){FileSearch.query("telescope");FileSearch.rebuild();FileSearch.refreshStatus();if(FileSearch.busy||FileSearch.enabled||FileSearch.results.length)throw Error("disabled process");phase++;}
  else if(phase===1&&ticks>3){console.log("DISABLED_PASS");if(Quickshell.env("DISABLED_ONLY")==="1"){Qt.quit();running=false;return;}find(page,"searchRoots").text=Quickshell.shellPath("selected");find(page,"saveScope").clicked();find(page,"enableFileSearch").checked=true;find(page,"enableFileSearch").clicked();if(!FileSearch.enabled||!Config.options.desktopExpansion.other.keep)throw Error("prefs");if(!find(page,"indexTimeout"))throw Error("timeout control missing");find(page,"indexTimeout").value=20;find(page,"indexTimeout").valueModified();if(FileSearch.preferences.timeoutSeconds!==20)throw Error("timeout setting");find(page,"rebuildIndex").clicked();phase++;}
  else if(phase===2&&!FileSearch.busy){if(FileSearch.lastError||FileSearch.indexedCount!==1)throw Error("rebuild "+FileSearch.lastError);FileSearch.query("nohit");FileSearch.query("telescope");phase++;}
  else if(phase===3&&!FileSearch.busy){if(FileSearch.results.length!==1||!FileSearch.results[0].preview.includes("telescope")||completed<2)throw Error("async query");find(page,"filenameOnly").checked=true;find(page,"filenameOnly").clicked();if(FileSearch.results.length)throw Error("stale policy results");FileSearch.rebuild();phase++;}
  else if(phase===4&&!FileSearch.busy){FileSearch.query("telescope");phase++;}
  else if(phase===5&&!FileSearch.busy){if(FileSearch.results.length)throw Error("filename-only");FileSearch.setPreference("filenameOnly",false);FileSearch.rebuild();FileSearch.cancel();if(FileSearch.busy)throw Error("cancel");phase++;}
  else if(phase===6&&!FileSearch.busy){FileSearch.setPreference("timeoutSeconds",1);FileSearch.query("SLOW");phase++;}
  else if(phase===7&&!FileSearch.busy){if(!FileSearch.lastError.includes("timed out"))throw Error("timeout missing");FileSearch.setPreference("roots",[]);FileSearch.rebuild();phase++;}
  else if(phase===8&&!FileSearch.busy){if(!FileSearch.lastError.length)throw Error("missing scope error");FileSearch.setPreference("roots",[Quickshell.shellPath("selected")]);FileSearch.rebuild();phase++;}
  else if(phase===9&&!FileSearch.busy){FileSearch.query("telescope");phase++;}
  else if(phase===10&&!FileSearch.busy){if(!FileSearch.results.length)throw Error("no pre-clear result");FileSearch.clearIndex();phase++;}
  else if(phase===11&&!FileSearch.busy){if(FileSearch.results.length||FileSearch.indexedCount!==0)throw Error("clear stale result");FileSearch.rebuild();phase++;}
  else if(phase===12&&!FileSearch.busy){files.query="file: telescope";phase++;}
  else if(phase===13&&files.lastRequest==="telescope"&&!FileSearch.busy){if(files.results.length!==1)throw Error("launcher file integration");FileSearch.setPreference("enabled",false);FileSearch.query("notes");if(FileSearch.results.length||FileSearch.busy)throw Error("disable");if(find(page,"pageScroll").contentHeight<=page.height)throw Error("scrollability");console.log("FILE_INDEX_RUNTIME_PASS");Qt.quit();running=false;}
 }}
}''')
   env={**os.environ,'QT_QPA_PLATFORM':'offscreen','PATH':str(r/'bin')+':'+os.environ['PATH'],'CALLS':str(r/'calls'),'XDG_CACHE_HOME':str(r/'cache'),'XDG_CONFIG_HOME':str(r/'config'),'XDG_STATE_HOME':str(r/'state')}
   disabled=subprocess.run(['quickshell','-p',str(r),'--no-color'],env={**env,'DISABLED_ONLY':'1'},text=True,capture_output=True,timeout=5)
   self.assertIn('DISABLED_PASS',disabled.stdout+disabled.stderr)
   self.assertFalse((r/'calls').exists(),'disabled service launched an executable')
   self.assertFalse((r/'cache/ii-file-search').exists(),'disabled service created index cache')
   try:
    x=subprocess.run(['quickshell','-p',str(r),'--no-color'],env=env,text=True,capture_output=True,timeout=12);out=x.stdout+x.stderr
   except subprocess.TimeoutExpired as e:out=(e.stdout or b'').decode()+(e.stderr or b'').decode()
   self.assertIn('FILE_INDEX_RUNTIME_PASS',out,out)
   for error in ['TypeError','ReferenceError','WARN scene:','Binding loop']:self.assertNotIn(error,out,out)
   self.assertIn('DISABLED_PASS',out)
   self.assertTrue((r/'calls').exists());self.assertTrue((r/'cache/ii-file-search/index.sqlite').exists())
if __name__=='__main__':unittest.main()

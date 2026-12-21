"""Exercise the actual QML service and real Python store in an isolated qs root.
Only Config/Directories are boundary fixtures; no live desktop service is loaded.
"""
import os
import json
from pathlib import Path
import shutil
import subprocess
import tempfile

ROOT=Path(__file__).resolve().parents[2]
with tempfile.TemporaryDirectory(prefix='bar-presets-') as tmp:
    stage=Path(tmp)
    def put(path,text):
        p=stage/path; p.parent.mkdir(parents=True,exist_ok=True); p.write_text(text)
    for name in ['BarLayouts','DesktopPresets']:
        put(f'services/{name}.qml',(ROOT/f'services/{name}.qml').read_text())
    for name in ['bar_layout.js','bar_layout_presets.js','presets.py']:
        put(f'scripts/desktop_expansion/{name}',(ROOT/f'scripts/desktop_expansion/{name}').read_text())
    put('modules/common/Config.qml','''pragma Singleton
import Quickshell
import QtQuick
Singleton {
 property QtObject options: QtObject {
  property var bar: ({bottom:false,backgroundOpacity:0})
  property var appearance: ({effects:{preset:"balanced"}})
  property var desktopExpansion: ({clipboard:{limit:20}})
 }
 function setNestedValue(path,value) {
  let next={bar:options.bar,appearance:options.appearance,desktopExpansion:options.desktopExpansion}; next=JSON.parse(JSON.stringify(next)); let obj=next; let keys=path.split(".");
  for(let i=0;i<keys.length-1;i++) obj=obj[keys[i]];
  obj[keys[keys.length-1]]=value; options[keys[0]]=next[keys[0]];
 }
}''')
    put('modules/common/Directories.qml',f'''pragma Singleton
import Quickshell
Singleton {{
 property string state: "{stage}/state"
 property string pictures: "{stage}/pictures"
 property string scriptPath: "{stage}/scripts"
}}''')
    put('modules/common/functions/FileUtils.qml',r'''pragma Singleton
import Quickshell
Singleton { function trimFileProtocol(value) { return String(value).replace(/^file:\/\//, ""); } }''')
    put('import.json',json.dumps({'version':1,'name':'Imported','settings':{'bar.bottom':False,'bar.backgroundOpacity':2}}))
    put('shell.qml','''import QtQuick
import Quickshell
import qs.services
import qs.modules.common
ShellRoot {
 id: root
 property int step: 0
 function check(value,message) { if(!value) { console.error("FAIL: "+message); Qt.exit(1); } }
 Connections {
  target: DesktopPresets
  function onOperationFinished(action,success) {
   console.log("operation",action,success,DesktopPresets.error,DesktopPresets.busy);
   root.check(success,"operation "+action+": "+DesktopPresets.error);
   root.check(!DesktopPresets.busy,"completion permits synchronous next operation");
   if(action==="list" && root.step===0) {
    root.step=1; Config.options.bar.bottom=true;
    BarLayouts.save("",BarLayouts.starter());
    DesktopPresets.save("Runtime",false);
   } else if(action==="list" && root.step===1) {
    root.step=2; Config.options.bar.bottom=false;
    Config.options.desktopExpansion=undefined;
    root.check(JSON.stringify(DesktopPresets.capture(["desktopExpansion.barLayouts"])) === '{"desktopExpansion.barLayouts":{}}',"missing expansion captures legacy layout");
    Config.options.desktopExpansion={clipboard:{limit:20}};
    root.check(DesktopPresets.names.indexOf("Runtime")>=0,"saved preset is listed");
    DesktopPresets.exportPreset("Runtime",Directories.state+"/export.json");
   } else if(action==="export") {
    DesktopPresets.importPreset(Directories.scriptPath+"/../import.json");
   } else if(action==="list" && root.step===2) {
    root.check(DesktopPresets.names.indexOf("Imported")>=0,"import listed");
    DesktopPresets.preview("Runtime");
   } else if(action==="preview" && root.step===2) {
    root.check(Config.options.bar.bottom===true,"preview applied actual config setting");
    root.check(DesktopPresets.previewActive,"snapshot active");
    root.check(DesktopPresets.state.prior["bar.bottom"]===false,"prior captured");
    root.check(BarLayouts.effective("DP-1")!==null,"preset layout preview applied");
    root.step=3; DesktopPresets.preview("Imported");
   } else if(action==="preview" && root.step===3) {
    root.check(Config.options.bar.bottom===false && Config.options.bar.backgroundOpacity===2,"switched preview settings");
    root.check(BarLayouts.effective("DP-1")===null,"switch restores fields absent from next preset");
    DesktopPresets.keep(); root.check(!DesktopPresets.previewActive,"keep deactivates preview");
    DesktopPresets.restore(); root.check(Config.options.bar.bottom===false,"restore exact prior");
    root.check(!DesktopPresets.canRestore,"restore consumed snapshot");
    root.check(Config.options.bar.backgroundOpacity===0,"undo original opacity across previews");
    root.check(BarLayouts.effective("DP-1")===null,"undo original legacy bar");
    root.check(Config.options.desktopExpansion.clipboard.limit===20,"sibling namespace preserved");
    let layout=BarLayouts.starter();
    root.check(BarLayouts.save("",layout),"global layout save");
    layout.fontScale=1.2; root.check(BarLayouts.save("DP-1",layout),"monitor override save");
    root.check(BarLayouts.effective("DP-1").fontScale===1.2,"monitor override effective");
    root.check(BarLayouts.effective("DP-2").fontScale===1,"global inherited");
    BarLayouts.reset("DP-1"); root.check(BarLayouts.effective("DP-1").fontScale===1,"monitor reset inherits");
    BarLayouts.reset(""); root.check(BarLayouts.effective("DP-1")===null,"reset selects legacy");
    root.check(Config.options.desktopExpansion.clipboard.limit===20,"bar mutation isolates namespace");
    console.log("EXPANSION_RUNTIME_PASS"); Qt.quit();
   }
  }
 }
 Timer { interval: 50; running:true; onTriggered: { console.log("load",DesktopPresets.busy,DesktopPresets.scriptPath); DesktopPresets.load(); } }
 Timer { interval: 10000; running:true; onTriggered: { console.error("FAIL: runtime timeout"); Qt.exit(1); } }
}''')
    runtime=stage/'runtime'; runtime.mkdir(mode=0o700)
    env={**os.environ,'QT_QPA_PLATFORM':'offscreen','XDG_RUNTIME_DIR':str(runtime),'XDG_CACHE_HOME':str(stage/'cache'),'XDG_CONFIG_HOME':str(stage/'config'),'XDG_STATE_HOME':str(stage/'state')}
    env.pop('WAYLAND_DISPLAY', None)
    env.pop('QT_QPA_PLATFORMTHEME', None)
    result=subprocess.run(['quickshell','--no-color','-p',str(stage)],env=env,capture_output=True,text=True,timeout=20)
    print(result.stdout+result.stderr)
    assert result.returncode==0 and 'EXPANSION_RUNTIME_PASS' in result.stdout+result.stderr, 'Actual QML backend runtime failed'
    exported=json.loads((stage/'state/export.json').read_text())
    assert exported['name']=='Runtime' and exported['settings']['bar.bottom'] is True
    assert json.loads((stage/'state/desktop-expansion/presets/Imported.json').read_text())['name']=='Imported'
print('actual QML bar/preset service + Python store integration PASS')

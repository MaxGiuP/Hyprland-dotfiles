"""Click actual preset settings controls against the real QML/Python backend."""
from pathlib import Path
import http.server
import json
import subprocess
import threading
from urllib.parse import parse_qs, urlparse
class Transport(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        command=json.loads(parse_qs(urlparse(self.path).query)['command'][0])
        if command[0]!='python3' or not command[1].startswith('/tmp/bar-ui-') or not command[1].endswith('/scripts/desktop_expansion/presets.py'):
            self.send_error(400); return
        result=subprocess.run(command,capture_output=True,text=True,timeout=5)
        data=json.dumps({'code':result.returncode,'out':result.stdout,'err':result.stderr}).encode()
        self.send_response(200); self.end_headers(); self.wfile.write(data)
    def log_message(self,format,*args): pass
server=http.server.ThreadingHTTPServer(('127.0.0.1',0),Transport)
threading.Thread(target=server.serve_forever,daemon=True).start()
ROOT=Path(__file__).resolve().parents[2]
helper=ROOT/'scripts/tests/expansion_bar_editor_runtime.py'
code=helper.read_text()
code=code.replace("'import QtQuick\\nQtObject {}'", "'import QtQuick\\nItem {}'")
code=code.replace("    put('qs/services/BarLayouts.qml'", """    put('Quickshell/Io/StdioCollector.qml','import QtQuick\\nQtObject { property string text:"" }')
    put('Quickshell/Io/Process.qml', '''import QtQuick
Item {
 property var command:[]; property bool running:false
 property var stdout; property var stderr
 signal exited(int exitCode,int exitStatus)
 onRunningChanged: {
  if(!running) return;
  let xhr=new XMLHttpRequest();
  xhr.onreadystatechange=function(){ if(xhr.readyState===XMLHttpRequest.DONE){
    let reply=JSON.parse(xhr.responseText); stdout.text=reply.out; stderr.text=reply.err;
    exited(reply.code,0); running=false;
  }};
  xhr.open("GET","http://127.0.0.1:PORT/?command="+encodeURIComponent(JSON.stringify(command))); xhr.send();
 }
}'''.replace('PORT',str(PORT)))
    module('Quickshell/Io',['Process','StdioCollector'])
    put('qs/services/BarLayouts.qml'""")
code=code.replace('str(PORT)',repr(str(server.server_port)))
code=code.replace("module('qs/services', ['BarLayouts'], ['BarLayouts'])", """put('qs/services/DesktopPresets.qml', (ROOT/'services/DesktopPresets.qml').read_text().replace('../scripts/', '../../scripts/'))
    for n in ['presets.py','bar_layout_presets.js']:
        put('scripts/desktop_expansion/'+n,(ROOT/('scripts/desktop_expansion/'+n)).read_text())
    module('qs/services', ['BarLayouts','DesktopPresets'], ['BarLayouts','DesktopPresets'])
    put('qs/modules/common/Directories.qml', 'pragma Singleton\\nimport QtQuick\\nQtObject { property string state: "'+str(stage)+'"; property string pictures:"'+str(stage)+'"; property string scriptPath:"'+str(stage/'scripts')+'" }')
    put('qs/modules/common/functions/FileUtils.qml', 'pragma Singleton\\nimport QtQuick\\nQtObject { function trimFileProtocol(x){return x} }')
    module('qs/modules/common/functions',['FileUtils'],['FileUtils'])""")
code=code.replace('QtObject { property QtObject options: QtObject { property var desktopExpansion: ({clipboard:{limit:20}}) } }', '''QtObject {
 property QtObject options: QtObject { property var desktopExpansion: ({clipboard:{limit:20}}); property var bar: ({bottom:false,backgroundOpacity:0}) }
 function setNestedValue(path,value) { let keys=path.split("."); let top=JSON.parse(JSON.stringify(options[keys[0]])); let obj=top; for(let i=1;i<keys.length-1;i++) obj=obj[keys[i]]; obj[keys[keys.length-1]]=value; options[keys[0]]=top; }
}''')
code=code.replace("['Config', 'Translation', 'Appearance']", "['Config', 'Translation', 'Appearance','Directories']")
code=code.replace('property var rounding: ({small:8})','property var font: ({pixelSize:{small:12}})\n property var rounding: ({small:8})')
code=code.replace("modules/settings/BarLayoutEditor.qml", "modules/settings/DesktopPresetsConfig.qml")
code=code.replace("    put('BarLayoutEditor.qml',", "    put('SettingsPageButton.qml', (ROOT/'modules/settings/SettingsPageButton.qml').read_text())\n    put('BarLayoutEditor.qml',")
start=code.index("    put('tst_editor.qml', '''")
end=code.index("    env = ", start)
test='''import QtQuick
import QtQuick.Window
import QtTest
import qs.services
import qs.modules.common
Item {
 width:1000; height:1000
 BarLayoutEditor { id:editor; anchors.fill:parent }
 TestCase {
  name:"ActualPresetControls"; when:windowShown
  function all(item,predicate) { let a=[]; for(let c of item.children||[]) { if(predicate(c)) a.push(c); a=a.concat(all(c,predicate)); } return a; }
  function button(text) { let a=all(editor,x=>x.text===text && x.clicked!==undefined); verify(a.length>0,text); return a[0]; }
  function field(placeholder) { return all(editor,x=>x.placeholderText===placeholder)[0]; }
  function settle() { tryCompare(DesktopPresets,"busy",false,5000); wait(30); }
  function initTestCase() { editor.Window.window.width=1100; editor.Window.window.height=1100; tryVerify(()=>DesktopPresets.safePaths.length>0,5000); settle(); }
  function test_full_lifecycle_clicks() {
   field("New preset name").text="   ";
   verify(!button("Save current").enabled);
   verify(button("Browse").enabled);
   field("New preset name").text="Clicked";
   Config.options.bar={bottom:true,backgroundOpacity:0};
   mouseClick(button("Save current")); tryVerify(()=>DesktopPresets.names.indexOf("Clicked")>=0,5000); settle();
   Config.options.bar={bottom:false,backgroundOpacity:0};
   mouseClick(button("Preview")); tryCompare(DesktopPresets,"previewActive",true,5000); settle();
   compare(Config.options.bar.bottom,true);
   mouseClick(button("Keep")); compare(DesktopPresets.previewActive,false); verify(DesktopPresets.canRestore);
   mouseClick(button("Undo")); compare(Config.options.bar.bottom,false); verify(!DesktopPresets.canRestore);
   field("Export to a new absolute .json filename").text=Directories.state+"/clicked-export.json";
   mouseClick(button("Export selected")); settle(); compare(DesktopPresets.error,"");
   field("Import local .json filename").text=Directories.state+"/clicked-export.json";
   mouseClick(button("Import")); settle(); compare(DesktopPresets.error,"");
   mouseClick(button("Preview")); tryCompare(DesktopPresets,"previewActive",true,5000); settle();
   mouseClick(button("Restore")); compare(Config.options.bar.bottom,false); verify(!DesktopPresets.canRestore);
   compare(Config.options.desktopExpansion.clipboard.limit,20);
  }
 }
}'''
code=code[:start]+"    put('tst_editor.qml', "+repr(test)+")\n"+code[end:]
exec(compile(code,str(helper),'exec'),{'__file__':str(helper),'__name__':'__main__'})

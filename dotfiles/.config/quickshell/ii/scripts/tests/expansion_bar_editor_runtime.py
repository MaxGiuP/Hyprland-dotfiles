"""Real editor mouse/keyboard tests; only shell boundaries are fixtures."""
import os
from pathlib import Path
import subprocess
import tempfile
ROOT = Path(__file__).resolve().parents[2]
with tempfile.TemporaryDirectory(prefix='bar-ui-') as tmp:
    stage = Path(tmp)
    def put(path, text):
        p = stage/path
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(text)
    def module(name, files, singletons=()):
        put(name+'/qmldir', 'module '+name.replace('/', '.')+'\n'+'\n'.join(('singleton ' if f in singletons else '')+f+' 1.0 '+f+'.qml' for f in files)+'\n')
    put('Quickshell/Singleton.qml', 'import QtQuick\nQtObject {}')
    put('Quickshell/Quickshell.qml', 'pragma Singleton\nimport QtQuick\nQtObject { property var screens: [{name:"DP-1"},{name:"DP-2"}] }')
    module('Quickshell', ['Singleton', 'Quickshell'], ['Quickshell'])
    put('qs/services/BarLayouts.qml', (ROOT/'services/BarLayouts.qml').read_text().replace('../scripts/', '../../scripts/'))
    put('scripts/desktop_expansion/bar_layout.js', (ROOT/'scripts/desktop_expansion/bar_layout.js').read_text())
    module('qs/services', ['BarLayouts'], ['BarLayouts'])
    put('qs/modules/common/Config.qml', '''pragma Singleton
import QtQuick
QtObject { property QtObject options: QtObject { property var desktopExpansion: ({clipboard:{limit:20}}) } }''')
    put('qs/modules/common/Translation.qml', '''pragma Singleton
import QtQuick
QtObject { function tr(text) { return text } }''')
    put('qs/modules/common/Appearance.qml', '''pragma Singleton
import QtQuick
QtObject {
 property var rounding: ({small:8})
 property var colors: ({colSecondaryContainer:"#445566",colLayer1:"#223344",colOutlineVariant:"#8899aa",colOnSecondaryContainer:"white"})
 property var m3colors: ({m3error:"red"})
}''')
    module('qs/modules/common', ['Config', 'Translation', 'Appearance'], ['Config', 'Translation', 'Appearance'])
    put('qs/modules/common/widgets/ContentPage.qml', (ROOT/'modules/common/widgets/ContentPage.qml').read_text())
    put('qs/modules/common/widgets/StyledFlickable.qml', 'import QtQuick\nFlickable {}')
    put('qs/modules/common/widgets/ContentSection.qml', '''import QtQuick
import QtQuick.Layouts
ColumnLayout { property string title; property string icon; Layout.fillWidth:true }''')
    put('qs/modules/common/widgets/StyledText.qml', 'import QtQuick\nText { color:"white" }')
    module('qs/modules/common/widgets', ['ContentPage', 'ContentSection', 'StyledText', 'StyledFlickable'])
    put('BarLayoutEditor.qml', (ROOT/'modules/settings/BarLayoutEditor.qml').read_text())
    put('tst_editor.qml', '''import QtQuick
import QtQuick.Controls
import QtTest
import QtQuick.Window
import qs.services
import qs.modules.common
Item {
 width:1000; height:1000
 BarLayoutEditor { id:editor; anchors.fill:parent }
 TestCase {
  name:"ActualBarEditor"; when:windowShown
  function initTestCase() { editor.Window.window.width=1100; editor.Window.window.height=1100; wait(50); }
  function descendants(item, predicate) {
   let found=[];
   for(let child of item.children || []) {
    if(predicate(child)) found.push(child);
    found=found.concat(descendants(child,predicate));
   }
   return found;
  }
  function button(text) { let all=descendants(editor,x=>x.text===text && x.clicked!==undefined); verify(all.length>0,"button "+text); return all[0]; }
  function chip(id) { let all=descendants(editor,x=>x.moduleId===id); verify(all.length>0,"chip "+id); return all[0]; }
  function init() { Config.options.desktopExpansion={clipboard:{limit:20}}; editor.targetScreen=""; editor.reload(); wait(50); }
  function test_drag_between_lanes() {
   let source=chip("media"); let dest=chip("clock");
   let start=source.mapToItem(editor,10,20); let p=dest.mapToItem(editor,10,20);
   mousePress(editor,start.x,start.y,Qt.LeftButton);
   mouseMove(editor,start.x+30,start.y,20,Qt.LeftButton);
   mouseMove(editor,p.x,p.y,20,Qt.LeftButton); wait(30);
   compare(dest.mapToItem(editor,10,20).y,p.y,"drag must not resize Flow and move the target lane");
   mouseRelease(editor,p.x,p.y,Qt.LeftButton);
   wait(50);
   compare(editor.draft.left.indexOf("media"),-1);
   verify(editor.draft.right.indexOf("media")>=0,"actual drag moves media to right");
  }
  function test_actions_save_discard_reset_and_monitors() {
   let source=chip("media"); let arrows=descendants(source,x=>x.text==="›");
   mouseClick(arrows[0]); compare(editor.draft.left[2],"media");
   mouseClick(button("Discard draft")); wait(50); compare(editor.draft.left[1],"media");
   let remove=descendants(chip("media"),x=>x.text==="×")[0];
   mouseClick(remove); compare(editor.draft.left.indexOf("media"),-1);
   mouseClick(button("Save layout")); compare(BarLayouts.effective("DP-2").left.indexOf("media"),-1);
   editor.targetScreen="DP-1"; editor.reload();
   let sliders=descendants(editor,x=>x.moved!==undefined && x.from===0.75);
   mouseClick(sliders[0],sliders[0].width*0.8,sliders[0].height/2); verify(editor.draft.fontScale>1);
   let spins=descendants(editor,x=>x.valueModified!==undefined && x.to===24);
   spins[0].forceActiveFocus(); keyClick(Qt.Key_Up); verify(editor.draft.spacing>4);
   mouseClick(button("Save layout"));
   compare(BarLayouts.effective("DP-1").fontScale,editor.draft.fontScale);
   compare(BarLayouts.effective("DP-1").spacing,editor.draft.spacing);
   compare(BarLayouts.effective("DP-2").fontScale,1);
   mouseClick(button("Reset / inherit")); compare(editor.draft.fontScale,1);
   editor.targetScreen=""; editor.reload(); mouseClick(button("Reset / inherit"));
   compare(BarLayouts.effective("DP-1"),null);
   compare(Config.options.desktopExpansion.clipboard.limit,20);
  }
 }
}''')
    env = {**os.environ, 'QT_QPA_PLATFORM':'offscreen', 'QML_DISABLE_DISK_CACHE':'1', 'QT_FORCE_STDERR_LOGGING':'1'}
    env.pop('WAYLAND_DISPLAY', None)
    env.pop('QT_QPA_PLATFORMTHEME', None)
    lint=subprocess.run(['/usr/lib/qt6/bin/qmllint','-I',str(stage),str(stage/'tst_editor.qml')],env=env,capture_output=True,text=True)
    print(lint.stdout+lint.stderr)
    result = subprocess.run(['/usr/lib/qt6/bin/qmltestrunner','-o',str(stage/'results.txt')+',txt','-input',str(stage/'tst_editor.qml'),'-import',str(stage)],env=env,capture_output=True,text=True,timeout=30)
    print("qmltestrunner exit", result.returncode, result.stdout+result.stderr, (stage/"results.txt").read_text() if (stage/"results.txt").exists() else "no log")
    assert result.returncode == 0, 'Actual editor interaction failed'

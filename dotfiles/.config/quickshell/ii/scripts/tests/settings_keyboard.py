"""Real settings navigation, search, keyboard and German layout checks."""
from pathlib import Path
import os, json, subprocess, tempfile

ROOT = Path(__file__).resolve().parents[2]

def exercise(temp):
    def write(file, text):
        target=temp/file
        target.parent.mkdir(parents=True,exist_ok=True)
        target.write_text(text)
    def module(name, types):
        directory=name.replace('.','/')
        lines=['module '+name]
        for key, body in types.items():
            if not body: body=(ROOT/(directory[3:]+'/'+key+'.qml')).read_text()
            singleton=body.startswith('pragma Singleton')
            write(directory+'/'+key+'.qml',body)
            lines.append(('singleton ' if singleton else '')+key+' 1.0 '+key+'.qml')
        write(directory+'/qmldir','\n'.join(lines)+'\n')
    de=json.loads((ROOT/'translations/de_DE.json').read_text())
    module('qs.services',{'Translation': '''pragma Singleton
import QtQuick
QtObject {property var dict: (''' + json.dumps(de,ensure_ascii=False) + ''')
function tr(s){return dict[s]??s}}'''})
    module('qs.modules.common',{'SettingsCatalog':None,'Appearance':'''pragma Singleton
import QtQuick
QtObject {
 property bool reduceMotion:true
 property var m3colors:({m3background:"#f3f3f4",m3surfaceContainer:"#ddd",m3surfaceContainerHighest:"#ddd",m3surfaceContainerHigh:"#ededed",
 m3outlineVariant:"#bbb",m3outline:"#aaa",m3onSurface:"#111",m3onSurfaceVariant:"#444",m3onSecondaryContainer:"#222",
 m3primary:"#3d638a",m3onPrimary:"white",m3secondaryContainer:"#cbddfb",m3surface:"#f4f4f4"})
 property var colors: ({colOnLayer1:"#222",colOnLayer0:"#222",colPrimary:"#287aba",colSecondaryContainer:"#cbddfb",colOnSecondaryContainer:"#222",colLayer1:"#eee",colLayer0:"#fff"})
 property var font: ({pixelSize:{normal:15,small:14,smaller:13,large:18},family:{main:"sans"}})
 property var rounding: ({small:12,full:40,normal:16})
}'''})
    module('qs.modules.common.widgets',{'AnimatedValue':None,'SettingsPageHeader':None,'SettingsNavigation':None,'SettingsSearchIndex':None,'SettingsHeaderSearch':None,
      'MaterialSymbol':'import QtQuick\nText {property real iconSize:19; property real fill:0; font.family:"Material Symbols Rounded";font.pixelSize:iconSize}',
      'StyledText':'import QtQuick\nText {font.pixelSize:14}',
      'IconToolbarButton':'import QtQuick.Controls\nButton {property var downAction;property var altAction}',
      'StyledToolTip':'import QtQuick.Controls\nToolTip {}'})
    write('tst_settings.qml','''import QtQuick
import QtQuick.Controls
import QtTest
import qs.modules.common
import qs.modules.common.widgets
Item {
 id:host
 width:1100;height:540
 property var pages: SettingsCatalog.pages
 property int currentPage:0
 property int sub:-1
 property string searchQuery:""
 property bool configPathCopied:false
 function applyNavigation(page,tab=-1,section=""){currentPage=page;sub=tab;searchQuery=""}
 function updateSearchQuery(s){searchQuery=s}
 SettingsNavigation { id:nav; host:host; width:implicitWidth; height:host.height }
 SettingsPageHeader { id:head; x:nav.width; width:parent.width-x; height:implicitHeight;host:host }
 TestCase {
   name:"SettingsKeyboard"
   when:windowShown
   function test_all() {
     let search=findChild(head,"settingsSearchField")
     verify(!!search)
     keyClick(Qt.Key_F,Qt.ControlModifier)
     tryVerify(()=>search.activeFocus)
     for (const needle of ["maus empfindlichkeit","mouse sensitivity","empfindlichkeit maus"]) {
         host.searchQuery=needle
         tryVerify(()=>head.search.recommendations.length>0)
         compare(head.search.recommendations[0].pageIndex,SettingsCatalog.indexOf("peripherals"))
         compare(head.search.recommendations[0].subTab,1)
     }
     keyClick(Qt.Key_Return)
     compare(host.sub,1)
     compare(host.searchQuery,"")
     keyClick(Qt.Key_K,Qt.ControlModifier)
     tryVerify(()=>search.activeFocus)
     host.searchQuery="geraete"
     tryVerify(()=>head.search.recommendations.length>0)
     keyClick(Qt.Key_Escape)
     tryCompare(host,"searchQuery","")
     host.searchQuery="bluetooth adapter"
     tryVerify(()=>head.search.recommendations.length>0)
     keyClick(Qt.Key_Return)
     compare(host.currentPage,SettingsCatalog.indexOf("connectivity"))
     compare(host.sub,1)
     keyClick(Qt.Key_Left,Qt.AltModifier)
     compare(host.currentPage,SettingsCatalog.indexOf("peripherals"))
     keyClick(Qt.Key_Right,Qt.AltModifier)
     compare(host.currentPage,SettingsCatalog.indexOf("connectivity"))
     keyClick(Qt.Key_F6)
     keyClick(Qt.Key_End)
     keyClick(Qt.Key_Return)
     compare(host.currentPage,host.pages.length-1)
     tryVerify(()=>nav.selectionVisible())
     keyClick(Qt.Key_Home)
     keyClick(Qt.Key_Return)
     compare(host.currentPage,0)
     keyClick(Qt.Key_Tab, Qt.ControlModifier)
     compare(host.currentPage,1)
     keyClick(Qt.Key_Tab, Qt.ControlModifier | Qt.ShiftModifier)
     compare(host.currentPage,0)
     keyClick(Qt.Key_PageDown, Qt.ControlModifier)
     compare(host.currentPage,1)
     keyClick(Qt.Key_PageUp, Qt.ControlModifier)
     compare(host.currentPage,0)
     for(const w of [1100,970,900,750,600]){
        host.width=w; wait(65)
        verify(head.width>=500)
        verify(search.width >= 152)
        if (w < 940) {
            keyClick(Qt.Key_F6)
            tryVerify(()=>nav.flyout)
            keyClick(Qt.Key_Escape)
            tryVerify(()=>!nav.flyout)
            keyClick(Qt.Key_F6)
            tryVerify(()=>nav.flyout)
            keyClick(Qt.Key_F,Qt.ControlModifier)
            tryVerify(()=>search.activeFocus && !nav.flyout)
        }
        host.applyNavigation(host.pages.length-1)
        tryVerify(()=>nav.selectionVisible())
        host.applyNavigation(0)
        tryVerify(()=>nav.selectionVisible())
     }
   }
 }
}''')
    for style in ('Basic','Material'):
        result=subprocess.run(['/usr/lib/qt6/bin/qmltestrunner','-input',str(temp)],text=True,capture_output=True,
                env=os.environ|dict(QT_QPA_PLATFORM='offscreen',QML_IMPORT_PATH=str(temp),QT_QUICK_CONTROLS_STYLE=style,QT_QUICK_BACKEND='software'),timeout=17)
        output=result.stdout+result.stderr
        print(output)
        assert not result.returncode and 'QWARN' not in output

if __name__=='__main__':
    with tempfile.TemporaryDirectory() as temp: exercise(Path(temp))

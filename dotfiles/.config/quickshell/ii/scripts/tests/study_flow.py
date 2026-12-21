"""Keyboard flow from a translation through practice and back, without a network or saved state."""
from pathlib import Path
import os, shutil, subprocess, tempfile
from translator_keys import controls
from translator_runtime import ROOT, LEFT
from study_page import FIXTURE


def run(root):
    controls(root)
    shutil.copy2(ROOT/LEFT/'StudyPage.qml',root/LEFT/'StudyPage.qml')
    (root/'services').mkdir(exist_ok=True)
    for target in ['qs/services','services']:
        shutil.copy2(ROOT/'services/StudyCards.js',root/target)
    (root/'qs/services/StudyDeck.qml').write_text(FIXTURE)
    (root/'tst_e2e.qml').write_text('''import QtQuick
import QtTest
import qs
import qs.services
import qs.modules.common
import "modules/ii/sidebarLeft"
Item {
 width:460; height:820
 QtObject {id: scope;property bool panelActive:true;property var sidebarDrafts: ({});property bool pin; property bool extend;property bool detach}
 SidebarLeftContent {id: ui; scopeRoot:scope}
 TestCase {
  name: "LanguageIntegration"
  when: windowShown
  function item(name){
   const found=findChild(ui,name)
   verify(!!found,name)
   return found
  }
  function shortcut(key, page){
    keyClick(key,Qt.ControlModifier)
    tryVerify(()=>!!findChild(ui,page),650)
    wait(50)
  }
  function test_flow(){
    wait(120)
    shortcut(Qt.Key_T,"sidebarTranslator")
    const translated=item("sidebarTranslator")
    tryCompare(translated.inputField,"activeFocus",true)
    translated.offline=true
    translated.inputField.text="der Bahnhof"
    translated.result={primary:"the station",detected:"de"}
    keyClick(Qt.Key_S, Qt.ControlModifier)
    compare(StudyDeck.pending[0].front,"der Bahnhof")
    shortcut(Qt.Key_K,"toolsSearch")
    tryCompare(item("toolsSearch"),"activeFocus",true)
    keyClick(Qt.Key_Escape)
    tryCompare(translated.inputField,"activeFocus",true)
    shortcut(Qt.Key_G,"studyPage")
    tryCompare(item("answer"),"activeFocus",true)
    compare(item("studyPage").prompt,"der Bahnhof")
    item("answer").text="the station"
    keyClick(Qt.Key_Return)
    tryCompare(item("studyPage"),"revealed",true)
    keyClick(Qt.Key_2)
    compare(StudyDeck.reviewedToday,1)
    shortcut(Qt.Key_T,"sidebarTranslator")
    verify(item("sidebarTranslator").offline)
    compare(item("sidebarTranslator").primaryTranslation,"the station")
    compare(item("translateInput").text,"der Bahnhof")
    shortcut(Qt.Key_1,"todayCapture")
  }
 }
}''')
    for style in ['Basic','Material']:
        env = dict(os.environ, QT_QPA_PLATFORM='offscreen', QT_QUICK_BACKEND='software',
                   QT_QUICK_CONTROLS_STYLE=style, QML_IMPORT_PATH=str(root))
        result = subprocess.run(['/usr/lib/qt6/bin/qmltestrunner','-input',str(root)],env=env,capture_output=True,text=True,timeout=15)
        print(style,result.stdout+result.stderr)
        assert result.returncode==0 and 'QWARN' not in result.stdout+result.stderr


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as tmp:
        run(Path(tmp))

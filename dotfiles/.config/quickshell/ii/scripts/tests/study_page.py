"""Exercise the real practice page using deterministic state and no speech or network."""
from pathlib import Path
import os, tempfile, shutil, subprocess
from sidebar_left_layout import create_fixture

ROOT = Path(__file__).resolve().parents[2]
FIXTURE = '''pragma Singleton
import QtQuick
import "StudyCards.js" as Cards
QtObject {
    property var data: Cards.empty()
    property var cards: Cards.cards(data)
    property var pending: Cards.queue(data,Date.now())
    property bool ready:true
    property string feedback
    property string error
    property int reviewedToday: Cards.reviewed(data,Date.now())
    property int dueCount: pending.length
    property bool speaking:false
    property string said
    property var previous:null
    property bool canUndo: !!previous
    function grade(id,good) {previous=data;data=Cards.grade(data,id,good,Date.now());return true}
    function remove(id) {previous=data;data=Cards.remove(data,id);return true}
    function savePhrase(a,b,c,d) {previous=data;data=Cards.insert(data,Cards.phrase(a,b,c,d,Date.now()));return true}
    function undo() {data=previous;previous=null;return true}
    function listen(t,l) {said=l+":"+t}
}
'''
TEST = '''import QtQuick
import QtTest
import qs.services
import "modules/ii/sidebarLeft"
Item {
    width: 800; height: 820
    StudyPage { id: page; width: 420; height: parent.height }
    TestCase {
        name: "Practice"
        when: windowShown
        function test_study() {
            const field = findChild(page,"answer")
            const first = page.card.front
            page.focusActiveItem()
            tryVerify(() => field.activeFocus)
            keyClick(Qt.Key_A)
            compare(field.text,"a")
            keyClick(Qt.Key_R,Qt.ControlModifier)
            compare(StudyDeck.said,"de:"+first)
            keyClick(Qt.Key_Return)
            tryCompare(page,"revealed",true)
            keyClick(Qt.Key_2)
            tryCompare(StudyDeck,"dueCount",4)
            compare(page.revealed,false)
            verify(page.card.front !== first)
            page.undo()
            compare(page.card.front,first)
            StudyDeck.said = ""
            keyClick(Qt.Key_R,Qt.ControlModifier|Qt.ShiftModifier)
            compare(page.dictation,true)
            compare(StudyDeck.said,"de:"+first)
            compare(page.prompt,"")
            compare(page.solution,first)
            compare(findChild(page,"writtenSolution").text,"")
            field.text=first
            keyClick(Qt.Key_Return)
            tryCompare(page,"revealed",true)
            compare(findChild(page,"writtenSolution").text,first)
            compare(page.correct,true)
            keyClick(Qt.Key_R,Qt.ControlModifier|Qt.ShiftModifier)
            compare(page.dictation,false)
            compare(page.revealed,false)
            page.reverse = true
            page.focusActiveItem()
            field.text=first
            keyClick(Qt.Key_Return)
            tryCompare(page,"revealed",true)
            compare(page.correct,true)
            keyClick(Qt.Key_1)
            tryCompare(StudyDeck,"dueCount",4)
            page.focusSearch()
            let search = findChild(page,"practiceSearch")
            tryVerify(() => search.activeFocus)
            search.text = "Bahnhof"
            compare(page.filtered.length,1)
            for (const w of [300,460,760]) {
                page.width=w
                wait(30)
                verify(page.contentWidth <= w)
                verify(search.width > 70)
            }
            keyClick(Qt.Key_Escape)
            tryCompare(page,"library",false)
            for (const w of [300,460,760]) {
                page.width=w
                wait(30)
                verify(page.contentWidth <= w)
                verify(field.width > 100)
            }
        }
    }
}'''

def setup(folder):
    create_fixture(folder)
    for name in ['modules/ii/sidebarLeft/StudyPage.qml','services/StudyCards.js']:
        destination = folder/name
        destination.parent.mkdir(exist_ok=True,parents=True)
        shutil.copy2(ROOT/name,destination)
    shutil.copy2(ROOT/'services/StudyCards.js',folder/'qs/services')
    (folder/'qs/services/StudyDeck.qml').write_text(FIXTURE)
    (folder/'tst_practice.qml').write_text(TEST)

if __name__ == '__main__':
    for style in ['Basic','Material']:
        with tempfile.TemporaryDirectory() as tmp:
            setup(Path(tmp))
            cmd=['/usr/lib/qt6/bin/qmltestrunner','-input',tmp]
            env = os.environ | dict(QT_QUICK_CONTROLS_STYLE=style, QT_QPA_PLATFORM="offscreen", QML_IMPORT_PATH=tmp, QT_QUICK_BACKEND="software")
            proc=subprocess.run(cmd,env=env,capture_output=True,text=True,timeout=16)
            output=proc.stdout+proc.stderr
            print(style,output)
            assert proc.returncode == 0 and not any(p in output for p in ['QWARN','TypeError','ReferenceError','Binding loop'])

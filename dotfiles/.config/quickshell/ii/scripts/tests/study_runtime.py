"""Use a private state directory and a real Quickshell process for each session."""
from pathlib import Path
import os, shutil, subprocess, tempfile

ROOT = Path(__file__).resolve().parents[2]

def session(home, checks):
    (home/'shell.qml').write_text("""import Quickshell
import QtQuick
import qs.services
ShellRoot {
    Timer {
        running: true
        interval: 100
        repeat: true
        onTriggered: {
            if (!StudyDeck.ready && !StudyDeck.error) return;
            stop();
            """+checks+"""
            console.log("STUDY_PASS");
            Qt.quit();
        }
    }
}""")
    env = os.environ | dict(QT_QPA_PLATFORM='offscreen',QT_QUICK_BACKEND='software',XDG_CONFIG_HOME=str(home/'config'),
                            XDG_STATE_HOME=str(home/'state'),XDG_CACHE_HOME=str(home/'cache'))
    result = subprocess.run(['qs','-p',str(home),'--no-color'],env=env,capture_output=True,text=True,timeout=8)
    logs = result.stdout + result.stderr
    assert result.returncode == 0 and 'STUDY_PASS' in logs and 'ERROR' not in logs, logs

def check():
    with tempfile.TemporaryDirectory() as tmp:
        r = Path(tmp)
        (r/'services').mkdir()
        for name in ['StudyCards.js','StudyDeck.qml']:
            shutil.copy2(ROOT/'services'/name, r/'services'/name)
        (r/'modules/common').mkdir(parents=True)
        (r/'modules/common/Directories.qml').write_text('pragma Singleton\nimport Quickshell\nSingleton {property string state:"'+str(r)+'"}')
        (r/'services/Translation.qml').write_text('pragma Singleton\nimport Quickshell\nSingleton {function tr(s) {return s}}')
        (r/'user').mkdir()
        def test(condition):
            return 'if (!('+condition+')) {console.error("FAIL",StudyDeck.feedback); Qt.quit(); return;}'
        session(r, test('StudyDeck.dueCount === 5 && StudyDeck.savePhrase("the book", "das Buch", "en", "de") && StudyDeck.dueCount === 6'))
        session(r, test('StudyDeck.pending[0].front === "das Buch" && !StudyDeck.savePhrase("das Buch","the book","de","en") && StudyDeck.grade(StudyDeck.pending[0].id,true) && StudyDeck.reviewedToday === 1'))
        session(r, test('StudyDeck.dueCount === 5 && StudyDeck.reviewedToday === 1 && StudyDeck.remove(StudyDeck.cards[0].id) && StudyDeck.undo() && StudyDeck.cards[0].front === "das Buch"'))
        path = r/'user/study-deck.json'
        path.write_text('unreadable')
        session(r, test('!StudyDeck.ready && !StudyDeck.savePhrase("my","mein","en","de")'))
        assert path.read_text() == 'unreadable'
    print("STUDY_PASS restart, review, undo, write protection")

if __name__ == '__main__':
    check()

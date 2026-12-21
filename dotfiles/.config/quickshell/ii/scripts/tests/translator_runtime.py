"""Run the real sidebar translator with isolated profile and controlled provider responses."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
from sidebar_left_layout import ROOT, LEFT, create_fixture


def fixture(folder):
    create_fixture(folder)
    shutil.copyfile(ROOT / LEFT / 'Translator.qml', folder / LEFT / 'Translator.qml')
    shutil.copytree(ROOT / LEFT / 'translator', folder / LEFT / 'translator', dirs_exist_ok=True)
    common = folder / 'qs/modules/common'
    with (common/'qmldir').open('a') as stream:
        stream.write("singleton Directories 1.0 Directories.qml\n")
    (common / 'Directories.qml').write_text(f'''pragma Singleton
import QtQuick
QtObject {{
    property string liveCaptionsPythonPath: "{folder}/local-python"
    property string liveCaptionsModelCachePath: "{folder}/models"
}}''')
    config = folder / 'qs/modules/common/Config.qml'
    config.write_text(config.read_text().replace('property var sidebar:', '''
        property QtObject language: QtObject {
            property QtObject translator: QtObject {
                property string sourceLanguage: "Deutsch"
                property string targetLanguage: "English"
                property string engine: "google"
            }
        }
        property var sidebar:''').replace('translator:{enable:true}', 'translator:{enable:true,delay:40}'))


def run(folder):
    fixture(folder)
    # Quickshell automatically treats the shell root as qs.
    shutil.copytree(folder / 'qs', folder, dirs_exist_ok=True, ignore=shutil.ignore_patterns('qmldir'))
    local = folder / 'local-python'
    local.write_text('''#!/bin/sh
IFS= read -r text
[ "$text" = "private" ] || exit 1
echo "offline answer"
''')
    local.chmod(0o700)
    provider = folder / 'trans'
    provider.write_text('''#!/bin/sh
case "$*" in
  *-list-all*) printf 'de    German     Deutsch\\nen    English    English\\nfr    French     Français\\n'; exit;;
esac
IFS= read -r text
case "$text" in
  private*) touch "$XDG_STATE_HOME/leak"; exit 1;;
esac
case "$text:$*" in
  Hallo:*-e" "google*-source" "de*-target" "en*) ;;
  Hallo:*) exit 1;;
  fallback:*-e" "auto*) exit 0;;
  fallback:*-e" "bing*) echo recovered; exit;;
  fallback:*) exit 1;;
esac
case "$text" in
  old) sleep .4; echo STALE;;
  fail) echo "Do not display this!" >&2; exit 1;;
  apple) printf 'Apfel\\n\\n[ English -> Deutsch ]\\n\\nnoun\\n  (der) Apfel\\n    apple\\n';;
  *) printf 'answer %s\\n\\n[ Deutsch -> English ]\\n' "$text";;
esac
''')
    provider.chmod(0o700)
    (folder / 'shell.qml').write_text('''
import QtQuick
import Quickshell
import "modules/ii/sidebarLeft"
ShellRoot {
    property int stage: 0
    property string saved
    Translator {
        id: ui
        width: 300; height: 570
        onSavePhrase: (s, t, from, to) => saved = [s,t,from,to].join("|")
    }
    Timer {
        running:true; repeat:true; interval:90
        onTriggered: {
            switch (stage) {
            case 0:
                if (ui.sourceCode !== "de" || ui.targetCode !== "en") throw Error("language mapping")
                ui.inputField.text = "old"; break
            case 1:
                ui.inputField.text = "Hallo"; break
            case 2:
                if (ui.primaryTranslation !== "answer Hallo") return
                ui.saveCurrent()
                if (saved !== "Hallo|answer Hallo|de|en") throw Error("save " + saved)
                const draft = ui.snapshot()
                ui.inputField.clear()
                if (ui.primaryTranslation) throw Error("stale primary")
                ui.restore(draft)
                if (ui.primaryTranslation !== "answer Hallo") throw Error("restore")
                ui.swapLanguages()
                if (ui.inputField.text !== "answer Hallo" || ui.targetCode !== "de") throw Error("swap")
                ui.inputField.text = "apple"; break
            case 3:
                if (!ui.primaryTranslation) return
                if (ui.primaryTranslation !== "der Apfel") throw Error("German article " + ui.primaryTranslation)
                ui.saveCurrent()
                if (saved !== "apple|der Apfel|en|de") throw Error("save article")
                ui.inputField.text = "fail"; break
            case 4:
                if (!ui.errorText) return
                if (ui.primaryTranslation || ui.errorText.includes("Do not display")) throw Error("provider error")
                ui.inputField.text = "old"; break
            case 5:
                ui.inputField.clear(); interval = 530; break
            case 6:
                if (ui.primaryTranslation || ui.errorText || ui.busy) throw Error("stale after clear")
                ui.preferences.engine = "auto"
                ui.inputField.text = "fallback"; interval = 90; break
            case 7:
                if (!ui.primaryTranslation) return
                if (ui.primaryTranslation !== "recovered") throw Error("engine fallback")
                ui.inputField.clear()
                ui.swapLanguages()
                ui.offline = true
                ui.inputField.text = "private"; break
            case 8:
                if (ui.primaryTranslation !== "offline answer") return
                const localDraft = ui.snapshot()
                ui.inputField.clear()
                ui.offline = false
                ui.restore(localDraft)
                if (!ui.offline || ui.primaryTranslation !== "offline answer") throw Error("offline restore")
                ui.inputField.text = "private missing"; break
            case 9:
                if (!ui.errorText) return
                ui.swapLanguages()
                ui.inputField.text = "private unsupported"; break
            case 10:
                if (ui.busy || ui.primaryTranslation || !ui.offline || ui.localPair) throw Error("direction leak")
                console.log("TRANSLATOR_PASS"); Qt.quit()
            }
            ++stage
        }
    }
}
''')
    env = dict(os.environ, QT_QPA_PLATFORM='offscreen', QSG_RHI_BACKEND='software',
               PATH=str(folder)+os.pathsep+os.environ['PATH'], XDG_STATE_HOME=str(folder/'state'),
               XDG_CONFIG_HOME=str(folder/'config'), XDG_CACHE_HOME=str(folder/'cache'))
    (folder / "state").mkdir(exist_ok=True)
    env.pop('WAYLAND_DISPLAY', None)
    try:
        result = subprocess.run(['qs','-p',str(folder),'--no-color'], env=env, timeout=7,
                                capture_output=True,text=True)
    except subprocess.TimeoutExpired as exc:
        raise AssertionError((exc.stdout or b'').decode()+(exc.stderr or b'').decode()) from exc
    log = result.stdout + result.stderr
    assert result.returncode == 0 and 'TRANSLATOR_PASS' in log and not any(
        msg in log for msg in ['TypeError','ReferenceError','Binding loop','Error:']), log
    assert not (folder/'state/leak').exists(), "Private text reached the network provider"
    print('TRANSLATOR_PASS')


if __name__ == '__main__':
    with tempfile.TemporaryDirectory() as tmp:
        run(Path(tmp))

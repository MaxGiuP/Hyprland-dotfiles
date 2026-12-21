"""Exercise the translator's text editing and language picker without a network or desktop."""
import os
from pathlib import Path
import subprocess
import tempfile
from translator_runtime import fixture


def controls(root):
    fixture(root)
    stub = root / 'Quickshell'
    io = stub / 'Io'
    io.mkdir(parents=True)
    (stub/'qmldir').write_text('module Quickshell\nsingleton Quickshell 1.0 Quickshell.qml\n')
    (stub/'Quickshell.qml').write_text('pragma Singleton\nimport QtQuick\nQtObject {property string clipboardText}')
    (io/'qmldir').write_text('module Quickshell.Io\nProcess 1.0 Process.qml\nStdioCollector 1.0 StdioCollector.qml\n')
    (io/'Process.qml').write_text('''import QtQuick
QtObject {
    property bool running
    property var command
    property QtObject stdout
    property QtObject stderr
    property bool stdinEnabled
    function write(data) {}
    signal started()
    signal exited(int code)
}''')
    (io/'StdioCollector.qml').write_text('import QtQuick\nQtObject {property string text; signal streamFinished()}')


def exercise(root):
    controls(root)
    (root / 'tst_translator.qml').write_text('''
import QtQuick
import QtTest
import Quickshell
import "modules/ii/sidebarLeft"
Item {
    width: 850; height: 870
    property string saved
    Translator {
        id: ui
        width: 460; height: 700
        onSavePhrase: (s, t, from, to) => saved = [s,t,from,to].join("|")
    }
    TestCase {
        name: "Translator"
        when: windowShown
        function item(name) {
            const obj = findChild(ui, name)
            verify(!!obj, name)
            return obj
        }
        function test_input() {
            ui.focusActiveItem()
            ui.inputField.text = "Hallo"
            keyClick(Qt.Key_L, Qt.ControlModifier)
            compare(ui.inputField.selectedText, "Hallo")
            keyClick(Qt.Key_Right)
            ui.result = {primary:"Hello",detected:"de"}
            keyClick(Qt.Key_S, Qt.ControlModifier)
            compare(saved,"Hallo|Hello|de|en")
            keyClick(Qt.Key_C, Qt.ControlModifier | Qt.ShiftModifier)
            compare(Quickshell.clipboardText, "Hello")
            keyClick(Qt.Key_S, Qt.ControlModifier | Qt.ShiftModifier)
            compare(ui.inputField.text, "Hello")
            compare(ui.targetCode, "de")
            keyClick(Qt.Key_Return, Qt.ControlModifier)
            compare(ui.inputField.text, "Hello")
            verify(ui.busy)
            keyClick(Qt.Key_Tab)
            verify(!ui.inputField.activeFocus)
            compare(ui.inputField.text, "Hello")
        }
        function test_offline() {
            ui.inputField.clear()
            if (ui.sourceCode !== "de") ui.swapLanguages()
            verify(!ui.offline)
            mouseClick(item("translatorOffline"))
            verify(ui.offline)
            ui.swapLanguages()
            verify(ui.blocked)
            verify(!item("translatorOffline").enabled)
            verify(!item("translateNow").enabled)
            mouseClick(item("translatorOnline"))
            verify(!ui.offline)
        }
        function test_picker() {
            mouseClick(item("translatorTo"))
            tryVerify(() => item("languageSearch").activeFocus)
            item("languageSearch").text = "German"
            compare(item("translationLanguages").count, 1)
            keyClick(Qt.Key_Return)
            compare(ui.targetCode, "de")
            verify(ui.inputField.activeFocus)
            mouseClick(item("translatorFrom"))
            keyClick(Qt.Key_Escape)
            verify(!ui.showLanguageSelector)
        }
        function test_size() {
            for (const width of [280,320,460,820]) {
                ui.width = width
                wait(30)
                for (const name of ["translateInput","translateOutput","savePhraseButton","translatorOffline","translatorOnline","translatorFrom","translatorTo"]) {
                    const obj = item(name)
                    const x = obj.mapToItem(ui, 0, 0).x
                    verify(obj.width > 32 && x >= 0 && obj.width + x <= ui.width, name+" "+ width)
                }
            }
        }
    }
}
''')
    for style in ['Basic','Material']:
        env = dict(os.environ, QT_QPA_PLATFORM='offscreen', QT_QUICK_BACKEND='software',
                   QT_QUICK_CONTROLS_STYLE=style, QML_IMPORT_PATH=str(root))
        result = subprocess.run(['/usr/lib/qt6/bin/qmltestrunner','-input',str(root)],env=env,
                                capture_output=True,text=True,timeout=15)
        log = result.stdout + result.stderr
        print(log)
        assert not result.returncode and 'QWARN' not in log


if __name__ == '__main__':
    with tempfile.TemporaryDirectory() as tmp:
        exercise(Path(tmp))

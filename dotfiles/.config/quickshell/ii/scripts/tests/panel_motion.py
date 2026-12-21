"""Exercise the shell's real reveal controller without creating desktop surfaces."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]

def run():
    with tempfile.TemporaryDirectory() as name:
        tree = Path(name)
        fake = tree / 'qs/modules/common'
        fake.mkdir(parents=True)
        (fake / 'qmldir').write_text('module qs.modules.common\nsingleton Appearance 1.0 Appearance.qml\n')
        (fake / 'Appearance.qml').write_text('pragma Singleton\nimport QtQuick\nQtObject { property bool reduceMotion: false }')
        for component in ('AnimatedValue', 'PanelTransition'):
            shutil.copy(ROOT/f'modules/common/widgets/{component}.qml', tree)
        (tree/'tst_panel_motion.qml').write_text('''import QtQuick
import QtTest
import qs.modules.common
Item {
    width: 420; height: 360
    property bool requested: false
    PanelTransition { id: initiallyOpen; open: true }
    PanelTransition { id: panel; open: requested }
    Loader {
        id: loader; active: panel.mapped
        sourceComponent: Item { opacity: panel.progress }
    }
    TestCase {
        name: "PanelMotion"
        when: windowShown
        function cleanup() {
            Appearance.reduceMotion = true
            requested = false
            Appearance.reduceMotion = false
        }
        function test_closeAndReopen() {
            verify(!loader.item)
            requested = true
            const first = loader.item
            verify(!!first)
            tryVerify(()=>panel.progress > 0 && panel.progress < 1)
            tryCompare(panel, "progress", 1)
            requested = false
            verify(panel.mapped && !panel.open)
            tryVerify(()=>panel.progress < 1 && panel.progress > 0)
            const before = panel.progress
            requested = true
            compare(panel.progress, before)
            tryCompare(panel, "progress", 1)
            compare(loader.item, first)
            requested = false
            tryCompare(panel, "mapped", false)
            verify(!loader.item)
        }
        function test_noMotion() {
            Appearance.reduceMotion = true
            requested = true
            compare(panel.progress,1)
            requested = false
            compare(panel.progress,0)
            verify(!loader.item)
        }
        function test_switchMode() {
            requested = true
            tryVerify(()=>panel.progress > 0 && panel.progress < 1)
            Appearance.reduceMotion = true
            compare(panel.progress, 1)
            Appearance.reduceMotion = false
            requested = false
            verify(panel.mapped)
            Appearance.reduceMotion = true
            verify(!loader.item)
            Appearance.reduceMotion = false
            wait(240)
            verify(!panel.mapped)
            compare(panel.progress,0)
        }
        function test_alreadyOpenAtStartup() {
            compare(initiallyOpen.progress, 1)
            verify(initiallyOpen.mapped)
        }
        function test_cancelBeforeFirstFrame() {
            requested = true
            requested = false
            wait(80)
            verify(!panel.mapped)
            compare(panel.progress,0)
        }
    }
}''')
        process = subprocess.run(['/usr/lib/qt6/bin/qmltestrunner', '-input', name], timeout=15,
            env=os.environ | {'QML_IMPORT_PATH': name, 'QT_QPA_PLATFORM': 'offscreen', 'QT_QUICK_BACKEND': 'software'},
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        print(process.stdout)
        assert process.returncode == 0 and 'QWARN' not in process.stdout

if __name__ == '__main__':
    run()

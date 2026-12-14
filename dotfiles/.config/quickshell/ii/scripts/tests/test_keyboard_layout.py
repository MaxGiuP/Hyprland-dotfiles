"""Exercise keyboard switching and on-screen legends with no real compositor."""
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest


QS = Path(__file__).resolve().parents[2]
SCRIPT = QS.parents[1] / 'hypr/hyprland/scripts/keyboard_layout.py'


class KeyboardLayout(unittest.TestCase):
    def switch(self, keyboards, fail=False):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp)
            mock = path / 'hyprctl'
            mock.write_text("""#!/usr/bin/python3
from pathlib import Path
import sys
if sys.argv[1:] == ['-j','devices']:
    print(Path('devices.json').read_text())
else:
    Path('command.json').write_text(__import__('json').dumps(sys.argv[1:]))
    print('ok')
""")
            mock.chmod(0o700)
            (path / 'devices.json').write_text(json.dumps({'keyboards': keyboards}))
            result = subprocess.run(['/usr/bin/python3', SCRIPT, 'next'], cwd=path, timeout=5,
                                    capture_output=True, text=True, env={'HOME': tmp, 'PATH': tmp + ':/usr/bin'})
            self.assertEqual(result.returncode == 0, not fail, result.stderr)
            file = path / 'command.json'
            return json.loads(file.read_text()) if file.exists() else None

    def test_layout_sync_uses_main_index(self):
        keyboards = [dict(name='other', layout='it,de', active_layout_index=1),
                     dict(name='---main-1', main=True, layout='it,de', active_layout_index=0)]
        self.assertEqual(self.switch(keyboards), ['switchxkblayout', 'all', '1'])
        keyboards[1]['active_layout_index'] = 1
        self.assertEqual(self.switch(keyboards), ['switchxkblayout', 'all', '0'])

    def test_temporary_keyboard_uses_hardware_group(self):
        devices = [dict(name='physical', layout='it,de', active_layout_index=1),
                   dict(name='hl-virtual-keyboard-osk', layout='it,de', main=True, active_layout_index=0)]
        self.assertEqual(self.switch(devices), ['switchxkblayout', 'all', '0'])

    def test_mixed_profiles_preserve_other_keyboards(self):
        keyboards = [dict(name='other', layout='de,it', active_layout_index=0),
                     dict(name='---main-1', main=True, layout='it,de', active_layout_index=1),
                     dict(name='remapper', layout='it,de', active_layout_index=1),
                     dict(name='custom', layout='it,de', variant=',nodeadkeys', active_layout_index=1)]
        cmd = self.switch(keyboards)
        self.assertEqual(cmd[0], '--batch')
        self.assertEqual([s.strip() for s in cmd[1].split(';') if s.strip()],
                         ['switchxkblayout ---main-1 0', 'switchxkblayout remapper 0'])

    def test_missing_or_malformed_input_never_switches(self):
        self.assertIsNone(self.switch([], fail=True))
        self.assertIsNone(self.switch([dict(layout='it,de', main=True, active_layout_index=2)], fail=True))
        self.assertIsNone(self.switch([dict(layout='it', main=True, active_layout_index=0)]))
        self.assertIsNone(self.switch([dict(name='bad;name', layout='it,de', main=True, active_layout_index=0),
                                       dict(layout='us')], fail=True))

    def test_italian_legends_and_layout_refresh(self):
        service = (QS / 'services/HyprlandXkb.qml').read_text()
        self.assertNotIn('Config.options.osk.layout =', service)
        for file in ['UtilButtons.qml', 'HyprlandXkbIndicator.qml']:
            bar = (QS / 'modules/ii/bar' / file).read_text()
            self.assertIn('HyprlandXkb.switchLayout()', bar)
            self.assertNotIn('switchxkblayout', bar)
        bindings = service[service.index('    readonly property var keyboard:'):service.index('    function switchLayout()')]
        bindings = bindings.replace('PeripheralSettings.keyboards', 'root.keyboards')
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp)
            (path / 'layouts.js').write_bytes((QS / 'modules/ii/onScreenKeyboard/layouts.js').read_bytes())
            (path / 'tst_layout.qml').write_text('''import QtQuick
import QtTest
import "layouts.js" as Layouts
TestCase {
    id: root
    name: "KeyboardLayouts"
    property var keyboards: []
''' + bindings + '''
    function test_change() {
        compare(root.layoutCodes.length, 0)
        compare(root.currentLayoutCode, "")
        root.keyboards = [{name: "other", layout:"us"}, {main:true, layout:"it,de", active_keymap:"German", active_layout_index:1}]
        compare(root.currentLayoutCode, "de")
        compare(root.currentLayoutName, "German")
        compare(Layouts.activeName("Italian", root.oskLayoutName, root.layoutCodes), "German")
        root.keyboards = [{main:true, layout:"it,de", active_keymap:"Italian", active_layout_index:0}]
        compare(root.currentLayoutCode, "it")
        root.keyboards = []
        compare(root.currentLayoutCode, "")
    }
    function test_saved_choice() {
        compare(Layouts.activeName("Italian", "German", ["it","de"]), "German")
        compare(Layouts.activeName("Italian", "", []), "Italian")
        compare(Layouts.activeName("Russian", "German", ["it","de"]), "Russian")
        compare(Layouts.activeName("qwerty_full", "Italian", ["it","de"]), "Italian")
    }
    function test_legends() {
        const it = Layouts.byName.Italian.keys.reduce((all, row) => all.concat(row), [])
        const de = Layouts.byName.German.keys.reduce((all, row) => all.concat(row), [])
        const key = (keys, code) => keys.find(k => k.keycode === code)
        compare(key(it, 21).label, "y")
        compare(key(de, 21).label, "z")
        compare(key(it, 44).label, "z")
        compare(key(it, 26).label, "è")
        compare(key(it, 26).labelShift, "é")
        compare(key(it, 39).label, "ò")
        compare(key(it, 43).label, "ù")
        compare(key(it, 86).label, "<")
    }
}
''')
            result = subprocess.run(['/usr/lib/qt6/bin/qmltestrunner', '-input', tmp],
                                    env=dict(os.environ, HOME=tmp, XDG_RUNTIME_DIR=tmp,
                                             QT_QPA_PLATFORM='offscreen', QT_QUICK_BACKEND='software'),
                                    capture_output=True, text=True, timeout=12)
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            self.assertNotIn('QWARN', result.stdout)


if __name__ == '__main__':
    unittest.main()

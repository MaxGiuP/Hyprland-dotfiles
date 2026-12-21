"""Offline checks for active keybinding discovery and immutable key labels."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
PARSER = ROOT / 'scripts/hyprland/get_keybinds.py'
KEYBINDS = ROOT / 'modules/ii/cheatsheet/ShortcutLabels.js'
SAMPLE = """local function bind(modifiers, ...)
    if has_super and has_alt ~= has_ctrl then
        -- The desktop's Super modifier remapping wrapper
    end
end
-- #!
-- ##! Window
bind([[Super ALT]], [[Right]], [[resizeactive]], [[50 0]], nil) -- Resize
bind([[Ctrl+Super]], [[T]], [[exec]], [[wallpaper]], nil) -- Wallpaper
raw_bind([[Super+Ctrl]], [[T]], [[exec]], [[translator]], nil) -- Translator
bind([[Super]], key, [[exec]], superSearchMenu .. [[ cancel]], nil)
bind([[Super]], [[Y]], [[exec]], [[ignore]], nil) -- [hidden] Ignore me
-- #/# bind = Ctrl+Super, ←/→,, # Change workspace
bind([[Ctrl+Alt]], [[Delete]], [[global]], [[session]], nil) -- Session
bind([[Super+Alt+Ctrl]], [[T]], [[exec]], [[both]], nil) -- Both
bind("Super", "A", "global", "open", {description = "Öffnen ✨"})
"""


class Shortcuts(unittest.TestCase):
    def read(self, content, root=''):
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp)/'hyprland'
            folder.mkdir()
            script = folder/'keybinds.lua'
            script.write_text(content)
            (folder/'keybinds.user.lua').write_text('-- #!\n-- ##! Extra\nbind([[Super]], [[E]], [[exec]], [[custom]], nil) -- Custom')
            (folder.parent/'hyprland.lua').write_text(root)
            env = dict(os.environ)
            env.pop('ILLOGICAL_IMPULSE_VIRTUAL_ENV', None)
            output = subprocess.check_output([PARSER, '--path', script, '--active'], env=env, timeout=3)
            return {item['comment']:item['mods']+[item['key']] for col in json.loads(output)['children']
                    for group in col['children'] for item in group['keybinds']}

    def test_physical_modifiers_and_raw_binds(self):
        rows = self.read(SAMPLE)
        self.assertEqual(rows['Translator'], ['Super', 'Ctrl', 'T'])
        self.assertEqual(rows['Wallpaper'], ['Alt', 'Super', 'T'])
        self.assertEqual(rows['Resize'], ['Super', 'Ctrl', 'Right'])
        self.assertEqual(rows['Change workspace'], ['Alt', 'Super', '←/→'])
        self.assertEqual(rows['Session'], ['Ctrl', 'Alt', 'Delete'])
        self.assertEqual(rows['Both'], ['Super', 'Alt', 'Ctrl', 'T'])
        self.assertEqual(rows['Öffnen ✨'], ['Super', 'A'])
        self.assertEqual(len(rows), 7)

    def test_load_only_enabled_user_bindings(self):
        include = 'dofile(os.getenv("HOME") .. "/.config/hypr/hyprland/keybinds.user.lua")'
        self.assertNotIn('Custom', self.read(SAMPLE, '-- ' + include))
        self.assertEqual(self.read(SAMPLE, '  ' + include)['Custom'], ['Super','E'])

    def test_disabled_lua_blocks(self):
        disabled = '--[=[\n' + SAMPLE + '\n]=]\n'
        enabled = '-- #!\n-- ##! Practice\nraw_bind([[Super+Ctrl]], [[G]], [[exec]], [[learn]], nil) -- German practice'
        include = '--[[\ndofile(os.getenv("HOME") .. "/.config/hypr/hyprland/keybinds.user.lua")\n]]'
        self.assertEqual(self.read(disabled + enabled, include), {'German practice': ['Super', 'Ctrl', 'G']})

    def test_plain_config_does_not_swap(self):
        self.assertEqual(self.read('-- #!\n-- ##! Keys\nbind([[Super+Ctrl]], [[F]], [[exec]], [[foo]]) -- Plain')['Plain'],
                         ['Super', 'Ctrl', 'F'])

    @unittest.skipUnless(shutil.which('node'), 'Node required to check QML JavaScript')
    def test_search_and_reopen(self):
        assertions = """
          const assert = require('node:assert/strict')
          const bind = Object.freeze({mods: Object.freeze(['Super', 'Ctrl']), key: '←/↑/→/↓', comment: 'Resize window'})
          const symbols = {Super:'◆'}
          const label = () => keyLabels(bind, symbols, false)
          assert.deepEqual(label(), ['◆ Ctrl ←/↑/→/↓'])
          assert.deepEqual(label(), ['◆ Ctrl ←/↑/→/↓'])
          assert.deepEqual(keyLabels(bind, symbols, true), ['◆', 'Ctrl', '←/↑/→/↓'])
          assert.deepEqual(keyLabels({mods:['Super'],key:'Super_L'}, symbols, false), ['◆'])
          assert.equal(matches(bind, 'Window', words('super+ctrl arrow'), symbols), true)
          assert.equal(matches(bind, 'Window', words('resize Ctrl'), symbols), true)
          assert.equal(matches(bind, 'Window', words('strg pfeil größe'), symbols, 'Größe ändern'), true)
          assert.equal(matches(bind, 'Window', words('Alt'), symbols), false)
        """
        subprocess.run(['node', '-e', KEYBINDS.read_text() + assertions], check=True, timeout=5)


if __name__ == '__main__':
    unittest.main()

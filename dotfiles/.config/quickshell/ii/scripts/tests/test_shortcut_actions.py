"""Run the shortcut helpers with fake lock, power, capture and clipboard tools."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

SCRIPTS = Path(__file__).resolve().parents[4] / 'hypr/hyprland/scripts'


class ShortcutActions(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.home = Path(temp.name)
        for name in ['lock_then_suspend.sh','copy_region_text.sh']:
            shutil.copy2(SCRIPTS / name, self.home / name)
        for tool in ['dirname', 'realpath', 'bash', 'cat']:
            (self.home / tool).symlink_to('/usr/bin/' + tool)
        for name, body in {
            'notify-send': 'exit 0',
            'systemctl': 'echo "$*" >>power',
            'lock_with_quickshell.sh': 'echo lock >>power; exit "$REQUEST"',
            'quickshell_session_is_locked.sh': 'exit "$STATUS"',
            'sleep': ':',
            'slurp': 'echo "10,20 80x90"; exit "$SELECTION"',
            'grim': 'echo pixels; exit "$CAPTURE"',
            'tesseract': 'cat >/dev/null; echo "$WORDS"; exit "$OCR"',
            'wl-copy': 'cat >clipboard',
        }.items():
            path = self.home / name
            path.write_text('#!/usr/bin/bash\n' + body + '\n')
            path.chmod(0o700)

    def run_action(self, name, **overrides):
        env = dict(PATH=str(self.home), HOME=str(self.home), SELECTION='0', CAPTURE='0',
                   OCR='0', WORDS='captured', REQUEST='0', STATUS='0')
        env.update(overrides)
        return subprocess.run([self.home / name], cwd=self.home, env=env, timeout=8).returncode

    def test_wait_for_lock(self):
        for request,status,expected in [('1','0','lock'),('0','1','lock'),('0','0','lock\nsuspend')]:
            result = self.run_action('lock_then_suspend.sh', REQUEST=request, STATUS=status)
            self.assertEqual(result == 0, status == request == '0')
            power = self.home/'power'
            self.assertEqual(power.read_text().strip(),expected)
            power.write_text('')

    def test_clipboard_is_preserved_on_cancel_or_failure(self):
        image = self.home/'tmp.png'
        image.write_bytes(b'original')
        clipboard = self.home/'clipboard'
        clipboard.write_text('original')
        for args in [{'SELECTION':'1'}, {'CAPTURE':'1'}, {'OCR':'1'}, {'WORDS':'  '}]:
            self.run_action('copy_region_text.sh', **args)
            self.assertEqual(clipboard.read_text(),'original')
        self.assertEqual(self.run_action('copy_region_text.sh'),0)
        self.assertEqual(clipboard.read_text(),'captured')
        self.assertEqual(image.read_bytes(),b'original')


if __name__ == '__main__':
    unittest.main()

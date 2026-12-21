"""Quick checks for the desktop launcher and on-demand dashboard."""
import json
from pathlib import Path
import os
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]


class DesktopSearch(unittest.TestCase):
    def test_direct_names(self):
        with tempfile.TemporaryDirectory() as tmp:
            home = Path(tmp)
            (home/'Documents/Notes').mkdir(parents=True)
            (home/'Documents/Notes/Monday Report.txt').write_text("not for display")
            (home/'Documents/Notes/.private Report.txt').touch()
            (home/'Documents/Report link').symlink_to(home/'Documents/Notes/Monday Report.txt')
            (home/'Downloads').mkdir()
            (home/'Downloads/report.pdf').touch()
            (home/'Downloads/report.desktop').touch()
            cmd = ['python3', str(ROOT/'scripts/system/launcher-files.py')]
            def lookup(q):
                env = dict(os.environ, HOME=tmp, XDG_CONFIG_HOME=tmp)
                return json.loads(subprocess.check_output(cmd+[q],env=env,timeout=3))
            self.assertEqual([Path(item).name for item in lookup('Report')], ['report.pdf', 'Monday Report.txt'])
            self.assertEqual(lookup('not for display'), [])
            self.assertEqual(lookup('$(echo *)'), [])
            self.assertEqual(lookup(''), [])

    def test_snapshot(self):
        cmd = ['bash', str(ROOT / 'scripts/system/system-health.sh'), 'snapshot']
        data = subprocess.check_output(cmd, text=True, timeout=10)
        self.assertIn('complete\t1\n', data)
        self.assertIn('diskFree\t', data)
        self.assertIn('failedScopes\t', data)

    def test_providers(self):
        test = ROOT / 'tests/expansion_launcher_qml'
        env = dict(os.environ, QT_QPA_PLATFORM='offscreen', QT_QUICK_BACKEND='software')
        runner = '/usr/lib/qt6/bin/qmltestrunner'
        subprocess.run([runner,'-import',str(test/'imports'),'-input',str(test)],
                       env=env, check=True, timeout=15)


if __name__ == '__main__':
    unittest.main()

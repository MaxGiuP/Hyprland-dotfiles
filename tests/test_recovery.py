import os
from pathlib import Path
from subprocess import run
import tempfile
import unittest

SCRIPT = Path(__file__).resolve().parents[1] / 'dotfiles/.local/bin/ii-recovery'


class Recovery(unittest.TestCase):
    def test_restore_and_protection(self):
        with tempfile.TemporaryDirectory(dir=SCRIPT.parents[3]) as tmp:
            home = Path(tmp)
            settings = home / '.config/illogical-impulse/config.json'
            settings.parent.mkdir(parents=True)
            settings.write_text('first')
            (settings.parent / 'credentials').write_text('ignore')
            key = home / '.local/share/ii-backup/recovery.key'
            key.parent.mkdir(parents=True)
            key.write_text('private')
            qml = home / '.config/quickshell/ii/shell.qml'
            qml.parent.mkdir(parents=True)
            qml.write_text('sample')
            save = home / 'Games/mo2-lint/mo2-skyrim_se-steam/profiles/Play/saves/A.ess'
            save.parent.mkdir(parents=True)
            save.write_bytes(b'one')
            base = home / '.local/state/ii-recovery'
            base.mkdir(parents=True)
            unrelated = base / 'keep'
            unrelated.write_text('untouched')
            env = dict(os.environ, HOME=tmp, XDG_STATE_HOME=str(home / '.local/state'))
            run([SCRIPT], env=env, check=True)
            save.write_bytes(b'two')
            snapshots = sorted(base.glob('restore-*'))
            self.assertEqual(len(snapshots), 1)
            self.assertEqual((snapshots[0] / save.relative_to(home)).read_bytes(), b'one')
            self.assertEqual((snapshots[0] / settings.relative_to(home)).read_text(), 'first')
            self.assertFalse(list(base.rglob('credentials')))
            self.assertFalse(list(base.rglob('recovery.key')))
            self.assertEqual((snapshots[0] / qml.relative_to(home)).read_text(), 'sample')
            self.assertEqual(snapshots[0].stat().st_mode & 0o077, 0)
            for _ in range(5):
                run([SCRIPT], env=env, check=True)
            self.assertEqual(len(list(base.glob('restore-*'))), 5)
            self.assertEqual(unrelated.read_text(), 'untouched')


if __name__ == '__main__':
    unittest.main()

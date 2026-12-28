import os
from pathlib import Path
import runpy
import subprocess
import tempfile
import unittest

REPO = Path(__file__).resolve().parents[1]
BIN = REPO / 'dotfiles/.local/bin'
BACKUP_BIN = REPO / 'plugins/encrypted-volume-backup/files/.local/bin/ii-volume-backup'


class Helpers(unittest.TestCase):
    def test_storage_levels(self):
        levels = runpy.run_path(str(BIN / 'ii-storage-check'))['levels']
        self.assertEqual(levels(100, 200, 65, 20), dict(root=0, boot=0, metadata=0, unallocated=0))
        self.assertEqual(levels(70, 150, 90, 10), dict(root=1, boot=1, metadata=1, unallocated=1))
        self.assertEqual(levels(20, 55, 95, 2), dict(root=2, boot=2, metadata=2, unallocated=2))

    def test_backup_rejects_missing_and_invalid_devices(self):
        with tempfile.TemporaryDirectory() as tmp:
            setup = Path(tmp) / '.local/share/ii-backup'
            setup.mkdir(parents=True)
            (setup / 'recovery.key').write_text('fixture')
            for value in ('../invalid', 'a' * 39):
                (setup / 'volume-uuid').write_text(value + '\n')
                result = subprocess.run([BACKUP_BIN, 'init'],
                                        env=dict(os.environ, HOME=tmp),
                                        capture_output=True, timeout=5)
                self.assertNotEqual(result.returncode, 0)
                self.assertFalse((setup / 'job.lock').exists())
                self.assertFalse(list(Path(tmp).rglob('ii-desktop-backup')))


if __name__ == '__main__':
    unittest.main()

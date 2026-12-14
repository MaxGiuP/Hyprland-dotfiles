from pathlib import Path
import runpy, tempfile, unittest, os
from unittest.mock import patch
m = runpy.run_path(str(Path(__file__).resolve().parents[1]/'dotfiles/.local/bin/ii-brave-performance'))
class Brave(unittest.TestCase):
    def test_privacy(self):
        self.assertEqual(m['role'](b'brave --type=renderer --extension-process https://private'), 'Extension')
        self.assertEqual(m['role'](b'brave\x00--type=renderer\x00'), 'Page')
        self.assertEqual(m['role'](b'brave --type=private-value'), 'Helper')
        self.assertEqual(m['report']({(1,'a'):10}, {(1,'b'):(300, 'GPU', 2)}, 2)[0]['cpu'], 0)
    def test_scope(self):
        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            group = root/'app-Brave-1.scope'; group.mkdir()
            proc = root/'proc'; (proc/'1').mkdir(parents=True); (proc/'2').mkdir()
            brave = root/'brave'; brave.touch()
            (proc/'1/exe').symlink_to(brave)
            (proc/'2/exe').touch()
            ids = group/'cgroup.procs'; ids.write_text('1\n')
            weight = group/'cpu.weight'; weight.write_text('100\n')
            guard = m['GameWeights']()
            valid = lambda g: m['exclusive'](g, proc, brave)
            self.assertFalse(m['exclusive'](root/'session-3.scope', proc, brave))
            guard.refresh([group], valid)
            self.assertEqual(weight.read_text().strip(), '25')
            ids.write_text('1\n2\n')
            guard.refresh([group], valid)
            self.assertEqual(weight.read_text().strip(), '100')
            guard = m['GameWeights']()
            ids.write_text('1\n')
            guard.refresh([group], valid)
            weight.write_text('88\n')
            guard.refresh([])
            self.assertEqual(weight.read_text().strip(), '88')
    def test_launch_scope(self):
        self.assertIn('--property=CPUWeight=25',m['launch_command']())
        with patch('shutil.which', return_value='/usr/bin/brave'):
            self.assertEqual(m['launch_command']()[-1], '/usr/bin/brave')
if __name__ == '__main__': unittest.main()

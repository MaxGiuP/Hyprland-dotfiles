"""Real subprocess lifecycle and capture argv for the managed watcher pair."""
from pathlib import Path
import importlib.util, os, signal, subprocess, tempfile, time, unittest
ROOT=Path(__file__).resolve().parents[2]
BACKEND=ROOT/'scripts/desktop_expansion/clipboard_watchers.py'
class Watchers(unittest.TestCase):
 def test_capture_command_and_pair_shutdown(self):
  self.assertTrue(BACKEND.exists(), 'managed capture watchers are missing')
  with tempfile.TemporaryDirectory(prefix='clipboard-watchers-') as temp:
   root=Path(temp); bin=root/'bin';bin.mkdir(); trace=root/'trace'; ended=root/'ended'
   fake=bin/'wl-paste';fake.write_text('#!/usr/bin/python3\nimport os,signal,sys,time,json\nfrom pathlib import Path\nwith Path(os.environ["WATCHER_TRACE"]).open("a") as f:f.write(json.dumps(sys.argv[1:])+"\\n")\ndef done(*a):\n with Path(os.environ["WATCHER_ENDED"]).open("a") as f:f.write(sys.argv[2]+"\\n")\n sys.exit(0)\nsignal.signal(signal.SIGTERM,done)\nwhile True:time.sleep(.02)\n');fake.chmod(0o700)
   env={**os.environ,'PATH':str(bin)+':'+os.environ['PATH'],'WATCHER_TRACE':str(trace),'WATCHER_ENDED':str(ended)}
   child=subprocess.Popen(['python',str(BACKEND)],env=env,stdout=subprocess.PIPE,stderr=subprocess.PIPE,text=True)
   try:
    deadline=time.monotonic()+3
    while time.monotonic()<deadline and (not trace.exists() or len(trace.read_text().splitlines())<2):time.sleep(.02)
    self.assertTrue(trace.exists(),'watchers were not started')
    import json
    rows=[json.loads(r) for r in trace.read_text().splitlines()]
    self.assertEqual({r[1] for r in rows},{'text','image'})
    for row in rows:
     self.assertEqual(row[:1],['--type']);self.assertEqual(row[2],'--watch');self.assertIn('--capture',row)
     self.assertTrue(any(x.endswith('/desktop_expansion/clipboard_control.py') for x in row))
    child.send_signal(signal.SIGTERM);self.assertEqual(child.wait(timeout=3),0)
    self.assertEqual(set(ended.read_text().splitlines()),{'text','image'})
   finally:
    if child.poll() is None:child.kill();child.wait()
    child.communicate()
if __name__=='__main__':unittest.main()

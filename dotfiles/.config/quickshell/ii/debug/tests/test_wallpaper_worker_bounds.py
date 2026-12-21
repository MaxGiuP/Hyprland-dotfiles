import fcntl, json, os, pathlib, shutil, subprocess, tempfile, time, unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
class WorkerTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.p = pathlib.Path(self.tmp.name)
        self.script = self.p/'scripts/colors/switchwall.sh'
        self.script.parent.mkdir(parents=True)
        shutil.copy2(os.environ.get('WORKER_SOURCE', ROOT/'scripts/colors/switchwall.sh'), self.script)
        self.bin = self.p/'bin'; self.bin.mkdir()
        self.config = self.p/'config/illogical-impulse/config.json'
        self.config.parent.mkdir(parents=True)
        self.img = self.p/'a.png'; self.img.write_bytes(b'fixture')
        self.doc = {'background': {'wallpaperPath':str(self.img), 'thumbnailPath':str(self.img)}, 'appearance':{'palette':{'type':'scheme-tonal-spot'}, 'wallpaperTheming':{'enableQtApps':False,'enableAppsAndShell':True,'terminalGenerationProps':{}}}}
        self.config.write_text(json.dumps(self.doc))
        (self.p/'config/hypr/hyprland/scripts').mkdir(parents=True)
        (self.p/'venv/bin').mkdir(parents=True)
        (self.p/'venv/bin/activate').write_text('deactivate() { :; }\n')
        self.log = self.p/'calls'
        self.env = dict(os.environ, PATH=str(self.bin)+':/usr/bin:/bin', HOME=str(self.p), XDG_CONFIG_HOME=str(self.p/'config'), XDG_STATE_HOME=str(self.p/'state'), XDG_CACHE_HOME=str(self.p/'cache'), II_WALLPAPER_WORKER_NICED='1', ILLOGICAL_IMPULSE_VIRTUAL_ENV=str(self.p/'venv'), LOG=str(self.log), FIXTURE_CONFIG=str(self.config))
        self.adapter('gsettings', 'echo gsettings "$@" >> "$LOG"\n')
        self.adapter('pkill', 'echo pkill >> "$LOG"\n')
        self.adapter('hyprctl', 'echo \'[{"width":100,"height":100,"name":"FIXTURE"}]\'\n')
        self.adapter('identify', 'echo 100\n')
        self.adapter('python3', 'echo generator "$@" >> "$LOG"\necho "primary: #123456;"\n')
        self.adapter('matugen', 'echo matugen "$@" >> "$LOG"\nif [ "$STALE_IN_MATUGEN" = 1 ]; then /usr/bin/python3 -c \'import json,os; p=os.environ["FIXTURE_CONFIG"]; d=json.load(open(p)); d["background"]["wallpaperPath"]="new.png"; json.dump(d,open(p,"w"))\'; fi\n')
        self.helper('applycolor.sh', '#!/bin/bash\necho apply >> "$LOG"\n')
        self.helper('code/material-code-set-color.sh', '#!/bin/bash\necho helper >> "$LOG"\nsleep "${HELPER_SLEEP:-0}"\n')
    def adapter(self, name, body):
        p = self.bin/name; p.write_text('#!/bin/bash\n'+body); p.chmod(0o755)
    def helper(self,name,body):
        p = self.script.parent/name; p.parent.mkdir(parents=True,exist_ok=True); p.write_text(body); p.chmod(0o755)
    def run_worker(self, *args, **env):
        with open(self.p/'output','ab') as out:
            start=time.monotonic()
            subprocess.run([str(self.script),'--image',str(self.img),'--mode','dark','--animation-settled',*args],env=dict(self.env,**env),stdout=out,stderr=out,timeout=6,check=True)
        return time.monotonic()-start
    def calls(self): return self.log.read_text() if self.log.exists() else ''
    def test_theme_only_does_not_launch_selection_side_effects(self):
        self.run_worker('--theme-only')
        self.assertNotIn('pkill',self.calls())
    def test_detached_helper_does_not_hold_palette_lock(self):
        self.run_worker('--theme-only',HELPER_SLEEP='2')
        # Wait for detached helper to begin, not for it to finish.
        end=time.monotonic()+1
        while 'helper' not in self.calls() and time.monotonic()<end: time.sleep(.01)
        elapsed=self.run_worker('--theme-only')
        print(f'lock reacquisition fixture: {elapsed:.3f}s',flush=True)
        self.assertLess(elapsed,1)
    def test_stale_after_matugen_skips_terminal_generation(self):
        self.run_worker('--theme-only',STALE_IN_MATUGEN='1')
        self.assertNotIn('generator',self.calls())
    def test_modes_and_legacy_static_persistence(self):
        self.run_worker()
        self.assertIn('--mode dark',self.calls())
        self.assertEqual(json.loads(self.config.read_text())['background']['thumbnailPath'],str(self.img))
        self.run_worker('--theme-only','--mode','light')
        self.assertIn('--mode light',self.calls())
    def test_video_theme_only_rejected_without_effects(self):
        self.img=self.p/'video.mp4'; self.img.write_bytes(b'fixture')
        with self.assertRaises(subprocess.CalledProcessError): self.run_worker('--theme-only')
        self.assertEqual(self.calls(),'')
    def test_queued_stale_request_exits_before_lock_released(self):
        lock=self.p/'state/quickshell/user/generated/wallpaper/theme.lock'
        lock.parent.mkdir(parents=True)
        with lock.open('w') as owner:
            fcntl.flock(owner,fcntl.LOCK_EX)
            with open(self.p/'output','ab') as out:
                worker=subprocess.Popen([str(self.script),'--image',str(self.img),'--theme-only'],env=self.env,stdout=out,stderr=out)
                try:
                    time.sleep(.1)
                    self.doc['background']['wallpaperPath']='new.png'
                    self.config.write_text(json.dumps(self.doc))
                    self.assertEqual(worker.wait(timeout=.8),0)
                    self.assertEqual(self.calls(),'')
                finally:
                    worker.terminate(); worker.wait(timeout=2)
    def test_legacy_video_thumbnail_and_restore(self):
        self.adapter('mpvpaper','echo player >> "$LOG"\n')
        self.adapter('ffmpeg','touch "${@: -1}"\n')
        self.img=self.p/'video.mp4'; self.img.write_bytes(b'fixture')
        self.run_worker()
        doc=json.loads(self.config.read_text())
        self.assertEqual(doc['background']['wallpaperPath'],str(self.img))
        self.assertTrue(pathlib.Path(doc['background']['thumbnailPath']).exists())
        self.assertIn(str(self.img),(self.p/'config/hypr/hyprland/scripts/__restore_video_wallpaper.sh').read_text())
    def test_accent_and_force_dark_terminal_preserved(self):
        self.doc['appearance']['palette']['accentColor']='#abcdef'
        self.doc['appearance']['wallpaperTheming']['terminalGenerationProps']['forceDarkMode']=True
        self.config.write_text(json.dumps(self.doc))
        self.run_worker('--theme-only','--mode','light')
        self.assertIn('matugen color hex #abcdef --mode light',self.calls())
        self.assertIn('--color #abcdef --mode dark',self.calls())
if __name__=='__main__': unittest.main()

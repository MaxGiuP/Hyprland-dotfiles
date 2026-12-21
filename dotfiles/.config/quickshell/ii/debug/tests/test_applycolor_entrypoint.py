import os, pathlib, shutil, subprocess, time, unittest
import test_wallpaper_worker_bounds as worker_fixture
ROOT = worker_fixture.ROOT

class ApplyEntryTests(worker_fixture.WorkerTests):
    def setUp(self):
        super().setUp()
        shutil.copy2(ROOT/'scripts/colors/applycolor.sh', self.script.parent/'applycolor.sh')
        config_root = self.p/'config/quickshell/ii'
        config_root.mkdir(parents=True)
        (config_root/'scripts').symlink_to(self.p/'scripts', target_is_directory=True)
        self.helper('terminal/sequences.txt', 'primary #\n')
        self.doc['appearance']['wallpaperTheming'].update(enableTerminal=True, enableGtkApps=False)
        self.config.write_text(__import__('json').dumps(self.doc))
        self.adapter('python3', '''case "$1" in
*generate_colors_material.py) echo generator "$@" >> "$LOG"; if [[ "$*" == *"--mode light"* ]]; then echo 'primary: #abcdef;'; else echo 'primary: #123456;'; fi ;;
*broadcast_terminal_colors.py) printf 'terminal ' >> "$LOG"; cat "$2" >> "$LOG" ;;
*) echo background >> "$LOG"; sleep "${APPLY_HELPER_SLEEP:-0}" ;;
esac
''')
    def test_two_theme_changes_apply_latest_while_old_helpers_run(self):
        self.run_worker('--theme-only', APPLY_HELPER_SLEEP='2')
        deadline=time.monotonic()+1
        while 'background' not in self.calls() and time.monotonic()<deadline: time.sleep(.01)
        elapsed=self.run_worker('--theme-only','--mode','light', APPLY_HELPER_SLEEP='2')
        self.assertIn('terminal abcdef', self.calls(), 'latest palette silently dropped by actual applycolor entrypoint')
        self.assertLess(elapsed,1, 'detached application helpers must not hold either lock')
    def test_direct_caller_waits_for_busy_application_lock(self):
        import fcntl
        state=self.p/'state/quickshell/user/generated'; state.mkdir(parents=True)
        (state/'material_colors.scss').write_text('primary: #abcdef;\n')
        lock=state.parent/'applycolor.lock'
        with lock.open('w') as owner:
            fcntl.flock(owner,fcntl.LOCK_EX)
            with (self.p/'direct-output').open('wb') as out:
                proc=subprocess.Popen([str(self.script.parent/'applycolor.sh')],env=self.env,stdout=out,stderr=out)
                time.sleep(.12)
                fcntl.flock(owner,fcntl.LOCK_UN)
                self.assertEqual(proc.wait(timeout=2),0)
        self.assertIn('terminal abcdef',self.calls())

    def test_busy_application_lock_timeout_is_reported(self):
        import fcntl
        state=self.p/'state/quickshell/user'; state.mkdir(parents=True)
        with (state/'applycolor.lock').open('w') as owner:
            fcntl.flock(owner,fcntl.LOCK_EX)
            start=time.monotonic()
            result=subprocess.run([str(self.script.parent/'applycolor.sh')],env=self.env,capture_output=True,text=True,timeout=4)
        self.assertEqual(result.returncode,75)
        self.assertIn('application lock timed out',result.stderr)
        self.assertLess(time.monotonic()-start,4)
        self.assertEqual(self.calls(),'')

if __name__=='__main__': unittest.main()

"""Exercise two-stage idle policy against fake IPC, lock state and service commands."""
import os
from pathlib import Path
import re
import subprocess
import tempfile
import unittest

SCRIPTS = Path(__file__).resolve().parents[1]
CONFIG = SCRIPTS.parents[1] / "hypridle.conf"


class IdleSchedule(unittest.TestCase):
    def setUp(self):
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.root = Path(scratch.name)
        self.config = self.root / "hypr/hypridle.conf"
        self.config.parent.mkdir()
        self.config.write_text(CONFIG.read_text())
        self.env = os.environ | dict(
            HOME=str(self.root), XDG_CONFIG_HOME=str(self.root),
            QS_BIN=str(self.root / "qs"), LOCK_STATUS_CMD=str(self.root / "is-locked"),
            PATH=str(self.root) + os.pathsep + os.environ['PATH'])
        self.fake('systemctl', 'echo "$*" >> "$HOME/restarts"')
        self.fake('is-locked', 'test "$LOCKED" = true')
        self.fake('qs', '''case "$*" in
            "-c demo ipc prop get lock idleInhibited")
                case "$COFFEE" in unavailable) echo true; exit 1 ;; *) echo "$COFFEE" ;; esac ;;
            "-c demo ipc prop get lock autoLockEnabled")
                case "$AUTOLOCK" in unavailable) echo false; exit 1 ;; *) echo "$AUTOLOCK" ;; esac ;;
            "-c demo ipc prop get lock lockSleepInhibited")
                case "$LOCK_SLEEP_INHIBIT" in unavailable) echo true; exit 1 ;; *) echo "$LOCK_SLEEP_INHIBIT" ;; esac ;;
            *) exit 1 ;;
        esac''')

    def fake(self, name, body):
        target = self.root / name
        target.write_text("#!/bin/sh\n" + body + "\n")
        target.chmod(0o755)

    def generate(self, lock, sleep_after_locked, auto_lock=1, sleep_when_locked=1, display_off=1, display_off_enabled=1):
        subprocess.run(
            [SCRIPTS / 'sync_idle_lock.sh', str(lock), str(sleep_after_locked),
             str(auto_lock), str(sleep_when_locked), str(display_off), str(display_off_enabled)],
            env=self.env, check=True, timeout=4)
        return self.config.read_text()

    def test_policy(self):
        for locked in ("false", "true"):
            for coffee in ("true", "false", "unavailable"):
                for autolock in ("true", "false", "unavailable"):
                    for lock_sleep in ("true", "false", "unavailable"):
                        with self.subTest(locked=locked, coffee=coffee, autolock=autolock, lock_sleep=lock_sleep):
                            env = self.env | dict(
                                COFFEE=coffee, AUTOLOCK=autolock,
                                LOCK_SLEEP_INHIBIT=lock_sleep, LOCKED=locked,
                            )
                            lock_rc = subprocess.run([SCRIPTS / "quickshell_idle_lock_allowed.sh", "demo"],
                                                     env=env, timeout=3).returncode
                            dpms_rc = subprocess.run([SCRIPTS / "quickshell_locked_dpms_allowed.sh", "demo"],
                                                     env=env, timeout=3).returncode
                            sleep_rc = subprocess.run([SCRIPTS / "quickshell_locked_idle_action_allowed.sh", "demo"],
                                                      env=env, timeout=3).returncode
                            expected_lock = (coffee != "true") and (autolock != "false" or coffee == "unavailable")
                            expected_dpms = (locked == "true")
                            expected_sleep = (locked == "true") and (lock_sleep != "true")
                            self.assertEqual(lock_rc, 0 if expected_lock else 1)
                            self.assertEqual(dpms_rc, 0 if expected_dpms else 1)
                            self.assertEqual(sleep_rc, 0 if expected_sleep else 1)

    def test_regeneration_two_stage_and_toggles(self):
        config = self.generate(12, 15)
        self.assertIn("before_sleep_cmd = $lock_cmd", config)
        listeners = re.findall(r"listener\s*\{([^}]*)\}", config)
        self.assertEqual(len(listeners), 3)
        self.assertIn("on-timeout = $lock_cmd", listeners[0])
        self.assertNotIn("ignore_inhibit", listeners[0])
        for listener, delay, script in zip(
            listeners,
            (720, 780, 1620),
            ("quickshell_idle_lock_allowed.sh", "quickshell_locked_dpms_allowed.sh",
             "quickshell_locked_idle_action_allowed.sh"),
        ):
            self.assertIn(f"timeout = {delay}", listener)
            self.assertIn(f"condition_cmd = ~/.config/hypr/hyprland/scripts/{script} ii", listener)
            self.assertRegex(listener, r"condition_retry = [1-9]")
        self.assertIn("dpms off", listeners[1])
        self.assertIn("on-timeout = $suspend_cmd", listeners[2])
        self.assertEqual(config, self.generate(12, 15))
        self.assertEqual((self.root / "restarts").read_text().splitlines(), ["--user try-restart hypridle.service"])

        # Disabling auto_lock and sleep_when_locked omits those listeners but preserves before_sleep_cmd
        minimal = self.generate(12, 15, auto_lock=0, sleep_when_locked=0, display_off=2, display_off_enabled=1)
        self.assertIn("before_sleep_cmd = $lock_cmd", minimal)
        min_listeners = re.findall(r"listener\s*\{([^}]*)\}", minimal)
        self.assertEqual(len(min_listeners), 1)
        self.assertIn("timeout = 840", min_listeners[0])
        self.assertIn("dpms off", min_listeners[0])


if __name__ == "__main__":
    unittest.main()

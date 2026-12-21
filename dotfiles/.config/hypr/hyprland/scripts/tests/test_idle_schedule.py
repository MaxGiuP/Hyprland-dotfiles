"""Exercise managed idle policy against fake IPC, lock state and service commands."""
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
        self.fake('qs', '''test "$*" = "-c demo ipc prop get lock idleInhibited" || exit 1
            case "$COFFEE" in
                unavailable) echo true; exit 1 ;;
                *) echo "$COFFEE" ;;
            esac''')

    def fake(self, name, body):
        target = self.root / name
        target.write_text("#!/bin/sh\n" + body + "\n")
        target.chmod(0o755)

    def generate(self, lock, suspend):
        subprocess.run([SCRIPTS/'sync_idle_lock.sh', str(lock), str(suspend)], env=self.env,
                       check=True, timeout=4)
        return self.config.read_text()

    def test_policy(self):
        for locked in ("false", "true"):
            for inhibit in ("true", "false", "unavailable", "bad-output"):
                for script, allowed in (
                    ("quickshell_idle_lock_allowed.sh", inhibit != "true"),
                    ("quickshell_locked_idle_action_allowed.sh", locked == "true" and inhibit != "true"),
                ):
                    with self.subTest(locked=locked, coffee=inhibit, command=script):
                        status = subprocess.run([SCRIPTS/script, "demo"],
                            env=self.env | dict(COFFEE=inhibit, LOCKED=locked),
                            timeout=3).returncode
                        self.assertEqual(status, 0 if allowed else 1)

    def test_regeneration_preserves_manual_lock_and_respects_coffee(self):
        config = self.generate(12, 19)
        self.assertIn("before_sleep_cmd = $lock_cmd", config)
        listeners = re.findall(r"listener\s*\{([^}]*)\}", config)
        self.assertEqual(len(listeners), 3)
        self.assertIn("on-timeout = $lock_cmd", listeners[0])
        self.assertNotIn("ignore_inhibit", listeners[0])
        for listener, delay, script in zip(listeners, (720, 780, 1140),
                ("quickshell_idle_lock_allowed.sh", "quickshell_locked_idle_action_allowed.sh",
                 "quickshell_locked_idle_action_allowed.sh")):
            self.assertIn(f"timeout = {delay}", listener)
            self.assertIn(f"condition_cmd = ~/.config/hypr/hyprland/scripts/{script} ii", listener)
            self.assertRegex(listener, r"condition_retry = [1-9]")
        self.assertIn("dpms off", listeners[1])
        self.assertIn("on-timeout = $suspend_cmd", listeners[2])
        self.assertEqual(config, self.generate(12, 19))
        self.assertEqual((self.root/"restarts").read_text().splitlines(), ["--user try-restart hypridle.service"])


if __name__ == "__main__":
    unittest.main()

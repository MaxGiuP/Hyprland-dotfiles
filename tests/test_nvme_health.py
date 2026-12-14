"""Exercise the oneshot without connecting to a real notification server."""
import json
import runpy
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

SCRIPT = Path(__file__).resolve().parents[1] / "dotfiles/.local/bin/ii-nvme-health"
monitor = runpy.run_path(str(SCRIPT))
controller = "org.freedesktop.UDisks2.NVMe.Controller"


def managed(warnings=()):
    return {"type": "a{oa{sa{sv}}}", "data": [{
        "/drives/example": {controller: {
            "SmartCriticalWarning": {"type": "as", "data": list(warnings)},
            "SmartUpdated": {"type": "t", "data": 123456},
        }},
        "/drives/sata": {"org.freedesktop.UDisks2.Drive": {}},
    }]}


def attributes(**overrides):
    stats = dict(avail_spare=100, spare_thresh=5, percent_used=22, media_errors=0)
    stats.update(overrides)
    return {"type": "a{sv}", "data": [{
        key: {"type": "t" if key == "media_errors" else "y", "data": value}
        for key, value in stats.items()
    }]}


class HealthTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.state = Path(tmp.name) / "status.json"

    def sample(self, warnings=(), check=False, **stats):
        with patch("subprocess.check_output", side_effect=[
            json.dumps(managed(warnings)), json.dumps(attributes(**stats)),
        ]) as queries, patch("subprocess.run") as notify:
            result = monitor["run"](self.state, check)
            self.assertEqual(queries.call_count, 2)
            if notify.called:
                self.assertNotIn("/drives/example", str(notify.call_args))
            return result, notify.call_count

    def test_healthy_and_check_do_not_notify(self):
        self.assertEqual(self.sample(check=True, percent_used=100), (1, 0))
        self.assertFalse(self.state.exists())
        self.assertEqual(self.sample(avail_spare=5, percent_used=99), (0, 0))

    def test_persist_and_suppress_duplicates(self):
        self.assertEqual(self.sample(media_errors=1), (0, 1))
        self.assertNotIn("example", self.state.read_text())
        self.assertEqual(self.sample(media_errors=1), (0, 0))
        self.assertEqual(self.sample(media_errors=2), (0, 1))
        self.assertEqual(self.sample(["temperature"], media_errors=2), (0, 1))
        self.assertEqual(self.sample(["temperature"], media_errors=2), (0, 0))
        self.assertEqual(self.sample(media_errors=2), (0, 0))
        self.assertEqual(self.sample(["temperature"], media_errors=2), (0, 1))

    def test_wear_and_spare(self):
        self.assertEqual(self.sample(avail_spare=4), (0, 1))
        self.assertEqual(self.sample(avail_spare=3), (0, 0))
        self.assertEqual(self.sample(avail_spare=3, percent_used=100), (0, 1))
        self.assertEqual(self.sample(avail_spare=3, percent_used=101), (0, 0))

    def test_failed_notification_retried(self):
        with patch("subprocess.check_output", side_effect=[
            json.dumps(managed()), json.dumps(attributes(media_errors=1)),
        ]), patch("subprocess.run", side_effect=subprocess.CalledProcessError(1, "notify-send")):
            with self.assertRaises(subprocess.CalledProcessError):
                monitor["run"](self.state, False)
        self.assertEqual(self.sample(media_errors=1), (0, 1))

    def test_mixed_devices(self):
        data = managed()
        data["data"][0]["/drives/extra"] = data["data"][0]["/drives/example"]
        with patch("subprocess.check_output", side_effect=[
            json.dumps(data), json.dumps(attributes(media_errors=1)), json.dumps(attributes(percent_used=100)),
        ]), patch("subprocess.run") as notify:
            self.assertEqual(monitor["run"](self.state, False), 0)
            notify.assert_called_once()
            self.assertNotIn("/drives", str(notify.call_args))


if __name__ == "__main__":
    unittest.main()

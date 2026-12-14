"""Check game-aware background work without touching the desktop or fetching updates."""
import argparse
import importlib.util
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import Mock, patch

ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location("wallpaper", ROOT / "scripts/colors/dynamic_wallpaper.py")
wallpaper = importlib.util.module_from_spec(spec)
spec.loader.exec_module(wallpaper)


class GameBackground(unittest.TestCase):
    def test_rotation_only_defers_for_positive_ipc_reply(self):
        for reply, expected in [
            ('{"deferBackgroundWork":true}', True),
            ('{"active":true,"deferBackgroundWork":false}', False),
            ('{"deferBackgroundWork":"false"}', False),
            ('{}', False), ('null', False), ('invalid', False)
        ]:
            with patch.object(wallpaper.subprocess, 'run', return_value=subprocess.CompletedProcess([], 0, stdout=reply)):
                self.assertEqual(wallpaper.game_defers_wallpaper(), expected)
        for failure in [FileNotFoundError(), subprocess.TimeoutExpired([], 2), subprocess.CalledProcessError(1, [])]:
            with patch.object(wallpaper.subprocess, 'run', side_effect=failure):
                self.assertFalse(wallpaper.game_defers_wallpaper())

    def test_game_preserves_wallpaper_and_resumes_overdue_rotation(self):
        class EndTest(Exception):
            pass

        events = []
        def wait(seconds, keep_running):
            events.append(("sleep", seconds))
            if len(events) > 2:
                raise EndTest

        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            args = argparse.Namespace(directory=root, interval=1200, prefer_time=True,
                                      latitude=0.0, longitude=0.0, schedule_mode="sun", auto_mode=True)
            # Expired slot. The first game check must defer without touching the
            # wallpaper or its timestamp, then re-evaluate the current period.
            old = dict(path="last", period="night", applied_at=0)
            with patch.multiple(wallpaper, STATE=root, PID_FILE=root / "pid", log=Mock(),
                    schedule_mode_value=Mock(return_value="sun"), period_for_args=Mock(return_value="day"),
                    current_wallpaper=Mock(return_value="last"), wallpaper_is_usable=Mock(return_value=True),
                    wallpaper_matches_period=Mock(return_value=False), read_rotation_state=Mock(return_value=old),
                    choose_wallpaper=Mock(return_value="next"), desired_mode=Mock(return_value="light"),
                    apply_and_record=lambda path, mode, period: events.append((path, mode, period)) or 0,
                    game_defers_wallpaper=Mock(side_effect=[True, False]),
                    next_transition_after_args=Mock(return_value=wallpaper.datetime.now()),
                    wait_for_deadline=wait), patch.object(wallpaper.signal, "signal"):
                with self.assertRaises(EndTest):
                    wallpaper.daemon(args)
            self.assertEqual(events[:2], [("sleep", 60), ("next", "light", "day")])
            self.assertEqual(len(events), 3)

    def test_deferred_refresh_and_device_probe(self):
        # Exercise actual QML handlers, replacing only their external processes.
        updates = (ROOT / "services/Updates.qml").read_text()
        start = updates.index("    property bool refreshPending:")
        handlers = updates[start:updates.index("    function queueOverlayCommand", start)]
        peripheral = (ROOT / "services/PeripheralSettings.qml").read_text()
        probe = peripheral[peripheral.index("    function parseGamePointer("):peripheral.index("    function checkGamePointer(")]
        test = '''
import QtQuick
import QtTest
TestCase {
    id: root
    name: "GameBackground"
    property bool settingsApp: false
    property bool available: true
    property bool deferred: true
    QtObject {
        id: checkUpdatesProc
        property bool running: false
    }
''' + handlers + probe + '''
    function test_updates() {
        root.requestAutomaticRefresh()
        root.requestAutomaticRefresh()
        verify(root.refreshPending)
        verify(!checkUpdatesProc.running)
        root.deferred = false
        tryCompare(checkUpdatesProc, "running", true)
        verify(!root.refreshPending)
        checkUpdatesProc.running = false
        root.deferred = true
        root.refresh()
        verify(checkUpdatesProc.running)
        verify(!root.refreshPending)
    }
    function test_pointer() {
        compare(parseGamePointer('[{"name":"relative-pointer-speed","version":"1.4"}]'), "ready")
        compare(parseGamePointer('[{"name":"other"}]'), "missing")
        compare(parseGamePointer("[]"), "missing")
        compare(parseGamePointer("not available"), "unknown")
        compare(parseGamePointer("{}"), "unknown")
    }
}
'''
        with tempfile.TemporaryDirectory() as tmp:
            qml = Path(tmp) / 'tst_game.qml'
            qml.write_text(test)
            run = subprocess.run(['/usr/lib/qt6/bin/qmltestrunner', '-input', str(qml)],
                env=dict(os.environ, QT_QPA_PLATFORM='offscreen', QT_QUICK_BACKEND='software',
                         XDG_CONFIG_HOME=tmp, XDG_CACHE_HOME=tmp),
                capture_output=True, text=True, timeout=10)
            self.assertEqual(run.returncode, 0, run.stdout + run.stderr)


if __name__ == "__main__":
    unittest.main()

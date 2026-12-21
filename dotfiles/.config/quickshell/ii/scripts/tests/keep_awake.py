"""Exercise the real Idle singleton in two private QS processes on headless Sway."""
from pathlib import Path
import os
import shutil
import subprocess
import tempfile
import time
import unittest

ROOT = Path(__file__).resolve().parents[2]

HARNESS = '''import QtQuick
import Quickshell
import Quickshell.Io
import qs.services
import qs.modules.common
ShellRoot {
    IpcHandler {
        target: "lock"
        readonly property bool idleInhibited: Idle.inhibit
        readonly property bool saved: Persistent.states.idle.inhibit
        function setIdleInhibited(inhibited: bool): void { Idle.toggleInhibit(inhibited) }
        function twice(): void { Idle.toggleInhibit(); Idle.toggleInhibit() }
    }
}
'''

PERSISTENT = '''pragma Singleton
import QtQuick
import Quickshell
Singleton {
    property bool ready: true
    property bool isNewHyprlandInstance: Quickshell.env("NEW_SESSION") === "1"
    property QtObject states: QtObject {
        property QtObject idle: QtObject {
            property bool inhibit: Quickshell.env("INITIAL") === "1"
        }
    }
}
'''


@unittest.skipUnless(shutil.which('sway') and shutil.which('qs'), 'Quickshell and Sway required')
class KeepAwake(unittest.TestCase):
    def setUp(self):
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.root = Path(scratch.name)
        self.env = dict(PATH=os.environ['PATH'], HOME=scratch.name,
                        XDG_RUNTIME_DIR=scratch.name, WLR_BACKENDS="headless",
                        WLR_RENDERER="pixman", QT_QPA_PLATFORM="wayland",
                        QT_QUICK_BACKEND="software", QT_SCALE_FACTOR="1",
                        DBUS_SESSION_BUS_ADDRESS="unix:path=/does-not-exist")
        (self.root/"sway.conf").write_text("xwayland disable\n")
        self.launch(["sway", "-c", str(self.root / "sway.conf")], "sway")
        self.wait_until(lambda: any(p.is_socket() for p in self.root.glob("wayland-*")))
        self.env["WAYLAND_DISPLAY"] = next(p.name for p in self.root.glob("wayland-*") if p.is_socket())
        for f, content in (
            ("shell.qml", HARNESS),
            ("settings.qml", "//@ pragma Env II_STANDALONE_APP=1\n" + HARNESS),
            ("services/Idle.qml", (ROOT/"services/Idle.qml").read_text()),
            ("modules/common/Persistent.qml", PERSISTENT),
        ):
            dest = self.root / f
            dest.parent.mkdir(exist_ok=True, parents=True)
            dest.write_text(content)

    def launch(self, args, name, **environment):
        with (self.root / (name+".log")).open("a") as log:
            p = subprocess.Popen(args, env=self.env | environment, stdout=log, stderr=log)
        self.addCleanup(self.stop, p)
        return p

    def stop(self, p):
        if p.poll() is None:
            p.terminate()
            p.wait(timeout=4)

    def ipc(self, file, *args):
        return subprocess.run(["qs", "ipc", "-p", str(self.root / file), *args],
                              env=self.env, text=True, capture_output=True, timeout=3)

    def wait_until(self, test):
        end = time.monotonic() + 4
        while time.monotonic() < end:
            if test():
                return
            time.sleep(.06)
        self.fail("\n".join(p.read_text()[-950:] for p in self.root.glob("*.log")))

    def start(self, file, **environment):
        process = self.launch(["qs", "-p", str(self.root / file), "--no-color"], file, **environment)
        self.wait_until(lambda: self.ipc(file, "prop", "get", "lock", "idleInhibited").returncode == 0)
        return process

    def state(self, file, active, key="idleInhibited"):
        self.wait_until(lambda: self.ipc(file, "prop", "get", "lock", key).stdout.strip() == str(active).lower())

    def set(self, file, enabled):
        result = self.ipc(file, "call", "lock", "setIdleInhibited", str(enabled).lower())
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_settings_and_shell_stay_in_sync(self):
        shell, app = "shell.qml", "settings.qml"
        self.start(shell)
        self.state(shell, False)
        self.set(shell, True)
        self.state(shell, True, "saved")
        settings = self.start(app)
        self.state(app, True)
        self.state(app, False, "saved")
        self.set(app, False)
        self.state(shell, False)
        self.set(shell, True)
        self.state(app, True)
        self.set(shell, False)
        self.state(app, False)
        self.ipc(app, "call", "lock", "twice").check_returncode()
        time.sleep(.4)
        self.state(app, False)
        self.state(shell, False)
        self.set(app, True)
        self.state(shell, True)
        self.state(app, False, "saved")
        self.stop(settings)
        self.state(shell, True, "saved")
        self.set(shell, False)
        self.state(shell, False, "saved")

    def test_only_shell_owns_the_wayland_inhibitor(self):
        shell, app = "shell.qml", "settings.qml"
        self.start(shell, WAYLAND_DEBUG="client")
        self.start(app, WAYLAND_DEBUG="client")
        self.set(app, True)
        self.state(shell, True)
        trace = self.root / "shell.qml.log"
        self.wait_until(lambda: ".create_inhibitor(" in trace.read_text())
        self.set(shell, False)
        self.state(app, False)
        self.wait_until(lambda: any("zwp_idle_inhibitor_v1" in line and ".destroy(" in line
                                    for line in trace.read_text().splitlines()))
        self.assertEqual(trace.read_text().count(".create_inhibitor("), 1)
        self.assertNotIn(".create_inhibitor(", (self.root/"settings.qml.log").read_text())

    def test_reload_and_new_session(self):
        shell = "shell.qml"
        owner = self.start(shell, INITIAL="1")
        self.state(shell, True)
        self.stop(owner)
        self.start(shell, INITIAL="1", NEW_SESSION="1")
        self.state(shell, False, "saved")
        self.state(shell, False)


if __name__ == "__main__":
    unittest.main()

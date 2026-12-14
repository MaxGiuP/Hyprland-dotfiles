"""Exercise the real prompt on a private two-output Sway session with a fake Polkit agent."""
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]


class PolkitDialogTest(unittest.TestCase):
    @unittest.skipUnless(shutil.which("sway") and shutil.which("qs") and shutil.which("wtype"), "requires Sway, Quickshell and wtype")
    def test_activation_and_retry(self):
        with tempfile.TemporaryDirectory(prefix="polkit-ui-") as folder:
            root = Path(folder)
            shutil.copytree(ROOT / "modules/common", root / "modules/common")
            shutil.copytree(ROOT / "modules/ii/polkit", root / "modules/ii/polkit")
            (root / "services").mkdir()
            (root / "modules/waffle/looks").mkdir(parents=True)

            def write(path, text):
                (root / path).write_text(text)

            def singleton(path, body):
                write(path, "pragma Singleton\nimport QtQuick\nimport Quickshell\nSingleton {\n" + body + "\n}")

            singleton("GlobalStates.qml", "property bool screenLocked: false")
            singleton("services/Translation.qml", "function tr(s) { return s }")
            singleton("services/HyprlandData.qml", """
                property int protectedOutputs: 2
                function monitorShouldSuppressShell(name) {
                    return Quickshell.screens.slice(0, protectedOutputs).some(s => s.name === name)
                }
                function monitorShowsTvModeWorkspace(name) { return false }
            """)
            singleton("modules/common/Directories.qml", """
                property string shellConfigPath: Quickshell.env("HOME") + "/prefs.json"
                property string pictures: ""
                property string videos: ""
            """)
            write("prefs.json", "{}")
            write("services/PolkitAgent.qml", MOCK)
            service = (ROOT / "services/PolkitService.qml").read_text()
            service = service.replace("import Quickshell.Services.Polkit", "")
            service, count = re.subn(r'command: \["bash".*?\n        \]', 'command: ["echo", "incorrect"]', service, flags=re.S)
            self.assertEqual(count, 1)
            self.assertNotIn("Quickshell.Services.Polkit", service)
            write("services/PolkitService.qml", service)
            # Quickshell Scope does not expose its Loader objects to a test driver.
            widget = root / "modules/common/widgets/FullscreenPolkitWindow.qml"
            widget.write_text(widget.read_text().replace("id: root", "id: root\n    readonly property var testPanel: cueLoader.item ?? dialogLoader.item", 1))
            write("shell.qml", DRIVER)
            write("sway.conf", "default_border none\n")
            env = dict(PATH="/usr/bin", HOME=folder, XDG_RUNTIME_DIR=folder, XDG_SESSION_TYPE="wayland",
                       WLR_BACKENDS="headless", WLR_RENDERER="pixman", WLR_HEADLESS_OUTPUTS="2",
                       QT_QUICK_BACKEND="software", QT_QPA_PLATFORM="wayland", II_STANDALONE_APP="1")
            result = subprocess.run(["dbus-run-session", "--", "bash", "-ec", '''
                sway -c "$PWD/sway.conf" >sway.log 2>&1 & compositor=$!
                trap 'kill "$compositor" "${keyboard:-}" 2>/dev/null || true' EXIT
                for i in {1..50}; do [ -S wayland-1 ] && break; sleep .05; done
                [ -S wayland-1 ] || { cat sway.log; exit 1; }
                WAYLAND_DISPLAY=wayland-1 wtype -s 6500 & keyboard=$!
                WAYLAND_DISPLAY=wayland-1 timeout 7s qs -p "$PWD" --no-color
            '''], cwd=root, env=env, capture_output=True, text=True, timeout=13)
            output = result.stdout + result.stderr
            self.assertEqual(result.returncode, 0, output)
            self.assertIn("POLKIT_TEST_PASS", output, output)
            for error in ("TypeError", "ReferenceError", "Binding loop", "Error:", "ERROR qml:"):
                self.assertNotIn(error, output, output)


MOCK = """
import QtQuick
QtObject {
    property bool isActive: false
    signal authenticationRequestStarted()
    property QtObject flow: QtObject {
        property string inputPrompt: "Password:"
        property string message: "Synthetic request."
        property string actionId: "org.example.synthetic"
        property bool responseVisible: false
        property bool isResponseRequired: true
        property bool isCompleted: false
        property bool isCancelled: false
        property int submits: 0
        property int cancels: 0
        signal authenticationFailed()
        function submit(value) { submits++; isResponseRequired = false }
        function cancelAuthenticationRequest() { cancels++; isCancelled = true }
    }
}
"""

DRIVER = """
import QtQuick
import Quickshell
import Quickshell.Wayland
import qs
import qs.services
import qs.modules.ii.polkit
ShellRoot {
    id: test
    Polkit { id: prompt }
    property int step: 0
    function check(ok, reason) { if (!ok) throw Error(reason) }
    function find(o, name) {
        if (!o || o.objectName === name) return o
        for (let child of o.children ?? []) { const hit = find(child, name); if (hit) return hit }
        return null
    }
    Timer {
        interval: 160; repeat: true; running: true
        onTriggered: {
            const flow = PolkitService.flow
            const panel = prompt.testPanel
            const input = test.find(panel?.contentItem, "polkitInput")
            try {
                switch (test.step++) {
                case 0:
                    test.check(Quickshell.screens.length === 2, "two screens required")
                    PolkitService.agent.isActive = true
                    PolkitService.agent.authenticationRequestStarted()
                    break
                case 1:
                    test.check(panel?.WlrLayershell.keyboardFocus === WlrKeyboardFocus.None && !panel.mask.item, "fullscreen must be passive")
                    HyprlandData.protectedOutputs = 1
                    break
                case 2:
                    test.check(panel.screen === Quickshell.screens[1] && panel.mask.item, "route to free screen")
                    test.check(panel.WlrLayershell.keyboardFocus === WlrKeyboardFocus.None, "cue must not take keys")
                    test.find(panel.contentItem, "polkitOpen").click()
                    break
                case 3:
                    test.check(panel.WlrLayershell.keyboardFocus === WlrKeyboardFocus.Exclusive && input.activeFocus, "click to type")
                    test.check(input.echoMode === TextInput.Password, "masked entry")
                    input.text = "test"
                    Quickshell.execDetached(["wtype", "-k", "Return"])
                    break
                case 4:
                    input.accepted()
                    test.check(flow.submits === 1 && !input.text, "single submission and immediate clear")
                    flow.authenticationFailed()
                    flow.isResponseRequired = true
                    break
                case 5:
                    test.check(input.activeFocus && input.enabled && !input.text, "retry focus")
                    test.check(PolkitService.failureMessage === "Incorrect password", "retry feedback")
                    input.text = "test"
                    GlobalStates.screenLocked = true
                    break
                case 6:
                    test.check(!panel, "lock clears the prompt")
                    GlobalStates.screenLocked = false
                    break
                case 7:
                    test.check(!input && panel.mask.item, "unlock needs fresh activation")
                    HyprlandData.protectedOutputs = 2
                    Quickshell.execDetached(["qs", "-p", Quickshell.env("HOME"), "ipc", "call", "polkit", "activate"])
                    break
                case 8:
                    test.check(input.activeFocus && !input.text, "shortcut opens empty entry")
                    Quickshell.execDetached(["wtype", "-k", "Escape"])
                    break
                case 9:
                    test.check(!panel && flow.cancels === 1 && !prompt.activate(), "Escape cancels only once")
                    flow.isCancelled = false
                    PolkitService.agent.authenticationRequestStarted()
                    break
                case 10:
                    test.check(!input && !panel.mask.item, "new request requires activation")
                    prompt.activate()
                    break
                case 11:
                    test.find(panel.contentItem, "polkitCancel").click()
                    test.check(flow.cancels === 2, "button cancel")
                    break
                case 12:
                    test.check(!panel && !prompt.activate(), "cancelled prompts stay closed")
                    console.log("POLKIT_TEST_PASS")
                    Qt.quit()
                }
            } catch (error) { console.error(error); Qt.quit() }
        }
    }
}
"""

if __name__ == "__main__":
    unittest.main()

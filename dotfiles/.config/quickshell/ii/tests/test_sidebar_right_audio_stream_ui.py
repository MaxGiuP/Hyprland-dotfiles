"""Offscreen QML runtime test for embedded AudioStreamLine in output and input toggles."""

from pathlib import Path
import os
import shutil
import subprocess
import tempfile
import unittest

STAGE = Path(__file__).resolve().parents[1]


class SidebarRightAudioStreamTest(unittest.TestCase):
    def test_audio_stream_line_output_and_input_modes(self):
        widget_path = STAGE / "modules/ii/sidebarRight/AudioStreamLine.qml"
        output_toggle_path = STAGE / "modules/ii/sidebarRight/quickToggles/androidStyle/AndroidAudioToggle.qml"
        input_toggle_path = STAGE / "modules/ii/sidebarRight/quickToggles/androidStyle/AndroidMicToggle.qml"
        button_path = STAGE / "modules/ii/sidebarRight/quickToggles/androidStyle/AndroidQuickToggleButton.qml"
        input_cfg_path = STAGE / "scripts/cava/raw_input_config.txt"

        self.assertTrue(widget_path.exists(), "AudioStreamLine.qml missing")
        self.assertTrue(input_cfg_path.exists(), "raw_input_config.txt missing")
        self.assertIn("source = auto_input", input_cfg_path.read_text())
        self.assertIn("AudioStreamLine", output_toggle_path.read_text())
        self.assertIn("AudioStreamLine", input_toggle_path.read_text())
        self.assertIn("isInput: true", input_toggle_path.read_text())
        self.assertIn("extraContent", button_path.read_text())

        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "services").mkdir()
            (root / "modules/common").mkdir(parents=True)
            (root / "modules/ii/sidebarRight").mkdir(parents=True)
            (root / "bin").mkdir()

            shutil.copy(widget_path, root / "modules/ii/sidebarRight/AudioStreamLine.qml")
            shutil.copytree(STAGE / "modules/common/functions", root / "modules/common/functions")

            fake_cava = root / "bin/fake_cava.py"
            fake_cava.write_text(
                "#!/usr/bin/env python3\n"
                "import time\n"
                "frame = ';'.join(str(i * 40) for i in range(1, 21)) + ';'\n"
                "for _ in range(15):\n"
                "    print(frame, flush=True)\n"
                "    time.sleep(0.05)\n"
            )
            fake_cava.chmod(0o755)

            (root / "qmldir").write_text("module qs\nsingleton GlobalStates 1.0 GlobalStates.qml\n")
            (root / "GlobalStates.qml").write_text(
                "pragma Singleton\nimport QtQuick\nQtObject { property bool sidebarRightOpen: true }\n"
            )

            (root / "services/qmldir").write_text(
                "module qs.services\n"
                "singleton Audio 1.0 Audio.qml\n"
            )
            (root / "services/Audio.qml").write_text(
                "pragma Singleton\nimport QtQuick\nQtObject {\n"
                "    property bool muted: false\n"
                "    property bool micMuted: false\n"
                "    property real value: 0.65\n"
                "    property real micValue: 0.80\n"
                "}\n"
            )

            (root / "modules/common/qmldir").write_text(
                "module qs.modules.common\n"
                "singleton Appearance 1.0 Appearance.qml\n"
                "singleton Directories 1.0 Directories.qml\n"
            )
            (root / "modules/common/Directories.qml").write_text(
                "pragma Singleton\nimport QtQuick\nQtObject { property string scriptPath: '/tmp' }\n"
            )
            (root / "modules/common/Appearance.qml").write_text(
                "pragma Singleton\nimport QtQuick\nQtObject {\n"
                "    property var colors: ({ colOnLayer2: '#e6e1e1', colPrimary: '#d0bcff' })\n"
                "}\n"
            )

            (root / "shell.qml").write_text(
                f"""import QtQuick
import Quickshell
import qs
import qs.services
import "modules/ii/sidebarRight"

ShellRoot {{
    property int phase: 0

    Window {{
        visible: true
        width: 180
        height: 80

        AudioStreamLine {{
            id: outputLine
            anchors.left: parent.left
            anchors.right: parent.right
            y: 10
            height: 9
            isInput: false
            cavaCommand: ["{fake_cava}"]
        }}

        AudioStreamLine {{
            id: inputLine
            anchors.left: parent.left
            anchors.right: parent.right
            y: 40
            height: 9
            isInput: true
            cavaCommand: ["{fake_cava}"]
        }}
    }}

    Timer {{
        interval: 80
        running: true
        repeat: true
        onTriggered: {{
            if (phase === 0) {{
                if (outputLine.visualizerPoints.length < 10 || inputLine.visualizerPoints.length < 10)
                    return;
                if (!outputLine.hasSignal || !inputLine.hasSignal)
                    throw Error("expected live signals on both output and input");
                Audio.muted = true;
                phase = 1;
            }} else if (phase === 1) {{
                if (outputLine.streamActive || outputLine.hasSignal || outputLine.visualizerPoints.length !== 0)
                    throw Error("outputLine should stop on Audio.muted");
                if (!inputLine.streamActive || !inputLine.hasSignal)
                    throw Error("inputLine should stay active when only output is muted");
                Audio.micMuted = true;
                phase = 2;
            }} else if (phase === 2) {{
                if (inputLine.streamActive || inputLine.hasSignal || inputLine.visualizerPoints.length !== 0)
                    throw Error("inputLine should stop on Audio.micMuted");
                console.log("AUDIO_STREAM_LINE_PASS");
                Qt.quit();
                running = false;
            }}
        }}
    }}
}}
"""
            )

            env = {
                **os.environ,
                "QT_QPA_PLATFORM": "offscreen",
                "QML2_IMPORT_PATH": str(root),
            }
            try:
                res = subprocess.run(
                    ["quickshell", "-p", str(root), "--no-color"],
                    capture_output=True,
                    text=True,
                    env=env,
                    timeout=10,
                )
                output = res.stdout + res.stderr
            except subprocess.TimeoutExpired as exc:
                output = (exc.stdout or b"").decode() + (exc.stderr or b"").decode()

            self.assertIn("AUDIO_STREAM_LINE_PASS", output, output)
            self.assertNotIn("TypeError", output, output)
            self.assertNotIn("Binding loop", output, output)


if __name__ == "__main__":
    unittest.main()

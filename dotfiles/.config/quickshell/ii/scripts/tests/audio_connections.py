"""Exercise the shell's volume handlers with replaceable fake PipeWire nodes."""
from pathlib import Path
import tempfile, subprocess, os

def check():
    source=(Path(__file__).resolve().parents[2]/'services/Audio.qml').read_text()
    section=source[source.index('    Connections {',source.index('function onReadyChanged()')):source.index('    function playSystemSound(')]
    # Reading an unqualified outer node during reload raises ReferenceError.
    # Bind to the owning node explicitly and read the signal's connected target.
    for name in ('sink','source'):
        assert 'target: root.' + name + '?.audio' in section
    checks='''pragma ComponentBehavior: Bound
import QtQuick
import QtTest
Item {
    id: root
    property real value: 0
    property real micValue: 0
    property bool muted: false
    property bool micMuted: false
    property var sink: out1
    property var source: input
    property real hardMaxValue: 4
    property var preferences: ({options:{audio:{protection:{enable:true,maxAllowedIncrease:20,maxAllowed:95}}}})
    signal sinkProtectionTriggered(string reason)
    component Node: QtObject {
        property QtObject audio: QtObject {
            property real volume: 0.25
            property bool muted: false
        }
    }
    Node { id: out1 }
    Node { id: out2 }
    Node { id: input }
''' + section.replace('Config.options','root.preferences.options').replace('Translation.tr(', 'String(') + '''
    TestCase {
        name: "AudioBindings"
        function test_deviceChanges() {
            out1.audio.volume = 0.3
            out1.audio.muted = true
            input.audio.volume = 0.6
            input.audio.muted = true
            compare(root.value, 0.3)
            compare(root.micValue, 0.6)
            verify(root.muted && root.micMuted)
            out1.audio.volume = 0.8
            compare(out1.audio.volume, 0.3)
            root.sink = null
            root.source = null
            out1.audio.volume = 0.2
            input.audio.volume = 0.1
            compare(root.value, 0.3)
            compare(root.micValue, 0.6)
            root.sink = out2
            out2.audio.volume = 0.4
            compare(root.value, 0.4)
            out1.audio.volume = 0.5
            compare(root.value, 0.4)
        }
    }
}
'''
    with tempfile.TemporaryDirectory() as tmp:
        (Path(tmp)/'tst_audio.qml').write_text(checks)
        proc=subprocess.run(['/usr/lib/qt6/bin/qmltestrunner','-input',tmp],env=os.environ|{'QT_QPA_PLATFORM':'offscreen'},
                            text=True,capture_output=True,timeout=15)
        logs=proc.stdout+proc.stderr
        print(logs)
        assert proc.returncode == 0 and 'QWARN' not in logs

if __name__=='__main__':
    check()

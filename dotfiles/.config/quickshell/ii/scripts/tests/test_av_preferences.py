"""No hardware changes: policy and monitor restoration with fake device snapshots."""
from pathlib import Path
import importlib.util
import json
from unittest import TestCase
from unittest.mock import patch
import tempfile

def load(name, path):
    spec = importlib.util.spec_from_file_location(name, Path(__file__).parents[1] / path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module

audio = load("audio", "desktop_expansion/audio_control.py")
layout = load("layout", "hyprland/monitor-layout.py")

class Preferences(TestCase):
    def test_probe_exposes_only_required_stream_properties(self):
        stream = dict(index=123, sink=2, properties={
            'object.serial': '912', 'object.id': '38', 'application.id': 'player',
            'media.name': 'private title', 'application.process.user': 'private user'
        })
        managed = dict(stream, properties={'node.virtual': 'true'})
        with patch.object(audio, 'run', side_effect=['[]', json.dumps([stream, managed])]):
            result = audio.probe()
        self.assertEqual(len(result['streams']), 1)
        self.assertNotIn('private', json.dumps(result))

    def test_route_requires_current_serial_and_an_editable_stream(self):
        stream = dict(index=123, sink=2, properties={'object.serial': '912'})
        state = dict(streams=[stream], sinks=[dict(name='usb',index=7)])
        request = dict(action='route', index=123, serial='912', sink='usb', dryRun=True)
        self.assertEqual(audio.dispatch(request, state)['commands'], [['pactl','move-sink-input','123','usb']])
        for values in [dict(index=124), dict(serial='reused'), dict(sink='missing')]:
            with self.assertRaises(ValueError):
                audio.dispatch(dict(request, **values), state)
        stream['properties']['node.dont-reconnect'] = True
        with self.assertRaises(ValueError):
            audio.dispatch(request, state)

    def test_preview_reverts_unconfirmed_changes_and_commits_only_on_keep(self):
        before = dict(output='DP-1', mode='1920x1080@60.00', position='0x0', scale=1, transform=0)
        after = dict(before, mode='1920x1080@120.00')
        original = {'DP-1':before}
        changed = {'DP-1':after}
        identities = {'DP-1': (0,'Vendor','Screen','serial')}
        with (tempfile.TemporaryDirectory() as d,
              patch.object(layout, 'read_live_layout', side_effect=[(original,identities), (changed,identities), (original,identities)]),
              patch.object(layout, 'read_preview_choice', side_effect=['revert', 'keep']),
              patch.object(layout, 'apply_rules') as apply,
              patch.object(layout, 'verify_live_layout'),
              patch('builtins.print')):
            path = Path(d) / 'monitor_layout.lua'
            layout.preview_and_confirm(path, [after])
            self.assertFalse(path.exists())
            self.assertEqual(apply.call_args.args[0], original)
            layout.preview_and_confirm(path, [after])
            self.assertEqual(layout.read_layout(path), changed)

    def test_restore_only_new_and_available(self):
        match = {'application.id': 'player'}
        streams = [dict(index=i, sink=1, percent=65, properties={**match, 'object.serial': str(i)}) for i in range(4)]
        streams[1]['properties']['node.virtual'] = 'true'
        streams[2]['properties']['node.dont-reconnect'] = True
        streams[3]['properties']['application.id'] = 'other'
        state = dict(streams=streams, sinks=[{'name':'usb','index':2}])
        rules = [dict(match=match, sink='usb', volume=40)]
        commands, seen = audio.restore_plan(state, rules, [])
        self.assertEqual(commands, [['pactl','move-sink-input','0','usb'], ['pactl','set-sink-input-volume','0','40%']])
        self.assertEqual(audio.restore_plan(state, rules, seen)[0], [])
        self.assertEqual(audio.restore_plan(state, rules, seen, True)[0], commands[:1])
        self.assertEqual(audio.restore_plan(dict(state, sinks=[]), rules, [])[0], [])
        streams[0]['properties']['object.serial'] = '123'
        self.assertEqual(audio.restore_plan(state, rules, seen)[0], commands)

    def test_profile_verification_and_rollback(self):
        before = dict(output='DP-1', mode='1920x1080@60.00', position='0x0', scale=1, transform=0)
        new = dict(before, mode='1920x1080@120.00')
        original = {'DP-1':before}
        identities = {'DP-1': (0,'Vendor','Screen','serial')}
        profile = dict(displays=[['DP-1','Vendor','Screen','serial']], rules=[new])
        with tempfile.TemporaryDirectory() as d, patch.object(layout, 'read_live_layout', return_value=(original,identities)), patch.object(layout, 'apply_rules') as apply, patch.object(layout, 'verify_live_layout') as verify:
            path = Path(d) / 'monitor_layout.lua'
            layout.restore_profile(path, profile)
            self.assertEqual(apply.call_args.args[0], {'DP-1':new})
            self.assertFalse(path.exists())
            apply.reset_mock()
            verify.side_effect = RuntimeError('mode rejected')
            with self.assertRaises(RuntimeError):
                layout.restore_profile(path, profile)
            self.assertEqual(apply.call_args.args[0], original)
            apply.reset_mock()
            with self.assertRaises(RuntimeError):
                layout.restore_profile(path, dict(profile, displays=[['DP-1','Vendor','Screen','replacement']]))
            apply.assert_not_called()

class BluetoothRetry(TestCase):
    def test_reconnect_bounded_and_manual_cancel(self):
        import subprocess, os
        source = (Path(__file__).parents[2] / 'services/BluetoothStatus.qml').read_text()
        policy = source[source.index('    readonly property var autoDevices'):source.index('    function sortFunction')]
        policy = (policy.replace('Config.options.desktopExpansion', 'root.saved')
                    .replace('Quickshell.env("II_SETTINGS_APP") === "1"', 'false')
                    .replace('required property BluetoothDevice modelData', 'required property var modelData')
                    .replace('model: ScriptModel {\n            values:', 'model:')
                    .replace('        }\n        delegate:', '        delegate:')
                    .replace('interval: 2500', 'interval: 40').replace('[4000, 10000, 25000]', '[35, 60, 95]'))
        qml = '''import QtQuick
import QtTest
import "."
Item {
    id: root
    property var activeAdapter: QtObject { property string adapterId: "hci0" }
    property var saved: ({})
    property var devices: [headset]
    QtObject {
        id: headset
        property var adapter: root.activeAdapter
        property string address: "mock"
        property int count: 0
        property bool paired: true
        property bool blocked: false
        property int state: BluetoothDeviceState.Disconnected
        function connect() { ++count }
        function disconnect() { state = BluetoothDeviceState.Disconnected }
    }
''' + policy + '''
    TestCase {
        name: "Recovery"
        when: windowShown
        function establish() {
            headset.state = BluetoothDeviceState.Connected
            wait(100)
        }
        function test_lossAndCancel() {
            root.setAuto(headset, true)
            wait(100)
            compare(headset.count, 0)
            establish()
            root.manualDisconnect(headset)
            wait(150)
            compare(headset.count, 0)
            establish()
            headset.state = BluetoothDeviceState.Disconnected
            tryCompare(headset, "count", 3)
            wait(200)
            compare(headset.count, 3)
            establish()
            headset.state = BluetoothDeviceState.Disconnected
            root.setAuto(headset, false)
            wait(100)
            compare(headset.count, 3)
        }
    }
}
'''
        with tempfile.TemporaryDirectory() as d:
            p = Path(d)
            (p/'tst_retry.qml').write_text(qml)
            (p/'qmldir').write_text('singleton BluetoothDeviceState 1.0 BluetoothDeviceState.qml\n')
            (p/'BluetoothDeviceState.qml').write_text('pragma Singleton\nimport QtQuick\nQtObject { enum State { Disconnected, Connected, Disconnecting, Connecting } }')
            r = subprocess.run(['/usr/lib/qt6/bin/qmltestrunner','-input',d], env=dict(os.environ, QT_QPA_PLATFORM='offscreen', QT_QUICK_BACKEND='software'), text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=12)
            self.assertEqual(r.returncode, 0, r.stdout)
            self.assertNotIn("QWARN", r.stdout)


class AudioRouting(TestCase):
    def test_real_queue_and_rule_storage_with_mock_audio(self):
        import os
        import shutil
        import subprocess
        source = Path(__file__).parents[2]
        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            for folder in ('services', 'modules/common', 'scripts/desktop_expansion', 'bin', 'runtime'):
                (root / folder).mkdir(mode=0o700, parents=True)
            for component in ('AudioRouting.qml', 'AudioScenes.qml'):
                shutil.copy(source / 'services' / component, root / 'services')
            shutil.copy(source / 'scripts/desktop_expansion/audio_control.py', root / 'scripts/desktop_expansion')
            (root / 'services/qmldir').write_text(
                'module qs.services\nsingleton AudioScenes 1.0 AudioScenes.qml\nsingleton AudioRouting 1.0 AudioRouting.qml\n')
            (root / 'modules/common/qmldir').write_text('module qs.modules.common\nsingleton Config 1.0 Config.qml\n')
            (root / 'modules/common/Config.qml').write_text('''pragma Singleton
import QtQuick
QtObject { property QtObject options: QtObject { property var desktopExpansion: ({audio:{keep:true}}) } }''')
            fake = root / 'bin/pactl'
            fake.write_text('''#!/usr/bin/env python3
from pathlib import Path
import json, sys
args = sys.argv[1:]
state = Path(__file__).with_name('changed')
if args == ['-f','json','list','sinks']:
    print(json.dumps([dict(index=2,name='usb')]))
elif args == ['-f','json','list','sink-inputs']:
    props = {'application.id':'player', 'object.serial':'456', 'object.id':'90'}
    print(json.dumps([dict(index=123,sink=2 if state.exists() else 1,properties=props)]))
elif args == ['move-sink-input','123','usb']:
    state.touch()
else:
    raise SystemExit(1)
''')
            fake.chmod(0o700)
            (root / 'shell.qml').write_text('''import QtQuick
import Quickshell
import qs.services
import qs.modules.common
ShellRoot {
    property int step: 0
    Component.onCompleted: AudioRouting.refresh()
    Timer {
        interval: 50
        running: true
        repeat: true
        onTriggered: {
            if (AudioRouting.busy || AudioRouting.queue.length) return;
            const stream = AudioRouting.streamFor({id:90, properties:{"object.serial":"456"}});
            if (!stream || AudioRouting.lastError) { console.warn(AudioRouting.lastError); Qt.quit(); return; }
            const match = AudioRouting.stableMatch(stream);
            if (step++ === 0) {
                AudioRouting.route(stream, "usb");
                AudioRouting.refresh();
                return;
            }
            AudioScenes.setRule(match, "usb", 65, "Player");
            const rule = AudioScenes.appRules[0];
            AudioScenes.setRule(match, "", 0, "");
            if (rule?.match["application.id"] === "player" && rule.volume === 65 && stream.sink === 2
                && !AudioScenes.appRules.length && Config.options.desktopExpansion.audio.keep)
                console.log("Fixture passed");
            Qt.quit();
        }
    }
}''')
            env = dict(os.environ, QT_QPA_PLATFORM='offscreen', QT_QUICK_BACKEND='software',
                       XDG_RUNTIME_DIR=str(root/'runtime'), XDG_CONFIG_HOME=str(root/'config'),
                       XDG_STATE_HOME=str(root/'state'), XDG_CACHE_HOME=str(root/'cache'),
                       PATH=str(root/'bin') + ':' + os.environ['PATH'])
            result = subprocess.run(['quickshell', '-p', d, '--no-color'], env=env,
                                    capture_output=True, text=True, timeout=12)
            output = result.stdout + result.stderr
            self.assertIn('Fixture passed', output, output)
            for error in ('TypeError', 'ReferenceError', 'Binding loop'):
                self.assertNotIn(error, output, output)


class DefaultAudioEvents(TestCase):
    def test_unplug_switch_and_release(self):
        """Run production signal handlers with mock sinks, never the host mixer."""
        import os
        import subprocess
        source = (Path(__file__).parents[2] / 'services/Audio.qml').read_text()
        handlers = source[source.index('    Connections {\n        id: sinkEvents'):
                          source.index('    function playSystemSound')]
        # Unqualified references failed during live default-node teardown.
        self.assertNotRegex(handlers, r'(?<![.\w])(sink|source)\??\.')
        fixture = '''pragma ComponentBehavior: Bound
import QtQuick
import QtTest
import "."
Item {
    id: root
    component Node: QtObject {
        property QtObject audio: QtObject {
            property real volume: 0
            property bool muted: false
        }
    }
    Node { id: speakers }
    Node { id: headphones }
    Node { id: microphone }
    property var sink: speakers
    property var source: microphone
    property real value: 0
    property real micValue: 0
    property real hardMaxValue: 4
    property bool muted: false
    property bool micMuted: false
    signal sinkProtectionTriggered(string reason)
''' + handlers + '''
    TestCase {
        name: "AudioDefaults"
        when: windowShown
        function test_releaseAndReconnect() {
            speakers.audio.volume = 0.25
            speakers.audio.muted = true
            microphone.audio.volume = 0.45
            microphone.audio.muted = true
            compare(root.value, 0.25)
            compare(root.micValue, 0.45)
            verify(root.muted && root.micMuted)
            root.sink = null
            root.source = null
            speakers.audio.volume = 0.8
            microphone.audio.volume = 0.6
            compare(root.value, 0.25)
            compare(root.micValue, 0.45)
            root.sink = headphones
            root.source = microphone
            headphones.audio.volume = 0.3
            microphone.audio.muted = false
            compare(root.value, 0.3)
            verify(!root.micMuted)
            headphones.audio.volume = 0.9
            compare(headphones.audio.volume, 0.3)
            compare(speakers.audio.volume, 0.8)
            speakers.audio.volume = 0.7
            compare(root.value, 0.3)
            headphones.audio = null
            microphone.audio = null
        }
    }
}
'''
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root/'tst_audio.qml').write_text(fixture)
            (root/'qmldir').write_text('singleton Config 1.0 Config.qml\nsingleton Translation 1.0 Translation.qml\n')
            (root/'Config.qml').write_text('pragma Singleton\nimport QtQuick\nQtObject { property var options: ({audio:{protection:{enable:true,maxAllowed:80,maxAllowedIncrease:20}}}) }')
            (root/'Translation.qml').write_text('pragma Singleton\nimport QtQuick\nQtObject { function tr(text) { return text } }')
            result = subprocess.run(
                ['/usr/lib/qt6/bin/qmltestrunner', '-input', directory],
                env=dict(os.environ, QT_QPA_PLATFORM='offscreen', QT_QUICK_BACKEND='software'),
                text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=12)
            self.assertEqual(result.returncode, 0, result.stdout)
            self.assertNotIn('QWARN', result.stdout, result.stdout)

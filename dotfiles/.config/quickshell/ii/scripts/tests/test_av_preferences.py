"""No hardware changes: policy and monitor restoration with fake device snapshots."""
from pathlib import Path
import importlib.util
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

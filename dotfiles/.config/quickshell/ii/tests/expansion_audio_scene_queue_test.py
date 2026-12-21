"""Real offscreen singleton/queued backend tests; never use host audio or config."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest
from expansion_audio_clipboard_ui_test import FAKE

STAGE = Path(__file__).resolve().parents[1]


class SceneQueue(unittest.TestCase):
    def run_fixture(self, start, expected, *, sinks=None, ignore_writes=False):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            for folder in ('services', 'modules/common', 'scripts/desktop_expansion', 'bin'):
                (root / folder).mkdir(parents=True)
            for name in ('AudioScenes', 'AudioRouting'):
                shutil.copy(STAGE / 'services' / (name + '.qml'), root / 'services')
            (root / 'services/qmldir').write_text('module qs.services\nsingleton AudioScenes 1.0 AudioScenes.qml\nsingleton AudioRouting 1.0 AudioRouting.qml\n')
            (root / 'services/Translation.qml').write_text('pragma Singleton\nimport QtQuick\nQtObject { function tr(s) { return s } }')
            with (root / 'services/qmldir').open('a') as qmldir: qmldir.write('singleton Translation 1.0 Translation.qml\n')
            (root / 'modules/common/qmldir').write_text('module qs.modules.common\nsingleton Config 1.0 Config.qml\n')
            (root / 'modules/common/Config.qml').write_text('pragma Singleton\nimport QtQuick\nQtObject { property QtObject options: QtObject { property var desktopExpansion: ({audio:{scenes:[{id:"A",name:"A",output:"usb"},{id:"B",name:"B",output:"missing"}]}}) } }')
            shutil.copy(STAGE / 'scripts/desktop_expansion/audio_control.py', root / 'scripts/desktop_expansion')
            fake = FAKE.replace("elif a[0]=='set-default-sink': s['defaultSink']=a[1]", "elif a[0]=='set-default-sink':\n  if not s.get('ignoreWrites'): s['defaultSink']=a[1]")
            for executable in ('pactl', 'easyeffects', 'gsettings'):
                target = root / 'bin' / executable
                target.write_text(fake)
                target.chmod(0o755)
            state = {'sinks': sinks if sinks is not None else [
                {'index': 1, 'name': 'speaker', 'description': 'Speaker'},
                {'index': 2, 'name': 'usb', 'description': 'USB headphones'},
                {'index': 3, 'name': 'hdmi', 'description': 'TV HDMI'}],
                'streams': [], 'cards': [], 'defaultSink': 'speaker', 'calls': [], 'ignoreWrites': ignore_writes}
            state_path = root / 'fixture.json'
            state_path.write_text(json.dumps(state))
            (root / 'shell.qml').write_text('''import QtQuick
import Quickshell
import qs.services
ShellRoot {
 property var observations: []
 property int ticks: 0
 Connections { target: AudioRouting
  function onCompleted(action, success) {
   if (action === "scene") Qt.callLater(function() {
    observations = observations.concat([{success:success, scene:AudioScenes.lastScene, error:AudioScenes.lastError}]);
   });
  }
 }
 Component.onCompleted: {
  if (AudioRouting.sinks.length !== 0) throw Error("fixture is not cold");
  ''' + start + '''
 }
 Timer {interval:60; running:true; repeat:true; onTriggered:{
  ticks++;
  if(ticks < 5 || AudioRouting.busy || AudioRouting.queue.length) return;
  console.log("SCENE_RESULT " + JSON.stringify({observations:observations,lastScene:AudioScenes.lastScene,lastError:AudioScenes.lastError,legacy:AudioScenes.legacyScenes.map(s=>s.id)}));
  Qt.quit(); running=false;
 }}
}''')
            env = {**os.environ, 'QT_QPA_PLATFORM': 'offscreen', 'PATH': str(root / 'bin') + ':' + os.environ['PATH'],
                   'FIXTURE_STATE': str(state_path), 'XDG_CONFIG_HOME': str(root / 'config'),
                   'XDG_STATE_HOME': str(root / 'state'), 'XDG_CACHE_HOME': str(root / 'cache')}
            result = subprocess.run(['quickshell', '-p', str(root), '--no-color'], env=env, capture_output=True, text=True, timeout=15)
            output = result.stdout + result.stderr
            self.assertIn('SCENE_RESULT ', output, output)
            for error in ('TypeError', 'ReferenceError', 'WARN scene:', 'Binding loop'):
                self.assertNotIn(error, output, output)
            line = next(line.split('SCENE_RESULT ', 1)[1] for line in output.splitlines() if 'SCENE_RESULT ' in line)
            observed = json.loads(line)
            self.assertEqual(observed['legacy'], ['desktop', 'headphones', 'tv'])
            expected(observed, json.loads(state_path.read_text()))

    def test_cold_legacy_scene_probes_without_settings(self):
        def verify(result, state):
            self.assertEqual(result['lastScene'], 'headphones', result)
            self.assertEqual(result['lastError'], '')
            self.assertEqual(state['defaultSink'], 'usb')
            self.assertIn(['pactl', 'set-default-sink', 'usb'], state['calls'])
            self.assertGreaterEqual(state['calls'].count(['pactl', 'get-default-sink']), 3)
        self.run_fixture('AudioScenes.apply("headphones");', verify)
    def test_missing_legacy_output_fails_without_writes(self):
        def verify(result, state):
            self.assertEqual(result['lastScene'], '')
            self.assertIn('No Headphones output', result['lastError'])
            self.assertEqual([o['success'] for o in result['observations']], [False])
            self.assertFalse(any(call[1] == 'set-default-sink' for call in state['calls']))
        self.run_fixture('AudioScenes.apply("headphones");', verify,
                         sinks=[{'index': 1, 'name': 'speaker', 'description': 'Speaker'}])

    def test_queued_success_then_failure_keeps_A_identity(self):
        def verify(result, state):
            self.assertEqual([(o['success'], o['scene']) for o in result['observations']], [(True, 'A'), (False, 'A')], result)
            self.assertEqual(result['lastScene'], 'A')
            self.assertIn('not available', result['lastError'])
            self.assertEqual(state['defaultSink'], 'usb')
        self.run_fixture('AudioScenes.apply("A"); AudioScenes.apply("B");', verify)

    def test_queued_successes_keep_completion_order(self):
        def verify(result, state):
            self.assertEqual([(o['success'], o['scene']) for o in result['observations']], [(True, 'A'), (True, 'B')], result)
            self.assertEqual(result['lastScene'], 'B')
            self.assertEqual(result['lastError'], '')
            self.assertEqual([call for call in state['calls'] if call[1] == 'set-default-sink'],
                             [['pactl', 'set-default-sink', 'usb'], ['pactl', 'set-default-sink', 'hdmi']])
        self.run_fixture('AudioScenes.save({id:"B",name:"B",output:"hdmi"}); AudioScenes.apply("A"); AudioScenes.apply("B");', verify)

    def test_queued_failure_then_success_keeps_B_identity(self):
        def verify(result, state):
            self.assertEqual([(o['success'], o['scene']) for o in result['observations']], [(False, ''), (True, 'A')], result)
            self.assertEqual(result['lastScene'], 'A')
            self.assertEqual(result['lastError'], '')
            self.assertEqual(state['defaultSink'], 'usb')
        self.run_fixture('AudioScenes.apply("B"); AudioScenes.apply("A");', verify)

    def test_queued_legacy_scenes_resolve_and_complete_in_order(self):
        def verify(result, state):
            self.assertEqual([(o['success'], o['scene']) for o in result['observations']], [(True, 'headphones'), (True, 'tv')], result)
            self.assertEqual(state['defaultSink'], 'hdmi')
        self.run_fixture('AudioScenes.apply("headphones"); AudioScenes.apply("tv");', verify)

    def test_zero_exit_unchanged_readback_is_not_success(self):
        def verify(result, state):
            self.assertEqual(result['lastScene'], '')
            self.assertIn('could not be verified', result['lastError'])
            self.assertEqual([o['success'] for o in result['observations']], [False])
            self.assertEqual(state['defaultSink'], 'speaker')
            self.assertIn(['pactl', 'set-default-sink', 'usb'], state['calls'])
        self.run_fixture('AudioScenes.apply("headphones");', verify, ignore_writes=True)


if __name__ == '__main__':
    unittest.main()

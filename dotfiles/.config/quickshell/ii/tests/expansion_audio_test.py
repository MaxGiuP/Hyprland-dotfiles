import importlib.util
import json
from pathlib import Path
import unittest
from unittest.mock import patch
P = Path(__file__).resolve().parents[1] / 'scripts/desktop_expansion/audio_control.py'
def backend():
    assert P.exists(), 'audio routing backend missing'
    spec = importlib.util.spec_from_file_location('audio_control', P)
    m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m); return m
class AudioTests(unittest.TestCase):
    def test_route_moves_only_selected_pulse_stream(self):
        m = backend()
        state = {'sinks': [{'name':'usb'}], 'streams':[{'index':12},{'index':13}]}
        self.assertEqual(m.route_plan(state, 12, 'usb'), [['pactl','move-sink-input','12','usb']])
        with self.assertRaises(ValueError): m.route_plan(state, 99, 'usb')
        with self.assertRaises(ValueError): m.route_plan(state, 12, 'missing')
    def test_probe_hides_virtual_and_fixed_route_streams(self):
        m = backend()
        streams = [
            {'index': 12, 'properties': {'node.virtual': 'true'}},
            {'index': 13, 'properties': {'node.dont-reconnect': True}},
            {'index': 14, 'properties': {'node.dont-reconnect': 'false', 'application.name': 'Browser'}},
        ]
        with patch.object(m, 'run', side_effect=['[]', json.dumps(streams), '[]', 'usb\n']), \
             patch.object(m, 'effects_probe', return_value={}):
            self.assertEqual([stream['index'] for stream in m.probe()['streams']], [14])
    def test_mutations_reject_virtual_and_fixed_route_streams(self):
        m = backend()
        state = {'sinks': [{'name': 'usb'}], 'streams': [
            {'index': 12, 'properties': {'node.virtual': 'true'}},
            {'index': 13, 'properties': {'node.dont-reconnect': True}},
        ]}
        operations = [{'action': 'route', 'sink': 'usb'}, {'action': 'volume', 'volume': 75}]
        for stream in state['streams']:
            for operation in operations:
                with self.subTest(stream=stream['index'], operation=operation['action']):
                    with self.assertRaises(ValueError):
                        m.dispatch(dict(operation, index=stream['index'], dryRun=True), state)
    def test_scene_routes_only_the_editable_match(self):
        m = backend()
        state = {'sinks': [{'name': 'usb'}], 'streams': [
            {'index': 12, 'properties': {'application.id': 'org.player', 'node.dont-reconnect': 'true'}},
            {'index': 13, 'properties': {'application.id': 'org.player'}},
        ]}
        scene = {'output': 'usb', 'routes': [{'match': {'application.id': 'org.player'}, 'sink': 'usb', 'volume': 75}]}
        self.assertEqual(m.scene_plan(state, scene), [
            ['pactl', 'set-default-sink', 'usb'],
            ['pactl', 'move-sink-input', '13', 'usb'],
            ['pactl', 'set-sink-input-volume', '13', '75%'],
        ])
    def test_scene_stable_match_and_missing_device_preflight(self):
        m = backend()
        stream = {'index':44,'properties':{'application.id':'org.player','application.process.binary':'player'}}
        scene = {'output':'usb','routes':[{'match':{'application.id':'org.player'},'sink':'usb','volume':75}]}
        state = {'sinks':[{'name':'usb'}],'streams':[stream]}
        self.assertEqual(m.scene_plan(state, scene), [['pactl','set-default-sink','usb'],['pactl','move-sink-input','44','usb'],['pactl','set-sink-input-volume','44','75%']])
        scene['routes'][0]['sink'] = 'absent'
        with self.assertRaises(ValueError): m.scene_plan(state, scene)
    def test_profile_rejects_unavailable_and_effects_dependency(self):
        m = backend()
        state = {'cards':[{'name':'card','profiles':{'off':{'available':'yes'},'bad':{'available':'no'}}}]}
        self.assertEqual(m.profile_plan(state,'card','off'), [['pactl','set-card-profile','card','off']])
        with self.assertRaises(ValueError): m.profile_plan(state,'card','bad')
        with self.assertRaises(ValueError): m.effects_plan({'available':False,'presets':[]},'test')
    def test_dispatch_dry_run_never_executes(self):
        m = backend()
        state = {'sinks':[{'name':'usb'}],'streams':[{'index':12}]}
        self.assertEqual(m.dispatch({'action':'route','index':12,'sink':'usb','dryRun':True}, state), {'commands':[['pactl','move-sink-input','12','usb']]})
    def test_stable_match_ignores_transient_pid_and_name(self):
        m = backend()
        self.assertEqual(m.stable_match({'properties':{'application.process.binary':'player','application.process.id':'5'}}), {'application.process.binary':'player'})
        with self.assertRaises(ValueError): m.stable_match({'properties':{'application.name':'Music'}})
    def test_qml_saved_scenes_clone_preferences_and_keep_legacy(self):
        import os, shutil, subprocess, tempfile
        m=backend()
        stage=P.parents[2]
        self.assertTrue((stage/'services/AudioRouting.qml').exists(),'AudioRouting service missing')
        with tempfile.TemporaryDirectory() as d:
            root=Path(d); (root/'services').mkdir(); (root/'modules/common').mkdir(parents=True)
            for name in ['AudioRouting.qml','AudioScenes.qml']: shutil.copy(stage/'services'/name,root/'services'/name)
            (root/'services/qmldir').write_text('module qs.services\nsingleton AudioRouting 1.0 AudioRouting.qml\nsingleton AudioScenes 1.0 AudioScenes.qml\nsingleton Audio 1.0 Audio.qml\nsingleton Translation 1.0 Translation.qml\n')
            (root/'services/Audio.qml').write_text('pragma Singleton\nimport QtQuick\nQtObject { property var selectableOutputDevices: []; function setDefaultSink(node) {} }')
            (root/'services/Translation.qml').write_text('pragma Singleton\nimport QtQuick\nQtObject { function tr(value) { return value } }')
            (root/'modules/common/qmldir').write_text('module qs.modules.common\nsingleton Config 1.0 Config.qml\n')
            (root/'modules/common/Config.qml').write_text('pragma Singleton\nimport QtQuick\nQtObject { property QtObject options: QtObject { property var desktopExpansion: ({other:{retained:true},audio:{scenes:[]}}) } }')
            (root/'shell.qml').write_text('''import QtQuick
import Quickshell
import qs.services
import qs.modules.common
ShellRoot {
 Component.onCompleted: {
  let previous=Config.options.desktopExpansion;
  AudioScenes.save({id:"fixture",name:"Fixture",output:"test",routes:[]});
  if (previous === Config.options.desktopExpansion) throw Error("mutation instead of clone");
  if (!Config.options.desktopExpansion.other.retained) throw Error("lost sibling");
  if (AudioScenes.scenes.length !== 4) throw Error("lost legacy scenes");
  AudioScenes.remove("fixture");
  if (AudioScenes.scenes.length !== 3) throw Error("scene removal failed");
  console.log("EXPANSION_AUDIO_QML_PASS"); Qt.quit();
 }
}''')
            env={**os.environ,'QT_QPA_PLATFORM':'offscreen','XDG_STATE_HOME':str(root/'state'),'XDG_CACHE_HOME':str(root/'cache'),'XDG_CONFIG_HOME':str(root/'config')}
            try:
                result=subprocess.run(['quickshell','-p',str(root),'--no-color'],capture_output=True,text=True,env=env,timeout=3)
                output=result.stdout+result.stderr
            except subprocess.TimeoutExpired as error:
                output=(error.stdout or b'').decode()+(error.stderr or b'').decode()
            self.assertIn('EXPANSION_AUDIO_QML_PASS',output)
if __name__ == '__main__': unittest.main()

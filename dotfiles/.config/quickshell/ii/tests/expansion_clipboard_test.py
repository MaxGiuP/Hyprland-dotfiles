import importlib.util
from pathlib import Path
import tempfile
import unittest
P = Path(__file__).resolve().parents[1] / 'scripts/desktop_expansion/clipboard_control.py'
def backend():
    assert P.exists(), 'clipboard persistence backend missing'
    spec=importlib.util.spec_from_file_location('clipboard_control',P)
    m=importlib.util.module_from_spec(spec);spec.loader.exec_module(m);return m
class ClipboardTests(unittest.TestCase):
    def test_pin_content_survives_id_reuse_and_restart_private_permissions(self):
        m=backend()
        with tempfile.TemporaryDirectory() as d:
            store=m.Store(Path(d)/'clipboard')
            key=store.pin(b'synthetic test fixture', '42\tsynthetic test fixture')
            again=m.Store(Path(d)/'clipboard')
            self.assertEqual(again.content(key), b'synthetic test fixture')
            self.assertTrue(again.is_pinned(b'synthetic test fixture'))
            self.assertFalse(again.is_pinned(b'different synthetic fixture'))
            self.assertEqual((Path(d)/'clipboard').stat().st_mode & 0o777,0o700)
            self.assertEqual((Path(d)/'clipboard/state.json').stat().st_mode & 0o777,0o600)
            again.unpin(key)
            self.assertFalse(m.Store(Path(d)/'clipboard').is_pinned(b'synthetic test fixture'))
    def test_ingress_pause_exclusion_sensitive_and_unknown_foreground(self):
        m=backend()
        self.assertFalse(m.capture_allowed({'paused':True},'editor','data'))
        self.assertFalse(m.capture_allowed({'excludedApps':['*password*']},'org.password.manager','data'))
        self.assertFalse(m.capture_allowed({},'editor','sensitive'))
        self.assertFalse(m.capture_allowed({'excludedApps':['vault']},None,'data'))
        self.assertTrue(m.capture_allowed({'excludedApps':['vault']},'editor','data'))
    def test_retention_never_deletes_pins_or_unknown_age(self):
        m=backend()
        with tempfile.TemporaryDirectory() as d:
            store=m.Store(Path(d)/'clipboard')
            store.pin(b'pinned fixture','1\tpinned fixture')
            store.data['seen']={m.digest(b'pinned fixture'):0,m.digest(b'old fixture'):0,m.digest(b'new fixture'):99999}
            rows=[('1\tpinned fixture',b'pinned fixture'),('2\told fixture',b'old fixture'),('3\tnew fixture',b'new fixture'),('4\tunknown fixture',b'unknown fixture')]
            self.assertEqual(m.retention_plan(store,rows,{'maxEntries':2,'maxAgeDays':1},100000),['2\told fixture'])
            self.assertEqual(m.retention_plan(store,rows,{'maxEntries':0,'maxAgeDays':0},100000),[])
    def test_capture_gate_runs_before_store_and_tracks_only_hash(self):
        m=backend()
        calls=[]
        def runner(command, content=None): calls.append((command,content)); return b''
        with tempfile.TemporaryDirectory() as d:
            store=m.Store(Path(d)/'clipboard')
            self.assertFalse(m.capture(store,{'paused':True},b'fixture','editor','data',runner))
            self.assertEqual(calls,[])
            self.assertTrue(m.capture(store,{},b'fixture','editor','data',runner))
            self.assertEqual(calls,[(['cliphist','store'],b'fixture')])
            self.assertIn(m.digest(b'fixture'),store.data['seen'])
            self.assertNotIn('fixture',store.path.read_text())
    def test_favourites_list_has_hash_keys_and_binary_marker(self):
        m=backend()
        with tempfile.TemporaryDirectory() as d:
            store=m.Store(Path(d)/'clipboard')
            key=store.pin(b'\\x89PNG\\r\\n\\x1a\\nfixture','8\t[[ binary data 10x10 ]]')
            self.assertEqual(m.favourites(store),[{'key':key,'entry':'8\t[[ binary data 10x10 ]]','image':True}])
    def test_dispatch_pin_decodes_over_stdin_and_safe_delete_protects_content(self):
        m=backend(); calls=[]
        def runner(command, content=None):
            calls.append((command,content))
            if command == ['cliphist','decode']: return b'fixture'
            if command == ['cliphist','list']: return b'2\tfixture\n'
            return b''
        with tempfile.TemporaryDirectory() as d:
            store=m.Store(Path(d)/'clipboard')
            result=m.dispatch(store,{'action':'pin','entry':'2\tfixture'},runner)
            self.assertEqual(result['favourites'][0]['key'],m.digest(b'fixture'))
            self.assertEqual(calls[0],(['cliphist','decode'],b'2\tfixture'))
            with self.assertRaises(ValueError): m.dispatch(store,{'action':'delete','entry':'2\tfixture'},runner)
            self.assertFalse(any(c[0] == ['cliphist','delete'] for c in calls))
    def test_invalid_numeric_id_rejected_before_decode(self):
        m=backend()
        with tempfile.TemporaryDirectory() as d:
            store=m.Store(Path(d)/'clipboard')
            with self.assertRaises(ValueError): m.dispatch(store,{'action':'pin','entry':'not an id\tfixture'},lambda *args: self.fail('must not invoke command'))
    def test_qml_clipboard_policy_clones_siblings(self):
        import os, shutil, subprocess
        stage=P.parents[2]
        self.assertTrue((stage/'services/ClipboardPrivacy.qml').exists(),'ClipboardPrivacy service missing')
        with tempfile.TemporaryDirectory() as d:
            root=Path(d);(root/'services').mkdir();(root/'modules/common').mkdir(parents=True)
            shutil.copy(stage/'services/ClipboardPrivacy.qml',root/'services/ClipboardPrivacy.qml')
            (root/'services/qmldir').write_text('module qs.services\nsingleton ClipboardPrivacy 1.0 ClipboardPrivacy.qml\n')
            (root/'modules/common/qmldir').write_text('module qs.modules.common\nsingleton Config 1.0 Config.qml\n')
            (root/'modules/common/Config.qml').write_text('pragma Singleton\nimport QtQuick\nQtObject { property QtObject options: QtObject { property var desktopExpansion: ({audio:{keep:true}}) } }')
            (root/'shell.qml').write_text('''import QtQuick
import Quickshell
import qs.services
import qs.modules.common
ShellRoot {
 Component.onCompleted: {
  const previous=Config.options.desktopExpansion;
  ClipboardPrivacy.setPreference("paused",true);
  if (previous === Config.options.desktopExpansion || !Config.options.desktopExpansion.audio.keep || !ClipboardPrivacy.preferences.paused) throw Error("policy persistence failed");
  console.log("EXPANSION_CLIPBOARD_QML_PASS"); Qt.quit();
 }
}''')
            env={**os.environ,'QT_QPA_PLATFORM':'offscreen','XDG_STATE_HOME':str(root/'state'),'XDG_CACHE_HOME':str(root/'cache'),'XDG_CONFIG_HOME':str(root/'config')}
            try:
                result=subprocess.run(['quickshell','-p',str(root),'--no-color'],capture_output=True,text=True,env=env,timeout=3);output=result.stdout+result.stderr
            except subprocess.TimeoutExpired as error: output=(error.stdout or b'').decode()+(error.stderr or b'').decode()
            self.assertIn('EXPANSION_CLIPBOARD_QML_PASS',output)
if __name__=='__main__': unittest.main()

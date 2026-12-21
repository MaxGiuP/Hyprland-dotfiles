"""Offscreen real QML + real Python processes; all data/executables isolated fixtures."""
import json, os, shutil, subprocess, tempfile, unittest
from pathlib import Path
STAGE=Path(__file__).resolve().parents[1]
FAKE='''#!/usr/bin/env python3
import json,os,sys,fcntl
from pathlib import Path
p=Path(os.environ['FIXTURE_STATE']);lock=open(str(p)+'.lock','w');fcntl.flock(lock,fcntl.LOCK_EX);s=json.loads(p.read_text());a=sys.argv[1:];name=Path(sys.argv[0]).name
s['calls'].append([name]+a)
if name=='pactl':
 if a[:3]==['-f','json','list']: print(json.dumps(s[{'sink-inputs':'streams'}.get(a[3],a[3])]))
 elif a[0]=='get-default-sink': print(s['defaultSink'])
 elif a[0]=='move-sink-input':
  next(x for x in s['streams'] if str(x['index'])==a[1])['sink']=next(x for x in s['sinks'] if x['name']==a[2])['index']
 elif a[0]=='set-sink-input-volume':
  next(x for x in s['streams'] if str(x['index'])==a[1])['volume']={'mono':{'value':round(float(a[2][:-1])*65536/100)}}
 elif a[0]=='set-default-sink': s['defaultSink']=a[1]
 elif a[0]=='set-card-profile': s['cards'][0]['active_profile']=a[2]
elif name=='easyeffects': s['preset']=a[1]
elif name=='gsettings': print(repr(s.get('preset','')))
elif name=='cliphist':
 if a[0]=='list': print('\\n'.join(s['clips']))
 elif a[0]=='decode': print(sys.stdin.read().split('\\t',1)[1],end='')
 elif a[0]=='delete': s['clips'].remove(sys.stdin.read())
 elif a[0]=='wipe': raise Exception('UNSAFE WIPE')
elif name=='wl-copy': s['copied']=sys.stdin.read()
p.write_text(json.dumps(s))
'''
class Pages(unittest.TestCase):
 def test_real_pages_controls_queue_scenes_and_pin_safe_wipe(self):
  for f in ['AudioScenesConfig.qml','ClipboardPrivacyConfig.qml']:
   self.assertTrue((STAGE/'modules/settings'/f).exists(),f+' missing')
  with tempfile.TemporaryDirectory() as d:
   r=Path(d);(r/'services').mkdir();(r/'modules/common').mkdir(parents=True);(r/'modules/settings').mkdir();(r/'scripts/desktop_expansion').mkdir(parents=True);(r/'bin').mkdir();(r/'config/easyeffects/output').mkdir(parents=True)
   (r/'config/easyeffects/output/Music.json').write_text('{}')
   for f in ['AudioScenesConfig.qml','ClipboardPrivacyConfig.qml','SettingsPageButton.qml','SettingsPageLabel.qml']:shutil.copy(STAGE/'modules/settings'/f,r/'modules/settings'/f)
   for f in ['AudioRouting','AudioScenes','ClipboardPrivacy','Cliphist']:shutil.copy(STAGE/'services'/f'{f}.qml',r/'services'/f'{f}.qml')
   (r/'services/qmldir').write_text('module qs.services\n'+''.join(f'singleton {f} 1.0 {f}.qml\n' for f in ['AudioRouting','AudioScenes','ClipboardPrivacy','Cliphist'])+'singleton Audio 1.0 Audio.qml\n')
   (r/'services/Translation.qml').write_text('pragma Singleton\nimport QtQuick\nQtObject { function tr(s) { return s } }')
   with (r/'services/qmldir').open('a') as qmldir: qmldir.write('singleton Translation 1.0 Translation.qml\n')
   (r/'services/Audio.qml').write_text('pragma Singleton\nimport QtQuick\nQtObject {property var selectableOutputDevices: [];function setDefaultSink(node) {throw Error("legacy unverified path")}}')
   shutil.copytree(STAGE/'modules/common/functions',r/'modules/common/functions')
   (r/'modules/common/qmldir').write_text('module qs.modules.common\nsingleton Config 1.0 Config.qml\nsingleton Appearance 1.0 Appearance.qml\n')
   (r/'modules/common/Config.qml').write_text('pragma Singleton\nimport QtQuick\nQtObject {property QtObject options: QtObject {property var desktopExpansion: ({audio:{scenes:[]},clipboard:{},other:{keep:true}});property var accessibility: ({reduceMotion:true});property var search: ({sloppy:false});property var hacks: ({arbitraryRaceConditionDelay:10})}}')
   (r/'modules/common/Appearance.qml').write_text('pragma Singleton\nimport QtQuick\nQtObject {property var m3colors: ({darkmode:true,m3error:"#ffb4ab",m3onSurfaceVariant:"#cbc5ca"});property var colors: ({colPrimary:"#d0bcff",colOnPrimary:"#381e72",colLayer0:"#141313",colLayer1:"#201f20",colOnLayer0:"#e6e1e1",colOnLayer1:"#e6e1e1",colOutline:"#948f94"})}')
   for f in ['audio_control.py','clipboard_control.py']:shutil.copy(STAGE/'scripts/desktop_expansion'/f,r/'scripts/desktop_expansion'/f)
   for f in ['pactl','cliphist','wl-copy','easyeffects','gsettings']:
    (r/'bin'/f).write_text(FAKE);(r/'bin'/f).chmod(0o755)
   state={'sinks':[{'index':1,'name':'speaker','description':'Speaker'},{'index':2,'name':'usb','description':'USB'}],'streams':[{'index':4,'sink':1,'properties':{'application.id':'org.fixture','application.name':'Fixture'},'volume':{'mono':{'value':65536}}},{'index':5,'sink':1,'properties':{'application.id':'org.other'},'volume':{'mono':{'value':65536}}}], 'cards':[{'name':'card','active_profile':'old','profiles':{'old':{'available':'yes'},'new':{'available':'yes'}}}], 'defaultSink':'speaker','clips':['1\tpinned fixture','2\tdiscard fixture'], 'calls':[]}
   (r/'fixture.json').write_text(json.dumps(state))
   (r/'shell.qml').write_text('''import QtQuick
import Quickshell
import qs.services
import qs.modules.common
import "modules/settings"
ShellRoot {
 property int phase: 0
 function find(o,n) {if(o.objectName===n)return o;for(let c of o.children??[]){let v=find(c,n);if(v)return v;}return null;}
 Window { visible:true;width:900;height:700
 AudioScenesConfig {id:audio;anchors.fill:parent}
 ClipboardPrivacyConfig {id:clip;anchors.fill:parent;visible:false}
 }
 Timer {interval:120;running:true;repeat:true;onTriggered:{
  if(AudioRouting.busy||AudioRouting.queue.length||ClipboardPrivacy.busy||ClipboardPrivacy.queue.length)return;
  if(phase===0){if(!AudioRouting.streams.length)return;if(find(audio,"pageScroll").contentHeight<=audio.height)throw Error("audio not scrollable");find(audio,"remember_4").clicked();if(AudioScenes.appRules.length!==1||AudioScenes.appRules[0].sink!=="speaker")throw Error("remember route");audio.captureScene();find(audio,"sceneName").text="Fixture saved";find(audio,"saveScene").clicked();if(!audio.editingId)throw Error("saved scene editor identity missing");find(audio,"saveScene").clicked();if(AudioScenes.scenes.length!==4)throw Error("scenes save duplicated or lost legacy");find(audio,"streamOutput_4").currentIndex=1;find(audio,"streamOutput_4").activated(1);find(audio,"streamVolume_4").value=75;find(audio,"streamVolume_4").valueModified();find(audio,"profile_card").currentIndex=find(audio,"profile_card").model.indexOf("new");find(audio,"profile_card").activated(find(audio,"profile_card").currentIndex);find(audio,"applyEffects").clicked();find(clip,"pin_1").clicked();phase++;}
  else if(phase===1){if(AudioRouting.lastError||ClipboardPrivacy.lastError)throw Error(AudioRouting.lastError+ClipboardPrivacy.lastError);audio.visible=false;clip.visible=true;if(find(clip,"pageScroll").contentHeight<=clip.height)throw Error("clipboard not scrollable");audio.editScene(AudioScenes.savedScenes[0]);audio.updateRoute(0,"sink","usb");audio.updateRoute(0,"volume",75);find(audio,"sceneOutput").currentIndex=1;find(audio,"saveScene").clicked();find(audio,"apply_"+AudioScenes.savedScenes[0].id).clicked();find(clip,"pauseCapture").checked=true;find(clip,"pauseCapture").clicked();find(clip,"exclusionPatterns").text="*vault*\\n*password*";find(clip,"saveExclusions").clicked();find(clip,"maxEntries").value=1;find(clip,"saveRetention").clicked();Cliphist.wipe();phase++;}
  else if(phase===2){if(AudioRouting.lastError||ClipboardPrivacy.lastError)throw Error(AudioRouting.lastError+ClipboardPrivacy.lastError);if(!ClipboardPrivacy.preferences.paused||ClipboardPrivacy.preferences.excludedApps.length!==2||ClipboardPrivacy.favourites.length!==1||!Config.options.desktopExpansion.other.keep)throw Error("policy/pins");find(clip,"clipboardSearch").text="pinned";if(clip.filteredEntries.length!==1)throw Error("search");ClipboardPrivacy.copyPin(ClipboardPrivacy.favourites[0].key);find(clip,"unpin_"+ClipboardPrivacy.favourites[0].key).clicked();ClipboardPrivacy.retain();phase++;}
  else {if(ClipboardPrivacy.favourites.length)throw Error("unpin");console.log("EXPANSION_PAGES_PASS");Qt.quit();running=false;}
 }}
}''')
   env={**os.environ,'QT_QPA_PLATFORM':'offscreen','PATH':str(r/'bin')+':'+os.environ['PATH'],'FIXTURE_STATE':str(r/'fixture.json'),'XDG_STATE_HOME':str(r/'state'),'XDG_CONFIG_HOME':str(r/'config'),'XDG_CACHE_HOME':str(r/'cache')}
   try:
    result=subprocess.run(['quickshell','-p',str(r),'--no-color'],capture_output=True,text=True,env=env,timeout=12);output=result.stdout+result.stderr
   except subprocess.TimeoutExpired as e:output=(e.stdout or b'').decode()+(e.stderr or b'').decode()
   self.assertIn('EXPANSION_PAGES_PASS',output,output)
   self.assertNotIn('TypeError',output)
   self.assertNotIn('WARN scene:',output)
   self.assertNotIn('Binding loop',output)
   updated=json.loads((r/'fixture.json').read_text())
   self.assertEqual(updated['defaultSink'],'usb');self.assertEqual(updated['streams'][1]['sink'],1)
   self.assertEqual(updated['streams'][0]['sink'],2)
   self.assertEqual(updated['streams'][0]['volume']['mono']['value'],49152)
   self.assertIn(['pactl','move-sink-input','4','usb'],updated['calls'])
   self.assertIn(['pactl','set-sink-input-volume','4','75%'],updated['calls'])
   self.assertEqual(updated['clips'],['1\tpinned fixture']);self.assertEqual(updated['copied'],'pinned fixture')
   self.assertEqual(updated['cards'][0]['active_profile'],'new',str(updated['calls']));self.assertEqual(updated['preset'],'Music')
   self.assertNotIn(['cliphist','wipe'],updated['calls'])
if __name__=='__main__':unittest.main()

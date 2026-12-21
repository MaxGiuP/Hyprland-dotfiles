import importlib.util
from pathlib import Path
import unittest
from unittest.mock import patch
P=Path(__file__).resolve().parents[1]/'scripts/desktop_expansion/audio_control.py'
def backend():
 s=importlib.util.spec_from_file_location('audio',P);m=importlib.util.module_from_spec(s);s.loader.exec_module(m);return m
class Verification(unittest.TestCase):
 def test_scene_rejects_successful_commands_without_changed_default(self):
  m=backend();state={'sinks':[{'name':'usb','index':2}], 'streams':[], 'cards':[], 'effects':{'available':False}, 'defaultSink':'old'}
  with patch.object(m,'run',return_value=''),patch.object(m,'probe',return_value=state):
   with self.assertRaisesRegex(ValueError,'default'): m.dispatch({'action':'scene','scene':{'output':'usb'}},state)
 def test_volume_rejects_unchanged_readback(self):
  m=backend();state={'sinks':[], 'streams':[{'index':4,'percent':10}], 'cards':[], 'effects':{}}
  with patch.object(m,'run',return_value=''),patch.object(m,'probe',return_value=state):
   with self.assertRaisesRegex(ValueError,'volume'): m.dispatch({'action':'volume','index':4,'volume':75},state)
 def test_effects_rejects_unverified_preset(self):
  m=backend();state={'sinks':[], 'streams':[], 'cards':[], 'effects':{'available':True,'presets':['Music'],'currentPreset':'Other'}}
  with patch.object(m,'run',return_value=''),patch.object(m,'probe',return_value=state):
   with self.assertRaisesRegex(ValueError,'preset'): m.dispatch({'action':'effects','preset':'Music'},state)
if __name__=='__main__':unittest.main()

import importlib.util
import json
from pathlib import Path
import tempfile
import unittest

MODULE = Path(__file__).resolve().parents[1] / 'desktop_expansion/presets.py'

class Presets(unittest.TestCase):
    def setUp(self):
        self.assertTrue(MODULE.exists(), 'safe preset backend must exist')
        spec = importlib.util.spec_from_file_location('presets', MODULE)
        self.api = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(self.api)

    def test_local_portable_roundtrip(self):
        with tempfile.TemporaryDirectory(dir=MODULE.parent) as d:
            store = self.api.Store(Path(d) / 'store')
            payload = {'version':1, 'name':'Quiet', 'settings':{'bar.backgroundOpacity':1,'appearance.effects.preset':'balanced'}}
            store.save(payload)
            self.assertEqual(store.list(), ['Quiet'])
            self.assertEqual(store.get('Quiet'), payload)
            output = Path(d) / 'export.json'
            store.export('Quiet', output)
            other = self.api.Store(Path(d) / 'other')
            other.import_file(output)
            self.assertEqual(other.get('Quiet'), payload)
            self.assertEqual((Path(d)/'store/Quiet.json').stat().st_mode & 0o777, 0o600)

    def test_rejects_executable_unknown_personal_and_nested_payloads(self):
        base = {'version':1, 'name':'Safe', 'settings':{'bar.bottom':True}}
        for key,value in [('apps.terminal','sh -c evil'),('ai.apiKey','secret'),('background.dynamic.city','private'),
                          ('appearance.effects.preset','$(touch pwned)'),('bar.bottom','true'),
                          ('desktopExpansion.barLayouts',{'global':{'left':['exec'],'center':[],'right':[],'spacing':4,'fontScale':1}}),
                          ('desktopExpansion.barLayouts',{'unexpected':'command'}),
                          ('desktopExpansion.barLayouts',{'global':{'left':['media'],'center':['media'],'right':[],'spacing':4,'fontScale':1}})]:
            with self.subTest(key=key,value=value), self.assertRaises(ValueError):
                self.api.validate({**base,'settings':{key:value}})
        with self.assertRaises(ValueError): self.api.validate({**base,'name':'../escape'})
        with self.assertRaises(ValueError): self.api.parse('{"version":1,"name":"Safe","settings":{"bar.bottom":true,"bar.bottom":false}}')
        with self.assertRaises(ValueError): self.api.parse(json.dumps(base)+' ' * 262144)

    def test_wallpaper_is_relative_local_asset_not_command_or_private_path(self):
        base={'version':1,'name':'Wallpaper','settings':{'background.wallpaperPath':'blue.png'}}
        self.assertEqual(self.api.validate(base),base)
        for value in ['/home/user/private.png','../escape.png','https://example.com/p.png','$(whoami).png','evil.svg']:
            with self.subTest(value=value), self.assertRaises(ValueError): self.api.validate({**base,'settings':{'background.wallpaperPath':value}})
        with tempfile.TemporaryDirectory(dir=MODULE.parent) as d:
            folder=Path(d); (folder/'blue.png').write_bytes(b'local image fixture')
            self.assertEqual(self.api.wallpaper_asset(base,folder),str(folder/'blue.png'))
            (folder/'blue.png').unlink()
            with self.assertRaises(ValueError): self.api.wallpaper_asset(base,folder)

    def test_validated_layout_roundtrip(self):
        p={'version':1,'name':'Layout','settings':{'desktopExpansion.barLayouts':{'global':{'left':['media'],'center':['workspaces'],'right':['clock'],'fontScale':1.1,'spacing':5},'screens':{}}}}
        self.assertEqual(self.api.validate(p),p)

if __name__ == '__main__': unittest.main()

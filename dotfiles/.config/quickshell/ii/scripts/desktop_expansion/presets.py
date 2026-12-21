#!/usr/bin/env python3
"""Local-only data presets. No shell, subprocess, network, or config-file merging."""
import argparse
import json
import os
from pathlib import Path
import re
import tempfile

BOOL_PATHS = '''appearance.extraBackgroundTint appearance.transparency.enable appearance.transparency.automatic
accessibility.reduceMotion accessibility.reduceTransparency accessibility.highContrast
bar.bottom bar.borderless bar.floatStyleShadow bar.showBackground bar.verbose bar.autoHide.enable
bar.resources.alwaysShowCpu bar.resources.alwaysShowSwap bar.workspaces.showAppIcons bar.workspaces.monochromeIcons
bar.utilButtons.groupUtilities bar.utilButtons.showScreenSnip bar.utilButtons.showLiveCaptions bar.utilButtons.showColorPicker
bar.utilButtons.showMicToggle bar.utilButtons.showKeyboardToggle bar.utilButtons.showDarkModeToggle
bar.utilButtons.showPerformanceProfileToggle bar.utilButtons.showScreenRecord bar.utilButtons.showUpdates
bar.utilButtons.showKeyboardLayoutSwitcher bar.utilButtons.showBarHideToggle
background.hideWhenFullscreen background.parallax.vertical background.parallax.autoVertical
background.parallax.enableWorkspace background.parallax.enableSidebar
background.widgets.clock.enable background.widgets.clock.showOnlyWhenLocked background.widgets.weather.enable'''.split()
RANGES = {'bar.cornerStyle':(0,2,int), 'bar.backgroundOpacity':(0,2,int), 'bar.workspaces.shown':(1,20,int),
          'accessibility.textScale':(0.75,2,(int,float)),
          'appearance.transparency.backgroundTransparency':(0,1,(int,float)),
          'appearance.transparency.contentTransparency':(0,1,(int,float)),
          'background.parallax.workspaceZoom':(1,2,(int,float)),
          'background.parallax.widgetsFactor':(0,3,(int,float))}
ENUMS = {'appearance.effects.preset':['balanced','fullGlass'],
         'appearance.palette.type':['auto','scheme-content','scheme-expressive','scheme-fidelity','scheme-fruit-salad','scheme-monochrome','scheme-neutral','scheme-rainbow','scheme-tonal-spot'],
         'background.widgets.clock.style':['cookie','digital'],
         'background.widgets.clock.placementStrategy':['leastBusy','mostBusy','free']}
SAFE_PATHS = BOOL_PATHS + list(RANGES) + list(ENUMS) + ['appearance.palette.accentColor','desktopExpansion.barLayouts','background.wallpaperPath']
MODULES = 'sidebar media activeWindow resources workspaces utilities battery clock weather tray network volume notifications keyboard'.split()

def valid_name(name):
    if not isinstance(name,str) or not re.fullmatch(r'[A-Za-z0-9][A-Za-z0-9 _-]{0,63}',name):
        raise ValueError('Name must be 1–64 letters, numbers, spaces, underscores or hyphens')
    return name

def validate_layouts(prefs):
    if not isinstance(prefs,dict) or set(prefs)-{'global','screens'}: raise ValueError('Invalid bar layout preferences')
    def layout(value):
        if not isinstance(value,dict) or set(value) != {'left','center','right','spacing','fontScale'}: raise ValueError('Invalid layout')
        seen=[]
        for lane in ('left','center','right'):
            if not isinstance(value[lane],list): raise ValueError('Expected lane list')
            for item in value[lane]:
                if item not in MODULES or item in seen: raise ValueError('Unknown or repeated bar module')
                seen.append(item)
        if not seen: raise ValueError('Empty layout: reset instead')
        if type(value['spacing']) is not int or not 0<=value['spacing']<=24: raise ValueError('Invalid spacing')
        if type(value['fontScale']) not in (int,float) or not 0.75<=value['fontScale']<=1.35: raise ValueError('Invalid font scale')
    if 'global' in prefs: layout(prefs['global'])
    screens=prefs.get('screens',{})
    if not isinstance(screens,dict) or len(screens)>32: raise ValueError('Invalid monitor map')
    for screen,value in screens.items():
        if not re.fullmatch(r'[A-Za-z0-9][A-Za-z0-9_.:-]{0,63}',screen): raise ValueError('Invalid monitor identifier')
        layout(value)

def validate(payload):
    if not isinstance(payload,dict) or set(payload) != {'version','name','settings'}:
        raise ValueError('Expected exactly version, name and settings')
    if type(payload['version']) is not int or payload['version'] != 1:
        raise ValueError('Unsupported preset version')
    valid_name(payload['name'])
    settings = payload['settings']
    if not isinstance(settings,dict) or not settings: raise ValueError('Settings must be a nonempty object')
    for key,value in settings.items():
        if key not in SAFE_PATHS: raise ValueError('Unsafe or unsupported setting: '+key)
        if key in BOOL_PATHS and type(value) is not bool: raise ValueError('Expected boolean: '+key)
        if key in RANGES:
            lo,hi,kind = RANGES[key]
            if isinstance(value,bool) or not isinstance(value,kind) or not lo <= value <= hi: raise ValueError('Out of range: '+key)
        if key in ENUMS and value not in ENUMS[key]: raise ValueError('Unsupported value: '+key)
        if key == 'desktopExpansion.barLayouts': validate_layouts(value)
        if key == 'background.wallpaperPath' and (not isinstance(value,str) or not re.fullmatch(r'[A-Za-z0-9][A-Za-z0-9 _-]{0,100}\.(?:png|jpg|jpeg|webp|avif|bmp)',value,re.IGNORECASE)):
            raise ValueError('Wallpaper must be a local image basename in Pictures/Wallpapers')
        if key == 'appearance.palette.accentColor' and (not isinstance(value,str) or not re.fullmatch(r'(?:|#[0-9a-fA-F]{6})',value)):
            raise ValueError('Accent must be empty or #RRGGBB')
    return json.loads(json.dumps(payload,allow_nan=False))

def unique_object(pairs):
    result={}
    for key,value in pairs:
        if key in result: raise ValueError('Duplicate JSON field: '+key)
        result[key]=value
    return result

def parse(text):
    if len(text.encode())>262144: raise ValueError('Preset exceeds 256 KiB')
    return validate(json.loads(text,object_pairs_hook=unique_object))

class Store:
    def __init__(self, root): self.root = Path(root)
    def path(self,name): return self.root / (valid_name(name)+'.json')
    def list(self):
        if not self.root.exists(): return []
        return sorted(p.stem for p in self.root.glob('*.json') if p.is_file() and not p.is_symlink())
    def get(self,name):
        path = self.path(name)
        if path.is_symlink(): raise ValueError('Symlink presets are not allowed')
        return parse(path.read_text())
    def save(self,payload):
        payload = validate(payload)
        self.root.mkdir(parents=True,exist_ok=True,mode=0o700)
        path = self.path(payload['name'])
        if path.is_symlink(): raise ValueError('Symlink presets are not allowed')
        atomic_write(path,json.dumps(payload,indent=2)+'\n')
        return payload
    def import_file(self,path): return self.save(parse(Path(path).read_text()))
    def export(self,name,path):
        path=Path(path).expanduser()
        if path.exists(): raise ValueError('Export destination exists; choose a new filename')
        atomic_write(path,json.dumps(self.get(name),indent=2)+'\n')

def wallpaper_asset(payload, folder):
    name=payload['settings'].get('background.wallpaperPath')
    if not name: return None
    root=Path(folder).expanduser().resolve()
    image=root/name
    if not image.is_file() or image.is_symlink() or image.resolve().parent != root:
        raise ValueError('Wallpaper asset is missing or unsafe: '+name)
    return str(image)

def atomic_write(path,text):
    fd,tmp = tempfile.mkstemp(prefix='.preset-',dir=path.parent)
    try:
        with os.fdopen(fd,'w') as stream:
            stream.write(text); stream.flush(); os.fsync(stream.fileno())
        os.replace(tmp,path)
    finally:
        if os.path.exists(tmp): os.unlink(tmp)

def main():
    ap=argparse.ArgumentParser()
    ap.add_argument('--store',required=True)
    ap.add_argument('action',choices=['list','save','get','import','export','schema','preview'])
    ap.add_argument('argument',nargs='?',default='')
    ap.add_argument('destination',nargs='?',default='')
    a=ap.parse_args(); store=Store(Path(a.store).expanduser())
    try:
        if a.action=='schema': result=SAFE_PATHS
        elif a.action=='list': result=store.list()
        elif a.action=='save': result=store.save(parse(a.argument))
        elif a.action=='get': result=store.get(a.argument)
        elif a.action=='preview':
            payload=store.get(a.argument)
            result={'preset':payload,'wallpaperPath':wallpaper_asset(payload,a.destination)}
        elif a.action=='import': result=store.import_file(Path(a.argument).expanduser())
        else: store.export(a.argument,a.destination); result={'path':a.destination}
        print(json.dumps({'ok':True,'result':result}))
    except (ValueError,OSError,TypeError) as error:
        print(json.dumps({'ok':False,'error':str(error)})); return 1
    return 0

if __name__=='__main__': raise SystemExit(main())

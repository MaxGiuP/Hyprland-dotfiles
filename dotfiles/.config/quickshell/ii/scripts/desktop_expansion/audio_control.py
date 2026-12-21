"""Pulse indices are deliberately separate from PipeWire node IDs."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys

def run(command):
    result = subprocess.run(command, capture_output=True, text=True, timeout=10)
    if result.returncode: raise ValueError(f'{command[0]} operation failed ({result.returncode})')
    return result.stdout

def is_editable_stream(stream):
    # Preserve PipeWire-managed links, including the outputs of CombinedStereo.
    properties = stream.get('properties') or {}
    return not any(
        str(properties.get(key)).lower() == 'true'
        for key in ('node.virtual', 'node.dont-reconnect')
    )

def require_editable_stream(state, index):
    stream = next((s for s in state['streams'] if str(s['index']) == str(index)), None)
    if stream is None:
        raise ValueError('Selected stream is no longer available')
    if not is_editable_stream(stream):
        raise ValueError('Selected stream is managed by PipeWire')

def probe():
    state = {key: json.loads(run(['pactl','-f','json','list',kind])) for key,kind in [('sinks','sinks'),('streams','sink-inputs'),('cards','cards')]}
    state['streams'] = [stream for stream in state['streams'] if is_editable_stream(stream)]
    for stream in state['streams']:
        stream['label'] = stream.get('properties',{}).get('application.name', 'Audio stream')
        values = list(stream.get('volume',{}).values())
        stream['percent'] = round(sum(v['value'] for v in values) / len(values) / 65536 * 100) if values else 0
    state['defaultSink'] = run(['pactl','get-default-sink']).strip()
    state['effects'] = effects_probe()
    return state

def effects_probe():
    directory = Path(os.environ.get('XDG_CONFIG_HOME', str(Path.home()/'.config'))) / 'easyeffects/output'
    available = bool(shutil.which('easyeffects'))
    current = None
    if available:
        try:
            import ast
            current = ast.literal_eval(run(['gsettings','get','com.github.wwmm.easyeffects','last-loaded-output-preset']).strip())
        except (ValueError, SyntaxError, OSError, subprocess.SubprocessError): pass
    return {'available': available, 'presets': sorted(p.stem for p in directory.glob('*.json')), 'currentPreset': current}

def effects_plan(effects, preset):
    if not effects['available']: raise ValueError('EasyEffects is not installed')
    if preset not in effects['presets']: raise ValueError('EasyEffects output preset is missing')
    return [['easyeffects','--load-preset',preset]]

def stable_match(stream):
    props = stream.get('properties',{})
    for key in ('application.id','application.process.binary'):
        if props.get(key): return {key:props[key]}
    raise ValueError('Stream has no stable application ID or executable')

def volume_plan(index, volume):
    value = float(volume)
    if not 0 <= value <= 154: raise ValueError('Volume must be between 0 and 154%')
    return ['pactl','set-sink-input-volume',str(index),f'{value:g}%']

def scene_plan(state, scene):
    names = {s['name'] for s in state['sinks']}
    if scene.get('output') not in names: raise ValueError('Scene output is not available')
    commands = [['pactl','set-default-sink',scene['output']]]
    for route in scene.get('routes',[]):
        if route['sink'] not in names: raise ValueError('Scene application output is not available')
        match = route.get('match',{})
        if not match or not set(match).issubset({'application.id','application.process.binary'}): raise ValueError('Scene requires a stable application match')
        for stream in state['streams']:
            if is_editable_stream(stream) and all(stream.get('properties',{}).get(k) == v for k,v in match.items()):
                commands += route_plan(state,stream['index'],route['sink'])
                if 'volume' in route: commands.append(volume_plan(stream['index'],route['volume']))
    if scene.get('preset'): commands += effects_plan(state['effects'],scene['preset'])
    return commands

def profile_plan(state, card, profile):
    target = next((c for c in state['cards'] if c['name'] == card), None)
    profiles = target.get('profiles',{}) if target else {}
    if isinstance(profiles,list): profiles = {p['name']:p for p in profiles}
    if profile not in profiles or profiles[profile].get('available') == 'no': raise ValueError('Card profile is not available')
    return [['pactl','set-card-profile',card,profile]]
def route_plan(state, index, sink):
    require_editable_stream(state, index)
    if not any(s['name'] == sink for s in state['sinks']):
        raise ValueError('Selected output is not available')
    return [['pactl', 'move-sink-input', str(index), sink]]

def restore_plan(state, rules, previous, recheck_routes=False):
    # Apply a preference once per stream lifetime. An unrelated new app must
    # never undo a volume adjustment or a manually selected scene.
    sinks = {item['name']: item['index'] for item in state['sinks']}
    seen, commands = [], []
    for stream in state['streams']:
        if not is_editable_stream(stream):
            continue
        try:
            match = stable_match(stream)
        except ValueError:
            continue
        rule = next((r for r in rules if r.get('match') == match), None)
        if not rule or rule.get('sink') not in sinks:
            continue
        index = stream['index']
        serial = stream['properties'].get('object.serial', index)
        key = json.dumps([index, serial, match, rule['sink'], rule['volume']], sort_keys=True)
        seen.append(key)
        if key in previous and not recheck_routes:
            continue
        if str(stream['sink']) != str(sinks[rule['sink']]):
            commands.extend(route_plan(state, index, rule['sink']))
        if key not in previous and abs(stream['percent'] - float(rule['volume'])) > 1:
            commands.append(volume_plan(index, rule['volume']))
    return commands, seen

def dispatch(request, state=None):
    state = probe() if state is None else state
    action = request['action']
    if action == 'probe': return state
    if action == 'restore':
        commands, seen = restore_plan(state, request['rules'], request.get('seen', []), request.get('recheck', False))
    elif action == 'route': commands = route_plan(state, request['index'], request['sink'])
    elif action == 'volume':
        require_editable_stream(state, request['index'])
        commands = [volume_plan(request['index'],request['volume'])]
    elif action == 'scene': commands = scene_plan(state,request['scene'])
    elif action == 'profile': commands = profile_plan(state,request['card'],request['profile'])
    elif action == 'effects': commands = effects_plan(state['effects'],request['preset'])
    else: raise ValueError('Unknown audio operation')
    if request.get('dryRun'): return {'commands':commands}
    for command in commands: run(command)
    updated = probe() if commands else state
    # Verify every command, including application routes and volumes within scenes.
    for command in commands:
        op = command[1]
        if op == 'set-default-sink' and updated.get('defaultSink') != command[2]:
            raise ValueError('Audio default output could not be verified')
        if op in ('move-sink-input', 'set-sink-input-volume'):
            stream = next((s for s in updated['streams'] if str(s['index']) == command[2]), None)
            if op == 'move-sink-input':
                sink = next((s for s in updated['sinks'] if s['name'] == command[3]), None)
                if not stream or not sink or str(stream.get('sink')) != str(sink['index']):
                    raise ValueError('Stream route could not be verified')
            elif not stream or abs(stream.get('percent', -999) - float(command[3].rstrip('%'))) > 1:
                raise ValueError('Stream volume could not be verified')
        if op == 'set-card-profile':
            card = next((c for c in updated['cards'] if c['name'] == command[2]), {})
            active = card.get('active_profile')
            if isinstance(active, dict): active = active.get('name')
            if active != command[3]: raise ValueError('Card profile could not be verified')
        if command[0] == 'easyeffects' and updated['effects'].get('currentPreset') != command[2]:
            raise ValueError('EasyEffects preset could not be verified (GSettings readback unavailable or different)')
    if action == 'restore':
        return {'seen': seen}
    return updated

if __name__ == '__main__':
    try:
        request = json.loads(sys.argv[1]) if len(sys.argv)>1 else {'action':'probe'}
        print(json.dumps({'ok':True,'data':dispatch(request)}))
    except (ValueError, OSError, subprocess.SubprocessError, KeyError, StopIteration) as error:
        print(json.dumps({'ok':False,'error':str(error)})); sys.exit(1)


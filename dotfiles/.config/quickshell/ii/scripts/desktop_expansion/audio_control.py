"""Pulse indices are deliberately separate from PipeWire node IDs."""
import json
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
    raw_sinks = json.loads(run(['pactl', '-f', 'json', 'list', 'sinks']))
    sinks = [{k: s.get(k) for k in ('index', 'name', 'description')} for s in raw_sinks]
    streams = []
    for stream in json.loads(run(['pactl', '-f', 'json', 'list', 'sink-inputs'])):
        if not is_editable_stream(stream):
            continue
        props = stream.get('properties') or {}
        keys = ('application.id', 'application.process.binary', 'object.serial', 'object.id')
        values = list(stream.get('volume', {}).values())
        percent = round(sum(v['value'] for v in values) / len(values) / 65536 * 100) if values else 0
        streams.append(dict(index=stream['index'], sink=stream['sink'], percent=percent,
                            properties={key: props[key] for key in keys if key in props}))
    return dict(sinks=sinks, streams=streams)


def stable_match(stream):
    props = stream.get('properties',{})
    for key in ('application.id','application.process.binary'):
        if props.get(key): return {key:props[key]}
    raise ValueError('Stream has no stable application ID or executable')

def volume_plan(index, volume):
    value = float(volume)
    if not 0 <= value <= 154: raise ValueError('Volume must be between 0 and 154%')
    return ['pactl','set-sink-input-volume',str(index),f'{value:g}%']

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
    elif action == 'route':
        index = request['index']
        commands = route_plan(state, index, request['sink'])
        selected = next(s for s in state['streams'] if s['index'] == index)
        if selected['properties'].get('object.serial') != request['serial']:
            raise ValueError('The selected audio stream has changed')
    else: raise ValueError('Unknown audio operation')
    if request.get('dryRun'): return {'commands':commands}
    for command in commands: run(command)
    updated = probe() if commands else state
    # Check the actual route or volume before reporting success.
    for command in commands:
        op = command[1]
        if op in ('move-sink-input', 'set-sink-input-volume'):
            stream = next((s for s in updated['streams'] if str(s['index']) == command[2]), None)
            if op == 'move-sink-input':
                sink = next((s for s in updated['sinks'] if s['name'] == command[3]), None)
                if not stream or not sink or str(stream.get('sink')) != str(sink['index']):
                    raise ValueError('Stream route could not be verified')
            elif not stream or abs(stream.get('percent', -999) - float(command[3].rstrip('%'))) > 1:
                raise ValueError('Stream volume could not be verified')
    if action == 'restore':
        return {'seen': seen}
    return updated

if __name__ == '__main__':
    try:
        request = json.loads(sys.argv[1]) if len(sys.argv)>1 else {'action':'probe'}
        print(json.dumps({'ok':True,'data':dispatch(request)}))
    except (TypeError, ValueError, OSError, subprocess.SubprocessError, KeyError, StopIteration) as error:
        print(json.dumps({'ok':False,'error':str(error)})); sys.exit(1)

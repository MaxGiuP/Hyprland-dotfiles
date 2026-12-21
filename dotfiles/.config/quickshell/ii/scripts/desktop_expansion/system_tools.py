#!/usr/bin/env python3
"""Demand-only desktop tools. No shell execution, secrets, or persistent sampling."""
import json
import os
import pathlib
import signal
import subprocess
import sys
import time

class ToolError(Exception):
    pass

def run(args, timeout=25):
    try:
        result = subprocess.run(args, capture_output=True, text=True, timeout=timeout,
                                env=dict(os.environ, LC_ALL='C'))
    except FileNotFoundError: raise ToolError(args[0] + ' unavailable')
    except subprocess.TimeoutExpired: raise ToolError(args[0] + ' timed out; refresh to verify state')
    if result.returncode:
        # Never echo nmcli output: import failures may contain credential material.
        error = result.stderr.casefold()
        if any(s in error for s in ('secret', 'password', 'not authorized', 'permission', 'authentication')):
            raise ToolError('Authorization or VPN secrets required. Use a NetworkManager secret agent and retry.')
        if 'busy' in error: raise ToolError('Device busy; close files and applications before retrying')
        raise ToolError(args[0] + ' failed (exit ' + str(result.returncode) + '); refresh to verify state')
    return result.stdout

def escaped_fields(line):
    fields, part, escaped = [], '', False
    for c in line:
        if escaped: part += c; escaped = False
        elif c == '\\': escaped = True
        elif c == ':': fields.append(part); part = ''
        else: part += c
    fields.append(part)
    return fields

def vpn_list(runner=run):
    output = runner(['nmcli', '--terse', '--escape', 'yes', '--fields', 'UUID,NAME,TYPE,ACTIVE', 'connection', 'show'])
    rows = []
    for line in output.splitlines():
        f = escaped_fields(line)
        if len(f) == 4 and f[2] in ('vpn', 'wireguard'):
            rows.append({'uuid': f[0], 'name': f[1], 'type': f[2], 'active': f[3] == 'yes'})
    return {'available': True, 'items': rows}

def vpn_action(action, uuid, runner=run, confirmed=False):
    if confirmed is not True: raise ToolError('Explicit confirmation is required')
    import re
    if not re.fullmatch(r'[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}', str(uuid)):
        raise ToolError('Invalid profile UUID')
    if action not in ('connect', 'disconnect'): raise ToolError('Invalid VPN action')
    if not any(r['uuid'] == uuid for r in vpn_list(runner)['items']): raise ToolError('VPN profile no longer available')
    runner(['nmcli', '--wait', '20', 'connection', 'up' if action == 'connect' else 'down', 'uuid', uuid])
    row = next((r for r in vpn_list(runner)['items'] if r['uuid'] == uuid), None)
    if row is None or row['active'] != (action == 'connect'):
        raise ToolError('Could not verify VPN state after command; refresh to retry')
    return {'message': 'VPN state verified; refreshing status', 'verified': True}

def vpn_import(kind, path, runner=run):
    if kind not in ('wireguard', 'openvpn'): raise ToolError('Choose WireGuard or OpenVPN')
    p = pathlib.Path(path)
    if not p.is_absolute() or not p.is_file(): raise ToolError('Choose an existing absolute file path')
    if p.stat().st_size > 1024 * 1024: raise ToolError('Profile file is too large')
    before = {r['uuid'] for r in vpn_list(runner)['items']}
    runner(['nmcli', '--wait', '20', 'connection', 'import', 'type', kind, 'file', str(p)])
    expected = 'wireguard' if kind == 'wireguard' else 'vpn'
    added = [r for r in vpn_list(runner)['items'] if r['uuid'] not in before and r['type'] == expected]
    if len(added) != 1 or added[0]['active']:
        raise ToolError('Could not verify imported inactive VPN profile; refresh before retrying')
    return {'message': 'Imported profile verified (not connected); refreshing list', 'uuid': added[0]['uuid'], 'verified': True}

def descendants(node):
    return [node] + [child for c in node.get('children', []) for child in descendants(c)]

def parse_drives(data):
    rows = []
    for disk in data.get('blockdevices', []):
        if disk.get('type') != 'disk' or not (disk.get('rm') or disk.get('tran') == 'usb'): continue
        tree = descendants(disk)
        def system_mount(p):
            return p and not any(p.startswith(base) for base in ('/run/media/', '/media/', '/mnt/'))
        unsafe = any(n.get('ro') or n.get('fstype') in ('swap', 'crypto_LUKS', 'LVM2_member', 'linux_raid_member') or n.get('type') not in ('disk', 'part')
                     or any(system_mount(p) for p in n.get('mountpoints', [])) for n in tree)
        all_mounts = [p for n in tree for p in n.get('mountpoints', []) if p]
        for n in tree:
            if not n.get('fstype'): continue
            mounts = [p for p in n.get('mountpoints', []) if p]
            identity = json.dumps([n.get('maj:min'), n.get('uuid'), disk.get('serial'), disk.get('maj:min')])
            safe = not unsafe and n.get('type') in ('disk', 'part') and n.get('fstype') not in ('swap', 'crypto_LUKS', 'LVM2_member', 'linux_raid_member')
            rows.append({'device': n['name'], 'disk': disk['name'], 'identity': identity,
                         'label': n.get('label') or n['name'], 'size': n.get('size') or '',
                         'fstype': n.get('fstype'), 'mounts': mounts, 'diskMounted': bool(all_mounts),
                         'safe': safe, 'reason': '' if safe else 'Protected system, swap, mapped or read-only disk'})
    return rows

def drive_inventory(runner=run):
    # A live UDisks daemon is required, even when no removable devices exist.
    runner(['udisksctl', 'status'])
    data = json.loads(runner(['lsblk', '--json', '--paths', '--output', 'NAME,TYPE,RM,RO,TRAN,FSTYPE,MOUNTPOINTS,UUID,SERIAL,MAJ:MIN,SIZE,LABEL']))
    rows = parse_drives(data)
    for row in rows:
        try:
            info = runner(['udisksctl', 'info', '--block-device', row['device']])
            if '/org/freedesktop/UDisks2/' not in info: raise ToolError('No UDisks object')
        except ToolError:
            row['safe'] = False
            row['reason'] = 'Unavailable through UDisks'
    return {'available': True, 'items': rows, 'disks': [d['name'] for d in data.get('blockdevices', []) if d.get('type') == 'disk']}

def drive_action(action, identity, confirmed=False, runner=run):
    if confirmed is not True: raise ToolError('Explicit confirmation is required')
    if action not in ('mount', 'unmount', 'eject'): raise ToolError('Invalid drive action')
    row = next((r for r in drive_inventory(runner)['items'] if r['device'] == identity['device']), None)
    if row is None or row['identity'] != identity['identity']: raise ToolError('Device identity changed; refresh first')
    if not row['safe']: raise ToolError(row['reason'])
    if action == 'eject' and row['diskMounted']: raise ToolError('Unmount all volumes on this disk before ejecting')
    if action == 'mount' and row['mounts']: raise ToolError('Volume is already mounted')
    if action == 'unmount' and not row['mounts']: raise ToolError('Volume is already unmounted')
    runner(['udisksctl', 'power-off' if action == 'eject' else action, '--block-device',
            row['disk'] if action == 'eject' else row['device'], '--no-user-interaction'])
    inventory = drive_inventory(runner)
    after = inventory['items']
    if action == 'eject':
        verified = row['disk'] not in inventory['disks']
    else:
        target = next((r for r in after if r['device'] == row['device'] and r['identity'] == row['identity']), None)
        verified = target is not None and bool(target['mounts']) == (action == 'mount')
    if not verified: raise ToolError('Could not verify drive state after command; refresh before retrying')
    return {'message': 'Drive state verified; refreshing inventory', 'verified': True}

PROTECTED = {'bash', 'zsh', 'fish', 'sh', 'dash', 'nu', 'quickshell', 'qs', 'Hyprland', 'systemd', 'dbus-daemon', 'dbus-broker', 'kwin_wayland', 'gnome-shell', 'sway', 'Xorg', 'Xwayland', 'sshd', 'login', 'agetty'}

def read_process(pid):
    p = pathlib.Path('/proc') / str(int(pid))
    raw = (p / 'stat').read_text()
    end = raw.rfind(')')
    fields = raw[end + 2:].split()
    name = raw[raw.find('(') + 1:end]
    uid = p.stat().st_uid
    command = (p / 'cmdline').read_bytes().replace(b'\0', b' ').decode(errors='replace').strip() or name
    return {'pid': int(pid), 'start': int(fields[19]), 'ticks': int(fields[11]) + int(fields[12]),
            'ppid': int(fields[1]), 'uid': uid, 'name': name, 'command': command,
            'memory': max(0, int(fields[21])) * os.sysconf('SC_PAGE_SIZE')}

def snapshot():
    rows = {}
    for p in pathlib.Path('/proc').iterdir():
        if p.name.isdecimal():
            try: rows[int(p.name)] = read_process(p.name)
            except (OSError, ValueError, IndexError): pass
    return rows

def protected_pids():
    result = {1}
    pid = os.getpid()
    while pid > 1 and pid not in result:
        result.add(pid)
        try: pid = read_process(pid)['ppid']
        except OSError: break
    return result

def processes(query='', sort='cpu'):
    first = snapshot()
    begin = time.monotonic()
    time.sleep(0.18)
    second = snapshot()
    elapsed = time.monotonic() - begin
    protected = protected_pids()
    rows = []
    for pid, r in second.items():
        if pid == os.getpid(): continue  # The ephemeral sampler is not a managed application.
        before = first.get(pid)
        r['cpu'] = round(max(0, r['ticks'] - before['ticks']) / os.sysconf('SC_CLK_TCK') / elapsed * 100, 1) if before and before['start'] == r['start'] else 0
        r['cpuLabel'] = 'Sampled CPU % (one core = 100%)'
        r['protected'] = pid in protected or r['name'] in PROTECTED or r['uid'] != os.getuid()
        if query.casefold() in (r['command'] + ' ' + str(pid)).casefold(): rows.append(r)
    key = sort if sort in ('cpu', 'memory', 'command', 'pid') else 'cpu'
    rows.sort(key=lambda r: r[key], reverse=key in ('cpu', 'memory'))
    return {'items': rows, 'available': True}

def terminate(identity, confirmed=False, force=False):
    if confirmed is not True: raise ToolError('Explicit confirmation is required')
    pid = int(identity['pid'])
    # Open a kernel reference BEFORE checking identity; signal never targets a reused PID.
    fd = os.pidfd_open(pid)
    try:
        current = read_process(pid)
        if current['start'] != int(identity['start']): raise ToolError('Process identity changed; refresh first')
        if pid in protected_pids() or current['name'] in PROTECTED or current['uid'] != os.getuid():
            raise ToolError('Protected session or unowned process')
        signal.pidfd_send_signal(fd, signal.SIGKILL if force else signal.SIGTERM)
    finally: os.close(fd)
    return {'message': 'Force termination signal sent' if force else 'Graceful termination signal sent'}

def dispatch(request):
    op = request.get('op')
    if op == 'processes': return processes(request.get('query', ''), request.get('sort', 'cpu'))
    if op == 'terminate': return terminate(request['identity'], request.get('confirmed', False), request.get('force', False))
    if op == 'vpn': return vpn_list()
    if op == 'vpn-action': return vpn_action(request['action'], request['uuid'], confirmed=request.get('confirmed', False))
    if op == 'vpn-import': return vpn_import(request['kind'], request['path'])
    if op == 'drives': return drive_inventory()
    if op == 'drive-action': return drive_action(request['action'], request['identity'], request.get('confirmed', False))
    raise ToolError('Unknown tool operation')

if __name__ == '__main__':
    try:
        request = json.loads(sys.argv[1])
        data = dispatch(request)
        print(json.dumps({'ok': True, 'data': data}))
    except (ToolError, OSError, ValueError, KeyError, IndexError, TypeError) as error:
        # Only our deliberately sanitized messages may leave the backend.
        message = str(error) if isinstance(error, ToolError) else 'Invalid request or system state changed; refresh and retry'
        print(json.dumps({'ok': False, 'error': message, 'data': {'available': False, 'items': []}}))
        sys.exit(1)


#!/usr/bin/env python3
"""Cycle the primary XKB group, keeping matching keyboards in sync."""
import fcntl
import json
import re
import subprocess
import sys


def profile(keyboard):
    return tuple(keyboard.get(field, '') for field in ('layout', 'variant', 'options'))


def next_group(keyboards):
    main = next((kb for kb in keyboards if kb.get('main')), None)
    if main is None:
        raise ValueError('No primary keyboard')
    peers = [kb for kb in keyboards if profile(kb) == profile(main)]
    # A short-lived virtual keyboard starts at group zero on each injection.
    # For that case, keep the hardware group as the source of truth.
    if main.get('name', '').startswith('hl-virtual-keyboard-'):
        main = next((kb for kb in peers if not kb.get('name', '').startswith('hl-virtual-keyboard-')), main)
    layouts = main['layout'].split(',')
    if len(layouts) < 2:
        return []
    index = main['active_layout_index']
    if not isinstance(index, int) or not 0 <= index < len(layouts) or not all(layouts):
        raise ValueError('Invalid keyboard layout group')
    target = str((index + 1) % len(layouts))
    if len(peers) == len(keyboards):
        return ['switchxkblayout', 'all', target]

    # A leading dash in a device name is parsed as a flag by hyprctl.
    # Keep batch device names to single, literal arguments.
    names = [kb['name'] for kb in peers if kb.get('active_layout_index') != int(target)]
    if any(n == 'all' or not re.fullmatch(r'[\w.+:-]+', n) for n in names):
        raise ValueError('Invalid keyboard name')
    return ['--batch', '; '.join(f'switchxkblayout {name} {target}' for name in names)]


def hyprctl(*args):
    return subprocess.check_output(['hyprctl', *args], text=True, timeout=2)


def switch():
    # Shortcuts and panel clicks share the lock, including the initial read.
    with open(__file__, 'rb') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        command = next_group(json.loads(hyprctl('-j', 'devices'))['keyboards'])
        if command:
            replies = hyprctl(*command).strip().splitlines()
            if not replies or any(reply.strip() != 'ok' for reply in replies):
                raise ValueError('Hyprland rejected the keyboard layout change')


if __name__ == '__main__':
    if sys.argv[1:] != ['next']:
        sys.exit('Usage: keyboard_layout.py next')
    try:
        switch()
    except (OSError, subprocess.SubprocessError, ValueError, TypeError, AttributeError, KeyError) as error:
        sys.exit(f'Cannot switch keyboard layout: {error}')

#!/usr/bin/env python3
"""Read-only live Quickshell process sample. Not proof of leak or savings."""
import argparse, json, os, pathlib, time
p = argparse.ArgumentParser()
p.add_argument('--pid', type=int, required=True)
p.add_argument('--seconds', type=float, default=10)
a = p.parse_args()
proc = pathlib.Path('/proc') / str(a.pid)
def ticks():
    fields = (proc / 'stat').read_text().split()
    return int(fields[13]) + int(fields[14])
before = ticks()
start = time.monotonic()
time.sleep(a.seconds)
elapsed = time.monotonic() - start
delta = ticks() - before
status = dict(line.split(':', 1) for line in (proc / 'status').read_text().splitlines())
print(json.dumps({'pid': a.pid, 'elapsed_seconds': elapsed, 'cpu_ticks': delta,
    'clock_ticks_per_second': os.sysconf('SC_CLK_TCK'),
    'process_cpu_percent': delta / os.sysconf('SC_CLK_TCK') / elapsed * 100,
    'VmRSS': status.get('VmRSS', '').strip(), 'VmSwap': status.get('VmSwap', '').strip(),
    'caution': 'Uncontrolled desktop sample; concurrent auto-reloads and other edits confound comparison.'}, indent=2))

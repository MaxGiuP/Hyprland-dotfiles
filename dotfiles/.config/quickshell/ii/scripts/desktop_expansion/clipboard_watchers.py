"""Service-owned capture watchers; never invoke a parallel raw cliphist store.

Each event executes clipboard_control.py, which re-reads policy before storing.
Systemd owns restart/duplicate exclusion; on shutdown both children are reaped.
"""
from pathlib import Path
import signal
import subprocess
import sys
import time

def main():
    children=[]
    stopping=False
    def stop(*_):
        nonlocal stopping
        stopping=True
    signal.signal(signal.SIGTERM,stop)
    signal.signal(signal.SIGINT,stop)
    backend=Path(__file__).with_name('clipboard_control.py')
    status=0
    try:
        for kind in ('text','image'):
            children.append(subprocess.Popen(['wl-paste','--type',kind,'--watch',sys.executable,str(backend),'--capture']))
        while not stopping:
            for child in children:
                if child.poll() is not None:
                    status=1
                    stopping=True
                    print('Clipboard watcher exited; service restart required',file=sys.stderr)
                    break
            if not stopping:time.sleep(.2)
    except OSError:
        status=1
        print('Clipboard capture needs wl-clipboard and Python',file=sys.stderr)
    finally:
        for child in children:
            if child.poll() is None:child.terminate()
        for child in children:
            try:child.wait(timeout=2)
            except subprocess.TimeoutExpired:
                child.kill();child.wait()
    return status
if __name__=='__main__':raise SystemExit(main())

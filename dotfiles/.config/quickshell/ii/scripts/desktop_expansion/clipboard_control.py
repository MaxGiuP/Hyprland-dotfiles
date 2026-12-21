"""Private favourites use content hashes, never reusable cliphist numeric IDs."""
import base64
import hashlib
import json
import os
from pathlib import Path
import tempfile
import fnmatch

def capture_allowed(policy, foreground, clipboard_state='data'):
    if policy.get('paused',False) or clipboard_state in ('sensitive','nil','clear'): return False
    patterns=policy.get('excludedApps',[])
    if patterns and not foreground: return False
    return not any(fnmatch.fnmatchcase((foreground or '').casefold(),p.casefold()) for p in patterns if p)

def retention_plan(store, rows, policy, now):
    age=max(0,int(policy.get('maxAgeDays',0))) * 86400
    limit=max(0,int(policy.get('maxEntries',0)))
    unpinned=[(entry,digest(content)) for entry,content in rows if not store.is_pinned(content)]
    # Unknown timestamps are retained by age. Count preserves cliphist's newest-first order.
    expired={entry for entry,key in unpinned if age and key in store.data['seen'] and now-store.data['seen'][key]>age}
    remaining=[entry for entry,key in unpinned if entry not in expired]
    if limit: expired.update(remaining[limit:])
    return [entry for entry,content in rows if entry in expired]


def digest(content): return hashlib.sha256(content).hexdigest()

class Store:
    def __init__(self, directory):
        self.directory=Path(directory)
        self.directory.mkdir(parents=True,exist_ok=True,mode=0o700)
        os.chmod(self.directory,0o700)
        self.path=self.directory/'state.json'
        self.data=json.loads(self.path.read_text()) if self.path.exists() else {'pins':{},'seen':{}}
    def save(self):
        fd,name=tempfile.mkstemp(dir=self.directory)
        try:
            with os.fdopen(fd,'w') as f:
                json.dump(self.data,f); f.flush(); os.fsync(f.fileno())
            os.replace(name,self.path)
        finally:
            if os.path.exists(name): os.unlink(name)
    def pin(self, content, entry):
        key=digest(content)
        self.data['pins'][key]={'data':base64.b64encode(content).decode('ascii'),'entry':entry}
        self.save(); return key
    def content(self,key): return base64.b64decode(self.data['pins'][key]['data'])
    def is_pinned(self,content): return digest(content) in self.data['pins']
    def unpin(self,key):
        self.data['pins'].pop(key,None); self.save()

def capture(store, policy, content, foreground, clipboard_state, runner):
    if not capture_allowed(policy,foreground,clipboard_state): return False
    if not content or len(content)>int(policy.get('maxBytes',16777216)): return False
    runner(['cliphist','store'],content)
    import time
    store.data['seen'][digest(content)]=time.time(); store.save()
    return True

def favourites(store):
    return [{'key':key,'entry':pin['entry'],'image':'binary data' in pin['entry']} for key,pin in store.data['pins'].items()]

def run(command, content=None):
    import subprocess
    result=subprocess.run(command,input=content,stdout=subprocess.PIPE,stderr=subprocess.DEVNULL,timeout=15)
    if result.returncode: raise ValueError(f'{command[0]} operation failed ({result.returncode})')
    return result.stdout

def decode(entry,runner):
    import re
    if not re.match(r'^\d+\t',entry): raise ValueError('Invalid cliphist entry ID')
    return runner(['cliphist','decode'],entry.encode())

def rows(runner):
    return [(entry,decode(entry,runner)) for entry in runner(['cliphist','list']).decode().splitlines() if entry]

def dispatch(store,request,runner=run):
    action=request['action']
    if action=='pin':
        content=decode(request['entry'],runner)
        if len(content)>16777216: raise ValueError('Favourite exceeds 16 MiB limit')
        store.pin(content,request['entry'])
    elif action=='unpin': store.unpin(request['key'])
    elif action=='copyPin':
        content=store.content(request['key'])
        # wl-copy detects image MIME using xdg-mime when no explicit type is supplied.
        runner(['wl-copy'],content)
    elif action=='delete':
        content=decode(request['entry'],runner)
        if store.is_pinned(content): raise ValueError('Unpin this favourite before deleting it')
        runner(['cliphist','delete'],request['entry'].encode())
    elif action in ('retain','wipeUnpinned'):
        import time
        entries=rows(runner)
        selected=([entry for entry,content in entries if not store.is_pinned(content)] if action=='wipeUnpinned' else retention_plan(store,entries,request.get('policy',{}),time.time()))
        if request.get('dryRun'): return {'deleteIds':[e.split('\t')[0] for e in selected]}
        for entry in selected: runner(['cliphist','delete'],entry.encode())
        remaining=runner(['cliphist','list']).decode().splitlines()
        if any(entry in remaining for entry in selected): raise ValueError('Clipboard deletion could not be verified')
        # Bound metadata to entries still present; pin contents remain independent.
        hashes={digest(content) for entry,content in rows(runner)}
        store.data['seen']={key:value for key,value in store.data['seen'].items() if key in hashes};store.save()
    elif action!='list': raise ValueError('Unknown clipboard operation')
    return {'favourites':favourites(store)}

def read_policy(path):
    # Malformed policy fails closed at ingress; no content appears in error text.
    config=json.loads(Path(path).read_text()) if Path(path).exists() else {}
    return config.get('desktopExpansion',{}).get('clipboard',{})

def foreground_app():
    try:
        window=json.loads(run(['hyprctl','-j','activewindow']))
        return window.get('class') or window.get('initialClass')
    except Exception: return None

def main():
    import argparse
    import fcntl
    import sys
    parser=argparse.ArgumentParser()
    parser.add_argument('--capture',action='store_true')
    parser.add_argument('--config',default=str(Path(os.environ.get('XDG_CONFIG_HOME',str(Path.home()/'.config')))/'illogical-impulse/config.json'))
    parser.add_argument('--state-dir',default=str(Path(os.environ.get('XDG_STATE_HOME',str(Path.home()/'.local/state')))/'illogical-impulse/clipboard'))
    args=parser.parse_args()
    directory=Path(args.state_dir);directory.mkdir(parents=True,exist_ok=True,mode=0o700);os.chmod(directory,0o700)
    fd=os.open(directory/'lock',os.O_CREAT|os.O_RDWR,0o600)
    with os.fdopen(fd,'w') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX)
        store=Store(directory)
        if args.capture:
            policy=read_policy(args.config)
            foreground=foreground_app() if policy.get('excludedApps') else None
            state=os.environ.get('CLIPBOARD_STATE','data')
            if not capture_allowed(policy,foreground,state): return
            content=sys.stdin.buffer.read(int(policy.get('maxBytes',16777216))+1)
            if capture(store,policy,content,foreground,state,run):
                if policy.get('maxEntries') or policy.get('maxAgeDays'): dispatch(store,{'action':'retain','policy':policy})
                try: run(['qs','-c',os.environ.get('qsConfig','ii'),'ipc','call','cliphistService','update'])
                except Exception: pass
            return
        request=json.load(sys.stdin)
        print(json.dumps({'ok':True,'data':dispatch(store,request)}))

if __name__=='__main__':
    try: main()
    except Exception:
        # Never stringify subprocess inputs, clipboard bytes, previews, or decoded text.
        import sys
        print(json.dumps({'ok':False,'error':'Clipboard operation failed; check dependencies, policy and entry availability'}))
        sys.exit(1)



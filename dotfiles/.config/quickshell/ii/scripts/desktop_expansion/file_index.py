#!/usr/bin/env python3
"""Opt-in local index. Only explicit rebuild reads selected non-symlink roots.
Policy is deliberately conservative, not a guarantee of secret detection.
"""
import fnmatch
import hashlib
import json
import os
from pathlib import Path
import re
import signal
import sqlite3
import stat
import sys
import tempfile
import time

EXTENSIONS = {'.txt', '.md', '.rst', '.csv', '.log', '.html', '.css', '.js', '.ts', '.qml', '.py', '.cpp', '.c', '.h', '.java', '.rs', '.go'}
SENSITIVE_NAME = re.compile(r'(credential|password|passwd|secret|token|private.?key|api[_-]?key|access[_-]?key|cookie|vault|kubeconfig|shadow|netrc|(?:^|[._-])env(?:[._-]|$)|(?:^|[._-])keys?(?:[._-]|$)|id_rsa|id_ed25519|\.env|\.pem$|\.key$|\.p12$|\.kdbx$)', re.I)
SENSITIVE_TEXT = re.compile(r'(-----BEGIN [^\n]*PRIVATE KEY-----|(?:password|passwd|secret|token|api[_-]?key|access[_-]?key)\s*[\"\']?\s*[:=]|\b(?:ghp_|github_pat_|sk-)[A-Za-z0-9_-]{8,}|AKIA[A-Z0-9]{16})', re.I)


def bounded(value, default, maximum):
    return max(1, min(maximum, int(value if value is not None else default)))


def policy(prefs):
    roots = []
    for raw in prefs.get('roots', []):
        p = Path(raw)
        if not p.is_absolute() or any(part.startswith('.') or SENSITIVE_NAME.search(part) for part in p.parts[1:]):
            raise ValueError('Choose absolute, non-hidden, non-sensitive directories')
        broad_roots = {'/', '/home', '/root', '/tmp', '/run', '/usr', '/var', '/etc', '/boot', '/dev', '/proc', '/sys', '/opt', '/mnt', '/media', '/srv'}
        if (p.resolve() != p or not p.is_dir() or Path.home().is_relative_to(p)
                or str(p) in broad_roots or any(p.is_relative_to(Path(tree)) for tree in ('/proc', '/sys', '/dev', '/etc', '/boot', '/root'))):
            raise ValueError('Choose specific existing folders, not home or its ancestors, broad system roots, or symlinks')
        if p not in roots:
            roots.append(p)
    if not roots or len(roots) > 20:
        raise ValueError('Choose between 1 and 20 specific directories')
    return {'roots': [str(p) for p in roots], 'exclusions': prefs.get('exclusions', []),
            'filenameOnly': bool(prefs.get('filenameOnly', False)),
            'maxFiles': bounded(prefs.get('maxFiles'), 5000, 20000),
            'maxBytes': bounded(prefs.get('maxBytes'), 262144, 1048576)}


def excluded(path, root, rules):
    rel = str(path.relative_to(root))
    return any(part.startswith('.') or SENSITIVE_NAME.search(part) for part in path.relative_to(root).parts) or any(
        fnmatch.fnmatchcase(value.lower(), str(pattern).lower())
        for pattern in rules for value in (path.name, rel, str(path)))


def cache_path():
    base = Path(os.environ.get('XDG_CACHE_HOME', str(Path.home()/'.cache')))
    if not base.is_absolute():
        raise ValueError('XDG_CACHE_HOME must be absolute')
    cache = base / 'ii-file-search'
    cache.mkdir(parents=True, exist_ok=True, mode=0o700)
    s = cache.lstat()
    if not stat.S_ISDIR(s.st_mode) or s.st_uid != os.getuid():
        raise ValueError('Unsafe index cache directory')
    cache.chmod(0o700)
    db = cache / 'index.sqlite'
    if db.is_symlink():
        raise ValueError('Unsafe index cache file')
    return db


def fingerprint(p):
    return hashlib.sha256(json.dumps(p, sort_keys=True).encode()).hexdigest()


def rebuild(db, p):
    start = time.monotonic()
    fd, temporary = tempfile.mkstemp(prefix='rebuild-', suffix='.sqlite', dir=db.parent)
    os.close(fd)
    count = scanned = skipped = 0
    truncated = False
    try:
        with sqlite3.connect(temporary) as conn:
            conn.execute('CREATE VIRTUAL TABLE files USING fts5(path UNINDEXED,title,body,stamp UNINDEXED)')
            conn.execute('CREATE TABLE metadata(scope TEXT, count INTEGER, built REAL, truncated INTEGER)')
            seen = set()
            for root_string in p['roots']:
                root = Path(root_string)
                for directory, dirs, files, dirfd in os.fwalk(root, follow_symlinks=False):
                    directory = Path(directory)
                    dirs[:] = sorted(d for d in dirs if not excluded(directory/d, root, p['exclusions']) and not (directory/d).is_symlink())
                    for name in sorted(files):
                        scanned += 1
                        if scanned > 100000 or time.monotonic()-start > 15 or count >= p['maxFiles']:
                            truncated = True
                            break
                        path = directory/name
                        if path in seen or excluded(path, root, p['exclusions']) or path.suffix.lower() not in EXTENSIONS:
                            continue
                        seen.add(path)
                        try:
                            filefd = os.open(name, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=dirfd)
                            with os.fdopen(filefd, 'rb') as f:
                                info = os.fstat(f.fileno())
                                if not stat.S_ISREG(info.st_mode) or info.st_size > p['maxBytes']:
                                    skipped += 1
                                    continue
                                body = '' if p['filenameOnly'] else f.read(p['maxBytes']+1).decode('utf-8')
                                after = os.fstat(f.fileno())
                                if info.st_mtime_ns != after.st_mtime_ns or '\0' in body or SENSITIVE_TEXT.search(body):
                                    skipped += 1
                                    continue
                            conn.execute('INSERT INTO files VALUES (?,?,?,?)', (str(path), name, body, f'{info.st_mtime_ns}:{info.st_size}'))
                            count += 1
                        except InterruptedError:
                            raise
                        except (OSError, UnicodeError):
                            skipped += 1
                    if truncated:
                        break
                if truncated:
                    break
            conn.execute('INSERT INTO metadata VALUES (?,?,?,?)', (fingerprint(p), count, time.time(), truncated))
        os.replace(temporary, db)
    finally:
        if os.path.exists(temporary):
            os.unlink(temporary)
    return {'ok': True, 'status': 'Ready (limit reached)' if truncated else 'Ready', 'count': count, 'skipped': skipped, 'truncated': truncated}


def run(action, prefs, text=''):
    if prefs.get('enabled') is not True:
        return {'ok': True, 'status': 'Disabled', 'results': []}
    db = cache_path()
    if action == 'clear':
        db.unlink(missing_ok=True)
        for temporary in db.parent.glob('rebuild-*.sqlite'):
            temporary.unlink(missing_ok=True)
        return {'ok': True, 'status': 'Index removed', 'count': 0, 'results': []}
    p = policy(prefs)
    if action == 'rebuild':
        return rebuild(db, p)
    if action not in ('status', 'query'):
        raise ValueError('Unknown index action')
    if not db.exists():
        return {'ok': True, 'status': 'Rebuild required', 'results': [], 'count': 0}
    with sqlite3.connect(db.as_uri()+'?mode=ro', uri=True, timeout=1) as conn:
        meta = conn.execute('SELECT scope,count,built,truncated FROM metadata').fetchone()
        if not meta or meta[0] != fingerprint(p):
            return {'ok': True, 'status': 'Scope changed: rebuild required', 'results': [], 'count': 0}
        if action == 'status':
            return {'ok': True, 'status': 'Ready (limit reached)' if meta[3] else 'Ready', 'count': meta[1], 'built': meta[2]}
        tokens = re.findall(r'\w+', text[:512])[:12]
        if not tokens:
            return {'ok': True, 'results': []}
        match = ' AND '.join('"'+t+'"*' for t in tokens)
        rows = conn.execute("SELECT path,title,snippet(files,2,'','',' … ',20),-bm25(files),stamp FROM files WHERE files MATCH ? ORDER BY bm25(files) LIMIT 100", (match,))
        results = []
        for path, title, preview, score, stamp_value in rows:
            path = Path(path)
            try:
                info = path.stat(follow_symlinks=False)
                if not stat.S_ISREG(info.st_mode) or path.resolve()!=path or f'{info.st_mtime_ns}:{info.st_size}' != stamp_value:
                    continue
                results.append({'path':str(path), 'title':title, 'preview':preview[:400], 'score':score})
            except OSError:
                continue
        return {'ok': True, 'results': results[:30]}

def cancelled(signum, frame):
    raise InterruptedError('Index operation cancelled')


if __name__ == '__main__':
    signal.signal(signal.SIGTERM, cancelled)
    signal.signal(signal.SIGINT, cancelled)
    os.umask(0o077)
    try:
        print(json.dumps(run(sys.argv[1], json.loads(sys.argv[2]), sys.argv[3] if len(sys.argv)>3 else '')))
    except Exception as exc:
        # Avoid putting private file contents or raw SQL into error messages.
        print(json.dumps({'ok': False, 'error': str(exc) if isinstance(exc, ValueError) else type(exc).__name__+': index operation failed', 'results': []}))

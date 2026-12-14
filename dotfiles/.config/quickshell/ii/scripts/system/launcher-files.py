"""Bounded filename-only lookup for the launcher without a persistent index."""
from collections import deque
import json
import os
from pathlib import Path
import re
import sys
import time


def folders(home):
    paths = {key: home / key.title() for key in ("DESKTOP", "DOCUMENTS", "DOWNLOAD")}
    paths["DOWNLOAD"] = home / "Downloads"
    config = Path(os.environ.get("XDG_CONFIG_HOME") or home / ".config") / "user-dirs.dirs"
    try:
        for line in config.read_text().splitlines():
            match = re.fullmatch(r'XDG_(DESKTOP|DOCUMENTS|DOWNLOAD)_DIR="\$HOME/(.*)"', line)
            if match:
                paths[match[1]] = home / match[2]
    except (OSError, UnicodeError):
        pass
    for folder in set(paths.values()):
        if home not in folder.parents or folder.is_symlink() or folder.resolve() != folder:
            continue
        if any(name.startswith(".") for name in folder.relative_to(home).parts):
            continue
        yield folder


def lookup(query, home):
    text = query.casefold().strip()
    if not 2 <= len(text) <= 120:
        return []
    hits = []
    queue = deque((p, 0) for p in folders(home))
    budget = 4000
    deadline = time.monotonic() + 0.12
    while queue and budget and time.monotonic() < deadline:
        path, depth = queue.popleft()
        try:
            with os.scandir(path) as items:
                for item in items:
                    budget -= 1
                    if not budget or time.monotonic() >= deadline:
                        break
                    name = item.name
                    if name.startswith(".") or item.is_symlink() or not name.isprintable():
                        continue
                    if item.is_dir(follow_symlinks=False):
                        if depth < 2 and name not in {"node_modules", "__pycache__", "venv"}:
                            queue.append((Path(item.path), depth + 1))
                        continue
                    folded = name.casefold()
                    if text not in folded or folded.endswith((".desktop", ".service", ".sh", ".exe", ".appimage")):
                        continue
                    if item.is_file(follow_symlinks=False) and not os.access(item.path, os.X_OK):
                        hits.append((folded != text, not folded.startswith(text), len(name), item.path))
        except OSError:
            continue
    return [row[-1] for row in sorted(hits)[:10]]


if __name__ == "__main__":
    print(json.dumps(lookup(sys.argv[1], Path.home())))

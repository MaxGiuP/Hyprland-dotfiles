#!/usr/bin/env python3
"""Secure Gemini API key resolver and venv helper for Quick Agent.

Resolves GEMINI_API_KEY in order without ever logging or exposing secret values:
1. GEMINI_API_KEY / GOOGLE_API_KEY environment variables
2. ~/.config/illogical-impulse/credentials/gemini.key (optional 0600 file)
3. OS Keyring (`secret-tool lookup application illogical-impulse` -> `.apiKeys.gemini`)
4. ~/.config/gemini-api/config.yaml (gemini-api CLI config)
"""

from __future__ import annotations

import json
import os
from pathlib import Path
import re
import subprocess

II_LANG_PYTHON = (
    Path(os.environ.get("XDG_DATA_HOME") or (Path.home() / ".local/share"))
    / "ii-language/venv/bin/python"
)
CRED_KEY_FILE = Path.home() / ".config/illogical-impulse/credentials/gemini.key"
GEMINI_CLI_CONFIG = Path.home() / ".config/gemini-api/config.yaml"

_CACHED_KEY: str | None = None


def resolve_gemini_api_key(use_cache: bool = True) -> str:
    """Return the configured Gemini API key, or '' if unavailable."""
    global _CACHED_KEY
    if use_cache and _CACHED_KEY is not None:
        return _CACHED_KEY

    for env_name in ("GEMINI_API_KEY", "GOOGLE_API_KEY"):
        val = (os.environ.get(env_name) or "").strip()
        if len(val) >= 20:
            _CACHED_KEY = val
            return val

    try:
        if CRED_KEY_FILE.is_file():
            val = CRED_KEY_FILE.read_text(encoding="utf-8").strip()
            if len(val) >= 20:
                _CACHED_KEY = val
                return val
    except OSError:
        pass

    try:
        res = subprocess.run(
            ["secret-tool", "lookup", "application", "illogical-impulse"],
            capture_output=True,
            text=True,
            timeout=2.0,
            check=False,
        )
        if res.returncode == 0 and res.stdout.strip():
            payload = json.loads(res.stdout)
            val = str(((payload.get("apiKeys") or {}).get("gemini")) or "").strip()
            if len(val) >= 20:
                _CACHED_KEY = val
                return val
    except Exception:
        pass

    try:
        if GEMINI_CLI_CONFIG.is_file():
            raw = GEMINI_CLI_CONFIG.read_text(encoding="utf-8")
            m = re.search(r"(?m)^\s*api[_-]?key\s*:\s*['\"]?([A-Za-z0-9_-]{20,})['\"]?\s*$", raw)
            if m:
                _CACHED_KEY = m.group(1).strip()
                return _CACHED_KEY
    except OSError:
        pass

    _CACHED_KEY = ""
    return ""

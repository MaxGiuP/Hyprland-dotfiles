#!/usr/bin/env python3
"""Secure Gemini API key resolver, status inspector, and keyring writer for Quick Agent.

Resolves GEMINI_API_KEY in order without ever logging or exposing raw secret values:
1. GEMINI_API_KEY / GOOGLE_API_KEY environment variables
2. ~/.config/illogical-impulse/credentials/gemini.key (mode 0600)
3. OS Keyring (`secret-tool lookup application illogical-impulse` -> `.apiKeys.gemini`)
4. ~/.config/gemini-api/config.yaml (gemini-api CLI config)
"""

from __future__ import annotations

import argparse
import json
import os
from pathlib import Path
import re
import subprocess
import sys

II_LANG_PYTHON = (
    Path(os.environ.get("XDG_DATA_HOME") or (Path.home() / ".local/share"))
    / "ii-language/venv/bin/python"
)
CRED_KEY_FILE = Path.home() / ".config/illogical-impulse/credentials/gemini.key"
GEMINI_CLI_CONFIG = Path.home() / ".config/gemini-api/config.yaml"

_CACHED_KEY: str | None = None
_CACHED_SOURCE: str = ""


def mask_api_key(key: str) -> str:
    cleaned = (key or "").strip()
    if len(cleaned) < 12:
        return ""
    return f"{cleaned[:4]}••••••••{cleaned[-4:]}"


def resolve_gemini_api_key_with_source(use_cache: bool = True) -> tuple[str, str]:
    """Return (api_key, source_name) or ('', '')."""
    global _CACHED_KEY, _CACHED_SOURCE
    if use_cache and _CACHED_KEY is not None:
        return _CACHED_KEY, _CACHED_SOURCE

    for env_name in ("GEMINI_API_KEY", "GOOGLE_API_KEY"):
        val = (os.environ.get(env_name) or "").strip()
        if len(val) >= 20:
            _CACHED_KEY, _CACHED_SOURCE = val, "env"
            return val, "env"

    try:
        if CRED_KEY_FILE.is_file():
            val = CRED_KEY_FILE.read_text(encoding="utf-8").strip()
            if len(val) >= 20:
                _CACHED_KEY, _CACHED_SOURCE = val, "credentials_file"
                return val, "credentials_file"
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
                _CACHED_KEY, _CACHED_SOURCE = val, "keyring"
                return val, "keyring"
    except Exception:
        pass

    try:
        if GEMINI_CLI_CONFIG.is_file():
            raw = GEMINI_CLI_CONFIG.read_text(encoding="utf-8")
            m = re.search(r"(?m)^\s*api[_-]?key\s*:\s*['\"]?([A-Za-z0-9_-]{20,})['\"]?\s*$", raw)
            if m:
                _CACHED_KEY, _CACHED_SOURCE = m.group(1).strip(), "gemini_cli"
                return _CACHED_KEY, _CACHED_SOURCE
    except OSError:
        pass

    _CACHED_KEY, _CACHED_SOURCE = "", ""
    return "", ""


def resolve_gemini_api_key(use_cache: bool = True) -> str:
    """Return the configured Gemini API key, or '' if unavailable."""
    key, _ = resolve_gemini_api_key_with_source(use_cache=use_cache)
    return key


def save_gemini_api_key(new_key: str) -> dict[str, object]:
    """Store a Gemini API key into the illogical-impulse OS keyring (with 0600 file fallback)."""
    global _CACHED_KEY, _CACHED_SOURCE
    cleaned = (new_key or "").strip()
    if len(cleaned) < 20:
        return {"ok": False, "error": "API key looks too short."}

    stored_source = ""
    try:
        existing: dict[str, object] = {}
        res = subprocess.run(
            ["secret-tool", "lookup", "application", "illogical-impulse"],
            capture_output=True,
            text=True,
            timeout=2.0,
            check=False,
        )
        if res.returncode == 0 and res.stdout.strip():
            parsed = json.loads(res.stdout)
            if isinstance(parsed, dict):
                existing = parsed
        api_keys = existing.get("apiKeys")
        if not isinstance(api_keys, dict):
            api_keys = {}
        api_keys["gemini"] = cleaned
        existing["apiKeys"] = api_keys
        store = subprocess.run(
            [
                "secret-tool",
                "store",
                "--label=illogical-impulse Safe Storage",
                "application",
                "illogical-impulse",
                "explanation",
                "For storing API keys and other sensitive information",
            ],
            input=json.dumps(existing, ensure_ascii=False),
            capture_output=True,
            text=True,
            timeout=3.0,
            check=False,
        )
        if store.returncode == 0:
            stored_source = "keyring"
    except Exception:
        pass

    if not stored_source:
        try:
            CRED_KEY_FILE.parent.mkdir(parents=True, exist_ok=True)
            CRED_KEY_FILE.write_text(cleaned + "\n", encoding="utf-8")
            os.chmod(CRED_KEY_FILE, 0o600)
            stored_source = "credentials_file"
        except OSError as exc:
            return {"ok": False, "error": str(exc)}
    else:
        # Remove file override if keyring succeeded so keyring remains single source of truth
        try:
            if CRED_KEY_FILE.is_file():
                CRED_KEY_FILE.unlink()
        except OSError:
            pass

    _CACHED_KEY, _CACHED_SOURCE = cleaned, stored_source
    return {
        "ok": True,
        "configured": True,
        "masked": mask_api_key(cleaned),
        "source": stored_source,
    }


def main() -> int:
    parser = argparse.ArgumentParser(description="Gemini API credential status & keyring helper")
    parser.add_argument("--status", action="store_true", help="Print masked key status JSON")
    parser.add_argument("--set-key-stdin", action="store_true", help="Read new API key from stdin and store securely")
    args = parser.parse_args()

    if args.set_key_stdin:
        incoming = sys.stdin.read().strip()
        out = save_gemini_api_key(incoming)
        sys.stdout.write(json.dumps(out, ensure_ascii=False) + "\n")
        return 0 if out.get("ok") else 1

    key, source = resolve_gemini_api_key_with_source(use_cache=False)
    sys.stdout.write(
        json.dumps(
            {
                "configured": bool(key),
                "masked": mask_api_key(key) if key else "",
                "source": source,
            },
            ensure_ascii=False,
        )
        + "\n"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

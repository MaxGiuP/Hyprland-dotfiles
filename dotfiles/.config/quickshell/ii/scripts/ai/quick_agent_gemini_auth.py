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
import time
import urllib.error
import urllib.request

II_LANG_PYTHON = (
    Path(os.environ.get("XDG_DATA_HOME") or (Path.home() / ".local/share"))
    / "ii-language/venv/bin/python"
)
CRED_KEY_FILE = Path.home() / ".config/illogical-impulse/credentials/gemini.key"
GEMINI_CLI_CONFIG = Path.home() / ".config/gemini-api/config.yaml"
STATE_DIR = Path(os.environ.get("XDG_STATE_HOME") or (Path.home() / ".local/state")) / "quickshell/user/quick-agent"
TIER_CACHE_FILE = STATE_DIR / "gemini_tier_cache.json"
COOLDOWN_FILE = STATE_DIR / ".gemini_api_cooldown"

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
        res2 = subprocess.run(
            ["secret-tool", "lookup", "service", "gemini-api", "username", "api-key"],
            capture_output=True,
            text=True,
            timeout=2.0,
            check=False,
        )
        if res2.returncode == 0 and len(res2.stdout.strip()) >= 20:
            val = res2.stdout.strip()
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
            subprocess.run(
                [
                    "secret-tool",
                    "store",
                    "--label=gemini-api",
                    "service",
                    "gemini-api",
                    "username",
                    "api-key",
                ],
                input=cleaned,
                capture_output=True,
                text=True,
                timeout=2.0,
                check=False,
            )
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
    try:
        if COOLDOWN_FILE.is_file():
            COOLDOWN_FILE.unlink()
    except OSError:
        pass
    tier = probe_gemini_api_tier(api_key=cleaned, force=True)
    return {
        "ok": True,
        "configured": True,
        "masked": mask_api_key(cleaned),
        "source": stored_source,
        "tier": tier,
    }


def get_cached_gemini_api_tier() -> str:
    """Return cached tier ('paid' | 'free' | 'unknown') for the active API key without network calls."""
    key = resolve_gemini_api_key(use_cache=True)
    if not key:
        return "unconfigured"
    masked = mask_api_key(key)
    try:
        if TIER_CACHE_FILE.is_file():
            data = json.loads(TIER_CACHE_FILE.read_text(encoding="utf-8"))
            if data.get("masked") == masked and data.get("tier") in ("paid", "free"):
                return str(data["tier"])
    except Exception:
        pass
    return "unknown"


def probe_gemini_api_tier(api_key: str = "", force: bool = False) -> str:
    """Probe whether the active Gemini API key has Paid/Ultra credits active ('paid') vs Free Tier ('free').

    Uses a 1-token `gemini-4-neon` Interactions request (`store=False`): Free Tier keys have
    `limit: 0` on `gemini-4-neon`, while keys backed by claimed Google AI Ultra / Cloud Billing
    credits succeed immediately.
    """
    key = (api_key or resolve_gemini_api_key(use_cache=not force)).strip()
    if not key:
        return "unconfigured"
    masked = mask_api_key(key)

    if not force:
        try:
            if TIER_CACHE_FILE.is_file():
                data = json.loads(TIER_CACHE_FILE.read_text(encoding="utf-8"))
                age = time.time() - float(data.get("checkedAt") or 0)
                cached_tier = str(data.get("tier") or "")
                ttl = 600.0 if cached_tier == "paid" else 30.0
                if data.get("masked") == masked and cached_tier in ("paid", "free") and age < ttl:
                    return cached_tier
        except Exception:
            pass

    url = "https://generativelanguage.googleapis.com/v1beta/interactions"
    payload = json.dumps({
        "model": "gemini-4-neon",
        "input": "OK",
        "store": False,
        "generation_config": {"max_output_tokens": 2, "thinking_level": "minimal"},
    }).encode("utf-8")
    req = urllib.request.Request(
        url,
        data=payload,
        headers={
            "Content-Type": "application/json",
            "x-goog-api-key": key,
        },
        method="POST",
    )
    detected = "unknown"
    try:
        with urllib.request.urlopen(req, timeout=4.5) as resp:
            if 200 <= resp.status < 300:
                detected = "paid"
    except urllib.error.HTTPError as exc:
        body = ""
        try:
            body = exc.read().decode("utf-8", errors="replace").lower()
        except Exception:
            pass
        if exc.code == 429 and ("limit: 0" in body or "free_tier" in body or "exceeded your current quota" in body):
            detected = "free"
        elif exc.code == 429:
            # Transient RPM cap on an enabled model (non-zero limit) -> still paid tier
            detected = "paid" if "limit: 0" not in body else "free"
        elif exc.code in (400, 401, 403):
            detected = "free"
    except Exception:
        return get_cached_gemini_api_tier()

    if detected in ("paid", "free"):
        try:
            STATE_DIR.mkdir(parents=True, exist_ok=True)
            TIER_CACHE_FILE.write_text(
                json.dumps({"masked": masked, "tier": detected, "checkedAt": time.time()}, ensure_ascii=False),
                encoding="utf-8",
            )
            if detected == "paid" and COOLDOWN_FILE.is_file():
                COOLDOWN_FILE.unlink()
        except Exception:
            pass
    return detected


def main() -> int:
    parser = argparse.ArgumentParser(description="Gemini API credential status & keyring helper")
    parser.add_argument("--status", action="store_true", help="Print masked key status JSON")
    parser.add_argument("--probe-tier", action="store_true", help="Live-probe Paid/Ultra vs Free API tier")
    parser.add_argument("--set-key-stdin", action="store_true", help="Read new API key from stdin and store securely")
    args = parser.parse_args()

    if args.set_key_stdin:
        incoming = sys.stdin.read().strip()
        out = save_gemini_api_key(incoming)
        sys.stdout.write(json.dumps(out, ensure_ascii=False) + "\n")
        return 0 if out.get("ok") else 1

    key, source = resolve_gemini_api_key_with_source(use_cache=False)
    if not key:
        tier = "unconfigured"
    elif args.probe_tier:
        tier = probe_gemini_api_tier(api_key=key, force=True)
    else:
        tier = get_cached_gemini_api_tier()
        if tier == "unknown":
            tier = probe_gemini_api_tier(api_key=key, force=False)
    sys.stdout.write(
        json.dumps(
            {
                "configured": bool(key),
                "masked": mask_api_key(key) if key else "",
                "source": source,
                "tier": tier,
            },
            ensure_ascii=False,
        )
        + "\n"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

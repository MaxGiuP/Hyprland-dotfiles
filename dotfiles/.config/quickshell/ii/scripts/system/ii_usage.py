#!/usr/bin/env python3
"""Zero-daemon full-desktop usage telemetry, feature catalog, workflow graph, and recommendations."""

from __future__ import annotations

import argparse
from datetime import datetime, timedelta
import fcntl
import json
import math
import os
from pathlib import Path
import re
import sqlite3
import subprocess
import sys
import time
from typing import Any

SCHEMA_VERSION = "1"
MAX_SPOOL_BYTES = 2 * 1024 * 1024
MOD_ORDER = ("SUPER", "CTRL", "ALT", "SHIFT")
MOD_ALIASES = {
    "SUPER": "SUPER",
    "META": "SUPER",
    "WIN": "SUPER",
    "CTRL": "CTRL",
    "CONTROL": "CTRL",
    "ALT": "ALT",
    "SHIFT": "SHIFT",
}

SAFETY_UNIT_PREFIXES = (
    "quickshell",
    "ii-recovery",
    "ii-volume-backup",
    "ii-nvme-health",
    "ii-storage-check",
    "ii-events",
    "ii-usage",
    "ii-settingsd",
    "ii-clipboard-capture",
    "bt-audio-guard",
    "pipewire",
    "wireplumber",
    "on-resume",
    "udiskie",
    "pulseaudio",
)

CORE_SURFACES = (
    ("surface:sidebarLeft", "Left sidebar", "interactive", True, "dock_to_left"),
    ("surface:sidebarRight", "Right sidebar", "interactive", True, "dock_to_right"),
    ("surface:overlay", "Overlay workspace", "interactive", True, "layers"),
    ("surface:overview", "Overview & search", "interactive", True, "search"),
    ("surface:launchpad", "App drawer / Launchpad", "interactive", True, "apps"),
    ("surface:mediaControls", "Media controls", "interactive", True, "music_note"),
    ("surface:cheatsheet", "Shortcut cheatsheet", "interactive", True, "keyboard"),
    ("surface:wallpaperSelector", "Wallpaper selector", "interactive", True, "wallpaper"),
    ("surface:regionSelector", "Region selector / Snip", "interactive", True, "screenshot_region"),
    ("surface:osk", "On-screen keyboard", "interactive", True, "keyboard_alt"),
    ("surface:layoutSwitcher", "Layout switcher", "interactive", True, "view_quilt"),
    ("surface:liveCaptions", "Live captions", "interactive", True, "subtitles"),
    ("surface:lock", "Lock screen", "safety", True, "lock"),
    ("surface:session", "Session power screen", "safety", True, "power_settings_new"),
    ("surface:polkit", "Polkit authentication", "safety", True, "shield_lock"),
)

SIDEBAR_LEFT_ITEMS = (
    ("sidebar_left:agent", "Agent Desk", "interactive", True, "auto_awesome"),
    ("sidebar_left:today", "Today dashboard", "interactive", True, "today"),
    ("sidebar_left:tasks", "Tasks & agenda", "interactive", True, "checklist"),
    ("sidebar_left:tools", "Tools hub", "interactive", True, "grid_view"),
    ("sidebar_left:calculator", "Sidebar calculator", "interactive", True, "calculate"),
    ("sidebar_left:practice", "German practice", "interactive", True, "school"),
    ("sidebar_left:kde-connect", "Phone Link panel", "interactive", True, "phonelink"),
    ("sidebar_left:finance", "Finance & IBKR", "interactive", True, "currency_exchange"),
    ("sidebar_left:recall", "Screen recall", "interactive", True, "history_edu"),
    ("sidebar_left:translator", "Translator", "interactive", False, "translate"),
)

TODAY_WIDGETS = (
    ("today_widget:weather", "Weather card", "glanceable", True, "weather_mix"),
    ("today_widget:news", "News headlines card", "glanceable", True, "newspaper"),
    ("today_widget:markets", "Markets watchlist card", "glanceable", False, "show_chart"),
)

SIDEBAR_RIGHT_ITEMS = (
    ("sidebar_right:calendar", "Calendar widget", "interactive", True, "calendar_month"),
    ("sidebar_right:events", "Events hub", "interactive", True, "dashboard"),
    ("sidebar_right:todo", "To-Do widget", "interactive", True, "done_outline"),
    ("sidebar_right:timer", "Pomodoro / timer", "interactive", True, "schedule"),
    ("sidebar_right:wifi", "Wi-Fi dialog", "interactive", True, "wifi"),
    ("sidebar_right:bluetooth", "Bluetooth dialog", "interactive", True, "bluetooth"),
    ("sidebar_right:outputs", "Audio output dialog", "interactive", True, "speaker"),
    ("sidebar_right:inputs", "Audio input dialog", "interactive", True, "mic"),
    ("sidebar_right:nightlight", "Night light dialog", "interactive", True, "routine"),
)

BAR_GLANCEABLE = {"clock", "battery", "workspaces", "activeWindow", "resources", "weather", "keyboard"}
BAR_LABELS = {
    "sidebar": "Sidebar button",
    "media": "Media module",
    "activeWindow": "Active window title",
    "resources": "Resource monitor",
    "workspaces": "Workspace strip",
    "utilities": "Utilities menu",
    "battery": "Battery indicator",
    "clock": "Clock",
    "weather": "Weather pill",
    "tray": "System tray",
    "network": "Network indicator",
    "volume": "Volume indicator",
    "notifications": "Notifications bell",
    "keyboard": "Keyboard layout",
}

SETTINGS_PAGE_FOR_CATEGORY = {
    "surface": ("personalisation", 0),
    "sidebar_left": ("sidebar-widgets", 0),
    "today_widget": ("sidebar-widgets", 0),
    "sidebar_right": ("personalisation", 0),
    "overlay": ("gaming", 2),
    "bar": ("bar-layout", 0),
    "keybind": ("hyprland", 1),
    "settings": ("home", -1),
    "service": ("system-tools", 0),
}

SERVICE_FEATURE_LINKS = {
    "phonelink": "sidebar_left:kde-connect",
    "phonelinkd": "sidebar_left:kde-connect",
    "phonelinkctl": "sidebar_left:kde-connect",
    "tv-home": "app:tv-home",
    "tv-mode-daemon": "app:tv-home",
    "tv-scene-enforcer": "app:tv-home",
    "soggiorno-cast-bridge": "app:brave-browser",
    "skyrimnet-inference": "app:steam_app_489830",
    "skyrim-qa-watch": "app:steam_app_489830",
    "game-qa-watch": "overlay:gaming",
    "skyrim-npc-appearance-audit": "app:steam_app_489830",
}

CONTROL_RE = re.compile(r"[\x00-\x1f\x7f-\x9f]+")
SAFE_ID_RE = re.compile(r"[^a-zA-Z0-9._:+/\- ]+")
DISPLAY_ONLY_KEYBIND_RE = re.compile(r"(?:←|→|↑|↓|\bHash\b|\bScroll\b|/)")


def get_config_home() -> Path:
    return Path(os.environ.get("XDG_CONFIG_HOME") or (Path.home() / ".config"))


def get_state_home() -> Path:
    return Path(os.environ.get("XDG_STATE_HOME") or (Path.home() / ".local" / "state"))


def get_state_dir() -> Path:
    override = os.environ.get("II_USAGE_STATE_DIR", "").strip()
    if override:
        return Path(override)
    return get_state_home() / "ii-usage"


def ensure_state_dir(state_dir: Path) -> Path:
    os.umask(0o077)
    state_dir.mkdir(parents=True, exist_ok=True, mode=0o700)
    try:
        os.chmod(state_dir, 0o700)
    except OSError:
        pass
    return state_dir


def get_db_path(state_dir: Path) -> Path:
    return state_dir / "usage.db"


def get_shell_root() -> Path:
    override = os.environ.get("II_SHELL_ROOT", "").strip()
    if override:
        return Path(override)
    return get_config_home() / "quickshell" / "ii"


def get_shell_config_path() -> Path:
    override = os.environ.get("II_CONFIG_JSON", "").strip()
    if override:
        return Path(override)
    return get_config_home() / "illogical-impulse" / "config.json"


def get_states_json_path() -> Path:
    override = os.environ.get("II_STATES_JSON", "").strip()
    if override:
        return Path(override)
    return get_state_home() / "quickshell" / "states.json"


def get_hypr_keybinds_path() -> Path:
    override = os.environ.get("II_HYPR_KEYBINDS", "").strip()
    if override:
        return Path(override)
    return get_config_home() / "hypr" / "hyprland" / "keybinds.lua"


def get_systemd_user_dir() -> Path:
    override = os.environ.get("II_SYSTEMD_USER_DIR", "").strip()
    if override:
        return Path(override)
    return get_config_home() / "systemd" / "user"


def sanitize_app_class(raw: Any) -> str:
    if raw is None:
        return ""
    text = str(raw).strip().lower()
    text = CONTROL_RE.sub("", text)
    text = text.removesuffix(".desktop")
    text = SAFE_ID_RE.sub("", text).strip()
    if len(text) > 80:
        text = text[:80].strip()
    return text


def sanitize_feature_id(raw: Any) -> str:
    if raw is None:
        return ""
    text = str(raw).strip()
    text = CONTROL_RE.sub("", text)
    if text.startswith("app:"):
        slug = sanitize_app_class(text[4:])
        return f"app:{slug}" if slug else ""
    if text.startswith("keybind:"):
        norm = normalize_keyspec(text[8:])
        return f"keybind:{norm}" if norm else ""
    text = SAFE_ID_RE.sub("", text).strip()
    return text[:120]


def normalize_keyspec(spec: Any, key_override: Any = None) -> str:
    if spec is None:
        return ""
    raw = str(spec).strip()
    if key_override is not None:
        mods_part = raw
        key_part = str(key_override).strip()
        raw_parts = [p.strip() for p in re.split(r"[+\s]+", mods_part) if p.strip()]
    else:
        if "+" in raw:
            tokens = [p.strip() for p in raw.split("+") if p.strip()]
        else:
            tokens = [p.strip() for p in raw.split() if p.strip()]
        if not tokens:
            return ""
        raw_parts = tokens[:-1]
        key_part = tokens[-1]

    key_part = CONTROL_RE.sub("", key_part).strip()
    if not key_part:
        return ""
    key_norm = key_part.upper()

    mods_set: set[str] = set()
    for part in raw_parts:
        up = part.upper()
        mapped = MOD_ALIASES.get(up)
        if mapped:
            mods_set.add(mapped)
        elif up:
            mods_set.add(up)

    ordered_mods = [m for m in MOD_ORDER if m in mods_set]
    extra_mods = sorted(m for m in mods_set if m not in MOD_ORDER)
    all_mods = ordered_mods + extra_mods
    if not all_mods:
        return key_norm
    return " + ".join(all_mods + [key_norm])


def ts_to_day_hour(ts: float | None = None) -> tuple[str, int, float]:
    val = float(ts) if ts is not None and math.isfinite(float(ts)) and float(ts) > 0 else time.time()
    dt = datetime.fromtimestamp(val).astimezone()
    return dt.strftime("%Y-%m-%d"), dt.hour, val


def open_db(state_dir: Path) -> sqlite3.Connection:
    ensure_state_dir(state_dir)
    db_path = get_db_path(state_dir)
    conn = sqlite3.connect(str(db_path), timeout=3.0)
    conn.row_factory = sqlite3.Row
    try:
        os.chmod(db_path, 0o600)
    except OSError:
        pass
    conn.execute("PRAGMA journal_mode=WAL")
    conn.execute("PRAGMA synchronous=NORMAL")
    conn.execute("PRAGMA busy_timeout=3000")
    conn.executescript(
        """
        CREATE TABLE IF NOT EXISTS meta (
            key TEXT PRIMARY KEY,
            value TEXT NOT NULL
        );
        CREATE TABLE IF NOT EXISTS daily_features (
            day TEXT NOT NULL,
            feature_id TEXT NOT NULL,
            category TEXT NOT NULL,
            action_count INTEGER NOT NULL DEFAULT 0,
            exposure_count INTEGER NOT NULL DEFAULT 0,
            dwell_sec REAL NOT NULL DEFAULT 0.0,
            keybind_count INTEGER NOT NULL DEFAULT 0,
            mouse_count INTEGER NOT NULL DEFAULT 0,
            last_ts REAL NOT NULL DEFAULT 0.0,
            PRIMARY KEY (day, feature_id)
        );
        CREATE TABLE IF NOT EXISTS daily_transitions (
            day TEXT NOT NULL,
            src_id TEXT NOT NULL,
            dst_id TEXT NOT NULL,
            kind TEXT NOT NULL,
            count INTEGER NOT NULL DEFAULT 0,
            PRIMARY KEY (day, src_id, dst_id, kind)
        );
        CREATE TABLE IF NOT EXISTS daily_hourly (
            day TEXT NOT NULL,
            hour INTEGER NOT NULL,
            active_sec REAL NOT NULL DEFAULT 0.0,
            actions INTEGER NOT NULL DEFAULT 0,
            PRIMARY KEY (day, hour)
        );
        CREATE TABLE IF NOT EXISTS daily_notifications (
            day TEXT NOT NULL,
            app_name TEXT NOT NULL,
            shown INTEGER NOT NULL DEFAULT 0,
            activated INTEGER NOT NULL DEFAULT 0,
            dismissed INTEGER NOT NULL DEFAULT 0,
            expired INTEGER NOT NULL DEFAULT 0,
            PRIMARY KEY (day, app_name)
        );
        CREATE TABLE IF NOT EXISTS feature_overrides (
            feature_id TEXT PRIMARY KEY,
            status TEXT NOT NULL,
            note TEXT NOT NULL DEFAULT '',
            updated_ts REAL NOT NULL DEFAULT 0.0
        );
        """
    )
    now_str = str(int(time.time()))
    conn.execute("INSERT OR IGNORE INTO meta (key, value) VALUES ('schema_version', ?)", (SCHEMA_VERSION,))
    conn.execute("INSERT OR IGNORE INTO meta (key, value) VALUES ('first_seen_ts', ?)", (now_str,))
    conn.execute("INSERT OR IGNORE INTO meta (key, value) VALUES ('last_ingest_ts', '0')")
    conn.execute("INSERT OR IGNORE INTO meta (key, value) VALUES ('paused', '0')")
    conn.commit()
    return conn


def acquire_lock(state_dir: Path):
    ensure_state_dir(state_dir)
    lock_path = state_dir / ".lock"
    fh = open(lock_path, "a+", encoding="utf-8")
    try:
        os.chmod(lock_path, 0o600)
    except OSError:
        pass
    fcntl.flock(fh.fileno(), fcntl.LOCK_EX)
    return fh


def get_meta(conn: sqlite3.Connection, key: str, default: str = "") -> str:
    row = conn.execute("SELECT value FROM meta WHERE key = ?", (key,)).fetchone()
    return str(row["value"]) if row else default


def set_meta(conn: sqlite3.Connection, key: str, value: str) -> None:
    conn.execute(
        "INSERT INTO meta (key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value",
        (key, str(value)),
    )


def is_paused(conn: sqlite3.Connection) -> bool:
    return get_meta(conn, "paused", "0") == "1"


def upsert_feature(
    conn: sqlite3.Connection,
    day: str,
    feature_id: str,
    category: str,
    action: int = 0,
    exposure: int = 0,
    dwell: float = 0.0,
    keybind: int = 0,
    mouse: int = 0,
    last_ts: float = 0.0,
) -> None:
    fid = sanitize_feature_id(feature_id)
    if not fid:
        return
    cat = re.sub(r"[^a-zA-Z0-9_\-]", "", str(category or "other")) or "other"
    act = max(0, int(action))
    exp = max(0, int(exposure))
    dw = max(0.0, float(dwell)) if math.isfinite(float(dwell)) else 0.0
    kb = max(0, int(keybind))
    ms = max(0, int(mouse))
    ts = max(0.0, float(last_ts)) if math.isfinite(float(last_ts)) else 0.0
    if act == 0 and exp == 0 and dw == 0.0 and kb == 0 and ms == 0:
        return
    conn.execute(
        """
        INSERT INTO daily_features (day, feature_id, category, action_count, exposure_count, dwell_sec, keybind_count, mouse_count, last_ts)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(day, feature_id) DO UPDATE SET
            category = CASE WHEN excluded.category != '' THEN excluded.category ELSE daily_features.category END,
            action_count = daily_features.action_count + excluded.action_count,
            exposure_count = daily_features.exposure_count + excluded.exposure_count,
            dwell_sec = daily_features.dwell_sec + excluded.dwell_sec,
            keybind_count = daily_features.keybind_count + excluded.keybind_count,
            mouse_count = daily_features.mouse_count + excluded.mouse_count,
            last_ts = MAX(daily_features.last_ts, excluded.last_ts)
        """,
        (day, fid, cat, act, exp, dw, kb, ms, ts),
    )


def upsert_transition(conn: sqlite3.Connection, day: str, src_id: str, dst_id: str, kind: str, count: int = 1) -> None:
    src = sanitize_feature_id(src_id)
    dst = sanitize_feature_id(dst_id)
    cnt = max(0, int(count))
    if not src or not dst or src == dst or cnt == 0:
        return
    k = re.sub(r"[^a-zA-Z0-9_\-]", "", str(kind or "focus")) or "focus"
    conn.execute(
        """
        INSERT INTO daily_transitions (day, src_id, dst_id, kind, count)
        VALUES (?, ?, ?, ?, ?)
        ON CONFLICT(day, src_id, dst_id, kind) DO UPDATE SET
            count = daily_transitions.count + excluded.count
        """,
        (day, src, dst, k, cnt),
    )


def upsert_hourly(conn: sqlite3.Connection, day: str, hour: int, active_sec: float = 0.0, actions: int = 0) -> None:
    hr = max(0, min(23, int(hour)))
    sec = max(0.0, float(active_sec)) if math.isfinite(float(active_sec)) else 0.0
    act = max(0, int(actions))
    if sec == 0.0 and act == 0:
        return
    conn.execute(
        """
        INSERT INTO daily_hourly (day, hour, active_sec, actions)
        VALUES (?, ?, ?, ?)
        ON CONFLICT(day, hour) DO UPDATE SET
            active_sec = daily_hourly.active_sec + excluded.active_sec,
            actions = daily_hourly.actions + excluded.actions
        """,
        (day, hr, sec, act),
    )


def upsert_notification(
    conn: sqlite3.Connection,
    day: str,
    app_name: str,
    shown: int = 0,
    activated: int = 0,
    dismissed: int = 0,
    expired: int = 0,
) -> None:
    name = CONTROL_RE.sub("", str(app_name or "")).strip()[:80]
    if not name:
        return
    sh = max(0, int(shown))
    ac = max(0, int(activated))
    di = max(0, int(dismissed))
    ex = max(0, int(expired))
    if sh == 0 and ac == 0 and di == 0 and ex == 0:
        return
    conn.execute(
        """
        INSERT INTO daily_notifications (day, app_name, shown, activated, dismissed, expired)
        VALUES (?, ?, ?, ?, ?, ?)
        ON CONFLICT(day, app_name) DO UPDATE SET
            shown = daily_notifications.shown + excluded.shown,
            activated = daily_notifications.activated + excluded.activated,
            dismissed = daily_notifications.dismissed + excluded.dismissed,
            expired = daily_notifications.expired + excluded.expired
        """,
        (day, name, sh, ac, di, ex),
    )


def apply_payload(conn: sqlite3.Connection, payload: dict[str, Any]) -> dict[str, int]:
    counts = {"features": 0, "transitions": 0, "hourly": 0, "notifications": 0}
    if not isinstance(payload, dict):
        return counts
    if is_paused(conn):
        return counts

    base_day, base_hour, base_ts = ts_to_day_hour(payload.get("ts"))

    features = payload.get("features")
    if isinstance(features, list):
        for item in features:
            if not isinstance(item, dict):
                continue
            fid = item.get("feature_id") or item.get("id") or ""
            cat = item.get("category") or (str(fid).split(":", 1)[0] if ":" in str(fid) else "other")
            day, _, ts = ts_to_day_hour(item.get("ts") or base_ts)
            upsert_feature(
                conn,
                day=str(item.get("day") or day),
                feature_id=str(fid),
                category=str(cat),
                action=int(item.get("action") or item.get("action_count") or 0),
                exposure=int(item.get("exposure") or item.get("exposure_count") or 0),
                dwell=float(item.get("dwell") or item.get("dwell_sec") or 0.0),
                keybind=int(item.get("keybind") or item.get("keybind_count") or 0),
                mouse=int(item.get("mouse") or item.get("mouse_count") or 0),
                last_ts=float(item.get("last_ts") or ts),
            )
            counts["features"] += 1
    elif isinstance(features, dict):
        for fid, item in features.items():
            if not isinstance(item, dict):
                continue
            cat = item.get("category") or (str(fid).split(":", 1)[0] if ":" in str(fid) else "other")
            day, _, ts = ts_to_day_hour(item.get("ts") or base_ts)
            upsert_feature(
                conn,
                day=str(item.get("day") or day),
                feature_id=str(fid),
                category=str(cat),
                action=int(item.get("action") or item.get("action_count") or 0),
                exposure=int(item.get("exposure") or item.get("exposure_count") or 0),
                dwell=float(item.get("dwell") or item.get("dwell_sec") or 0.0),
                keybind=int(item.get("keybind") or item.get("keybind_count") or 0),
                mouse=int(item.get("mouse") or item.get("mouse_count") or 0),
                last_ts=float(item.get("last_ts") or ts),
            )
            counts["features"] += 1

    transitions = payload.get("transitions")
    if isinstance(transitions, list):
        for item in transitions:
            if not isinstance(item, dict):
                continue
            day = str(item.get("day") or base_day)
            upsert_transition(
                conn,
                day=day,
                src_id=str(item.get("src") or item.get("src_id") or ""),
                dst_id=str(item.get("dst") or item.get("dst_id") or ""),
                kind=str(item.get("kind") or "focus"),
                count=int(item.get("count") or 1),
            )
            counts["transitions"] += 1

    hourly = payload.get("hourly")
    if isinstance(hourly, list):
        for item in hourly:
            if not isinstance(item, dict):
                continue
            day = str(item.get("day") or base_day)
            hour = int(item.get("hour") if item.get("hour") is not None else base_hour)
            upsert_hourly(
                conn,
                day=day,
                hour=hour,
                active_sec=float(item.get("active_sec") or 0.0),
                actions=int(item.get("actions") or 0),
            )
            counts["hourly"] += 1

    notifications = payload.get("notifications")
    if isinstance(notifications, list):
        for item in notifications:
            if not isinstance(item, dict):
                continue
            day = str(item.get("day") or base_day)
            upsert_notification(
                conn,
                day=day,
                app_name=str(item.get("app_name") or item.get("app") or ""),
                shown=int(item.get("shown") or 0),
                activated=int(item.get("activated") or 0),
                dismissed=int(item.get("dismissed") or 0),
                expired=int(item.get("expired") or 0),
            )
            counts["notifications"] += 1
    elif isinstance(notifications, dict):
        for app_name, item in notifications.items():
            if not isinstance(item, dict):
                continue
            day = str(item.get("day") or base_day)
            upsert_notification(
                conn,
                day=day,
                app_name=str(app_name),
                shown=int(item.get("shown") or 0),
                activated=int(item.get("activated") or 0),
                dismissed=int(item.get("dismissed") or 0),
                expired=int(item.get("expired") or 0),
            )
            counts["notifications"] += 1

    set_meta(conn, "last_ingest_ts", str(int(time.time())))
    return counts


def _drain_spool_file(path: Path) -> list[str]:
    if not path.exists():
        return []
    try:
        if path.stat().st_size == 0:
            return []
    except OSError:
        return []
    draining = path.with_name(path.name + ".draining")
    try:
        os.replace(path, draining)
    except OSError:
        return []
    lines: list[str] = []
    try:
        with open(draining, "r", encoding="utf-8", errors="replace") as fh:
            lines = fh.readlines()
    except OSError:
        lines = []
    try:
        draining.unlink(missing_ok=True)
    except OSError:
        pass
    return lines


def ingest_spools(state_dir: Path, conn: sqlite3.Connection | None = None) -> dict[str, int]:
    """Atomically drain keybinds.jsonl and shell_events.jsonl into SQLite."""
    stats = {"keybinds": 0, "shell_events": 0, "discarded": 0}
    with acquire_lock(state_dir):
        owns_conn = conn is None
        db = conn if conn is not None else open_db(state_dir)
        try:
            paused = is_paused(db)
            kb_lines: list[str] = []
            for name in ("keybinds.jsonl.1.draining", "keybinds.jsonl.draining", "keybinds.jsonl.1", "keybinds.jsonl"):
                p = state_dir / name
                if name.endswith(".draining"):
                    if p.exists():
                        try:
                            kb_lines.extend(p.read_text(encoding="utf-8", errors="replace").splitlines())
                            p.unlink(missing_ok=True)
                        except OSError:
                            pass
                else:
                    kb_lines.extend(_drain_spool_file(p))

            sh_lines: list[str] = []
            for name in (
                "shell_events.jsonl.1.draining",
                "shell_events.jsonl.draining",
                "shell_events.jsonl.1",
                "shell_events.jsonl",
            ):
                p = state_dir / name
                if name.endswith(".draining"):
                    if p.exists():
                        try:
                            sh_lines.extend(p.read_text(encoding="utf-8", errors="replace").splitlines())
                            p.unlink(missing_ok=True)
                        except OSError:
                            pass
                else:
                    sh_lines.extend(_drain_spool_file(p))

            if paused:
                stats["discarded"] = len(kb_lines) + len(sh_lines)
                return stats

            for raw_line in kb_lines:
                line = raw_line.strip()
                if not line:
                    continue
                try:
                    obj = json.loads(line)
                except json.JSONDecodeError:
                    continue
                if not isinstance(obj, dict):
                    continue
                spec = normalize_keyspec(obj.get("spec") or "")
                if not spec:
                    continue
                day, hour, ts = ts_to_day_hour(obj.get("ts"))
                upsert_feature(
                    db,
                    day=day,
                    feature_id=f"keybind:{spec}",
                    category="keybind",
                    action=1,
                    keybind=1,
                    last_ts=ts,
                )
                upsert_hourly(db, day=day, hour=hour, actions=1)
                stats["keybinds"] += 1

            for raw_line in sh_lines:
                line = raw_line.strip()
                if not line:
                    continue
                try:
                    obj = json.loads(line)
                except json.JSONDecodeError:
                    continue
                if not isinstance(obj, dict):
                    continue
                apply_payload(db, obj)
                stats["shell_events"] += 1

            if stats["keybinds"] or stats["shell_events"]:
                set_meta(db, "last_ingest_ts", str(int(time.time())))
            db.commit()
        finally:
            if owns_conn:
                db.close()
    return stats


def _load_json_file(path: Path) -> dict[str, Any]:
    if not path.exists():
        return {}
    try:
        data = json.loads(path.read_text(encoding="utf-8", errors="replace"))
        return data if isinstance(data, dict) else {}
    except (OSError, json.JSONDecodeError):
        return {}


def _map_keybind_target(dispatcher: str, params: str) -> tuple[str, str]:
    """Return (target_feature_id, role_override)."""
    disp = str(dispatcher or "").strip()
    prm = str(params or "").strip()
    low = prm.lower()

    if "lock_with_quickshell" in low or "lock_then_suspend" in low or "poweroff" in low:
        return "surface:lock", "safety"

    if disp == "global":
        global_map = {
            "quickshell:sidebarlefttoggle": "surface:sidebarLeft",
            "quickshell:sidebarlefttoggleextend": "surface:sidebarLeft",
            "quickshell:sidebarlefttoggledetach": "surface:sidebarLeft",
            "quickshell:sidebarlefttogglepin": "surface:sidebarLeft",
            "quickshell:sidebarrighttoggle": "surface:sidebarRight",
            "quickshell:sidebarrightopen": "surface:sidebarRight",
            "quickshell:sidebarrightclose": "surface:sidebarRight",
            "quickshell:overlaytoggle": "surface:overlay",
            "quickshell:mediacontrolstoggle": "surface:mediaControls",
            "quickshell:cheatsheettoggle": "surface:cheatsheet",
            "quickshell:osktoggle": "surface:osk",
            "quickshell:sessiontoggle": "surface:session",
            "quickshell:layoutswitchertoggle": "surface:layoutSwitcher",
            "quickshell:overviewclipboardtoggle": "settings:clipboard",
            "quickshell:overviewemojitoggle": "surface:overview",
            "quickshell:baraautohidetoggle": "bar:sidebar",
            "quickshell:barautohidetoggle": "bar:sidebar",
        }
        return global_map.get(low, ""), ""

    if disp == "exec":
        m = re.search(r"ipc\s+call\s+sidebarLeft\s+openTool\s+([a-zA-Z0-9_\-]+)", prm)
        if m:
            return f"sidebar_left:{m.group(1)}", ""
        m = re.search(r"expansion_launcher_settings\.sh\s+\S+\s+([a-zA-Z0-9_\-]+)", prm)
        if m:
            return f"settings:{m.group(1)}", ""
        if "launch_quickshell_settings.sh" in low:
            return "settings:home", ""
        if "switchwall.sh" in low:
            return "surface:wallpaperSelector", ""
        if "screenshot.qml" in low or "hyprshot" in low:
            return "surface:regionSelector", ""
        if "polkit activate" in low:
            return "surface:polkit", "safety"
        if "quickagent" in low:
            return "sidebar_left:agent", ""
    return "", ""


def _walk_keybind_sections(node: dict[str, Any], out: list[dict[str, Any]]) -> None:
    if not isinstance(node, dict):
        return
    section_name = str(node.get("name") or "")
    for kb in node.get("keybinds") or []:
        if not isinstance(kb, dict):
            continue
        mods = str(kb.get("mods") or "")
        key = str(kb.get("key") or "")
        comment = str(kb.get("comment") or "").strip()
        dispatcher = str(kb.get("dispatcher") or "")
        params = str(kb.get("params") or "")
        if not key or DISPLAY_ONLY_KEYBIND_RE.search(key) or DISPLAY_ONLY_KEYBIND_RE.search(mods):
            continue
        spec = normalize_keyspec(mods, key)
        if not spec:
            continue
        target_feature, role_override = _map_keybind_target(dispatcher, params)
        role = role_override or "interactive"
        out.append(
            {
                "id": f"keybind:{spec}",
                "title": comment or spec,
                "category": "keybind",
                "role": role,
                "enabled": True,
                "icon": "keyboard",
                "target_feature": target_feature,
                "section": section_name,
                "spec": spec,
            }
        )
    for child in node.get("children") or []:
        _walk_keybind_sections(child, out)


def discover_systemd_units(systemd_dir: Path) -> list[dict[str, Any]]:
    units: list[dict[str, Any]] = []
    if not systemd_dir.is_dir():
        return units
    candidates: list[Path] = []
    for entry in sorted(systemd_dir.iterdir()):
        if not entry.is_file() and not entry.is_symlink():
            continue
        if entry.name.endswith("@.service"):
            continue
        if entry.suffix in (".service", ".timer"):
            candidates.append(entry)

    optional_names = []
    parsed_units = []
    for p in candidates:
        stem = p.stem
        is_safety = any(p.name.startswith(prefix) for prefix in SAFETY_UNIT_PREFIXES)
        role = "safety" if is_safety else "service"
        if not is_safety:
            optional_names.append(p.name)
        parsed_units.append((p.name, stem, role, p.suffix[1:]))

    unit_props: dict[str, dict[str, Any]] = {}
    if optional_names and not os.environ.get("II_USAGE_SKIP_SYSTEMCTL"):
        try:
            proc = subprocess.run(
                [
                    "systemctl",
                    "--user",
                    "show",
                    "--property=Id,ActiveState,UnitFileState,CPUUsageNSec",
                    *optional_names,
                ],
                capture_output=True,
                text=True,
                timeout=2.0,
                check=False,
            )
            if proc.returncode == 0 and proc.stdout:
                cur: dict[str, str] = {}
                for line in proc.stdout.splitlines() + [""]:
                    if not line.strip():
                        uid = cur.get("Id", "")
                        if uid:
                            try:
                                cpu_ns = int(cur.get("CPUUsageNSec", "0"))
                            except ValueError:
                                cpu_ns = 0
                            unit_props[uid] = {
                                "active_state": cur.get("ActiveState", "unknown"),
                                "unit_file_state": cur.get("UnitFileState", "unknown"),
                                "cpu_ns": cpu_ns,
                            }
                        cur = {}
                        continue
                    if "=" in line:
                        k, v = line.split("=", 1)
                        cur[k] = v
        except (OSError, subprocess.SubprocessError):
            pass

    for name, stem, role, unit_kind in parsed_units:
        info = unit_props.get(name, {})
        active_state = info.get("active_state", "unknown")
        unit_file_state = info.get("unit_file_state", "unknown")
        enabled = active_state == "active" or unit_file_state in ("enabled", "static", "linked")
        if not info and role == "safety":
            enabled = True
        units.append(
            {
                "id": f"service:{name}",
                "title": name,
                "category": "service",
                "role": role,
                "enabled": enabled,
                "icon": "timer" if unit_kind == "timer" else "settings_applications",
                "active_state": active_state,
                "cpu_ns": int(info.get("cpu_ns", 0)),
                "target_feature": SERVICE_FEATURE_LINKS.get(stem, ""),
            }
        )
    return units


def discover_catalog() -> list[dict[str, Any]]:
    shell_root = get_shell_root()
    config = _load_json_file(get_shell_config_path())
    states = _load_json_file(get_states_json_path())
    catalog: list[dict[str, Any]] = []
    seen: set[str] = set()

    def add(item: dict[str, Any]) -> None:
        fid = item.get("id", "")
        if not fid or fid in seen:
            return
        seen.add(fid)
        catalog.append(item)

    # 1. Settings pages
    settings_cat_path = shell_root / "modules" / "common" / "SettingsCatalog.qml"
    if settings_cat_path.exists():
        text = settings_cat_path.read_text(encoding="utf-8", errors="replace")
        for m in re.finditer(
            r'id:\s*"([^"]+)".*?displayName:\s*Translation\.tr\("([^"]+)"\).*?icon:\s*"([^"]+)"',
            text,
        ):
            pid, label, icon = m.group(1), m.group(2), m.group(3)
            add(
                {
                    "id": f"settings:{pid}",
                    "title": f"Settings: {label}",
                    "category": "settings",
                    "role": "interactive",
                    "enabled": True,
                    "icon": icon,
                    "settings_page": pid,
                }
            )

    # 2. Core surfaces
    for fid, title, role, enabled, icon in CORE_SURFACES:
        add({"id": fid, "title": title, "category": "surface", "role": role, "enabled": enabled, "icon": icon})

    # 3. Left sidebar tabs & inline tools
    translator_enabled = bool(
        ((config.get("sidebar") or {}).get("translator") or {}).get("enable", False)
    )
    for fid, title, role, default_enabled, icon in SIDEBAR_LEFT_ITEMS:
        enabled = translator_enabled if fid == "sidebar_left:translator" else default_enabled
        add({"id": fid, "title": title, "category": "sidebar_left", "role": role, "enabled": enabled, "icon": icon})

    # 4. Today dashboard widgets
    sw_state = ((config.get("desktopExpansion") or {}).get("sidebarWidgets") or {})
    for fid, title, role, default_enabled, icon in TODAY_WIDGETS:
        wid = fid.split(":", 1)[1]
        raw_enabled = (sw_state.get(wid) or {}).get("enabled") if isinstance(sw_state.get(wid), dict) else None
        enabled = bool(raw_enabled) if isinstance(raw_enabled, bool) else default_enabled
        add({"id": fid, "title": title, "category": "today_widget", "role": role, "enabled": enabled, "icon": icon})

    # 5. Right sidebar bottom tabs & dialogs
    for fid, title, role, enabled, icon in SIDEBAR_RIGHT_ITEMS:
        add({"id": fid, "title": title, "category": "sidebar_right", "role": role, "enabled": enabled, "icon": icon})

    # 6. Overlay widgets
    overlay_ctx_path = shell_root / "modules" / "ii" / "overlay" / "OverlayContext.qml"
    overlay_states = states.get("overlay") if isinstance(states.get("overlay"), dict) else {}
    overlay_open = set(overlay_states.get("open") or []) if isinstance(overlay_states.get("open"), list) else set()
    if overlay_ctx_path.exists():
        text = overlay_ctx_path.read_text(encoding="utf-8", errors="replace")
        for m in re.finditer(r'identifier:\s*"([^"]+)".*?materialSymbol:\s*"([^"]+)"', text):
            oid, icon = m.group(1), m.group(2)
            wstate = overlay_states.get(oid) if isinstance(overlay_states.get(oid), dict) else {}
            pinned = bool(wstate.get("pinned", False))
            label = re.sub(r"([a-z])([A-Z])", r"\1 \2", oid).capitalize()
            add(
                {
                    "id": f"overlay:{oid}",
                    "title": f"Overlay: {label}",
                    "category": "overlay",
                    "role": "interactive",
                    "enabled": True,
                    "pinned": pinned,
                    "open_in_overlay": oid in overlay_open,
                    "icon": icon,
                }
            )

    # 7. Bar modules
    bar_js_path = shell_root / "scripts" / "desktop_expansion" / "bar_layout.js"
    bar_modules: list[str] = list(BAR_LABELS.keys())
    if bar_js_path.exists():
        text = bar_js_path.read_text(encoding="utf-8", errors="replace")
        m = re.search(r"var\s+modules\s*=\s*\[([^\]]+)\]", text)
        if m:
            parsed = re.findall(r"'([^']+)'|\"([^\"]+)\"", m.group(1))
            found = [a or b for a, b in parsed if (a or b)]
            if found:
                bar_modules = found
    bar_layouts = ((config.get("desktopExpansion") or {}).get("barLayouts") or {})
    global_layout = bar_layouts.get("global") if isinstance(bar_layouts.get("global"), dict) else {}
    enabled_bar: set[str] = set()
    if global_layout:
        for lane in ("left", "center", "right"):
            for mod in global_layout.get(lane) or []:
                enabled_bar.add(str(mod))
    else:
        enabled_bar = {"sidebar", "media", "activeWindow", "resources", "workspaces", "utilities", "battery", "tray", "clock", "network"}
    for mod in bar_modules:
        role = "glanceable" if mod in BAR_GLANCEABLE else "interactive"
        add(
            {
                "id": f"bar:{mod}",
                "title": f"Bar: {BAR_LABELS.get(mod, mod)}",
                "category": "bar",
                "role": role,
                "enabled": mod in enabled_bar,
                "icon": "toolbar",
            }
        )

    # 8. Hyprland keybinds
    kb_path = get_hypr_keybinds_path()
    parser_path = shell_root / "scripts" / "hyprland" / "get_keybinds.py"
    if kb_path.exists() and parser_path.exists():
        try:
            proc = subprocess.run(
                [sys.executable, str(parser_path), "--path", str(kb_path), "--active"],
                capture_output=True,
                text=True,
                timeout=2.0,
                check=False,
            )
            if proc.returncode == 0 and proc.stdout.strip():
                kb_tree = json.loads(proc.stdout)
                parsed_kbs: list[dict[str, Any]] = []
                _walk_keybind_sections(kb_tree, parsed_kbs)
                for kb_item in parsed_kbs:
                    add(kb_item)
        except (OSError, subprocess.SubprocessError, json.JSONDecodeError):
            pass
    for slot in range(1, 11):
        key_num = "0" if slot == 10 else str(slot)
        add(
            {
                "id": f"keybind:SUPER + {key_num}",
                "title": f"Focus workspace {slot}",
                "category": "keybind",
                "role": "interactive",
                "enabled": True,
                "icon": "workspaces",
                "target_feature": f"workspace:{slot}",
                "spec": f"SUPER + {key_num}",
            }
        )

    # 9. Systemd user units
    for unit in discover_systemd_units(get_systemd_user_dir()):
        add(unit)

    return catalog


def _friendly_title(fid: str, catalog_map: dict[str, dict[str, Any]]) -> str:
    if fid in catalog_map:
        return str(catalog_map[fid].get("title") or fid)
    if fid.startswith("app:"):
        return fid[4:].replace("-", " ").replace("_", " ").title()
    if fid.startswith("workspace:"):
        return f"Workspace {fid[10:]}"
    if fid.startswith("keybind:"):
        return fid[8:]
    return fid


def _load_historical_launches() -> dict[str, int]:
    states = _load_json_file(get_states_json_path())
    drawer = states.get("drawer") if isinstance(states.get("drawer"), dict) else {}
    raw_json = drawer.get("appLaunchCountsJson")
    if not isinstance(raw_json, str) or not raw_json.strip():
        return {}
    try:
        parsed = json.loads(raw_json)
    except json.JSONDecodeError:
        return {}
    out: dict[str, int] = {}
    if isinstance(parsed, dict):
        for k, v in parsed.items():
            if isinstance(v, int) and v > 0:
                slug = sanitize_app_class(k)
                if slug:
                    out[slug] = out.get(slug, 0) + v
    return out


def _compute_workflow_graph(
    node_stats: dict[str, dict[str, Any]],
    edges_raw: list[tuple[str, str, int]],
    catalog_map: dict[str, dict[str, Any]],
) -> dict[str, Any]:
    allowed_prefixes = ("app:", "surface:", "sidebar_left:", "overlay:", "workspace:")
    scored: list[tuple[float, str]] = []
    for fid, st in node_stats.items():
        if not fid.startswith(allowed_prefixes):
            continue
        score = float(st["dwell_sec"]) / 60.0 + float(st["action_count"]) * 2.5
        if score > 0:
            scored.append((score, fid))
    scored.sort(key=lambda pair: (-pair[0], pair[1]))
    top_ids = [fid for _, fid in scored[:14]]
    top_set = set(top_ids)

    outgoing_totals: dict[str, int] = {}
    filtered_edges: list[dict[str, Any]] = []
    for src, dst, cnt in edges_raw:
        if src in top_set and dst in top_set and src != dst and cnt > 0:
            outgoing_totals[src] = outgoing_totals.get(src, 0) + cnt
    for src, dst, cnt in edges_raw:
        if src in top_set and dst in top_set and src != dst and cnt > 0:
            total = outgoing_totals.get(src, cnt) or 1
            filtered_edges.append(
                {
                    "src": src,
                    "dst": dst,
                    "src_label": _friendly_title(src, catalog_map),
                    "dst_label": _friendly_title(dst, catalog_map),
                    "count": int(cnt),
                    "probability": round(float(cnt) / float(total), 3),
                }
            )
    filtered_edges.sort(key=lambda e: (-e["count"], e["src"], e["dst"]))
    filtered_edges = filtered_edges[:28]

    # Precompute clean normalized layout (apps on left arc, shell/tools/workspaces on right arc)
    left_group = [fid for fid in top_ids if fid.startswith("app:")]
    right_group = [fid for fid in top_ids if not fid.startswith("app:")]
    coords: dict[str, tuple[float, float]] = {}

    def place_arc(items: list[str], is_left: bool) -> None:
        n = len(items)
        if n == 0:
            return
        if n == 1:
            coords[items[0]] = (0.28 if is_left else 0.72, 0.50)
            return
        for idx, fid in enumerate(items):
            frac = idx / (n - 1)
            y = 0.14 + frac * 0.72
            bow = math.sin(frac * math.pi)
            if is_left:
                x = 0.30 - bow * 0.14
            else:
                x = 0.70 + bow * 0.14
            coords[fid] = (round(x, 4), round(y, 4))

    place_arc(left_group, True)
    place_arc(right_group, False)

    nodes: list[dict[str, Any]] = []
    for fid in top_ids:
        st = node_stats[fid]
        x, y = coords.get(fid, (0.5, 0.5))
        cat = fid.split(":", 1)[0]
        nodes.append(
            {
                "id": fid,
                "label": _friendly_title(fid, catalog_map),
                "category": cat,
                "action_count": int(st["action_count"]),
                "dwell_sec": round(float(st["dwell_sec"]), 1),
                "score": round(float(st["dwell_sec"]) / 60.0 + float(st["action_count"]) * 2.5, 2),
                "x": x,
                "y": y,
            }
        )

    return {"nodes": nodes, "edges": filtered_edges}


def build_report(state_dir: Path, days: int = 30) -> dict[str, Any]:
    ingest_spools(state_dir)
    conn = open_db(state_dir)
    try:
        paused = is_paused(conn)
        first_seen_ts = int(get_meta(conn, "first_seen_ts", "0") or "0")
        last_ingest_ts = int(get_meta(conn, "last_ingest_ts", "0") or "0")

        if days > 0:
            cutoff_day = (datetime.now().astimezone() - timedelta(days=days - 1)).strftime("%Y-%m-%d")
        else:
            cutoff_day = "0000-01-01"

        overrides: dict[str, dict[str, str]] = {}
        for row in conn.execute("SELECT feature_id, status, note FROM feature_overrides"):
            overrides[str(row["feature_id"])] = {"status": str(row["status"]), "note": str(row["note"])}

        # Aggregate features in window
        feat_agg: dict[str, dict[str, Any]] = {}
        for row in conn.execute(
            """
            SELECT feature_id, category,
                   SUM(action_count) AS action_count,
                   SUM(exposure_count) AS exposure_count,
                   SUM(dwell_sec) AS dwell_sec,
                   SUM(keybind_count) AS keybind_count,
                   SUM(mouse_count) AS mouse_count,
                   MAX(last_ts) AS last_ts
            FROM daily_features
            WHERE day >= ?
            GROUP BY feature_id
            """,
            (cutoff_day,),
        ):
            feat_agg[str(row["feature_id"])] = {
                "category": str(row["category"]),
                "action_count": int(row["action_count"] or 0),
                "exposure_count": int(row["exposure_count"] or 0),
                "dwell_sec": float(row["dwell_sec"] or 0.0),
                "keybind_count": int(row["keybind_count"] or 0),
                "mouse_count": int(row["mouse_count"] or 0),
                "last_ts": float(row["last_ts"] or 0.0),
            }

        # Daily series
        daily_rows = conn.execute(
            """
            SELECT day, SUM(active_sec) AS active_sec, SUM(actions) AS actions
            FROM daily_hourly
            WHERE day >= ?
            GROUP BY day
            ORDER BY day ASC
            """,
            (cutoff_day,),
        ).fetchall()
        daily_map = {str(r["day"]): {"active_sec": float(r["active_sec"] or 0.0), "actions": int(r["actions"] or 0)} for r in daily_rows}

        daily_series: list[dict[str, Any]] = []
        if days > 0:
            span = min(days, 90)
            today_dt = datetime.now().astimezone().date()
            for offset in range(span - 1, -1, -1):
                d_str = (today_dt - timedelta(days=offset)).strftime("%Y-%m-%d")
                item = daily_map.get(d_str, {"active_sec": 0.0, "actions": 0})
                daily_series.append(
                    {"day": d_str, "active_sec": round(item["active_sec"], 1), "actions": item["actions"]}
                )
        else:
            for d_str, item in sorted(daily_map.items()):
                daily_series.append(
                    {"day": d_str, "active_sec": round(item["active_sec"], 1), "actions": item["actions"]}
                )

        # Hourly rhythm
        hourly_rows = conn.execute(
            """
            SELECT hour, SUM(active_sec) AS active_sec, SUM(actions) AS actions
            FROM daily_hourly
            WHERE day >= ?
            GROUP BY hour
            """,
            (cutoff_day,),
        ).fetchall()
        hourly_map = {int(r["hour"]): (float(r["active_sec"] or 0.0), int(r["actions"] or 0)) for r in hourly_rows}
        hourly_series = [
            {
                "hour": hr,
                "active_sec": round(hourly_map.get(hr, (0.0, 0))[0], 1),
                "actions": hourly_map.get(hr, (0.0, 0))[1],
            }
            for hr in range(24)
        ]

        # Transitions
        trans_rows = conn.execute(
            """
            SELECT src_id, dst_id, SUM(count) AS count
            FROM daily_transitions
            WHERE day >= ?
            GROUP BY src_id, dst_id
            ORDER BY count DESC
            """,
            (cutoff_day,),
        ).fetchall()
        edges_raw = [(str(r["src_id"]), str(r["dst_id"]), int(r["count"] or 0)) for r in trans_rows]

        # Notifications
        notif_rows = conn.execute(
            """
            SELECT app_name,
                   SUM(shown) AS shown,
                   SUM(activated) AS activated,
                   SUM(dismissed) AS dismissed,
                   SUM(expired) AS expired
            FROM daily_notifications
            WHERE day >= ?
            GROUP BY app_name
            ORDER BY shown DESC, expired DESC
            """,
            (cutoff_day,),
        ).fetchall()
        notifications_list: list[dict[str, Any]] = []
        for r in notif_rows:
            shown = int(r["shown"] or 0)
            activated = int(r["activated"] or 0)
            dismissed = int(r["dismissed"] or 0)
            expired = int(r["expired"] or 0)
            ignored_rate = round(max(0.0, (shown - activated) / shown), 3) if shown > 0 else 0.0
            notifications_list.append(
                {
                    "app_name": str(r["app_name"]),
                    "shown": shown,
                    "activated": activated,
                    "dismissed": dismissed,
                    "expired": expired,
                    "ignored_rate": ignored_rate,
                }
            )

        # Distinct active days & total active time
        distinct_active_days = sum(
            1 for r in daily_rows if float(r["active_sec"] or 0.0) >= 300.0 or int(r["actions"] or 0) >= 5
        )
        total_active_sec = sum(float(r["active_sec"] or 0.0) for r in daily_rows)
        total_actions = sum(int(r["actions"] or 0) for r in daily_rows)
        total_active_hours = round(total_active_sec / 3600.0, 2)
        prune_confident = distinct_active_days >= 7 or total_active_hours >= 15.0

        # Live catalog & attribution join
        catalog_raw = discover_catalog()
        catalog_map: dict[str, dict[str, Any]] = {item["id"]: item for item in catalog_raw}
        kb_by_target: dict[str, list[dict[str, Any]]] = {}
        for item in catalog_raw:
            if item.get("category") == "keybind" and item.get("target_feature"):
                kb_by_target.setdefault(str(item["target_feature"]), []).append(item)

        catalog_entries: list[dict[str, Any]] = []
        total_kb_uses = 0
        total_mouse_uses = 0
        used_interactive = 0
        total_interactive = 0
        unused_interactive = 0

        for item in catalog_raw:
            fid = str(item["id"])
            st = feat_agg.get(
                fid,
                {
                    "action_count": 0,
                    "exposure_count": 0,
                    "dwell_sec": 0.0,
                    "keybind_count": 0,
                    "mouse_count": 0,
                    "last_ts": 0.0,
                },
            )
            action_count = int(st["action_count"])
            exposure_count = int(st["exposure_count"])
            dwell_sec = round(float(st["dwell_sec"]), 1)
            mapped_kbs = kb_by_target.get(fid, [])
            mapped_kb_presses = sum(int(feat_agg.get(kb["id"], {}).get("action_count", 0)) for kb in mapped_kbs)

            if mapped_kbs:
                eff_kb = max(int(st["keybind_count"]), min(action_count, mapped_kb_presses))
                eff_mouse = max(0, action_count - eff_kb)
            else:
                eff_kb = int(st["keybind_count"])
                eff_mouse = int(st["mouse_count"])

            ov = overrides.get(fid, {})
            entry = dict(item)
            entry.update(
                {
                    "action_count": action_count,
                    "exposure_count": exposure_count,
                    "dwell_sec": dwell_sec,
                    "keybind_count": eff_kb,
                    "mouse_count": eff_mouse,
                    "last_ts": float(st["last_ts"]),
                    "override": ov.get("status", ""),
                    "mapped_keybinds": [str(kb.get("spec") or kb["id"]) for kb in mapped_kbs],
                }
            )
            catalog_entries.append(entry)

            if item.get("role") == "interactive" and item.get("enabled", True):
                total_interactive += 1
                if action_count > 0 or dwell_sec >= 1.0:
                    used_interactive += 1
                else:
                    unused_interactive += 1
                if item.get("category") != "keybind" and mapped_kbs:
                    total_kb_uses += eff_kb
                    total_mouse_uses += eff_mouse

        # Top apps & top shell surfaces
        historical = _load_historical_launches()
        top_apps: list[dict[str, Any]] = []
        top_shell: list[dict[str, Any]] = []
        for fid, st in feat_agg.items():
            if fid.startswith("app:"):
                slug = fid[4:]
                top_apps.append(
                    {
                        "id": fid,
                        "label": _friendly_title(fid, catalog_map),
                        "dwell_sec": round(float(st["dwell_sec"]), 1),
                        "action_count": int(st["action_count"]),
                        "historical_launches": int(historical.get(slug, 0)),
                    }
                )
            elif fid.startswith(("surface:", "sidebar_left:", "sidebar_right:", "overlay:", "settings:")):
                top_shell.append(
                    {
                        "id": fid,
                        "label": _friendly_title(fid, catalog_map),
                        "category": fid.split(":", 1)[0],
                        "dwell_sec": round(float(st["dwell_sec"]), 1),
                        "action_count": int(st["action_count"]),
                    }
                )
        top_apps.sort(key=lambda x: (-x["dwell_sec"], -x["action_count"], x["id"]))
        top_shell.sort(key=lambda x: (-x["action_count"], -x["dwell_sec"], x["id"]))

        # Historical fallback list if live app dwell < 1h
        historical_list = [
            {"id": f"app:{slug}", "label": _friendly_title(f"app:{slug}", catalog_map), "launches": cnt}
            for slug, cnt in sorted(historical.items(), key=lambda pair: (-pair[1], pair[0]))[:12]
        ]

        # Workflow graph
        graph = _compute_workflow_graph(feat_agg, edges_raw, catalog_map)

        # Build Recommendations
        config = _load_json_file(get_shell_config_path())
        today_actions = set((((config.get("desktopExpansion") or {}).get("sidebar") or {}).get("todayActions") or []))
        recommendations: list[dict[str, Any]] = []

        def is_exempt(fid: str) -> bool:
            return overrides.get(fid, {}).get("status") == "exempt"

        # 1. Shortcut Coach
        for entry in catalog_entries:
            fid = entry["id"]
            if entry["category"] == "keybind" or is_exempt(fid):
                continue
            if entry["mapped_keybinds"] and entry["mouse_count"] >= 5 and entry["keybind_count"] == 0:
                chord = entry["mapped_keybinds"][0].replace(" + ", "+").title().replace("Super", "Super").replace("Ctrl", "Ctrl")
                recommendations.append(
                    {
                        "id": f"rec:shortcut:{fid}",
                        "feature_id": fid,
                        "kind": "shortcut",
                        "title": f"Use {chord} for {entry['title']}",
                        "evidence": f"Opened {entry['mouse_count']}× via click, 0× via {chord}",
                        "preliminary": False,
                        "settings_page": "hyprland",
                        "sub_tab": 1,
                        "priority": 100 + entry["mouse_count"],
                    }
                )

        # 2. Promote / Pin
        for entry in top_shell[:6]:
            fid = entry["id"]
            if is_exempt(fid) or entry["action_count"] < 6:
                continue
            if fid.startswith("sidebar_left:"):
                tool_id = fid.split(":", 1)[1]
                if tool_id in ("calculator", "finance", "recall", "kde-connect", "practice", "translator") and tool_id not in today_actions:
                    recommendations.append(
                        {
                            "id": f"rec:promote:{fid}",
                            "feature_id": fid,
                            "kind": "promote",
                            "title": f"Pin {entry['label']} to Today quick actions",
                            "evidence": f"Used {entry['action_count']}× recently and not pinned on Today",
                            "preliminary": False,
                            "settings_page": "sidebar-widgets",
                            "sub_tab": 0,
                            "priority": 90 + entry["action_count"],
                        }
                    )

        outgoing_all: dict[str, int] = {}
        for src, dst, cnt in edges_raw:
            outgoing_all[src] = outgoing_all.get(src, 0) + cnt
        for src, dst, cnt in edges_raw[:5]:
            total = outgoing_all.get(src, cnt) or 1
            share = cnt / total
            fid = f"pair:{src}->{dst}"
            if cnt >= 8 and share >= 0.35 and not is_exempt(fid):
                recommendations.append(
                    {
                        "id": f"rec:promote:{fid}",
                        "feature_id": fid,
                        "kind": "promote",
                        "title": f"Pair {_friendly_title(src, catalog_map)} → {_friendly_title(dst, catalog_map)}",
                        "evidence": f"Transitioned {cnt}× ({round(share * 100)}% of exits from {_friendly_title(src, catalog_map)})",
                        "preliminary": False,
                        "settings_page": "presets",
                        "sub_tab": 0,
                        "priority": 85 + cnt,
                    }
                )

        # 3. Declutter / Mute
        for n in notifications_list:
            app_name = n["app_name"]
            fid = f"notif:{app_name.lower()}"
            if is_exempt(fid):
                continue
            if n["shown"] >= 8 and (n["activated"] / max(1, n["shown"])) < 0.05:
                pct = int(round(n["ignored_rate"] * 100))
                recommendations.append(
                    {
                        "id": f"rec:declutter:{fid}",
                        "feature_id": fid,
                        "kind": "declutter",
                        "title": f"Mute or quiet {app_name} notifications",
                        "evidence": f"Ignored {pct}% ({n['shown']} shown, {n['activated']} clicked, {n['expired']} expired)",
                        "preliminary": False,
                        "settings_page": "notifications",
                        "sub_tab": 0,
                        "priority": 80 + n["shown"],
                    }
                )

        for entry in catalog_entries:
            fid = entry["id"]
            if is_exempt(fid):
                continue
            if (entry["category"] == "today_widget" and entry.get("enabled")) or (
                entry["category"] == "overlay" and entry.get("pinned")
            ):
                if entry["exposure_count"] >= 15 and entry["action_count"] == 0:
                    spage, stab = SETTINGS_PAGE_FOR_CATEGORY.get(entry["category"], ("personalisation", 0))
                    recommendations.append(
                        {
                            "id": f"rec:declutter:{fid}",
                            "feature_id": fid,
                            "kind": "declutter",
                            "title": f"Hide unused {entry['title']}",
                            "evidence": f"Shown {entry['exposure_count']}× with 0 interactions",
                            "preliminary": False,
                            "settings_page": spage,
                            "sub_tab": stab,
                            "priority": 75 + min(entry["exposure_count"], 50),
                        }
                    )

        # 4. Prune / Unused candidates
        for entry in catalog_entries:
            fid = entry["id"]
            if is_exempt(fid):
                continue
            role = entry.get("role", "interactive")
            cat = entry.get("category", "")
            if role in ("safety", "glanceable"):
                continue
            if cat == "service":
                if prune_confident and entry.get("enabled") and entry.get("cpu_ns", 0) > 5_000_000_000:
                    linked = entry.get("target_feature", "")
                    linked_used = False
                    if linked and linked in feat_agg:
                        ls = feat_agg[linked]
                        linked_used = ls["action_count"] > 0 or ls["dwell_sec"] >= 1.0
                    if not linked_used:
                        cpu_s = round(entry["cpu_ns"] / 1e9, 1)
                        recommendations.append(
                            {
                                "id": f"rec:prune:{fid}",
                                "feature_id": fid,
                                "kind": "prune",
                                "title": f"Review background service {entry['title']}",
                                "evidence": f"Active ({cpu_s}s CPU) with 0 linked foreground use",
                                "preliminary": False,
                                "settings_page": "system-tools",
                                "sub_tab": 0,
                                "priority": 60,
                            }
                        )
                continue
            if not entry.get("enabled", True):
                continue
            if entry["action_count"] == 0 and entry["dwell_sec"] < 1.0:
                spage, stab = SETTINGS_PAGE_FOR_CATEGORY.get(cat, ("personalisation", 0))
                if prune_confident:
                    ev = f"0 uses in {days if days > 0 else 'all'} days"
                else:
                    ev = f"Observing ({distinct_active_days}/7 active days) · 0 uses so far"
                recommendations.append(
                    {
                        "id": f"rec:prune:{fid}",
                        "feature_id": fid,
                        "kind": "prune",
                        "title": f"Consider removing or lazy-loading {entry['title']}",
                        "evidence": ev,
                        "preliminary": not prune_confident,
                        "settings_page": spage,
                        "sub_tab": stab,
                        "priority": 40 if not prune_confident else 65,
                    }
                )

        recommendations.sort(key=lambda r: (-r["priority"], r["kind"], r["title"]))

        denom_trig = total_kb_uses + total_mouse_uses
        shortcut_rate = round(total_kb_uses / denom_trig, 3) if denom_trig > 0 else 0.0
        top_app = top_apps[0] if top_apps else None
        top_app_share = round(top_app["dwell_sec"] / total_active_sec, 3) if (top_app and total_active_sec > 0) else 0.0

        return {
            "ok": True,
            "days": days,
            "paused": paused,
            "first_seen_ts": first_seen_ts,
            "last_ingest_ts": last_ingest_ts,
            "maturity": {
                "distinct_active_days": distinct_active_days,
                "target_days": 7,
                "total_active_hours": total_active_hours,
                "target_hours": 15.0,
                "prune_confident": prune_confident,
            },
            "summary": {
                "total_active_sec": round(total_active_sec, 1),
                "total_actions": total_actions,
                "top_app": top_app,
                "top_app_share": top_app_share,
                "keybind_uses": total_kb_uses,
                "mouse_uses": total_mouse_uses,
                "shortcut_rate": shortcut_rate,
                "used_interactive": used_interactive,
                "total_interactive": total_interactive,
                "unused_interactive": unused_interactive,
            },
            "daily_series": daily_series,
            "hourly_series": hourly_series,
            "top_apps": top_apps[:12],
            "top_shell": top_shell[:12],
            "historical_launches": historical_list,
            "graph": graph,
            "notifications": notifications_list[:20],
            "recommendations": recommendations[:80],
            "catalog": catalog_entries,
        }
    finally:
        conn.close()


def format_duration(sec: float) -> str:
    total = max(0, int(round(sec)))
    if total < 60:
        return f"{total}s"
    mins = total // 60
    if mins < 60:
        return f"{mins}m"
    hrs = mins // 60
    rem = mins % 60
    return f"{hrs}h {rem}m" if rem else f"{hrs}h"


def format_brief_markdown(report: dict[str, Any]) -> str:
    days = report.get("days", 30)
    label = f"Last {days} days" if days > 0 else "All time"
    mat = report.get("maturity") or {}
    summ = report.get("summary") or {}
    lines = [
        f"# ii-usage Brief ({label})",
        f"- Active time: {format_duration(summ.get('total_active_sec', 0))} ({mat.get('distinct_active_days', 0)}/7 active days, confident={mat.get('prune_confident', False)})",
        f"- Feature coverage: {summ.get('used_interactive', 0)}/{summ.get('total_interactive', 0)} interactive used ({summ.get('unused_interactive', 0)} unused)",
        f"- Shortcut vs click: {summ.get('keybind_uses', 0)} keybind / {summ.get('mouse_uses', 0)} mouse",
    ]
    top_apps = report.get("top_apps") or []
    if top_apps:
        lines.append("\n## Top Applications")
        for a in top_apps[:5]:
            lines.append(f"- {a['label']}: {format_duration(a['dwell_sec'])} ({a['action_count']} focus/launch)")
    top_shell = report.get("top_shell") or []
    if top_shell:
        lines.append("\n## Top Shell Features")
        for s in top_shell[:5]:
            lines.append(f"- {s['label']}: {s['action_count']} actions, {format_duration(s['dwell_sec'])}")
    edges = (report.get("graph") or {}).get("edges") or []
    if edges:
        lines.append("\n## Top Workflow Transitions")
        for e in edges[:5]:
            lines.append(f"- {e['src_label']} → {e['dst_label']}: {e['count']}× ({int(round(e['probability']*100))}%)")
    recs = report.get("recommendations") or []
    if recs:
        lines.append("\n## Recommendations")
        for r in recs[:10]:
            tag = " [preliminary]" if r.get("preliminary") else ""
            lines.append(f"- [{r['kind']}{tag}] {r['title']} — {r['evidence']}")
    return "\n".join(lines) + "\n"


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(prog="ii-usage", description="Full-desktop usage telemetry & feature insights")
    sub = parser.add_subparsers(dest="cmd", required=True)

    p_ingest = sub.add_parser("ingest", help="Drain spool files into SQLite")
    p_ingest.add_argument("--quiet", action="store_true")

    p_ij = sub.add_parser("ingest-json", help="Ingest a structured JSON batch")
    p_ij.add_argument("json_payload", nargs="?", default="")
    p_ij.add_argument("--stdin", action="store_true")

    p_rec = sub.add_parser("record", help="Record a single feature event")
    p_rec.add_argument("--feature", required=True)
    p_rec.add_argument("--category", default="")
    p_rec.add_argument("--action", type=int, default=0)
    p_rec.add_argument("--exposure", type=int, default=0)
    p_rec.add_argument("--dwell", type=float, default=0.0)
    p_rec.add_argument("--keybind", type=int, default=0)
    p_rec.add_argument("--mouse", type=int, default=0)

    p_rep = sub.add_parser("report", help="Generate full usage report")
    p_rep.add_argument("--days", type=int, default=30)
    p_rep.add_argument("--json", action="store_true")

    p_br = sub.add_parser("brief", help="Generate concise markdown brief")
    p_br.add_argument("--days", type=int, default=30)
    p_br.add_argument("--markdown", action="store_true")

    p_cat = sub.add_parser("catalog", help="List auto-discovered feature catalog")
    p_cat.add_argument("--json", action="store_true")

    p_st = sub.add_parser("status", help="Show collector status")
    p_st.add_argument("--json", action="store_true")

    p_ov = sub.add_parser("override", help="Set or clear feature override")
    p_ov.add_argument("feature_id")
    p_ov.add_argument("status", choices=["exempt", "pinned", "clear"])
    p_ov.add_argument("--note", default="")

    p_pz = sub.add_parser("pause", help="Pause or resume usage recording")
    p_pz.add_argument("mode", choices=["on", "off", "status"])

    p_rs = sub.add_parser("reset", help="Reset usage database")
    p_rs.add_argument("--confirm", action="store_true")

    args = parser.parse_args(argv)
    state_dir = get_state_dir()

    if args.cmd == "ingest":
        stats = ingest_spools(state_dir)
        if not args.quiet:
            print(json.dumps({"ok": True, **stats}))
        return 0

    if args.cmd == "ingest-json":
        raw = sys.stdin.read() if args.stdin or not args.json_payload else args.json_payload
        if not raw.strip():
            print(json.dumps({"ok": False, "error": "empty payload"}), file=sys.stderr)
            return 2
        try:
            payload = json.loads(raw)
        except json.JSONDecodeError as exc:
            print(json.dumps({"ok": False, "error": str(exc)}), file=sys.stderr)
            return 2
        with acquire_lock(state_dir):
            conn = open_db(state_dir)
            try:
                counts = apply_payload(conn, payload)
                conn.commit()
                print(json.dumps({"ok": True, "paused": is_paused(conn), **counts}))
            finally:
                conn.close()
        return 0

    if args.cmd == "record":
        fid = sanitize_feature_id(args.feature)
        if not fid:
            return 2
        cat = args.category or (fid.split(":", 1)[0] if ":" in fid else "other")
        day, hour, ts = ts_to_day_hour()
        with acquire_lock(state_dir):
            conn = open_db(state_dir)
            try:
                if not is_paused(conn):
                    upsert_feature(
                        conn,
                        day=day,
                        feature_id=fid,
                        category=cat,
                        action=args.action,
                        exposure=args.exposure,
                        dwell=args.dwell,
                        keybind=args.keybind,
                        mouse=args.mouse,
                        last_ts=ts,
                    )
                    if args.action > 0 or args.dwell > 0:
                        upsert_hourly(conn, day=day, hour=hour, active_sec=0.0, actions=max(0, args.action))
                    set_meta(conn, "last_ingest_ts", str(int(time.time())))
                    conn.commit()
            finally:
                conn.close()
        return 0

    if args.cmd == "report":
        report = build_report(state_dir, days=args.days)
        if args.json:
            print(json.dumps(report))
        else:
            print(format_brief_markdown(report), end="")
        return 0

    if args.cmd == "brief":
        report = build_report(state_dir, days=args.days)
        print(format_brief_markdown(report), end="")
        return 0

    if args.cmd == "catalog":
        cat = discover_catalog()
        if args.json:
            print(json.dumps({"ok": True, "count": len(cat), "catalog": cat}))
        else:
            for item in cat:
                print(f"{item['id']}\t{item['role']}\t{item['title']}")
        return 0

    if args.cmd == "status":
        conn = open_db(state_dir)
        try:
            db_path = get_db_path(state_dir)
            db_bytes = db_path.stat().st_size if db_path.exists() else 0
            out = {
                "ok": True,
                "state_dir": str(state_dir),
                "db_bytes": db_bytes,
                "paused": is_paused(conn),
                "first_seen_ts": int(get_meta(conn, "first_seen_ts", "0") or "0"),
                "last_ingest_ts": int(get_meta(conn, "last_ingest_ts", "0") or "0"),
            }
            if args.json:
                print(json.dumps(out))
            else:
                print(f"ii-usage: paused={out['paused']} db_bytes={db_bytes} state={state_dir}")
        finally:
            conn.close()
        return 0

    if args.cmd == "override":
        fid = sanitize_feature_id(args.feature_id)
        if not fid:
            return 2
        with acquire_lock(state_dir):
            conn = open_db(state_dir)
            try:
                if args.status == "clear":
                    conn.execute("DELETE FROM feature_overrides WHERE feature_id = ?", (fid,))
                else:
                    conn.execute(
                        """
                        INSERT INTO feature_overrides (feature_id, status, note, updated_ts)
                        VALUES (?, ?, ?, ?)
                        ON CONFLICT(feature_id) DO UPDATE SET
                            status = excluded.status,
                            note = excluded.note,
                            updated_ts = excluded.updated_ts
                        """,
                        (fid, args.status, args.note[:240], time.time()),
                    )
                conn.commit()
            finally:
                conn.close()
        print(json.dumps({"ok": True, "feature_id": fid, "status": args.status}))
        return 0

    if args.cmd == "pause":
        with acquire_lock(state_dir):
            conn = open_db(state_dir)
            try:
                if args.mode == "on":
                    set_meta(conn, "paused", "1")
                    conn.commit()
                elif args.mode == "off":
                    set_meta(conn, "paused", "0")
                    conn.commit()
                print(json.dumps({"ok": True, "paused": is_paused(conn)}))
            finally:
                conn.close()
        return 0

    if args.cmd == "reset":
        if not args.confirm:
            print("Refusing reset without --confirm", file=sys.stderr)
            return 2
        with acquire_lock(state_dir):
            conn = open_db(state_dir)
            try:
                conn.executescript(
                    """
                    DELETE FROM daily_features;
                    DELETE FROM daily_transitions;
                    DELETE FROM daily_hourly;
                    DELETE FROM daily_notifications;
                    """
                )
                set_meta(conn, "first_seen_ts", str(int(time.time())))
                set_meta(conn, "last_ingest_ts", "0")
                conn.commit()
            finally:
                conn.close()
            for spool in ("keybinds.jsonl", "keybinds.jsonl.1", "shell_events.jsonl", "shell_events.jsonl.1"):
                (state_dir / spool).unlink(missing_ok=True)
        print(json.dumps({"ok": True, "reset": True}))
        return 0

    return 1


if __name__ == "__main__":
    raise SystemExit(main())

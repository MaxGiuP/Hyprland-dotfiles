#!/usr/bin/env bash
set -euo pipefail
settings_path="$(realpath -m -- "$1")"
page="${2:-}"
subtab="${3:--1}"
section="${4:-}"
[[ "$subtab" =~ ^-?[0-9]+$ ]] || subtab=-1
# Route the exact settings instance (never whichever shell happens to be newest).
if [[ -n "$page" ]]; then
    if qs ipc -p "$settings_path" call settingsApp navigate "$page" "$subtab" "$section" >/dev/null 2>&1; then
        exit 0
    fi
elif qs ipc -p "$settings_path" call settingsApp showWindow >/dev/null 2>&1; then
    exit 0
fi
resident_flag=0
if [[ -n "${WAYLAND_DISPLAY:-}" ]]; then
    resident_flag=1
fi
II_SETTINGS_RESIDENT="$resident_flag" II_SETTINGS_PAGE="$page" II_SETTINGS_SUBTAB="$subtab" II_SETTINGS_SECTION="$section" XDG_CURRENT_DESKTOP=gnome qs -n -d -p "$settings_path"

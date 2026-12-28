#!/usr/bin/env bash

set -u

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

if ! command -v hyprctl >/dev/null 2>&1 || ! command -v jq >/dev/null 2>&1; then
    exit 0
fi

monitors=""
for _ in $(seq 1 20); do
    monitors="$(hyprctl -j monitors 2>/dev/null)" || monitors=""
    [ -n "$monitors" ] && break
    sleep 1
done

[ -n "${monitors:-}" ] || exit 0

geometry="$(
    printf '%s\n' "$monitors" | jq -r '
        map(select(.disabled != true)) |
        (map(select(.name == "eDP-1")) | first) //
        (map(select(.x == 0 and .y == 0)) | first) //
        (sort_by(-(.width * .height)) | first) |
        if . then "\(.name) \(.x) \(.y) \(.width) \(.height)" else empty end
    '
)"

[ -n "$geometry" ] || exit 0

read -r target_monitor mon_x mon_y mon_w mon_h <<<"$geometry"
cursor_x=$((mon_x + (mon_w / 2)))
cursor_y=$((mon_y + (mon_h / 2)))

"$SCRIPT_DIR/hypr_dispatch.sh" focusmonitor "$target_monitor" >/dev/null 2>&1 || true
"$SCRIPT_DIR/hypr_dispatch.sh" movecursor "$cursor_x" "$cursor_y" >/dev/null 2>&1 || true

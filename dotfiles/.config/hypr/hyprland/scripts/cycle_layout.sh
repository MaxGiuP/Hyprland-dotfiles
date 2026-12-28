#!/usr/bin/env bash
# Usage: cycle_layout.sh [back]
# Cycles the active workspace layout across Hyprland 0.57 core layouts.
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
layouts=("dwindle" "master" "scrolling")

current="$(hyprctl activeworkspace -j 2>/dev/null | jq -r '.tiledLayout // empty' || true)"
if [[ -z "$current" ]]; then
    current="$(hyprctl getoption general:layout -j 2>/dev/null | jq -r '.str // "dwindle"' || echo "dwindle")"
fi
if [[ "$current" == "scroller" ]]; then
    current="scrolling"
fi

for i in "${!layouts[@]}"; do
    if [[ "${layouts[$i]}" == "$current" ]]; then
        if [[ "${1:-}" == "back" ]]; then
            next="${layouts[$(( (i - 1 + ${#layouts[@]}) % ${#layouts[@]} ))]}"
        else
            next="${layouts[$(( (i + 1) % ${#layouts[@]} ))]}"
        fi
        "${script_dir}/select_layout.sh" "$next" workspace
        notify-send "Workspace layout" "${next^}" -t 1500 -a "Shell" || true
        exit 0
    fi
done

"${script_dir}/select_layout.sh" "${layouts[0]}" workspace
notify-send "Workspace layout" "${layouts[0]^}" -t 1500 -a "Shell" || true

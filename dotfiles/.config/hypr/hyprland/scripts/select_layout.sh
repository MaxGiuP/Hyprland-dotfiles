#!/usr/bin/env bash
# Apply a layout selected by the Quickshell layout picker.
# Usage: select_layout.sh <layout> [workspace|global]
set -euo pipefail

layout="${1:-}"
scope="${2:-workspace}"

if [[ "$scope" != "workspace" && "$scope" != "global" ]]; then
    echo "Unknown scope: $scope (expected workspace or global)" >&2
    exit 2
fi

leave_monocle() {
    hyprctl dispatch fullscreenstate 0 0 unset >/dev/null || true
}

apply_base_layout() {
    local base_layout="$1"
    local extra_lua="${2:-}"
    local ws_id=""
    ws_id="$(hyprctl activeworkspace -j 2>/dev/null | jq -r '.id // empty' || true)"

    if [[ "$scope" == "workspace" && -n "$ws_id" && "$ws_id" =~ ^-?[0-9]+$ ]]; then
        local lua="hl.workspace_rule({ workspace = \"${ws_id}\", layout = \"${base_layout}\" })"
        if [[ -n "$extra_lua" ]]; then
            lua="${lua}; hl.config({ ${extra_lua} })"
        fi
        hyprctl eval "$lua"
    else
        local cfg="general = { layout = \"${base_layout}\" }"
        if [[ -n "$extra_lua" ]]; then
            cfg="${cfg}, ${extra_lua}"
        fi
        local lua="hl.config({ ${cfg} })"
        if [[ -n "$ws_id" && "$ws_id" =~ ^-?[0-9]+$ ]]; then
            lua="${lua}; hl.workspace_rule({ workspace = \"${ws_id}\", layout = \"${base_layout}\" })"
        fi
        hyprctl eval "$lua"
    fi
}

case "$layout" in
    dwindle)
        leave_monocle
        apply_base_layout "dwindle" "dwindle = { force_split = 0 }"
        ;;
    dwindle-columns)
        leave_monocle
        apply_base_layout "dwindle" "dwindle = { force_split = 1 }"
        ;;
    dwindle-rows)
        leave_monocle
        apply_base_layout "dwindle" "dwindle = { force_split = 2 }"
        ;;
    master|master-top|master-center)
        leave_monocle
        orientation="left"
        smart_resizing="true"
        [[ "$layout" == "master-top" ]] && orientation="top"
        if [[ "$layout" == "master-center" ]]; then
            orientation="center"
            # Center Master has stacks on both sides, so the mouse-position-based
            # resize edge can make keyboard resizing appear to go the wrong way.
            smart_resizing="false"
        fi
        apply_base_layout "master" "master = { orientation = \"${orientation}\", smart_resizing = ${smart_resizing} }"
        ;;
    scroller|scrolling)
        leave_monocle
        apply_base_layout "scrolling"
        ;;
    monocle)
        # Hyprland has no native monocle layout; fullscreen is its focus-mode equivalent.
        hyprctl dispatch fullscreenstate 1 1 set
        ;;
    *)
        echo "Unknown layout: $layout" >&2
        exit 2
        ;;
esac

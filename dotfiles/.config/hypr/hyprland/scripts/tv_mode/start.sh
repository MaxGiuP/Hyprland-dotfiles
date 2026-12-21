#!/usr/bin/env bash
# Native TV home. Explicit Steam modes remain available for older shortcuts.
set -euo pipefail
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
case "${1:-home}" in
    gamepadui|bigpicture|steamdeck|steamos)
        if [[ -f "${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/tv-home/active" ]]; then
            exec "$HOME/.local/bin/tv-home" launch steam
        fi
        exec "${SCRIPT_DIR}/launch_steam.sh" "$1"
        ;;
esac
if [[ ! -x "$HOME/.local/bin/tv-home" ]]; then
    notify-send "TV Home" "Run the TV Home installer to build the native backend."
    exit 1
fi
systemctl --user start tv-home.service
for _ in {1..40}; do
    [[ -S "${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/tv-home/control.sock" ]] && break
    sleep 0.05
done
if ! result="$("$HOME/.local/bin/tv-home" home 2>&1)"; then
    notify-send "TV Home" "$result"
    printf '%s\n' "$result" >&2
    exit 1
fi

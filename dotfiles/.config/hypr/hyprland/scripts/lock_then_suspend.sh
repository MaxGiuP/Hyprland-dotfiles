#!/usr/bin/env bash
# Wait for the session lock instead of racing it with an independent sleep command.
set -euo pipefail
dir=$(dirname -- "$(realpath -- "$0")")
config=${1:-ii}
if "$dir/lock_with_quickshell.sh" "$config"; then
    for attempt in {1..40}; do
        if "$dir/quickshell_session_is_locked.sh" "$config"; then
            exec systemctl suspend
        fi
        sleep 0.1
    done
fi
notify-send -u critical 'Sleep cancelled' 'Could not confirm that the desktop was locked.' || true
exit 1

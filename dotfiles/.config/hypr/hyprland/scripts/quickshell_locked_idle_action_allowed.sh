#!/usr/bin/env sh

set -eu

QS_CONFIG="${1:-${QS_CONFIG:-ii}}"
QS_BIN="${QS_BIN:-}"
SCRIPT_DIR="$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)"
LOCK_STATUS_CMD="${LOCK_STATUS_CMD:-$SCRIPT_DIR/quickshell_session_is_locked.sh}"

# Suspend is only safe after a real session lock is active.
"$LOCK_STATUS_CMD" "$QS_CONFIG" || exit 1

if [ -z "$QS_BIN" ]; then
    for candidate in "$HOME/.local/bin/qs" "$HOME/.local/bin/quickshell" qs quickshell /usr/bin/qs /usr/bin/quickshell; do
        if command -v "$candidate" >/dev/null 2>&1; then
            QS_BIN="$(command -v "$candidate")"
            break
        fi
    done
fi

# Honor the lock-screen "Don't sleep" toggle (or disabled post-lock sleep).
# A missing or unresponsive shell fails open once already locked.
[ -n "$QS_BIN" ] || exit 0
sleep_inhibited="$(timeout 1s "$QS_BIN" -c "$QS_CONFIG" ipc prop get lock lockSleepInhibited 2>/dev/null)" || exit 0
[ "$sleep_inhibited" != "true" ]

#!/usr/bin/env sh

set -eu

QS_CONFIG="${1:-${QS_CONFIG:-ii}}"
SCRIPT_DIR="$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)"
LOCK_STATUS_CMD="${LOCK_STATUS_CMD:-$SCRIPT_DIR/quickshell_session_is_locked.sh}"

# Display power-off and suspend are only safe after a real session lock.
"$LOCK_STATUS_CMD" "$QS_CONFIG" || exit 1

exec "$SCRIPT_DIR/quickshell_idle_lock_allowed.sh" "$QS_CONFIG"

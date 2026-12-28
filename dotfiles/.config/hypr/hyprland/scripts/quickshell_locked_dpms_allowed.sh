#!/usr/bin/env sh

set -eu

QS_CONFIG="${1:-${QS_CONFIG:-ii}}"
SCRIPT_DIR="$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)"
LOCK_STATUS_CMD="${LOCK_STATUS_CMD:-$SCRIPT_DIR/quickshell_session_is_locked.sh}"

# Display power-off only runs after a real session lock is active.
"$LOCK_STATUS_CMD" "$QS_CONFIG" || exit 1

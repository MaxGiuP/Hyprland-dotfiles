#!/usr/bin/env sh

set -eu

QS_CONFIG="${1:-${QS_CONFIG:-ii}}"
QS_BIN="${QS_BIN:-}"

if [ -z "$QS_BIN" ]; then
    for candidate in "$HOME/.local/bin/qs" "$HOME/.local/bin/quickshell" qs quickshell /usr/bin/qs /usr/bin/quickshell; do
        if command -v "$candidate" >/dev/null 2>&1; then
            QS_BIN="$(command -v "$candidate")"
            break
        fi
    done
fi

# Only a positive coffee request or explicit auto-lock disable may suppress
# automatic locking. A missing or unresponsive shell must never disable locking.
[ -n "$QS_BIN" ] || exit 0
inhibited="$(timeout 1s "$QS_BIN" -c "$QS_CONFIG" ipc prop get lock idleInhibited 2>/dev/null)" || exit 0
[ "$inhibited" != "true" ] || exit 1
autolock="$(timeout 1s "$QS_BIN" -c "$QS_CONFIG" ipc prop get lock autoLockEnabled 2>/dev/null)" || exit 0
[ "$autolock" != "false" ]

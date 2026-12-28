#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
if [[ -f "${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/tv-home/active" ]]; then
    exec "$HOME/.local/bin/tv-home" stop
fi
exec "${SCRIPT_DIR}/start.sh"

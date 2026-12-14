#!/bin/sh
# No build at UI startup; build.sh installs the Rust helper first.
binary="${HOME}/.local/libexec/ii/ii-jev"
if [ ! -x "$binary" ]; then
    printf '%s\n' '{"ok":false,"error":"Jev helper is not built. Run the Jev build.sh script."}'
    exit 0
fi
exec "$binary" "$@"

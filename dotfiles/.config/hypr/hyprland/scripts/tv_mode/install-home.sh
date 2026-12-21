#!/usr/bin/env bash
# Build from tracked sources; install generated binaries outside the dotfiles.
set -euo pipefail
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
SOURCE_DIR="${SCRIPT_DIR}/../../rust/desktop-bridge"
cargo build --manifest-path "${SOURCE_DIR}/Cargo.toml" --release --locked \
    --bin tv-home --bin tv-mode-daemon
for binary in tv-home tv-mode-daemon; do
    # Atomic replacement is safe while the old daemon is running.
    install -Dm755 "${SOURCE_DIR}/target/release/${binary}" "$HOME/.local/bin/${binary}.new"
    mv -f "$HOME/.local/bin/${binary}.new" "$HOME/.local/bin/${binary}"
done
systemctl --user daemon-reload
systemctl --user try-restart tv-mode-daemon.service tv-home.service
printf '%s\n' 'TV Home installed. Connect the TV, then press Super+Shift+G.'

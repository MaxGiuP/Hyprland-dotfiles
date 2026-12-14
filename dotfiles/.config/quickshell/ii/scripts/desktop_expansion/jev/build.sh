#!/bin/sh
set -eu
base=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
cargo build --release --locked --manifest-path "$base/Cargo.toml"
install -Dm755 "$base/target/release/ii-jev" "$HOME/.local/libexec/ii/ii-jev"

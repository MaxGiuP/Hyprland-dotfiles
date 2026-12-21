#!/bin/sh
set -eu
cd "$(dirname "$0")"
cargo build --release --locked
install -m755 target/release/agent-desk agent-desk

#!/usr/bin/env bash
set -euo pipefail

SRC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUT_DIR="${HOME}/.local/lib/spa-0.2/bluez5"
mkdir -p "${OUT_DIR}"

gcc -O2 -fPIC -shared \
    -DCODEC_PLUGIN \
    $(pkg-config --cflags libspa-0.2 lc3 bluez) \
    "${SRC_DIR}/bap-codec-lc3.c" \
    "${SRC_DIR}/media-codecs.c" \
    $(pkg-config --libs lc3) \
    -o "${OUT_DIR}/libspa-codec-bluez5-lc3.so.tmp"

mv -f "${OUT_DIR}/libspa-codec-bluez5-lc3.so.tmp" "${OUT_DIR}/libspa-codec-bluez5-lc3.so"
echo "Built ${OUT_DIR}/libspa-codec-bluez5-lc3.so"

#!/usr/bin/env bash
set -euo pipefail

readonly source_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
readonly cache_root="${XDG_CACHE_HOME:-${HOME}/.cache}/quickshell/native/dmabuf-context-guard"
readonly build_dir="${cache_root}/build"
readonly install_prefix="${HOME}/.local"
readonly guard_lib="${install_prefix}/lib/quickshell/libqsdmabufguard.so"
readonly stamp_file="${cache_root}/fingerprint"
readonly lock_file="${cache_root}/build.lock"
readonly qt_lib_dir="$(pkg-config --variable=libdir Qt6Core)"
readonly egl_lib_dir="$(pkg-config --variable=libdir egl)"

mkdir -p -- "$cache_root"
exec 9>"$lock_file"
flock 9

fingerprint="$({
    sha256sum \
        "$source_dir/CMakeLists.txt" \
        "$source_dir/dmabuf_context_guard.cpp" \
        "$source_dir/dmabuf_context_guard.map"
    pkg-config --modversion Qt6Core Qt6Gui egl
    stat -Lc '%d:%i:%s:%Y %n' \
        "$qt_lib_dir/libQt6Core.so.6" \
        "$qt_lib_dir/libQt6Gui.so.6" \
        "$egl_lib_dir/libEGL.so.1"
} | sha256sum | awk '{print $1}')"

installed_fingerprint=""
if [[ -r "$stamp_file" ]]; then
    IFS= read -r installed_fingerprint < "$stamp_file" || true
fi

if [[ -f "$guard_lib" && "$installed_fingerprint" == "$fingerprint" ]]; then
    exit 0
fi

cmake -S "$source_dir" -B "$build_dir" -GNinja \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_INSTALL_PREFIX="$install_prefix"
cmake --build "$build_dir"
cmake --install "$build_dir"

temporary_stamp="${stamp_file}.${BASHPID}"
printf '%s\n' "$fingerprint" > "$temporary_stamp"
mv -f -- "$temporary_stamp" "$stamp_file"

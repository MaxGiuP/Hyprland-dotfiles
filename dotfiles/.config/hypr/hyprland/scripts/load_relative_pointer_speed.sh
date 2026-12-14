#!/usr/bin/env bash
set -euo pipefail

cache_dir=${XDG_CACHE_HOME:-$HOME/.cache}/hyprland/relative-pointer-speed
source_file=$(dirname -- "$(realpath -- "$0")")/../plugins/relative-pointer-speed/main.cpp
install -d -m 700 -- "$cache_dir"
exec 9>"$cache_dir/build.lock"
flock 9

plugins=$(hyprctl -j plugin list)
if jq -e 'any(.[]; .name == "relative-pointer-speed")' <<< "$plugins" >/dev/null; then
    exit 0
fi

abi=$(hyprctl -j version | jq -er '.abiHash | select(test("^[A-Za-z0-9._-]+$"))')
source_hash=$(sha256sum -- "$source_file")
plugin="$cache_dir/$abi-${source_hash%% *}.so"

if [[ ! -f $plugin ]]; then
    flags=$(pkg-config --cflags hyprland)
    read -r -a cflags <<< "$flags"
    build=$(mktemp -- "$cache_dir/build.XXXXXXXX.so")
    trap 'rm -f -- "$build"' EXIT
    "${CXX:-c++}" -std=c++26 -O2 -shared -fPIC "${cflags[@]}" "$source_file" -o "$build"
    mv -f -- "$build" "$plugin"
fi

reply=$(hyprctl plugin load "$plugin")
if [[ $reply != ok ]]; then
    printf 'Could not load relative pointer speed plugin. %s\n' "$reply" >&2
    exit 1
fi

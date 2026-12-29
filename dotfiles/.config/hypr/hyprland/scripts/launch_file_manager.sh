#!/usr/bin/env bash
set -euo pipefail

read_default_fm() {
    local mimeapps="${XDG_CONFIG_HOME:-$HOME/.config}/mimeapps.list"
    local in_section=0 line val
    if [[ -r "$mimeapps" ]]; then
        while IFS= read -r line || [[ -n "$line" ]]; do
            case "$line" in
                "[Default Applications]") in_section=1 ;;
                \[*\]) in_section=0 ;;
                inode/directory=*)
                    if (( in_section )); then
                        val="${line#inode/directory=}"
                        val="${val%%;*}"
                        val="${val%$'\r'}"
                        if [[ -n "$val" ]]; then
                            printf '%s\n' "$val"
                            return 0
                        fi
                    fi
                    ;;
            esac
        done < "$mimeapps"
    fi
    xdg-mime query default inode/directory 2>/dev/null || true
}

default_fm="$(read_default_fm)"

case "$default_fm" in
    lunar.desktop)
        exec "$HOME/.local/opt/lunar/rs/target/release/lunar"
        ;;
    org.gnome.Nautilus.desktop)
        exec nautilus --new-window
        ;;
    org.kde.dolphin.desktop)
        exec dolphin
        ;;
    *)
        if [[ -n "$default_fm" ]]; then
            desktop_id="${default_fm%.desktop}"
            if gtk-launch "$desktop_id" >/dev/null 2>&1; then
                exit 0
            fi
        fi
        exec "$HOME/.config/hypr/hyprland/scripts/launch_first_available.sh" \
            "lunar" "nautilus --new-window" "dolphin" "pcmanfm-qt" "kitty -1 fish -c yazi"
        ;;
esac

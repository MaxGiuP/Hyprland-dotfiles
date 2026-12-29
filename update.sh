#!/usr/bin/env bash
# =============================================================================
# update.sh — Capture live system configs back INTO this repo
#
# Usage:
#   bash update.sh                       # interactive sync (skip config.json personal fields)
#   bash update.sh -y                    # non-interactive sync + commit + push
#   bash update.sh -n                    # dry-run
#   bash update.sh -s                    # sync only (no commit/push)
#   bash update.sh --include-config-json # sanitize & update repo config.json template
# =============================================================================

set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEST_DIR="$REPO_DIR/dotfiles/.config"

RSYNC_ARGS=(
    -a
    --no-owner
    --no-group
    --exclude=__pycache__/
    --exclude=*.pyc
    --exclude=.pytest_cache/
    --exclude=codemap.json
    --exclude=manifest.json
    --exclude=credentials/
    --exclude='*.bak'
    --exclude='*.bak.*'
    --exclude='*.old'
    --exclude='*.new'
    --exclude='.claude/'
    --exclude=.git/
    --exclude=target/
    --exclude=desktop_positions.json
    --exclude=caelestia.bak/
    --exclude=monitor_layout.lua
    --exclude=peripherals.lua
    --exclude=plugins.d/
    --exclude=enabled-plugins.txt
    --exclude=installed_listfile
    --exclude=dotfiles-repo-path
    --exclude=proc-manager/proc-manager
    --exclude=agent-desk/agent-desk
    --exclude=tv-home/
    --exclude=scripts/tv_mode/
    --exclude=start_input_remapper_mechlands_m75.sh
    --exclude=50-combined-stereo.conf
    --exclude=50-desktop-hdmi.conf
    --exclude=anon_inode:*
    --exclude=pipe:*
    --exclude=socket:*
)

MANAGED=(
    hypr
    quickshell
    illogical-impulse
    pkgtrim
    omarchy-apps
    rofi
    kitty
    foot
    dunst
    wlogout
    swaylock
    swaync
    gtk-3.0
    gtk-4.0
    Kvantum
    nwg-look
    fish
    pipewire
    wireplumber
    udiskie
    systemd
    user-tmpfiles.d
)

if [[ -t 1 ]]; then
    RED='\033[0;31m' YLW='\033[0;33m' GRN='\033[0;32m'
    CYN='\033[0;36m' BLD='\033[1m'    NC='\033[0m'
else
    RED='' YLW='' GRN='' CYN='' BLD='' NC=''
fi

info()  { echo -e "${CYN}  →  ${*}${NC}"; }
ok()    { echo -e "${GRN}  ✓  ${*}${NC}"; }
warn()  { echo -e "${YLW}  !  ${*}${NC}"; }
err()   { echo -e "${RED}  ✗  ${*}${NC}" >&2; }
hdr()   { echo -e "\n${BLD}${*}${NC}"; }

confirm() {
    local msg="$1" default="${2:-y}" prompt
    [[ "$default" == "y" ]] && prompt="[Y/n]" || prompt="[y/N]"
    read -rp "$(echo -e "    ${YLW}${msg} ${prompt}${NC} ")" ans
    case "${ans:-$default}" in [Yy]*) return 0 ;; *) return 1 ;; esac
}

YES=0; DRY=0; SYNC_ONLY=0; INCLUDE_CONFIG_JSON=0
for arg in "$@"; do
    case "$arg" in
        -y|--yes)                    YES=1 ;;
        -n|--dry-run)                DRY=1 ;;
        -s|--sync-only|--no-commit)  SYNC_ONLY=1 ;;
        --include-config-json)       INCLUDE_CONFIG_JSON=1 ;;
        -h|--help)
            sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'
            exit 0 ;;
        *) err "Unknown argument: $arg"; exit 1 ;;
    esac
done

[[ -d "$REPO_DIR/.git" ]] || { err "Not a git repo: $REPO_DIR"; exit 1; }

echo ""
echo -e "${BLD}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo -e "${BLD} Hyprland Dotfiles — UPDATE (system → repo)${NC}"
echo -e "${BLD}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
[[ $DRY -eq 1 ]] && warn "DRY-RUN mode — nothing will be written"
echo ""

[[ $YES -eq 0 && $DRY -eq 0 ]] && ! confirm "Continue?" && { echo "Aborted."; exit 0; }

synced=()
skipped=()

for cfg in "${MANAGED[@]}"; do
    src="$HOME/.config/$cfg"
    dst="$DEST_DIR/$cfg"
    sync_args=("${RSYNC_ARGS[@]}")
    case "$cfg" in
        systemd|user-tmpfiles.d)
            sync_args+=(--existing --checksum --no-times --omit-dir-times)
            ;;
        illogical-impulse)
            sync_args+=(--exclude=config.json)
            ;;
        *)
            sync_args+=(--delete)
            ;;
    esac

    if [[ ! -d "$src" ]]; then
        warn "$cfg — not found in ~/.config/, skipping"
        skipped+=("$cfg")
        continue
    fi

    hdr "  $cfg"
    if [[ -d "$dst" ]]; then
        changed=$(rsync "${sync_args[@]}" -rin \
            "$src/" "$dst/" 2>/dev/null | grep -v '^\.' | head -20 || true)
        if [[ -z "$changed" ]]; then
            ok "$cfg — already up to date"
            synced+=("$cfg")
            continue
        fi
        echo -e "    ${YLW}Changes:${NC}"
        echo "$changed" | sed 's/^/      /'
    else
        info "$cfg — new (not yet in repo)"
    fi

    if [[ $DRY -eq 1 ]]; then
        info "$cfg — skipped (dry-run)"
        continue
    fi
    if [[ $YES -eq 0 ]]; then
        confirm "Sync $cfg?" || { warn "$cfg — skipped by user"; skipped+=("$cfg"); continue; }
    fi

    mkdir -p "$dst"
    rsync "${sync_args[@]}" "$src/" "$dst/"
    ok "$cfg synced"
    synced+=("$cfg")
done

if [[ $INCLUDE_CONFIG_JSON -eq 1 && $DRY -eq 0 && -f "$HOME/.config/illogical-impulse/config.json" ]]; then
    python3 "$REPO_DIR/scripts/sanitize_config.py" \
        "$HOME/.config/illogical-impulse/config.json" \
        "$DEST_DIR/illogical-impulse/config.json"
    ok "Sanitized config.json captured"
fi

# Sanitize auto-generated home paths in tracked files
if [[ $DRY -eq 0 ]]; then
    python3 - "$REPO_DIR" "$HOME" <<'PY'
from pathlib import Path
import sys
repo = Path(sys.argv[1])
home = sys.argv[2]
for rel in (
    "dotfiles/.config/dunst/dunstrc",
    "dotfiles/.config/gtk-3.0/quickshell/colors.css",
    "dotfiles/.config/gtk-4.0/gtk.css",
    "dotfiles/.config/gtk-4.0/gtk-dark.css",
    "dotfiles/.config/gtk-4.0/quickshell/colors.css",
):
    p = repo / rel
    if p.is_file():
        t = p.read_text(encoding="utf-8")
        if home + "/" in t:
            p.write_text(t.replace(home + "/", "~/"), encoding="utf-8")
hlc = repo / "dotfiles/.config/hypr/hyprlock/colors.conf"
if hlc.is_file():
    t = hlc.read_text(encoding="utf-8")
    if home + "/" in t:
        hlc.write_text(t.replace(home + "/", "$HOME/"), encoding="utf-8")
PY
fi

# Portability check: warn if any /home/<user> path leaked into tracked dotfiles/plugins
leaks=$(git -C "$REPO_DIR" grep -n -E "/home/[a-zA-Z0-9._-]+/" dotfiles/ plugins/ -- ':!*/tests/*' 2>/dev/null || true)
if [[ -n "$leaks" ]]; then
    warn "Portability check found hardcoded /home/<user>/ paths:"
    echo "$leaks" | head -20 | sed 's/^/      /'
else
    ok "Portability check passed (zero hardcoded /home/<user>/ paths)"
fi

[[ $DRY -eq 1 ]] && { echo ""; warn "Dry-run complete — no files were changed."; exit 0; }

echo ""
cd "$REPO_DIR"
git_status=$(git status --short 2>/dev/null || true)
if [[ -z "$git_status" ]]; then
    ok "Git: nothing to commit — repo already matches system"
    exit 0
fi

hdr "  Git status"
echo "$git_status" | head -30 | sed 's/^/    /'

if [[ $SYNC_ONLY -eq 1 ]]; then
    info "Sync-only complete — review git status before committing/pushing."
    exit 0
fi

if [[ $YES -eq 1 ]] || confirm "Commit these changes?"; then
    msg=""
    if [[ $YES -eq 0 ]]; then
        read -rp "$(echo -e "    ${CYN}Commit message (leave blank for auto): ${NC}")" msg || true
    fi
    if [[ -z "$msg" ]]; then
        msg="Update dotfiles from system"
    fi
    git add -A
    git commit -m "$msg"
    ok "Committed"
    if [[ $YES -eq 1 ]] || confirm "Push to remote?"; then
        git push
        ok "Pushed"
    fi
fi

#!/usr/bin/env bash
# =============================================================================
# install.sh — Install MaxGiuP/Hyprland-dotfiles into your live system
#
# Usage:
#   bash install.sh                       # interactive config + helper install
#   bash install.sh -y                    # non-interactive install
#   bash install.sh -n                    # dry-run (show changes, touch nothing)
#   bash install.sh --bootstrap           # full fresh-Arch bootstrap (packages,
#                                         #   venv, native plugins, Rust bins,
#                                         #   configs, plugins, systemd units)
#   bash install.sh --configs-only        # only copy configs & helpers
#   bash install.sh --with-settingsd      # also build/install ii-settingsd
#   bash install.sh --plugins a,b,c       # enable specific plugins
#   bash install.sh --no-auto-plugins     # skip hardware auto-plugin detection
#   bash install.sh --overwrite-config    # overwrite existing config.json
# =============================================================================

set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC_DIR="$REPO_DIR/dotfiles/.config"
WALLPAPER_SRC="$REPO_DIR/wallpapers/dynamic-system"
WALLPAPER_DST="$HOME/Pictures/Wallpapers/dynamic-system"
SETTINGSD_SRC="$REPO_DIR/tools/ii-settingsd"
SETTINGSD_BIN_DST="$HOME/.local/bin/ii-settingsd"
SETTINGSD_UNIT_DST="$HOME/.config/systemd/user/ii-settingsd.service"
SETTINGSD_DOC_DST="$HOME/.local/share/doc/ii-settingsd/README.md"
BRIDGE_SRC="$REPO_DIR/dotfiles/.config/hypr/hyprland/rust/desktop-bridge"
PROCMGR_SRC="$REPO_DIR/dotfiles/.config/quickshell/ii/scripts/desktop_expansion/proc-manager"
AGENTDESK_SRC="$REPO_DIR/dotfiles/.config/quickshell/ii/scripts/desktop_expansion/agent-desk"
IIFAST_SRC="$REPO_DIR/tools/ii-fast"
PHONELINK_SRC="$REPO_DIR/tools/phonelink"
LUNAR_SRC="$REPO_DIR/tools/lunar"
VENV_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/quickshell/.venv"

# Never deploy editor state, backups, build trees, or machine-local hardware state.
RSYNC_EXCLUDES=(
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
    --exclude='.git/'
    --exclude='target/'
    --exclude='desktop_positions.json'
    --exclude='caelestia.bak/'
    --exclude='monitor_layout.lua'
    --exclude='peripherals.lua'
    --exclude='plugins.d/'
    --exclude='enabled-plugins.txt'
    --exclude='installed_listfile'
    --exclude='proc-manager/proc-manager'
    --exclude='agent-desk/agent-desk'
    --exclude='anon_inode:*'
    --exclude='pipe:*'
    --exclude='socket:*'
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

CORE_SYSTEMD_ENABLE=(
    quickshell.service
    ii-clipboard-capture.service
    ii-events.timer
    ii-usage.timer
    ii-recovery.timer
    ii-storage-check.timer
    ii-nvme-health.timer
    quickshell-dynamic-wallpaper.service
    bt-audio-guard.service
    ii-settings.service
    game-qa-watch.service
    phonelinkd.service
    lunar.service
)

# ── Colour helpers ────────────────────────────────────────────────────────────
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
    local msg="$1"
    local default="${2:-y}"
    local prompt
    [[ "$default" == "y" ]] && prompt="[Y/n]" || prompt="[y/N]"
    read -rp "$(echo -e "    ${YLW}${msg} ${prompt}${NC} ")" ans
    case "${ans:-$default}" in [Yy]*) return 0 ;; *) return 1 ;; esac
}

backup_file() {
    local target="$1"
    if [[ -e "$target" || -L "$target" ]]; then
        local stamp
        stamp=$(date +%Y%m%d_%H%M%S)
        while [[ -e ${target}.bak.${stamp} || -L ${target}.bak.${stamp} ]]; do stamp+=".1"; done
        mv -- "$target" "${target}.bak.${stamp}"
        warn "Backed up existing $(basename "$target") → $(basename "${target}.bak.${stamp}")"
    fi
}

read_pkg_list() {
    local file="$1"
    grep -vE '^\s*(#|$)' "$file"
}

# ── Parse arguments ───────────────────────────────────────────────────────────
YES=0; DRY=0; WITH_SETTINGSD=0; BOOTSTRAP=0; CONFIGS_ONLY=0
NO_AUTO_PLUGINS=0; OVERWRITE_CONFIG=0; PLUGINS_ARG=""

while [[ $# -gt 0 ]]; do
    case "$1" in
        -y|--yes)            YES=1 ;;
        -n|--dry-run)        DRY=1 ;;
        --bootstrap)         BOOTSTRAP=1; WITH_SETTINGSD=1 ;;
        --configs-only)      CONFIGS_ONLY=1 ;;
        --with-settingsd)    WITH_SETTINGSD=1 ;;
        --no-auto-plugins)   NO_AUTO_PLUGINS=1 ;;
        --overwrite-config)  OVERWRITE_CONFIG=1 ;;
        --plugins)
            shift
            [[ $# -gt 0 ]] || { err "--plugins requires a comma-separated list"; exit 1; }
            PLUGINS_ARG="$1"
            ;;
        --plugins=*)         PLUGINS_ARG="${1#--plugins=}" ;;
        -h|--help)
            sed -n '2,18p' "$0" | sed 's/^# \{0,1\}//'
            exit 0 ;;
        *) err "Unknown argument: $1"; exit 1 ;;
    esac
    shift
done

[[ -d "$SRC_DIR" ]] || { err "dotfiles/.config not found — is this the right repo?"; exit 1; }

echo ""
echo -e "${BLD}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo -e "${BLD} Hyprland Dotfiles — INSTALL (repo → system)${NC}"
echo -e "${BLD}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo ""
echo -e "  Repo      : ${CYN}$REPO_DIR${NC}"
echo -e "  Target    : ${CYN}$HOME/.config${NC}"
[[ $BOOTSTRAP -eq 1 ]] && info "Mode: full fresh-Arch bootstrap"
[[ $CONFIGS_ONLY -eq 1 ]] && info "Mode: configs & helpers only"
[[ $DRY -eq 1 ]] && warn "DRY-RUN mode — nothing will be written"
echo ""

[[ $YES -eq 0 && $DRY -eq 0 ]] && ! confirm "Proceed with installation?" && { echo "Aborted."; exit 0; }

installed=()
skipped=()

# ── Phase 1: Packages & Python venv (--bootstrap) ────────────────────────────
if [[ $BOOTSTRAP -eq 1 && $CONFIGS_ONLY -eq 0 ]]; then
    hdr "  Packages (Arch pacman + AUR)"
    if [[ -f "$REPO_DIR/packages/arch-pacman.txt" ]] && command -v pacman >/dev/null 2>&1; then
        mapfile -t pacman_pkgs < <(read_pkg_list "$REPO_DIR/packages/arch-pacman.txt")
        if [[ $DRY -eq 1 ]]; then
            info "Would install ${#pacman_pkgs[@]} pacman packages"
        else
            sudo pacman -S --needed --noconfirm "${pacman_pkgs[@]}"
            ok "Official Arch packages installed"
            installed+=("arch-pacman")
        fi
    else
        warn "pacman not available or packages/arch-pacman.txt missing — skipping"
    fi

    aur_helper=""
    for helper in yay paru; do
        command -v "$helper" >/dev/null 2>&1 && { aur_helper="$helper"; break; }
    done
    if [[ -n "$aur_helper" && -f "$REPO_DIR/packages/arch-aur.txt" ]]; then
        mapfile -t raw_aur < <(read_pkg_list "$REPO_DIR/packages/arch-aur.txt")
        aur_pkgs=()
        for p in "${raw_aur[@]}"; do
            if [[ "$p" == "quickshell-git" ]] && { command -v qs >/dev/null 2>&1 || command -v quickshell >/dev/null 2>&1; }; then
                info "quickshell already installed — skipping $p"
                continue
            fi
            aur_pkgs+=("$p")
        done
        if [[ ${#aur_pkgs[@]} -gt 0 ]]; then
            if [[ $DRY -eq 1 ]]; then
                info "Would install AUR packages via $aur_helper: ${aur_pkgs[*]}"
            else
                "$aur_helper" -S --needed --noconfirm "${aur_pkgs[@]}"
                ok "AUR packages installed"
                installed+=("arch-aur")
            fi
        fi
    else
        warn "No AUR helper (yay/paru) found — install packages/arch-aur.txt manually if needed"
    fi

    hdr "  Python virtual environment ($VENV_DIR)"
    if [[ $DRY -eq 1 ]]; then
        info "Would create/update Python venv at $VENV_DIR"
    elif command -v python3 >/dev/null 2>&1; then
        python3 -m venv "$VENV_DIR"
        if [[ -f "$REPO_DIR/packages/python-venv.txt" ]]; then
            "$VENV_DIR/bin/pip" install --upgrade pip >/dev/null
            "$VENV_DIR/bin/pip" install -r "$REPO_DIR/packages/python-venv.txt"
        fi
        ok "Python venv ready"
        installed+=("python-venv")
    fi
fi

# ── Phase 2: Helper scripts & desktop launchers ──────────────────────────────
hdr "  Desktop helpers & launchers (~/.local)"
if [[ $DRY -eq 1 || $YES -eq 1 ]] || confirm "Install desktop helpers, ii-plugin, and launchers into ~/.local?"; then
    if [[ -d "$REPO_DIR/dotfiles/.local/bin" ]]; then
        for src in "$REPO_DIR/dotfiles/.local/bin/"*; do
            [[ -f "$src" && ! -L "$src" ]] || continue
            name="$(basename "$src")"
            dst="$HOME/.local/bin/$name"
            if [[ -f "$dst" && ! -L "$dst" ]] && cmp -s "$src" "$dst" && [[ -x "$dst" ]]; then
                continue
            fi
            info "$name → $dst"
            [[ $DRY -eq 0 ]] || continue
            backup_file "$dst"
            install -Dm755 "$src" "$dst"
        done
    fi
    if [[ -f "$REPO_DIR/ii-plugin" ]]; then
        dst="$HOME/.local/bin/ii-plugin"
        if [[ $DRY -eq 0 ]]; then
            install -Dm755 "$REPO_DIR/ii-plugin" "$dst"
            mkdir -p "$HOME/.config/illogical-impulse"
            printf '%s\n' "$REPO_DIR" > "$HOME/.config/illogical-impulse/dotfiles-repo-path"
        else
            info "ii-plugin → $dst"
        fi
    fi
    if [[ -d "$REPO_DIR/dotfiles/.local/share/applications" ]]; then
        for src in "$REPO_DIR/dotfiles/.local/share/applications/"*.desktop; do
            [[ -f "$src" && ! -L "$src" ]] || continue
            name="$(basename "$src")"
            dst="$HOME/.local/share/applications/$name"
            if [[ -f "$dst" && ! -L "$dst" ]] && cmp -s "$src" "$dst"; then
                continue
            fi
            info "$name → $dst"
            [[ $DRY -eq 0 ]] || continue
            backup_file "$dst"
            install -Dm644 "$src" "$dst"
        done
    fi
    if [[ -d "$REPO_DIR/dotfiles/.local/share/icons/hicolor/scalable/apps" ]]; then
        for src in "$REPO_DIR/dotfiles/.local/share/icons/hicolor/scalable/apps/"*.svg; do
            [[ -f "$src" && ! -L "$src" ]] || continue
            name="$(basename "$src")"
            dst="$HOME/.local/share/icons/hicolor/scalable/apps/$name"
            if [[ -f "$dst" && ! -L "$dst" ]] && cmp -s "$src" "$dst"; then
                continue
            fi
            info "$name → $dst"
            [[ $DRY -eq 0 ]] || continue
            backup_file "$dst"
            install -Dm644 "$src" "$dst"
        done
    fi
    [[ $DRY -eq 1 ]] || installed+=("desktop-helpers")
else
    skipped+=("desktop-helpers")
fi

# ── Phase 3: Dotfiles configs ─────────────────────────────────────────────────
for cfg in "${MANAGED[@]}"; do
    src="$SRC_DIR/$cfg"
    dst="$HOME/.config/$cfg"
    sync_mode_args=(--delete)
    extra_excludes=()
    case "$cfg" in
        systemd|user-tmpfiles.d)
            sync_mode_args=(--checksum --no-times --omit-dir-times)
            ;;
        illogical-impulse)
            # Preserve existing user config.json on upgrades unless --overwrite-config is given.
            if [[ $OVERWRITE_CONFIG -eq 0 && -f "$dst/config.json" ]]; then
                extra_excludes+=(--exclude=config.json)
            fi
            ;;
    esac

    if [[ ! -d "$src" ]]; then
        warn "$cfg — not in repo, skipping"
        skipped+=("$cfg")
        continue
    fi

    hdr "  $cfg"
    if [[ -d "$dst" ]]; then
        changed=$(rsync -rin "${sync_mode_args[@]}" "${RSYNC_EXCLUDES[@]}" "${extra_excludes[@]}" \
            "$src/" "$dst/" 2>/dev/null | grep -v '^\.' | head -20 || true)
        if [[ -z "$changed" ]]; then
            ok "$cfg — already up to date"
            installed+=("$cfg")
            continue
        fi
        echo -e "    ${YLW}Changes that will be applied:${NC}"
        echo "$changed" | sed 's/^/      /'
    else
        info "$cfg — new install"
    fi

    if [[ $DRY -eq 1 ]]; then
        info "$cfg — skipped (dry-run)"
        continue
    fi
    if [[ $YES -eq 0 ]]; then
        confirm "Install $cfg?" || { warn "$cfg — skipped by user"; skipped+=("$cfg"); continue; }
    fi

    backup=""
    if [[ -L "$dst" || ( -e "$dst" && ! -d "$dst" ) ]]; then
        backup_file "$dst"
    elif [[ -d "$dst" ]]; then
        stamp=$(date +%Y%m%d_%H%M%S)
        backup="${dst}.bak.${stamp}"
        [[ ! -e "$backup" ]] || backup="${backup}.$$"
        mkdir -p "$backup"
    fi
    mkdir -p "$dst"
    if [[ -n "$backup" ]]; then
        rsync -a "${sync_mode_args[@]}" --no-owner --no-group --backup --backup-dir="$backup" \
            "${RSYNC_EXCLUDES[@]}" "${extra_excludes[@]}" "$src/" "$dst/"
        if find "$backup" -mindepth 1 -print -quit | grep -q .; then
            warn "Backed up replaced files → $(basename "$backup")"
        else
            rmdir -- "$backup"
        fi
    else
        rsync -a "${sync_mode_args[@]}" --no-owner --no-group \
            "${RSYNC_EXCLUDES[@]}" "${extra_excludes[@]}" "$src/" "$dst/"
    fi
    ok "$cfg installed"
    installed+=("$cfg")
done

# Materialize __HOME__ placeholder in freshly seeded config.json
if [[ $DRY -eq 0 && -f "$HOME/.config/illogical-impulse/config.json" ]]; then
    if grep -q '__HOME__' "$HOME/.config/illogical-impulse/config.json"; then
        python3 - "$HOME/.config/illogical-impulse/config.json" "$HOME" <<'PY'
import sys
from pathlib import Path
p = Path(sys.argv[1])
p.write_text(p.read_text(encoding="utf-8").replace("__HOME__", sys.argv[2]), encoding="utf-8")
PY
        ok "Expanded __HOME__ paths in ~/.config/illogical-impulse/config.json"
    fi
fi

# Seed a minimal Material You colors.json on fresh installs so every surface starts themed
if [[ $DRY -eq 0 ]]; then
    gen_dir="${XDG_STATE_HOME:-$HOME/.local/state}/quickshell/user/generated"
    if [[ ! -f "$gen_dir/colors.json" ]]; then
        mkdir -p "$gen_dir"
        cat > "$gen_dir/colors.json" <<'EOF'
{
  "darkmode": true,
  "background": "#131314",
  "surface": "#131314",
  "surface_container": "#1e1f20",
  "surface_container_high": "#282a2c",
  "primary": "#a8c7fa",
  "on_primary": "#062e6f",
  "primary_container": "#0842a0",
  "secondary": "#bec7d5",
  "tertiary": "#c2e7ff",
  "on_surface": "#e3e3e3",
  "on_surface_variant": "#c4c7c5",
  "outline": "#8e918f",
  "outline_variant": "#444746",
  "error": "#f2b8b5"
}
EOF
        ok "Seeded default Material You palette ($gen_dir/colors.json)"
    fi
fi

# ── Phase 4: Curated dynamic wallpaper set ────────────────────────────────────
if [[ -d "$WALLPAPER_SRC" ]]; then
    hdr "  dynamic wallpapers"
    wallpaper_changes=""
    for period in morning day evening night; do
        period_changes=$(rsync -rin --delete \
            "$WALLPAPER_SRC/$period/" "$WALLPAPER_DST/$period/" 2>/dev/null || true)
        [[ -n "$period_changes" ]] && wallpaper_changes+="${period}:\n${period_changes}\n"
    done
    if [[ -z "$wallpaper_changes" ]]; then
        ok "dynamic wallpapers — already up to date"
        installed+=("dynamic-wallpapers")
    elif [[ $DRY -eq 1 ]]; then
        info "dynamic wallpapers — skipped (dry-run)"
    elif [[ $YES -eq 1 ]] || confirm "Install curated dynamic wallpapers?"; then
        stamp=$(date +%Y%m%d_%H%M%S)
        archive_dir="$WALLPAPER_DST/archive-$stamp"
        install -d "$archive_dir"
        for period in morning day evening night; do
            install -d "$WALLPAPER_DST/$period" "$archive_dir/$period"
            find "$WALLPAPER_DST/$period" -maxdepth 1 -type f \
                -exec mv -t "$archive_dir/$period" -- {} +
            rsync -a "$WALLPAPER_SRC/$period/" "$WALLPAPER_DST/$period/"
        done
        ok "dynamic wallpapers installed"
        installed+=("dynamic-wallpapers")
    else
        skipped+=("dynamic-wallpapers")
    fi
fi

# ── Phase 5: Native Qt6/EGL plugins & Rust helpers ───────────────────────────
if [[ $CONFIGS_ONLY -eq 0 && $DRY -eq 0 ]]; then
    hdr "  Native plugins & Rust helpers"
    if command -v cmake >/dev/null 2>&1 && command -v ninja >/dev/null 2>&1; then
        for build_sh in \
            "$HOME/.config/quickshell/ii/native/notification-activation/build.sh" \
            "$HOME/.config/quickshell/ii/native/dmabuf-context-guard/build.sh"; do
            if [[ -x "$build_sh" ]]; then
                info "Building $(basename "$(dirname "$build_sh")")..."
                if "$build_sh"; then
                    ok "Built $(basename "$(dirname "$build_sh")")"
                else
                    warn "Failed to build $(basename "$(dirname "$build_sh")") — check Qt6/Wayland dev headers"
                fi
            fi
        done
    else
        warn "cmake/ninja not found — native Quickshell plugins will build on first launch once installed"
    fi

    if command -v cargo >/dev/null 2>&1; then
        if [[ -f "$PROCMGR_SRC/Cargo.toml" ]]; then
            info "Building proc-manager..."
            if cargo build --release --locked --manifest-path "$PROCMGR_SRC/Cargo.toml" \
                --target-dir "$PROCMGR_SRC/target"; then
                install -Dm755 "$PROCMGR_SRC/target/release/proc-manager" "$HOME/.local/bin/proc-manager"
                ok "proc-manager installed"
                installed+=("proc-manager")
            else
                warn "proc-manager build failed"
            fi
        fi
        if [[ -x "$HOME/.config/quickshell/ii/scripts/desktop_expansion/agent-desk/build.sh" ]]; then
            info "Building agent-desk..."
            if "$HOME/.config/quickshell/ii/scripts/desktop_expansion/agent-desk/build.sh"; then
                ok "agent-desk built"
                installed+=("agent-desk")
            else
                warn "agent-desk build failed"
            fi
        fi
        if [[ -f "$IIFAST_SRC/Cargo.toml" ]]; then
            info "Building ii-fast..."
            if cargo build --release --locked --manifest-path "$IIFAST_SRC/Cargo.toml" \
                --target-dir "$IIFAST_SRC/target"; then
                install -Dm755 "$IIFAST_SRC/target/release/ii-fast" "$HOME/.local/bin/ii-fast"
                ok "ii-fast installed"
                installed+=("ii-fast")
            else
                warn "ii-fast build failed"
            fi
        fi
        if [[ -f "$PHONELINK_SRC/Cargo.toml" ]]; then
            info "Building Phone Link (phonelink, phonelinkd, phonelinkctl)..."
            if cargo build --release --locked --manifest-path "$PHONELINK_SRC/Cargo.toml" \
                --target-dir "$PHONELINK_SRC/target"; then
                install -Dm755 "$PHONELINK_SRC/target/release/phonelink" "$HOME/.local/bin/phonelink"
                install -Dm755 "$PHONELINK_SRC/target/release/phonelinkd" "$HOME/.local/bin/phonelinkd"
                install -Dm755 "$PHONELINK_SRC/target/release/phonelinkctl" "$HOME/.local/bin/phonelinkctl"
                ok "Phone Link binaries installed"
                installed+=("phonelink")
            else
                warn "Phone Link build failed"
            fi
        fi
        if [[ -f "$LUNAR_SRC/rs/Cargo.toml" ]]; then
            info "Syncing & building Lunar file manager..."
            mkdir -p "$HOME/.local/opt/lunar"
            rsync -a --exclude='target/' --exclude='.git/' "$LUNAR_SRC/" "$HOME/.local/opt/lunar/"
            if cargo build --release --locked --manifest-path "$HOME/.local/opt/lunar/rs/Cargo.toml"; then
                mkdir -p "$HOME/.local/bin" "$HOME/.local/share/dbus-1/services"
                ln -sf "$HOME/.local/opt/lunar/rs/target/release/lunar" "$HOME/.local/bin/lunar"
                printf '[D-BUS Service]\nName=org.freedesktop.FileManager1\nExec=%s/.local/opt/lunar/rs/target/release/lunar --service\n' "$HOME" \
                    > "$HOME/.local/share/dbus-1/services/org.freedesktop.FileManager1.service"
                ok "Lunar installed"
                installed+=("lunar")
            else
                warn "Lunar build failed"
            fi
        fi
        if [[ $WITH_SETTINGSD -eq 1 && -f "$SETTINGSD_SRC/Cargo.toml" ]]; then
            info "Building ii-settingsd..."
            cargo build --release --locked --manifest-path "$SETTINGSD_SRC/Cargo.toml" \
                --target-dir "$SETTINGSD_SRC/target"
            install -Dm755 "$SETTINGSD_SRC/target/release/ii-settingsd" "$SETTINGSD_BIN_DST"
            install -Dm644 "$SETTINGSD_SRC/systemd/ii-settingsd.service" "$SETTINGSD_UNIT_DST"
            install -Dm644 "$SETTINGSD_SRC/README.md" "$SETTINGSD_DOC_DST"
            ok "ii-settingsd installed"
            installed+=("ii-settingsd")
        fi
    elif [[ $WITH_SETTINGSD -eq 1 ]]; then
        err "Cargo is required to build Rust helpers / ii-settingsd"
        exit 1
    fi

    # Optional PipeWire BAP/LC3 plugin (best-effort)
    lc3_build="$HOME/.config/pipewire/spa-plugins/bap-lc3-hifi-duplex/build.sh"
    if [[ -x "$lc3_build" ]] && pkg-config --exists libspa-0.2 lc3 bluez 2>/dev/null; then
        info "Building optional PipeWire LC3 plugin..."
        "$lc3_build" && ok "LC3 SPA plugin built" || warn "LC3 SPA plugin build skipped"
    fi
fi

# ── Phase 6: Hardware auto-detected & requested plugins ──────────────────────
if [[ $DRY -eq 0 && -x "$REPO_DIR/ii-plugin" ]]; then
    hdr "  Plugins"
    plugins_to_enable=()
    if [[ -n "$PLUGINS_ARG" ]]; then
        IFS=',' read -r -a plugins_to_enable <<< "$PLUGINS_ARG"
    elif [[ $NO_AUTO_PLUGINS -eq 0 ]]; then
        mapfile -t detected < <(II_DOTFILES_REPO="$REPO_DIR" "$REPO_DIR/ii-plugin" detect || true)
        for pid in "${detected[@]}"; do
            [[ -n "$pid" ]] || continue
            if [[ $YES -eq 1 ]] || confirm "Auto-detected plugin '$pid' for this hardware — enable it?"; then
                plugins_to_enable+=("$pid")
            fi
        done
    fi
    if [[ ${#plugins_to_enable[@]} -gt 0 ]]; then
        plugin_flags=(--no-reload)
        [[ $CONFIGS_ONLY -eq 1 ]] && plugin_flags+=(--skip-build)
        II_DOTFILES_REPO="$REPO_DIR" "$REPO_DIR/ii-plugin" enable "${plugin_flags[@]}" "${plugins_to_enable[@]}"
        installed+=("plugins:${plugins_to_enable[*]}")
    else
        info "No extra plugins enabled (manage anytime with: ii-plugin list | enable | disable)"
    fi
fi

# ── Phase 7: Enable core systemd user units ──────────────────────────────────
if [[ $DRY -eq 0 && $CONFIGS_ONLY -eq 0 && " ${installed[*]} " == *" systemd "* ]] \
        && command -v systemctl >/dev/null 2>&1; then
    hdr "  Systemd user units"
    systemctl --user daemon-reload || true
    for unit in "${CORE_SYSTEMD_ENABLE[@]}"; do
        if [[ -f "$HOME/.config/systemd/user/$unit" ]]; then
            systemctl --user enable "$unit" >/dev/null 2>&1 && ok "Enabled $unit" || warn "Could not enable $unit"
        fi
    done
    if [[ -f "$SETTINGSD_UNIT_DST" ]]; then
        systemctl --user enable --now ii-settingsd.service >/dev/null 2>&1 && ok "Enabled ii-settingsd.service" || true
    fi
elif [[ $DRY -eq 0 && -d "$HOME/.config/systemd/user" ]] && command -v systemctl >/dev/null 2>&1; then
    systemctl --user daemon-reload >/dev/null 2>&1 || true
fi

# ── Summary ───────────────────────────────────────────────────────────────────
echo ""
echo -e "${BLD}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo -e "${BLD} Summary${NC}"
echo -e "${BLD}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
[[ ${#installed[@]} -gt 0 ]] && ok  "Installed : ${installed[*]}"
[[ ${#skipped[@]}   -gt 0 ]] && warn "Skipped   : ${skipped[*]}"

if [[ $DRY -eq 1 ]]; then
    echo ""
    warn "Dry-run complete — no files were changed."
    exit 0
fi

echo ""
ok "Done! Log out and back in to Hyprland (or run: hyprctl reload) to apply."
info "Manage optional/hardware plugins anytime with: ii-plugin list"

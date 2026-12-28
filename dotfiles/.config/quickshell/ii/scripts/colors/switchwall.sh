#!/usr/bin/env bash

QUICKSHELL_CONFIG_NAME="ii"
XDG_CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
XDG_CACHE_HOME="${XDG_CACHE_HOME:-$HOME/.cache}"
XDG_STATE_HOME="${XDG_STATE_HOME:-$HOME/.local/state}"
CONFIG_DIR="$XDG_CONFIG_HOME/quickshell/$QUICKSHELL_CONFIG_NAME"
CACHE_DIR="$XDG_CACHE_HOME/quickshell"
STATE_DIR="$XDG_STATE_HOME/quickshell"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SHELL_CONFIG_FILE="$XDG_CONFIG_HOME/illogical-impulse/config.json"
MATUGEN_DIR="$XDG_CONFIG_HOME/matugen"
terminalscheme="$SCRIPT_DIR/terminal/scheme-base.json"
SCHEME_DETECTOR_SOURCE="$SCRIPT_DIR/scheme_for_image.rs"
SCHEME_DETECTOR_BIN="$CACHE_DIR/bin/scheme-for-image"
WALLPAPER_ANIMATION_DELAY="${II_WALLPAPER_ANIMATION_DELAY:-4.0}"
WALLPAPER_SWITCH_TOKEN_FILE="$STATE_DIR/user/generated/wallpaper/switch.token"
animation_settled_flag=""
theme_only_flag=""
visual_switch_done=""
wallpaper_switch_token=""

# Colour extraction and application can briefly saturate CPU and storage. Run
# the worker below the interactive desktop so wallpaper animation and input keep
# priority. The guard prevents the re-exec from recurring.
if [[ "${II_WALLPAPER_WORKER_NICED:-0}" != "1" ]]; then
    export II_WALLPAPER_WORKER_NICED=1
    if command -v ionice >/dev/null 2>&1; then
        exec nice -n 12 ionice -c 3 "$0" "$@"
    fi
    exec nice -n 12 "$0" "$@"
fi

should_defer_heavy_work() {
    [[ "$visual_switch_done" == "1" && -z "$animation_settled_flag" && "${II_WALLPAPER_DEFER_HEAVY:-1}" != "0" ]]
}

note_visual_wallpaper_switch() {
    visual_switch_done="1"
    if should_defer_heavy_work; then
        mkdir -p "$(dirname "$WALLPAPER_SWITCH_TOKEN_FILE")"
        wallpaper_switch_token="$$:${EPOCHREALTIME:-$(date +%s%N)}"
        printf '%s\n' "$wallpaper_switch_token" > "$WALLPAPER_SWITCH_TOKEN_FILE"
    fi
}

wait_for_wallpaper_animation() {
    if should_defer_heavy_work; then
        sleep "$WALLPAPER_ANIMATION_DELAY"
        if [[ -n "$wallpaper_switch_token" && -f "$WALLPAPER_SWITCH_TOKEN_FILE" ]] \
            && [[ "$(cat "$WALLPAPER_SWITCH_TOKEN_FILE" 2>/dev/null)" != "$wallpaper_switch_token" ]]; then
            exit 0
        fi
    fi
}

handle_kde_material_you_colors() {
    # Check if Qt app theming is enabled in config
    if [ -f "$SHELL_CONFIG_FILE" ]; then
        enable_qt_apps=$(jq -r '.appearance.wallpaperTheming.enableQtApps' "$SHELL_CONFIG_FILE")
        if [ "$enable_qt_apps" == "false" ]; then
            return
        fi
    fi

    # Map $type_flag to allowed scheme variants for kde-material-you-colors-wrapper.sh
    local kde_scheme_variant=""
    case "$type_flag" in
        scheme-content|scheme-expressive|scheme-fidelity|scheme-fruit-salad|scheme-monochrome|scheme-neutral|scheme-rainbow|scheme-tonal-spot)
            kde_scheme_variant="$type_flag"
            ;;
        *)
            kde_scheme_variant="scheme-tonal-spot" # default
            ;;
    esac
    "$XDG_CONFIG_HOME"/matugen/templates/kde/kde-material-you-colors-wrapper.sh --scheme-variant "$kde_scheme_variant"
}

pre_process() {
    local mode_flag="$1"
    # Set only the light/dark preference here. Do not reset GTK/icon/cursor
    # themes: Max uses a custom desktop theme stack, and wallpaper theming should
    # recolor accents without clobbering the selected theme.
    if [[ "$mode_flag" == "dark" ]]; then
        gsettings set org.gnome.desktop.interface color-scheme 'prefer-dark'
    elif [[ "$mode_flag" == "light" ]]; then
        gsettings set org.gnome.desktop.interface color-scheme 'prefer-light'
    fi

    if [ ! -d "$CACHE_DIR"/user/generated ]; then
        mkdir -p "$CACHE_DIR"/user/generated
    fi
}

# Detached helpers must not retain the synchronous palette transaction lock.
without_theme_lock() {
    if [[ -n "${theme_lock_fd:-}" ]]; then
        exec {theme_lock_fd}>&-
    fi
    "$@"
}

theme_request_is_current() {
    [[ -z "$theme_only_flag" ]] ||
        [[ "$(jq -r '.background.wallpaperPath' "$SHELL_CONFIG_FILE" 2>/dev/null)" == "$imgpath" ]]
}

post_process() {
    local screen_width="$1"
    local screen_height="$2"
    local wallpaper_path="$3"

    without_theme_lock handle_kde_material_you_colors &
    without_theme_lock "$SCRIPT_DIR/code/material-code-set-color.sh" &

    # A full Hyprland reload produces a visible input/rendering hitch. Matugen
    # still writes colors.lua/colors.conf for the next normal reload, while the
    # currently running compositor receives the three live values directly.
    if command -v hyprctl >/dev/null 2>&1 \
            && command -v jq >/dev/null 2>&1 \
            && [ -f "$STATE_DIR/user/generated/colors.json" ]; then
        local active_border inactive_border background tertiary border_expr
        active_border=$(jq -r '.primary // .outline // empty' "$STATE_DIR/user/generated/colors.json")
        tertiary=$(jq -r '.tertiary // .primary // empty' "$STATE_DIR/user/generated/colors.json")
        inactive_border=$(jq -r '.outline_variant // empty' "$STATE_DIR/user/generated/colors.json")
        background=$(jq -r '.background // empty' "$STATE_DIR/user/generated/colors.json")
        if [[ "$active_border" =~ ^#[A-Fa-f0-9]{6}$ \
                && "$inactive_border" =~ ^#[A-Fa-f0-9]{6}$ \
                && "$background" =~ ^#[A-Fa-f0-9]{6}$ ]]; then
            if [[ "$tertiary" =~ ^#[A-Fa-f0-9]{6}$ ]]; then
                border_expr="{colors={\"rgba(${active_border#\#}ee)\",\"rgba(${tertiary#\#}99)\"},angle=45}"
            else
                border_expr="\"rgba(${active_border#\#}dd)\""
            fi
            hyprctl eval \
                "hl.config({general={col={active_border=${border_expr},inactive_border=\"rgba(${inactive_border#\#}44)\"}},misc={background_color=\"rgba(${background#\#}FF)\"}})" \
                >/dev/null 2>&1 || true
        fi
    fi
}

check_and_prompt_upscale() {
    local img="$1"
    min_width_desired="$(hyprctl monitors -j | jq '([.[].width] | max)' | xargs)" # max monitor width
    min_height_desired="$(hyprctl monitors -j | jq '([.[].height] | max)' | xargs)" # max monitor height

    if command -v identify &>/dev/null && [ -f "$img" ]; then
        local img_width img_height
        if is_video "$img"; then # Not check resolution for videos, just let em pass
            img_width=$min_width_desired
            img_height=$min_height_desired
        else
            img_width=$(identify -format "%w" "$img" 2>/dev/null)
            img_height=$(identify -format "%h" "$img" 2>/dev/null)
        fi
        if [[ "$img_width" -lt "$min_width_desired" || "$img_height" -lt "$min_height_desired" ]]; then
            action=$(timeout 30 notify-send -t 30000 "Upscale?" \
                "Image resolution (${img_width}x${img_height}) is lower than screen resolution (${min_width_desired}x${min_height_desired})" \
                -A "open_upscayl=Open Upscayl"\
                -a "Wallpaper switcher")
            if [[ "$action" == "open_upscayl" ]]; then
                if command -v upscayl &>/dev/null; then
                    nohup upscayl > /dev/null 2>&1 &
                else
                    action2=$(notify-send \
                        -a "Wallpaper switcher" \
                        -c "im.error" \
                        -A "install_upscayl=Install Upscayl (Arch)" \
                        "Install Upscayl?" \
                        "yay -S upscayl-bin")
                    if [[ "$action2" == "install_upscayl" ]]; then
                        kitty -1 yay -S upscayl-bin
                        if command -v upscayl &>/dev/null; then
                            nohup upscayl > /dev/null 2>&1 &
                        fi
                    fi
                fi
            fi
        fi
    fi
}

HYPRLAND_DIR="$XDG_CONFIG_HOME/hypr/hyprland"
RESTORE_SCRIPT_DIR="$HYPRLAND_DIR/scripts"
RESTORE_SCRIPT="$RESTORE_SCRIPT_DIR/__restore_video_wallpaper.sh"
THUMBNAIL_DIR="$RESTORE_SCRIPT_DIR/mpvpaper_thumbnails"
VIDEO_OPTS="no-audio loop hwdec=auto scale=bilinear interpolation=no video-sync=display-resample panscan=1.0 video-scale-x=1.0 video-scale-y=1.0 video-align-x=0.5 video-align-y=0.5 load-scripts=no"

is_video() {
    case "${1,,}" in
        *.mp4|*.webm|*.mkv|*.avi|*.mov) return 0 ;;
        *) return 1 ;;
    esac
}

kill_existing_mpvpaper() {
    pkill -f -9 mpvpaper || true
}

create_restore_script() {
    {
        printf '%s\n' '#!/bin/bash' '# Generated by switchwall.sh.'
        printf 'video_path=%q\nvideo_opts=%q\n' "$1" "$VIDEO_OPTS"
        cat <<'EOF'

pkill -f -9 mpvpaper

for monitor in $(hyprctl monitors -j | jq -r '.[] | .name'); do
    mpvpaper -o "$video_opts" "$monitor" "$video_path" &
    sleep 0.1
done
EOF
    } > "$RESTORE_SCRIPT.tmp"
    mv "$RESTORE_SCRIPT.tmp" "$RESTORE_SCRIPT"
    chmod +x "$RESTORE_SCRIPT"
}

remove_restore() {
    cat > "$RESTORE_SCRIPT.tmp" << EOF
#!/bin/bash
# The content of this script will be generated by switchwall.sh - Don't modify it by yourself.
EOF
    mv "$RESTORE_SCRIPT.tmp" "$RESTORE_SCRIPT"
}

update_config_path() {
    local jq_expr="$1"
    local path="$2"

    if [ -f "$SHELL_CONFIG_FILE" ]; then
        mkdir -p "$(dirname "$SHELL_CONFIG_FILE")"
        jq --arg path "$path" "$jq_expr" "$SHELL_CONFIG_FILE" > "$SHELL_CONFIG_FILE.tmp" \
            && mv "$SHELL_CONFIG_FILE.tmp" "$SHELL_CONFIG_FILE"
    fi
}

set_wallpaper_path() {
    local path="$1"
    update_config_path '.background.wallpaperPath = $path' "$path"
}

set_thumbnail_path() {
    local path="$1"
    update_config_path '.background.thumbnailPath = $path' "$path"
}

switch() {
    imgpath="$1"
    mode_flag="$2"
    type_flag="$3"
    color_flag="$4"
    color="$5"

    if [[ "$color_flag" == "1" ]]; then
        matugen_args=(color hex "$color")
        generate_colors_material_args=(--color "$color")
    else
        if [[ -z "$imgpath" ]]; then
            echo 'Aborted'
            exit 0
        fi

        # notify-send waits for an action/close event. Detach it so an ignored
        # upscale prompt cannot keep this wallpaper-switch process alive.
        if [[ -z "$theme_only_flag" ]]; then
            check_and_prompt_upscale "$imgpath" >/dev/null 2>&1 &
            disown
            kill_existing_mpvpaper
        fi

        if is_video "$imgpath"; then
            mkdir -p "$THUMBNAIL_DIR"

            missing_deps=()
            if ! command -v mpvpaper &> /dev/null; then
                missing_deps+=("mpvpaper")
            fi
            if ! command -v ffmpeg &> /dev/null; then
                missing_deps+=("ffmpeg")
            fi
            if [ ${#missing_deps[@]} -gt 0 ]; then
                echo "Missing deps: ${missing_deps[*]}"
                echo "Arch: sudo pacman -S ${missing_deps[*]}"
                action=$(notify-send \
                    -a "Wallpaper switcher" \
                    -c "im.error" \
                    -A "install_arch=Install (Arch)" \
                    "Can't switch to video wallpaper" \
                    "Missing dependencies: ${missing_deps[*]}")
                if [[ "$action" == "install_arch" ]]; then
                    kitty -1 sudo pacman -S "${missing_deps[*]}"
                    if command -v mpvpaper &>/dev/null && command -v ffmpeg &>/dev/null; then
                        notify-send 'Wallpaper switcher' 'Alright, try again!' -a "Wallpaper switcher"
                    fi
                fi
                exit 0
            fi

            # Set wallpaper path
            set_wallpaper_path "$imgpath"

            # Set video wallpaper
            local video_path="$imgpath"
            monitors=$(hyprctl monitors -j | jq -r '.[] | .name')
            for monitor in $monitors; do
                mpvpaper -o "$VIDEO_OPTS" "$monitor" "$video_path" &
                sleep 0.1
            done

            # Extract first frame for color generation
            thumbnail="$THUMBNAIL_DIR/$(basename "$imgpath").jpg"
            ffmpeg -y -i "$imgpath" -vframes 1 "$thumbnail" 2>/dev/null

            # Set thumbnail path
            set_thumbnail_path "$thumbnail"

            if [ -f "$thumbnail" ]; then
                matugen_args=(image "$thumbnail")
                generate_colors_material_args=(--path "$thumbnail")
                create_restore_script "$video_path"
            else
                echo "Cannot create image to colorgen"
                remove_restore
                exit 1
            fi
        else
            matugen_args=(image "$imgpath")
            generate_colors_material_args=(--path "$imgpath")
            # Update wallpaper and thumbnail paths in config. Static images should
            # keep thumbnailPath in sync too; leaving it pointed at an old image can
            # make fallback/blur/safety paths show the wrong wallpaper.
            if [[ -z "$theme_only_flag" ]]; then
                set_wallpaper_path "$imgpath"
                set_thumbnail_path "$imgpath"
                [[ -z "$noswitch_flag" ]] && note_visual_wallpaper_switch
            fi
            [[ -z "$theme_only_flag" ]] && remove_restore
        fi
    fi

    wait_for_wallpaper_animation

    # Start Gemini auto-categorization only after the switch settles. Repeated
    # wallpaper changes should not leave old image analysis jobs competing with
    # the reveal animation.
    if [[ "$color_flag" != "1" && -n "$imgpath" ]]; then
        aiStylingEnabled=$(jq -r '.background.clock.cookie.aiStyling' "$SHELL_CONFIG_FILE")
        if [[ "$aiStylingEnabled" == "true" ]]; then
            mkdir -p "$STATE_DIR/user/generated/wallpaper"
            without_theme_lock "$SCRIPT_DIR/../ai/gemini-categorize-wallpaper.sh" "$imgpath" > "$STATE_DIR/user/generated/wallpaper/category.txt" &
        fi
    fi

    # Determine mode if not set
    if [[ -z "$mode_flag" ]]; then
        current_mode=$(gsettings get org.gnome.desktop.interface color-scheme 2>/dev/null | tr -d "'")
        if [[ "$current_mode" == "prefer-dark" ]]; then
            mode_flag="dark"
        else
            mode_flag="light"
        fi
    fi

    # enforce dark mode for terminal
    if [[ -n "$mode_flag" ]]; then
        matugen_args+=(--mode "$mode_flag")
        if [[ $(jq -r '.appearance.wallpaperTheming.terminalGenerationProps.forceDarkMode' "$SHELL_CONFIG_FILE") == "true" ]]; then
            generate_colors_material_args+=(--mode "dark")
        else
            generate_colors_material_args+=(--mode "$mode_flag")
        fi
    fi
    [[ -n "$type_flag" ]] && matugen_args+=(--type "$type_flag") && generate_colors_material_args+=(--scheme "$type_flag")
    generate_colors_material_args+=(--termscheme "$terminalscheme" --blend_bg_fg)
    generate_colors_material_args+=(--cache "$STATE_DIR/user/generated/color.txt")

    pre_process "$mode_flag"

    # Check if app and shell theming is enabled in config
    if [ -f "$SHELL_CONFIG_FILE" ]; then
        enable_apps_shell=$(jq -r '.appearance.wallpaperTheming.enableAppsAndShell' "$SHELL_CONFIG_FILE")
        if [ "$enable_apps_shell" == "false" ]; then
            echo "App and shell theming disabled, skipping matugen and color generation"
            return
        fi
    fi

    # Set harmony and related properties
    if [ -f "$SHELL_CONFIG_FILE" ]; then
        harmony=$(jq -r '.appearance.wallpaperTheming.terminalGenerationProps.harmony' "$SHELL_CONFIG_FILE")
        harmonize_threshold=$(jq -r '.appearance.wallpaperTheming.terminalGenerationProps.harmonizeThreshold' "$SHELL_CONFIG_FILE")
        term_fg_boost=$(jq -r '.appearance.wallpaperTheming.terminalGenerationProps.termFgBoost' "$SHELL_CONFIG_FILE")
        [[ "$harmony" != "null" && -n "$harmony" ]] && generate_colors_material_args+=(--harmony "$harmony")
        [[ "$harmonize_threshold" != "null" && -n "$harmonize_threshold" ]] && generate_colors_material_args+=(--harmonize_threshold "$harmonize_threshold")
        [[ "$term_fg_boost" != "null" && -n "$term_fg_boost" ]] && generate_colors_material_args+=(--term_fg_boost "$term_fg_boost")
    fi

    theme_request_is_current || return 0
    matugen "${matugen_args[@]}"
    # Selection can change during extraction: skip obsolete downstream work.
    theme_request_is_current || return 0

    if command -v jq >/dev/null 2>&1 && [ -f "$STATE_DIR/user/generated/colors.json" ]; then
        jq --arg mode "$mode_flag" '. + {darkmode: ($mode == "dark")}' \
            "$STATE_DIR/user/generated/colors.json" > "$STATE_DIR/user/generated/colors.json.tmp" \
            && mv "$STATE_DIR/user/generated/colors.json.tmp" "$STATE_DIR/user/generated/colors.json"
    fi

    source "$(eval echo $ILLOGICAL_IMPULSE_VIRTUAL_ENV)/bin/activate"
    python3 "$SCRIPT_DIR/generate_colors_material.py" "${generate_colors_material_args[@]}" \
        > "$STATE_DIR"/user/generated/material_colors.scss
    theme_request_is_current || return 0
    # Parent keeps the theme lock through synchronous application; only the
    # child closes its inherited descriptor so detached leaf helpers cannot
    # hold it. Application contention is bounded and reported, not dropped.
    ( without_theme_lock "$SCRIPT_DIR"/applycolor.sh ) || return $?
    deactivate

    # Pass screen width, height, and wallpaper path to post_process
    max_width_desired="$(hyprctl monitors -j | jq '([.[].width] | min)' | xargs)"
    max_height_desired="$(hyprctl monitors -j | jq '([.[].height] | min)' | xargs)"
    post_process "$max_width_desired" "$max_height_desired" "$imgpath"
}

main() {
    imgpath=""
    mode_flag=""
    type_flag=""
    color_flag=""
    color=""
    noswitch_flag=""

    get_type_from_config() {
        jq -r '.appearance.palette.type' "$SHELL_CONFIG_FILE" 2>/dev/null || echo "auto"
    }
    get_accent_color_from_config() {
        jq -r '.appearance.palette.accentColor' "$SHELL_CONFIG_FILE" 2>/dev/null || echo ""
    }
    set_accent_color() {
        local color="$1"
        jq --arg color "$color" '.appearance.palette.accentColor = $color' "$SHELL_CONFIG_FILE" > "$SHELL_CONFIG_FILE.tmp" && mv "$SHELL_CONFIG_FILE.tmp" "$SHELL_CONFIG_FILE"
    }

    detect_scheme_type_from_image() {
        local img="$1"
        if [[ ! -x "$SCHEME_DETECTOR_BIN" || "$SCHEME_DETECTOR_SOURCE" -nt "$SCHEME_DETECTOR_BIN" ]]; then
            if ! command -v rustc >/dev/null 2>&1 || ! command -v magick >/dev/null 2>&1; then
                echo "[switchwall] Rust scheme detector unavailable; using tonal spot" >&2
                printf '%s' 'scheme-tonal-spot'
                return
            fi
            mkdir -p "$(dirname "$SCHEME_DETECTOR_BIN")"
            local detector_tmp="${SCHEME_DETECTOR_BIN}.tmp.$$"
            if rustc --edition=2024 -O "$SCHEME_DETECTOR_SOURCE" -o "$detector_tmp"; then
                mv "$detector_tmp" "$SCHEME_DETECTOR_BIN"
            else
                rm -f "$detector_tmp"
                echo "[switchwall] Could not build Rust scheme detector; using tonal spot" >&2
                printf '%s' 'scheme-tonal-spot'
                return
            fi
        fi
        "$SCHEME_DETECTOR_BIN" "$img" 2>/dev/null | tr -d '\n'
    }

    while [[ $# -gt 0 ]]; do
        case "$1" in
            --mode)
                mode_flag="$2"
                shift 2
                ;;
            --type)
                type_flag="$2"
                shift 2
                ;;
            --color)
                if [[ "$2" =~ ^#?[A-Fa-f0-9]{6}$ ]]; then
                    set_accent_color "$2"
                    shift 2
                elif [[ "$2" == "clear" ]]; then
                    set_accent_color ""
                    shift 2
                else
                    set_accent_color $(hyprpicker --no-fancy)
                    shift
                fi
                ;;
            --image)
                imgpath="$2"
                shift 2
                ;;
            --noswitch)
                noswitch_flag="1"
                imgpath=$(jq -r '.background.wallpaperPath' "$SHELL_CONFIG_FILE" 2>/dev/null || echo "")
                shift
                ;;
            --animation-settled)
                animation_settled_flag="1"
                shift
                ;;
            --theme-only)
                theme_only_flag="1"
                shift
                ;;
            *)
                if [[ -z "$imgpath" ]]; then
                    imgpath="$1"
                fi
                shift
                ;;
        esac
    done

    if [[ -n "$theme_only_flag" ]]; then
        # This contract is static-only: videos still need player/thumbnail/restore
        # setup and use the legacy path. Fail closed for an invalid direct call.
        is_video "$imgpath" && return 1
        mkdir -p "$STATE_DIR/user/generated/wallpaper"
        exec {theme_lock_fd}>"$STATE_DIR/user/generated/wallpaper/theme.lock"
        # Bound queue residency and discard stale selections while waiting.
        local lock_deadline=$((SECONDS + 30))
        until LC_ALL=C flock -x -w 0.2 "$theme_lock_fd"; do
            theme_request_is_current || return 0
            (( SECONDS < lock_deadline )) || return 1
        done
        # Serialize palette generation and drop workers launched for an old path.
        # This is NOT a write guard: theme-only never writes selection at all.
        [[ "$(jq -r '.background.wallpaperPath' "$SHELL_CONFIG_FILE")" == "$imgpath" ]] || return 0
    fi

    # If accentColor is set in config, use it
    config_color="$(get_accent_color_from_config)"
    if [[ "$config_color" =~ ^#?[A-Fa-f0-9]{6}$ ]]; then
        color_flag="1"
        color="$config_color"
    fi

    # If type_flag is not set, get it from config
    if [[ -z "$type_flag" ]]; then
        type_flag="$(get_type_from_config)"
    fi

    # Validate type_flag (allow 'auto' as well)
    allowed_types=(scheme-content scheme-expressive scheme-fidelity scheme-fruit-salad scheme-monochrome scheme-neutral scheme-rainbow scheme-tonal-spot auto)
    valid_type=0
    for t in "${allowed_types[@]}"; do
        if [[ "$type_flag" == "$t" ]]; then
            valid_type=1
            break
        fi
    done
    if [[ $valid_type -eq 0 ]]; then
        echo "[switchwall.sh] Warning: Invalid type '$type_flag', defaulting to 'auto'" >&2
        type_flag="auto"
    fi

    # Only prompt for wallpaper if not using --color and not using --noswitch and no imgpath set
    if [[ -z "$imgpath" && -z "$color_flag" && -z "$noswitch_flag" ]]; then
        cd "$(xdg-user-dir PICTURES)/Wallpapers/showcase" 2>/dev/null || cd "$(xdg-user-dir PICTURES)/Wallpapers" 2>/dev/null || cd "$(xdg-user-dir PICTURES)" || return 1
        imgpath="$(kdialog --getopenfilename . --title 'Choose wallpaper')"
    fi

    # If type_flag is 'auto', detect scheme type from image (after imgpath is set)
    if [[ "$type_flag" == "auto" ]]; then
        if [[ -n "$imgpath" && -f "$imgpath" ]]; then
            detected_type="$(detect_scheme_type_from_image "$imgpath")"
            # Only use detected_type if it's valid
            valid_detected=0
            for t in "${allowed_types[@]}"; do
                if [[ "$detected_type" == "$t" && "$detected_type" != "auto" ]]; then
                    valid_detected=1
                    break
                fi
            done
            if [[ $valid_detected -eq 1 ]]; then
                type_flag="$detected_type"
            else
                echo "[switchwall] Warning: Could not auto-detect a valid scheme, defaulting to 'scheme-tonal-spot'" >&2
                type_flag="scheme-tonal-spot"
            fi
        else
            echo "[switchwall] Warning: No image to auto-detect scheme from, defaulting to 'scheme-tonal-spot'" >&2
            type_flag="scheme-tonal-spot"
        fi
    fi

    theme_request_is_current || return 0
    switch "$imgpath" "$mode_flag" "$type_flag" "$color_flag" "$color"
}

main "$@"

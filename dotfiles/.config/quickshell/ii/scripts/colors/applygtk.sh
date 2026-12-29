#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
XDG_CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
XDG_STATE_HOME="${XDG_STATE_HOME:-$HOME/.local/state}"
STATE_DIR="$XDG_STATE_HOME/quickshell"
COLORS_JSON="$STATE_DIR/user/generated/colors.json"

if [ ! -f "$COLORS_JSON" ] || ! command -v jq >/dev/null 2>&1; then
  exit 0
fi

gtk3_dir="$XDG_CONFIG_HOME/gtk-3.0"
gtk4_dir="$XDG_CONFIG_HOME/gtk-4.0"
materialyou_dir="$HOME/.themes/MaterialYou"
whitesur_theme_dir="${WHITESUR_THEME_DIR:-/usr/share/themes/WhiteSur-Dark}"
[ -d "$whitesur_theme_dir" ] || whitesur_theme_dir="$HOME/.themes/WhiteSur-Dark-matcolor"
mkdir -p "$gtk3_dir" "$gtk4_dir"
mkdir -p "$gtk3_dir/quickshell" "$gtk4_dir/quickshell"

get_color() {
  local key="$1"
  local fallback="$2"
  local value
  value=$(jq -r --arg k "$key" '.[$k] // empty' "$COLORS_JSON")
  if [ -z "$value" ] || [ "$value" = "null" ]; then
    printf '%s' "$fallback"
  else
    printf '%s' "$value"
  fi
}

# ── Surface scale (Material You depth hierarchy) ──────────────────────────────
bg=$(get_color "background" "#121212")
on_bg=$(get_color "on_background" "#e6e1e5")
surface=$(get_color "surface" "$bg")
on_surface=$(get_color "on_surface" "$on_bg")
on_surface_variant=$(get_color "on_surface_variant" "#cac4d0")
surface_bright=$(get_color "surface_bright" "#3a3635")
surface_variant=$(get_color "surface_variant" "#49454f")
container_lowest=$(get_color "surface_container_lowest" "#0e0e0e")
container_low=$(get_color "surface_container_low" "#1e1e1e")
container=$(get_color "surface_container" "#252525")
container_high=$(get_color "surface_container_high" "#2f2b30")
container_highest=$(get_color "surface_container_highest" "#3a3540")
surface_tint=$(get_color "surface_tint" "#bb86fc")

# ── Primary accent ────────────────────────────────────────────────────────────
primary=$(get_color "primary" "#bb86fc")
on_primary=$(get_color "on_primary" "#21005d")
primary_container=$(get_color "primary_container" "#4a0080")
on_primary_container=$(get_color "on_primary_container" "#eaddff")
primary_fixed=$(get_color "primary_fixed" "#eaddff")
primary_fixed_dim=$(get_color "primary_fixed_dim" "$primary")
inverse_primary=$(get_color "inverse_primary" "#6200ea")

# ── Secondary ─────────────────────────────────────────────────────────────────
secondary=$(get_color "secondary" "#03dac6")
on_secondary=$(get_color "on_secondary" "#003730")
secondary_container=$(get_color "secondary_container" "#005048")
on_secondary_container=$(get_color "on_secondary_container" "#cefaf8")

# ── Tertiary ──────────────────────────────────────────────────────────────────
tertiary=$(get_color "tertiary" "#78dc77")
on_tertiary=$(get_color "on_tertiary" "#003910")
tertiary_container=$(get_color "tertiary_container" "#1f5c21")
on_tertiary_container=$(get_color "on_tertiary_container" "#93f991")

# ── Error ─────────────────────────────────────────────────────────────────────
error=$(get_color "error" "#f2b8b5")
on_error=$(get_color "on_error" "#601410")
error_container=$(get_color "error_container" "#8c1d18")
on_error_container=$(get_color "on_error_container" "#f9dedc")
# Keep destructive controls (including GNOME close/exit buttons) dark enough
# for their label to remain readable with every generated wallpaper palette.
destructive="#b3261e"
on_destructive="#ffffff"

# ── Outlines ──────────────────────────────────────────────────────────────────
outline=$(get_color "outline" "#938f99")
outline_variant=$(get_color "outline_variant" "#49454f")

# ── Inverse ───────────────────────────────────────────────────────────────────
inverse_surface=$(get_color "inverse_surface" "#e6e1e5")
inverse_on_surface=$(get_color "inverse_on_surface" "#313033")

# ── Semantic status: tertiary=success (greener), primary_container=warning ────
# tertiary is the "cooler/greener" tone — maps naturally to success/positive
# secondary_container maps to warning — warm, amber-adjacent in warm palettes
success_color=$tertiary
on_success=$on_tertiary
success_container=$tertiary_container
on_success_container=$on_tertiary_container

warning_color=$secondary
on_warning=$on_secondary
warning_container=$secondary_container
on_warning_container=$on_secondary_container

# ── Accent and selection fills ────────────────────────────────────────────────
# Material You's dark-mode primary is intentionally light for small accents, but
# full-row selections need container tones so large highlighted areas do not
# flash as a pale light-mode strip.
darkmode=$(jq -r '.darkmode // false' "$COLORS_JSON")
if [ "$darkmode" = "true" ]; then
  accent_bg=$primary
  accent_fg=$on_primary
  selected_bg=$primary_container
  selected_fg=$on_primary_container
  unfocused_selected_bg=$secondary_container
  unfocused_selected_fg=$on_secondary_container

  dark_bg=$bg
  dark_on_bg=$on_bg
  dark_surface=$surface
  dark_on_surface=$on_surface
  dark_on_surface_variant=$on_surface_variant
  dark_surface_bright=$surface_bright
  dark_surface_variant=$surface_variant
  dark_container_lowest=$container_lowest
  dark_container_low=$container_low
  dark_container=$container
  dark_container_high=$container_high
  dark_container_highest=$container_highest
  dark_primary=$primary
  dark_on_primary=$on_primary
  dark_primary_container=$primary_container
  dark_on_primary_container=$on_primary_container
  dark_secondary=$secondary
  dark_on_secondary=$on_secondary
  dark_secondary_container=$secondary_container
  dark_on_secondary_container=$on_secondary_container
  dark_tertiary=$tertiary
  dark_on_tertiary=$on_tertiary
  dark_tertiary_container=$tertiary_container
  dark_on_tertiary_container=$on_tertiary_container
  dark_error=$error
  dark_on_error=$on_error
  dark_error_container=$error_container
  dark_on_error_container=$on_error_container
  dark_outline=$outline
  dark_outline_variant=$outline_variant
else
  accent_bg=$primary
  accent_fg=$on_primary
  selected_bg=$primary
  selected_fg=$on_primary
  unfocused_selected_bg=$secondary_container
  unfocused_selected_fg=$on_secondary_container

  # Derive a wallpaper-matched Material You Dark palette for prefer-dark apps (Showtime, etc.)
  eval "$(python3 - "$COLORS_JSON" <<'PY'
import colorsys, json, re, shlex, sys

HEX_RE = re.compile(r"^#[0-9a-fA-F]{6}$")
data = json.load(open(sys.argv[1]))

def g(key, fb):
    v = data.get(key)
    return v if isinstance(v, str) and HEX_RE.match(v) else fb

def hue_of(hx):
    r, gr, b = (int(hx[i:i+2], 16) / 255.0 for i in (1, 3, 5))
    h, _l, _s = colorsys.rgb_to_hls(r, gr, b)
    return h

def hsl_hex(h, s, l):
    r, gr, b = colorsys.hls_to_rgb(h, l, s)
    return f"#{round(r*255):02x}{round(gr*255):02x}{round(b*255):02x}"

h = hue_of(g("primary", "#3e5f90"))
out = {
    "dark_container_lowest": hsl_hex(h, 0.08, 0.05),
    "dark_bg":               hsl_hex(h, 0.07, 0.08),
    "dark_surface":          hsl_hex(h, 0.07, 0.08),
    "dark_container_low":    hsl_hex(h, 0.06, 0.11),
    "dark_container":        hsl_hex(h, 0.06, 0.13),
    "dark_container_high":   hsl_hex(h, 0.06, 0.17),
    "dark_container_highest":hsl_hex(h, 0.06, 0.22),
    "dark_surface_bright":   hsl_hex(h, 0.06, 0.25),
    "dark_surface_variant":  hsl_hex(h, 0.06, 0.29),
    "dark_outline_variant":  hsl_hex(h, 0.06, 0.29),
    "dark_outline":          hsl_hex(h, 0.05, 0.57),
    "dark_on_bg":            g("inverse_on_surface", hsl_hex(h, 0.06, 0.91)),
    "dark_on_surface":       g("inverse_on_surface", hsl_hex(h, 0.06, 0.91)),
    "dark_on_surface_variant": hsl_hex(h, 0.06, 0.78),
    "dark_primary":          g("inverse_primary", g("primary_fixed_dim", "#a7c8ff")),
    "dark_on_primary":       g("on_primary_fixed", "#001c3b"),
    "dark_primary_container":g("on_primary_fixed_variant", "#244777"),
    "dark_on_primary_container": g("primary_fixed", "#d5e3ff"),
    "dark_secondary":        g("secondary_fixed_dim", "#bdc7dc"),
    "dark_on_secondary":     g("on_secondary_fixed", "#121c2b"),
    "dark_secondary_container": g("on_secondary_fixed_variant", "#3d4758"),
    "dark_on_secondary_container": g("secondary_fixed", "#d9e3f8"),
    "dark_tertiary":         g("tertiary_fixed_dim", "#dbbde2"),
    "dark_on_tertiary":      g("on_tertiary_fixed", "#27132f"),
    "dark_tertiary_container": g("on_tertiary_fixed_variant", "#553e5d"),
    "dark_on_tertiary_container": g("tertiary_fixed", "#f8d8fe"),
    "dark_error":            "#ffb4ab",
    "dark_on_error":         "#690005",
    "dark_error_container":  "#93000a",
    "dark_on_error_container": "#ffdad6",
}
for k, v in out.items():
    print(f"{k}={shlex.quote(v)}")
PY
)"
fi
dark_accent_bg=$dark_primary
dark_accent_fg=$dark_on_primary
dark_selected_bg=$dark_primary_container
dark_selected_fg=$dark_on_primary_container
dark_unfocused_selected_bg=$dark_secondary_container
dark_unfocused_selected_fg=$dark_on_secondary_container
selection_fg=$selected_fg

# ── Generate CSS ──────────────────────────────────────────────────────────────
colors_css=$(cat <<CSS
/*
 * Material You GTK/libadwaita dynamic color bridge
 * Generated from: $COLORS_JSON
 *
 * Design: full Material You surface-scale depth hierarchy.
 * surface_container_lowest < background = surface < container_low <
 * container < container_high < container_highest < surface_bright
 */

/* ════════════════════════════════════════════════════════════════════════════
 * 1. LIBADWAITA CSS CUSTOM PROPERTIES
 *    User-stylesheet :root beats libadwaita's author :root, so our Material
 *    You values win over libadwaita's hard-coded defaults.
 * ════════════════════════════════════════════════════════════════════════════ */
:root {
  /* ── Surface / window ──────────────────────────────────────────────────── */
  --window-bg-color:                 ${bg};
  --window-fg-color:                 ${on_bg};
  --view-bg-color:                   ${surface};
  --view-fg-color:                   ${on_surface};

  /* ── Surface containers (elevation layers) ─────────────────────────────── */
  --headerbar-bg-color:              ${container_high};
  --headerbar-fg-color:              ${on_surface};
  --headerbar-border-color:          ${outline_variant};
  --headerbar-backdrop-color:        ${container};
  --headerbar-shade-color:           ${outline_variant};
  --headerbar-darker-shade-color:    ${container_low};

  --sidebar-bg-color:                ${bg};
  --sidebar-fg-color:                ${on_surface};
  --sidebar-backdrop-color:          ${bg};
  --sidebar-border-color:            alpha(${outline_variant}, 0.3);
  --secondary-sidebar-bg-color:      ${container};
  --secondary-sidebar-fg-color:      ${on_surface};
  --secondary-sidebar-backdrop-color:${container_low};

  --card-bg-color:                   ${container};
  --card-fg-color:                   ${on_surface};
  --dialog-bg-color:                 ${container_high};
  --dialog-fg-color:                 ${on_surface};
  --popover-bg-color:                ${container_highest};
  --popover-fg-color:                ${on_surface};
  --thumbnail-bg-color:              ${container};
  --thumbnail-fg-color:              ${on_surface};

  /* ── Accent ────────────────────────────────────────────────────────────── */
  --accent-color:                    ${primary};
  --accent-bg-color:                 ${accent_bg};
  --accent-fg-color:                 ${accent_fg};

  /* ── Status ────────────────────────────────────────────────────────────── */
  --destructive-color:               ${destructive};
  --destructive-bg-color:            ${destructive};
  --destructive-fg-color:            ${on_destructive};

  --success-color:                   ${success_color};
  --success-bg-color:                ${success_container};
  --success-fg-color:                ${on_success_container};

  --warning-color:                   ${warning_color};
  --warning-bg-color:                ${warning_container};
  --warning-fg-color:                ${on_warning_container};

  --error-color:                     ${error};
  --error-bg-color:                  ${error_container};
  --error-fg-color:                  ${on_error_container};

  /* ── Misc libadwaita tokens ─────────────────────────────────────────────── */
  --border-opacity:                  8%;
  --dim-label-opacity:               0.55;
  --scrollbar-outline-color:         transparent;

}

/* ════════════════════════════════════════════════════════════════════════════
 * 2. GTK @define-color TOKENS
 *    Consumed by GTK3, WhiteSur, and older libadwaita-adjacent code.
 * ════════════════════════════════════════════════════════════════════════════ */

/* Accent */
@define-color accent_color           ${primary};
@define-color accent_bg_color        ${accent_bg};
@define-color accent_fg_color        ${accent_fg};

/* Destructive */
@define-color destructive_color      ${destructive};
@define-color destructive_bg_color   ${destructive};
@define-color destructive_fg_color   ${on_destructive};

/* Success (tertiary = greener tone) */
@define-color success_color          ${success_color};
@define-color success_bg_color       ${success_container};
@define-color success_fg_color       ${on_success_container};

/* Warning (secondary = warm/amber tone) */
@define-color warning_color          ${warning_color};
@define-color warning_bg_color       ${warning_container};
@define-color warning_fg_color       ${on_warning_container};

/* Error */
@define-color error_color            ${error};
@define-color error_bg_color         ${error_container};
@define-color error_fg_color         ${on_error_container};

/* Window & view */
@define-color window_bg_color        ${bg};
@define-color window_fg_color        ${on_bg};
@define-color view_bg_color          ${surface};
@define-color view_fg_color          ${on_surface};

/* Headerbar */
@define-color headerbar_bg_color     ${container_high};
@define-color headerbar_fg_color     ${on_surface};
@define-color headerbar_border_color ${outline_variant};
@define-color headerbar_backdrop_color ${container};
@define-color headerbar_shade_color  ${outline_variant};
@define-color headerbar_darker_shade_color ${container_low};

/* Sidebar */
@define-color sidebar_bg_color       ${container_low};
@define-color sidebar_fg_color       ${on_surface};
@define-color sidebar_backdrop_color ${bg};
@define-color secondary_sidebar_bg_color   ${container};
@define-color secondary_sidebar_fg_color   ${on_surface};
@define-color secondary_sidebar_backdrop_color ${container_low};

/* Card / dialog / popover */
@define-color card_bg_color          ${container};
@define-color card_fg_color          ${on_surface};
@define-color dialog_bg_color        ${container_high};
@define-color dialog_fg_color        ${on_surface};
@define-color popover_bg_color       ${container_highest};
@define-color popover_fg_color       ${on_surface};
@define-color thumbnail_bg_color     ${container};
@define-color thumbnail_fg_color     ${on_surface};

/* GTK3 legacy names */
@define-color base_color             ${surface};
@define-color text_color             ${on_surface};
@define-color bg_color               ${bg};
@define-color theme_bg_color         ${bg};
@define-color theme_fg_color         ${on_bg};
@define-color theme_base_color       ${surface};
@define-color theme_text_color       ${on_surface};
@define-color theme_selected_bg_color      ${selected_bg};
@define-color theme_selected_fg_color      ${selected_fg};
@define-color theme_unfocused_bg_color     ${container_low};
@define-color theme_unfocused_base_color   ${surface};
@define-color theme_unfocused_fg_color     ${on_bg};
@define-color theme_unfocused_text_color   ${on_surface};
@define-color theme_unfocused_selected_bg_color  ${unfocused_selected_bg};
@define-color theme_unfocused_selected_fg_color  ${unfocused_selected_fg};
@define-color insensitive_bg_color   ${container_low};
@define-color insensitive_fg_color   ${on_surface_variant};
@define-color insensitive_base_color ${surface};
@define-color borders                ${outline_variant};
@define-color unfocused_borders      ${outline_variant};
@define-color link_color             ${primary};
@define-color visited_link_color     ${secondary};
@define-color placeholder_text_color ${on_surface_variant};
@define-color content_view_bg        ${surface};
@define-color text_view_bg           ${surface};
@define-color entry_bg_color         ${container};
@define-color tooltip_bg_color       ${surface_bright};
@define-color tooltip_fg_color       ${on_surface};

/* Bare semantic aliases — many GTK widgets and our own rules reference these */
@define-color on_surface                  ${on_surface};
@define-color on_surface_variant          ${on_surface_variant};
@define-color surface_bright              ${surface_bright};
@define-color shadow_color                ${container_lowest};

/* Full Material You palette — exposed for any custom widget code */
@define-color primary_color               ${primary};
@define-color on_primary_color            ${on_primary};
@define-color primary_container_color     ${primary_container};
@define-color on_primary_container_color  ${on_primary_container};
@define-color secondary_color             ${secondary};
@define-color on_secondary_color          ${on_secondary};
@define-color secondary_container_color   ${secondary_container};
@define-color on_secondary_container_color ${on_secondary_container};
@define-color tertiary_color              ${tertiary};
@define-color on_tertiary_color           ${on_tertiary};
@define-color tertiary_container_color    ${tertiary_container};
@define-color on_tertiary_container_color ${on_tertiary_container};
@define-color error_container_color       ${error_container};
@define-color on_error_container_color    ${on_error_container};
@define-color outline_color              ${outline};
@define-color outline_variant_color      ${outline_variant};
@define-color surface_variant_color      ${surface_variant};
@define-color on_surface_variant_color   ${on_surface_variant};
@define-color surface_bright_color       ${surface_bright};
@define-color surface_container_lowest   ${container_lowest};
@define-color surface_container_low      ${container_low};
@define-color surface_container          ${container};
@define-color surface_container_high     ${container_high};
@define-color surface_container_highest  ${container_highest};
@define-color inverse_surface_color      ${inverse_surface};
@define-color inverse_on_surface_color   ${inverse_on_surface};
@define-color inverse_primary_color      ${inverse_primary};
@define-color surface_tint_color         ${surface_tint};

/* ════════════════════════════════════════════════════════════════════════════
 * 3. WINDOW & BACKGROUND
 *    Set the CSS custom properties at the window/root level so every
 *    var(--window-bg-color) etc. reference inside the window resolves
 *    to our colors even before the per-widget rules kick in.
 * ════════════════════════════════════════════════════════════════════════════ */

window,
window.background,
.background,
:root {
  --window-bg-color:    @window_bg_color;
  --window-fg-color:    @window_fg_color;
  --view-bg-color:      @view_bg_color;
  --view-fg-color:      @view_fg_color;
  --sidebar-bg-color:   @sidebar_bg_color;
  --sidebar-fg-color:   @sidebar_fg_color;
  --card-bg-color:      @card_bg_color;
  --card-fg-color:      @card_fg_color;
  --dialog-bg-color:    @dialog_bg_color;
  --dialog-fg-color:    @dialog_fg_color;
  --popover-bg-color:   @popover_bg_color;
  --popover-fg-color:   @popover_fg_color;
  --accent-color:       @accent_color;
  --accent-bg-color:    @accent_bg_color;
  --accent-fg-color:    @accent_fg_color;
}

window,
window.background,
window.csd,
window.main-window,
window.background.main-window {
  background-color: @window_bg_color !important;
  background-image: none !important;
  color: @window_fg_color !important;
}

/* libadwaita 1.4–1.8 scaffold widgets */
toolbarview {
  background-color: @window_bg_color !important;
  background-image: none !important;
}

navigationview > stack,
navigationsplitview > .content-bin {
  background-color: @window_bg_color !important;
  background-image: none !important;
}
navigationsplitview > .sidebar-bin {
  background-color: @sidebar_bg_color !important;
  background-image: none !important;
}

/* ════════════════════════════════════════════════════════════════════════════
 * 4. VIEWS & SCROLLED WINDOWS
 * ════════════════════════════════════════════════════════════════════════════ */

.view,
iconview,
iconview > cell,
textview:not(.sourceview),
textview:not(.sourceview) > text,
columnview,
listview,
treeview,
treeview.view {
  background-color: @view_bg_color !important;
  color: @on_surface !important;
}

/* Row/cell selection states */
treeview:selected,
treeview > row:selected,
iconview:selected,
iconview > cell:selected,
row:selected {
  background-color: @theme_selected_bg_color !important;
  color: @theme_selected_fg_color !important;
}
treeview:selected:focus,
iconview:selected:focus,
row:selected:focus-within {
  background-color: @theme_selected_bg_color !important;
  color: @theme_selected_fg_color !important;
}

/* ════════════════════════════════════════════════════════════════════════════
 * 5. HEADERBAR, TITLEBAR & ALL LIBADWAITA 1.8 HEADER-CLASS WIDGETS
 *
 *    libadwaita 1.8 uses var(--headerbar-bg-color) on these widgets:
 *      headerbar, tabbar .box, searchbar > revealer > box,
 *      actionbar > revealer > box, toolbarview > .top-bar.raised,
 *      toolbarview > .bottom-bar.raised
 *
 *    Strategy: set the CSS custom property directly on each element AND
 *    override background-color with !important so we win regardless of
 *    whether the @define-color cascade resolves correctly.
 * ════════════════════════════════════════════════════════════════════════════ */

/* Shared custom-property injection — forces var(--headerbar-bg-color) to our
 * value on every element that uses it, even if :root inheritance is blocked. */
headerbar,
.titlebar,
headerbar.titlebar,
.titlebar.horizontal,
tabbar .box,
tabbar tab:checked,
searchbar > revealer > box,
actionbar > revealer > box,
toolbarview > .top-bar,
toolbarview > .top-bar.raised,
toolbarview > .bottom-bar,
toolbarview > .bottom-bar.raised,
.toolbar-view .top-bar,
.toolbar-view .bottom-bar {
  --headerbar-bg-color:     @surface_container_high;
  --headerbar-fg-color:     @on_surface;
  --headerbar-border-color: @outline_variant_color;
  --headerbar-shade-color:  @outline_variant_color;
}

/* Backdrop (unfocused window) variants */
headerbar:backdrop,
.titlebar:backdrop,
headerbar.titlebar:backdrop,
tabbar .box:backdrop,
searchbar > revealer > box:backdrop,
actionbar > revealer > box:backdrop,
toolbarview > .top-bar:backdrop,
toolbarview > .bottom-bar:backdrop {
  --headerbar-bg-color: @surface_container;
}

/* ── Explicit background override — use 'background' shorthand to reset ALL
 * background sub-properties. 'background: none' from libadwaita APPLICATION
 * CSS would win over 'background-color: x !important' in certain GTK4 cascade
 * edge cases, but 'background: x !important' beats it unambiguously.       */
/* NOTE: background uses surface_container_high (same as toolbar) intentionally.
 * Chrome/Brave sample the GTK headerbar background for kColorFrameActive, which
 * feeds kColorTabBackgroundInactiveFrameActive and then
 * kColorBookmarkBarSeparatorChromeRefresh.  If headerbar bg ≠ toolbar bg the
 * separator becomes visible.  container_high matches the toolbar, making the
 * separator blend in. */
headerbar,
.titlebar,
headerbar.titlebar,
.titlebar.horizontal,
adw-header-bar {
  background: @headerbar_bg_color !important;
  background-color: @headerbar_bg_color !important;
  background-image: none !important;
  border-image: none !important;
  color: @headerbar_fg_color !important;
}
headerbar:backdrop,
.titlebar:backdrop,
adw-header-bar:backdrop {
  background: @headerbar_bg_color !important;
  background-color: @headerbar_bg_color !important;
  background-image: none !important;
  border-image: none !important;
  color: @on_surface_variant_color !important;
  box-shadow: none !important;
}

/* tabbar — used in GNOME Web, Text Editor, etc. */
/* NOTE: border-bottom intentionally omitted — tabbar lives inside toolbarview > .top-bar;
 * the .top-bar already carries the separator. A second border here creates a double line. */
tabbar .box {
  background-color: @surface_container !important;
  color: @on_surface !important;
}
tabbar .box:backdrop {
  background-color: @surface_container !important;
}
tabbar tab {
  color: @on_surface_variant_color !important;
}
tabbar tab:checked {
  background-color: @surface_container_high !important;
  color: @on_surface !important;
}
tabbar tab:hover {
  background-color: @surface_bright_color !important;
}

/* searchbar — used in Nautilus, Files, Text Editor etc. */
searchbar > revealer > box {
  background-color: @surface_container !important;
  color: @on_surface !important;
  border-bottom: 1px solid @outline_variant_color !important;
}
searchbar > revealer > box:backdrop {
  background-color: @surface_container !important;
}

/* actionbar — used in Nautilus selection mode, GNOME Photos etc. */
actionbar > revealer > box {
  background-color: @surface_container !important;
  color: @on_surface !important;
  border-top: 1px solid @outline_variant_color !important;
}
actionbar > revealer > box:backdrop {
  background-color: @surface_container !important;
}

/* toolbarview bars — the GNOME 45+ replacement for headerbar. */
toolbarview > .top-bar,
toolbarview > .top-bar.raised,
toolbarview .top-bar,
.top-bar {
  background: @surface_container !important;
  color: @on_surface !important;
}
toolbarview > .top-bar:backdrop,
toolbarview > .top-bar.raised:backdrop,
toolbarview .top-bar:backdrop,
.top-bar:backdrop {
  background: @surface_container !important;
  color: @on_surface_variant_color !important;
}
toolbarview > .bottom-bar,
toolbarview > .bottom-bar.raised,
toolbarview .bottom-bar,
.bottom-bar {
  background-color: @surface_container_high !important;
  color: @on_surface !important;
  border-top: 1px solid @outline_variant_color !important;
}
.bottom-bar:backdrop {
  background-color: @surface_container !important;
}

/* toolbar (GTK3 & GTK4) */
toolbar {
  background-color: @surface_container_high !important;
  color: @on_surface !important;
  background-image: none !important;
}

headerbar .title,
.titlebar .title {
  color: @on_surface;
  font-weight: 600;
}
headerbar .subtitle,
.titlebar .subtitle {
  color: @on_surface_variant_color;
  font-size: smaller;
}

/* ════════════════════════════════════════════════════════════════════════════
 * 6. SIDEBAR & NAVIGATION SIDEBAR
 * ════════════════════════════════════════════════════════════════════════════ */

.sidebar,
.navigation-sidebar,
placessidebar,
placessidebar list {
  background-color: @sidebar_bg_color;
  color: @sidebar_fg_color;
  border-right: 1px solid @borders;
}

placessidebar > viewport.frame {
  border: none;
}

.sidebar row,
.navigation-sidebar row,
placessidebar row {
  border-radius: 6px;
  margin: 1px 4px;
  padding: 2px 6px;
  color: @on_surface;
}

.sidebar row:hover,
.navigation-sidebar row:hover,
placessidebar row:hover {
  background-color: alpha(@accent_bg_color, 0.08);
}

.sidebar row:selected,
.navigation-sidebar row:selected,
placessidebar row:selected {
  background-color: @secondary_container_color;
  color: @on_secondary_container_color;
}

.sidebar row:selected:focus,
.navigation-sidebar row:selected:focus,
placessidebar row:selected:focus {
  background-color: @accent_bg_color;
  color: @accent_fg_color;
}

/* ════════════════════════════════════════════════════════════════════════════
 * 7. BUTTONS
 *    Tonal Material You button hierarchy:
 *    flat < regular (tonal) < suggested-action (primary) < destructive
 * ════════════════════════════════════════════════════════════════════════════ */

/* Base button — tonal surface */
button {
  background-color: @surface_container_high;
  color: @on_surface;
  border: 1px solid alpha(@outline_variant_color, 0.65);
  border-radius: 6px;
  padding: 5px 12px;
  transition: background-color 120ms ease, box-shadow 120ms ease;
}
button:hover {
  background-color: @surface_bright_color;
  box-shadow: 0 1px 4px alpha(@outline_variant_color, 0.18);
}
button:active {
  background-color: @primary_container_color;
  color: @on_primary_container_color;
  border-color: transparent;
  box-shadow: none;
}
button:focus:focus-visible {
  outline: 2px solid @primary_color;
  outline-offset: 2px;
}
button:disabled {
  opacity: 0.45;
}

/* Suggested action — primary filled */
button.suggested-action,
.suggested-action {
  background-color: @accent_bg_color;
  color: @accent_fg_color;
  border-color: transparent;
  font-weight: 600;
}
button.suggested-action:hover,
.suggested-action:hover {
  background-color: mix(@accent_bg_color, white, 0.08);
  box-shadow: 0 2px 6px alpha(@accent_bg_color, 0.35);
}
button.suggested-action:active,
.suggested-action:active {
  background-color: mix(@accent_bg_color, @outline_variant_color, 0.08);
  box-shadow: none;
}

/* Destructive action — error filled */
button.destructive-action,
.destructive-action {
  background-color: ${destructive};
  color: ${on_destructive};
  border-color: transparent;
  font-weight: 600;
}
button.destructive-action:hover {
  background-color: mix(${destructive}, white, 0.08);
  box-shadow: 0 2px 6px alpha(${destructive}, 0.35);
}
button.destructive-action:active {
  background-color: mix(${destructive}, @outline_variant_color, 0.08);
  box-shadow: none;
}

/* Flat / icon-only buttons */
button.flat,
button.image-button.flat,
button.circular,
menubutton > button.flat,
windowcontrols button {
  background-color: transparent;
  border-color: transparent;
  box-shadow: none;
}
button.flat:hover,
button.image-button.flat:hover,
button.circular:hover,
menubutton > button.flat:hover,
windowcontrols button:hover {
  background-color: alpha(@window_fg_color, 0.08);
  border-color: transparent;
  box-shadow: none;
}
button.flat:active,
button.image-button.flat:active,
button.circular:active,
menubutton > button.flat:active,
windowcontrols button:active {
  background-color: alpha(@window_fg_color, 0.14);
  border-color: transparent;
  box-shadow: none;
}

/* Preserve libadwaita pill and circular button geometry */
button.circular,
menubutton.circular > button {
  border-radius: 9999px;
}
button.pill,
.pill {
  border-radius: 9999px;
  padding: 10px 28px;
}

/* Toggle buttons (active/checked state) */
button:checked,
button.toggle:checked {
  background-color: @secondary_container_color;
  color: @on_secondary_container_color;
  border-color: transparent;
}
button:checked:hover,
button.toggle:checked:hover {
  background-color: mix(@secondary_container_color, white, 0.08);
}

/* ════════════════════════════════════════════════════════════════════════════
 * 8. CHECKBOXES & RADIO BUTTONS
 * ════════════════════════════════════════════════════════════════════════════ */

checkbutton,
radiobutton {
  color: @on_surface;
  border-radius: 4px;
  padding: 2px 4px;
}
checkbutton:hover,
radiobutton:hover {
  background-color: alpha(@window_fg_color, 0.06);
}

check,
radio {
  background-color: transparent;
  border: 2px solid @outline_color;
  border-radius: 3px;
  min-width: 18px;
  min-height: 18px;
  transition: background-color 120ms ease, border-color 120ms ease;
}
radio { border-radius: 9px; }

check:checked,
check:indeterminate {
  background-color: @accent_bg_color;
  border-color: @accent_bg_color;
  color: @accent_fg_color;
}
radio:checked {
  background-color: @accent_bg_color;
  border-color: @accent_bg_color;
  color: @accent_fg_color;
}
check:disabled,
radio:disabled {
  opacity: 0.45;
}

/* ════════════════════════════════════════════════════════════════════════════
 * 9. SWITCH / TOGGLE
 * ════════════════════════════════════════════════════════════════════════════ */

switch {
  background-color: @outline_color;
  color: @surface;
  border-radius: 14px;
  transition: background-color 200ms ease;
  min-width: 52px;
  min-height: 28px;
}
switch:hover {
  background-color: mix(white, @outline_color, 0.1);
}
switch:checked {
  background-color: @accent_bg_color;
}
switch:checked:hover {
  background-color: mix(white, @accent_bg_color, 0.1);
}
switch:disabled {
  opacity: 0.45;
}

switch slider {
  background-color: @view_bg_color;
  border-radius: 12px;
  margin: 3px;
  min-width: 22px;
  min-height: 22px;
  box-shadow: 0 1px 4px alpha(@outline_variant_color, 0.3);
  transition: min-width 200ms ease, min-height 200ms ease,
              background-color 200ms ease;
}
switch:checked slider {
  background-color: @accent_fg_color;
  min-width: 26px;
  min-height: 26px;
}

/* ════════════════════════════════════════════════════════════════════════════
 * 10. ENTRY / TEXT INPUT
 * ════════════════════════════════════════════════════════════════════════════ */

entry,
.entry,
entry.search,
searchbar entry,
searchbar searchentry,
scrolledwindow > entry,
viewport > entry {
  background-color: @surface_container_low !important;
  background-image: none !important;
  color: @on_surface;
  border: 1px solid alpha(@outline_variant_color, 0.65);
  border-radius: 6px;
  padding: 6px 10px;
  caret-color: @primary_color;
  transition: border-color 150ms ease, box-shadow 150ms ease;
}
entry:focus-within,
.entry:focus-within,
entry.search:focus,
entry.search:focus-within,
searchbar entry:focus-within,
searchbar searchentry:focus-within,
scrolledwindow > entry:focus-within,
viewport > entry:focus-within {
  border-color: @primary_color;
  box-shadow: 0 0 0 2px alpha(@primary_color, 0.22);
  background-color: @surface_container_low !important;
  background-image: none !important;
}
entry:disabled,
.entry:disabled {
  opacity: 0.45;
}

entry > image { color: @on_surface_variant_color; }
entry > image:hover { color: @on_surface; }

entry > text,
entry text,
.entry > text,
.entry text,
entry.search > text,
entry.search text,
spinbutton > text,
spinbutton text {
  background-color: transparent !important;
  background-image: none !important;
  color: @on_surface;
}
entry:focus-within > text,
entry:focus-within text,
.entry:focus-within > text,
.entry:focus-within text,
entry.search:focus-within > text,
entry.search:focus-within text,
searchbar entry:focus-within > text,
searchbar entry:focus-within text,
searchbar searchentry:focus-within > text,
searchbar searchentry:focus-within text {
  background-color: transparent !important;
  background-image: none !important;
  color: @on_surface;
}

/* Placeholder */
entry > text > placeholder {
  color: @on_surface_variant_color;
  font-style: italic;
  opacity: 0.6;
}

/* Search entry */
entry.search,
headerbar entry.search,
.titlebar entry.search,
toolbarview > .top-bar entry.search,
searchbar entry,
searchbar entry.search,
searchbar searchentry,
searchentry {
  background-color: @surface_container_high !important;
  background-image: none !important;
  border: 1px solid alpha(@outline_variant_color, 0.65);
  border-radius: 24px;
}
entry.search:focus,
entry.search:focus-within,
headerbar entry.search:focus,
headerbar entry.search:focus-within,
.titlebar entry.search:focus,
.titlebar entry.search:focus-within,
toolbarview > .top-bar entry.search:focus,
toolbarview > .top-bar entry.search:focus-within,
searchbar entry:focus,
searchbar entry:focus-within,
searchbar entry.search:focus,
searchbar entry.search:focus-within,
searchbar searchentry:focus,
searchbar searchentry:focus-within,
searchentry:focus-within {
  border-color: @primary_color;
  box-shadow: 0 0 0 2px alpha(@primary_color, 0.22);
  background-color: @surface_container_high !important;
  background-image: none !important;
}
entry.search,
entry.search:focus,
entry.search:focus-within,
searchbar entry,
searchbar searchentry,
searchbar entry.search,
searchbar entry:focus-within,
searchbar entry.search:focus-within,
searchbar searchentry:focus-within {
  background-color: @surface_container_high !important;
  background-image: none !important;
}
entry.search > text,
entry.search text,
entry.search:focus-within > text,
entry.search:focus-within text,
searchentry > text,
searchentry text {
  background-color: transparent !important;
  background-image: none !important;
  color: @on_surface;
}
searchentry:focus-within > text,
searchentry:focus-within text {
  background-color: transparent !important;
  background-image: none !important;
  color: @on_surface;
}

/* Text view (skip GtkSourceView so Text Editor syntax schemes stay intact) */
textview:not(.sourceview),
textview:not(.sourceview) > text {
  background-color: @view_bg_color;
  color: @on_surface;
}
textview > text > selection,
entry > text > selection,
spinbutton > text > selection,
label selection,
searchentry > text > selection {
  background-color: @theme_selected_bg_color;
  color: @theme_selected_fg_color;
}

/* SpinButton */
spinbutton {
  background-color: @surface_container_high;
  border: 1px solid @outline_variant_color;
  border-radius: 6px;
}
spinbutton:focus-within {
  border-color: @accent_bg_color;
  box-shadow: 0 0 0 2px alpha(@accent_bg_color, 0.22);
}
spinbutton > text {
  background-color: transparent;
  color: @on_surface;
}
spinbutton > button {
  background-color: transparent;
  border: none;
  border-radius: 0;
  box-shadow: none;
}
spinbutton > button:hover {
  background-color: alpha(@window_fg_color, 0.08);
}

/* Linked widgets (button groups) */
.linked > entry,
.linked > entry:focus-within {
  border-radius: 0;
}
.linked > entry:first-child  { border-radius: 6px 0 0 6px; }
.linked > entry:last-child   { border-radius: 0 6px 6px 0; }
.linked > entry:only-child   { border-radius: 6px; }

/* ════════════════════════════════════════════════════════════════════════════
 * 11. COMBOBOX / DROPDOWN
 * ════════════════════════════════════════════════════════════════════════════ */

combobox,
dropdown {
  background-color: @surface_container_high;
  color: @on_surface;
  border: 1px solid @outline_variant_color;
  border-radius: 6px;
}
combobox:focus-within,
dropdown:focus-within {
  border-color: @accent_bg_color;
  box-shadow: 0 0 0 2px alpha(@accent_bg_color, 0.22);
}
combobox > .linked > entry,
combobox > .linked > button {
  background-color: transparent;
  border: none;
  box-shadow: none;
  color: @on_surface;
}

/* ════════════════════════════════════════════════════════════════════════════
 * 12. SCROLLBAR
 *     All rules use !important — WhiteSur GTK3 theme will otherwise win.
 *     GTK3 scrollbar node tree: scrollbar > contents > trough > slider
 *     GTK4 scrollbar node tree: scrollbar > trough > slider
 *     Both are covered via descendant selectors.
 * ════════════════════════════════════════════════════════════════════════════ */

/* Track background — whole scrollbar widget */
scrollbar,
scrollbar.vertical,
scrollbar.horizontal {
  background-color: @surface_container_low !important;
  border: none !important;
}

/* GTK3 intermediate 'contents' node + trough */
scrollbar > contents,
scrollbar trough,
scrollbar > trough,
scrollbar > contents > trough {
  background-color: @surface_container_low !important;
  border: none !important;
  border-radius: 100px !important;
}

/* Slider (thumb) */
scrollbar slider,
scrollbar trough > slider,
scrollbar > trough > slider,
scrollbar > contents > trough > slider {
  background-color: @on_surface_variant_color !important;
  border-radius: 100px !important;
  min-width: 6px !important;
  min-height: 6px !important;
  margin: 3px !important;
  transition: background-color 150ms ease, min-width 150ms ease,
              min-height 150ms ease;
}
scrollbar slider:hover,
scrollbar trough > slider:hover,
scrollbar > contents > trough > slider:hover {
  background-color: @on_surface !important;
  min-width: 8px !important;
  min-height: 8px !important;
  margin: 2px !important;
}
scrollbar slider:active,
scrollbar trough > slider:active,
scrollbar > contents > trough > slider:active {
  background-color: @accent_bg_color !important;
  min-width: 8px !important;
  min-height: 8px !important;
  margin: 2px !important;
}

/* Arrow buttons (GTK3 scrollbars with arrows) */
scrollbar button,
scrollbar > button {
  background-color: @surface_container !important;
  color: @on_surface !important;
  border: none !important;
  min-width: 14px !important;
  min-height: 14px !important;
}
scrollbar button:hover,
scrollbar > button:hover {
  background-color: @surface_container_high !important;
}

/* Overlay scrollbars (GTK4 default) */
scrollbar.overlay-indicator {
  background-color: transparent !important;
}
scrollbar.overlay-indicator trough,
scrollbar.overlay-indicator > trough {
  background-color: transparent !important;
}
scrollbar.overlay-indicator trough > slider,
scrollbar.overlay-indicator > trough > slider {
  background-color: @on_surface_variant_color !important;
  box-shadow: 0 0 0 1px alpha(@outline_variant_color, 0.2) !important;
  min-width: 6px !important;
  min-height: 6px !important;
}
scrollbar.overlay-indicator:not(.hovering):not(.dragging) {
  opacity: 0;
  transition: opacity 300ms ease;
}
scrollbar.overlay-indicator.hovering,
scrollbar.overlay-indicator.dragging {
  opacity: 1;
}

/* Scrollbar sizing */
scrollbar.vertical   slider { min-width: 6px !important; }
scrollbar.horizontal slider { min-height: 6px !important; }

/* ════════════════════════════════════════════════════════════════════════════
 * 13. PROGRESS BAR
 * ════════════════════════════════════════════════════════════════════════════ */

progressbar {
  color: @on_surface;
}
progressbar > trough {
  background-color: @surface_container_high;
  border-radius: 100px;
  min-height: 6px;
}
progressbar > trough > progress {
  background-color: @accent_bg_color;
  border-radius: 100px;
  min-height: 6px;
}
progressbar > trough > progress:indeterminate {
  background-image: linear-gradient(
    to right,
    transparent 0%,
    @accent_bg_color 30%,
    @accent_bg_color 70%,
    transparent 100%
  );
}
progressbar.osd > trough {
  background-color: alpha(@surface_container_highest, 0.6);
}
progressbar.osd > trough > progress {
  background-color: @accent_bg_color;
}

/* Level bar (e.g. storage usage) */
levelbar > trough {
  background-color: @surface_container_high;
  border-radius: 100px;
}
levelbar > trough > block.filled {
  background-color: @accent_bg_color;
  border-radius: 100px;
}
levelbar > trough > block.empty {
  background-color: transparent;
}
levelbar > trough > block.filled.high  { background-color: @success_color; }
levelbar > trough > block.filled.low   { background-color: @error_color; }

/* ════════════════════════════════════════════════════════════════════════════
 * 14. SCALE / SLIDER
 * ════════════════════════════════════════════════════════════════════════════ */

scale trough {
  background-color: @surface_container_high;
  border-radius: 100px;
  min-height: 4px;
  min-width: 4px;
}
scale trough > fill,
scale trough > highlight {
  background-color: @accent_bg_color;
  border-radius: 100px;
}
scale trough > slider {
  background-color: @accent_bg_color;
  border-radius: 100px;
  min-width: 18px;
  min-height: 18px;
  box-shadow: 0 1px 4px alpha(@outline_variant_color, 0.28);
  transition: min-width 120ms ease, min-height 120ms ease;
}
scale trough > slider:hover {
  background-color: mix(white, @accent_bg_color, 0.1);
  min-width: 22px;
  min-height: 22px;
  box-shadow: 0 2px 6px alpha(@accent_bg_color, 0.4);
}
scale trough > slider:active {
  min-width: 20px;
  min-height: 20px;
}
scale:disabled trough {
  opacity: 0.45;
}
scale marks > mark > indicator {
  background-color: @outline_variant_color;
}

/* ════════════════════════════════════════════════════════════════════════════
 * 15. NOTEBOOK / TABS
 * ════════════════════════════════════════════════════════════════════════════ */

notebook > header {
  background-color: @headerbar_bg_color;
  border-bottom: 1px solid @outline_variant_color;
  padding: 0 4px;
}
notebook > header.top    { border-bottom: 1px solid @outline_variant_color; }
notebook > header.bottom { border-top:    1px solid @outline_variant_color; }
notebook > header.left   { border-right:  1px solid @outline_variant_color; }
notebook > header.right  { border-left:   1px solid @outline_variant_color; }

notebook > header > tabs > tab {
  background-color: transparent;
  color: @on_surface_variant_color;
  padding: 8px 16px;
  border-radius: 0;
  border: none;
  border-bottom: 3px solid transparent;
  transition: color 150ms ease, border-color 150ms ease;
}
notebook > header > tabs > tab:hover {
  color: @on_surface;
  background-color: alpha(@window_fg_color, 0.06);
}
notebook > header > tabs > tab:checked {
  color: @accent_bg_color;
  border-bottom-color: @accent_bg_color;
  background-color: transparent;
  font-weight: 600;
}
notebook > header > tabs > tab button.flat {
  padding: 0;
  min-width: 20px;
  min-height: 20px;
  border-radius: 100px;
  color: @on_surface_variant_color;
}
notebook > header > tabs > tab button.flat:hover {
  background-color: alpha(@window_fg_color, 0.1);
  color: @on_surface;
}
notebook > stack {
  background-color: @view_bg_color;
  border: 1px solid @outline_variant_color;
}

/* ════════════════════════════════════════════════════════════════════════════
 * 16. TREEVIEW / LISTVIEW / COLUMNVIEW
 * ════════════════════════════════════════════════════════════════════════════ */

treeview.view,
columnview,
listview {
  background-color: @view_bg_color;
  color: @on_surface;
}

/* Column headers — all treeview header button variants (GTK3 + GTK4) */
treeview header,
treeview > header,
treeview header button,
treeview > header > button,
treeview.view > header > button,
columnview > header,
columnview > header > row > button,
columnview > header button {
  background-color: @surface_container !important;
  background-image: none !important;
  color: @on_surface_variant_color !important;
  border-bottom: 1px solid @outline_variant_color !important;
  border-right: 1px solid @outline_variant_color !important;
  border-radius: 0 !important;
  box-shadow: none !important;
  font-weight: 600;
  font-size: smaller;
  padding: 6px 10px;
}
/* Nautilus: column sort header matches body background for flat consistency.
 * padding-left 6px aligns the label with list row content (rows have margin: 1px 4px). */
window.nautilus-window columnview > header,
window.nautilus-window columnview > header > row,
window.nautilus-window columnview > header > row > button,
window.nautilus-window columnview > header button {
  background-color: @window_bg_color !important;
  border-top: none !important;
  border-bottom: none !important;
  border-right: 1px solid alpha(@outline_variant_color, 0.55) !important;
  border-left: none !important;
  box-shadow: none !important;
  padding: 5px 6px !important;
}
window.nautilus-window columnview > separator,
window.nautilus-window columnview separator {
  background-color: transparent !important;
  min-height: 0 !important;
  min-width: 0 !important;
  opacity: 0 !important;
}
window.nautilus-window columnview > listview {
  border-top: none !important;
}
treeview header button:hover,
treeview > header > button:hover,
treeview.view > header > button:hover,
columnview > header > row > button:hover,
columnview > header button:hover {
  background-color: @surface_bright_color !important;
  color: @on_surface !important;
}
treeview header button:active,
treeview > header > button:active,
treeview.view > header > button:active,
columnview > header > row > button:active,
columnview > header button:active {
  background-color: @surface_container_high !important;
  color: @primary_color !important;
}

/* path-bar / pathbar */
path-bar,
path-bar > button,
path-bar > button.text-button,
path-bar > button.image-button,
pathbar,
pathbar > button,
pathbar > button.text-button,
pathbar > button.image-button {
  background-color: @surface_container !important;
  background-image: none !important;
  border-image: none !important;
  color: @on_surface !important;
  box-shadow: none !important;
}
path-bar > button:hover,
pathbar > button:hover {
  background-color: @surface_container_high !important;
}
path-bar > button:checked,
path-bar > button:active,
pathbar > button:checked,
pathbar > button:active {
  background-color: @accent_bg_color !important;
  background-image: none !important;
  border-image: none !important;
  color: @accent_fg_color !important;
  box-shadow: none !important;
}

/* Row states */
treeview.view:hover,
listview > row:hover,
columnview > listview > row:hover {
  background-color: alpha(@window_fg_color, 0.05);
}
treeview.view:selected,
listview > row:selected,
columnview > listview > row:selected {
  background-color: @secondary_container_color;
  color: @on_secondary_container_color;
}
treeview.view:selected:focus,
listview > row:selected:focus,
columnview > listview > row:selected:focus {
  background-color: @accent_bg_color;
  color: @accent_fg_color;
}

/* Alternating row colors (subtle) */
treeview.view:nth-child(even) {
  background-color: alpha(@window_fg_color, 0.025);
}

/* Expanders */
treeview.view arrow {
  color: @on_surface_variant_color;
}
treeview.view arrow:hover {
  color: @on_surface;
}

/* ════════════════════════════════════════════════════════════════════════════
 * 17. SELECTION
 * ════════════════════════════════════════════════════════════════════════════ */

:selected {
  background-color: @accent_bg_color;
  color: @accent_fg_color;
}
/* Unfocused selection — tonal, less dominant */
:selected:not(:focus-within) {
  background-color: @theme_unfocused_selected_bg_color;
  color: @theme_unfocused_selected_fg_color;
}

row:selected {
  background-color: @secondary_container_color;
  color: @on_secondary_container_color;
}
row:selected:focus-within {
  background-color: @accent_bg_color;
  color: @accent_fg_color;
}

/* ════════════════════════════════════════════════════════════════════════════
 * 18. POPOVERS & CONTEXT MENUS
 * ════════════════════════════════════════════════════════════════════════════ */

/* Popover / dropdown menu rendering.
 *
 * Box-shadow on popover > contents bleeds into the popup window's empty space,
 * which requires alpha channel transparency to avoid black bleed — unreliable.
 * Fix: give window.popup.csd the menu background + border so it fills completely.
 * No empty space → no black area, regardless of compositor alpha support.
 */
popover,
popover.background,
popover:backdrop {
  background: none;
  background-color: transparent;
}
popover > arrow {
  background-color: @popover_bg_color;
  border: 1px solid alpha(@outline_variant_color, 0.65);
}
popover > contents,
popover.menu > contents,
popover.background > contents,
popover.menu.background > contents,
dropdown > popover.menu.background > contents {
  background: @popover_bg_color;
  background-color: @popover_bg_color;
  background-image: none;
  color: @popover_fg_color;
  border: 1px solid alpha(@outline_variant_color, 0.65);
  border-radius: 12px;
  padding: 6px;
  box-shadow: 0 6px 18px alpha(#000000, 0.28);
}

/* GTK3 menus */
menu,
.menu,
.context-menu {
  background-color: @popover_bg_color;
  color: @on_surface;
  border: 1px solid @outline_variant_color;
  border-radius: 10px;
  padding: 4px;
  box-shadow: 0 10px 28px alpha(@outline_variant_color, 0.12),
              0 2px   6px alpha(@primary_color, 0.04);
}

menuitem {
  color: @on_surface;
  border-radius: 6px;
  padding: 6px 10px;
  min-height: 30px;
  transition: background-color 100ms ease;
}
menuitem:hover,
modelbutton:hover {
  /* A translucent accent must keep the surface foreground.  Switching to the
   * on-accent foreground here can lose contrast before the fill is opaque. */
  background-color: alpha(@accent_color, 0.14);
  color: @on_surface;
}
menuitem:selected,
modelbutton:selected,
menuitem:active,
modelbutton:active {
  background-color: alpha(@accent_color, 0.22);
  color: @on_surface;
}
menuitem:disabled {
  color: alpha(@on_surface, 0.45);
}
menuitem accelerator {
  color: @on_surface_variant_color;
}
menuitem check,
menuitem radio {
  background-color: transparent;
  border: none;
  min-width: 14px;
  min-height: 14px;
}
menuitem check:checked,
menuitem radio:checked {
  color: @accent_color;
}

menu > arrow,
.menu > arrow {
  background-color: @popover_bg_color;
  color: @on_surface_variant_color;
  min-height: 16px;
}

/* Separator inside menus */
menu > separator,
.menu > separator,
menu separator,
.menu separator {
  background-color: @outline_variant_color;
  min-height: 1px;
  margin: 4px 8px;
}

/* Menu bar */
menubar {
  background-color: @headerbar_bg_color;
  color: @on_surface;
  padding: 0 4px;
}
menubar > item {
  padding: 4px 10px;
  border-radius: 6px;
  color: @on_surface;
}
menubar > item:hover {
  background-color: alpha(@window_fg_color, 0.08);
}
menubar > item:active,
menubar > item:checked {
  background-color: alpha(@accent_bg_color, 0.16);
  color: @accent_bg_color;
}

/* ════════════════════════════════════════════════════════════════════════════
 * 19. TOOLTIP
 * ════════════════════════════════════════════════════════════════════════════ */

tooltip,
tooltip.background {
  background-color: @surface_bright_color;
  color: @on_surface;
  border: 1px solid @outline_variant_color;
  border-radius: 6px;
  padding: 4px 10px;
  box-shadow: 0 2px 8px alpha(@outline_variant_color, 0.3);
}
tooltip > label {
  color: @on_surface;
}

/* ════════════════════════════════════════════════════════════════════════════
 * 20. CARDS
 * ════════════════════════════════════════════════════════════════════════════ */

.card {
  background-color: @card_bg_color;
  color: @card_fg_color;
  border: 1px solid @outline_variant_color;
  border-radius: 10px;
  box-shadow: 0 1px 4px alpha(@outline_variant_color, 0.2);
}
.card:hover {
  box-shadow: 0 2px 8px alpha(@outline_variant_color, 0.28);
  border-color: @outline_color;
}

/* ════════════════════════════════════════════════════════════════════════════
 * 21. DIALOGS
 * ════════════════════════════════════════════════════════════════════════════ */

dialog-host,
dialog-host > dialog,
dialog-host > dialog.background {
  background-color: transparent;
  background-image: none;
}
window.dialog,
window.messagedialog,
window.dialog-window,
window.dialog-window.alert,
messagedialog,
dialog-host > dialog.alert sheet {
  background-color: @dialog_bg_color !important;
  background-image: none !important;
  color: @dialog_fg_color !important;
}
dialog > box.dialog-vbox {
  background-color: @dialog_bg_color;
}
dialog-host > dialog.background sheet,
dialog.floating > sheet,
floating-sheet > sheet,
bottom-sheet > sheet {
  background-color: @window_bg_color !important;
  background-image: none !important;
  color: @window_fg_color !important;
}

/* ════════════════════════════════════════════════════════════════════════════
 * 22. FRAME & SEPARATOR
 * ════════════════════════════════════════════════════════════════════════════ */

frame > border,
.frame {
  border: 1px solid @outline_variant_color;
  border-radius: 6px;
}
/* NOTE: min-width/height intentionally 0.
 * Chrome/Brave in GTK4 mode sample a bare GtkSeparator's minimum size via
 * GetContentsSeparatorHeight() to determine the toolbar↔content separator height.
 * min-height: 1px was telling Chrome to render a 1px gap.  Menu separators and
 * paned separators have more-specific rules that keep their own sizing. */
separator {
  background-color: transparent;
  min-width: 0;
  min-height: 0;
}

/* ════════════════════════════════════════════════════════════════════════════
 * 23. INFO / STATUS BAR
 * ════════════════════════════════════════════════════════════════════════════ */

infobar {
  border-bottom: 1px solid @outline_variant_color;
}
infobar.info > revealer > box {
  background-color: @surface_container_high;
  color: @on_surface;
}
infobar.question > revealer > box {
  background-color: @primary_container_color;
  color: @on_primary_container_color;
}
infobar.warning > revealer > box {
  background-color: @warning_bg_color;
  color: @warning_fg_color;
}
infobar.error > revealer > box {
  background-color: @error_container_color;
  color: @on_error_container_color;
}

statusbar {
  background-color: @surface_container_low;
  color: @on_surface_variant_color;
  border-top: 1px solid @outline_variant_color;
  padding: 2px 8px;
  font-size: smaller;
}

/* ════════════════════════════════════════════════════════════════════════════
 * 24. LINK
 * ════════════════════════════════════════════════════════════════════════════ */

link,
label.link {
  color: @accent_bg_color;
  text-decoration-color: alpha(@accent_bg_color, 0.4);
}
link:hover,
label.link:hover {
  color: mix(white, @accent_bg_color, 0.15);
}
link:visited,
label.link:visited {
  color: @visited_link_color;
}

/* ════════════════════════════════════════════════════════════════════════════
 * 25. BADGE / PILL / TAG (GNOME 43+)
 * ════════════════════════════════════════════════════════════════════════════ */

.badge,
.tag {
  background-color: @secondary_container_color;
  color: @on_secondary_container_color;
  border-radius: 100px;
  padding: 2px 8px;
  font-size: smaller;
  font-weight: 600;
}

/* ════════════════════════════════════════════════════════════════════════════
 * 26. EXPANDER
 * ════════════════════════════════════════════════════════════════════════════ */

expander > title {
  color: @on_surface;
  padding: 4px 0;
}
expander > title:hover {
  background-color: alpha(@window_fg_color, 0.06);
}
expander > title > arrow {
  color: @on_surface_variant_color;
  transition: transform 200ms ease;
}

/* ════════════════════════════════════════════════════════════════════════════
 * 27. CALENDAR
 * ════════════════════════════════════════════════════════════════════════════ */

calendar {
  background-color: @view_bg_color;
  color: @on_surface;
  border: 1px solid @outline_variant_color;
  border-radius: 10px;
  padding: 8px;
}
calendar > header {
  background-color: @headerbar_bg_color;
  color: @on_surface;
  border-radius: 10px 10px 0 0;
  padding: 6px 8px;
}
calendar:selected,
calendar .highlight {
  background-color: @accent_bg_color;
  color: @accent_fg_color;
  border-radius: 100px;
  font-weight: 600;
}
calendar .today {
  color: @accent_bg_color;
  font-weight: 700;
}
calendar .other-month {
  color: alpha(@on_surface, 0.35);
}

/* ════════════════════════════════════════════════════════════════════════════
 * 28. OSD (on-screen display — volume/brightness overlays)
 * ════════════════════════════════════════════════════════════════════════════ */

.osd {
  background-color: alpha(${dark_container_high}, 0.88);
  color: ${dark_on_surface};
  border-radius: 14px;
  border: 1px solid alpha(${dark_outline_variant}, 0.45);
  box-shadow: 0 4px 16px alpha(#000000, 0.35);
}

/* ════════════════════════════════════════════════════════════════════════════
 * 29. CSD WINDOW DECORATION
 * ════════════════════════════════════════════════════════════════════════════ */

window.csd {
  outline-color: transparent;
  box-shadow: 0 8px 40px alpha(@outline_variant_color, 0.5),
              0 2px  6px alpha(@outline_variant_color, 0.3);
}
window.csd:backdrop {
  box-shadow: 0 4px 20px alpha(@outline_variant_color, 0.3),
              0 1px  3px alpha(@outline_variant_color, 0.2);
}
window.popup.csd {
  /* Fill the entire popup window with the menu background so there is no
   * empty space that could appear black. Border + radius here instead of
   * on popover > contents, removing any dependency on alpha transparency. */
  background-color: @popover_bg_color;
  background-image: none;
  border: 1.5px solid alpha(@outline_variant_color, 0.65);
  border-radius: 10px;
  box-shadow: none;
  outline: none;
}

/* ════════════════════════════════════════════════════════════════════════════
 * 30. ADDITIONAL SCAFFOLD SAFETY NETS
 *     Catch any remaining transparent-by-default containers.
 * ════════════════════════════════════════════════════════════════════════════ */

/* navigationview inner stack */
navigationview > stack {
  background-color: @window_bg_color !important;
  background-image: none !important;
}
/* adw-bin and generic overlay containers */
adw-bin,
.overlay > widget,
overlay > widget {
  background-color: transparent;
}

/* ════════════════════════════════════════════════════════════════════════════
 * 31. APP-SPECIFIC OVERRIDES
 * ════════════════════════════════════════════════════════════════════════════ */

/* Nautilus */
window.nautilus-window headerbar,
window.nautilus-window headerbar:backdrop,
.nautilus-window headerbar,
.nautilus-window headerbar:backdrop,
.nautilus-window.background.csd headerbar,
.nautilus-window.background.csd headerbar:backdrop {
  background-color: @window_bg_color !important;
  background-image: none !important;
  border-image: none !important;
  border-bottom: 1px solid alpha(@outline_variant_color, 0.5) !important;
}
window.nautilus-window toolbarview > .top-bar,
window.nautilus-window toolbarview > .top-bar.raised,
window.nautilus-window toolbarview .top-bar,
window.nautilus-window .top-bar {
  background: @window_bg_color !important;
  background-color: @window_bg_color !important;
  background-image: none !important;
  border-image: none !important;
  color: @on_surface !important;
  border-bottom: none !important;
  box-shadow: none !important;
}
window.nautilus-window toolbarview,
window.nautilus-window navigationsplitview,
window.nautilus-window navigationsplitview > .content-bin {
  background-color: @window_bg_color !important;
  background-image: none !important;
}
window.nautilus-window scrolledwindow,
window.nautilus-window scrolledwindow > viewport {
  background-color: @window_bg_color !important;
  background-image: none !important;
  border: none !important;
  box-shadow: none !important;
}
window.nautilus-window listview,
window.nautilus-window gridview,
window.nautilus-window .view,
window.nautilus-window .content-view {
  background-color: @window_bg_color !important;
  color: @on_surface !important;
}
window.nautilus-window .navigation-sidebar,
window.nautilus-window navigationsplitview > .sidebar-bin {
  background-color: @window_bg_color !important;
  color: @on_surface !important;
  border-right: 2px solid alpha(@outline_variant_color, 0.28) !important;
  box-shadow: 3px 0 14px -4px alpha(@outline_variant_color, 0.35) !important;
}
window.nautilus-window row:selected {
  background-color: @theme_selected_bg_color !important;
  color: @theme_selected_fg_color !important;
}
window.nautilus-window row:selected:not(:focus-within) {
  background-color: @theme_unfocused_selected_bg_color !important;
  color: @theme_unfocused_selected_fg_color !important;
}
/* Subtle row dividers in Nautilus list view */
window.nautilus-window listview > row {
  border-bottom: 1px solid alpha(@outline_variant_color, 0.08) !important;
}

/* Floating bar (Nautilus status / selection bar) */
.floating-bar {
  background-color: @surface_bright_color;
  border: 1px solid @outline_variant_color;
  border-radius: 100px;
  box-shadow: 0 2px 10px alpha(@outline_variant_color, 0.3);
}

/* GNOME Software / generic libadwaita */
.application-window toolbarview,
.application-window navigationview > stack {
  background-color: @window_bg_color !important;
  background-image: none !important;
}

/* ════════════════════════════════════════════════════════════════════════════
 * 32. MISCELLANEOUS POLISH
 * ════════════════════════════════════════════════════════════════════════════ */

/* Reduce libadwaita's white-highlight border on headerbars */
:root { --border-opacity: 6%; }

/* Spinner */
spinner { color: @accent_bg_color; }

/* Paned separator — 2px with top/bottom fade */
paned > separator {
  background-color: transparent;
  min-width: 2px;
  min-height: 2px;
}
paned.horizontal > separator {
  background-image: linear-gradient(to bottom,
    transparent 0%,
    alpha(@outline_variant_color, 0.55) 20%,
    alpha(@outline_variant_color, 0.55) 80%,
    transparent 100%);
}
paned.vertical > separator {
  background-image: linear-gradient(to right,
    transparent 0%,
    alpha(@outline_variant_color, 0.55) 20%,
    alpha(@outline_variant_color, 0.55) 80%,
    transparent 100%);
}

/* Group box label */
.groupbox label {
  color: @on_surface_variant_color;
  font-weight: 600;
  font-size: smaller;
}

/* Color swatch (e.g. color picker) */
colorchooser swatch,
.color-button {
  border: 2px solid @outline_variant_color;
  border-radius: 4px;
}
colorchooser swatch:selected {
  border-color: @accent_bg_color;
}

/* ════════════════════════════════════════════════════════════════════════════
 * 33. UNIVERSAL GTK4 OVERRIDES
 *     Use @named_colors so prefer-dark apps (Showtime, Celluloid, etc.)
 *     resolve to the dark Material You palette even when desktop is light.
 * ════════════════════════════════════════════════════════════════════════════ */

/* ── Window containers ─────────────────────────────────────────────────── */
window,
window.background,
window.csd,
window.main-window {
  background-color: @window_bg_color !important;
  color: @window_fg_color !important;
}
window.dialog,
window.messagedialog,
messagedialog {
  background-color: @dialog_bg_color !important;
  color: @dialog_fg_color !important;
}

/* ── All paned/box containers — transparent so parent bg shows through ─── */
paned,
box {
  background-color: transparent;
}

/* ── Path/location bars (filechooser, file managers) ────────────────────── */
.path-bar,
.path-bar button,
.location-bar,
.location-entry,
.breadcrumb {
  background-color: @surface_container !important;
  color: @on_surface !important;
}

/* ── Sidebars (universal) ────────────────────────────────────────────────── */
.sidebar,
.navigation-sidebar,
placessidebar,
placessidebar list,
placessidebar > viewport,
.sidebar-pane,
.sidebar-panel,
.sidebar > viewport,
.sidebar > scrolledwindow > viewport,
navigationsplitview > .sidebar-bin {
  background-color: @sidebar_bg_color !important;
  color: @on_surface !important;
}

/* ── Universal content views ─────────────────────────────────────────────── */
treeview,
treeview.view,
iconview,
iconview > cell,
columnview,
listview {
  background-color: @view_bg_color !important;
  color: @on_surface !important;
  background-image: none !important;
}

/* ── Content area selection states ──────────────────────────────────────── */
treeview:selected,
treeview > row:selected,
iconview:selected,
iconview > cell:selected,
listview > row:selected {
  background-color: @theme_selected_bg_color !important;
  color: @theme_selected_fg_color !important;
}

/* ── Nemo-specific CSS nodes ─────────────────────────────────────────────── */
nemo-places-sidebar,
nemo-places-sidebar list,
nemo-places-sidebar > scrolledwindow,
nemo-places-sidebar > scrolledwindow > *,
places-treeview {
  background-color: @surface_container_low !important;
  color: @on_surface !important;
  background-image: none !important;
}

/* ── Toolbars (universal) ────────────────────────────────────────────────── */
toolbar,
toolbar.primary-toolbar,
.toolbar,
GtkToolbar {
  background-color: @surface_container_high !important;
  color: @on_surface !important;
  background-image: none !important;
  border-image: none !important;
  border-bottom: 1px solid @outline_variant_color !important;
  box-shadow: none !important;
}
toolbar button,
toolbar > toolbutton,
toolbar > button,
.toolbar button {
  background-color: transparent !important;
  color: @on_surface !important;
  border: none !important;
  box-shadow: none !important;
}
toolbar button:hover,
.toolbar button:hover {
  background-color: alpha(@window_fg_color, 0.08) !important;
}

/* ── Menubars (universal) ────────────────────────────────────────────────── */
menubar {
  background-color: @surface_container_high !important;
  color: @on_surface !important;
  background-image: none !important;
}

/* ── Status bars (universal) ─────────────────────────────────────────────── */
statusbar,
.statusbar {
  background-color: @surface_container_low !important;
  color: @on_surface_variant_color !important;
  border-top: 1px solid @outline_variant_color !important;
}

/* ── .content-pane: libadwaita's content region in AdwNavigationSplitView ─── */
.content-pane {
  background-color: @window_bg_color !important;
  color: @window_fg_color !important;
}
.content-pane toolbarview,
.content-pane toolbarview.view {
  background-color: @window_bg_color !important;
}

/* ════════════════════════════════════════════════════════════════════════════
 * 34. @media (prefers-color-scheme: dark) — WALLPAPER-MATCHED DARK PALETTE
 *     Showtime, Celluloid, and dark-mode viewers request prefer-dark even when
 *     the desktop is in light mode. Bind all named colors and custom props to
 *     the derived dark Material You palette so they never turn half-white.
 * ════════════════════════════════════════════════════════════════════════════ */
@media (prefers-color-scheme: dark) {
  @define-color window_bg_color                 ${dark_bg};
  @define-color window_fg_color                 ${dark_on_bg};
  @define-color view_bg_color                   ${dark_surface};
  @define-color view_fg_color                   ${dark_on_surface};
  @define-color headerbar_bg_color              ${dark_container_high};
  @define-color headerbar_fg_color              ${dark_on_surface};
  @define-color headerbar_border_color          ${dark_outline_variant};
  @define-color headerbar_backdrop_color        ${dark_container};
  @define-color headerbar_shade_color           ${dark_outline_variant};
  @define-color headerbar_darker_shade_color    ${dark_container_low};
  @define-color sidebar_bg_color                ${dark_container_low};
  @define-color sidebar_fg_color                ${dark_on_surface};
  @define-color sidebar_backdrop_color          ${dark_bg};
  @define-color secondary_sidebar_bg_color      ${dark_container};
  @define-color secondary_sidebar_fg_color      ${dark_on_surface};
  @define-color card_bg_color                   ${dark_container};
  @define-color card_fg_color                   ${dark_on_surface};
  @define-color dialog_bg_color                 ${dark_container_high};
  @define-color dialog_fg_color                 ${dark_on_surface};
  @define-color popover_bg_color                ${dark_container_highest};
  @define-color popover_fg_color                ${dark_on_surface};
  @define-color thumbnail_bg_color              ${dark_container};
  @define-color thumbnail_fg_color              ${dark_on_surface};
  @define-color accent_color                    ${dark_primary};
  @define-color accent_bg_color                 ${dark_accent_bg};
  @define-color accent_fg_color                 ${dark_accent_fg};
  @define-color error_color                     ${dark_error};
  @define-color error_bg_color                  ${dark_error_container};
  @define-color error_fg_color                  ${dark_on_error_container};
  @define-color theme_selected_bg_color         ${dark_selected_bg};
  @define-color theme_selected_fg_color         ${dark_selected_fg};
  @define-color theme_unfocused_selected_bg_color ${dark_unfocused_selected_bg};
  @define-color theme_unfocused_selected_fg_color ${dark_unfocused_selected_fg};
  @define-color borders                         ${dark_outline_variant};
  @define-color on_surface                      ${dark_on_surface};
  @define-color on_surface_variant              ${dark_on_surface_variant};
  @define-color on_surface_variant_color        ${dark_on_surface_variant};
  @define-color surface_bright                  ${dark_surface_bright};
  @define-color surface_bright_color            ${dark_surface_bright};
  @define-color outline_color                   ${dark_outline};
  @define-color outline_variant_color           ${dark_outline_variant};
  @define-color primary_color                   ${dark_primary};
  @define-color on_primary_color                ${dark_on_primary};
  @define-color primary_container_color         ${dark_primary_container};
  @define-color on_primary_container_color      ${dark_on_primary_container};
  @define-color secondary_color                 ${dark_secondary};
  @define-color on_secondary_color              ${dark_on_secondary};
  @define-color secondary_container_color       ${dark_secondary_container};
  @define-color on_secondary_container_color    ${dark_on_secondary_container};
  @define-color tertiary_color                  ${dark_tertiary};
  @define-color on_tertiary_color               ${dark_on_tertiary};
  @define-color tertiary_container_color        ${dark_tertiary_container};
  @define-color on_tertiary_container_color     ${dark_on_tertiary_container};
  @define-color surface_container_lowest        ${dark_container_lowest};
  @define-color surface_container_low           ${dark_container_low};
  @define-color surface_container               ${dark_container};
  @define-color surface_container_high          ${dark_container_high};
  @define-color surface_container_highest       ${dark_container_highest};

  :root,
  window,
  window.background,
  .background {
    --window-bg-color:            ${dark_bg};
    --window-fg-color:            ${dark_on_bg};
    --view-bg-color:              ${dark_surface};
    --view-fg-color:              ${dark_on_surface};
    --headerbar-bg-color:         ${dark_container_high};
    --headerbar-fg-color:         ${dark_on_surface};
    --headerbar-border-color:     ${dark_outline_variant};
    --headerbar-backdrop-color:   ${dark_container};
    --headerbar-shade-color:      ${dark_outline_variant};
    --headerbar-darker-shade-color: ${dark_container_low};
    --sidebar-bg-color:           ${dark_container_low};
    --sidebar-fg-color:           ${dark_on_surface};
    --sidebar-backdrop-color:     ${dark_bg};
    --secondary-sidebar-bg-color: ${dark_container};
    --secondary-sidebar-fg-color: ${dark_on_surface};
    --card-bg-color:              ${dark_container};
    --card-fg-color:              ${dark_on_surface};
    --dialog-bg-color:            ${dark_container_high};
    --dialog-fg-color:            ${dark_on_surface};
    --popover-bg-color:           ${dark_container_highest};
    --popover-fg-color:           ${dark_on_surface};
    --thumbnail-bg-color:         ${dark_container};
    --thumbnail-fg-color:         ${dark_on_surface};
    --accent-color:               ${dark_primary};
    --accent-bg-color:            ${dark_accent_bg};
    --accent-fg-color:            ${dark_accent_fg};
    --error-color:                ${dark_error};
    --error-bg-color:             ${dark_error_container};
    --error-fg-color:             ${dark_on_error_container};
  }

  headerbar,
  .titlebar,
  adw-header-bar,
  toolbarview > .top-bar,
  toolbarview > .top-bar.raised,
  toolbarview .top-bar,
  .top-bar {
    background: ${dark_container_high} !important;
    color: ${dark_on_surface} !important;
  }
  headerbar:backdrop,
  .titlebar:backdrop,
  adw-header-bar:backdrop,
  toolbarview > .top-bar:backdrop,
  .top-bar:backdrop {
    background: ${dark_container_low} !important;
    color: ${dark_on_surface_variant} !important;
  }

  .content-pane {
    background-color: ${dark_bg} !important;
  }
  .content-pane toolbarview {
    background-color: ${dark_bg} !important;
  }
}

/* ════════════════════════════════════════════════════════════════════════════
 * MATERIA COMPATIBILITY
 * ════════════════════════════════════════════════════════════════════════════ */

@keyframes ripple {
  to { background-image: radial-gradient(circle, @primary_color 0%, transparent 0%); }
}
@keyframes ripple-on-slider {
  to { background-image: radial-gradient(farthest-side, @primary_color 100%, transparent 100%); }
}
@keyframes ripple-on-headerbar {
  from { background-image: radial-gradient(farthest-side, @primary_color 0%, transparent 0%); }
  to   { background-image: radial-gradient(farthest-side, @primary_color 100%, transparent 100%); }
}

entry, text, textview > text, searchentry, spinbutton {
  caret-color: @primary_color;
}

selection {
  background-color: @theme_selected_bg_color;
  color: @theme_selected_fg_color;
}
entry text selection,
entry > text > selection,
searchentry text selection,
searchentry > text > selection,
text selection {
  background-color: @theme_selected_bg_color;
  color: @theme_selected_fg_color;
}

.titlebar.selection-mode {
  background-color: @theme_selected_bg_color;
  color: @theme_selected_fg_color;
}
.titlebar.selection-mode button { color: @theme_selected_fg_color; }

button.suggested-action,
.suggested-action > button {
  background-color: @accent_bg_color;
  color: @accent_fg_color;
}

/* Headerbar controls — clean flat libadwaita style */
headerbar,
.titlebar,
toolbarview > .top-bar,
window.nautilus-window headerbar,
window.nautilus-window .top-bar,
window.nautilus-window .path-bar-box,
window.nautilus-window .location-bar,
window.nautilus-window .nautilus-path-bar {
  text-shadow: none !important;
  -gtk-icon-shadow: none !important;
  box-shadow: none !important;
}
headerbar separator,
.titlebar separator,
toolbarview > .top-bar separator,
window.nautilus-window headerbar separator,
window.nautilus-window .top-bar separator,
window.nautilus-window .linked separator,
window.nautilus-window pathbar separator,
window.nautilus-window .path-bar-box separator {
  background-color: alpha(@outline_variant_color, 0.45) !important;
  color: alpha(@outline_variant_color, 0.45) !important;
  box-shadow: none !important;
}
headerbar button.flat,
headerbar menubutton > button,
headerbar splitbutton > button,
.titlebar button.flat,
.titlebar menubutton > button,
.titlebar splitbutton > button,
toolbarview > .top-bar button.flat,
toolbarview > .top-bar menubutton > button,
toolbarview > .top-bar splitbutton > button,
headerbar windowcontrols button,
.titlebar windowcontrols button {
  background-color: transparent !important;
  background-image: none !important;
  border-color: transparent !important;
  color: @on_surface !important;
  box-shadow: none !important;
}
headerbar button.flat:hover,
headerbar menubutton > button:hover,
.titlebar button.flat:hover,
.titlebar menubutton > button:hover,
toolbarview > .top-bar button.flat:hover,
toolbarview > .top-bar menubutton > button:hover,
headerbar windowcontrols button:hover,
.titlebar windowcontrols button:hover {
  background-color: alpha(@on_surface, 0.08) !important;
  color: @on_surface !important;
}
headerbar button.flat:active,
headerbar button.flat:checked,
headerbar menubutton > button:active,
headerbar menubutton > button:checked,
.titlebar button.flat:active,
.titlebar button.flat:checked,
toolbarview > .top-bar button.flat:active,
toolbarview > .top-bar button.flat:checked {
  background-color: alpha(@primary_color, 0.18) !important;
  border-color: transparent !important;
  color: @on_surface !important;
}

/* Directory / location bar */
.location-bar,
.path-bar-box,
.nautilus-path-bar,
pathbar,
pathbar.linked,
headerbar .linked,
.titlebar .linked,
toolbarview > .top-bar .linked,
window.nautilus-window .location-bar,
window.nautilus-window .path-bar-box,
window.nautilus-window .nautilus-path-bar,
window.nautilus-window pathbar {
  background-color: @surface_container !important;
  background-image: none !important;
  border-color: alpha(@outline_variant_color, 0.45) !important;
  color: @on_surface !important;
  box-shadow: none !important;
  outline: none !important;
}
.location-bar entry,
.location-bar entry.flat,
.path-bar-box entry,
.path-bar-box entry.flat,
.nautilus-path-bar entry,
.nautilus-path-bar entry.flat,
headerbar entry,
headerbar entry.flat,
headerbar .linked > entry,
.titlebar entry,
.titlebar entry.flat,
.titlebar .linked > entry,
toolbarview > .top-bar entry,
toolbarview > .top-bar entry.flat,
toolbarview > .top-bar .linked > entry,
window.nautilus-window headerbar entry,
window.nautilus-window headerbar entry.flat,
window.nautilus-window headerbar .linked > entry,
window.nautilus-window .top-bar entry,
window.nautilus-window .top-bar entry.flat,
window.nautilus-window .top-bar .linked > entry,
window.nautilus-window .location-bar entry,
window.nautilus-window .location-bar entry.flat {
  background-color: @surface_container !important;
  background-image: none !important;
  border: 1px solid alpha(@outline_variant_color, 0.38) !important;
  outline: none !important;
  outline-color: transparent !important;
  color: @on_surface !important;
  box-shadow: none !important;
}
.location-bar entry:focus-within,
.location-bar entry.flat:focus-within,
.path-bar-box entry:focus-within,
.path-bar-box entry.flat:focus-within,
.nautilus-path-bar entry:focus-within,
.nautilus-path-bar entry.flat:focus-within,
headerbar entry:focus-within,
headerbar entry.flat:focus-within,
headerbar .linked > entry:focus-within,
.titlebar entry:focus-within,
.titlebar entry.flat:focus-within,
.titlebar .linked > entry:focus-within,
toolbarview > .top-bar entry:focus-within,
toolbarview > .top-bar entry.flat:focus-within,
toolbarview > .top-bar .linked > entry:focus-within,
window.nautilus-window headerbar entry:focus-within,
window.nautilus-window headerbar entry.flat:focus-within,
window.nautilus-window headerbar .linked > entry:focus-within,
window.nautilus-window .top-bar entry:focus-within,
window.nautilus-window .top-bar entry.flat:focus-within,
window.nautilus-window .top-bar .linked > entry:focus-within,
window.nautilus-window .location-bar entry:focus-within,
window.nautilus-window .location-bar entry.flat:focus-within {
  background-color: @surface_container !important;
  border: 1px solid @primary_container_color !important;
  outline: none !important;
  outline-color: transparent !important;
  box-shadow: 0 0 0 1px alpha(@primary_color, 0.18) !important;
}
.location-bar entry > text,
.path-bar-box entry > text,
.nautilus-path-bar entry > text,
headerbar entry > text,
.titlebar entry > text,
toolbarview > .top-bar entry > text,
window.nautilus-window headerbar entry > text,
window.nautilus-window .top-bar entry > text,
window.nautilus-window .location-bar entry > text {
  color: @on_surface !important;
}
.location-bar entry image,
.path-bar-box entry image,
.nautilus-path-bar entry image,
headerbar entry image,
.titlebar entry image,
toolbarview > .top-bar entry image,
window.nautilus-window headerbar entry image,
window.nautilus-window .top-bar entry image,
window.nautilus-window .location-bar entry image {
  color: @on_surface_variant_color !important;
  -gtk-icon-shadow: none !important;
}
.location-bar,
.path-bar-box,
.nautilus-path-bar,
pathbar,
window.nautilus-window .location-bar,
window.nautilus-window .path-bar-box,
window.nautilus-window .nautilus-path-bar,
window.nautilus-window pathbar,
headerbar .linked,
.titlebar .linked,
toolbarview > .top-bar .linked {
  box-shadow: none !important;
  outline: none !important;
  border-color: transparent !important;
}
window.nautilus-window headerbar *,
window.nautilus-window .top-bar *,
window.nautilus-window .location-bar *,
window.nautilus-window .path-bar-box *,
window.nautilus-window .nautilus-path-bar * {
  text-shadow: none !important;
  -gtk-icon-shadow: none !important;
}

.path-bar-box .nautilus-path-bar button,
.titlebar .path-bar button,
pathbar.linked > button,
window.nautilus-window pathbar > button,
window.nautilus-window .nautilus-path-bar button {
  background-color: transparent;
  border-color: transparent;
  box-shadow: none;
  color: @on_surface;
}
.path-bar-box .nautilus-path-bar button:hover,
.titlebar .path-bar button:hover,
pathbar.linked > button:hover,
window.nautilus-window pathbar > button:hover,
window.nautilus-window .nautilus-path-bar button:hover {
  background-color: alpha(@on_surface, 0.08);
}
.path-bar-box .nautilus-path-bar button:checked,
.titlebar .path-bar button:checked,
pathbar.linked > button:checked,
window.nautilus-window pathbar > button:checked,
window.nautilus-window .nautilus-path-bar button:checked {
  background-color: alpha(@primary_color, 0.18);
  color: @primary_color;
}

/* ════════════════════════════════════════════════════════════════════════════
 * 35. SHOWTIME & MEDIA APPS (Loupe, Amberol, Decibels, Celluloid, Papers,
 *     GNOME Text Editor)
 * ════════════════════════════════════════════════════════════════════════════ */

/* Showtime video HUD — transparent circular controls with crisp white icons */
button.overlaid,
button.highlighted,
menubutton.overlaid > button,
menubutton.highlighted > button,
windowcontrols.overlaid > button,
windowcontrols.overlaid > button > image {
  background: transparent;
  background-color: transparent;
  background-image: none;
  border-color: transparent;
  box-shadow: none;
  border-radius: 9999px;
  color: #ffffff;
}
button.overlaid:hover,
button.highlighted:hover,
menubutton.overlaid > button:hover,
menubutton.highlighted > button:hover,
windowcontrols.overlaid > button:hover > image {
  background-color: alpha(#ffffff, 0.16);
  border-color: transparent;
  box-shadow: none;
}
button.overlaid:active,
button.highlighted:active,
menubutton.overlaid > button:active,
menubutton.highlighted > button:active,
windowcontrols.overlaid > button:active > image {
  background-color: alpha(#ffffff, 0.24);
  border-color: transparent;
  box-shadow: none;
}
image.overlaid,
label.overlaid,
spinner.overlaid,
button.overlaid label,
button.overlaid image,
menubutton.overlaid image,
menubutton.overlaid arrow,
menubutton.overlaid label,
windowcontrols.overlaid image {
  color: #ffffff;
}

/* Showtime resume / restart cards */
#resume_button.overlaid,
#restart_button.overlaid {
  background-color: alpha(${dark_container_high}, 0.78);
  border: 1px solid alpha(#ffffff, 0.16);
  border-radius: 16px;
  color: #ffffff;
}
#resume_button.overlaid:hover,
#restart_button.overlaid:hover {
  background-color: alpha(${dark_container_highest}, 0.90);
}

/* Showtime video seekbar — wallpaper-matched Material You accent */
scale.overlaid trough {
  background-color: alpha(#ffffff, 0.28);
  min-height: 5px;
}
scale.overlaid trough > highlight,
scale.overlaid trough > fill {
  background-color: ${dark_primary};
}
scale.overlaid trough > slider {
  background-color: ${dark_primary};
  min-width: 16px;
  min-height: 16px;
  box-shadow: 0 1px 6px alpha(#000000, 0.45);
}

/* Showtime popovers & toggle groups */
#video-page popover > contents {
  background-color: ${dark_container_highest};
  color: ${dark_on_surface};
  border-color: alpha(${dark_outline_variant}, 0.65);
}
toggle-group button:checked,
togglegroup button:checked {
  background-color: @primary_container_color;
  color: @on_primary_container_color;
  border-color: transparent;
}

/* Floating OSD controls & toasts (Loupe, Celluloid, Papers, Showtime) */
box.osd,
toolbar.osd {
  border-radius: 14px;
}
toast,
.osd.circular,
.osd.pill {
  background-color: alpha(${dark_container_high}, 0.88);
  color: ${dark_on_surface};
  border: 1px solid alpha(${dark_outline_variant}, 0.45);
  border-radius: 9999px;
}
.osd button,
toast button {
  background-color: transparent;
  border-color: transparent;
  box-shadow: none;
  color: ${dark_on_surface};
}
.osd button:hover,
toast button:hover {
  background-color: alpha(${dark_on_surface}, 0.12);
}

/* Celluloid unified image & video viewer — Material You floating HUD */
celluloid-video-area {
  background-color: ${dark_bg};
}
headerbar.floating-header {
  background: alpha(${dark_container_high}, 0.84);
  background-color: alpha(${dark_container_high}, 0.84);
  color: ${dark_on_surface};
  border: 1px solid alpha(${dark_outline_variant}, 0.42);
  border-radius: 9999px;
  box-shadow: 0 4px 16px alpha(#000000, 0.35);
}
headerbar.floating-header windowtitle title,
headerbar.floating-header windowtitle subtitle,
headerbar.floating-header button,
headerbar.floating-header menubutton > button {
  color: ${dark_on_surface};
}
.control-box.osd.undocked {
  background: alpha(${dark_container_high}, 0.88);
  background-color: alpha(${dark_container_high}, 0.88);
  color: ${dark_on_surface};
  border: 1px solid alpha(${dark_outline_variant}, 0.42);
  border-radius: 18px;
  padding: 4px 8px;
  box-shadow: 0 6px 20px alpha(#000000, 0.40);
}
.control-box.osd.docked {
  background-color: ${dark_container};
  color: ${dark_on_surface};
  border-top: 1px solid alpha(${dark_outline_variant}, 0.35);
}
.control-box.osd button {
  background: transparent;
  border-color: transparent;
  box-shadow: none;
  color: ${dark_on_surface};
  border-radius: 9999px;
}
.control-box.osd button:hover {
  background-color: alpha(${dark_on_surface}, 0.12);
}
celluloid-seek-bar scale trough {
  background-color: alpha(${dark_on_surface}, 0.24);
  border-radius: 9999px;
  min-height: 5px;
}
celluloid-seek-bar scale trough > highlight {
  background-color: ${dark_primary};
  border-radius: 9999px;
}
celluloid-seek-bar scale trough > slider {
  background-color: ${dark_on_surface};
  border: 2px solid ${dark_primary};
  border-radius: 9999px;
  min-width: 14px;
  min-height: 14px;
}

/* Amberol — keep sliderless volume bar thumb hidden */
.main-window volume > scale trough > slider {
  opacity: 0;
  min-width: 0;
  min-height: 0;
  box-shadow: none;
}

/* GNOME Text Editor — preserve theme selector swatches */
window.org-gnome-TextEditor themeselector checkbutton.light {
  background-color: #ffffff;
}
window.org-gnome-TextEditor themeselector checkbutton.dark {
  background-color: #202020;
}
window.org-gnome-TextEditor themeselector checkbutton radio {
  background: none;
  border: none;
  box-shadow: none;
}

/* ════════════════════════════════════════════════════════════════════════════
 * SCROLL EDGE
 * ════════════════════════════════════════════════════════════════════════════ */

* { --shade-color: alpha(@outline_variant_color, 0.3); }

overshoot.top,
scrolledwindow > overshoot.top {
  background-color: transparent;
  background-image: radial-gradient(farthest-side at top, alpha(@primary_color, 0.12) 0%, transparent 100%);
  box-shadow: none;
}
overshoot.bottom,
scrolledwindow > overshoot.bottom {
  background-color: transparent;
  background-image: radial-gradient(farthest-side at bottom, alpha(@primary_color, 0.12) 0%, transparent 100%);
  box-shadow: none;
}
overshoot.left,
scrolledwindow > overshoot.left {
  background-color: transparent;
  background-image: radial-gradient(farthest-side at left, alpha(@primary_color, 0.12) 0%, transparent 100%);
  box-shadow: none;
}
overshoot.right,
scrolledwindow > overshoot.right {
  background-color: transparent;
  background-image: radial-gradient(farthest-side at right, alpha(@primary_color, 0.12) 0%, transparent 100%);
  box-shadow: none;
}

undershoot.top,
scrolledwindow > undershoot.top {
  background-color: transparent;
  background-image: linear-gradient(to bottom, alpha(@outline_variant_color, 0.2), transparent);
  box-shadow: none;
}
undershoot.bottom,
scrolledwindow > undershoot.bottom {
  background-color: transparent;
  background-image: linear-gradient(to top, alpha(@outline_variant_color, 0.2), transparent);
  box-shadow: none;
}
undershoot.left,
scrolledwindow > undershoot.left {
  background-color: transparent;
  background-image: linear-gradient(to right, alpha(@outline_variant_color, 0.2), transparent);
  box-shadow: none;
}
undershoot.right,
scrolledwindow > undershoot.right {
  background-color: transparent;
  background-image: linear-gradient(to left, alpha(@outline_variant_color, 0.2), transparent);
  box-shadow: none;
}

CSS
)

# ── Geometry CSS ─────────────────────────────────────────────────────────────
geometry_css=$(cat <<'CSS'
/*
 * Quickshell GTK geometry tuning.
 * Keep values concrete: GTK's CSS parser does not support :root custom
 * properties or var(), even though the syntax looks like browser CSS.
 */

window.csd,
window.csd.background,
dialog.background,
messagedialog.background {
  border-radius: 12px;
}

headerbar,
.titlebar {
  min-height: 40px;
  padding: 2px 4px;
}

button,
modelbutton,
menubutton > button,
splitbutton > button,
entry,
spinbutton,
combobox,
dropdown {
  min-height: 26px;
  padding: 2px 6px;
  margin: 2px;
  border-radius: 6px;
}

list row,
listview row,
columnview row,
sidebar row,
navigation-sidebar row {
  margin: 1px 4px;
  border-radius: 8px;
}

menu,
.menu {
  padding: 4px;
  border-radius: 10px;
}

menuitem {
  min-height: 26px;
  padding: 2px 6px;
  margin: 1px 2px;
  border-radius: 6px;
}

popover {
  border-radius: 10px;
}

notebook > stack,
frame,
.card {
  border-radius: 8px;
}

/* Motion */
button,
modelbutton,
menubutton > button,
splitbutton > button {
  transition: background-color 120ms cubic-bezier(0.4, 0, 0.2, 1),
              box-shadow       120ms cubic-bezier(0.4, 0, 0.2, 1),
              color            120ms cubic-bezier(0.4, 0, 0.2, 1);
}
entry,
spinbutton {
  transition: border-color 150ms cubic-bezier(0.4, 0, 0.2, 1),
              box-shadow   150ms cubic-bezier(0.4, 0, 0.2, 1);
}

CSS
)

# ── GTK4-safe geometry CSS (preserves libadwaita pill/circular/HUD buttons) ──
gtk4_geometry_css=$(cat <<'CSS'
window.csd,
window.csd.background,
dialog.background,
messagedialog.background {
  border-radius: 12px;
}

headerbar,
.titlebar {
  min-height: 40px;
}

list row,
listview row,
columnview row,
sidebar row,
navigation-sidebar row {
  margin: 1px 4px;
  border-radius: 8px;
}

menu,
.menu {
  padding: 4px;
  border-radius: 10px;
}

popover > contents {
  border-radius: 12px;
}

notebook > stack,
frame,
.card {
  border-radius: 8px;
}

/* Motion */
button,
modelbutton,
menubutton > button,
splitbutton > button {
  transition: background-color 120ms cubic-bezier(0.4, 0, 0.2, 1),
              box-shadow       120ms cubic-bezier(0.4, 0, 0.2, 1),
              color            120ms cubic-bezier(0.4, 0, 0.2, 1);
}
entry,
spinbutton {
  transition: border-color 150ms cubic-bezier(0.4, 0, 0.2, 1),
              box-shadow   150ms cubic-bezier(0.4, 0, 0.2, 1);
}

CSS
)

# ── GTK3-safe CSS ─────────────────────────────────────────────────────────────
# GTK3 rejects CSS custom properties (--var), :root, var(), @media prefers-color-scheme.
# This separate heredoc uses only GTK3-compatible syntax:
#   • @define-color tokens (override named colors globally — fixes Nemo, Thunar)
#   • Simple selectors without :root / var() / :focus-within
#   • Hex / alpha() color values only
gtk3_colors_css=$(cat <<GTK3CSS
/*
 * Material You GTK3 color bridge — GTK3-safe, no !important.
 * User CSS priority (800) > theme CSS priority (200) so we win without it.
 * Generated from: $COLORS_JSON
 */

/* ══════════════════════════════════════════════════════════════
 * 1. @define-color TOKENS
 *    These override named colors globally — every GTK3 widget that
 *    reads @bg_color, @base_color, @selected_bg_color etc. gets our
 *    Material You colors automatically, including NemoIconContainer.
 * ══════════════════════════════════════════════════════════════ */
@define-color theme_fg_color            ${on_bg};
@define-color theme_bg_color            ${bg};
@define-color theme_base_color          ${surface};
@define-color theme_text_color          ${on_surface};
@define-color theme_selected_bg_color   ${selected_bg};
@define-color theme_selected_fg_color   ${selected_fg};
@define-color theme_unfocused_fg_color  ${on_bg};
@define-color theme_unfocused_bg_color  ${bg};
@define-color theme_unfocused_base_color ${surface};
@define-color theme_unfocused_text_color ${on_surface};
@define-color theme_unfocused_selected_bg_color  ${unfocused_selected_bg};
@define-color theme_unfocused_selected_fg_color  ${unfocused_selected_fg};
@define-color fg_color                  ${on_bg};
@define-color bg_color                  ${bg};
@define-color base_color                ${surface};
@define-color text_color                ${on_surface};
@define-color selected_bg_color         ${selected_bg};
@define-color selected_fg_color         ${selected_fg};
@define-color insensitive_bg_color      ${container_low};
@define-color insensitive_fg_color      ${on_surface_variant};
@define-color insensitive_base_color    ${surface};
@define-color unfocused_insensitive_color ${on_surface_variant};
@define-color borders                   ${outline_variant};
@define-color unfocused_borders         ${outline_variant};
@define-color link_color                ${primary};
@define-color placeholder_text_color    ${on_surface_variant};
@define-color content_view_bg           ${surface};
@define-color text_view_bg              ${surface};
@define-color wm_bg                     ${container_high};
@define-color wm_bg_unfocused           ${container};

@define-color accent_color              ${primary};
@define-color accent_bg_color           ${accent_bg};
@define-color accent_fg_color           ${accent_fg};
@define-color destructive_color         ${destructive};
@define-color destructive_bg_color      ${destructive};
@define-color destructive_fg_color      ${on_destructive};
@define-color success_color             ${success_color};
@define-color warning_color             ${warning_color};
@define-color error_color               ${error};

@define-color window_bg_color           ${bg};
@define-color window_fg_color           ${on_bg};
@define-color view_bg_color             ${surface};
@define-color view_fg_color             ${on_surface};
@define-color headerbar_bg_color        ${container_high};
@define-color headerbar_fg_color        ${on_surface};
@define-color headerbar_border_color    ${outline_variant};
@define-color headerbar_backdrop_color  ${container};
@define-color headerbar_shade_color     ${outline_variant};
@define-color sidebar_bg_color          ${container_low};
@define-color sidebar_fg_color          ${on_surface};
@define-color card_bg_color             ${container};
@define-color card_fg_color             ${on_surface};
@define-color popover_bg_color          ${container_highest};
@define-color popover_fg_color          ${on_surface};
@define-color thumbnail_bg_color        ${container};
@define-color thumbnail_fg_color        ${on_surface};

@define-color primary_color              ${primary};
@define-color on_primary_color           ${on_primary};
@define-color primary_container_color    ${primary_container};
@define-color on_primary_container_color ${on_primary_container};
@define-color secondary_color            ${secondary};
@define-color on_secondary_color         ${on_secondary};
@define-color secondary_container_color  ${secondary_container};
@define-color on_secondary_container_color ${on_secondary_container};
@define-color outline_color              ${outline};
@define-color outline_variant_color      ${outline_variant};
@define-color on_surface                 ${on_surface};
@define-color on_surface_variant         ${on_surface_variant};
@define-color surface_bright             ${surface_bright};
@define-color surface_container_lowest  ${container_lowest};
@define-color surface_container_low     ${container_low};
@define-color surface_container         ${container};
@define-color surface_container_high    ${container_high};
@define-color surface_container_highest ${container_highest};

/* ══════════════════════════════════════════════════════════════
 * 2. WINDOW & BACKGROUND
 * ══════════════════════════════════════════════════════════════ */
window,
window.background,
.background,
dialog {
  background-color: ${bg};
  color: ${on_bg};
}

/* GTK3 containers don't inherit background — set them explicitly so nothing
 * falls through to the theme's default grey. Specific widgets override below. */
window:not(.lunar):not(.lunar-dialog) > box,
window:not(.lunar):not(.lunar-dialog) > grid,
window:not(.lunar):not(.lunar-dialog) > stack,
window:not(.lunar):not(.lunar-dialog) > paned,
window:not(.lunar):not(.lunar-dialog) > box > box,
window:not(.lunar):not(.lunar-dialog) > box > grid,
window:not(.lunar):not(.lunar-dialog) > box > stack,
window:not(.lunar):not(.lunar-dialog) > box > paned,
window:not(.lunar):not(.lunar-dialog) > box > box > box,
window:not(.lunar):not(.lunar-dialog) > box > box > paned {
  background-color: ${bg};
  color: ${on_surface};
}

/* ══════════════════════════════════════════════════════════════
 * 3. HEADERBAR & TITLEBAR
 * ══════════════════════════════════════════════════════════════ */
headerbar,
.titlebar,
headerbar.titlebar,
.titlebar.horizontal {
  background-color: ${container_high};
  background-image: none;
  color: ${on_surface};
  border-bottom: 1px solid ${outline_variant};
  box-shadow: none;
}
headerbar:backdrop,
.titlebar:backdrop {
  background-color: ${container};
  background-image: none;
  color: ${on_surface_variant};
  box-shadow: none;
}
headerbar .title,
.titlebar .title {
  color: ${on_surface};
  font-weight: 600;
}
headerbar .subtitle,
.titlebar .subtitle {
  color: ${on_surface_variant};
}

/* ══════════════════════════════════════════════════════════════
 * 4. TOOLBAR — Thunar, Nemo primary-toolbar
 * ══════════════════════════════════════════════════════════════ */
toolbar,
toolbar.primary-toolbar,
.toolbar,
.primary-toolbar {
  background-color: ${container_high};
  background-image: none;
  color: ${on_surface};
  box-shadow: none;
  /* border-bottom-width is 0 (default), but border-bottom-color still defaults
   * to currentColor.  Chrome/Brave read border-bottom-color from the GTK3
   * toolbar widget for the toolbar↔bookmarks separator colour, so we must
   * explicitly make it transparent. */
  border-color: transparent;
}
/* NOTE: no border-bottom set — only border-color: transparent to zero the
 * colour so Chromium doesn't draw a visible toolbar↔bookmarks separator.
 * File managers (Thunar, Nemo) override their toolbar borders below. */
toolbar:backdrop,
.toolbar:backdrop,
.primary-toolbar:backdrop {
  background-color: ${container};
}
toolbar button,
toolbar > toolbutton,
.toolbar button,
.primary-toolbar button {
  background-color: transparent;
  background-image: none;
  color: ${on_surface};
  border: none;
  box-shadow: none;
}
toolbar button:hover,
.toolbar button:hover,
.primary-toolbar button:hover {
  background-color: alpha(white, 0.08);
}
toolbar button:active,
.toolbar button:active {
  background-color: alpha(white, 0.16);
}

/* GTK3 file manager headerbars/toolbars */
.nemo-window headerbar,
.nemo-window .titlebar,
.thunar headerbar,
.thunar .titlebar,
.thunar-window headerbar,
.thunar-window .titlebar,
window.thunar,
window.thunar-window,
window.thunar-window.background,
window.thunar-window.background.csd,
window.nemo-window,
window.nemo-window.background,
window.nemo-window.background.csd,
window.nemo-window headerbar,
window.thunar-window headerbar,
.nemo-window toolbar,
.nemo-window toolbar.primary-toolbar,
.thunar toolbar,
.thunar toolbar.primary-toolbar,
.thunar-window toolbar,
.thunar-window toolbar.primary-toolbar,
.thunar box,
.thunar-window box,
.thunar .standard-toolbar,
.thunar-window .standard-toolbar,
.thunar .location-toolbar,
.thunar-window .location-toolbar,
.nemo-window .primary-toolbar,
.thunar .primary-toolbar,
.thunar-window .primary-toolbar {
  background-color: ${container} !important;
  background-image: none !important;
  color: ${on_surface} !important;
  border-color: ${outline_variant} !important;
  box-shadow: none !important;
}
.thunar,
.thunar-window,
window.thunar,
window.thunar-window,
.thunar grid,
.thunar-window grid,
.thunar paned,
.thunar-window paned,
.thunar notebook,
.thunar-window notebook,
.thunar scrolledwindow,
.thunar-window scrolledwindow {
  background-color: ${bg} !important;
  background-image: none !important;
  color: ${on_surface} !important;
}
.thunar headerbar,
.thunar-window headerbar,
.thunar .titlebar,
.thunar-window .titlebar,
.thunar toolbar,
.thunar-window toolbar,
.thunar .standard-toolbar,
.thunar-window .standard-toolbar,
.thunar .location-toolbar,
.thunar-window .location-toolbar,
.thunar .primary-toolbar,
.thunar-window .primary-toolbar {
  background: ${container} !important;
  background-color: ${container} !important;
  background-image: none !important;
  color: ${on_surface} !important;
  border-bottom: 1px solid ${outline_variant} !important;
  box-shadow: none !important;
}
.nemo-window headerbar button,
.nemo-window toolbar button,
.thunar headerbar button,
.thunar toolbar button,
.thunar-window headerbar button,
.thunar-window toolbar button,
.thunar .standard-toolbar button,
.thunar-window .standard-toolbar button,
.thunar .location-toolbar button,
.thunar-window .location-toolbar button,
.nemo-window .linked > button,
.thunar .linked > button,
.thunar-window .linked > button {
  background-color: ${container} !important;
  background-image: none !important;
  color: ${on_surface} !important;
  border-color: ${outline_variant} !important;
  box-shadow: none !important;
}
.nemo-window headerbar button:hover,
.nemo-window toolbar button:hover,
.thunar headerbar button:hover,
.thunar toolbar button:hover,
.thunar-window headerbar button:hover,
.thunar-window toolbar button:hover,
.thunar .standard-toolbar button:hover,
.thunar-window .standard-toolbar button:hover,
.thunar .location-toolbar button:hover,
.thunar-window .location-toolbar button:hover {
  background-color: ${surface_bright} !important;
}

/* ══════════════════════════════════════════════════════════════
 * 5. MENU BAR
 * ══════════════════════════════════════════════════════════════ */
menubar {
  background-color: ${container_high};
  background-image: none;
  color: ${on_surface};
}
menubar > menuitem:hover,
menubar > menuitem:selected {
  background-color: alpha(${primary}, 0.14);
  color: ${on_surface};
}

/* ══════════════════════════════════════════════════════════════
 * 6. MENUS & POPOVERS
 * ══════════════════════════════════════════════════════════════ */
menu,
.menu,
.context-menu {
  background-color: ${container_highest};
  color: ${on_surface};
  border: 1px solid ${outline_variant};
}
popover,
popover.background,
window.popup,
window.popup.csd,
.csd.popup {
  background-color: ${container_highest};
  background-image: none;
  color: ${on_surface};
  border: 1px solid ${outline_variant};
  border-radius: 10px;
}
menuitem,
.menuitem {
  color: ${on_surface};
}
menuitem:hover {
  background-color: alpha(${primary}, 0.14);
  color: ${on_surface};
}
menuitem:selected,
menuitem:active {
  background-color: alpha(${primary}, 0.22);
  color: ${on_surface};
}
menuitem:disabled {
  color: ${on_surface_variant};
}
menu separator,
.menu separator {
  background-color: ${outline_variant};
  min-height: 1px;
}

/* ══════════════════════════════════════════════════════════════
 * 7. CONTENT VIEWS — the core fix for Nemo & Thunar content area
 *
 * scrolledwindow > * catches NemoIconContainer (EelCanvas/GtkLayout
 * direct child of GtkScrolledWindow implementing GtkScrollable).
 * nemo-canvas-item is the CSS name set by gtk_widget_class_set_css_name.
 * @define-color base_color above also affects GtkLayout.realize().
 * ══════════════════════════════════════════════════════════════ */
scrolledwindow > *,
scrolledwindow > viewport,
scrolledwindow > viewport > *,
scrolledwindow > treeview,
scrolledwindow > iconview,
viewport,
viewport > *,
nemo-canvas-item {
  background-color: ${surface};
  background-image: none;
  color: ${on_surface};
}

treeview,
treeview.view,
iconview,
iconview > cell {
  background-color: ${surface};
  color: ${on_surface};
  background-image: none;
}
treeview.view:hover {
  background-color: ${container};
}
treeview.view:selected,
treeview.view:selected:focus,
iconview:selected,
iconview:selected:focus,
iconview > cell:selected {
  background-color: ${selected_bg};
  color: ${selected_fg};
}
treeview.view:selected:backdrop {
  background-color: ${unfocused_selected_bg};
  color: ${unfocused_selected_fg};
}

/* Explicit Nemo/Thunar content views */
.nemo-window scrolledwindow,
.nemo-window scrolledwindow > viewport,
.nemo-window .view,
.nemo-window treeview,
.nemo-window treeview.view,
.nemo-window iconview,
.nemo-window iconview > cell,
.nemo-window layout,
.nemo-window viewport,
.thunar scrolledwindow,
.thunar scrolledwindow > viewport,
.thunar .view,
.thunar treeview,
.thunar treeview.view,
.thunar iconview,
.thunar iconview > cell,
.thunar layout,
.thunar viewport,
.thunar-window scrolledwindow,
.thunar-window scrolledwindow > viewport,
.thunar-window .view,
.thunar-window treeview,
.thunar-window treeview.view,
.thunar-window iconview,
.thunar-window iconview > cell,
.thunar-window layout,
.thunar-window viewport,
standard-view,
.standard-view {
  background-color: ${surface} !important;
  background-image: none !important;
  color: ${on_surface} !important;
  box-shadow: none !important;
}
.nemo-window nemo-canvas-item,
.thunar standard-view,
.thunar-window standard-view,
.thunar .standard-view,
.thunar-window .standard-view {
  background-color: ${surface} !important;
  background-image: none !important;
  color: ${on_surface} !important;
}

/* ══════════════════════════════════════════════════════════════
 * 8. SIDEBAR
 * ══════════════════════════════════════════════════════════════ */
.sidebar,
.navigation-sidebar,
placessidebar,
placessidebar list,
placessidebar > viewport,
nemo-places-sidebar,
nemo-places-sidebar list,
places-treeview {
  background-color: ${container_low};
  color: ${on_surface};
  background-image: none;
}
.sidebar row,
.navigation-sidebar row,
placessidebar row {
  background-color: transparent;
  color: ${on_surface};
}
.sidebar row:hover,
.navigation-sidebar row:hover,
placessidebar row:hover {
  background-color: alpha(${selected_bg}, 0.18);
}
.sidebar row:selected,
.navigation-sidebar row:selected,
placessidebar row:selected {
  background-color: ${selected_bg};
  color: ${selected_fg};
}

/* Explicit Nemo/Thunar sidebars */
.nemo-window .sidebar,
.nemo-window placessidebar,
.nemo-window nemo-places-sidebar,
.thunar .sidebar,
.thunar .shortcuts-pane,
.thunar-window .sidebar,
.thunar-window .shortcuts-pane {
  background-color: ${container_low} !important;
  background-image: none !important;
  color: ${on_surface} !important;
}

/* ══════════════════════════════════════════════════════════════
 * 9. STATUS BAR
 * ══════════════════════════════════════════════════════════════ */
statusbar,
.statusbar {
  background-color: ${container_low};
  color: ${on_surface_variant};
  border-top: 1px solid ${outline_variant};
}

/* ══════════════════════════════════════════════════════════════
 * 10. PATH BAR
 * ══════════════════════════════════════════════════════════════ */
path-bar,
path-bar > button,
path-bar > button.text-button,
path-bar > button.image-button {
  background-color: ${container};
  background-image: none;
  color: ${on_surface};
  box-shadow: none;
}
path-bar > button:hover {
  background-color: ${container_high};
}
path-bar > button:checked,
path-bar > button:active {
  background-color: ${accent_bg};
  background-image: none;
  color: ${accent_fg};
}

.nemo-window path-bar,
.nemo-window path-bar > button,
.thunar path-bar,
.thunar path-bar > button,
.thunar-window path-bar,
.thunar-window path-bar > button {
  background-color: ${container_high} !important;
  background-image: none !important;
  color: ${on_surface} !important;
  border-color: ${outline_variant} !important;
}

/* ══════════════════════════════════════════════════════════════
 * 11. ENTRIES (location bar, search)
 * ══════════════════════════════════════════════════════════════ */
entry,
spinbutton {
  background-color: ${container};
  color: ${on_surface};
  border: 1px solid ${outline_variant};
  box-shadow: none;
  background-image: none;
}
entry:focus,
entry:focus-within,
spinbutton:focus {
  border-color: ${primary};
  background-color: ${container};
  background-image: none;
}
entry.search,
searchentry,
searchbar entry,
searchbar entry.search,
searchbar searchentry,
entry.search:focus,
entry.search:focus-within,
searchentry:focus,
searchentry:focus-within,
searchbar entry:focus,
searchbar entry:focus-within,
searchbar entry.search:focus,
searchbar entry.search:focus-within,
searchbar searchentry:focus,
searchbar searchentry:focus-within {
  background-color: ${container_high};
  background-image: none;
}
entry:disabled {
  background-color: ${container_low};
  color: ${on_surface_variant};
}

.nemo-window entry,
.thunar entry,
.thunar-window entry,
.nemo-window .linked > entry,
.thunar .linked > entry,
.thunar-window .linked > entry {
  background-color: ${container_high} !important;
  background-image: none !important;
  color: ${on_surface} !important;
  border-color: ${outline_variant} !important;
  box-shadow: none !important;
}

/* ══════════════════════════════════════════════════════════════
 * 12. BUTTONS
 * ══════════════════════════════════════════════════════════════ */
button {
  background-color: ${container_high};
  background-image: none;
  color: ${on_surface};
  border: 1px solid ${outline_variant};
  box-shadow: none;
}
button:hover {
  background-color: ${surface_bright};
}
button:active,
button:checked {
  background-color: ${accent_bg};
  color: ${accent_fg};
  border-color: ${accent_bg};
}
button:disabled {
  background-color: ${container_low};
  color: ${on_surface_variant};
}
button.suggested-action {
  background-color: ${accent_bg};
  color: ${accent_fg};
  border-color: ${accent_bg};
}
button.destructive-action {
  background-color: ${destructive};
  color: ${on_destructive};
}
button.flat,
button.flat:hover,
button.flat:active {
  border: none;
  box-shadow: none;
}
button.flat {
  background-color: transparent;
  color: ${on_surface};
}
button.flat:hover {
  background-color: alpha(white, 0.08);
}
button.flat:active,
button.flat:checked {
  background-color: ${accent_bg};
  color: ${accent_fg};
}

/* ══════════════════════════════════════════════════════════════
 * 13. NOTEBOOK TABS
 * ══════════════════════════════════════════════════════════════ */
notebook > header {
  background-color: ${container_high};
  border-bottom: 1px solid ${outline_variant};
}
notebook > header tab {
  background-color: transparent;
  color: ${on_surface_variant};
}
notebook > header tab:checked {
  background-color: ${container};
  color: ${on_surface};
  border-bottom: 2px solid ${primary};
}

/* ══════════════════════════════════════════════════════════════
 * 14. SCROLLBAR
 * ══════════════════════════════════════════════════════════════ */
scrollbar {
  background-color: transparent;
}
scrollbar slider {
  background-color: alpha(${on_surface}, 0.3);
  border-radius: 10px;
  min-width: 6px;
  min-height: 6px;
}
scrollbar slider:hover {
  background-color: alpha(${on_surface}, 0.5);
}

/* ══════════════════════════════════════════════════════════════
 * 14b. SCROLL EDGE (overshoot / undershoot)
 * GTK3: overshoot/undershoot are node TYPES, not classes.
 * Use "overshoot.top" not ".overshoot.top" (no leading dot).
 * adw-gtk3-dark uses @window_fg_color radial gradient (white flash).
 * Replace with warm primary tint so it matches our palette.
 * ══════════════════════════════════════════════════════════════ */
overshoot.top {
  background-color: transparent;
  background-image: -gtk-gradient(radial, center top, 0, center top, 0.5,
    to(alpha(${primary}, 0.18)), to(alpha(${primary}, 0)));
  background-size: 100% 100%;
  background-repeat: no-repeat;
  box-shadow: none;
}
overshoot.bottom {
  background-color: transparent;
  background-image: -gtk-gradient(radial, center bottom, 0, center bottom, 0.5,
    to(alpha(${primary}, 0.18)), to(alpha(${primary}, 0)));
  background-size: 100% 100%;
  background-repeat: no-repeat;
  box-shadow: none;
}
overshoot.left {
  background-color: transparent;
  background-image: -gtk-gradient(radial, left center, 0, left center, 0.5,
    to(alpha(${primary}, 0.18)), to(alpha(${primary}, 0)));
  background-size: 100% 100%;
  background-repeat: no-repeat;
  box-shadow: none;
}
overshoot.right {
  background-color: transparent;
  background-image: -gtk-gradient(radial, right center, 0, right center, 0.5,
    to(alpha(${primary}, 0.18)), to(alpha(${primary}, 0)));
  background-size: 100% 100%;
  background-repeat: no-repeat;
  box-shadow: none;
}
undershoot.top {
  background-color: transparent;
  background-image: linear-gradient(to bottom, alpha(${outline_variant}, 0.2), transparent);
  box-shadow: none;
}
undershoot.bottom {
  background-color: transparent;
  background-image: linear-gradient(to top, alpha(${outline_variant}, 0.2), transparent);
  box-shadow: none;
}
undershoot.left {
  background-color: transparent;
  background-image: linear-gradient(to right, alpha(${outline_variant}, 0.2), transparent);
  box-shadow: none;
}
undershoot.right {
  background-color: transparent;
  background-image: linear-gradient(to left, alpha(${outline_variant}, 0.2), transparent);
  box-shadow: none;
}

/* ══════════════════════════════════════════════════════════════
 * 15. SELECTION
 * ══════════════════════════════════════════════════════════════ */
selection {
  background-color: ${selected_bg};
  color: ${selected_fg};
}

/* ══════════════════════════════════════════════════════════════
 * 16. FRAME & SEPARATOR
 * ══════════════════════════════════════════════════════════════ */
/* NOTE: min-width/height intentionally 0.
 * Chrome/Brave in GTK3 mode sample GtkSeparator min-height via
 * GetContentsSeparatorHeight() to determine the toolbar↔content separator
 * height.  The adw-gtk3 theme sets min-height: 1px which causes a visible
 * gap.  Menu and paned separators have more-specific rules that restore
 * their own sizing. */
separator,
.separator {
  background-color: transparent;
  min-width: 0;
  min-height: 0;
}
frame > border {
  border-color: ${outline_variant};
}

/* ══════════════════════════════════════════════════════════════
 * 17. INFOBAR
 * ══════════════════════════════════════════════════════════════ */
infobar.info    > revealer > box { background-color: ${container_high}; color: ${on_surface}; }
infobar.warning > revealer > box { background-color: ${warning_color};  color: ${bg}; }
infobar.error   > revealer > box { background-color: ${error};          color: ${on_error}; }

/* ══════════════════════════════════════════════════════════════
 * 18. TOOLTIP
 * ══════════════════════════════════════════════════════════════ */
tooltip {
  background-color: ${surface_bright};
  color: ${on_surface};
  border: 1px solid ${outline_variant};
}

/* ══════════════════════════════════════════════════════════════
 * 19. LABEL
 * ══════════════════════════════════════════════════════════════ */
label {
  color: ${on_surface};
}
label:disabled {
  color: ${on_surface_variant};
}

GTK3CSS
)

# ── Write quickshell sub-files ─────────────────────────────────────────────────
{ printf '%s\n' "$gtk3_colors_css" | sed 's/ !important//g'
  # Chromium/Brave separator fixes — must live in user CSS (priority 800) so they
  # outrank the theme (priority 200) regardless of specificity.
  #
  # 1. button#button: Chrome/Brave create a GtkButton named "button" and sample its
  #    border-color to determine kColorToolbarContentAreaSeparator.  Our generated
  #    `button {}` rule sets a visible border; this higher-specificity rule resets it
  #    to transparent so no coloured line is drawn.
  #
  # 2. headerbar border-bottom: Recent builds read headerbar's border-bottom for the
  #    separator height (older builds used `toolbar`, already intentionally omitted).
  printf '\n/* ── Chromium / Brave separator fixes (GTK3 user CSS) ─────────────────────────
 * 1. button#button border-color: Chrome/Brave sample this to colour the
 *    toolbar-content separator.  Generated button{} sets a visible colour;
 *    this higher-specificity rule resets it to transparent.
 * 2. .frame border-color: Chrome/Brave call GetBorderColor("box.frame") for
 *    kColorNativeBoxFrameBorder → kColorToolbarSeparator →
 *    kColorToolbarContentAreaSeparator.  Zeroing this makes the
 *    toolbar↔content separator transparent.  Targets only widgets that have
 *    the CSS class "frame" added explicitly (like Chrome'"'"'s hidden GtkBox),
 *    not GtkFrame whose CSS node is "frame" (matched by frame > border).
 * 3. headerbar border-bottom: zeroed so no height is added to the separator.
 */\nbutton#button {\n  border-color: transparent;\n  box-shadow: none;\n}\nbox.frame {\n  background-color: @surface_container_high;\n  border-color: @surface_container_high;\n}\nframe > border {\n  background-color: @surface_container_high;\n  border-color: @surface_container_high;\n}\nwindow.background.google-chrome headerbar,\nwindow.background.google-chrome headerbar:backdrop,\nwindow.background.google-chrome .titlebar,\nwindow.background.brave-browser headerbar,\nwindow.background.brave-browser headerbar:backdrop,\nwindow.background.brave-browser .titlebar,\nwindow.background.chromium headerbar,\nwindow.background.chromium headerbar:backdrop,\nwindow.background.chromium .titlebar {\n  border-bottom: none;\n}\n'
} > "$gtk3_dir/quickshell/colors.css"
printf '%s\n' "$colors_css"      > "$gtk4_dir/quickshell/colors.css"
printf '%s\n' "$geometry_css" > "$gtk3_dir/quickshell/geometry.css"
printf '%s\n' "$gtk4_geometry_css" > "$gtk4_dir/quickshell/geometry.css"

# ── GTK3 entry point ──────────────────────────────────────────────────────────
entry_css='/* Generated by Quickshell GTK bridge. */\n@import url("quickshell/colors.css");\n@import url("quickshell/geometry.css");'
[ -L "$gtk3_dir/gtk.css" ] && rm -f "$gtk3_dir/gtk.css"
printf '%b\n' "$entry_css" > "$gtk3_dir/gtk.css"

# ── GTK4 user CSS — colour tokens + direct overrides ONLY ─────────────────────
#
# Architecture: the WhiteSur theme GResource is already loaded by GTK as *theme*
# (author) CSS.  User CSS (~/.config/gtk-4.0/gtk.css) has higher cascade priority
# than theme CSS for both @define-color tokens AND direct CSS rules.
#
# We must NOT put the full WhiteSur structural CSS into user CSS — that creates a
# duplicate/competing copy in the same cascade layer where our token declarations
# and structural rules fight each other on specificity.
#
# Correct model:
#   theme CSS  → WhiteSur GResource (structural widgets using @named_colors)
#   user CSS   → our @define-color declarations + direct !important overrides
#
# The @define-color in user CSS overrides libadwaita's embedded @define-color
# (user CSS > app/author CSS in GTK's cascade).  Our direct rules with !important
# override the WhiteSur theme rules (user !important > author !important > normal).

# Write the MaterialYou GTK theme into ~/.themes/MaterialYou/.
# WhiteSur provides complete GTK resources and legacy theme components; the
# generated Material You CSS overrides its named colors and libadwaita tokens.
# This creates a nwg-look-visible theme entry that updates on every colour change.
_write_materialyou_theme() {
  mkdir -p "$materialyou_dir/gtk-3.0" "$materialyou_dir/gtk-4.0"

  copy_whitesur_component() {
    local component="$1"
    local source="$whitesur_theme_dir/$component"
    local target="$materialyou_dir/$component"
    [ -d "$source" ] || return 0
    mkdir -p "$target"
    cp -a "$source/." "$target/"
  }

  if [ -d "$whitesur_theme_dir" ]; then
    for component in cinnamon gnome-shell gtk-2.0 gtk-3.0 gtk-4.0 metacity-1 plank unity xfwm4; do
      copy_whitesur_component "$component"
    done
  fi

  if [ -f "$materialyou_dir/gtk-4.0/gtk.gresource" ]; then
    python3 "$SCRIPT_DIR/patch_gtk4_gresource.py" \
      "$whitesur_theme_dir/gtk-4.0/gtk.gresource" \
      "$materialyou_dir/gtk-4.0/gtk.gresource" \
      "$STATE_DIR/user/generated/gresource-cache" || true
  fi
  if [ -f "$HOME/.themes/WhiteSur-Dark-matcolor/gtk-4.0/gtk.gresource" ]; then
    python3 "$SCRIPT_DIR/patch_gtk4_gresource.py" \
      "$HOME/.themes/WhiteSur-Dark-matcolor/gtk-4.0/gtk.gresource" \
      "$HOME/.themes/WhiteSur-Dark-matcolor/gtk-4.0/gtk.gresource" \
      "$STATE_DIR/user/generated/gresource-cache" || true
  fi

  cat > "$materialyou_dir/index.theme" << 'ITHEME'
[Desktop Entry]
Type=X-GNOME-Metatheme
Name=MaterialYou
Comment=Dynamic Material You colors on WhiteSur theme resources
Encoding=UTF-8

[X-GNOME-Metatheme]
GtkTheme=MaterialYou
MetacityTheme=MaterialYou
IconTheme=Papirus-Dark
CursorTheme=Adwaita
ButtonLayout=close,minimize,maximize:menu
ITHEME

  # GTK3: WhiteSur widget structure and resources, Material You palette on top.
  # @define-color declarations after the @import override WhiteSur token values.
  {
    printf '@import url("resource:///org/gnome/theme/gtk.css");\n\n'
    printf '/* Material You colour tokens — override WhiteSur defaults */\n\n'
    printf '%s\n' "$gtk3_colors_css" | sed 's/ !important//g'
    # Extra window-manager tokens not covered by the shared gtk3_colors_css block
    printf '@define-color wm_title              %s;\n' "$on_surface"
    printf '@define-color wm_unfocused_title     %s;\n' "$on_surface_variant"
    printf '@define-color wm_unfocused_bg        %s;\n' "$container"
    printf '@define-color xfwm4_title            %s;\n' "$on_surface"
    printf '@define-color xfwm4_unfocused_title  %s;\n' "$on_surface_variant"
  } > "$materialyou_dir/gtk-3.0/gtk.css"
  {
    printf '@import url("resource:///org/gnome/theme/gtk-dark.css");\n\n'
    printf '/* Material You colour tokens — override WhiteSur dark defaults */\n\n'
    printf '%s\n' "$gtk3_colors_css" | sed 's/ !important//g'
    printf '@define-color wm_title              %s;\n' "$on_surface"
    printf '@define-color wm_unfocused_title     %s;\n' "$on_surface_variant"
    printf '@define-color wm_unfocused_bg        %s;\n' "$container"
    printf '@define-color xfwm4_title            %s;\n' "$on_surface"
    printf '@define-color xfwm4_unfocused_title  %s;\n' "$on_surface_variant"
  } > "$materialyou_dir/gtk-3.0/gtk-dark.css"

  # GTK4: WhiteSur structure for non-libadwaita apps; our colors_css covers both
  # @define-color token overrides and explicit libadwaita CSS custom properties.
  # The file also doubles as the symlink target when GNOME's settings daemon
  # recreates ~/.config/gtk-4.0/gtk.css — so it must be self-contained.
  {
    printf '@import url("resource:///org/gnome/theme/gtk.css");\n\n'
    printf '/* Material You overrides — generated by applygtk.sh */\n\n'
    printf '%s\n' "$colors_css"   | sed 's/ !important//g'
    printf '\n%s\n' "$gtk4_geometry_css" | sed 's/ !important//g'
  } > "$materialyou_dir/gtk-4.0/gtk.css"
  {
    printf '@import url("resource:///org/gnome/theme/gtk-dark.css");\n\n'
    printf '/* Material You dark overrides — generated by applygtk.sh */\n\n'
    printf '%s\n' "$colors_css"   | sed 's/ !important//g'
    printf '\n%s\n' "$gtk4_geometry_css" | sed 's/ !important//g'
  } > "$materialyou_dir/gtk-4.0/gtk-dark.css"
}

write_gtk4_useronly() {
  local target="$1"
  local tmp_target
  [ -L "$target" ] && rm -f "$target"
  tmp_target=$(mktemp)
  printf '/* Generated by Quickshell — colour tokens + overrides only.\n'        >> "$tmp_target"
  printf ' * MaterialYou structural CSS is loaded separately as GTK theme CSS.\n' >> "$tmp_target"
  printf ' * Do not edit — regenerated by applygtk.sh on every colour change. */\n\n' >> "$tmp_target"
  # GTK4 4.14+ rejects !important in user CSS (provider priority 800 already
  # beats application CSS priority 600, so !important is not needed and causes
  # parse errors that silently drop the entire declaration).
  printf '%s\n' "$colors_css"   | sed 's/ !important//g' >> "$tmp_target"
  printf '\n%s\n' "$gtk4_geometry_css" | sed 's/ !important//g' >> "$tmp_target"
  # Chromium/Brave separator fixes — must live in user CSS (priority 800) to outrank
  # theme CSS (priority 200) regardless of specificity.
  #
  # 1. button#button border-color: Chrome/Brave sample this GTK widget to determine
  #    the colour of the toolbar↔content separator line.  Our generated `button {}`
  #    rule above sets a visible border; the higher-specificity `button#button` rule
  #    below resets it to transparent so no coloured line is drawn.
  #
  # 2. headerbar border-bottom: Recent Chromium builds read headerbar's border-bottom
  #    to set the separator *height* (previously they used `toolbar`, which is already
  #    intentionally omitted).  Zero it out for .background.chromium windows only so
  #    regular GTK4 app headerbars keep their bottom border.
  printf '\n/* ── Chromium / Brave separator fixes ───────────────────────────────────────
 * Must live in user CSS (priority 800) to outrank the theme layer (priority 200).
 * GTK CSS classes match the WM class: google-chrome, brave-browser, chromium.
 *
 * 1. button#button border-color: Chrome/Brave create a GtkButton named "button"
 *    and sample its border-color to colour the toolbar↔content separator line.
 *    Our generated `button {}` rule sets a visible colour; the higher-specificity
 *    `button#button` rule resets it to transparent.
 *
 * 2. headerbar border-bottom: Recent Chromium builds read the headerbar border-bottom
 *    to set the separator height (previously they used `toolbar`, which is already
 *    intentionally omitted).  Target only browser windows by their GTK CSS class.
 */
button#button {
  border-color: transparent;
  box-shadow: none;
}

/* Chromium and Brave also create standalone named sample widgets when reading
 * GTK colors. These can sit outside the browser window node, so browser scoped
 * selectors do not affect what Chromium samples. Override the named widgets
 * directly so sampled separator colors stay transparent. */
toolbar#toolbar {
  border: none;
  border-bottom: 0 solid transparent;
  border-color: transparent;
  background-image: none;
  box-shadow: none;
}

headerbar#headerbar,
headerbar.titlebar#headerbar,
.titlebar#headerbar {
  border: none;
  border-bottom: 0 solid transparent;
  border-color: transparent;
  background-image: none;
  box-shadow: none;
  --headerbar-border-color: transparent;
  --headerbar-shade-color: transparent;
}

separator#separator {
  background: transparent;
  background-color: transparent;
  color: transparent;
  border: none;
  border-color: transparent;
  box-shadow: none;
  min-width: 0;
  min-height: 0;
}

/* Chrome/Brave call GetBorderColor("box.frame") for kColorNativeBoxFrameBorder
 * → kColorToolbarSeparator → kColorToolbarContentAreaSeparator (Linux path).
 * Chrome/Brave also call GetBorderColor("frame border") for kColorTabContentSeparator.
 *
 * On GTK 4.20+, gtk_render_frame() returns all-transparent for libadwaita themes,
 * so Chrome falls back to GetBgColorFromStyleContext() — the widget BACKGROUND colour.
 * We must set background-color (not just border-color) to the toolbar colour.
 *
 * Using "box.frame" (type + class compound) targets the Chrome GtkBox sampling widget
 * specifically and does NOT match regular GtkFrame widgets. CSS node type for GtkFrame is "frame". */
box.frame {
  background-color: @surface_container_high;
  border-color: @surface_container_high;
}
frame > border {
  background-color: @surface_container_high;
  border-color: @surface_container_high;
}

.background.google-chrome frame,
.background.google-chrome frame > border,
.background.brave-browser frame,
.background.brave-browser frame > border,
.background.chromium frame,
.background.chromium frame > border {
  border-color: transparent;
  box-shadow: none;
}

.background.google-chrome headerbar,
.background.google-chrome headerbar:backdrop,
.background.google-chrome .titlebar,
.background.brave-browser headerbar,
.background.brave-browser headerbar:backdrop,
.background.brave-browser .titlebar,
.background.chromium headerbar,
.background.chromium headerbar:backdrop,
.background.chromium .titlebar {
  border-bottom: none;
}
' >> "$tmp_target"
  mv "$tmp_target" "$target"
}

write_gtk4_useronly "$gtk4_dir/gtk.css"
write_gtk4_useronly "$gtk4_dir/gtk-dark.css"
_write_materialyou_theme

# ── Qt5ct / Qt6ct color palette ───────────────────────────────────────────────
apply_qtct() {
  local qt5ct_dir="$XDG_CONFIG_HOME/qt5ct"
  local qt6ct_dir="$XDG_CONFIG_HOME/qt6ct"
  # Qt6-only setups are common (and qt6ct is what the current session uses).
  # Do not skip palette generation just because qt5ct is not installed.
  [ -d "$qt5ct_dir" ] || [ -d "$qt6ct_dir" ] || return 0

  mkdir -p "$qt5ct_dir/colors" "$qt6ct_dir/colors"

  # Qt ARGB helpers
  argb()   { printf '#ff%s' "${1#\#}"; }   # fully opaque
  argb55() { printf '#8c%s' "${1#\#}"; }   # 55% opacity
  argb45() { printf '#73%s' "${1#\#}"; }   # 45% opacity (disabled)
  argb30() { printf '#4d%s' "${1#\#}"; }   # 30% opacity (placeholder)

  local surface_lowest
  surface_lowest=$(get_color "surface_container_lowest" "#0e0e0e")

  # QPalette 21 roles (in order):
  # WindowText, Button, Light, Midlight, Dark, Mid, Text, BrightText,
  # ButtonText, Base, Window, Shadow, Highlight, HighlightedText,
  # Link, LinkVisited, AlternateBase, NoRole, ToolTipBase, ToolTipText,
  # PlaceholderText

  local a_wt=$(argb   "$on_bg")               # WindowText
  local a_btn=$(argb  "$container_high")      # Button bg
  local a_lgt=$(argb  "$surface_bright")      # Light (lighter than button)
  local a_mlt=$(argb  "$container_highest")   # Midlight
  local dark_role="$surface_lowest"
  [ "$darkmode" = "true" ] || dark_role="$outline_variant"
  local a_drk=$(argb  "$dark_role")           # Dark (darker than button; never white in light mode)
  local a_mid=$(argb  "$container_low")       # Mid
  local a_txt=$(argb  "$on_surface")          # Text (in views)
  local a_brt=$(argb  "#ffffff")              # BrightText (high-contrast white)
  local a_btt=$(argb  "$on_surface")          # ButtonText (full-contrast foreground)
  local a_bas=$(argb  "$surface")             # Base (view bg)
  local a_win=$(argb  "$container")           # Window bg
  local a_shd=$(argb  "#000000")              # Shadow (always black, never white)
  local a_hl=$(argb   "$selected_bg")         # Highlight (tonal in dark mode)
  local a_hlt=$(argb  "$selected_fg")         # HighlightedText
  local a_lnk=$(argb  "$primary")             # Link
  local a_lnv=$(argb  "$secondary")           # LinkVisited
  local a_alt=$(argb  "$container_low")       # AlternateBase (alternate row)
  local a_nor=$(argb  "$container_lowest")    # NoRole
  local a_ttb=$(argb  "$surface_bright")      # ToolTipBase
  local a_ttt=$(argb  "$on_surface")          # ToolTipText
  local a_ph=$(argb55 "$on_surface_variant")  # PlaceholderText

  local active="${a_wt}, ${a_btn}, ${a_lgt}, ${a_mlt}, ${a_drk}, ${a_mid}, ${a_txt}, ${a_brt}, ${a_btt}, ${a_bas}, ${a_win}, ${a_shd}, ${a_hl}, ${a_hlt}, ${a_lnk}, ${a_lnv}, ${a_alt}, ${a_nor}, ${a_ttb}, ${a_ttt}, ${a_ph}"

  # Disabled: text/fg roles at 45% opacity, backgrounds unchanged
  local d_wt=$(argb45  "$on_bg")
  local d_txt=$(argb45 "$on_surface")
  local d_btt=$(argb45 "$on_surface_variant")
  local d_ttt=$(argb45 "$on_surface")
  local d_ph=$(argb30  "$on_surface_variant")

  local disabled="${d_wt}, ${a_btn}, ${a_lgt}, ${a_mlt}, ${a_drk}, ${a_mid}, ${d_txt}, ${a_brt}, ${d_btt}, ${a_bas}, ${a_win}, ${a_shd}, ${a_hl}, ${a_hlt}, ${a_lnk}, ${a_lnv}, ${a_alt}, ${a_nor}, ${a_ttb}, ${d_ttt}, ${d_ph}"

  # Inactive: same as active but with slightly dimmed highlights
  local i_hl=$(argb "$secondary_container")
  local i_hlt=$(argb "$on_secondary_container")
  local inactive="${a_wt}, ${a_btn}, ${a_lgt}, ${a_mlt}, ${a_drk}, ${a_mid}, ${a_txt}, ${a_brt}, ${a_btt}, ${a_bas}, ${a_win}, ${a_shd}, ${i_hl}, ${i_hlt}, ${a_lnk}, ${a_lnv}, ${a_alt}, ${a_nor}, ${a_ttb}, ${a_ttt}, ${a_ph}"

  local scheme
  scheme=$(printf '[ColorScheme]\nactive_colors=%s\ndisabled_colors=%s\ninactive_colors=%s\n' \
    "$active" "$disabled" "$inactive")

  printf '%s\n' "$scheme" > "$qt5ct_dir/colors/material-you.conf"
  [ -d "$qt6ct_dir" ] && printf '%s\n' "$scheme" > "$qt6ct_dir/colors/material-you.conf"

  for conf in "$qt5ct_dir/qt5ct.conf" "$qt6ct_dir/qt6ct.conf"; do
    [ -f "$conf" ] || continue
    if grep -q '^color_scheme_path=' "$conf"; then
      sed -i "s|^color_scheme_path=.*|color_scheme_path=$(dirname "$conf")/colors/material-you.conf|" "$conf"
    fi
    if grep -q '^custom_palette=' "$conf"; then
      sed -i 's/^custom_palette=.*/custom_palette=true/' "$conf"
    fi
    if grep -q '^style=' "$conf"; then
      sed -i 's/^style=.*/style=kvantum/' "$conf"
    fi
  done
}

# Qt/Kvantum palettes are written authoritatively by apply_qt_kde.py (called by
# applycolor.sh) to avoid concurrent file-write races.

# ── Kvantum theme colors ──────────────────────────────────────────────────────
apply_kvantum() {
  local kvconfig="$XDG_CONFIG_HOME/Kvantum/MaterialAdw/MaterialAdw.kvconfig"
  local kvsvg="$XDG_CONFIG_HOME/Kvantum/MaterialAdw/MaterialAdw.svg"
  [ -f "$kvconfig" ] || return 0

  # Patch SVG color-scheme classes
  if [ -f "$kvsvg" ]; then
    # Replace ColorScheme class color values (used by Kvantum engine)
    # Try to match the existing hex values and replace them
    sed -i \
      -e "s|\.ColorScheme-Highlight[[:space:]]*{[^}]*}|.ColorScheme-Highlight { color:${selected_bg}; stop-color:${selected_bg}; }|" \
      -e "s|\.ColorScheme-Background[[:space:]]*{[^}]*}|.ColorScheme-Background { color:${container}; stop-color:${container}; }|" \
      -e "s|\.ColorScheme-ButtonBackground[[:space:]]*{[^}]*}|.ColorScheme-ButtonBackground { color:${container_high}; stop-color:${container_high}; }|" \
      -e "s|\.ColorScheme-Text[[:space:]]*{[^}]*}|.ColorScheme-Text { color:${on_surface}; stop-color:${on_surface}; }|" \
      -e "s|\.ColorScheme-NormalText[[:space:]]*{[^}]*}|.ColorScheme-NormalText { color:${on_surface}; stop-color:${on_surface}; }|" \
      -e "s|\.ColorScheme-HighlightedText[[:space:]]*{[^}]*}|.ColorScheme-HighlightedText { color:${selected_fg}; stop-color:${selected_fg}; }|" \
      -e "s|\.ColorScheme-PositiveText[[:space:]]*{[^}]*}|.ColorScheme-PositiveText { color:${success_color}; stop-color:${success_color}; }|" \
      -e "s|\.ColorScheme-NeutralText[[:space:]]*{[^}]*}|.ColorScheme-NeutralText { color:${warning_color}; stop-color:${warning_color}; }|" \
      -e "s|\.ColorScheme-NegativeText[[:space:]]*{[^}]*}|.ColorScheme-NegativeText { color:${error}; stop-color:${error}; }|" \
      "$kvsvg"

    # Also do a broad hex replacement of known hardcoded originals
    sed -i \
      -e "s|#0F1416|${container}|gI" \
      -e "s|#ffb878|${primary}|gI" \
      -e "s|#f6bc70|${primary}|gI" \
      -e "s|#e9873a|${primary}|gI" \
      -e "s|#84D2E7|${primary}|gI" \
      -e "s|#B2CBD2|${on_surface_variant}|gI" \
      -e "s|#CEE7EF|${secondary_container}|gI" \
      -e "s|#eff0f1|${container}|gI" \
      -e "s|#fcfcfc|${surface_bright}|gI" \
      -e "s|#DEE3E5|${on_surface}|gI" \
      -e "s|#dee3e5|${on_surface}|gI" \
      "$kvsvg"
  fi

  # Patch GeneralColors section
  sed -i \
    -e "s|^window\.color=.*|window.color=${container}|" \
    -e "s|^base\.color=.*|base.color=${surface}|" \
    -e "s|^alt\.base\.color=.*|alt.base.color=${container_low}|" \
    -e "s|^button\.color=.*|button.color=${container_high}|" \
    -e "s|^light\.color=.*|light.color=${surface_bright}|" \
    -e "s|^mid\.light\.color=.*|mid.light.color=${container_highest}|" \
    -e "s|^dark\.color=.*|dark.color=${container_lowest}|" \
    -e "s|^mid\.color=.*|mid.color=${container_low}|" \
    -e "s|^highlight\.color=.*|highlight.color=${selected_bg}|" \
    -e "s|^inactive\.highlight\.color=.*|inactive.highlight.color=${secondary_container}|" \
    -e "s|^text\.color=.*|text.color=${on_surface}|" \
    -e "s|^window\.text\.color=.*|window.text.color=${on_bg}|" \
    -e "s|^button\.text\.color=.*|button.text.color=${on_surface}|" \
    -e "s|^disabled\.text\.color=.*|disabled.text.color=${on_surface_variant}|" \
    -e "s|^tooltip\.text\.color=.*|tooltip.text.color=${on_surface}|" \
    -e "s|^highlight\.text\.color=.*|highlight.text.color=${selected_fg}|" \
    -e "s|^link\.color=.*|link.color=${primary}|" \
    -e "s|^link\.visited\.color=.*|link.visited.color=${secondary}|" \
    -e "s|^progress\.indicator\.text\.color=.*|progress.indicator.text.color=${selected_fg}|" \
    "$kvconfig"

  # Fix per-section text colors (previously hardcoded #DEE3E5)
  sed -i \
    -e "s|^text\.normal\.color=#DEE3E5|text.normal.color=${on_surface}|g" \
    -e "s|^text\.focus\.color=#DEE3E5|text.focus.color=${on_surface}|g" \
    -e "s|^text\.normal\.color=#dee3e5|text.normal.color=${on_surface}|g" \
    -e "s|^text\.focus\.color=#dee3e5|text.focus.color=${on_surface}|g" \
    -e "s|^text\.press\.color=white|text.press.color=${on_primary}|g" \
    -e "s|^text\.toggle\.color=#ffffff|text.toggle.color=${on_primary}|g" \
    -e "s|^text\.toggle\.color=white|text.toggle.color=${on_primary}|g" \
    -e "s|^text\.disabled\.color=#0F1416|text.disabled.color=${on_surface_variant}|g" \
    "$kvconfig"
}

# Kvantum theming is handled authoritatively by apply_qt_kde.py.

# ── Map primary hex colour to the nearest GNOME accent name ──────────────────
# GNOME 47+ only accepts a fixed enum for accent-color.
# This picks the enum value whose hue is closest to the primary colour's hue.
pick_gnome_accent() {
  local hex="${1#'#'}"
  local r=$((16#${hex:0:2}))
  local g=$((16#${hex:2:2}))
  local b=$((16#${hex:4:2}))
  awk -v r="$r" -v g="$g" -v b="$b" 'BEGIN {
    max = r; if (g > max) max = g; if (b > max) max = b
    min = r; if (g < min) min = g; if (b < min) min = b
    delta = max - min
    # Achromatic → slate
    if (delta == 0 || max == 0) { print "slate"; exit }
    # Saturation check — very desaturated → slate
    sat = delta / max
    if (sat < 0.15) { print "slate"; exit }
    # Hue in degrees
    if (max == r) hue = 60 * (((g - b) / delta) % 6)
    else if (max == g) hue = 60 * ((b - r) / delta + 2)
    else               hue = 60 * ((r - g) / delta + 4)
    if (hue < 0) hue += 360
    # Map hue → accent name
    if      (hue <  15 || hue >= 345) print "red"
    else if (hue <  45)               print "orange"
    else if (hue <  75)               print "yellow"
    else if (hue < 150)               print "green"
    else if (hue < 195)               print "teal"
    else if (hue < 255)               print "blue"
    else if (hue < 315)               print "purple"
    else                              print "pink"
  }'
}

# ── Sync theme settings to all GTK/X11 config files ──────────────────────────
# Mirrors what the GTK settings app exports:
#   ~/.config/gtk-3.0/settings.ini, ~/.gtkrc-2.0, ~/.icons/default/index.theme,
#   ~/.config/xsettingsd/xsettingsd.conf, ~/.config/gtk-4.0/*
sync_gtk_settings() {
  local gtk_theme icon_theme cursor_theme font_name color_scheme prefer_dark
  gtk_theme="MaterialYou"
  icon_theme=$(gsettings get org.gnome.desktop.interface icon-theme     2>/dev/null | tr -d "'")
  cursor_theme=$(gsettings get org.gnome.desktop.interface cursor-theme 2>/dev/null | tr -d "'")
  font_name=$(gsettings get org.gnome.desktop.interface font-name       2>/dev/null | tr -d "'")

  # colors.json comes from the user's light/dark selection. Publish that mode
  # through the system preference so GTK, portals and toolkit-neutral apps all
  # observe the same value as the generated palette.
  if [ "$darkmode" = "true" ]; then
    color_scheme="prefer-dark"
    prefer_dark=1
  else
    color_scheme="prefer-light"
    prefer_dark=0
  fi

  # Select a readable icon variant for the generated surface palette while
  # preserving the user's chosen icon family.
  case "$icon_theme" in
    Papirus|Papirus-Dark|Papirus-Light)
      [ "$prefer_dark" = 1 ] && icon_theme="Papirus-Dark" || icon_theme="Papirus"
      ;;
    WhiteSur|WhiteSur-dark|WhiteSur-light)
      [ "$prefer_dark" = 1 ] && icon_theme="WhiteSur-dark" || icon_theme="WhiteSur"
      ;;
    Tela|Tela-dark|Tela-light)
      [ "$prefer_dark" = 1 ] && icon_theme="Tela-dark" || icon_theme="Tela"
      ;;
    breeze|breeze-dark)
      [ "$prefer_dark" = 1 ] && icon_theme="breeze-dark" || icon_theme="breeze"
      ;;
  esac

  [ -z "$icon_theme" ]   && icon_theme="Papirus"
  [ -z "$cursor_theme" ] && cursor_theme="Bibata-Modern-Classic"
  [ -z "$font_name" ]    && font_name="Sans 11"

  set_gtk_setting() {
    local file="$1" key="$2" value="$3"
    mkdir -p "$(dirname "$file")"
    if [ ! -f "$file" ]; then
      printf '[Settings]\n' > "$file"
    fi
    if grep -q "^${key}=" "$file"; then
      sed -i "s|^${key}=.*|${key}=${value}|" "$file"
    else
      printf '%s=%s\n' "$key" "$value" >> "$file"
    fi
  }

  # Set GNOME accent colour from the wallpaper-derived primary
  local gnome_accent
  gnome_accent=$(pick_gnome_accent "$primary")
  gsettings set org.gnome.desktop.interface color-scheme "$color_scheme" 2>/dev/null || true
  gsettings set org.gnome.desktop.interface gtk-theme "$gtk_theme" 2>/dev/null || true
  gsettings set org.gnome.desktop.interface icon-theme "$icon_theme" 2>/dev/null || true
  gsettings set org.gnome.desktop.interface accent-color "$gnome_accent" 2>/dev/null || true

  # ── ~/.config/gtk-3.0/settings.ini ─────────────────────────────────────────
  local s3="$gtk3_dir/settings.ini"
  set_gtk_setting "$s3" "gtk-theme-name" "$gtk_theme"
  set_gtk_setting "$s3" "gtk-icon-theme-name" "$icon_theme"
  set_gtk_setting "$s3" "gtk-cursor-theme-name" "$cursor_theme"
  set_gtk_setting "$s3" "gtk-font-name" "$font_name"
  set_gtk_setting "$s3" "gtk-application-prefer-dark-theme" "$prefer_dark"

  # ── ~/.config/gtk-4.0/settings.ini ─────────────────────────────────────────
  local s4="$gtk4_dir/settings.ini"
  set_gtk_setting "$s4" "gtk-theme-name" "$gtk_theme"
  set_gtk_setting "$s4" "gtk-icon-theme-name" "$icon_theme"
  set_gtk_setting "$s4" "gtk-cursor-theme-name" "$cursor_theme"
  set_gtk_setting "$s4" "gtk-font-name" "$font_name"
  set_gtk_setting "$s4" "gtk-application-prefer-dark-theme" "$prefer_dark"

  # ── ~/.gtkrc-2.0 ───────────────────────────────────────────────────────────
  local gtkrc2="$HOME/.gtkrc-2.0"
  if [ -f "$gtkrc2" ]; then
    sed -i \
      -e "s|^gtk-theme-name=.*|gtk-theme-name=\"${gtk_theme}\"|" \
      -e "s|^gtk-icon-theme-name=.*|gtk-icon-theme-name=\"${icon_theme}\"|" \
      -e "s|^gtk-cursor-theme-name=.*|gtk-cursor-theme-name=\"${cursor_theme}\"|" \
      -e "s|^gtk-font-name=.*|gtk-font-name=\"${font_name}\"|" \
      "$gtkrc2"
  fi

  # ── ~/.icons/default/index.theme ───────────────────────────────────────────
  local icons_theme="$HOME/.icons/default/index.theme"
  if [ -f "$icons_theme" ]; then
    sed -i "s|^Inherits=.*|Inherits=${cursor_theme}|" "$icons_theme"
  fi

  # ── ~/.config/xsettingsd/xsettingsd.conf ───────────────────────────────────
  local xsd="$XDG_CONFIG_HOME/xsettingsd/xsettingsd.conf"
  if [ -f "$xsd" ]; then
    sed -i \
      -e "s|^Net/ThemeName .*|Net/ThemeName \"${gtk_theme}\"|" \
      -e "s|^Net/IconThemeName .*|Net/IconThemeName \"${icon_theme}\"|" \
      -e "s|^Gtk/CursorThemeName .*|Gtk/CursorThemeName \"${cursor_theme}\"|" \
      "$xsd"
    # Reload xsettingsd if running so X11/XWayland apps pick up changes immediately
    pkill -HUP xsettingsd 2>/dev/null || true
  fi

  # ── org.cinnamon.desktop.interface (Nemo reads this, not org.gnome) ─────────
  if gsettings list-schemas 2>/dev/null | grep -q "^org.cinnamon.desktop.interface$"; then
    gsettings set org.cinnamon.desktop.interface gtk-theme    "$gtk_theme"   2>/dev/null || true
    gsettings set org.cinnamon.desktop.interface icon-theme   "$icon_theme"  2>/dev/null || true
    gsettings set org.cinnamon.desktop.interface cursor-theme "$cursor_theme" 2>/dev/null || true
  fi

  # GTK_THEME is a debug override, not the desktop preference. Remove the old
  # generated override and clear it from the user manager so newly launched
  # applications inherit the system mode through settings.ini/GSettings.
  local gtk_env_file="$XDG_CONFIG_HOME/environment.d/90-gtk-theme.conf"
  rm -f -- "$gtk_env_file"
  # GTK_THEME="" causes GTK4/libadwaita to re-parse ~/.themes/MaterialYou/gtk-4.0/gtk.css
  # without loading its GResource, emitting a Failed to import warning. Unset it completely.
  unset GTK_THEME
  systemctl --user unset-environment GTK_THEME 2>/dev/null || true
}

sync_gtk_settings

# ── Notify running GTK apps to reload their CSS ────────────────────────────
# Toggling gtk-theme tricks GTK4/libadwaita apps into reloading user CSS.
# We flip to a non-existent variant and back to the real theme.
reload_gtk_theme() {
  local current_theme
  current_theme=$(gsettings get org.gnome.desktop.interface gtk-theme 2>/dev/null | tr -d "'")
  if [ -n "$current_theme" ]; then
    gsettings set org.gnome.desktop.interface gtk-theme "Adwaita" 2>/dev/null || true
    sleep 0.1
    gsettings set org.gnome.desktop.interface gtk-theme "$current_theme" 2>/dev/null || true
    # Re-apply our CSS in case GNOME recreated symlinks during the theme toggle.
    sleep 0.3
    write_gtk4_useronly "$gtk4_dir/gtk.css"
    write_gtk4_useronly "$gtk4_dir/gtk-dark.css"
  fi
}

reload_gtk_theme

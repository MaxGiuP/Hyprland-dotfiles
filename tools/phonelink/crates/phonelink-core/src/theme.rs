use std::fs;
use std::path::Path;

use serde::{Deserialize, Serialize};

use crate::paths::colors_json_path;

#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(default)]
pub struct MaterialPalette {
    pub background: String,
    pub on_background: String,
    pub surface: String,
    pub surface_dim: String,
    pub surface_container_lowest: String,
    pub surface_container_low: String,
    pub surface_container: String,
    pub surface_container_high: String,
    pub surface_container_highest: String,
    pub on_surface: String,
    pub on_surface_variant: String,
    pub primary: String,
    pub on_primary: String,
    pub primary_container: String,
    pub on_primary_container: String,
    pub secondary: String,
    pub on_secondary: String,
    pub secondary_container: String,
    pub on_secondary_container: String,
    pub tertiary: String,
    pub on_tertiary: String,
    pub tertiary_container: String,
    pub on_tertiary_container: String,
    pub outline: String,
    pub outline_variant: String,
    pub error: String,
    pub on_error: String,
    pub error_container: String,
    pub on_error_container: String,
    pub darkmode: bool,
}

impl Default for MaterialPalette {
    fn default() -> Self {
        Self {
            background: "#131315".into(),
            on_background: "#e5e2e3".into(),
            surface: "#131315".into(),
            surface_dim: "#131315".into(),
            surface_container_lowest: "#0e0e0f".into(),
            surface_container_low: "#1b1b1d".into(),
            surface_container: "#201f21".into(),
            surface_container_high: "#2a2a2b".into(),
            surface_container_highest: "#353436".into(),
            on_surface: "#e5e2e3".into(),
            on_surface_variant: "#c8c6c7".into(),
            primary: "#c3c6d6".into(),
            on_primary: "#2c303d".into(),
            primary_container: "#434654".into(),
            on_primary_container: "#dfe2f2".into(),
            secondary: "#c5c6d0".into(),
            on_secondary: "#2e3038".into(),
            secondary_container: "#45464f".into(),
            on_secondary_container: "#e2e2ec".into(),
            tertiary: "#c1c6dd".into(),
            on_tertiary: "#2a3042".into(),
            tertiary_container: "#414659".into(),
            on_tertiary_container: "#dde1f9".into(),
            outline: "#929092".into(),
            outline_variant: "#474648".into(),
            error: "#ffb4ab".into(),
            on_error: "#690005".into(),
            error_container: "#93000a".into(),
            on_error_container: "#ffdad6".into(),
            darkmode: true,
        }
    }
}

impl MaterialPalette {
    pub fn load() -> Self {
        Self::load_from(&colors_json_path())
    }

    pub fn load_from(path: &Path) -> Self {
        match fs::read_to_string(path) {
            Ok(raw) => serde_json::from_str(&raw).unwrap_or_default(),
            Err(_) => Self::default(),
        }
    }
}

pub fn compile_css(p: &MaterialPalette) -> String {
    format!(
        r#"
window.phonelink-window,
window.phonelink-window.background {{
    background-color: {surface_lowest};
    background-image: none;
    color: {on_surface};
    font-family: "Google Sans Flex", "Readex Pro", sans-serif;
    font-size: 13px;
}}

window.phonelink-window headerbar.phonelink-header {{
    background-color: {surface_lowest};
    background-image: none;
    border: none;
    border-bottom: 1px solid alpha({outline_variant}, 0.42);
    box-shadow: none;
    min-height: 58px;
    padding: 6px 14px;
    color: {on_surface};
}}

window.phonelink-window headerbar.phonelink-header:backdrop {{
    background-color: {surface_lowest};
    color: {on_surface};
}}

window.phonelink-window scrolledwindow,
window.phonelink-window scrolledwindow > viewport,
window.phonelink-window scrolledwindow > viewport > *,
window.phonelink-window scrolledwindow > *,
window.phonelink-window viewport,
window.phonelink-window viewport > *,
window.phonelink-window stack,
window.phonelink-window paned {{
    background-color: transparent;
    background-image: none;
    border: none;
    box-shadow: none;
}}

window.phonelink-window .workspace-sheet {{
    background-color: {bg};
    background-image: none;
    border-top-left-radius: 26px;
    border-left: 1px solid alpha({outline_variant}, 0.45);
    border-top: 1px solid alpha({outline_variant}, 0.45);
}}

window.phonelink-window .left-stage {{
    background-color: {surface_lowest};
    background-image: none;
    border-right: none;
    padding: 16px 18px 18px 18px;
}}

window.phonelink-window .pixel-status-text {{
    font-size: 10px;
    font-weight: 600;
    color: {on_surface_variant};
}}

window.phonelink-window .pixel-screen-pill {{
    background-color: alpha({surface_container}, 0.88);
    border: 1px solid alpha({outline_variant}, 0.45);
    border-radius: 999px;
    padding: 5px 10px;
    color: {on_surface};
    font-size: 11px;
    font-weight: 500;
}}

window.phonelink-window button.compact-btn {{
    padding: 7px 12px;
    font-size: 12px;
}}

window.phonelink-window progressbar.battery-low progress {{
    background-color: {error};
}}

window.phonelink-window .compact-card {{
    background-color: {surface_container};
    border: 1px solid alpha({outline_variant}, 0.52);
    border-radius: 20px;
    padding: 14px;
}}

window.phonelink-window button.m3-app-tile-compact {{
    background-color: {surface_high};
    background-image: none;
    border: 1px solid alpha({outline_variant}, 0.48);
    border-radius: 16px;
    padding: 10px 10px;
    color: {on_surface};
    box-shadow: none;
    transition: background-color 140ms ease, border-color 140ms ease;
}}

window.phonelink-window button.m3-app-tile-compact:hover {{
    background-color: {surface_highest};
    border-color: {primary};
}}

window.phonelink-window .pixel-divider {{
    background-color: alpha({outline_variant}, 0.35);
    min-height: 1px;
}}

window.phonelink-window .hero-title {{
    font-family: "Space Grotesk", "Google Sans Flex", sans-serif;
    font-weight: 700;
    font-size: 20px;
    color: {on_surface};
}}

window.phonelink-window .brand-title {{
    font-family: "Space Grotesk", "Google Sans Flex", sans-serif;
    font-weight: 700;
    font-size: 16px;
    color: {on_surface};
}}

window.phonelink-window .section-title {{
    font-family: "Space Grotesk", "Google Sans Flex", sans-serif;
    font-weight: 600;
    font-size: 15px;
    color: {on_surface};
}}

window.phonelink-window .tile-title {{
    font-weight: 600;
    font-size: 13px;
    color: {on_surface};
}}

window.phonelink-window .muted-text {{
    color: {on_surface_variant};
    font-size: 12px;
}}

window.phonelink-window .mono-badge {{
    font-family: "JetBrains Mono NF", "JetBrains Mono", monospace;
    font-size: 11px;
    background-color: {surface_high};
    color: {on_surface};
    border: 1px solid alpha({outline_variant}, 0.55);
    border-radius: 999px;
    padding: 4px 10px;
}}

/* Navigation capsule & pills */
window.phonelink-window .nav-capsule {{
    background-color: {surface_container};
    border: 1px solid alpha({outline_variant}, 0.55);
    border-radius: 999px;
    padding: 4px;
}}

window.phonelink-window button.pill-nav-btn,
window.phonelink-window button.toggle.pill-nav-btn {{
    background-color: transparent;
    background-image: none;
    border: none;
    box-shadow: none;
    border-radius: 999px;
    padding: 6px 11px;
    font-weight: 600;
    font-size: 13px;
    color: {on_surface_variant};
    min-height: 20px;
    transition: background-color 140ms ease, color 140ms ease;
}}

window.phonelink-window button.pill-nav-btn > label,
window.phonelink-window button.toggle.pill-nav-btn > label {{
    color: {on_surface_variant};
}}

window.phonelink-window button.pill-nav-btn:hover,
window.phonelink-window button.toggle.pill-nav-btn:hover {{
    background-color: alpha({on_surface}, 0.08);
    color: {on_surface};
}}

window.phonelink-window button.pill-nav-btn:checked,
window.phonelink-window button.toggle.pill-nav-btn:checked,
window.phonelink-window headerbar button.toggle.pill-nav-btn:checked,
window.phonelink-window button.pill-nav-btn.active {{
    background-color: {primary};
    background-image: none;
    color: {on_primary};
}}

window.phonelink-window button.pill-nav-btn:checked > label,
window.phonelink-window button.toggle.pill-nav-btn:checked > label,
window.phonelink-window headerbar button.toggle.pill-nav-btn:checked > label,
window.phonelink-window button.pill-nav-btn.active > label {{
    color: {on_primary};
}}

/* Realistic Pixel 10 hardware frame */
window.phonelink-window .pixel-bezel-outer {{
    background-color: #191a1e;
    border: 2px solid alpha({outline}, 0.55);
    border-radius: 40px;
    padding: 9px;
    box-shadow: 0 20px 44px alpha(#000000, 0.58);
}}

window.phonelink-window .pixel-screen {{
    background-color: #090a0d;
    border-radius: 31px;
    border: 1px solid alpha(#ffffff, 0.07);
}}

window.phonelink-window .pixel-camera-dot {{
    background-color: #000000;
    border: 1px solid alpha(#ffffff, 0.14);
    border-radius: 999px;
    min-width: 11px;
    min-height: 11px;
}}

window.phonelink-window .pixel-lock-clock {{
    font-family: "Space Grotesk", "Google Sans Flex", sans-serif;
    font-size: 54px;
    font-weight: 300;
    color: {primary};
    letter-spacing: -1px;
}}

window.phonelink-window .pixel-lock-date {{
    font-size: 13px;
    font-weight: 500;
    color: {on_surface_variant};
}}

window.phonelink-window .pixel-dock-pill {{
    background-color: {surface_container};
    border: 1px solid alpha({outline_variant}, 0.6);
    border-radius: 999px;
    padding: 4px 8px;
}}

window.phonelink-window button.dock-icon-btn {{
    background-color: transparent;
    background-image: none;
    border: none;
    box-shadow: none;
    border-radius: 999px;
    padding: 7px;
    min-width: 34px;
    min-height: 34px;
    color: {on_surface_variant};
}}

window.phonelink-window button.dock-icon-btn image {{
    color: {on_surface_variant};
}}

window.phonelink-window button.dock-icon-btn:hover {{
    background-color: alpha({on_surface}, 0.10);
    color: {on_surface};
}}

window.phonelink-window button.dock-icon-btn:hover image {{
    color: {on_surface};
}}

window.phonelink-window image {{
    color: {on_surface};
}}

window.phonelink-window checkbutton,
window.phonelink-window checkbutton > label,
window.phonelink-window checkbutton label {{
    color: {on_surface};
}}

/* Cards & icon squircles */
window.phonelink-window .hero-card {{
    background-color: {surface_container};
    border: 1px solid alpha({outline_variant}, 0.65);
    border-radius: 24px;
    padding: 22px;
}}

window.phonelink-window .m3-card {{
    background-color: {surface_container};
    border: 1px solid alpha({outline_variant}, 0.52);
    border-radius: 20px;
    padding: 16px;
}}

window.phonelink-window .m3-card-elevated {{
    background-color: {surface_high};
    border: 1px solid alpha({outline_variant}, 0.68);
    border-radius: 20px;
    padding: 18px;
}}

window.phonelink-window .icon-squircle {{
    background-color: {primary_container};
    color: {on_primary_container};
    border-radius: 14px;
    min-width: 42px;
    min-height: 42px;
}}

window.phonelink-window .icon-squircle image {{
    color: {on_primary_container};
}}

window.phonelink-window .icon-squircle-sm {{
    background-color: {primary_container};
    color: {on_primary_container};
    border-radius: 12px;
    min-width: 34px;
    min-height: 34px;
}}

window.phonelink-window .icon-squircle-sm image {{
    color: {on_primary_container};
}}

window.phonelink-window .icon-squircle-tertiary {{
    background-color: {tertiary_container};
    color: {on_tertiary_container};
    border-radius: 14px;
    min-width: 46px;
    min-height: 46px;
}}

window.phonelink-window .icon-squircle-tertiary image {{
    color: {on_tertiary_container};
}}

window.phonelink-window .step-badge {{
    background-color: {primary_container};
    color: {on_primary_container};
    border-radius: 999px;
    min-width: 24px;
    min-height: 24px;
    font-weight: 700;
    font-size: 12px;
}}

/* Buttons */
window.phonelink-window button.m3-action-tile {{
    background-color: {surface_container};
    background-image: none;
    border: 1px solid alpha({outline_variant}, 0.58);
    border-radius: 20px;
    padding: 14px 16px;
    color: {on_surface};
    box-shadow: none;
    transition: background-color 140ms ease, border-color 140ms ease;
}}

window.phonelink-window button.m3-action-tile:hover {{
    background-color: {surface_high};
    border-color: {primary};
}}

window.phonelink-window button.m3-primary-btn {{
    background-color: {primary};
    background-image: none;
    color: {on_primary};
    border: none;
    box-shadow: none;
    border-radius: 999px;
    padding: 9px 20px;
    font-weight: 700;
    font-size: 13px;
}}

window.phonelink-window button.m3-primary-btn > label,
window.phonelink-window button.m3-primary-btn label,
window.phonelink-window button.m3-primary-btn image {{
    color: {on_primary};
}}

window.phonelink-window button.m3-primary-btn:hover {{
    background-color: {on_primary_container};
    color: {on_primary};
}}

window.phonelink-window button.m3-tonal-btn {{
    background-color: {secondary_container};
    background-image: none;
    color: {on_secondary_container};
    border: 1px solid alpha({outline_variant}, 0.42);
    box-shadow: none;
    border-radius: 999px;
    padding: 8px 16px;
    font-weight: 600;
    font-size: 13px;
}}

window.phonelink-window button.m3-tonal-btn > label,
window.phonelink-window button.m3-tonal-btn label,
window.phonelink-window button.m3-tonal-btn image {{
    color: {on_secondary_container};
}}

window.phonelink-window button.m3-tonal-btn:hover {{
    background-color: {primary_container};
    color: {on_primary_container};
}}

window.phonelink-window button.m3-tonal-btn:hover > label,
window.phonelink-window button.m3-tonal-btn:hover label {{
    color: {on_primary_container};
}}

window.phonelink-window button.m3-danger-btn {{
    background-color: {error_container};
    background-image: none;
    color: {on_error_container};
    border: none;
    box-shadow: none;
    border-radius: 999px;
    padding: 8px 16px;
    font-weight: 700;
}}

window.phonelink-window button.m3-danger-btn label {{
    color: {on_error_container};
}}

window.phonelink-window button.m3-icon-circle,
window.phonelink-window button.toggle.m3-icon-circle {{
    background-color: {surface_container};
    background-image: none;
    color: {on_surface};
    border: 1px solid alpha({outline_variant}, 0.55);
    box-shadow: none;
    border-radius: 999px;
    min-width: 36px;
    min-height: 36px;
    padding: 6px;
}}

window.phonelink-window button.m3-icon-circle image,
window.phonelink-window button.toggle.m3-icon-circle image {{
    color: {on_surface};
}}

window.phonelink-window button.toggle.m3-icon-circle:checked {{
    background-color: {primary};
    border-color: {primary};
    color: {on_primary};
}}

window.phonelink-window button.toggle.m3-icon-circle:checked image {{
    color: {on_primary};
}}

window.phonelink-window button.m3-icon-circle:hover {{
    background-color: {surface_high};
    border-color: {primary};
}}

window.phonelink-window button.m3-play-circle {{
    background-color: {primary};
    background-image: none;
    color: {on_primary};
    border: none;
    box-shadow: none;
    border-radius: 999px;
    min-width: 42px;
    min-height: 42px;
    padding: 8px;
}}

window.phonelink-window button.m3-play-circle image {{
    color: {on_primary};
}}

/* Entries */
window.phonelink-window entry,
window.phonelink-window searchentry {{
    background-color: {surface_high};
    background-image: none;
    color: {on_surface};
    border: 1px solid alpha({outline_variant}, 0.72);
    border-radius: 14px;
    padding: 8px 14px;
    min-height: 24px;
    box-shadow: none;
}}

window.phonelink-window entry:focus-within,
window.phonelink-window searchentry:focus-within {{
    border-color: {primary};
}}

window.phonelink-window entry.code-input {{
    font-family: "JetBrains Mono NF", monospace;
    font-size: 20px;
    font-weight: 700;
    letter-spacing: 5px;
    min-width: 150px;
}}

/* Status chips */
window.phonelink-window .status-chip-online {{
    background-color: {primary_container};
    color: {on_primary_container};
    border: 1px solid alpha({primary}, 0.45);
    border-radius: 999px;
    padding: 4px 11px;
    font-size: 11px;
    font-weight: 700;
}}

window.phonelink-window .status-chip-online label,
window.phonelink-window .status-chip-online image {{
    color: {on_primary_container};
}}

window.phonelink-window .status-chip-offline {{
    background-color: {surface_high};
    color: {on_surface_variant};
    border: 1px solid alpha({outline_variant}, 0.55);
    border-radius: 999px;
    padding: 4px 11px;
    font-size: 11px;
    font-weight: 600;
}}

window.phonelink-window .status-chip-offline label,
window.phonelink-window .status-chip-offline image {{
    color: {on_surface_variant};
}}

/* Callouts */
window.phonelink-window .callout-warn {{
    background-color: alpha({tertiary_container}, 0.52);
    border: 1px solid alpha({tertiary}, 0.65);
    color: {on_tertiary_container};
    border-radius: 18px;
    padding: 14px 16px;
}}

window.phonelink-window .callout-ready {{
    background-color: alpha({primary_container}, 0.65);
    border: 1px solid {primary};
    color: {on_primary_container};
    border-radius: 16px;
    padding: 11px 14px;
}}

window.phonelink-window .callout-idle {{
    background-color: {surface_low};
    border: 1px solid alpha({outline_variant}, 0.55);
    color: {on_surface_variant};
    border-radius: 16px;
    padding: 11px 14px;
}}

/* Apps, Photos, Chat, QR */
window.phonelink-window .app-tile {{
    background-color: {surface_container};
    border: 1px solid alpha({outline_variant}, 0.55);
    border-radius: 18px;
    padding: 12px;
}}

window.phonelink-window .app-tile:hover {{
    background-color: {surface_high};
    border-color: {primary};
}}

window.phonelink-window .app-icon-badge {{
    background-color: {tertiary_container};
    color: {on_tertiary_container};
    border-radius: 14px;
    font-family: "Space Grotesk", sans-serif;
    font-weight: 700;
    font-size: 16px;
    min-width: 42px;
    min-height: 42px;
}}

window.phonelink-window .photo-tile {{
    background-color: {surface_container};
    border: 1px solid alpha({outline_variant}, 0.55);
    border-radius: 16px;
    padding: 8px;
}}

window.phonelink-window .chat-bubble-sent {{
    background-color: {primary_container};
    color: {on_primary_container};
    border-radius: 18px 18px 6px 18px;
    padding: 9px 14px;
}}

window.phonelink-window .chat-bubble-recv {{
    background-color: {surface_high};
    color: {on_surface};
    border-radius: 18px 18px 18px 6px;
    padding: 9px 14px;
}}

window.phonelink-window .qr-card {{
    background-color: #ffffff;
    border-radius: 20px;
    padding: 12px;
    border: 2px solid alpha({outline_variant}, 0.4);
}}

window.phonelink-window .drop-target-zone {{
    border: 2px dashed {outline};
    border-radius: 18px;
    background-color: alpha({primary_container}, 0.22);
    color: {on_surface_variant};
    padding: 18px;
}}

/* Scale slider */
window.phonelink-window scale trough {{
    background-color: {surface_highest};
    border-radius: 999px;
    min-height: 6px;
}}

window.phonelink-window scale highlight {{
    background-color: {primary};
    border-radius: 999px;
}}

window.phonelink-window scale slider {{
    background-color: {primary};
    border: 2px solid {surface_high};
    border-radius: 999px;
    min-width: 16px;
    min-height: 16px;
}}

window.phonelink-window .google-subbar {{
    background-color: {surface_low};
    border-bottom: 1px solid alpha({outline_variant}, 0.5);
    padding: 8px 14px;
}}

window.phonelink-window .pin-badge {{
    font-family: "JetBrains Mono NF", monospace;
    font-size: 16px;
    font-weight: 700;
    letter-spacing: 2px;
    background-color: {surface_lowest};
    color: {primary};
    border: 1px solid {primary};
    border-radius: 12px;
    padding: 6px 12px;
}}

window.phonelink-window progressbar trough {{
    background-color: {surface_highest};
    border-radius: 999px;
    min-height: 8px;
}}

window.phonelink-window progressbar progress {{
    background-color: {primary};
    border-radius: 999px;
    min-height: 8px;
}}

window.phonelink-window progressbar.web-load-bar,
window.phonelink-window progressbar.web-load-bar trough {{
    min-height: 2px;
    border-radius: 0;
    background-color: transparent;
}}

window.phonelink-window progressbar.web-load-bar progress {{
    min-height: 2px;
    border-radius: 0;
    background-color: {primary};
}}

window.phonelink-window notebook > header {{
    background-color: {surface_low};
    border-bottom: 1px solid alpha({outline_variant}, 0.45);
}}

window.phonelink-window notebook > header tab {{
    padding: 8px 16px;
    color: {on_surface_variant};
    font-weight: 600;
}}

window.phonelink-window notebook > header tab:checked {{
    color: {primary};
    border-bottom: 2px solid {primary};
}}
"#,
        bg = p.background,
        surface_lowest = p.surface_container_lowest,
        surface_low = p.surface_container_low,
        surface_container = p.surface_container,
        surface_high = p.surface_container_high,
        surface_highest = p.surface_container_highest,
        on_surface = p.on_surface,
        on_surface_variant = p.on_surface_variant,
        primary = p.primary,
        on_primary = p.on_primary,
        primary_container = p.primary_container,
        on_primary_container = p.on_primary_container,
        secondary_container = p.secondary_container,
        on_secondary_container = p.on_secondary_container,
        tertiary = p.tertiary,
        on_tertiary_container = p.on_tertiary_container,
        tertiary_container = p.tertiary_container,
        outline = p.outline,
        outline_variant = p.outline_variant,
        error = p.error,
        error_container = p.error_container,
        on_error_container = p.on_error_container,
    )
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::model::{PhoneNotificationItem, PhoneSnapshot, TransportState};
    use crate::quickshell_compat::to_compat_payload;

    #[test]
    fn compiles_material_you_css_with_fonts_and_colors() {
        let json = r##"{
            "background": "#101218",
            "primary": "#aabbff",
            "primary_container": "#223355",
            "on_primary_container": "#eef2ff",
            "darkmode": true
        }"##;
        let palette: MaterialPalette = serde_json::from_str(json).unwrap();
        assert_eq!(palette.background, "#101218");
        assert_eq!(palette.primary, "#aabbff");
        let css = compile_css(&palette);
        assert!(css.contains("#101218"));
        assert!(css.contains("#aabbff"));
        assert!(css.contains("Google Sans Flex"));
        assert!(css.contains("Space Grotesk"));
        assert!(css.contains("JetBrains Mono NF"));
        assert!(css.contains(".pixel-bezel-outer"));
        assert!(css.contains(".pixel-screen-pill"));
        assert!(css.contains(".battery-low"));
        assert!(css.contains(".compact-btn"));
        assert!(css.contains(".nav-capsule"));
        assert!(css.contains(".qr-card"));
    }

    #[test]
    fn compat_payload_matches_quickshell_schema() {
        let mut snap = PhoneSnapshot::default();
        snap.battery = 84;
        snap.charging = true;
        snap.transport = TransportState {
            adb_connected: true,
            adb_serial: "192.168.0.6:5555".into(),
            adb_transport: Some("wifi".into()),
            lan_ip: Some("192.168.0.6".into()),
            ..Default::default()
        };
        snap.notifications.push(PhoneNotificationItem {
            id: "1".into(),
            app_name: "Messages".into(),
            package_name: "com.google.android.apps.messaging".into(),
            title: "Alice".into(),
            text: "Hey there".into(),
            ticker: "Alice: Hey there".into(),
            timestamp: 1234,
        });
        let payload = to_compat_payload(&snap);
        let value = serde_json::to_value(payload).unwrap();
        let dev = &value["devices"][0];
        assert_eq!(dev["name"], "Pixel 10");
        assert_eq!(dev["available"], true);
        assert_eq!(dev["battery"], 84);
        assert_eq!(dev["charging"], true);
        assert_eq!(dev["notificationCount"], 1);
        assert_eq!(dev["capabilities"]["sms"], true);
        assert_eq!(dev["capabilities"]["mpris"], true);
        assert!(dev["remoteCommands"].as_array().unwrap().len() >= 4);
    }

    #[test]
    fn compat_payload_google_first_mode() {
        let mut snap = PhoneSnapshot::default();
        snap.transport.adb_connected = false;
        snap.quick_share.active = true;
        let payload = to_compat_payload(&snap);
        let value = serde_json::to_value(payload).unwrap();
        let dev = &value["devices"][0];
        assert_eq!(dev["available"], true);
        assert!(dev["mountPoint"]
            .as_str()
            .unwrap()
            .ends_with("Downloads/Pixel10"));
        assert_eq!(dev["capabilities"]["ring"], true);
        assert_eq!(dev["capabilities"]["share"], true);
        assert_eq!(dev["capabilities"]["ping"], false);
        let cmd_ids: Vec<&str> = dev["remoteCommands"]
            .as_array()
            .unwrap()
            .iter()
            .filter_map(|c| c["id"].as_str())
            .collect();
        assert!(cmd_ids.contains(&"messages"));
        assert!(cmd_ids.contains(&"photos"));
        assert!(cmd_ids.contains(&"find"));
        assert!(!cmd_ids.contains(&"mirror"));
        assert_eq!(dev["quickShare"]["active"], true);
        assert!(dev["quickShare"]["peers"].is_array());
        assert!(dev["googleSignedIn"].is_boolean());
    }

    #[test]
    fn stream_event_roundtrip_all_variants() {
        use crate::ipc::StreamEvent;
        let events = vec![
            StreamEvent::Snapshot(Box::new(PhoneSnapshot::default())),
            StreamEvent::MediaCommand {
                action: "volume".into(),
                volume: Some(42),
            },
            StreamEvent::GoogleAction {
                action: "ring".into(),
            },
        ];
        for ev in events {
            let s = serde_json::to_string(&ev).unwrap();
            let back: StreamEvent = serde_json::from_str(&s).unwrap();
            match (&ev, &back) {
                (StreamEvent::Snapshot(_), StreamEvent::Snapshot(_)) => {}
                (
                    StreamEvent::MediaCommand { action: a, volume: v },
                    StreamEvent::MediaCommand { action: b, volume: w },
                ) => {
                    assert_eq!(a, b);
                    assert_eq!(v, w);
                }
                (StreamEvent::GoogleAction { action: a }, StreamEvent::GoogleAction { action: b }) => {
                    assert_eq!(a, b);
                }
                _ => panic!("variant mismatch for {s}"),
            }
        }
        let tele = crate::ipc::Request::IngestGoogleTelemetry {
            device_name: Some("Pixel 10".into()),
            battery: Some(84),
            charging: Some(true),
            wifi_ssid: None,
            phone_status_text: None,
            find_needs_attention: None,
            messages_connected: Some(true),
            conversations: None,
            media: None,
        };
        let s = serde_json::to_string(&tele).unwrap();
        let _: crate::ipc::Request = serde_json::from_str(&s).unwrap();
    }

    #[test]
    fn ipc_request_roundtrip() {
        let req = crate::ipc::Request::LaunchApp {
            package: "com.whatsapp".into(),
            app_name: "WhatsApp".into(),
            virtual_display: true,
        };
        let encoded = serde_json::to_string(&req).unwrap();
        let decoded: crate::ipc::Request = serde_json::from_str(&encoded).unwrap();
        match decoded {
            crate::ipc::Request::LaunchApp {
                package,
                virtual_display,
                ..
            } => {
                assert_eq!(package, "com.whatsapp");
                assert!(virtual_display);
            }
            _ => panic!("wrong variant"),
        }
    }
}

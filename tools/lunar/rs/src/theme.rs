use std::cell::RefCell;
use std::path::PathBuf;

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub struct Col(pub u32);

const TAG_MASK: u32 = 0xFF00_0000;
const TAG_DYN: u32 = 0x0100_0000;

const IDX_CRUST: u32 = 1;
const IDX_MANTLE: u32 = 2;
const IDX_BASE: u32 = 3;
const IDX_S0: u32 = 4;
const IDX_S1: u32 = 5;
const IDX_S2: u32 = 6;
const IDX_PRIMARY: u32 = 7;
const IDX_PRIMARY_FIXED: u32 = 8;
const IDX_MENU: u32 = 9;
const IDX_T1: u32 = 10;
const IDX_T2: u32 = 11;
const IDX_T3: u32 = 12;
const IDX_ERROR: u32 = 13;
const IDX_PCONT: u32 = 14;
const IDX_ON_PCONT: u32 = 15;
const IDX_ON_PRIMARY: u32 = 16;
const IDX_OUTLINE_VAR: u32 = 17;
const IDX_TERTIARY: u32 = 18;
const IDX_FOLDER_TOP: u32 = 19;
const IDX_FOLDER_BOT: u32 = 20;
const IDX_FOLDER_BACK: u32 = 21;
const IDX_FOLDER_EMB: u32 = 22;

#[derive(Clone, Copy, Debug)]
struct Palette {
    crust: u32,
    mantle: u32,
    base: u32,
    s0: u32,
    s1: u32,
    s2: u32,
    primary: u32,
    primary_fixed: u32,
    menu: u32,
    t1: u32,
    t2: u32,
    t3: u32,
    error: u32,
    pcont: u32,
    on_pcont: u32,
    on_primary: u32,
    outline_var: u32,
    tertiary: u32,
    folder_top: u32,
    folder_bot: u32,
    folder_back: u32,
    folder_emb: u32,
}

fn raw_rgb(v: u32) -> (f64, f64, f64) {
    (((v >> 16) & 255) as f64 / 255.0, ((v >> 8) & 255) as f64 / 255.0, (v & 255) as f64 / 255.0)
}

fn mix_u32(a: u32, b: u32, t: f64) -> u32 {
    let (ra, ga, ba) = raw_rgb(a);
    let (rb, gb, bb) = raw_rgb(b);
    let f = |x: f64, y: f64| ((x + (y - x) * t) * 255.0).round().clamp(0.0, 255.0) as u32;
    (f(ra, rb) << 16) | (f(ga, gb) << 8) | f(ba, bb)
}

fn parse_hex(s: &str) -> Option<u32> {
    let h = s.trim().trim_start_matches('#');
    if h.len() != 6 {
        return None;
    }
    u32::from_str_radix(h, 16).ok()
}

fn srgb_to_lin(c: f64) -> f64 {
    if c <= 0.04045 { c / 12.92 } else { ((c + 0.055) / 1.055).powf(2.4) }
}

fn rel_luma(v: u32) -> f64 {
    let (r, g, b) = raw_rgb(v);
    0.2126 * srgb_to_lin(r) + 0.7152 * srgb_to_lin(g) + 0.0722 * srgb_to_lin(b)
}

#[cfg(test)]
fn contrast_ratio(a: u32, b: u32) -> f64 {
    let (la, lb) = (rel_luma(a), rel_luma(b));
    let (hi, lo) = if la >= lb { (la, lb) } else { (lb, la) };
    (hi + 0.05) / (lo + 0.05)
}

fn rgb_to_hsl(v: u32) -> (f64, f64, f64) {
    let (r, g, b) = raw_rgb(v);
    let max = r.max(g).max(b);
    let min = r.min(g).min(b);
    let l = (max + min) * 0.5;
    let d = max - min;
    if d < 1e-6 {
        return (0.0, 0.0, l);
    }
    let s = if l > 0.5 { d / (2.0 - max - min) } else { d / (max + min) };
    let h = if (max - r).abs() < 1e-6 {
        ((g - b) / d) + if g < b { 6.0 } else { 0.0 }
    } else if (max - g).abs() < 1e-6 {
        (b - r) / d + 2.0
    } else {
        (r - g) / d + 4.0
    };
    (h * 60.0, s, l)
}

fn hsl_to_rgb(h: f64, s: f64, l: f64) -> u32 {
    let h = h.rem_euclid(360.0);
    let s = s.clamp(0.0, 1.0);
    let l = l.clamp(0.0, 1.0);
    if s < 1e-6 {
        let c = (l * 255.0).round().clamp(0.0, 255.0) as u32;
        return (c << 16) | (c << 8) | c;
    }
    let q = if l < 0.5 { l * (1.0 + s) } else { l + s - l * s };
    let p = 2.0 * l - q;
    let hue_to_rgb = |t: f64| -> f64 {
        let t = t.rem_euclid(1.0);
        if t < 1.0 / 6.0 {
            p + (q - p) * 6.0 * t
        } else if t < 0.5 {
            q
        } else if t < 2.0 / 3.0 {
            p + (q - p) * (2.0 / 3.0 - t) * 6.0
        } else {
            p
        }
    };
    let hk = h / 360.0;
    let r = (hue_to_rgb(hk + 1.0 / 3.0) * 255.0).round().clamp(0.0, 255.0) as u32;
    let g = (hue_to_rgb(hk) * 255.0).round().clamp(0.0, 255.0) as u32;
    let b = (hue_to_rgb(hk - 1.0 / 3.0) * 255.0).round().clamp(0.0, 255.0) as u32;
    (r << 16) | (g << 8) | b
}

fn hue_dist(a: f64, b: f64) -> f64 {
    let d = (a - b).rem_euclid(360.0);
    d.min(360.0 - d)
}

fn blend_hue(a: f64, b: f64, t: f64) -> f64 {
    let mut diff = (b - a).rem_euclid(360.0);
    if diff > 180.0 {
        diff -= 360.0;
    }
    (a + diff * t).rem_euclid(360.0)
}

pub fn colors_path() -> PathBuf {
    let state = std::env::var_os("XDG_STATE_HOME")
        .filter(|v| !v.is_empty())
        .map(PathBuf::from)
        .unwrap_or_else(|| gtk::glib::home_dir().join(".local").join("state"));
    state.join("quickshell").join("user").join("generated").join("colors.json")
}

impl Default for Palette {
    fn default() -> Self {
        let crust = 0x0b0e13;
        let primary = 0xa1c9fd;
        let on_primary = 0x003259;
        Self {
            crust,
            mantle: 0x191c20,
            base: 0x111418,
            s0: 0x1d2024,
            s1: 0x272a2f,
            s2: 0x32353a,
            primary,
            primary_fixed: 0xd2e4ff,
            menu: 0x272a2f,
            t1: 0xe1e2e8,
            t2: 0xc3c6cf,
            t3: 0x8d9199,
            error: 0xffb4ab,
            pcont: 0x1b4975,
            on_pcont: 0xd2e4ff,
            on_primary,
            outline_var: 0x43474e,
            tertiary: 0xd7bde4,
            folder_top: mix_u32(primary, 0xffffff, 0.28),
            folder_bot: primary,
            folder_back: mix_u32(primary, crust, 0.38),
            folder_emb: on_primary,
        }
    }
}

fn palette_from_json(txt: &str) -> Palette {
    let mut p = Palette::default();
    let Ok(serde_json::Value::Object(map)) = serde_json::from_str::<serde_json::Value>(txt) else { return p };
    let pick = |key: &str, fallback: u32| -> u32 {
        map.get(key).and_then(|v| v.as_str()).and_then(parse_hex).unwrap_or(fallback)
    };
    let raw_crust = pick("surface_container_lowest", p.crust);
    let raw_mantle = pick("surface_container_low", p.mantle);
    let raw_base = pick("surface", p.base);
    let raw_s0 = pick("surface_container", p.s0);
    let raw_s1 = pick("surface_container_high", p.s1);
    let raw_s2 = pick("surface_container_highest", p.s2);
    let raw_primary = pick("primary", p.primary);
    let raw_primary_fixed = pick("primary_fixed", p.primary_fixed);
    let raw_t1 = pick("on_surface", p.t1);
    let raw_t2 = pick("on_surface_variant", p.t2);
    let raw_t3 = pick("outline", p.t3);
    let raw_error = pick("error", p.error);
    let raw_pcont = pick("primary_container", p.pcont);
    let raw_on_pcont = pick("on_primary_container", p.on_pcont);
    let raw_on_primary = pick("on_primary", p.on_primary);
    let raw_outline_var = pick("outline_variant", p.outline_var);
    let raw_tertiary = pick("tertiary", p.tertiary);

    let is_dark = map
        .get("darkmode")
        .and_then(|v| v.as_bool())
        .unwrap_or_else(|| rel_luma(raw_base) < 0.35);

    let (h_p, s_p, l_p) = rgb_to_hsl(raw_primary);
    let (h_ter, s_ter, l_ter) = rgb_to_hsl(raw_tertiary);
    let (h_pc, s_pc, l_pc) = rgb_to_hsl(raw_pcont);
    let hue = if s_p >= 0.04 {
        h_p
    } else if s_ter >= 0.04 {
        h_ter
    } else if s_pc >= 0.04 {
        h_pc
    } else {
        212.0
    };

    if is_dark {
        let (h_n, s_n, _) = rgb_to_hsl(raw_base);
        let h_surf = if s_n >= 0.04 { blend_hue(hue, h_n, 0.45) } else { hue };
        let s_surf = s_p.clamp(0.08, 0.20);

        p.crust = hsl_to_rgb(h_surf, s_surf, 0.055);
        p.mantle = hsl_to_rgb(h_surf, s_surf, 0.082);
        p.base = hsl_to_rgb(h_surf, s_surf, 0.112);
        p.s0 = hsl_to_rgb(h_surf, s_surf, 0.168);
        p.s1 = hsl_to_rgb(h_surf, s_surf, 0.222);
        p.s2 = hsl_to_rgb(h_surf, s_surf, 0.278);
        p.menu = hsl_to_rgb(h_surf, s_surf, 0.186);
        p.outline_var = hsl_to_rgb(h_surf, s_surf, 0.30);

        let (_, s_t1, l_t1) = rgb_to_hsl(raw_t1);
        p.t1 = if l_t1 < 0.88 { hsl_to_rgb(hue, 0.14, 0.92) } else { hsl_to_rgb(hue, s_t1.max(0.08).min(0.16), l_t1) };
        let (_, s_t2, l_t2) = rgb_to_hsl(raw_t2);
        p.t2 = hsl_to_rgb(hue, s_t2.clamp(0.08, 0.18), l_t2.clamp(0.73, 0.79));
        let (_, s_t3, l_t3) = rgb_to_hsl(raw_t3);
        p.t3 = hsl_to_rgb(hue, s_t3.clamp(0.08, 0.16), l_t3.clamp(0.54, 0.60));

        p.primary = hsl_to_rgb(hue, s_p.max(0.54), l_p.clamp(0.68, 0.76));
        p.primary_fixed = hsl_to_rgb(hue, s_p.max(0.60), 0.83);
        p.on_primary = hsl_to_rgb(hue, s_p.clamp(0.35, 0.60), 0.13);

        let h_pc_use = if s_pc < 0.08 { hue } else { h_pc };
        p.pcont = hsl_to_rgb(h_pc_use, s_pc.max(0.46), l_pc.clamp(0.27, 0.33));
        p.on_pcont = hsl_to_rgb(hue, s_p.max(0.55), 0.91);

        let h_t_use = if hue_dist(h_ter, hue) < 18.0 && s_ter < 0.35 {
            (hue + 34.0) % 360.0
        } else {
            h_ter
        };
        p.tertiary = hsl_to_rgb(h_t_use, s_ter.max(0.50), l_ter.clamp(0.70, 0.78));
        p.error = raw_error;

        let s_fold = s_p.max(0.58);
        p.folder_bot = hsl_to_rgb(hue, s_fold, 0.55);
        p.folder_top = hsl_to_rgb(hue, (s_fold * 1.05).min(0.78), 0.68);
        p.folder_back = hsl_to_rgb(hue, (s_fold * 0.85).max(0.42), 0.36);
        p.folder_emb = hsl_to_rgb(hue, (s_fold * 0.80).max(0.35), 0.17);
    } else {
        p.crust = raw_crust;
        p.mantle = raw_mantle;
        p.base = raw_base;
        p.s0 = raw_s0;
        p.s1 = raw_s1;
        p.s2 = raw_s2;
        p.primary = raw_primary;
        p.primary_fixed = raw_primary_fixed;
        p.menu = raw_s1;
        p.t1 = raw_t1;
        p.t2 = raw_t2;
        p.t3 = raw_t3;
        p.error = raw_error;
        p.pcont = raw_pcont;
        p.on_pcont = raw_on_pcont;
        p.on_primary = raw_on_primary;
        p.outline_var = raw_outline_var;
        p.tertiary = raw_tertiary;

        let s_fold = s_p.max(0.55);
        p.folder_bot = hsl_to_rgb(hue, s_fold, 0.54);
        p.folder_top = hsl_to_rgb(hue, (s_fold * 1.05).min(0.78), 0.67);
        p.folder_back = hsl_to_rgb(hue, (s_fold * 0.85).max(0.42), 0.38);
        p.folder_emb = hsl_to_rgb(hue, (s_fold * 0.80).max(0.35), 0.18);
    }
    p
}

fn load_palette() -> Palette {
    match std::fs::read_to_string(colors_path()) {
        Ok(txt) => palette_from_json(&txt),
        Err(_) => Palette::default(),
    }
}

thread_local! {
    static PALETTE: RefCell<Palette> = RefCell::new(load_palette());
}

pub fn reload_palette() {
    let next = load_palette();
    PALETTE.with(|p| *p.borrow_mut() = next);
}

fn resolve_u32(v: u32) -> u32 {
    if (v & TAG_MASK) != TAG_DYN {
        return v;
    }
    let idx = v & 0x00FF_FFFF;
    PALETTE.with(|p| {
        let p = *p.borrow();
        match idx {
            IDX_CRUST => p.crust,
            IDX_MANTLE => p.mantle,
            IDX_BASE => p.base,
            IDX_S0 => p.s0,
            IDX_S1 => p.s1,
            IDX_S2 => p.s2,
            IDX_PRIMARY => p.primary,
            IDX_PRIMARY_FIXED => p.primary_fixed,
            IDX_MENU => p.menu,
            IDX_T1 => p.t1,
            IDX_T2 => p.t2,
            IDX_T3 => p.t3,
            IDX_ERROR => p.error,
            IDX_PCONT => p.pcont,
            IDX_ON_PCONT => p.on_pcont,
            IDX_ON_PRIMARY => p.on_primary,
            IDX_OUTLINE_VAR => p.outline_var,
            IDX_TERTIARY => p.tertiary,
            IDX_FOLDER_TOP => p.folder_top,
            IDX_FOLDER_BOT => p.folder_bot,
            IDX_FOLDER_BACK => p.folder_back,
            IDX_FOLDER_EMB => p.folder_emb,
            _ => p.base,
        }
    })
}

impl Col {
    pub fn rgb(self) -> (f64, f64, f64) {
        raw_rgb(resolve_u32(self.0))
    }
    pub fn hex(self) -> String {
        format!("#{:06x}", resolve_u32(self.0) & 0x00FF_FFFF)
    }
    pub fn mix(self, o: Col, t: f64) -> Col {
        Col(mix_u32(resolve_u32(self.0), resolve_u32(o.0), t))
    }
    pub fn luma(self) -> f64 {
        let (r, g, b) = self.rgb();
        0.2126 * r + 0.7152 * g + 0.0722 * b
    }
    pub fn rgba(self, a: f64) -> gtk::gdk::RGBA {
        let (r, g, b) = self.rgb();
        gtk::gdk::RGBA::new(r, g, b, a)
    }
}

pub const CRUST: Col = Col(TAG_DYN | IDX_CRUST);
pub const MANTLE: Col = Col(TAG_DYN | IDX_MANTLE);
pub const BASE: Col = Col(TAG_DYN | IDX_BASE);
pub const SURFACE0: Col = Col(TAG_DYN | IDX_S0);
pub const SURFACE1: Col = Col(TAG_DYN | IDX_S1);
pub const SURFACE2: Col = Col(TAG_DYN | IDX_S2);
pub const MAUVE: Col = Col(TAG_DYN | IDX_PRIMARY);
pub const LAVENDER: Col = Col(TAG_DYN | IDX_PRIMARY_FIXED);
pub const PINK: Col = Col(0xf5c2e7);
pub const BLUE: Col = Col(0x89b4fa);
pub const SKY: Col = Col(0x89dceb);
pub const TEAL: Col = Col(0x94e2d5);
pub const GREEN_: Col = Col(0xa6e3a1);
pub const YELLOW_: Col = Col(0xf9e2af);
pub const PEACH: Col = Col(0xfab387);
pub const RED_: Col = Col(TAG_DYN | IDX_ERROR);

pub const PRIMARY_CONT: Col = Col(TAG_DYN | IDX_PCONT);
pub const ON_PRIMARY_CONT: Col = Col(TAG_DYN | IDX_ON_PCONT);
pub const ON_PRIMARY: Col = Col(TAG_DYN | IDX_ON_PRIMARY);
pub const OUTLINE_VAR: Col = Col(TAG_DYN | IDX_OUTLINE_VAR);

pub const MENU: Col = Col(TAG_DYN | IDX_MENU);

pub const GLASS: Col = BASE;
pub const WASH: Col = MAUVE;
pub const LINE: Col = LAVENDER;
pub const ACC: Col = MAUVE;
pub const T1: Col = Col(TAG_DYN | IDX_T1);
pub const T2: Col = Col(TAG_DYN | IDX_T2);
pub const T3: Col = Col(TAG_DYN | IDX_T3);
pub const AMBER: Col = YELLOW_;
pub const RED: Col = RED_;
pub const GREEN: Col = GREEN_;
pub const VIOLET: Col = PINK;
pub const WHITE: Col = Col(0xffffff);

pub const UI: &str = "Google Sans Flex";
pub const MONO: &str = "JetBrainsMono Nerd Font";
pub const NERD: &str = "JetBrainsMono Nerd Font";

pub const TERM_PALETTE: [Col; 16] = [
    SURFACE1, RED_, GREEN_, YELLOW_, BLUE, PINK, TEAL, T2,
    SURFACE2, RED_, GREEN_, YELLOW_, BLUE, PINK, TEAL, T1,
];
pub const TERM_FG: Col = T1;

pub const IC_BLUE: Col = Col(TAG_DYN | IDX_PRIMARY);
pub const IC_GREEN: Col = Col(0x5ccf8a);
pub const IC_PEACH: Col = Col(0xf7a25f);
pub const IC_RED: Col = Col(0xf2728f);
pub const IC_MAUVE: Col = Col(TAG_DYN | IDX_TERTIARY);
pub const IC_SKY: Col = Col(0x4fc4e8);
pub const IC_YELLOW: Col = Col(0xf0c35e);
pub const IC_PINK: Col = Col(0xf08bd0);
pub const IC_TEAL: Col = Col(0x4ccfb6);
pub const IC_GRAY: Col = Col(0x949cbb);
pub const IC_ROSE: Col = Col(0xef8098);
pub const IC_TAN: Col = Col(0xd6a46e);
pub const FOLDER_TOP: Col = Col(TAG_DYN | IDX_FOLDER_TOP);
pub const FOLDER_BOT: Col = Col(TAG_DYN | IDX_FOLDER_BOT);
pub const FOLDER_BACK: Col = Col(TAG_DYN | IDX_FOLDER_BACK);
pub const FOLDER_EMB: Col = Col(TAG_DYN | IDX_FOLDER_EMB);
pub const PAPER: Col = Col(0xf5f4f9);

pub const SHEET_EXT: &[&str] = &["xls", "xlsx", "ods", "csv", "tsv", "numbers"];
pub const SLIDES_EXT: &[&str] = &["ppt", "pptx", "odp", "key"];

pub fn place_col(label: &str) -> Col {
    match label {
        "Home" | "Documents" => IC_BLUE,
        "Recent" => IC_MAUVE,
        "Desktop" | "This PC" => IC_SKY,
        "Downloads" => IC_GREEN,
        "Music" => IC_ROSE,
        "Pictures" => IC_PINK,
        "Videos" => IC_PEACH,
        "Trash" => IC_GRAY,
        "Network" | "Cloud & Network" => IC_TEAL,
        _ => T2,
    }
}

pub const SX_KW: Col = MAUVE;
pub const SX_STR: Col = GREEN_;
pub const SX_NUM: Col = PEACH;
pub const SX_COM: Col = T3;
pub const SX_CALL: Col = BLUE;
pub const SX_TYPE: Col = YELLOW_;
pub const SX_OP: Col = SKY;
pub const SX_TXT: Col = T1;

pub fn paint_glass(cr: &gtk::cairo::Context) {
    let _ = cr.set_operator(gtk::cairo::Operator::Source);
    crate::draw::setc(cr, GLASS, crate::sys::cfg_get(|c| c.glass));
    let _ = cr.paint();
    let _ = cr.set_operator(gtk::cairo::Operator::Over);
    crate::draw::setc(cr, WASH, 0.02);
    let _ = cr.paint();
}

const CSS_TPL: &str = r#"
window.lunar, window.lunar.background,
window.lunar box:not(.lunar-pick), window.lunar paned, window.lunar overlay, window.lunar drawingarea,
window.lunar-dialog, window.lunar-dialog.background, window.lunar-dialog > box {
    background: transparent; background-color: transparent; background-image: none; }
.lunar-paned > separator { background: {OUTV@0.48}; background-image: none; border: none;
                           box-shadow: none; min-height: 1px; margin: 0;
                           transition: background-color 140ms ease; }
.lunar-paned > separator:hover { background-color: {MAUVE@0.65}; }
.lunar-split > separator { min-width: 1px; min-height: 0; margin: 0 -8px 0 0; padding: 0 8px 0 0;
                           background-color: transparent; background-image: image({OUTV@0.48});
                           background-size: 1px 1px; background-repeat: repeat-y; background-position: left; }
.lunar-split > separator:hover { background-color: transparent; background-image: image({MAUVE@0.75}); }

entry.lunar-search, entry.search.lunar-search, searchentry.lunar-search, entry.lunar-loc {
    background: {S0@0.94}; background-color: {S0@0.94}; background-image: none; color: {T1}; border: 1px solid {OUTV@0.55};
    border-radius: 17px; box-shadow: none; font-family: '{UI}'; font-size: 13px;
    padding: 0 14px; margin: 0; min-height: 34px; caret-color: {MAUVE};
    transition: background-color 140ms ease, border-color 140ms ease, color 140ms ease; }
entry.lunar-search:hover, entry.search.lunar-search:hover, searchentry.lunar-search:hover, entry.lunar-loc:hover {
    border-color: {MAUVE@0.55}; }
entry.lunar-search:focus, entry.search.lunar-search:focus, searchentry.lunar-search:focus, entry.lunar-loc:focus {
    border-color: {MAUVE@0.90}; background: {S1@0.96}; background-color: {S1@0.96}; box-shadow: inset 0 0 0 1px {MAUVE@0.30}; }
entry.lunar-search image, searchentry.lunar-search image { color: {T2@0.82}; }
entry.lunar-search selection, entry.search.lunar-search selection, entry.lunar-loc selection {
    background-color: {PCONT@0.90}; color: {ONPCONT}; }

.lunar-pick { background: {PCONT@0.65}; border: 1px solid {MAUVE@0.42}; border-radius: 14px; padding: 8px 12px; }
.lunar-pick label { color: {T1}; font-family: '{UI}'; font-size: 12px; }
.lunar-pick label.dim { color: {T2@0.78}; }
.lunar-pick button { background: {S1}; background-image: none; color: {T1}; border: none; border-radius: 14px;
                     box-shadow: none; padding: 5px 16px; font-family: '{UI}'; font-size: 12px;
                     transition: background-color 140ms ease, color 140ms ease; }
.lunar-pick button label { color: inherit; }
.lunar-pick button:hover { background: {S2}; }
.lunar-pick button.suggested-action { background: {MAUVE}; color: {ONP}; font-weight: 600; }
.lunar-pick button.suggested-action:hover { background: {LAV}; }

menu, .context-menu { background-color: {MENU@0.98}; border: 1px solid {OUTV@0.60}; border-radius: 14px;
                      padding: 6px; box-shadow: 0 8px 28px {CRUST@0.72}; }
menu menuitem { color: {T1}; padding: 7px 12px; border-radius: 8px; margin: 1px 0;
                font-family: '{UI}'; font-size: 12.5px;
                transition: background-color 140ms ease, color 140ms ease; }
menu menuitem label { color: inherit; }
menu menuitem:hover { background-color: {PCONT@0.90}; color: {ONPCONT}; }
menu menuitem:disabled label { color: {T1@0.35}; }
menu menuitem .accel { color: {T2@0.60}; font-family: '{MONO}'; font-size: 10px; }
menu separator { background-color: {OUTV@0.45}; margin: 5px 6px; min-height: 1px; }
menu arrow { color: {T2@0.70}; }

.lunar-dialog { background-color: transparent; color: {T1}; }
.lunar-dialog headerbar, .lunar-dialog .titlebar { background: {MANTLE@0.90}; background-image: none;
                                                    border: none; box-shadow: none; color: {T1}; }
.lunar-dialog headerbar .title { color: {T1}; font-weight: 600; }
.lunar-dialog label { color: {T1}; font-family: '{UI}'; }
.lunar-dialog label.dim { color: {T2@0.72}; }
.lunar-dialog label.heading { color: {T3}; font-family: '{MONO}'; font-size: 10px;
                              letter-spacing: 1.5px; }
.lunar-dialog label.err { color: {RED}; }
.lunar-dialog button label { color: inherit; }
.lunar-dialog label.big { font-size: 15px; font-weight: 600; }
.lunar-dialog entry, .lunar-dialog spinbutton {
    background: {MANTLE}; background-image: none; color: {T1}; border: 1px solid {OUTV};
    border-radius: 12px; box-shadow: none; padding: 7px 12px; caret-color: {MAUVE};
    transition: background-color 140ms ease, border-color 140ms ease; }
.lunar-dialog entry:focus, .lunar-dialog spinbutton:focus { border-color: {MAUVE}; }
.lunar-dialog entry selection, .lunar-dialog spinbutton selection {
    background-color: {PCONT@0.85}; color: {ONPCONT}; }
.lunar-dialog button { background: {S1}; background-image: none; color: {T1}; border: none;
                       border-radius: 14px; box-shadow: none; padding: 7px 16px; text-shadow: none;
                       transition: background-color 140ms ease, color 140ms ease; }
.lunar-dialog button:hover { background: {S2}; }
.lunar-dialog button:disabled { color: {T1@0.35}; background: {S0@0.55}; }
.lunar-dialog button.suggested-action { background: {MAUVE}; color: {ONP}; font-weight: 600; }
.lunar-dialog button.suggested-action:hover { background: {LAV}; }
.lunar-dialog button.suggested-action:disabled { background: {MAUVE@0.35}; color: {ONP@0.6}; }
.lunar-dialog button.destructive-action { background: {RED}; color: {CRUST}; }
.lunar-dialog button.titlebutton { background: transparent; padding: 4px; border-radius: 99px; }
.lunar-dialog check, .lunar-dialog radio { background: {S0}; background-image: none;
                                           border: 1px solid {OUTV}; color: {ONP}; box-shadow: none; }
.lunar-dialog check:checked, .lunar-dialog radio:checked { background: {MAUVE}; background-image: none;
                                                           border-color: {MAUVE}; color: {ONP}; }
.lunar-dialog combobox button, .lunar-dialog combobox { color: {T1}; }
.lunar-dialog scrolledwindow { border: 1px solid {OUTV@0.50}; border-radius: 12px; }
.lunar-dialog treeview.view { background: {MANTLE}; color: {T1}; font-family: '{UI}'; }
.lunar-dialog treeview.view:selected { background: {PCONT@0.75}; color: {ONPCONT}; }
.lunar-dialog treeview.view header button { background: {S0}; border-radius: 0; color: {T2}; }
.lunar-dialog separator { background: {OUTV@0.42}; min-height: 1px; }
.lunar-dialog progressbar trough { background: {S0}; min-height: 6px; border-radius: 99px; }
.lunar-dialog progressbar progress { background: {MAUVE}; min-height: 6px; border-radius: 99px; }
.lunar-dialog notebook > header { background: {MANTLE}; }
.lunar-dialog frame > border { border-color: {OUTV@0.42}; }
"#;

pub fn css() -> String {
    let lookup = |name: &str| -> Option<String> {
        Some(match name {
            "CRUST" => CRUST.hex(),
            "MANTLE" => MANTLE.hex(),
            "BASE" => BASE.hex(),
            "S0" => SURFACE0.hex(),
            "S1" => SURFACE1.hex(),
            "S2" => SURFACE2.hex(),
            "MAUVE" => MAUVE.hex(),
            "LAV" => LAVENDER.hex(),
            "RED" => RED_.hex(),
            "T1" => T1.hex(),
            "T2" => T2.hex(),
            "T3" => T3.hex(),
            "MENU" => MENU.hex(),
            "PCONT" => PRIMARY_CONT.hex(),
            "ONPCONT" => ON_PRIMARY_CONT.hex(),
            "ONP" => ON_PRIMARY.hex(),
            "OUTV" => OUTLINE_VAR.hex(),
            "UI" => UI.to_string(),
            "MONO" => MONO.to_string(),
            _ => return None,
        })
    };
    let col = |name: &str| -> Option<Col> {
        Some(match name {
            "CRUST" => CRUST,
            "MANTLE" => MANTLE,
            "BASE" => BASE,
            "S0" => SURFACE0,
            "S1" => SURFACE1,
            "S2" => SURFACE2,
            "MAUVE" => MAUVE,
            "LAV" => LAVENDER,
            "RED" => RED_,
            "T1" => T1,
            "T2" => T2,
            "T3" => T3,
            "MENU" => MENU,
            "PCONT" => PRIMARY_CONT,
            "ONPCONT" => ON_PRIMARY_CONT,
            "ONP" => ON_PRIMARY,
            "OUTV" => OUTLINE_VAR,
            _ => return None,
        })
    };
    let mut out = String::with_capacity(CSS_TPL.len() + 2048);
    let mut rest = CSS_TPL;
    while let Some(i) = rest.find('{') {
        let tail = &rest[i + 1..];
        let end = tail.find('}');
        let slot = end.map(|e| &tail[..e]).filter(|s| {
            !s.is_empty() && s.chars().all(|c| c.is_ascii_uppercase() || c.is_ascii_digit() || c == '@' || c == '.')
        });
        match slot {
            Some(s) => {
                out.push_str(&rest[..i]);
                let (name, alpha) = match s.split_once('@') {
                    Some((n, a)) => (n, Some(a)),
                    None => (s, None),
                };
                match (alpha, col(name)) {
                    (Some(a), Some(c)) => {
                        let (r, g, b) = c.rgb();
                        out.push_str(&format!(
                            "rgba({},{},{},{})",
                            (r * 255.0).round(),
                            (g * 255.0).round(),
                            (b * 255.0).round(),
                            a
                        ));
                    }
                    _ => out.push_str(&lookup(name).unwrap_or_default()),
                }
                rest = &tail[s.len() + 1..];
            }
            None => {
                out.push_str(&rest[..=i]);
                rest = tail;
            }
        }
    }
    out.push_str(rest);
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn dark_low_chroma_palette_has_elevation_and_contrast() {
        let json = r##"{
            "background": "#121314",
            "surface": "#121314",
            "surface_container_lowest": "#0d0e0f",
            "surface_container_low": "#1b1c1c",
            "surface_container": "#1f2020",
            "surface_container_high": "#292a2b",
            "surface_container_highest": "#343535",
            "on_surface": "#e4e2e3",
            "on_surface_variant": "#c7c6c7",
            "outline": "#919091",
            "outline_variant": "#464747",
            "primary": "#bbc9d2",
            "primary_container": "#3b4950",
            "primary_fixed": "#d6e5ee",
            "on_primary": "#253239",
            "on_primary_container": "#d6e5ee",
            "tertiary": "#b4cad6",
            "error": "#ffb4ab",
            "darkmode": true
        }"##;
        let p = palette_from_json(json);

        // Strictly ascending surface elevation ladder
        assert!(rel_luma(p.crust) < rel_luma(p.mantle));
        assert!(rel_luma(p.mantle) < rel_luma(p.base));
        assert!(rel_luma(p.base) < rel_luma(p.s0));
        assert!(rel_luma(p.s0) < rel_luma(p.s1));
        assert!(rel_luma(p.s1) < rel_luma(p.s2));

        // Address/search pill clearly elevated above header mantle
        assert!(rel_luma(p.s0) - rel_luma(p.mantle) > 0.012);

        // 3D folder tones never chalky white and have healthy chroma
        assert!(rel_luma(p.folder_back) < rel_luma(p.folder_bot));
        assert!(rel_luma(p.folder_bot) < rel_luma(p.folder_top));
        assert!(rel_luma(p.folder_top) < 0.65);
        assert!(rgb_to_hsl(p.folder_bot).1 >= 0.50);

        // WCAG readability targets
        assert!(contrast_ratio(p.t1, p.base) >= 10.0);
        assert!(contrast_ratio(p.on_pcont, p.pcont) >= 6.0);
        assert!(contrast_ratio(p.on_primary, p.primary) >= 6.0);
    }
}

use std::cell::Cell;
use std::process::{Command, Stdio};
use std::rc::Rc;
use std::time::{Duration, Instant};

use gtk4::gdk::{DragAction, FileList};
use gtk4::glib;
use gtk4::prelude::*;
use gtk4::{
    Align, Box as GtkBox, Button, CheckButton, DropTarget, FileDialog, FlowBox, Image, Label,
    Orientation, ProgressBar, Scale, ScrolledWindow, SelectionMode, ToggleButton,
};
use phonelink_core::paths::default_download_dir;
use phonelink_core::{PhoneSnapshot, Request};

use crate::client::rpc_async;

fn clear_box(container: &GtkBox) {
    while let Some(child) = container.first_child() {
        container.remove(&child);
    }
}

fn icon_squircle(icon_name: &str, size: i32, class: &str) -> GtkBox {
    let box_w = GtkBox::new(Orientation::Horizontal, 0);
    box_w.add_css_class(class);
    box_w.set_halign(Align::Center);
    box_w.set_valign(Align::Center);
    box_w.set_hexpand(false);
    box_w.set_vexpand(false);
    let dim = if class == "icon-squircle-sm" {
        34
    } else if class == "icon-squircle-tertiary" {
        44
    } else {
        40
    };
    box_w.set_size_request(dim, dim);
    let img = Image::from_icon_name(icon_name);
    img.set_pixel_size(size);
    img.set_hexpand(true);
    img.set_vexpand(true);
    img.set_halign(Align::Center);
    img.set_valign(Align::Center);
    box_w.append(&img);
    box_w
}

fn battery_icon_name(pct: i32, charging: bool) -> &'static str {
    if charging {
        if pct >= 90 {
            "battery-full-charging-symbolic"
        } else if pct >= 50 {
            "battery-good-charging-symbolic"
        } else if pct >= 20 {
            "battery-low-charging-symbolic"
        } else {
            "battery-caution-charging-symbolic"
        }
    } else if pct >= 90 {
        "battery-full-symbolic"
    } else if pct >= 50 {
        "battery-good-symbolic"
    } else if pct >= 20 {
        "battery-low-symbolic"
    } else {
        "battery-caution-symbolic"
    }
}

fn format_local_clock() -> (String, String) {
    match glib::DateTime::now_local() {
        Ok(now) => {
            let time = now
                .format("%H:%M")
                .map(|s| s.to_string())
                .unwrap_or_else(|_| "--:--".into());
            let date = now
                .format("%a, %-d %b")
                .map(|s| s.to_string())
                .unwrap_or_default();
            (time, date)
        }
        Err(_) => ("--:--".into(), String::new()),
    }
}

// ── Left Stage: Persistent Pixel 10 Frame + Battery + Quick Hardware Controls ──

pub struct PhoneLeftStage {
    pub widget: GtkBox,
    screen_net_label: Label,
    screen_batt_label: Label,
    screen_clock_label: Label,
    screen_date_label: Label,
    screen_pill_label: Label,
    vitals_name: Label,
    vitals_status: Label,
    battery_section: GtkBox,
    battery_icon: Image,
    battery_label: Label,
    battery_pct_label: Label,
    battery_bar: ProgressBar,
    attention_btn: Button,
}

impl PhoneLeftStage {
    pub fn new(toast_cb: Rc<dyn Fn(String)>, on_nav: Rc<dyn Fn(&str)>) -> Rc<Self> {
        let stage = GtkBox::new(Orientation::Vertical, 14);
        stage.add_css_class("left-stage");
        stage.set_size_request(288, -1);
        stage.set_hexpand(false);
        stage.set_vexpand(true);

        let top_spacer = GtkBox::new(Orientation::Vertical, 0);
        top_spacer.set_vexpand(true);
        stage.append(&top_spacer);

        // Realistic Pixel 10 hardware frame
        let bezel = GtkBox::new(Orientation::Vertical, 0);
        bezel.add_css_class("pixel-bezel-outer");
        bezel.set_halign(Align::Center);
        bezel.set_hexpand(false);
        bezel.set_vexpand(false);

        let screen = GtkBox::new(Orientation::Vertical, 0);
        screen.add_css_class("pixel-screen");
        screen.set_size_request(196, 356);

        // Status bar row inside phone screen
        let sbar = GtkBox::new(Orientation::Horizontal, 4);
        sbar.set_margin_top(11);
        sbar.set_margin_start(14);
        sbar.set_margin_end(14);

        let screen_net_label = Label::new(Some("Wi-Fi"));
        screen_net_label.add_css_class("pixel-status-text");
        screen_net_label.set_halign(Align::Start);
        screen_net_label.set_hexpand(true);
        screen_net_label.set_ellipsize(gtk4::pango::EllipsizeMode::End);
        screen_net_label.set_max_width_chars(9);

        let cam_dot = GtkBox::new(Orientation::Horizontal, 0);
        cam_dot.add_css_class("pixel-camera-dot");
        cam_dot.set_halign(Align::Center);
        cam_dot.set_valign(Align::Center);
        cam_dot.set_size_request(11, 11);

        let screen_batt_label = Label::new(Some("—"));
        screen_batt_label.add_css_class("pixel-status-text");
        screen_batt_label.set_halign(Align::End);
        screen_batt_label.set_hexpand(true);

        sbar.append(&screen_net_label);
        sbar.append(&cam_dot);
        sbar.append(&screen_batt_label);
        screen.append(&sbar);

        // Center lock-screen clock & date
        let clock_box = GtkBox::new(Orientation::Vertical, 2);
        clock_box.set_vexpand(true);
        clock_box.set_valign(Align::Center);
        clock_box.set_halign(Align::Center);

        let (init_time, init_date) = format_local_clock();
        let screen_clock_label = Label::new(Some(&init_time));
        screen_clock_label.add_css_class("pixel-lock-clock");
        screen_clock_label.set_halign(Align::Center);

        let screen_date_label = Label::new(Some(&init_date));
        screen_date_label.add_css_class("pixel-lock-date");
        screen_date_label.set_halign(Align::Center);

        clock_box.append(&screen_clock_label);
        clock_box.append(&screen_date_label);
        screen.append(&clock_box);

        // Bottom pill inside phone screen (Now playing or Ready status)
        let pill_wrap = GtkBox::new(Orientation::Horizontal, 0);
        pill_wrap.add_css_class("pixel-screen-pill");
        pill_wrap.set_halign(Align::Center);
        pill_wrap.set_margin_bottom(18);
        pill_wrap.set_margin_start(12);
        pill_wrap.set_margin_end(12);

        let screen_pill_label = Label::new(Some("● Ready"));
        screen_pill_label.set_ellipsize(gtk4::pango::EllipsizeMode::End);
        screen_pill_label.set_max_width_chars(20);
        pill_wrap.append(&screen_pill_label);
        screen.append(&pill_wrap);

        bezel.append(&screen);
        stage.append(&bezel);

        // Device Identity
        let id_box = GtkBox::new(Orientation::Vertical, 2);
        id_box.set_halign(Align::Center);

        let vitals_name = Label::new(Some("Pixel 10"));
        vitals_name.add_css_class("hero-title");
        vitals_name.set_halign(Align::Center);
        vitals_name.set_ellipsize(gtk4::pango::EllipsizeMode::End);
        vitals_name.set_max_width_chars(24);

        let vitals_status = Label::new(Some("Syncing with Google…"));
        vitals_status.add_css_class("muted-text");
        vitals_status.set_halign(Align::Center);
        vitals_status.set_ellipsize(gtk4::pango::EllipsizeMode::End);
        vitals_status.set_max_width_chars(30);

        id_box.append(&vitals_name);
        id_box.append(&vitals_status);
        stage.append(&id_box);

        // Explicit Battery Card
        let batt_card = GtkBox::new(Orientation::Vertical, 8);
        batt_card.add_css_class("compact-card");

        let battery_section = GtkBox::new(Orientation::Vertical, 7);
        let batt_hdr = GtkBox::new(Orientation::Horizontal, 8);
        let battery_icon = Image::from_icon_name("battery-full-symbolic");
        battery_icon.set_pixel_size(16);
        battery_icon.set_valign(Align::Center);

        let battery_label = Label::new(Some("Battery"));
        battery_label.add_css_class("tile-title");
        battery_label.set_halign(Align::Start);
        battery_label.set_hexpand(true);
        battery_label.set_ellipsize(gtk4::pango::EllipsizeMode::End);

        let battery_pct_label = Label::new(Some("Syncing…"));
        battery_pct_label.add_css_class("status-chip-offline");
        battery_pct_label.set_valign(Align::Center);

        batt_hdr.append(&battery_icon);
        batt_hdr.append(&battery_label);
        batt_hdr.append(&battery_pct_label);
        battery_section.append(&batt_hdr);

        let battery_bar = ProgressBar::new();
        battery_bar.set_visible(false);
        battery_section.append(&battery_bar);
        batt_card.append(&battery_section);

        let attention_btn = Button::with_label("Enable battery →");
        attention_btn.add_css_class("m3-tonal-btn");
        attention_btn.add_css_class("compact-btn");
        attention_btn.set_halign(Align::Fill);
        attention_btn.set_visible(false);
        let nav_attn = on_nav.clone();
        attention_btn.connect_clicked(move |_| nav_attn("find"));
        batt_card.append(&attention_btn);

        stage.append(&batt_card);

        // Quick Hardware Actions Row
        let actions = GtkBox::new(Orientation::Horizontal, 8);
        actions.set_halign(Align::Center);
        actions.set_homogeneous(false);

        let ring_btn = Button::with_label("Ring");
        ring_btn.add_css_class("m3-primary-btn");
        ring_btn.add_css_class("compact-btn");
        let toast_ring = toast_cb.clone();
        ring_btn.connect_clicked(move |_| {
            let t = toast_ring.clone();
            rpc_async(Request::RingPhone, move |r| {
                if let Some(m) = r.message.or(r.error) {
                    t(m);
                }
            });
        });

        let locate_btn = Button::with_label("Locate");
        locate_btn.add_css_class("m3-tonal-btn");
        locate_btn.add_css_class("compact-btn");
        let nav_loc = on_nav;
        locate_btn.connect_clicked(move |_| nav_loc("find"));

        let mirror_btn = Button::with_label("Mirror");
        mirror_btn.add_css_class("m3-tonal-btn");
        mirror_btn.add_css_class("compact-btn");
        let toast_mirror = toast_cb;
        mirror_btn.connect_clicked(move |_| {
            let t = toast_mirror.clone();
            rpc_async(
                Request::LaunchMirror {
                    turn_screen_off: false,
                    max_fps: 120,
                },
                move |r| {
                    if let Some(m) = r.message.or(r.error) {
                        t(m);
                    }
                },
            );
        });

        actions.append(&ring_btn);
        actions.append(&locate_btn);
        actions.append(&mirror_btn);
        stage.append(&actions);

        let bottom_spacer = GtkBox::new(Orientation::Vertical, 0);
        bottom_spacer.set_vexpand(true);
        stage.append(&bottom_spacer);

        // Update phone lock-screen clock every 15 seconds
        let clk_weak = screen_clock_label.downgrade();
        let date_weak = screen_date_label.downgrade();
        glib::timeout_add_seconds_local(15, move || {
            let (Some(clk), Some(dt)) = (clk_weak.upgrade(), date_weak.upgrade()) else {
                return glib::ControlFlow::Break;
            };
            let (t, d) = format_local_clock();
            clk.set_text(&t);
            dt.set_text(&d);
            glib::ControlFlow::Continue
        });

        Rc::new(Self {
            widget: stage,
            screen_net_label,
            screen_batt_label,
            screen_clock_label,
            screen_date_label,
            screen_pill_label,
            vitals_name,
            vitals_status,
            battery_section,
            battery_icon,
            battery_label,
            battery_pct_label,
            battery_bar,
            attention_btn,
        })
    }

    pub fn update(&self, snap: &PhoneSnapshot) {
        let (t, d) = format_local_clock();
        self.screen_clock_label.set_text(&t);
        self.screen_date_label.set_text(&d);

        let name = if snap.device_name.trim().is_empty() {
            "Pixel 10"
        } else {
            snap.device_name.as_str()
        };
        self.vitals_name.set_text(name);

        let ssid_opt = snap.wifi_ssid.as_deref().filter(|s| !s.trim().is_empty());
        self.screen_net_label
            .set_text(ssid_opt.unwrap_or(if snap.transport.adb_connected {
                "ADB"
            } else {
                "Wi-Fi"
            }));

        let mut parts: Vec<String> = Vec::new();
        if let Some(ssid) = ssid_opt {
            parts.push(format!("Wi-Fi · {ssid}"));
        }
        if !snap.phone_status_text.trim().is_empty() {
            parts.push(snap.phone_status_text.trim().to_string());
        } else if snap.messages_connected {
            parts.push("Messages connected".into());
        }
        let status = if !parts.is_empty() {
            parts.join(" · ")
        } else if snap.find_needs_attention {
            "Open Find Phone to enable battery".into()
        } else {
            "Syncing with Google…".into()
        };
        self.vitals_status.set_text(&status);

        // Phone screen bottom pill: now playing when active, else ready/network state
        if snap.media.playing && !snap.media.title.trim().is_empty() {
            self.screen_pill_label
                .set_text(&format!("♫ {}", snap.media.title.trim()));
        } else if let Some(ssid) = ssid_opt {
            self.screen_pill_label.set_text(&format!("● {ssid}"));
        } else if snap.quick_share.active {
            self.screen_pill_label.set_text("● Ready");
        } else {
            self.screen_pill_label.set_text("Offline");
        }

        // Battery indicators
        if snap.battery >= 0 {
            let pct = snap.battery.clamp(0, 100);
            self.screen_batt_label.set_text(&if snap.charging {
                format!("⚡{pct}%")
            } else {
                format!("{pct}%")
            });
            self.battery_section.set_visible(true);
            self.battery_icon
                .set_icon_name(Some(battery_icon_name(pct, snap.charging)));
            self.battery_label.set_text(if snap.charging {
                "Battery · Charging"
            } else {
                "Battery"
            });
            self.battery_pct_label.set_text(&format!("{pct}%"));
            self.battery_pct_label
                .remove_css_class("status-chip-offline");
            self.battery_pct_label.add_css_class("status-chip-online");
            self.battery_bar.set_fraction(pct as f64 / 100.0);
            self.battery_bar.set_visible(true);
            if pct < 20 && !snap.charging {
                self.battery_bar.add_css_class("battery-low");
            } else {
                self.battery_bar.remove_css_class("battery-low");
            }
            self.attention_btn.set_visible(false);
        } else {
            self.screen_batt_label.set_text("—");
            self.battery_section
                .set_visible(!snap.find_needs_attention);
            self.battery_icon
                .set_icon_name(Some("battery-missing-symbolic"));
            self.battery_label.set_text("Battery");
            self.battery_pct_label.set_text("Syncing…");
            self.battery_pct_label
                .remove_css_class("status-chip-online");
            self.battery_pct_label.add_css_class("status-chip-offline");
            self.battery_bar.remove_css_class("battery-low");
            self.battery_bar.set_visible(false);
            self.attention_btn.set_visible(snap.find_needs_attention);
        }
    }
}

// ── Right Pane Home View: Featured Media Player + Balanced 2-Column Dashboard ──

pub struct QuickShareHubView {
    pub widget: ScrolledWindow,
    media_title: Label,
    media_artist: Label,
    media_play_btn: Button,
    media_volume: Scale,
    volume_touched: Rc<Cell<Option<Instant>>>,
    recent_card: GtkBox,
    recent_container: GtkBox,
    qs_status_chip: Label,
    qs_adv_label: Label,
    vis_buttons: Vec<(String, ToggleButton)>,
    auto_accept_cb: CheckButton,
    updating_controls: Rc<std::cell::Cell<bool>>,
    active_transfer_card: GtkBox,
    peers_container: GtkBox,
    history_container: GtkBox,
    notif_container: GtkBox,
    on_nav: Rc<dyn Fn(&str)>,
    toast_cb: Rc<dyn Fn(String)>,
}

impl QuickShareHubView {
    pub fn new(toast_cb: Rc<dyn Fn(String)>, on_nav: Rc<dyn Fn(&str)>) -> Rc<Self> {
        let root = GtkBox::new(Orientation::Vertical, 14);
        root.set_margin_top(18);
        root.set_margin_bottom(20);
        root.set_margin_start(20);
        root.set_margin_end(20);
        root.set_hexpand(true);

        // ── Featured Top Card: Media Player ──
        let media = GtkBox::new(Orientation::Horizontal, 14);
        media.add_css_class("m3-card-elevated");
        media.set_hexpand(true);
        media.append(&icon_squircle(
            "audio-x-generic-symbolic",
            20,
            "icon-squircle-tertiary",
        ));

        let m_col = GtkBox::new(Orientation::Vertical, 2);
        m_col.set_hexpand(true);
        m_col.set_valign(Align::Center);
        let media_title = Label::new(Some("Media Player"));
        media_title.add_css_class("tile-title");
        media_title.set_halign(Align::Start);
        media_title.set_ellipsize(gtk4::pango::EllipsizeMode::End);
        let media_artist = Label::new(Some("Nothing playing"));
        media_artist.add_css_class("muted-text");
        media_artist.set_halign(Align::Start);
        media_artist.set_ellipsize(gtk4::pango::EllipsizeMode::End);
        m_col.append(&media_title);
        m_col.append(&media_artist);
        media.append(&m_col);

        let send_media = |action: &'static str| {
            let t = toast_cb.clone();
            move |_: &Button| {
                let t2 = t.clone();
                rpc_async(
                    Request::MediaControl {
                        action: action.to_string(),
                        volume: None,
                    },
                    move |r| {
                        if !r.ok {
                            if let Some(e) = r.error {
                                t2(e);
                            }
                        }
                    },
                );
            }
        };
        let prev_btn = Button::from_icon_name("media-skip-backward-symbolic");
        prev_btn.add_css_class("dock-icon-btn");
        prev_btn.set_valign(Align::Center);
        prev_btn.connect_clicked(send_media("prev"));
        let media_play_btn = Button::from_icon_name("media-playback-start-symbolic");
        media_play_btn.add_css_class("m3-play-circle");
        media_play_btn.set_valign(Align::Center);
        media_play_btn.connect_clicked(send_media("play-pause"));
        let next_btn = Button::from_icon_name("media-skip-forward-symbolic");
        next_btn.add_css_class("dock-icon-btn");
        next_btn.set_valign(Align::Center);
        next_btn.connect_clicked(send_media("next"));
        media.append(&prev_btn);
        media.append(&media_play_btn);
        media.append(&next_btn);

        let vol_icon = Image::from_icon_name("audio-volume-high-symbolic");
        vol_icon.set_valign(Align::Center);
        media.append(&vol_icon);
        let media_volume = Scale::with_range(Orientation::Horizontal, 0.0, 100.0, 1.0);
        media_volume.set_draw_value(false);
        media_volume.set_size_request(115, -1);
        media_volume.set_valign(Align::Center);
        media_volume.set_value(100.0);
        let volume_touched: Rc<Cell<Option<Instant>>> = Rc::new(Cell::new(None));
        let pending_vol: Rc<Cell<Option<i32>>> = Rc::new(Cell::new(None));
        let vol_scheduled = Rc::new(Cell::new(false));
        let touched_cb = volume_touched.clone();
        media_volume.connect_change_value(move |_, _, value| {
            touched_cb.set(Some(Instant::now()));
            pending_vol.set(Some(value.round().clamp(0.0, 100.0) as i32));
            if !vol_scheduled.get() {
                vol_scheduled.set(true);
                let pv = pending_vol.clone();
                let sch = vol_scheduled.clone();
                glib::timeout_add_local_once(Duration::from_millis(120), move || {
                    sch.set(false);
                    if let Some(v) = pv.take() {
                        rpc_async(
                            Request::MediaControl {
                                action: "volume".into(),
                                volume: Some(v),
                            },
                            |_| {},
                        );
                    }
                });
            }
            glib::Propagation::Proceed
        });
        media.append(&media_volume);
        root.append(&media);

        // ── Dynamic Active Transfer Card ──
        let active_transfer_card = GtkBox::new(Orientation::Vertical, 10);
        active_transfer_card.add_css_class("callout-ready");
        active_transfer_card.set_visible(false);
        root.append(&active_transfer_card);

        // ── Two-Column Balanced Grid ──
        let columns = GtkBox::new(Orientation::Horizontal, 14);
        columns.set_homogeneous(true);
        columns.set_hexpand(true);
        columns.set_vexpand(true);

        // Column A: Quick Share + Nearby Devices + Recent Transfers
        let col_a = GtkBox::new(Orientation::Vertical, 12);
        col_a.set_hexpand(true);

        let qs_card = GtkBox::new(Orientation::Vertical, 11);
        qs_card.add_css_class("compact-card");

        let h_top = GtkBox::new(Orientation::Horizontal, 10);
        h_top.append(&icon_squircle("emblem-shared-symbolic", 18, "icon-squircle-sm"));
        let h_col = GtkBox::new(Orientation::Vertical, 1);
        h_col.set_hexpand(true);
        let h_title = Label::new(Some("Quick Share"));
        h_title.add_css_class("section-title");
        h_title.set_halign(Align::Start);
        let qs_adv_label = Label::new(Some("Starting Quick Share…"));
        qs_adv_label.add_css_class("muted-text");
        qs_adv_label.set_halign(Align::Start);
        qs_adv_label.set_ellipsize(gtk4::pango::EllipsizeMode::End);
        h_col.append(&h_title);
        h_col.append(&qs_adv_label);
        h_top.append(&h_col);

        let qs_status_chip = Label::new(Some("Starting…"));
        qs_status_chip.add_css_class("status-chip-offline");
        qs_status_chip.set_valign(Align::Center);
        h_top.append(&qs_status_chip);
        qs_card.append(&h_top);

        let vis_capsule = GtkBox::new(Orientation::Horizontal, 3);
        vis_capsule.add_css_class("nav-capsule");
        vis_capsule.set_homogeneous(true);

        let updating_controls = Rc::new(std::cell::Cell::new(false));
        let mut vis_buttons = Vec::new();
        let mut group_head: Option<ToggleButton> = None;
        for (id, label) in [
            ("visible", "Visible"),
            ("temporarily", "1 min"),
            ("hidden", "Hidden"),
        ] {
            let b = ToggleButton::with_label(label);
            b.add_css_class("pill-nav-btn");
            if let Some(ref head) = group_head {
                b.set_group(Some(head));
            } else {
                b.set_active(true);
                group_head = Some(b.clone());
            }
            let vis_id = id.to_string();
            let guard = updating_controls.clone();
            let toast = toast_cb.clone();
            b.connect_toggled(move |tb| {
                if tb.is_active() && !guard.get() {
                    let t = toast.clone();
                    rpc_async(
                        Request::QuickShareSetVisibility {
                            visibility: vis_id.clone(),
                        },
                        move |resp| {
                            if !resp.ok {
                                t(resp
                                    .error
                                    .unwrap_or_else(|| "Could not update visibility".into()));
                            }
                        },
                    );
                }
            });
            vis_capsule.append(&b);
            vis_buttons.push((id.to_string(), b));
        }
        qs_card.append(&vis_capsule);

        let ctrl_row = GtkBox::new(Orientation::Horizontal, 8);
        let auto_accept_cb = CheckButton::with_label("Auto-accept");
        auto_accept_cb.set_hexpand(true);
        let guard_aa = updating_controls.clone();
        let toast_aa = toast_cb.clone();
        auto_accept_cb.connect_toggled(move |cb| {
            if !guard_aa.get() {
                let t = toast_aa.clone();
                rpc_async(
                    Request::QuickShareSetAutoAccept {
                        enabled: cb.is_active(),
                    },
                    move |resp| {
                        if let Some(m) = resp.message.or(resp.error) {
                            t(m);
                        }
                    },
                );
            }
        });

        let scan_btn = Button::with_label("Scan");
        scan_btn.add_css_class("m3-tonal-btn");
        scan_btn.add_css_class("compact-btn");
        let toast_scan = toast_cb.clone();
        scan_btn.connect_clicked(move |_| {
            let t = toast_scan.clone();
            rpc_async(Request::QuickShareScan, move |r| {
                t(r.message
                    .or(r.error)
                    .unwrap_or_else(|| "Scanning for nearby devices…".into()));
            });
        });

        let open_dl_btn = Button::with_label("Downloads");
        open_dl_btn.add_css_class("m3-tonal-btn");
        open_dl_btn.add_css_class("compact-btn");
        open_dl_btn.connect_clicked(|_| {
            let dir = default_download_dir();
            let _ = std::fs::create_dir_all(&dir);
            let _ = Command::new("xdg-open")
                .arg(dir)
                .stdin(Stdio::null())
                .stdout(Stdio::null())
                .stderr(Stdio::null())
                .spawn();
        });

        ctrl_row.append(&auto_accept_cb);
        ctrl_row.append(&scan_btn);
        ctrl_row.append(&open_dl_btn);
        qs_card.append(&ctrl_row);

        let div = GtkBox::new(Orientation::Horizontal, 0);
        div.add_css_class("pixel-divider");
        qs_card.append(&div);

        let peers_hdr = Label::new(Some("Nearby Devices"));
        peers_hdr.add_css_class("tile-title");
        peers_hdr.set_halign(Align::Start);
        qs_card.append(&peers_hdr);

        let peers_container = GtkBox::new(Orientation::Vertical, 8);
        qs_card.append(&peers_container);
        col_a.append(&qs_card);

        // Recent Transfers Card
        let hist_card = GtkBox::new(Orientation::Vertical, 9);
        hist_card.add_css_class("compact-card");
        let hist_hdr = Label::new(Some("Recent Transfers"));
        hist_hdr.add_css_class("section-title");
        hist_hdr.set_halign(Align::Start);
        hist_card.append(&hist_hdr);
        let history_container = GtkBox::new(Orientation::Vertical, 7);
        hist_card.append(&history_container);
        col_a.append(&hist_card);

        columns.append(&col_a);

        // Column B: Google Apps (2x2) + Recent Messages + Recent Notifications
        let col_b = GtkBox::new(Orientation::Vertical, 12);
        col_b.set_hexpand(true);

        let apps_card = GtkBox::new(Orientation::Vertical, 10);
        apps_card.add_css_class("compact-card");
        let eco_hdr = Label::new(Some("Google Apps"));
        eco_hdr.add_css_class("section-title");
        eco_hdr.set_halign(Align::Start);
        apps_card.append(&eco_hdr);

        let grid = FlowBox::new();
        grid.set_selection_mode(SelectionMode::None);
        grid.set_max_children_per_line(2);
        grid.set_min_children_per_line(2);
        grid.set_row_spacing(8);
        grid.set_column_spacing(8);
        grid.set_homogeneous(true);

        for (title, sub, icon, target_tab) in [
            ("Messages", "Texts & RCS", "mail-message-new-symbolic", "messages"),
            ("Photos", "Cloud library", "camera-photo-symbolic", "photos"),
            ("Find Phone", "Ring & locate", "mark-location-symbolic", "find"),
            ("Contacts", "Google Contacts", "avatar-default-symbolic", "contacts"),
        ] {
            let btn = Button::new();
            btn.add_css_class("m3-app-tile-compact");
            let row = GtkBox::new(Orientation::Horizontal, 9);
            row.set_valign(Align::Center);
            row.set_halign(Align::Fill);
            row.append(&icon_squircle(icon, 16, "icon-squircle-sm"));
            let col = GtkBox::new(Orientation::Vertical, 1);
            col.set_valign(Align::Center);
            col.set_hexpand(true);
            let t = Label::new(Some(title));
            t.add_css_class("tile-title");
            t.set_halign(Align::Start);
            t.set_ellipsize(gtk4::pango::EllipsizeMode::End);
            let s = Label::new(Some(sub));
            s.add_css_class("muted-text");
            s.set_halign(Align::Start);
            s.set_ellipsize(gtk4::pango::EllipsizeMode::End);
            col.append(&t);
            col.append(&s);
            row.append(&col);
            btn.set_child(Some(&row));

            let nav = on_nav.clone();
            let tid = target_tab.to_string();
            btn.connect_clicked(move |_| nav(&tid));
            grid.insert(&btn, -1);
        }
        apps_card.append(&grid);
        col_b.append(&apps_card);

        // Recent Messages Card
        let recent_card = GtkBox::new(Orientation::Vertical, 8);
        recent_card.add_css_class("compact-card");
        recent_card.set_visible(false);
        let rc_hdr = GtkBox::new(Orientation::Horizontal, 8);
        let rc_title = Label::new(Some("Recent Messages"));
        rc_title.add_css_class("section-title");
        rc_title.set_halign(Align::Start);
        rc_title.set_hexpand(true);
        let rc_open = Button::with_label("Open");
        rc_open.add_css_class("m3-tonal-btn");
        rc_open.add_css_class("compact-btn");
        let nav_rc = on_nav.clone();
        rc_open.connect_clicked(move |_| nav_rc("messages"));
        rc_hdr.append(&rc_title);
        rc_hdr.append(&rc_open);
        recent_card.append(&rc_hdr);
        let recent_container = GtkBox::new(Orientation::Vertical, 6);
        recent_card.append(&recent_container);
        col_b.append(&recent_card);

        // Recent Notifications Card
        let notif_card = GtkBox::new(Orientation::Vertical, 9);
        notif_card.add_css_class("compact-card");
        let n_hdr = Label::new(Some("Recent Notifications"));
        n_hdr.add_css_class("section-title");
        n_hdr.set_halign(Align::Start);
        notif_card.append(&n_hdr);
        let notif_container = GtkBox::new(Orientation::Vertical, 7);
        notif_card.append(&notif_container);
        col_b.append(&notif_card);

        columns.append(&col_b);
        root.append(&columns);

        let sw = ScrolledWindow::new();
        sw.set_vexpand(true);
        sw.set_hexpand(true);
        sw.set_policy(gtk4::PolicyType::Never, gtk4::PolicyType::Automatic);
        sw.set_child(Some(&root));

        Rc::new(Self {
            widget: sw,
            media_title,
            media_artist,
            media_play_btn,
            media_volume,
            volume_touched,
            recent_card,
            recent_container,
            qs_status_chip,
            qs_adv_label,
            vis_buttons,
            auto_accept_cb,
            updating_controls,
            active_transfer_card,
            peers_container,
            history_container,
            notif_container,
            on_nav,
            toast_cb,
        })
    }

    fn update_media_and_messages(&self, snap: &PhoneSnapshot) {
        let m = &snap.media;
        let has_title = !m.title.trim().is_empty();
        self.media_title
            .set_text(if has_title { m.title.trim() } else { "Media Player" });
        let subtitle = match (m.artist.trim().is_empty(), m.app.trim().is_empty()) {
            (false, false) => format!("{} · {}", m.artist.trim(), m.app.trim()),
            (false, true) => m.artist.trim().to_string(),
            (true, false) if has_title => m.app.trim().to_string(),
            _ => "Nothing playing".to_string(),
        };
        self.media_artist.set_text(&subtitle);
        self.media_play_btn.set_icon_name(if m.playing {
            "media-playback-pause-symbolic"
        } else {
            "media-playback-start-symbolic"
        });
        let recently_touched = self
            .volume_touched
            .get()
            .is_some_and(|t| t.elapsed() < Duration::from_millis(1500));
        if m.volume_pct >= 0 && !recently_touched {
            self.media_volume.set_value(m.volume_pct.clamp(0, 100) as f64);
        }

        // Recent conversations from Google Messages (up to 3)
        clear_box(&self.recent_container);
        if snap.sms_conversations.is_empty() {
            self.recent_card.set_visible(false);
        } else {
            self.recent_card.set_visible(true);
            for c in snap.sms_conversations.iter().take(3) {
                let btn = Button::new();
                btn.add_css_class("m3-app-tile-compact");
                let col = GtkBox::new(Orientation::Vertical, 1);
                col.set_halign(Align::Fill);
                let who = Label::new(Some(&if c.read {
                    c.contact.clone()
                } else {
                    format!("{} •", c.contact)
                }));
                who.add_css_class("tile-title");
                who.set_halign(Align::Start);
                who.set_ellipsize(gtk4::pango::EllipsizeMode::End);
                let body = Label::new(Some(&c.body));
                body.add_css_class("muted-text");
                body.set_halign(Align::Start);
                body.set_ellipsize(gtk4::pango::EllipsizeMode::End);
                col.append(&who);
                col.append(&body);
                btn.set_child(Some(&col));
                let nav = self.on_nav.clone();
                btn.connect_clicked(move |_| nav("messages"));
                self.recent_container.append(&btn);
            }
        }
    }

    pub fn update(&self, snap: &PhoneSnapshot) {
        self.update_media_and_messages(snap);
        let qs = &snap.quick_share;
        if qs.active {
            match qs.visibility.as_str() {
                "hidden" => {
                    self.qs_status_chip.set_text("Hidden");
                    self.qs_status_chip.remove_css_class("status-chip-online");
                    self.qs_status_chip.add_css_class("status-chip-offline");
                    self.qs_adv_label.set_text("Hidden from nearby devices");
                }
                "temporarily" => {
                    self.qs_status_chip.set_text("● 1 min");
                    self.qs_status_chip.remove_css_class("status-chip-offline");
                    self.qs_status_chip.add_css_class("status-chip-online");
                    self.qs_adv_label
                        .set_text(&format!("Visible as \"{}\"", qs.advertised_name));
                }
                _ => {
                    self.qs_status_chip.set_text("● Visible");
                    self.qs_status_chip.remove_css_class("status-chip-offline");
                    self.qs_status_chip.add_css_class("status-chip-online");
                    self.qs_adv_label
                        .set_text(&format!("Visible as \"{}\"", qs.advertised_name));
                }
            }
        } else {
            self.qs_status_chip.set_text("Offline");
            self.qs_status_chip.remove_css_class("status-chip-online");
            self.qs_status_chip.add_css_class("status-chip-offline");
            self.qs_adv_label.set_text("Starting Quick Share…");
        }

        self.updating_controls.set(true);
        for (id, btn) in &self.vis_buttons {
            if *id == qs.visibility && !btn.is_active() {
                btn.set_active(true);
            }
        }
        if self.auto_accept_cb.is_active() != qs.auto_accept {
            self.auto_accept_cb.set_active(qs.auto_accept);
        }
        self.updating_controls.set(false);

        // Active transfer banner
        clear_box(&self.active_transfer_card);
        if let Some(ref tr) = qs.active_transfer {
            self.active_transfer_card.set_visible(true);
            let top = GtkBox::new(Orientation::Horizontal, 12);
            let col = GtkBox::new(Orientation::Vertical, 2);
            col.set_hexpand(true);
            let title = Label::new(Some(&if tr.state == "waiting_consent" {
                format!("Incoming from {}", tr.peer_name)
            } else {
                format!("Transferring with {}…", tr.peer_name)
            }));
            title.add_css_class("section-title");
            title.set_halign(Align::Start);
            title.set_ellipsize(gtk4::pango::EllipsizeMode::End);
            col.append(&title);

            let detail_text = if let Some(ref txt) = tr.text_payload {
                txt.clone()
            } else if !tr.files.is_empty() {
                tr.files.join(", ")
            } else {
                "Preparing transfer…".into()
            };
            let det = Label::new(Some(&detail_text));
            det.set_halign(Align::Start);
            det.set_ellipsize(gtk4::pango::EllipsizeMode::Middle);
            col.append(&det);
            top.append(&col);

            if let Some(ref pin) = tr.pin_code {
                let pin_lbl = Label::new(Some(&format!("PIN {pin}")));
                pin_lbl.add_css_class("pin-badge");
                pin_lbl.set_valign(Align::Center);
                top.append(&pin_lbl);
            }
            self.active_transfer_card.append(&top);

            if tr.state == "waiting_consent" {
                let btns = GtkBox::new(Orientation::Horizontal, 10);
                let accept = Button::with_label("Accept");
                accept.add_css_class("m3-primary-btn");
                let id_a = tr.id.clone();
                let t_a = self.toast_cb.clone();
                accept.connect_clicked(move |_| {
                    let t = t_a.clone();
                    rpc_async(
                        Request::QuickShareRespond {
                            transfer_id: id_a.clone(),
                            accept: true,
                        },
                        move |r| {
                            if let Some(m) = r.message.or(r.error) {
                                t(m);
                            }
                        },
                    );
                });
                let reject = Button::with_label("Decline");
                reject.add_css_class("m3-danger-btn");
                let id_r = tr.id.clone();
                let t_r = self.toast_cb.clone();
                reject.connect_clicked(move |_| {
                    let t = t_r.clone();
                    rpc_async(
                        Request::QuickShareRespond {
                            transfer_id: id_r.clone(),
                            accept: false,
                        },
                        move |r| {
                            if let Some(m) = r.message.or(r.error) {
                                t(m);
                            }
                        },
                    );
                });
                btns.append(&accept);
                btns.append(&reject);
                self.active_transfer_card.append(&btns);
            } else {
                let pb = ProgressBar::new();
                let frac = if tr.total_bytes > 0 {
                    (tr.ack_bytes as f64 / tr.total_bytes as f64).clamp(0.0, 1.0)
                } else {
                    0.35
                };
                pb.set_fraction(frac);
                self.active_transfer_card.append(&pb);

                let cancel = Button::with_label("Cancel");
                cancel.add_css_class("m3-tonal-btn");
                cancel.add_css_class("compact-btn");
                cancel.set_halign(Align::Start);
                let id_c = tr.id.clone();
                cancel.connect_clicked(move |_| {
                    rpc_async(
                        Request::QuickShareCancel {
                            transfer_id: id_c.clone(),
                        },
                        |_| {},
                    );
                });
                self.active_transfer_card.append(&cancel);
            }
        } else {
            self.active_transfer_card.set_visible(false);
        }

        // Nearby peers list
        clear_box(&self.peers_container);
        if qs.peers.is_empty() {
            let empty = GtkBox::new(Orientation::Horizontal, 10);
            empty.add_css_class("callout-idle");
            empty.append(&icon_squircle(
                "network-wireless-symbolic",
                15,
                "icon-squircle-sm",
            ));
            let l = Label::new(Some("Nearby devices appear when unlocked"));
            l.add_css_class("muted-text");
            l.set_halign(Align::Start);
            l.set_ellipsize(gtk4::pango::EllipsizeMode::End);
            empty.append(&l);
            self.peers_container.append(&empty);
        } else {
            for peer in &qs.peers {
                let card = GtkBox::new(Orientation::Horizontal, 10);
                card.add_css_class("callout-idle");
                let icon = match peer.device_type.as_str() {
                    "tablet" | "laptop" => "computer-symbolic",
                    _ => "phone-symbolic",
                };
                card.append(&icon_squircle(icon, 16, "icon-squircle-sm"));

                let col = GtkBox::new(Orientation::Vertical, 1);
                col.set_hexpand(true);
                let name = Label::new(Some(&peer.name));
                name.add_css_class("tile-title");
                name.set_halign(Align::Start);
                name.set_ellipsize(gtk4::pango::EllipsizeMode::End);
                let meta = Label::new(Some("Drop files or Send"));
                meta.add_css_class("muted-text");
                meta.set_halign(Align::Start);
                meta.set_ellipsize(gtk4::pango::EllipsizeMode::End);
                col.append(&name);
                col.append(&meta);
                card.append(&col);

                let send_btn = Button::with_label("Send…");
                send_btn.add_css_class("m3-primary-btn");
                send_btn.add_css_class("compact-btn");
                let peer_id_btn = peer.id.clone();
                let toast_btn = self.toast_cb.clone();
                send_btn.connect_clicked(move |b| {
                    let dialog = FileDialog::builder().title("Send Files").build();
                    let win = b.root().and_then(|r| r.downcast::<gtk4::Window>().ok());
                    let pid = peer_id_btn.clone();
                    let t = toast_btn.clone();
                    dialog.open_multiple(win.as_ref(), gtk4::gio::Cancellable::NONE, move |res| {
                        if let Ok(files) = res {
                            let mut paths = Vec::new();
                            for idx in 0..files.n_items() {
                                if let Some(obj) = files.item(idx) {
                                    if let Ok(f) = obj.downcast::<gtk4::gio::File>() {
                                        if let Some(p) = f.path() {
                                            paths.push(p.to_string_lossy().to_string());
                                        }
                                    }
                                }
                            }
                            if !paths.is_empty() {
                                let ti = t.clone();
                                rpc_async(
                                    Request::QuickShareSendFiles {
                                        peer_id: pid.clone(),
                                        local_paths: paths,
                                    },
                                    move |r| {
                                        ti(r.message
                                            .or(r.error)
                                            .unwrap_or_else(|| "Sending…".into()));
                                    },
                                );
                            }
                        }
                    });
                });
                card.append(&send_btn);

                let drop = DropTarget::new(FileList::static_type(), DragAction::COPY);
                let peer_id_drop = peer.id.clone();
                let toast_drop = self.toast_cb.clone();
                drop.connect_drop(move |_, value, _, _| {
                    if let Ok(list) = value.get::<FileList>() {
                        let paths: Vec<String> = list
                            .files()
                            .into_iter()
                            .filter_map(|f| f.path().map(|p| p.to_string_lossy().to_string()))
                            .collect();
                        if !paths.is_empty() {
                            let t = toast_drop.clone();
                            rpc_async(
                                Request::QuickShareSendFiles {
                                    peer_id: peer_id_drop.clone(),
                                    local_paths: paths,
                                },
                                move |r| {
                                    t(r.message
                                        .or(r.error)
                                        .unwrap_or_else(|| "Sending…".into()));
                                },
                            );
                            return true;
                        }
                    }
                    false
                });
                card.add_controller(drop);
                self.peers_container.append(&card);
            }
        }

        // Transfer history (up to 3)
        clear_box(&self.history_container);
        if qs.history.is_empty() {
            let empty = GtkBox::new(Orientation::Horizontal, 8);
            empty.add_css_class("callout-idle");
            let l = Label::new(Some("No transfers yet"));
            l.add_css_class("muted-text");
            l.set_ellipsize(gtk4::pango::EllipsizeMode::End);
            empty.append(&l);
            self.history_container.append(&empty);
        } else {
            for h in qs.history.iter().take(3) {
                let row = GtkBox::new(Orientation::Horizontal, 10);
                row.add_css_class("callout-idle");
                row.append(&icon_squircle(
                    if h.state == "finished" {
                        "emblem-ok-symbolic"
                    } else {
                        "dialog-warning-symbolic"
                    },
                    14,
                    "icon-squircle-sm",
                ));
                let col = GtkBox::new(Orientation::Vertical, 1);
                col.set_hexpand(true);
                let label = if let Some(ref txt) = h.text_payload {
                    txt.clone()
                } else if !h.files.is_empty() {
                    h.files.join(", ")
                } else {
                    h.state.clone()
                };
                let t_l = Label::new(Some(&label));
                t_l.set_halign(Align::Start);
                t_l.set_ellipsize(gtk4::pango::EllipsizeMode::Middle);
                let sub = Label::new(Some(&format!("{} · {}", h.peer_name, h.state)));
                sub.add_css_class("muted-text");
                sub.set_halign(Align::Start);
                sub.set_ellipsize(gtk4::pango::EllipsizeMode::End);
                col.append(&t_l);
                col.append(&sub);
                row.append(&col);

                let open_b = Button::with_label("Open");
                open_b.add_css_class("m3-tonal-btn");
                open_b.add_css_class("compact-btn");
                let ddir = h.destination_dir.clone();
                open_b.connect_clicked(move |_| {
                    let _ = Command::new("xdg-open").arg(&ddir).spawn();
                });
                row.append(&open_b);
                self.history_container.append(&row);
            }
        }

        // Notifications (up to 4)
        clear_box(&self.notif_container);
        if snap.notifications.is_empty() {
            let empty = GtkBox::new(Orientation::Horizontal, 8);
            empty.add_css_class("callout-idle");
            let l = Label::new(Some("No recent notifications"));
            l.add_css_class("muted-text");
            l.set_ellipsize(gtk4::pango::EllipsizeMode::End);
            empty.append(&l);
            self.notif_container.append(&empty);
        } else {
            for n in snap.notifications.iter().take(4) {
                let row = GtkBox::new(Orientation::Horizontal, 10);
                row.add_css_class("callout-idle");
                let col = GtkBox::new(Orientation::Vertical, 1);
                col.set_hexpand(true);
                let head = Label::new(Some(&format!("{} · {}", n.app_name, n.title)));
                head.add_css_class("tile-title");
                head.set_halign(Align::Start);
                head.set_ellipsize(gtk4::pango::EllipsizeMode::End);
                let body_txt = if n.text.is_empty() {
                    &n.ticker
                } else {
                    &n.text
                };
                let body = Label::new(Some(body_txt));
                body.add_css_class("muted-text");
                body.set_halign(Align::Start);
                body.set_ellipsize(gtk4::pango::EllipsizeMode::End);
                col.append(&head);
                col.append(&body);
                row.append(&col);

                if n.app_name.contains("Messages") {
                    let open_msg = Button::with_label("Open →");
                    open_msg.add_css_class("m3-tonal-btn");
                    open_msg.add_css_class("compact-btn");
                    open_msg.set_valign(Align::Center);
                    let nav = self.on_nav.clone();
                    open_msg.connect_clicked(move |_| nav("messages"));
                    row.append(&open_msg);
                }
                self.notif_container.append(&row);
            }
        }
    }
}

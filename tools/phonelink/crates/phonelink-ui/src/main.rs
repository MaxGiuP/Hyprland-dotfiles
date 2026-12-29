mod client;
mod google_telemetry;
mod google_views;
mod google_web;
mod style_watcher;

use std::cell::{Cell, RefCell};
use std::rc::Rc;
use std::time::Duration;

use adw::prelude::*;
use gtk4::gdk::{Key, ModifierType};
use gtk4::gio::ApplicationFlags;
use gtk4::{
    Align, Box as GtkBox, Button, EventControllerKey, Image, Label, Orientation, Stack,
    StackTransitionType, ToggleButton,
};
use libadwaita as adw;
use phonelink_core::paths::google_web_cookies_path;
use phonelink_core::{PhoneSnapshot, Request, StreamEvent};

use crate::client::{ensure_daemon_running, rpc_async, spawn_event_subscriber};
use crate::google_telemetry::GoogleBridges;
use crate::google_views::{PhoneLeftStage, QuickShareHubView};
use crate::google_web::{GoogleSurfaceView, GoogleWebSession};
use crate::style_watcher::StyleWatcher;

const APP_ID: &str = "io.linmax.phonelink";

#[derive(Clone)]
struct UiController {
    window: adw::ApplicationWindow,
    select_tab: Rc<dyn Fn(&str)>,
    _reload_active: Rc<dyn Fn()>,
}

#[derive(Default)]
struct CliOpts {
    tab: Option<String>,
    smoke_test: bool,
    background: bool,
    quit: bool,
}

fn normalize_tab(raw: &str) -> &'static str {
    match raw.trim().to_ascii_lowercase().as_str() {
        "messages" | "sms" | "rcs" => "messages",
        "photos" | "gallery" => "photos",
        "find" | "ring" | "locate" => "find",
        "contacts" | "calls" | "people" => "contacts",
        _ => "quickshare",
    }
}

fn parse_cli_args(args: &[String]) -> CliOpts {
    let mut opts = CliOpts::default();
    let mut i = 1usize;
    while i < args.len() {
        match args[i].as_str() {
            "--smoke-test" => opts.smoke_test = true,
            "--background" => opts.background = true,
            "--quit" => opts.quit = true,
            "--tab" => {
                if let Some(v) = args.get(i + 1) {
                    opts.tab = Some(normalize_tab(v).to_string());
                    i += 1;
                }
            }
            s if s.starts_with("--tab=") => {
                opts.tab = Some(normalize_tab(&s["--tab=".len()..]).to_string());
            }
            _ => {}
        }
        i += 1;
    }
    opts
}

fn main() {
    ensure_daemon_running();

    let app = adw::Application::builder()
        .application_id(APP_ID)
        .flags(ApplicationFlags::HANDLES_COMMAND_LINE)
        .build();

    let ui_slot: Rc<RefCell<Option<UiController>>> = Rc::new(RefCell::new(None));

    let slot_cmd = ui_slot.clone();
    app.connect_command_line(move |app, cmdline| {
        let args: Vec<String> = cmdline
            .arguments()
            .into_iter()
            .map(|a| a.to_string_lossy().to_string())
            .collect();
        let opts = parse_cli_args(&args);

        if opts.quit {
            app.quit();
            return 0.into();
        }

        let existing = slot_cmd.borrow().clone();
        if let Some(ui) = existing {
            if let Some(ref tab) = opts.tab {
                (ui.select_tab)(tab);
            }
            if !opts.background {
                ui.window.present();
            }
            return 0.into();
        }

        let initial_tab = opts.tab.as_deref().unwrap_or("quickshare");
        let ui = build_window(app, initial_tab, opts.smoke_test, opts.background);
        *slot_cmd.borrow_mut() = Some(ui);
        0.into()
    });

    let slot_act = ui_slot.clone();
    app.connect_activate(move |app| {
        let existing = slot_act.borrow().clone();
        if let Some(ui) = existing {
            ui.window.present();
            return;
        }
        let ui = build_window(app, "quickshare", false, false);
        *slot_act.borrow_mut() = Some(ui);
    });

    app.run();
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

fn status_chip_text(snap: &PhoneSnapshot) -> Option<(Option<&'static str>, String)> {
    if snap.battery >= 0 {
        let pct = snap.battery.clamp(0, 100);
        let net = snap
            .wifi_ssid
            .as_deref()
            .filter(|s| !s.trim().is_empty())
            .map(|s| format!(" · {s}"))
            .unwrap_or_default();
        Some((
            Some(battery_icon_name(pct, snap.charging)),
            format!("Battery {pct}%{net}"),
        ))
    } else if snap.quick_share.active {
        Some((None, "● Ready".into()))
    } else {
        None
    }
}

fn build_window(
    app: &adw::Application,
    initial_tab: &str,
    smoke_test: bool,
    background: bool,
) -> UiController {
    let style_watcher = Rc::new(StyleWatcher::install());

    let window = adw::ApplicationWindow::builder()
        .application(app)
        .title("Phone Link")
        .default_width(1180)
        .default_height(820)
        .build();
    window.set_size_request(720, 560);
    window.add_css_class("phonelink-window");

    // Closing hides to background so battery, music and notifications keep syncing.
    window.connect_close_request(move |win| {
        if smoke_test {
            return gtk4::glib::Propagation::Proceed;
        }
        win.set_visible(false);
        gtk4::glib::Propagation::Stop
    });

    let toast_overlay = adw::ToastOverlay::new();
    let toast_cb: Rc<dyn Fn(String)> = {
        let overlay = toast_overlay.clone();
        Rc::new(move |msg: String| {
            let toast = adw::Toast::new(&msg);
            toast.set_timeout(4);
            overlay.add_toast(toast);
        })
    };

    let outer = GtkBox::new(Orientation::Vertical, 0);

    let header = adw::HeaderBar::new();
    header.add_css_class("phonelink-header");

    let brand = GtkBox::new(Orientation::Horizontal, 10);
    brand.set_valign(Align::Center);
    let brand_icon = GtkBox::new(Orientation::Horizontal, 0);
    brand_icon.add_css_class("icon-squircle-sm");
    brand_icon.set_size_request(32, 32);
    brand_icon.set_hexpand(false);
    brand_icon.set_vexpand(false);
    let bi_img = Image::from_icon_name("phone-symbolic");
    bi_img.set_pixel_size(16);
    bi_img.set_hexpand(true);
    bi_img.set_vexpand(true);
    bi_img.set_halign(Align::Center);
    bi_img.set_valign(Align::Center);
    brand_icon.append(&bi_img);
    let brand_lbl = Label::new(Some("Phone Link"));
    brand_lbl.add_css_class("brand-title");
    let status_chip_box = GtkBox::new(Orientation::Horizontal, 5);
    status_chip_box.add_css_class("status-chip-offline");
    status_chip_box.set_valign(Align::Center);
    status_chip_box.set_visible(false);
    let status_chip_icon = Image::from_icon_name("battery-full-symbolic");
    status_chip_icon.set_pixel_size(13);
    status_chip_icon.set_visible(false);
    let status_chip = Label::new(Some("● Ready"));
    status_chip_box.append(&status_chip_icon);
    status_chip_box.append(&status_chip);
    brand.append(&brand_icon);
    brand.append(&brand_lbl);
    brand.append(&status_chip_box);
    header.pack_start(&brand);

    let nav_capsule = GtkBox::new(Orientation::Horizontal, 3);
    nav_capsule.add_css_class("nav-capsule");
    let tabs = [
        ("quickshare", "Home", "user-home-symbolic"),
        ("messages", "Messages", "mail-message-new-symbolic"),
        ("photos", "Photos", "image-x-generic-symbolic"),
        ("find", "Find Phone", "find-location-symbolic"),
        ("contacts", "Contacts", "avatar-default-symbolic"),
    ];

    let stack = Stack::new();
    stack.set_transition_type(StackTransitionType::Crossfade);
    stack.set_hexpand(true);
    stack.set_vexpand(true);

    let focus_tab_holder: Rc<RefCell<Option<Rc<dyn Fn(&str)>>>> = Rc::new(RefCell::new(None));
    let make_activate_cb = |tab_id: &'static str| -> Rc<dyn Fn()> {
        let holder = focus_tab_holder.clone();
        let win = window.clone();
        Rc::new(move || {
            if let Some(ref f) = *holder.borrow() {
                f(tab_id);
            }
            win.present();
        })
    };

    let google_session = GoogleWebSession::new(toast_cb.clone());
    let messages_web = GoogleSurfaceView::new(
        &google_session,
        "Google Messages",
        "Messages",
        "mail-message-new-symbolic",
        "https://messages.google.com/web",
        make_activate_cb("messages"),
    );
    let photos_web = GoogleSurfaceView::new(
        &google_session,
        "Google Photos",
        "Photos",
        "camera-photo-symbolic",
        "https://photos.google.com",
        make_activate_cb("photos"),
    );
    let find_web = GoogleSurfaceView::new(
        &google_session,
        "Google Find Hub",
        "Find Phone",
        "mark-location-symbolic",
        "https://www.google.com/android/find",
        make_activate_cb("find"),
    );
    let contacts_web = GoogleSurfaceView::new(
        &google_session,
        "Google Contacts",
        "Contacts",
        "avatar-default-symbolic",
        "https://contacts.google.com",
        make_activate_cb("contacts"),
    );

    let mut pill_buttons: Vec<(String, ToggleButton)> = Vec::new();
    let mut nav_labels: Vec<Label> = Vec::new();
    let mut group_head: Option<ToggleButton> = None;
    for (id, label, icon_name) in tabs {
        let btn = ToggleButton::new();
        let inner = GtkBox::new(Orientation::Horizontal, 6);
        inner.set_halign(Align::Center);
        inner.set_valign(Align::Center);
        let icon = Image::from_icon_name(icon_name);
        icon.set_pixel_size(16);
        let lbl = Label::new(Some(label));
        inner.append(&icon);
        inner.append(&lbl);
        btn.set_child(Some(&inner));
        btn.set_tooltip_text(Some(label));
        btn.add_css_class("pill-nav-btn");
        nav_labels.push(lbl);
        if let Some(ref head) = group_head {
            btn.set_group(Some(head));
        } else {
            group_head = Some(btn.clone());
        }
        let st = stack.clone();
        let tab_id = id.to_string();
        let m_w = messages_web.clone();
        let p_w = photos_web.clone();
        let f_w = find_web.clone();
        let c_w = contacts_web.clone();
        btn.connect_toggled(move |b| {
            if b.is_active() {
                st.set_visible_child_name(&tab_id);
                if !smoke_test {
                    match tab_id.as_str() {
                        "messages" => m_w.ensure_loaded(),
                        "photos" => p_w.ensure_loaded(),
                        "find" => f_w.ensure_loaded(),
                        "contacts" => c_w.ensure_loaded(),
                        _ => {}
                    }
                }
            }
        });
        nav_capsule.append(&btn);
        pill_buttons.push((id.to_string(), btn));
    }
    header.set_title_widget(Some(&nav_capsule));

    let pill_map: Rc<Vec<(String, ToggleButton)>> = Rc::new(pill_buttons);
    let pm_nav = pill_map.clone();
    let on_nav: Rc<dyn Fn(&str)> = Rc::new(move |target: &str| {
        let norm = normalize_tab(target);
        if let Some((_, b)) = pm_nav.iter().find(|(id, _)| id == norm) {
            b.set_active(true);
        }
    });
    *focus_tab_holder.borrow_mut() = Some(on_nav.clone());

    let reload_active: Rc<dyn Fn()> = {
        let st = stack.clone();
        let m_w = messages_web.clone();
        let p_w = photos_web.clone();
        let f_w = find_web.clone();
        let c_w = contacts_web.clone();
        let sw = style_watcher.clone();
        let t = toast_cb.clone();
        Rc::new(move || {
            sw.reload();
            match st.visible_child_name().as_deref() {
                Some("messages") => m_w.reload(),
                Some("photos") => p_w.reload(),
                Some("find") => f_w.reload(),
                Some("contacts") => c_w.reload(),
                _ => {
                    let tt = t.clone();
                    rpc_async(Request::Refresh, move |resp| {
                        if !resp.ok {
                            tt(resp.error.unwrap_or_else(|| "Refresh failed".into()));
                        }
                    });
                }
            }
        })
    };

    let left_stage = PhoneLeftStage::new(toast_cb.clone(), on_nav.clone());

    let sheet = GtkBox::new(Orientation::Vertical, 0);
    sheet.add_css_class("workspace-sheet");
    sheet.set_overflow(gtk4::Overflow::Hidden);
    sheet.set_margin_top(0);
    sheet.set_margin_end(12);
    sheet.set_margin_bottom(12);
    sheet.set_hexpand(true);
    sheet.set_vexpand(true);
    sheet.append(&stack);

    let sidebar_toggle = ToggleButton::new();
    sidebar_toggle.set_icon_name("sidebar-show-symbolic");
    sidebar_toggle.add_css_class("m3-icon-circle");
    sidebar_toggle.set_active(true);
    sidebar_toggle.set_tooltip_text(Some("Toggle Phone Panel"));
    status_chip_box.set_visible(!sidebar_toggle.is_active());
    sheet.set_margin_start(if sidebar_toggle.is_active() { 0 } else { 12 });
    let ls_toggle = left_stage.widget.clone();
    let chip_toggle = status_chip_box.clone();
    let sheet_toggle = sheet.clone();
    sidebar_toggle.connect_toggled(move |tb| {
        let active = tb.is_active();
        ls_toggle.set_visible(active);
        chip_toggle.set_visible(!active);
        sheet_toggle.set_margin_start(if active { 0 } else { 12 });
    });
    header.pack_end(&sidebar_toggle);

    let refresh_btn = Button::from_icon_name("view-refresh-symbolic");
    refresh_btn.add_css_class("m3-icon-circle");
    refresh_btn.set_tooltip_text(Some("Refresh (Ctrl+R)"));
    let rel_btn_cb = reload_active.clone();
    refresh_btn.connect_clicked(move |_| rel_btn_cb());
    header.pack_end(&refresh_btn);
    outer.append(&header);

    let quickshare = QuickShareHubView::new(toast_cb.clone(), on_nav.clone());

    stack.add_named(&quickshare.widget, Some("quickshare"));
    stack.add_named(&messages_web.widget, Some("messages"));
    stack.add_named(&photos_web.widget, Some("photos"));
    stack.add_named(&find_web.widget, Some("find"));
    stack.add_named(&contacts_web.widget, Some("contacts"));

    let body_row = GtkBox::new(Orientation::Horizontal, 0);
    body_row.set_hexpand(true);
    body_row.set_vexpand(true);
    body_row.append(&left_stage.widget);
    body_row.append(&sheet);
    outer.append(&body_row);

    // Responsive breakpoints: hide labels below 1000sp, collapse phone panel below 820sp.
    if let Ok(cond) = adw::BreakpointCondition::parse("max-width: 1000sp") {
        let bp1 = adw::Breakpoint::new(cond);
        for lbl in &nav_labels {
            bp1.add_setter(lbl, "visible", Some(&false.to_value()));
        }
        bp1.add_setter(&brand_lbl, "visible", Some(&false.to_value()));
        window.add_breakpoint(bp1);
    }
    if let Ok(cond) = adw::BreakpointCondition::parse("max-width: 820sp") {
        let bp2 = adw::Breakpoint::new(cond);
        for lbl in &nav_labels {
            bp2.add_setter(lbl, "visible", Some(&false.to_value()));
        }
        bp2.add_setter(&brand_lbl, "visible", Some(&false.to_value()));
        bp2.add_setter(&sidebar_toggle, "active", Some(&false.to_value()));
        window.add_breakpoint(bp2);
    }

    // Keyboard: Ctrl+1..5 tabs, Ctrl+R reload, Ctrl+Q quit completely
    let key_ctrl = EventControllerKey::new();
    let nav_keys = on_nav.clone();
    let rel_keys = reload_active.clone();
    let app_keys = app.clone();
    key_ctrl.connect_key_pressed(move |_, key, _, state| {
        if state.contains(ModifierType::CONTROL_MASK) {
            let target = match key {
                Key::_1 => Some("quickshare"),
                Key::_2 => Some("messages"),
                Key::_3 => Some("photos"),
                Key::_4 => Some("find"),
                Key::_5 => Some("contacts"),
                _ => None,
            };
            if let Some(t) = target {
                nav_keys(t);
                return gtk4::glib::Propagation::Stop;
            }
            match key {
                Key::r | Key::R => {
                    rel_keys();
                    return gtk4::glib::Propagation::Stop;
                }
                Key::q | Key::Q => {
                    app_keys.quit();
                    return gtk4::glib::Propagation::Stop;
                }
                _ => {}
            }
        }
        gtk4::glib::Propagation::Proceed
    });
    window.add_controller(key_ctrl);

    on_nav(initial_tab);

    toast_overlay.set_child(Some(&outer));
    window.set_content(Some(&toast_overlay));

    let bridges = GoogleBridges::new(
        find_web.clone(),
        messages_web.clone(),
        stack.clone(),
        on_nav.clone(),
        window.clone(),
    );

    // Pre-warm Messages + Find Hub so texts notify and battery syncs immediately.
    if !smoke_test && google_web_cookies_path().exists() {
        let messages_web_warm = messages_web.clone();
        gtk4::glib::timeout_add_local_once(Duration::from_millis(700), move || {
            messages_web_warm.ensure_loaded();
        });
        let find_web_warm = find_web.clone();
        gtk4::glib::timeout_add_local_once(Duration::from_millis(1600), move || {
            find_web_warm.ensure_loaded();
        });
    }
    if !smoke_test {
        bridges.start();
        // Release ephemeral media-heavy tabs and Find Hub when closed to
        // background; Find Hub duty-cycles for battery sync and Messages stays
        // active for live SMS notifications.
        let hide_gen = Rc::new(Cell::new(0u64));
        let photos_unload = photos_web.clone();
        let contacts_unload = contacts_web.clone();
        let find_unload = find_web.clone();
        window.connect_notify_local(Some("visible"), move |win, _| {
            let gen = hide_gen.get().wrapping_add(1);
            hide_gen.set(gen);
            if !win.is_visible() {
                let win_w = win.downgrade();
                let gen_ref = hide_gen.clone();
                let p_u = photos_unload.clone();
                let c_u = contacts_unload.clone();
                let f_u = find_unload.clone();
                gtk4::glib::timeout_add_seconds_local_once(15, move || {
                    if gen_ref.get() != gen {
                        return;
                    }
                    if let Some(w) = win_w.upgrade() {
                        if !w.is_visible() {
                            p_u.unload();
                            c_u.unload();
                            f_u.unload();
                        }
                    }
                });
            }
        });
    }

    left_stage.update(&PhoneSnapshot::default());
    quickshare.update(&PhoneSnapshot::default());

    let (tx, rx) = async_channel::bounded::<StreamEvent>(32);
    spawn_event_subscriber(tx);

    let ls_upd = left_stage.clone();
    let qs_upd = quickshare.clone();
    let chip_box_upd = status_chip_box.clone();
    let chip_icon_upd = status_chip_icon.clone();
    let chip_upd = status_chip.clone();
    let bridges_ev = bridges.clone();
    let _keep_style = style_watcher;

    gtk4::glib::MainContext::default().spawn_local(async move {
        while let Ok(ev) = rx.recv().await {
            match ev {
                StreamEvent::Snapshot(snap) => {
                    match status_chip_text(&snap) {
                        Some((icon_opt, text)) => {
                            if let Some(icon_name) = icon_opt {
                                chip_icon_upd.set_icon_name(Some(icon_name));
                                chip_icon_upd.set_visible(true);
                            } else {
                                chip_icon_upd.set_visible(false);
                            }
                            chip_upd.set_text(&text);
                            chip_box_upd.remove_css_class("status-chip-offline");
                            chip_box_upd.add_css_class("status-chip-online");
                        }
                        None => {
                            chip_icon_upd.set_visible(false);
                            chip_upd.set_text("Offline");
                            chip_box_upd.remove_css_class("status-chip-online");
                            chip_box_upd.add_css_class("status-chip-offline");
                        }
                    }
                    ls_upd.update(&snap);
                    qs_upd.update(&snap);
                }
                StreamEvent::MediaCommand { .. } => {}
                StreamEvent::GoogleAction { action } => {
                    if action == "ring" {
                        bridges_ev.ring();
                    }
                }
            }
        }
    });

    if !background || smoke_test {
        window.present();
    }

    if smoke_test {
        let app_clone = app.clone();
        let win_clone = window.clone();
        gtk4::glib::timeout_add_local_once(Duration::from_millis(650), move || {
            println!("phonelink smoke-test ok");
            win_clone.close();
            app_clone.quit();
        });
    }

    UiController {
        window,
        select_tab: on_nav,
        _reload_active: reload_active,
    }
}

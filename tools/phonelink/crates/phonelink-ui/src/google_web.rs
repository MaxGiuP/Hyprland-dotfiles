use std::cell::Cell;
use std::fs;
use std::process::{Command, Stdio};
use std::rc::Rc;

use gtk4::gdk::RGBA;
use gtk4::prelude::*;
use gtk4::{Align, Box as GtkBox, Button, Image, Label, Orientation, ProgressBar};
use phonelink_core::paths::{
    default_download_dir, google_web_cache_dir, google_web_cookies_path, google_web_data_dir,
};
use phonelink_core::Request;
use webkit6::prelude::*;
use webkit6::{
    ClipboardPermissionRequest, CookiePersistentStorage, HardwareAccelerationPolicy,
    NavigationPolicyDecision, NetworkSession, NotificationPermissionRequest, PolicyDecisionType,
    Settings, WebView,
};

use crate::client::rpc_async;

#[derive(Clone)]
pub struct GoogleWebSession {
    pub session: NetworkSession,
}

impl GoogleWebSession {
    pub fn new(toast_cb: Rc<dyn Fn(String)>) -> Self {
        let data_dir = google_web_data_dir();
        let cache_dir = google_web_cache_dir();
        let cookies_path = google_web_cookies_path();
        let _ = fs::create_dir_all(&data_dir);
        let _ = fs::create_dir_all(&cache_dir);
        if let Some(parent) = cookies_path.parent() {
            let _ = fs::create_dir_all(parent);
        }

        let data_str = data_dir.to_string_lossy().to_string();
        let cache_str = cache_dir.to_string_lossy().to_string();
        let session = NetworkSession::new(Some(&data_str), Some(&cache_str));
        session.set_persistent_credential_storage_enabled(true);
        if let Some(cm) = session.cookie_manager() {
            let cookie_str = cookies_path.to_string_lossy().to_string();
            cm.set_persistent_storage(&cookie_str, CookiePersistentStorage::Sqlite);
        }

        let dl_dir = default_download_dir();
        let _ = fs::create_dir_all(&dl_dir);
        session.connect_download_started(move |_, download| {
            download.set_allow_overwrite(true);
            let dl_root = dl_dir.clone();
            download.connect_decide_destination(move |dl, suggested| {
                let safe_name = std::path::Path::new(suggested)
                    .file_name()
                    .and_then(|n| n.to_str())
                    .unwrap_or("download");
                let dest = dl_root.join(safe_name);
                dl.set_destination(&dest.to_string_lossy());
                true
            });
            let toast_done = toast_cb.clone();
            download.connect_finished(move |dl| {
                let dest = dl
                    .destination()
                    .map(|s| s.to_string())
                    .unwrap_or_else(|| "Downloads/Pixel10".into());
                toast_done(format!("Saved: {dest}"));
            });
        });

        Self { session }
    }
}

pub fn open_in_brave_app(url: &str) {
    let brave_bin = std::env::var_os("HOME")
        .map(|h| std::path::PathBuf::from(h).join(".local/bin/brave"))
        .unwrap_or_else(|| std::path::PathBuf::from("brave"));
    let spawned = Command::new(&brave_bin)
        .arg(format!("--app={url}"))
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn();
    if spawned.is_err() {
        let _ = Command::new("xdg-open")
            .arg(url)
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .spawn();
    }
}

fn open_external_url(url: &str) {
    let _ = Command::new("xdg-open")
        .arg(url)
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn();
}

pub struct GoogleSurfaceView {
    pub widget: GtkBox,
    webview: WebView,
    url: String,
    loaded: Cell<bool>,
}

impl GoogleSurfaceView {
    pub fn new(
        session: &GoogleWebSession,
        app_name: &str,
        title: &str,
        icon_name: &str,
        url: &str,
        on_activate_tab: Rc<dyn Fn()>,
    ) -> Rc<Self> {
        let root = GtkBox::new(Orientation::Vertical, 0);
        root.set_hexpand(true);
        root.set_vexpand(true);

        // Minimal Material You sub-toolbar
        let bar = GtkBox::new(Orientation::Horizontal, 10);
        bar.add_css_class("google-subbar");
        bar.set_vexpand(false);
        bar.set_valign(Align::Start);

        let sq = GtkBox::new(Orientation::Horizontal, 0);
        sq.add_css_class("icon-squircle-sm");
        sq.set_size_request(30, 30);
        sq.set_hexpand(false);
        sq.set_vexpand(false);
        sq.set_valign(Align::Center);
        let img = Image::from_icon_name(icon_name);
        img.set_pixel_size(15);
        img.set_hexpand(true);
        img.set_vexpand(true);
        img.set_halign(Align::Center);
        img.set_valign(Align::Center);
        sq.append(&img);
        bar.append(&sq);

        let t_lbl = Label::new(Some(title));
        t_lbl.add_css_class("tile-title");
        t_lbl.set_halign(Align::Start);
        t_lbl.set_valign(Align::Center);
        t_lbl.set_hexpand(true);
        bar.append(&t_lbl);

        let settings = Settings::new();
        settings.set_enable_smooth_scrolling(true);
        settings.set_enable_developer_extras(false);
        settings.set_enable_media_stream(true);
        settings.set_enable_webgl(true);
        settings.set_enable_page_cache(true);
        settings.set_enable_back_forward_navigation_gestures(true);
        settings.set_javascript_can_access_clipboard(true);
        settings.set_hardware_acceleration_policy(HardwareAccelerationPolicy::Always);

        let webview = WebView::builder()
            .network_session(&session.session)
            .settings(&settings)
            .build();
        webview.set_hexpand(true);
        webview.set_vexpand(true);
        webview.set_background_color(&RGBA::new(0.075, 0.075, 0.082, 1.0));

        // Sleek 2px loading progress bar
        let load_bar = ProgressBar::new();
        load_bar.add_css_class("web-load-bar");
        load_bar.set_vexpand(false);
        load_bar.set_hexpand(true);
        load_bar.set_visible(false);

        let lb_prog = load_bar.clone();
        webview.connect_estimated_load_progress_notify(move |wv| {
            if wv.is_loading() {
                lb_prog.set_visible(true);
                lb_prog.set_fraction(wv.estimated_load_progress().clamp(0.05, 1.0));
            }
        });
        let lb_load = load_bar.clone();
        webview.connect_is_loading_notify(move |wv| {
            if wv.is_loading() {
                lb_load.set_visible(true);
                lb_load.set_fraction(wv.estimated_load_progress().clamp(0.05, 1.0));
            } else {
                lb_load.set_visible(false);
                lb_load.set_fraction(0.0);
            }
        });

        // External links (target="_blank") & OAuth popup handling
        webview.connect_decide_policy(|wv, decision, decision_type| {
            if decision_type == PolicyDecisionType::NewWindowAction {
                if let Some(nav_decision) = decision.downcast_ref::<NavigationPolicyDecision>() {
                    if let Some(mut action) = nav_decision.navigation_action() {
                        if let Some(uri) = action.request().and_then(|r| r.uri()) {
                            let uri_s = uri.as_str();
                            if uri_s.starts_with("https://accounts.google.com")
                                || uri_s.starts_with("https://myaccount.google.com")
                            {
                                wv.load_uri(uri_s);
                                decision.ignore();
                                return true;
                            }
                            if uri_s.starts_with("http://") || uri_s.starts_with("https://") {
                                open_external_url(uri_s);
                                decision.ignore();
                                return true;
                            }
                        }
                    }
                }
            }
            false
        });

        webview.connect_permission_request(|_, req| {
            if req.is::<NotificationPermissionRequest>()
                || req.is::<ClipboardPermissionRequest>()
            {
                req.allow();
                return true;
            }
            false
        });

        let app_label = app_name.to_string();
        let on_notif_click = on_activate_tab;
        webview.connect_show_notification(move |_, notif| {
            let n_title = notif
                .title()
                .map(|s| s.to_string())
                .unwrap_or_else(|| app_label.clone());
            let n_body = notif.body().map(|s| s.to_string()).unwrap_or_default();
            let click_cb = on_notif_click.clone();
            notif.connect_clicked(move |_| {
                click_cb();
            });
            rpc_async(
                Request::IngestGoogleNotification {
                    app_name: app_label.clone(),
                    title: n_title,
                    body: n_body,
                },
                |_| {},
            );
            true
        });

        let nav_row = GtkBox::new(Orientation::Horizontal, 4);
        nav_row.set_valign(Align::Center);
        nav_row.set_vexpand(false);
        let back_btn = Button::from_icon_name("go-previous-symbolic");
        back_btn.add_css_class("dock-icon-btn");
        back_btn.set_sensitive(false);
        let wv_back = webview.clone();
        back_btn.connect_clicked(move |_| wv_back.go_back());

        let fwd_btn = Button::from_icon_name("go-next-symbolic");
        fwd_btn.add_css_class("dock-icon-btn");
        fwd_btn.set_sensitive(false);
        let wv_fwd = webview.clone();
        fwd_btn.connect_clicked(move |_| wv_fwd.go_forward());

        let bb_ref = back_btn.clone();
        let fb_ref = fwd_btn.clone();
        webview.connect_load_changed(move |wv, _| {
            bb_ref.set_sensitive(wv.can_go_back());
            fb_ref.set_sensitive(wv.can_go_forward());
        });

        let rel_btn = Button::from_icon_name("view-refresh-symbolic");
        rel_btn.add_css_class("dock-icon-btn");
        let wv_rel = webview.clone();
        rel_btn.connect_clicked(move |_| wv_rel.reload());

        nav_row.append(&back_btn);
        nav_row.append(&fwd_btn);
        nav_row.append(&rel_btn);
        bar.append(&nav_row);

        let browser_btn = Button::with_label("Open in Browser");
        browser_btn.add_css_class("m3-tonal-btn");
        browser_btn.set_valign(Align::Center);
        browser_btn.set_vexpand(false);
        let pop_url = url.to_string();
        browser_btn.connect_clicked(move |_| open_in_brave_app(&pop_url));
        bar.append(&browser_btn);

        root.append(&bar);
        root.append(&load_bar);
        root.append(&webview);

        Rc::new(Self {
            widget: root,
            webview,
            url: url.to_string(),
            loaded: Cell::new(false),
        })
    }

    pub fn webview(&self) -> &WebView {
        &self.webview
    }

    pub fn is_loaded(&self) -> bool {
        self.loaded.get()
    }

    pub fn ensure_loaded(&self) {
        if !self.loaded.get() {
            self.loaded.set(true);
            self.webview.load_uri(&self.url);
        }
    }

    pub fn reload(&self) {
        if self.loaded.get() {
            self.webview.reload();
        } else {
            self.ensure_loaded();
        }
    }
}

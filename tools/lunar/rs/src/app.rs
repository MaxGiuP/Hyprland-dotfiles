
use std::cell::RefCell;
use std::path::PathBuf;
use std::rc::Rc;
use std::time::Duration;

use gtk::gdk;
use gtk::gio;
use gtk::glib;
use gtk::prelude::*;

use crate::model::{self, file_name, parent};
use crate::sys;
use crate::win::{self, Win};

const FM1_XML: &str = r#"<node><interface name="org.freedesktop.FileManager1">
  <method name="ShowFolders"><arg type="as" name="URIs" direction="in"/><arg type="s" name="StartupId" direction="in"/></method>
  <method name="ShowItems"><arg type="as" name="URIs" direction="in"/><arg type="s" name="StartupId" direction="in"/></method>
  <method name="ShowItemProperties"><arg type="as" name="URIs" direction="in"/><arg type="s" name="StartupId" direction="in"/></method>
</interface></node>"#;

thread_local! {
    static APP: RefCell<Option<gtk::Application>> = const { RefCell::new(None) };
    static SERVICE: RefCell<bool> = const { RefCell::new(false) };
    static SERVICE_HOLD: RefCell<Option<gio::ApplicationHoldGuard>> = const { RefCell::new(None) };
    static PICK: RefCell<Option<(PathBuf, PathBuf)>> = const { RefCell::new(None) };
    static THEME_CSS: RefCell<Option<gtk::CssProvider>> = const { RefCell::new(None) };
    static THEME_MON: RefCell<Option<gio::FileMonitor>> = const { RefCell::new(None) };
}

fn bytes_arg(v: &glib::Variant) -> Option<PathBuf> {
    let b = v.data();
    let b: Vec<u8> = b.iter().copied().take_while(|c| *c != 0).collect();
    (!b.is_empty()).then(|| PathBuf::from(std::ffi::OsString::from(String::from_utf8_lossy(&b).into_owned())))
}

fn cli_arg_to_uri(arg: &std::ffi::OsStr) -> String {
    let s = arg.to_string_lossy();
    if s.contains("://") {
        return s.into_owned();
    }
    let path = if let Some(rest) = s.strip_prefix("~/") {
        model::home().join(rest)
    } else if s == "~" {
        model::home()
    } else {
        let p = PathBuf::from(arg);
        if p.is_absolute() {
            p
        } else {
            std::env::current_dir().map(|c| c.join(&p)).unwrap_or(p)
        }
    };
    gio::File::for_path(&path).uri().to_string()
}

fn try_fast_remote_handoff() -> bool {
    use std::os::unix::ffi::OsStrExt;
    let mut uris = Vec::new();
    for arg in std::env::args_os().skip(1) {
        if arg.as_bytes().starts_with(b"-") {
            return false;
        }
        uris.push(cli_arg_to_uri(&arg));
    }
    let Ok(conn) = gio::bus_get_sync(gio::BusType::Session, None::<&gio::Cancellable>) else {
        return false;
    };
    let platform_data = glib::VariantDict::new(None);
    for key in ["DESKTOP_STARTUP_ID", "XDG_ACTIVATION_TOKEN"] {
        if let Some(val) = std::env::var(key).ok().filter(|s| !s.is_empty()) {
            platform_data.insert("desktop-startup-id", val);
            break;
        }
    }
    let pdata = platform_data.end();
    let res = if uris.is_empty() {
        conn.call_sync(
            Some("org.lunar.Lunar"),
            "/org/lunar/Lunar",
            "org.freedesktop.Application",
            "Activate",
            Some(&(pdata,).to_variant()),
            None,
            gio::DBusCallFlags::NO_AUTO_START,
            1500,
            None::<&gio::Cancellable>,
        )
    } else {
        conn.call_sync(
            Some("org.lunar.Lunar"),
            "/org/lunar/Lunar",
            "org.freedesktop.Application",
            "Open",
            Some(&(uris, "", pdata).to_variant()),
            None,
            gio::DBusCallFlags::NO_AUTO_START,
            1500,
            None::<&gio::Cancellable>,
        )
    };
    res.is_ok()
}

pub fn run() -> glib::ExitCode {
    if try_fast_remote_handoff() {
        return glib::ExitCode::SUCCESS;
    }
    crate::portal::own_name(); // first: see the note there
    let app = gtk::Application::new(Some("org.lunar.Lunar"), gio::ApplicationFlags::HANDLES_OPEN);
    app.add_main_option("service", glib::Char::from(0), glib::OptionFlags::NONE, glib::OptionArg::None, "Run in the background, answering org.freedesktop.FileManager1", None);
    app.add_main_option(
        "pick-folder",
        glib::Char::from(0),
        glib::OptionFlags::NONE,
        glib::OptionArg::Filename,
        "Ask for a folder: write the chosen path (or nothing, if cancelled) to FILE",
        Some("FILE"),
    );
    app.add_main_option("pick-start", glib::Char::from(0), glib::OptionFlags::NONE, glib::OptionArg::Filename, "Folder the picker starts in (with --pick-folder)", Some("DIR"));

    app.connect_handle_local_options(|app, opts| {
        if opts.contains("service") {
            let _ = app.register(None::<&gio::Cancellable>);
            if app.is_remote() {
                return 0;
            }
            SERVICE.with(|s| *s.borrow_mut() = true);
        }
        if let Some(out) = opts.lookup_value("pick-folder", None).as_ref().and_then(bytes_arg) {
            let start = opts.lookup_value("pick-start", None).as_ref().and_then(bytes_arg).unwrap_or_else(model::home);
            let _ = app.register(None::<&gio::Cancellable>);
            if app.is_remote() {
                let v = (out.display().to_string(), start.display().to_string()).to_variant();
                app.activate_action("pick-folder", Some(&v));
                return 0;
            }
            PICK.with(|p| *p.borrow_mut() = Some((out, start)));
        }
        -1
    });

    app.connect_startup(|app| {
        APP.with(|a| *a.borrow_mut() = Some(app.clone()));
        let css = gtk::CssProvider::new();
        let _ = css.load_from_data(crate::theme::css().as_bytes());
        if let Some(screen) = gdk::Screen::default() {
            gtk::StyleContext::add_provider_for_screen(&screen, &css, gtk::STYLE_PROVIDER_PRIORITY_USER + 100);
        }
        THEME_CSS.with(|c| *c.borrow_mut() = Some(css.clone()));
        let colors_file = crate::theme::colors_path();
        if let Some(dir) = colors_file.parent() {
            let gdir = gio::File::for_path(dir);
            if let Ok(mon) = gdir.monitor_directory(gio::FileMonitorFlags::NONE, None::<&gio::Cancellable>) {
                let target_name = colors_file.file_name().map(|n| n.to_os_string());
                let css_ref = css.clone();
                mon.connect_changed(move |_, file, _, _| {
                    let hit = file.basename().map(|b| target_name.as_deref() == Some(b.as_os_str())).unwrap_or(false);
                    if hit {
                        crate::theme::reload_palette();
                        let _ = css_ref.load_from_data(crate::theme::css().as_bytes());
                        win::redraw_all();
                    }
                });
                THEME_MON.with(|m| *m.borrow_mut() = Some(mon));
            }
        }
        if let Some(s) = gtk::Settings::default() {
            s.set_gtk_application_prefer_dark_theme(true);
        }
        own_file_manager_name();
        let act = gio::SimpleAction::new("pick-folder", Some(glib::VariantTy::new("(ss)").unwrap()));
        let a = app.clone();
        act.connect_activate(move |_, v| {
            if let Some((out, start)) = v.and_then(|v| v.get::<(String, String)>()) {
                open_picker(&a, PathBuf::from(out), PathBuf::from(start));
            }
        });
        app.add_action(&act);
        win::install_job_handlers(app);
        sys::import_legacy_actions();
        quit_cleanly_on_signals(app);
        std::thread::spawn(crate::convert::sweep_stale);
    });

    app.connect_activate(|app| {
        if let Some((out, start)) = PICK.with(|p| p.borrow_mut().take()) {
            open_picker(app, out, start);
            return;
        }
        if SERVICE.with(|s| std::mem::take(&mut *s.borrow_mut())) {
            SERVICE_HOLD.with(|h| *h.borrow_mut() = Some(app.hold()));
            glib::idle_add_local_once(|| {
                crate::iconic::prewarm();
                crate::win::prewarm_caches();
                crate::trim_soon();
            });
            return;
        }
        new_window(app, model::home(), None, None);
    });

    app.connect_open(|app, files, _hint| {
        for f in files {
            let arg = f.path().map(|p| p.display().to_string()).unwrap_or_else(|| f.uri().to_string());
            let (folder, sel) = sys::start_for(&arg);
            new_window(app, folder, sel, None);
        }
    });

    app.run()
}

/// SIGTERM / SIGINT / SIGHUP (logout, `kill`, Ctrl+C in a terminal) cancel running jobs and quit
/// once they've stopped, so conversions remove their work folders and kill their tools. Jobs get a
/// few seconds; a second signal quits at once (the next start sweeps whatever is left).
fn quit_cleanly_on_signals(app: &gtk::Application) {
    thread_local! {
        static STOPPING: std::cell::Cell<bool> = const { std::cell::Cell::new(false) };
    }
    for sig in [libc::SIGTERM, libc::SIGINT, libc::SIGHUP] {
        let app = app.clone();
        glib::unix_signal_add_local(sig, move || {
            if STOPPING.with(|s| s.replace(true)) {
                std::process::exit(128 + sig);
            }
            crate::fileops::cancel_all();
            let deadline = std::time::Instant::now() + Duration::from_secs(5);
            let app = app.clone();
            glib::timeout_add_local(Duration::from_millis(50), move || {
                if crate::fileops::any_running() && std::time::Instant::now() < deadline {
                    return glib::ControlFlow::Continue;
                }
                app.quit();
                glib::ControlFlow::Break
            });
            glib::ControlFlow::Continue
        });
    }
}

pub fn app() -> Option<gtk::Application> {
    APP.with(|a| a.borrow().clone())
}

/// `--pick-folder FILE`: choose a folder and write its path to FILE (nothing, if cancelled).
fn open_picker(app: &gtk::Application, out: PathBuf, start: PathBuf) {
    let start = if start.is_dir() { start } else { model::home() };
    let done = Box::new(move |picked: Option<crate::picker::Picked>| {
        let text = picked.and_then(|p| p.paths.into_iter().next()).map(|p| p.display().to_string()).unwrap_or_default();
        let tmp = PathBuf::from(format!("{}.tmp", out.display()));
        if std::fs::write(&tmp, text).is_ok() {
            let _ = std::fs::rename(&tmp, &out);
        }
    });
    let pick = crate::picker::Pick::new(crate::picker::Mode::Folder, "Choose a folder to open in cide", Some("Choose"), vec![], 0, done);
    new_window(app, start, None, Some(pick));
}

pub fn new_window(app: &gtk::Application, folder: PathBuf, select: Option<String>, pick: Option<Rc<crate::picker::Pick>>) -> Rc<Win> {
    let w = Win::new(app, (folder, select), pick);
    w.window.present();
    crate::update::check_on_launch();
    w
}

fn own_file_manager_name() {
    gio::bus_own_name(
        gio::BusType::Session,
        "org.freedesktop.FileManager1",
        gio::BusNameOwnerFlags::ALLOW_REPLACEMENT,
        |_, _| {},
        |conn, _| {
            let Ok(node) = gio::DBusNodeInfo::for_xml(FM1_XML) else { return };
            let Some(iface) = node.lookup_interface("org.freedesktop.FileManager1") else { return };
            let _ = conn.register_object(
                "/org/freedesktop/FileManager1",
                &iface,
                |_c, _sender, _path, _iface, method, params, inv| {
                    let uris = params.get::<(Vec<String>, String)>().map(|p| p.0).unwrap_or_default();
                    let method = method.to_string();
                    glib::idle_add_once(move || fm1_open(&method, uris));
                    inv.return_value(None);
                },
                |_c, _s, _p, _i, _n| ().to_variant(),
                |_c, _s, _p, _i, _n, _v| false,
            );
        },
        |_, _| {},
    );
}

fn fm1_open(method: &str, uris: Vec<String>) {
    let Some(app) = APP.with(|a| a.borrow().clone()) else { return };
    let paths: Vec<PathBuf> = uris.iter().filter_map(|u| gio::File::for_uri(u).path()).collect();
    match method {
        "ShowFolders" => {
            for p in paths {
                let (folder, sel) = if p.is_dir() { sys::start_for(&p.display().to_string()) } else { (parent(&p), None) };
                new_window(&app, folder, sel, None);
            }
        }
        "ShowItems" => {
            let mut seen = std::collections::HashSet::new();
            for p in paths {
                if seen.insert(parent(&p)) {
                    new_window(&app, parent(&p), Some(file_name(&p)), None);
                }
            }
        }
        "ShowItemProperties" if !paths.is_empty() => {
            let parent_win = app.active_window();
            crate::dialogs::properties(parent_win.as_ref(), &paths, None, sys::best_app_id);
        }
        _ => {}
    }
    let _ = Duration::ZERO;
}

#[cfg(test)]
mod tests {
    use super::cli_arg_to_uri;
    use crate::model;
    use gtk::prelude::FileExt;
    use std::ffi::OsStr;

    #[test]
    fn cli_arg_to_uri_handles_tilde_relative_and_uri() {
        let home_uri = gtk::gio::File::for_path(model::home().join("Downloads")).uri();
        assert_eq!(cli_arg_to_uri(OsStr::new("~/Downloads")), home_uri.as_str());

        let cwd = std::env::current_dir().unwrap();
        let rel_uri = gtk::gio::File::for_path(cwd.join("foo/bar")).uri();
        assert_eq!(cli_arg_to_uri(OsStr::new("foo/bar")), rel_uri.as_str());

        assert_eq!(cli_arg_to_uri(OsStr::new("file:///tmp/test")), "file:///tmp/test");
    }
}

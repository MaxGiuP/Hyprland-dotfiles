use anyhow::{bail, ensure, Context, Result};
use linmax_desktop_bridge::hyprland::{atomic_write, HyprlandIpc};
use linmax_desktop_bridge::tv_home::{self, runtime_dir, MAX_REQUEST};
use regex::Regex;
use serde::Deserialize;
use serde_json::{json, Value};
use std::collections::{HashMap, HashSet};
use std::env;
use std::fs::{self, File};
use std::io::{BufRead, BufReader, Read, Write};
use std::os::fd::AsRawFd;
use std::os::unix::fs::PermissionsExt;
use std::os::unix::net::{UnixListener, UnixStream};
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::{mpsc, Arc};
use std::thread;
use std::time::{Duration, Instant};

const HOME_WS: &str = "special:tv";
const APP_WS: &str = "special:tv-app";
const COLUMNS: usize = 4;

#[derive(Clone, Deserialize)]
#[serde(deny_unknown_fields)]
struct App {
    id: String,
    name: String,
    description: String,
    category: String,
    symbol: String,
    color: String,
    command: Vec<String>,
    #[serde(rename = "match")]
    pattern: String,
}

fn home() -> PathBuf {
    PathBuf::from(env::var_os("HOME").unwrap_or_default())
}
fn config_home() -> PathBuf {
    env::var_os("XDG_CONFIG_HOME")
        .map(PathBuf::from)
        .unwrap_or_else(|| home().join(".config"))
}
fn scripts() -> PathBuf {
    config_home().join("hypr/hyprland/scripts/tv_mode")
}
fn expand(s: &str) -> String {
    s.strip_prefix("~/")
        .map(|p| home().join(p).to_string_lossy().into_owned())
        .unwrap_or_else(|| s.to_owned())
}
fn executable(program: &str) -> bool {
    let program = expand(program);
    let valid = |p: &Path| {
        fs::metadata(p).is_ok_and(|m| m.is_file() && m.permissions().mode() & 0o111 != 0)
    };
    if program.contains('/') {
        return valid(Path::new(&program));
    }
    env::split_paths(&env::var_os("PATH").unwrap_or_default()).any(|p| valid(&p.join(&program)))
}
fn load_apps(path: &Path) -> Result<Vec<App>> {
    let apps: Vec<App> = serde_json::from_slice(&fs::read(path)?)?;
    ensure!(
        !apps.is_empty() && apps.len() <= 32,
        "The TV catalog must contain 1–32 apps"
    );
    let mut ids = HashSet::new();
    for app in &apps {
        ensure!(
            !app.id.is_empty()
                && app
                    .id
                    .chars()
                    .all(|c| c.is_ascii_alphanumeric() || c == '-'),
            "Invalid app ID"
        );
        ensure!(ids.insert(&app.id), "Duplicate app ID: {}", app.id);
        ensure!(
            !app.command.is_empty() && !app.command[0].is_empty(),
            "Missing command: {}",
            app.id
        );
        Regex::new(&app.pattern).with_context(|| format!("Invalid window match: {}", app.id))?;
    }
    Ok(apps)
}
fn string<'a>(v: &'a Value, key: &str) -> &'a str {
    v.get(key).and_then(Value::as_str).unwrap_or("")
}
fn workspace(v: &Value) -> &str {
    v["workspace"]["name"].as_str().unwrap_or("")
}
fn live(v: &Value) -> bool {
    v["mapped"].as_bool() != Some(false) && v["hidden"].as_bool() != Some(true)
}
fn quote(s: &str) -> String {
    let mut out = String::from("\"");
    for c in s.chars() {
        match c {
            '\\' => out.push_str("\\\\"),
            '"' => out.push_str("\\\""),
            c if c.is_ascii_control() => out.push_str(&format!("\\{:03}", c as u32)),
            c => out.push(c),
        }
    }
    out.push('"');
    out
}
fn navigate(index: usize, count: usize, direction: &str) -> usize {
    if count == 0 {
        return 0;
    }
    let i = index.min(count - 1);
    match direction {
        "left" if i % COLUMNS != 0 => i - 1,
        "right" if i % COLUMNS != COLUMNS - 1 && i + 1 < count => i + 1,
        "up" => i.saturating_sub(COLUMNS),
        "down" if i + COLUMNS < count => i + COLUMNS,
        "down" if (i / COLUMNS + 1) * COLUMNS < count => count - 1,
        _ => i,
    }
}

type Peer = mpsc::SyncSender<Value>;
enum Event {
    Request(u64, Value, Peer),
    Gone(u64),
    LaunchFailed(String, String),
    Refresh,
}

struct Backend {
    ipc: HyprlandIpc,
    apps: Vec<App>,
    patterns: Vec<Regex>,
    active: bool,
    home_shown: bool,
    selected: usize,
    monitor: Option<String>,
    home_address: Option<String>,
    windows: HashMap<String, String>,
    opened: HashSet<String>,
    current: Option<String>,
    pending: Option<(String, Instant)>,
    notice: String,
    peers: Vec<(u64, Peer)>,
    tx: mpsc::SyncSender<Event>,
    home_title: String,
    test: bool,
}

impl Backend {
    fn new(apps: Vec<App>, tx: mpsc::SyncSender<Event>) -> Self {
        let patterns = apps
            .iter()
            .map(|a| Regex::new(&a.pattern).unwrap())
            .collect();
        let test = env::var("TV_HOME_TEST").as_deref() == Ok("1");
        Self {
            ipc: HyprlandIpc::new(),
            apps,
            patterns,
            active: false,
            home_shown: true,
            selected: 0,
            monitor: None,
            home_address: None,
            windows: HashMap::new(),
            opened: HashSet::new(),
            current: None,
            pending: None,
            notice: String::new(),
            peers: Vec::new(),
            tx,
            home_title: if test { "TV Home Test" } else { "TV Home" }.into(),
            test,
        }
    }

    fn eval(&self, lua: &str) -> Result<()> {
        let reply = self.ipc.command(&format!("eval {lua}"))?;
        ensure!(reply.trim() == "ok", "Hyprland: {}", reply.trim());
        Ok(())
    }
    fn dispatch(&self, lua: &str) -> Result<()> {
        self.eval(&format!("hl.dispatch({lua})"))
    }
    fn array(&self, query: &str) -> Result<Vec<Value>> {
        self.ipc
            .json(query)?
            .as_array()
            .cloned()
            .context("Invalid Hyprland response")
    }
    fn resolve_monitor(&self, monitors: &[Value]) -> Option<String> {
        let names = if let Ok(name) = env::var("TV_HOME_MONITOR") {
            vec![name]
        } else {
            vec!["HDMI-A-2".into(), "HDMI-2".into(), "HDMI2".into()]
        };
        names
            .into_iter()
            .find(|name| monitors.iter().any(|m| string(m, "name") == name))
    }
    fn snapshot(&self) -> Value {
        json!({"active":self.active,"home":self.home_shown,"selected":self.selected,
            "monitor":self.monitor,"notice":self.notice,"busy":self.pending.is_some(),
            "currentApp":self.current.as_ref().and_then(|a| self.windows.get(a)),
            "apps":self.apps.iter().map(|a| json!({"id":a.id,"name":a.name,"description":a.description,
                "category":a.category,"symbol":a.symbol,"color":a.color,
                "available":executable(&a.command[0]),"running":self.windows.values().any(|id| id == &a.id)})).collect::<Vec<_>>()})
    }
    fn broadcast(&mut self) {
        let value = json!({"ok":true,"state":self.snapshot()});
        self.peers
            .retain(|(_, peer)| peer.try_send(value.clone()).is_ok());
    }
    fn legacy_state(&self, status: &str) {
        if self.test {
            return;
        }
        let base = env::var_os("XDG_STATE_HOME")
            .map(PathBuf::from)
            .unwrap_or_else(|| home().join(".local/state"));
        let _ = atomic_write(
            &base.join("tv-mode/state.json"),
            json!({"status":status,"mode":"native-home","app":"tv-home","monitor":self.monitor})
                .to_string()
                .as_bytes(),
        );
    }
    fn prepare(&self, monitor: &str) -> Result<()> {
        for ws in [HOME_WS, APP_WS] {
            self.eval(&format!("hl.workspace_rule({{ workspace = {}, monitor = {}, persistent = true, gaps_in = 0, gaps_out = 0, no_border = true, no_rounding = true, decorate = false }})",quote(ws),quote(monitor)))?;
        }
        Ok(())
    }
    fn spawn(&self, id: &str, command: &[String]) -> Result<()> {
        let mut cmd = Command::new(expand(&command[0]));
        cmd.args(command[1..].iter().map(|s| expand(s)))
            .env_remove("QT_QPA_PLATFORM")
            .env_remove("QT_QPA_PLATFORMTHEME")
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::inherit());
        let mut child = cmd
            .spawn()
            .with_context(|| format!("Could not open {id}"))?;
        let tx = self.tx.clone();
        let id = id.to_owned();
        thread::spawn(move || {
            if let Ok(status) = child.wait() {
                if !status.success() {
                    let _ = tx.send(Event::LaunchFailed(
                        id,
                        format!("Process exited with {status}"),
                    ));
                }
            }
        });
        Ok(())
    }
    fn start(&mut self) -> Result<()> {
        self.monitor = self.resolve_monitor(&self.array("monitors")?);
        let monitor = self
            .monitor
            .clone()
            .context("TV is not connected. Connect the TV and try again.")?;
        self.prepare(&monitor)?;
        // Pause the legacy router before the first native window maps.
        atomic_write(&runtime_dir().join("active"), b"1\n")?;
        self.active = true;
        self.home_shown = true;
        self.notice.clear();
        self.legacy_state("active");
        if let Err(e) = self.show_home() {
            self.stop();
            return Err(e);
        }
        Ok(())
    }
    fn ensure_frontend(&self) -> Result<()> {
        self.spawn(
            "TV Home",
            &[
                "qs".into(),
                "-n".into(),
                "-p".into(),
                config_home()
                    .join("quickshell/tv-home")
                    .to_string_lossy()
                    .into_owned(),
            ],
        )
    }
    fn visible_workspace(&self) -> Result<String> {
        Ok(self
            .array("monitors")?
            .iter()
            .find(|m| Some(string(m, "name")) == self.monitor.as_deref())
            .map(|m| {
                m["specialWorkspace"]["name"]
                    .as_str()
                    .unwrap_or("")
                    .to_owned()
            })
            .unwrap_or_default())
    }
    fn show(&self, ws: &str, address: Option<&str>) -> Result<()> {
        let monitor = self.monitor.as_deref().context("TV is not connected")?;
        self.dispatch(&format!(
            "hl.dsp.exec_raw({})",
            quote(&format!("moveworkspacetomonitor {ws} {monitor}"))
        ))?;
        let visible = self.visible_workspace()?;
        self.dispatch(&format!("hl.dsp.focus({{ monitor = {} }})", quote(monitor)))?;
        if visible != ws {
            if !visible.is_empty() {
                self.dispatch(&format!(
                    "hl.dsp.workspace.toggle_special({})",
                    quote(visible.trim_start_matches("special:"))
                ))?;
            }
            self.dispatch(&format!(
                "hl.dsp.workspace.toggle_special({})",
                quote(ws.trim_start_matches("special:"))
            ))?;
        }
        if let Some(address) = address {
            self.dispatch(&format!(
                "hl.dsp.focus({{ window = {} }})",
                quote(&format!("address:{address}"))
            ))?;
        }
        Ok(())
    }
    fn show_home(&mut self) -> Result<()> {
        ensure!(self.active, "TV Home is not active");
        if self.home_address.is_none() {
            self.ensure_frontend()?;
        }
        self.home_shown = true;
        self.notice.clear();
        self.show(HOME_WS, self.home_address.as_deref())
    }
    fn stop(&mut self) {
        if self.active {
            if let Ok(visible) = self.visible_workspace() {
                if [HOME_WS, APP_WS].contains(&visible.as_str()) {
                    let _ = self.dispatch(&format!(
                        "hl.dsp.focus({{ monitor = {} }})",
                        quote(self.monitor.as_deref().unwrap_or(""))
                    ));
                    let _ = self.dispatch(&format!(
                        "hl.dsp.workspace.toggle_special({})",
                        quote(visible.trim_start_matches("special:"))
                    ));
                }
            }
        }
        self.active = false;
        self.pending = None;
        self.home_address = None;
        self.legacy_state("stopped");
        let _ = fs::remove_file(runtime_dir().join("active"));
    }
    fn place(&self, client: &Value, ws: &str) -> Result<()> {
        let selector = quote(&format!("address:{}", string(client, "address")));
        if workspace(client) != ws {
            self.dispatch(&format!(
                "hl.dsp.window.move({{ workspace = {}, window = {selector} }})",
                quote(ws)
            ))?;
        }
        if client["fullscreen"].as_i64() != Some(2) {
            self.dispatch(&format!("hl.dsp.window.fullscreen_state({{ internal = 2, client = 2, action = 'set', window = {selector} }})"))?;
        }
        Ok(())
    }
    fn launch(&mut self, id: &str) -> Result<()> {
        ensure!(self.active, "Start TV Home first");
        let index = self
            .apps
            .iter()
            .position(|a| a.id == id)
            .context("Unknown app")?;
        self.selected = index;
        if let Some(address) = self
            .windows
            .iter()
            .find(|(_, app)| app.as_str() == id)
            .map(|(a, _)| a.clone())
        {
            self.home_shown = false;
            self.current = Some(address.clone());
            self.notice.clear();
            return self.show(APP_WS, Some(&address));
        }
        ensure!(self.pending.is_none(), "An app is already opening");
        let app = &self.apps[index];
        ensure!(executable(&app.command[0]), "{} is not installed", app.name);
        self.spawn(id, &app.command)?;
        self.opened.insert(id.to_owned());
        self.pending = Some((id.to_owned(), Instant::now() + Duration::from_secs(45)));
        self.notice = format!("Opening {}…", app.name);
        Ok(())
    }
    fn tick(&mut self) -> Result<()> {
        let monitors = self.array("monitors")?;
        let next_monitor = self.resolve_monitor(&monitors);
        if self.active && next_monitor.is_none() {
            self.stop();
            self.notice = "TV disconnected. Your apps are still open.".into();
        }
        self.monitor = next_monitor;
        if !self.active {
            return Ok(());
        }
        let clients = self.array("clients")?;
        let home_window = clients.iter().find(|c| {
            live(c)
                && string(c, "title") == self.home_title
                && string(c, "class") == "org.quickshell"
        });
        if let Some(client) = home_window {
            let address = string(client, "address").to_owned();
            let is_new = self.home_address.as_ref() != Some(&address);
            if is_new || workspace(client) != HOME_WS || client["fullscreen"].as_i64() != Some(2) {
                self.place(client, HOME_WS)?;
            }
            self.home_address = Some(address);
            if is_new && self.home_shown {
                self.show(HOME_WS, self.home_address.as_deref())?;
            }
        } else {
            self.home_address = None;
        }
        let mut next = HashMap::new();
        let mut newly_opened = None;
        for client in clients.iter().filter(|c| live(c)) {
            let address = string(client, "address");
            if address.is_empty() {
                continue;
            }
            let app_id = self.windows.get(address).cloned().or_else(|| {
                self.apps
                    .iter()
                    .zip(&self.patterns)
                    .find(|(a, re)| {
                        self.opened.contains(&a.id) && re.is_match(string(client, "class"))
                    })
                    .map(|(a, _)| a.id.clone())
            });
            if let Some(id) = app_id {
                if !self.windows.contains_key(address)
                    || workspace(client) != APP_WS
                    || client["fullscreen"].as_i64() != Some(2)
                {
                    self.place(client, APP_WS)?;
                }
                if !self.windows.contains_key(address)
                    && (!self.home_shown || self.pending.as_ref().is_some_and(|(p, _)| p == &id))
                {
                    newly_opened = Some(address.to_owned());
                }
                next.insert(address.to_owned(), id);
            }
        }
        let previous_app = self
            .current
            .as_ref()
            .and_then(|a| self.windows.get(a))
            .cloned();
        let lost_current = self.current.as_ref().is_some_and(|a| !next.contains_key(a));
        self.windows = next;
        if let Some(address) = newly_opened {
            if self
                .pending
                .as_ref()
                .is_some_and(|(id, _)| self.windows.get(&address) == Some(id))
            {
                self.pending = None;
                self.notice.clear();
            }
            self.current = Some(address.clone());
            self.home_shown = false;
            self.show(APP_WS, Some(&address))?;
        } else if lost_current {
            self.current = self
                .windows
                .iter()
                .find(|(_, id)| Some(*id) == previous_app.as_ref())
                .map(|(a, _)| a.clone());
            if !self.home_shown {
                if self.current.is_some() {
                    self.show(APP_WS, self.current.as_deref())?;
                } else {
                    self.show_home()?;
                }
            }
        }
        if self
            .pending
            .as_ref()
            .is_some_and(|(_, deadline)| Instant::now() > *deadline)
        {
            let id = self.pending.take().unwrap().0;
            self.notice = format!("{id} did not open a TV window. Check the app and try again.");
        }
        Ok(())
    }
    fn pointer(&self, dx: f64, dy: f64) -> Result<()> {
        ensure!(
            self.active && dx.is_finite() && dy.is_finite(),
            "Invalid pointer request"
        );
        let monitors = self.array("monitors")?;
        let monitor = monitors
            .iter()
            .find(|m| Some(string(m, "name")) == self.monitor.as_deref())
            .context("TV is not connected")?;
        let number = |key: &str, fallback: f64| monitor[key].as_f64().unwrap_or(fallback);
        let left = number("x", 0.0);
        let top = number("y", 0.0);
        let scale = number("scale", 1.0).max(0.1);
        let (mut width, mut height) = (
            number("width", 1920.0) / scale,
            number("height", 1080.0) / scale,
        );
        if monitor["transform"].as_i64().unwrap_or(0) % 2 != 0 {
            std::mem::swap(&mut width, &mut height);
        }
        let cursor = self.ipc.json("cursorpos")?;
        let (mut x, mut y) = (
            cursor["x"].as_f64().unwrap_or(left),
            cursor["y"].as_f64().unwrap_or(top),
        );
        if x < left || x >= left + width || y < top || y >= top + height {
            x = left + width / 2.0;
            y = top + height / 2.0;
        }
        x = (x + dx.clamp(-500.0, 500.0)).clamp(left, left + width - 1.0);
        y = (y + dy.clamp(-500.0, 500.0)).clamp(top, top + height - 1.0);
        self.dispatch(&format!(
            "hl.dsp.cursor.move({{ x = {}, y = {} }})",
            x.round() as i64,
            y.round() as i64
        ))
    }
    fn input(&mut self, key: &str) -> Result<bool> {
        ensure!(self.active, "TV Home is not active");
        if !self.home_shown {
            return Ok(false);
        }
        match key {
            "left" | "right" | "up" | "down" => {
                self.selected = navigate(self.selected, self.apps.len(), key)
            }
            "enter" => self.launch(&self.apps[self.selected].id.clone())?,
            "back" => {
                self.selected = 0;
                self.notice.clear();
            }
            _ => return Ok(false),
        }
        Ok(true)
    }
    fn handle(&mut self, value: &Value) -> Result<Value> {
        let mut handled = true;
        match string(value, "method") {
            "watch" | "status" => {}
            "start" => self.start()?,
            "home" => {
                if !self.active {
                    self.start()?;
                } else {
                    self.show_home()?;
                }
            }
            "stop" => self.stop(),
            "toggle" => {
                if self.active {
                    self.stop();
                } else {
                    self.start()?;
                }
            }
            "launch" => self.launch(string(value, "app"))?,
            "select" => {
                let index = value["index"].as_u64().context("Invalid selection")? as usize;
                ensure!(index < self.apps.len(), "Invalid selection");
                self.selected = index;
            }
            "key" | "controller" => handled = self.input(string(value, "key"))?,
            "resume" => {
                ensure!(self.active, "TV Home is not active");
                if let Some(address) = self
                    .current
                    .clone()
                    .filter(|a| self.windows.contains_key(a))
                {
                    self.home_shown = false;
                    self.show(APP_WS, Some(&address))?;
                } else {
                    self.show_home()?;
                }
            }
            "focus" => {
                ensure!(self.active, "TV Home is not active");
                if self.home_shown {
                    self.show(HOME_WS, self.home_address.as_deref())?;
                } else {
                    self.show(APP_WS, self.current.as_deref())?;
                }
            }
            "close" => {
                ensure!(self.active, "TV Home is not active");
                if !self.home_shown {
                    if let Some(address) = &self.current {
                        self.dispatch(&format!(
                            "hl.dsp.window.close({{ window = {} }})",
                            quote(&format!("address:{address}"))
                        ))?;
                    }
                }
                self.show_home()?;
            }
            "pointer" => self.pointer(
                value["dx"].as_f64().unwrap_or(0.0),
                value["dy"].as_f64().unwrap_or(0.0),
            )?,
            "remote" => {
                ensure!(!self.test, "Phone sharing is disabled during tests");
                self.spawn(
                    "Phone remote",
                    &[scripts()
                        .join("tv-phone-remote")
                        .to_string_lossy()
                        .into_owned()],
                )?;
                self.notice = "Remote link sent to your paired phone through KDE Connect.".into();
            }
            _ => bail!("Unknown method"),
        }
        Ok(json!({"ok":true,"handled":handled,"state":self.snapshot()}))
    }
}

fn connection(stream: UnixStream, id: u64, tx: mpsc::SyncSender<Event>) -> Result<()> {
    stream.set_write_timeout(Some(Duration::from_secs(2)))?;
    let (out, incoming) = mpsc::sync_channel::<Value>(16);
    let mut writer = stream.try_clone()?;
    thread::spawn(move || {
        for value in incoming {
            if writeln!(writer, "{value}").is_err() {
                break;
            }
        }
        let _ = writer.shutdown(std::net::Shutdown::Both);
    });
    let mut reader = BufReader::new(stream);
    loop {
        let mut line = Vec::new();
        let length = (&mut reader)
            .take(MAX_REQUEST + 1)
            .read_until(b'\n', &mut line)?;
        if length == 0 {
            break;
        }
        if length as u64 > MAX_REQUEST {
            break;
        }
        match serde_json::from_slice::<Value>(&line) {
            Ok(value) if value.is_object() => tx.send(Event::Request(id, value, out.clone()))?,
            _ => {
                let _ = out.try_send(json!({"ok":false,"error":"Invalid JSON request"}));
            }
        }
    }
    Ok(())
}

fn serve() -> Result<()> {
    let dir = runtime_dir();
    fs::create_dir_all(&dir)?;
    fs::set_permissions(&dir, fs::Permissions::from_mode(0o700))?;
    let lock = File::create(dir.join("server.lock"))?;
    ensure!(
        unsafe { libc::flock(lock.as_raw_fd(), libc::LOCK_EX | libc::LOCK_NB) } == 0,
        "TV Home is already running"
    );
    let path = dir.join("control.sock");
    let _ = fs::remove_file(&path);
    let _ = fs::remove_file(dir.join("active"));
    let listener = UnixListener::bind(&path)?;
    fs::set_permissions(&path, fs::Permissions::from_mode(0o600))?;
    let catalog = env::var_os("TV_HOME_CATALOG")
        .map(PathBuf::from)
        .unwrap_or_else(|| scripts().join("apps.json"));
    let apps = load_apps(&catalog).context("Load TV apps")?;
    let (tx, rx) = mpsc::sync_channel::<Event>(64);
    let accept_tx = tx.clone();
    thread::spawn(move || {
        let count = Arc::new(AtomicUsize::new(0));
        for (id, stream) in listener.incoming().enumerate() {
            let Ok(stream) = stream else { continue };
            if count.load(Ordering::Relaxed) >= 32 {
                continue;
            }
            count.fetch_add(1, Ordering::Relaxed);
            let tx = accept_tx.clone();
            let count = count.clone();
            thread::spawn(move || {
                let _ = connection(stream, id as u64, tx.clone());
                let _ = tx.send(Event::Gone(id as u64));
                count.fetch_sub(1, Ordering::Relaxed);
            });
        }
    });
    let events_tx = tx.clone();
    thread::spawn(move || loop {
        if let Ok(stream) = HyprlandIpc::new().event_stream() {
            for line in BufReader::new(stream).lines().map_while(Result::ok) {
                if [
                    "openwindow>>",
                    "closewindow>>",
                    "monitoradded>>",
                    "monitorremoved>>",
                    "windowtitle>>",
                ]
                .iter()
                .any(|p| line.starts_with(p))
                {
                    let _ = events_tx.try_send(Event::Refresh);
                }
            }
        }
        thread::sleep(Duration::from_secs(2));
    });
    let mut backend = Backend::new(apps, tx);
    let mut tick = Instant::now();
    let mut last = Value::Null;
    loop {
        match rx.recv_timeout(Duration::from_millis(250)) {
            Ok(Event::Request(id, value, peer)) => {
                if string(&value, "method") == "watch"
                    && !backend.peers.iter().any(|(i, _)| *i == id)
                {
                    backend.peers.push((id, peer.clone()));
                }
                let reply = backend.handle(&value).unwrap_or_else(|e| {
                    backend.notice = e.to_string();
                    json!({"ok":false,"error":e.to_string(),"state":backend.snapshot()})
                });
                let _ = peer.try_send(reply);
            }
            Ok(Event::Gone(id)) => backend.peers.retain(|(i, _)| *i != id),
            Ok(Event::LaunchFailed(id, error)) => {
                if id == "TV Home" {
                    backend.stop();
                    backend.notice = format!("TV Home could not open: {error}");
                }
                if backend.pending.as_ref().is_some_and(|(app, _)| app == &id) {
                    backend.pending = None;
                    backend.notice = format!("Could not open {id}: {error}");
                }
                eprintln!("{id}: {error}");
            }
            Ok(Event::Refresh) => {
                tick = Instant::now() - Duration::from_secs(3);
            }
            Err(mpsc::RecvTimeoutError::Disconnected) => break,
            Err(mpsc::RecvTimeoutError::Timeout) => {}
        }
        if tick.elapsed() >= Duration::from_millis(if backend.active { 750 } else { 3000 }) {
            if let Err(e) = backend.tick() {
                backend.notice = e.to_string();
            }
            tick = Instant::now();
        }
        let snapshot = backend.snapshot();
        if snapshot != last {
            backend.broadcast();
            last = snapshot;
        }
    }
    backend.stop();
    Ok(())
}

fn main() -> Result<()> {
    let args: Vec<String> = env::args().skip(1).collect();
    let method = args.first().map(String::as_str).unwrap_or("status");
    if method == "serve" {
        return serve();
    }
    if method == "check-catalog" {
        let path = args
            .get(1)
            .map(PathBuf::from)
            .unwrap_or_else(|| scripts().join("apps.json"));
        println!("{} apps validated", load_apps(&path)?.len());
        return Ok(());
    }
    let mut request = json!({"method":method});
    match method {
        "launch" => request["app"] = json!(args.get(1).context("Usage: tv-home launch APP")?),
        "key" | "controller" => {
            request["key"] = json!(args.get(1).context("Usage: tv-home key KEY")?)
        }
        "select" => {
            request["index"] = json!(args
                .get(1)
                .context("Usage: tv-home select INDEX")?
                .parse::<usize>()?)
        }
        _ => {}
    }
    println!("{}", tv_home::request(&request)?);
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn grid_edges_and_short_final_row() {
        assert_eq!(navigate(0, 7, "left"), 0);
        assert_eq!(navigate(3, 7, "right"), 3);
        assert_eq!(navigate(3, 7, "down"), 6);
        assert_eq!(navigate(6, 7, "down"), 6);
        assert_eq!(navigate(6, 7, "up"), 2);
        assert_eq!(navigate(4, 7, "left"), 4);
        assert_eq!(navigate(0, 0, "down"), 0);
    }
    #[test]
    fn lua_values_cannot_escape_the_string() {
        assert_eq!(quote("a\"\\\n\0é"), "\"a\\\"\\\\\\010\\000é\"");
    }
    #[test]
    fn unknown_apps_and_remote_commands_are_rejected() {
        let (tx, _) = mpsc::sync_channel(1);
        let mut b = Backend::new(vec![], tx);
        assert!(b
            .handle(&json!({"method":"exec","command":"touch /tmp/unwanted"}))
            .is_err());
        assert!(b
            .handle(&json!({"method":"launch","app":"arbitrary"}))
            .is_err());
        assert!(b.handle(&json!({"method":"select","index":99})).is_err());
        assert!(b.handle(&json!({"method":"key","key":"enter"})).is_err());
    }
    #[test]
    fn tv_monitor_does_not_fall_back_to_a_desktop() {
        let (tx, _) = mpsc::sync_channel(1);
        let b = Backend::new(vec![], tx);
        assert!(b
            .resolve_monitor(&[json!({"name":"DP-1"}), json!({"name":"HDMI-A-1"})])
            .is_none());
    }
}

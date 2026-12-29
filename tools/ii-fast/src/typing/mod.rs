//! Native Rust replacement for `scripts/typing/assistant.py`.

mod atspi;
mod ime;
mod session;
mod wayland_ime;
mod words;

use std::io::{self, Read, Write};
use std::os::fd::AsRawFd;
use std::time::{Duration, Instant};

use serde::Serialize;
use serde_json::Value;

use atspi::{AtspiEvent, AtspiWatcher};
use session::{SourceId, Writing};
use wayland_ime::{WaylandEvent, WaylandIme};

fn is_gtk_kind(kind: &str) -> bool {
    matches!(kind, "gtk" | "gtk-entry")
}

#[derive(Serialize)]
struct ShellPayload<'a> {
    scope: i64,
    revision: i64,
    suggestions: &'a [String],
    undo: bool,
    serial: u64,
    autofill: bool,
    native: bool,
    #[serde(rename = "waylandCaret")]
    wayland_caret: Option<[i32; 4]>,
    #[serde(rename = "windowCaret")]
    window_caret: Option<[i32; 4]>,
}

#[derive(Serialize)]
struct EditPayload<'a> {
    scope: i64,
    revision: i64,
    edit: bool,
    pos: usize,
    size: usize,
    old: &'a str,
    new: &'a str,
}

struct Assistant {
    writer: Writing,
    watcher: Option<AtspiWatcher>,
    watcher_id: usize,
    atspi_pump_due: Option<Instant>,
    atspi_retry_due: Option<Instant>,
    scope: Option<i64>,
    revision: i64,
    serial: u64,
    kind: String,
    focus_key: Option<(String, i64, String)>,
    ime: Option<WaylandIme>,
    stdout: io::Stdout,
}

impl Assistant {
    fn new() -> Self {
        let ime = if std::env::var_os("WAYLAND_DISPLAY").is_some() {
            let connected = WaylandIme::connect();
            if connected.is_none() {
                eprintln!("Native text input unavailable");
            }
            connected
        } else {
            None
        };
        Self {
            writer: Writing::new(),
            watcher: None,
            watcher_id: 0,
            atspi_pump_due: None,
            atspi_retry_due: None,
            scope: None,
            revision: 0,
            serial: 0,
            kind: String::new(),
            focus_key: None,
            ime,
            stdout: io::stdout(),
        }
    }

    fn _unused_placeholder(&self) {}

    fn show(&mut self) {
        self.serial = self.serial.wrapping_add(1);
        let native = self.ime.as_ref().is_some_and(WaylandIme::has_method);
        let wayland_caret = self.ime.as_ref().and_then(|ime| {
            if ime.state.has_caret {
                Some([
                    ime.state.dist_right,
                    ime.state.dist_bottom,
                    ime.state.caret_width,
                    ime.state.caret_height,
                ])
            } else {
                None
            }
        });
        let window_caret = self.watcher.as_ref().and_then(|w| w.caret_rect);
        let payload = ShellPayload {
            scope: self.scope.unwrap_or(0),
            revision: self.revision,
            suggestions: &self.writer.options,
            undo: self.writer.can_undo(),
            serial: self.serial,
            autofill: self.writer.automatic && !self.writer.correction.is_empty(),
            native,
            wayland_caret,
            window_caret,
        };
        let line = serde_json::to_string(&payload).ok();
        if let Some(l) = line {
            let _ = self.stdout.write_all(l.as_bytes());
            let _ = self.stdout.write_all(b"\n");
            let _ = self.stdout.flush();
        }
    }

    fn reset(&mut self) {
        self.writer.clear();
        self.show();
    }

    fn native_reset(&mut self) {
        if !self.kind.is_empty()
            && self.kind != "shell"
            && !is_gtk_kind(&self.kind)
            && self.writer.span.is_some()
        {
            self.reset();
        }
    }

    fn make_replace_fn<'a>(
        scope: Option<i64>,
        revision: i64,
        watcher: &'a mut Option<AtspiWatcher>,
        ime: &'a mut Option<WaylandIme>,
        stdout: &'a mut io::Stdout,
    ) -> impl FnMut(SourceId, usize, usize, &str, &str) -> bool + 'a {
        move |source, pos, size, old, new| match source {
            SourceId::Atspi(_) => {
                if let Some(w) = watcher.as_mut() {
                    w.replace(pos, size, old, new)
                } else {
                    false
                }
            }
            SourceId::Wayland => {
                if let Some(i) = ime.as_mut() {
                    i.replace(pos, size, old, new)
                } else {
                    false
                }
            }
            SourceId::Shell => {
                let payload = EditPayload {
                    scope: scope.unwrap_or(0),
                    revision,
                    edit: true,
                    pos,
                    size,
                    old,
                    new,
                };
                if let Ok(line) = serde_json::to_string(&payload) {
                    let _ = stdout.write_all(line.as_bytes());
                    let _ = stdout.write_all(b"\n");
                    let _ = stdout.flush();
                }
                true
            }
        }
    }

    fn handle_changed(
        &mut self,
        source: SourceId,
        pos: usize,
        size: usize,
        before: &str,
        after: &str,
    ) {
        {
            let mut rep = Self::make_replace_fn(
                self.scope,
                self.revision,
                &mut self.watcher,
                &mut self.ime,
                &mut self.stdout,
            );
            self.writer.update(&mut rep, source, pos, size, before, after);
        }
        self.show();
    }

    fn drain_wayland_events(&mut self) {
        let events = if let Some(ime) = self.ime.as_mut() {
            std::mem::take(&mut ime.state.events)
        } else {
            return;
        };
        for ev in events {
            match ev {
                WaylandEvent::Reset => self.native_reset(),
                WaylandEvent::GeometryChanged => {
                    if self.scope.is_some() && !self.kind.is_empty() {
                        self.show();
                    }
                }
                WaylandEvent::Changed(s) => {
                    self.handle_changed(SourceId::Wayland, s.pos, s.size, &s.before, &s.after);
                }
            }
        }
    }

    fn receive(&mut self, req: &Value) {
        let Some(op) = req.get("op").and_then(Value::as_str) else {
            self.reset();
            return;
        };
        if op == "focus" {
            let scope = req.get("scope").and_then(Value::as_i64).unwrap_or(0);
            let kind = req.get("kind").and_then(Value::as_str).unwrap_or("").to_string();
            let pid = req.get("pid").and_then(Value::as_i64).unwrap_or(0);
            let target = req.get("target").and_then(Value::as_str).unwrap_or("").to_string();
            let automatic = req.get("automatic").and_then(Value::as_bool).unwrap_or(false);

            self.scope = Some(scope);
            self.writer.automatic = automatic;
            let key = (kind.clone(), pid, target);
            if self.focus_key.as_ref() == Some(&key)
                && (!is_gtk_kind(&kind) || self.watcher.is_some())
            {
                self.show();
                return;
            }
            self.focus_key = Some(key);
            self.watcher = None;
            self.atspi_pump_due = None;
            self.atspi_retry_due = None;
            self.kind = kind.clone();
            if let Some(ime) = self.ime.as_mut() {
                ime.focus(&kind);
            }
            self.revision = 0;
            self.reset();
            if is_gtk_kind(&kind) && pid > 0 {
                self.watcher_id = self.watcher_id.wrapping_add(1);
                let is_entry = kind == "gtk-entry";
                if let Some(w) = AtspiWatcher::new(pid as i32, is_entry) {
                    let now = Instant::now();
                    if w.needs_retry {
                        self.atspi_retry_due = Some(now + Duration::from_millis(300));
                    }
                    self.atspi_pump_due = Some(now + Duration::from_millis(45));
                    self.watcher = Some(w);
                }
            }
            return;
        }
        let req_scope = req.get("scope").and_then(Value::as_i64);
        if self.scope != req_scope {
            return;
        }
        if op == "input" && self.kind == "shell" {
            self.revision = req.get("revision").and_then(Value::as_i64).unwrap_or(0);
            let pos = req.get("pos").and_then(Value::as_u64).unwrap_or(0) as usize;
            let size = req.get("size").and_then(Value::as_u64).unwrap_or(0) as usize;
            let before = req.get("before").and_then(Value::as_str).unwrap_or("");
            let after = req.get("after").and_then(Value::as_str).unwrap_or("");
            let before_tail = session::tail_chars(before, 140).to_string();
            let after_one = after.chars().next().map(|c| c.to_string()).unwrap_or_default();
            self.handle_changed(SourceId::Shell, pos, size, &before_tail, &after_one);
        } else if op == "clear" {
            if let Some(ime) = self.ime.as_mut() {
                ime.state.input.invalidate();
            }
            self.reset();
        } else if req.get("serial").and_then(Value::as_u64) == Some(self.serial) {
            if op == "choose" {
                let idx = req.get("index").and_then(Value::as_u64).unwrap_or(usize::MAX as u64) as usize;
                {
                    let mut rep = Self::make_replace_fn(
                        self.scope,
                        self.revision,
                        &mut self.watcher,
                        &mut self.ime,
                        &mut self.stdout,
                    );
                    self.writer.choose(&mut rep, idx);
                }
                self.show();
            } else if op == "undo" {
                {
                    let mut rep = Self::make_replace_fn(
                        self.scope,
                        self.revision,
                        &mut self.watcher,
                        &mut self.ime,
                        &mut self.stdout,
                    );
                    self.writer.undo(&mut rep);
                }
                self.show();
            }
        }
    }

    fn tick_atspi(&mut self) {
        let now = Instant::now();
        if let Some(t) = self.atspi_retry_due {
            if now >= t {
                if let Some(w) = self.watcher.as_mut() {
                    w.try_attach();
                    self.atspi_retry_due = if w.needs_retry {
                        Some(now + Duration::from_millis(300))
                    } else {
                        None
                    };
                } else {
                    self.atspi_retry_due = None;
                }
            }
        }
        if let Some(t) = self.atspi_pump_due {
            if now >= t {
                let evs = if let Some(w) = self.watcher.as_mut() {
                    self.atspi_pump_due = Some(now + Duration::from_millis(45));
                    w.pump()
                } else {
                    self.atspi_pump_due = None;
                    Vec::new()
                };
                for ev in evs {
                    match ev {
                        AtspiEvent::Clear => {
                            if let Some(w) = self.watcher.as_mut() {
                                w.caret_rect = None;
                            }
                            self.reset();
                        }
                        AtspiEvent::Caret {
                            pos,
                            size,
                            before,
                            after,
                            rect,
                        } => {
                            if let Some(w) = self.watcher.as_mut() {
                                w.caret_rect = rect;
                            }
                            let wid = self.watcher_id;
                            self.handle_changed(SourceId::Atspi(wid), pos, size, &before, &after);
                        }
                    }
                }
            }
        }
    }

    fn next_deadline(&self) -> Option<Instant> {
        let mut best: Option<Instant> = None;
        let mut consider = |opt: Option<Instant>| {
            if let Some(t) = opt {
                best = Some(match best {
                    Some(b) => b.min(t),
                    None => t,
                });
            }
        };
        if let Some(ime) = self.ime.as_ref() {
            consider(ime.next_deadline());
        }
        consider(self.atspi_pump_due);
        consider(self.atspi_retry_due);
        best
    }
}

pub fn run() -> Result<(), String> {
    let mut assistant = Assistant::new();
    let stdin_fd = io::stdin().as_raw_fd();
    unsafe {
        let flags = libc::fcntl(stdin_fd, libc::F_GETFL);
        if flags >= 0 {
            libc::fcntl(stdin_fd, libc::F_SETFL, flags | libc::O_NONBLOCK);
        }
    }

    let mut pending: Vec<u8> = Vec::with_capacity(4096);
    let mut chunk = [0u8; 16384];
    let mut stdin = io::stdin();

    loop {
        if let Some(ime) = assistant.ime.as_mut() {
            let _ = ime.conn.flush();
        }

        let mut pfds = Vec::with_capacity(2);
        pfds.push(libc::pollfd {
            fd: stdin_fd,
            events: libc::POLLIN | libc::POLLERR | libc::POLLHUP,
            revents: 0,
        });
        let wl_idx = if let Some(ime) = assistant.ime.as_ref() {
            let idx = pfds.len();
            pfds.push(libc::pollfd {
                fd: ime.fd(),
                events: libc::POLLIN | libc::POLLERR | libc::POLLHUP,
                revents: 0,
            });
            Some(idx)
        } else {
            None
        };

        let timeout_ms: libc::c_int = match assistant.next_deadline() {
            Some(dl) => {
                let now = Instant::now();
                if dl <= now {
                    0
                } else {
                    (dl - now).as_millis().min(60_000) as libc::c_int
                }
            }
            None => -1,
        };

        let rc = unsafe { libc::poll(pfds.as_mut_ptr(), pfds.len() as libc::nfds_t, timeout_ms) };
        if rc < 0 {
            let err = io::Error::last_os_error();
            if err.kind() == io::ErrorKind::Interrupted {
                continue;
            }
            return Err(format!("poll failed: {err}"));
        }

        // Handle stdin NDJSON
        if (pfds[0].revents & (libc::POLLIN | libc::POLLHUP | libc::POLLERR)) != 0 {
            loop {
                match stdin.read(&mut chunk) {
                    Ok(0) => return Ok(()),
                    Ok(n) => {
                        pending.extend_from_slice(&chunk[..n]);
                        while let Some(pos) = pending.iter().position(|&b| b == b'\n') {
                            let line: Vec<u8> = pending.drain(..=pos).collect();
                            let trimmed = &line[..line.len() - 1];
                            match serde_json::from_slice::<Value>(trimmed) {
                                Ok(req) => assistant.receive(&req),
                                Err(_) => assistant.reset(),
                            }
                        }
                        if pending.len() > 16384 {
                            pending.clear();
                            assistant.reset();
                        }
                    }
                    Err(e) if e.kind() == io::ErrorKind::WouldBlock => break,
                    Err(_) => return Ok(()),
                }
            }
        }

        // Handle Wayland socket
        if let Some(idx) = wl_idx {
            let rev = pfds[idx].revents;
            let readable = (rev & libc::POLLIN) != 0;
            let dead = (rev & (libc::POLLERR | libc::POLLHUP)) != 0;
            let keep = if let Some(ime) = assistant.ime.as_mut() {
                if dead && !readable {
                    false
                } else {
                    ime.dispatch(readable)
                }
            } else {
                false
            };
            assistant.drain_wayland_events();
            if !keep && assistant.ime.is_some() {
                assistant.ime = None;
                assistant.native_reset();
            }
        }

        // Timers
        if let Some(ime) = assistant.ime.as_mut() {
            ime.tick_timers();
        }
        assistant.drain_wayland_events();
        assistant.tick_atspi();
    }
}

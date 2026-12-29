//! Native Rust replacement for `~/.local/libexec/game_qa_watch.py`.

use std::collections::{HashMap, HashSet};
use std::fs;
use std::os::unix::fs::MetadataExt;
use std::path::{Path, PathBuf};
use std::sync::OnceLock;
use std::thread;
use std::time::{Duration, Instant};

use regex::Regex;
use serde::Serialize;

const POLL_SECONDS: Duration = Duration::from_secs(2);
const IDLE_POLL_SECONDS: Duration = Duration::from_secs(5);
const TERM_GRACE: Duration = Duration::from_secs(3);

const WINE_SYSTEM_BINS: &[&str] = &[
    "services.exe",
    "winedevice.exe",
    "plugplay.exe",
    "svchost.exe",
    "rpcss.exe",
    "explorer.exe",
    "conhost.exe",
    "tabtip.exe",
    "start.exe",
    "wineboot.exe",
    "winemenubuilder.exe",
    "steam.exe",
    "steamwebhelper.exe",
    "crashpad_handler.exe",
];

const LAUNCHER_EXES: &[&str] = &[
    "modorganizer.exe",
    "modorganizer2.exe",
    "epicgameslauncher.exe",
    "battle.net.exe",
    "ubisoftconnect.exe",
    "eadesktop.exe",
    "gog galaxy.exe",
    "galaxyclient.exe",
];

const LAUNCHER_COMMS: &[&str] = &[
    "steam",
    "steamwebhelper",
    "gameoverlayui",
    "pressure-vessel",
    "srt-bwrap",
    "bwrap",
    "reaper",
    "proton",
    "python",
    "python3",
    "bash",
    "sh",
    "zsh",
    "lutris",
    "heroic",
];

fn private_scope_re() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| Regex::new(r"/(?:[a-zA-Z0-9_.-]+-)?private-qa-([0-9]+)\.scope(?:/|$)").unwrap())
}

fn steam_app_scope_re() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| Regex::new(r"/app-steam-app([0-9]+)-[0-9]+\.scope(?:/|$)").unwrap())
}

#[derive(Clone, Debug, PartialEq, Eq, Hash, Serialize)]
struct Workload {
    pid: i32,
    start: u64,
    kind: &'static str,
    label: String,
}

fn reserve_bytes() -> u64 {
    let gib = std::env::var("GAME_QA_RESERVE_GIB")
        .ok()
        .and_then(|s| s.parse::<f64>().ok())
        .unwrap_or(4.0);
    (gib * (1024.0 * 1024.0 * 1024.0)) as u64
}

fn argv0_basename(raw_cmdline: &[u8]) -> String {
    if raw_cmdline.is_empty() {
        return String::new();
    }
    let first = raw_cmdline.split(|&b| b == 0).next().unwrap_or(&[]);
    let s = String::from_utf8_lossy(first).trim().replace('\\', "/");
    s.rsplit('/').next().unwrap_or("").to_ascii_lowercase()
}

fn scope_key(w: &Workload) -> String {
    if w.label.is_empty() {
        format!("pid:{}", w.pid)
    } else {
        w.label.clone()
    }
}

fn decisions(workloads: &[Workload], available_bytes: Option<u64>, reserve: u64) -> HashMap<i32, &'static str> {
    let mut private: Vec<&Workload> = workloads.iter().filter(|w| w.kind == "private").collect();
    if private.is_empty() {
        return HashMap::new();
    }
    private.sort_by_key(|w| (w.start, w.pid));
    if workloads.iter().any(|w| w.kind == "interactive") {
        return private
            .into_iter()
            .map(|w| (w.pid, "interactive game is running"))
            .collect();
    }
    if available_bytes.is_some_and(|avail| avail < reserve) {
        return private
            .into_iter()
            .map(|w| (w.pid, "host memory below reserve"))
            .collect();
    }
    let winner = scope_key(private[0]);
    private
        .into_iter()
        .filter(|w| scope_key(w) != winner)
        .map(|w| (w.pid, "another private QA workload started first"))
        .collect()
}

struct Reader {
    proc: PathBuf,
    cgroup_root: Option<PathBuf>,
    uid: u32,
}

impl Reader {
    fn new() -> Self {
        let uid = unsafe { libc::getuid() };
        let root = PathBuf::from(format!(
            "/sys/fs/cgroup/user.slice/user-{uid}.slice/user@{uid}.service"
        ));
        Self {
            proc: PathBuf::from("/proc"),
            cgroup_root: if root.is_dir() { Some(root) } else { None },
            uid,
        }
    }

    fn available(&self) -> Option<u64> {
        let text = fs::read_to_string(self.proc.join("meminfo")).ok()?;
        for line in text.lines() {
            if let Some(rest) = line.strip_prefix("MemAvailable:") {
                let kb: u64 = rest.split_whitespace().next()?.parse().ok()?;
                return Some(kb * 1024);
            }
        }
        None
    }

    fn private_scope_dirs(&self) -> Vec<PathBuf> {
        let Some(ref root) = self.cgroup_root else {
            return Vec::new();
        };
        let mut found = Vec::new();
        let re = private_scope_re();
        for parent in [
            root.clone(),
            root.join("app.slice"),
            root.join("background.slice"),
        ] {
            let Ok(entries) = fs::read_dir(&parent) else {
                continue;
            };
            for entry in entries.flatten() {
                let name = entry.file_name();
                let s = name.to_string_lossy();
                if s.ends_with(".scope") && re.is_match(&format!("/{s}")) {
                    found.push(parent.join(&*s));
                }
            }
        }
        found
    }

    fn has_active_private_scope(&self) -> bool {
        !self.private_scope_dirs().is_empty()
    }

    fn is_interactive_steam(comm: &str, argv0: &str) -> bool {
        if argv0.is_empty() || LAUNCHER_COMMS.contains(&comm) {
            return false;
        }
        if WINE_SYSTEM_BINS.contains(&argv0) || LAUNCHER_EXES.contains(&argv0) {
            return false;
        }
        true
    }

    fn is_interactive_non_steam(comm: &str, argv0: &str, raw_cmdline: &[u8]) -> bool {
        if comm == "gamescope" || comm == "gamescope-wl" {
            let args: Vec<&[u8]> = raw_cmdline.split(|&b| b == 0).collect();
            let is_headless = args
                .windows(2)
                .any(|w| w[0] == b"--backend" && w[1] == b"headless");
            return !is_headless;
        }
        argv0.ends_with(".exe")
            && !WINE_SYSTEM_BINS.contains(&argv0)
            && !LAUNCHER_EXES.contains(&argv0)
    }

    fn has_private_env(procdir: &Path) -> bool {
        let Ok(raw) = fs::read(procdir.join("environ")) else {
            return false;
        };
        raw.split(|&b| b == 0)
            .any(|v| v == b"GAME_QA_RUN=1" || v == b"SKYRIM_QA_RUN=1")
    }

    fn one(&self, pid: i32, include_interactive: bool, check_env: bool) -> Option<Workload> {
        let procdir = self.proc.join(pid.to_string());
        let stat_path = procdir.join("stat");
        if fs::metadata(&stat_path).ok()?.uid() != self.uid {
            return None;
        }
        let stat_text = fs::read_to_string(&stat_path).ok()?;
        let tail = stat_text.rsplit_once(')')?.1;
        let start: u64 = tail.split_whitespace().nth(19)?.parse().ok()?;
        let cgroup = fs::read_to_string(procdir.join("cgroup"))
            .ok()?
            .trim()
            .to_string();

        if let Some(cap) = steam_app_scope_re().captures(&cgroup) {
            let app_id = cap.get(1)?.as_str();
            if !include_interactive || app_id == "0" {
                return None;
            }
            let comm = fs::read_to_string(procdir.join("comm"))
                .ok()?
                .trim()
                .to_ascii_lowercase();
            let raw_cmd = fs::read(procdir.join("cmdline")).ok()?;
            let argv0 = argv0_basename(&raw_cmd);
            if Self::is_interactive_steam(&comm, &argv0) {
                return Some(Workload {
                    pid,
                    start,
                    kind: "interactive",
                    label: format!("steam_app_{app_id}"),
                });
            }
            return None;
        }

        if private_scope_re().is_match(&cgroup) {
            let scope_name = cgroup.rsplit('/').next().unwrap_or("").to_string();
            return Some(Workload {
                pid,
                start,
                kind: "private",
                label: scope_name,
            });
        }

        if check_env && Self::has_private_env(&procdir) {
            return Some(Workload {
                pid,
                start,
                kind: "private",
                label: String::new(),
            });
        }

        if !include_interactive {
            return None;
        }

        let comm = fs::read_to_string(procdir.join("comm"))
            .ok()?
            .trim()
            .to_ascii_lowercase();
        let raw_cmd = fs::read(procdir.join("cmdline")).ok()?;
        let argv0 = argv0_basename(&raw_cmd);
        if Self::is_interactive_non_steam(&comm, &argv0, &raw_cmd) {
            let label = if argv0.is_empty() { comm } else { argv0 };
            return Some(Workload {
                pid,
                start,
                kind: "interactive",
                label,
            });
        }
        None
    }

    fn private_workloads(&self) -> Vec<Workload> {
        if self.cgroup_root.is_some() {
            let mut result = Vec::new();
            let mut seen = HashSet::new();
            for dir in self.private_scope_dirs() {
                let Ok(raw) = fs::read_to_string(dir.join("cgroup.procs")) else {
                    continue;
                };
                for line in raw.lines() {
                    let Ok(pid) = line.trim().parse::<i32>() else {
                        continue;
                    };
                    if seen.insert(pid) {
                        if let Some(w) = self.one(pid, false, false) {
                            if w.kind == "private" {
                                result.push(w);
                            }
                        }
                    }
                }
            }
            return result;
        }
        let mut result = Vec::new();
        if let Ok(entries) = fs::read_dir(&self.proc) {
            for e in entries.flatten() {
                let Ok(pid) = e.file_name().to_string_lossy().parse::<i32>() else {
                    continue;
                };
                if let Some(w) = self.one(pid, false, true) {
                    if w.kind == "private" {
                        result.push(w);
                    }
                }
            }
        }
        result
    }

    fn workloads(&self, include_idle_interactive: bool) -> Vec<Workload> {
        let private = self.private_workloads();
        if private.is_empty() && !include_idle_interactive {
            return Vec::new();
        }
        let priv_pids: HashSet<i32> = private.iter().map(|w| w.pid).collect();
        let mut found = private;
        if let Ok(entries) = fs::read_dir(&self.proc) {
            for e in entries.flatten() {
                let Ok(pid) = e.file_name().to_string_lossy().parse::<i32>() else {
                    continue;
                };
                if priv_pids.contains(&pid) {
                    continue;
                }
                if let Some(w) = self.one(pid, true, false) {
                    if w.kind == "interactive" {
                        found.push(w);
                    }
                }
            }
        }
        found
    }
}

fn pidfd_open(pid: i32) -> i32 {
    unsafe { libc::syscall(libc::SYS_pidfd_open, pid, 0u32) as i32 }
}

fn pidfd_send_signal(fd: i32, sig: i32) -> i32 {
    unsafe { libc::syscall(libc::SYS_pidfd_send_signal, fd, sig, std::ptr::null::<libc::siginfo_t>(), 0u32) as i32 }
}

pub fn run(status_only: bool) -> Result<(), String> {
    let reader = Reader::new();
    let reserve = reserve_bytes();
    if status_only {
        let workloads = reader.workloads(true);
        let ram = reader.available();
        let would_stop = decisions(&workloads, ram, reserve);
        let out = serde_json::json!({
            "workloads": workloads,
            "games": workloads,
            "availableBytes": ram,
            "wouldStop": would_stop,
        });
        println!("{}", serde_json::to_string_pretty(&out).unwrap_or_default());
        return Ok(());
    }

    let mut pending: HashMap<Workload, (i32, Option<Instant>)> = HashMap::new();
    loop {
        let active = if reader.cgroup_root.is_some()
            && pending.is_empty()
            && !reader.has_active_private_scope()
        {
            false
        } else {
            let workloads = reader.workloads(false);
            let avail = if workloads.iter().any(|w| w.kind == "private") {
                reader.available()
            } else {
                None
            };
            let reasons = decisions(&workloads, avail, reserve);
            let possible: HashMap<Workload, &'static str> = workloads
                .iter()
                .filter_map(|w| reasons.get(&w.pid).map(|&r| (w.clone(), r)))
                .collect();

            let stale: Vec<Workload> = pending
                .keys()
                .filter(|w| !possible.contains_key(*w))
                .cloned()
                .collect();
            for w in stale {
                if let Some((fd, _)) = pending.remove(&w) {
                    unsafe { libc::close(fd) };
                }
            }

            let check_env = reader.cgroup_root.is_none();
            for (w, reason) in possible {
                if !pending.contains_key(&w) {
                    let fd = pidfd_open(w.pid);
                    if fd < 0 {
                        continue;
                    }
                    let ok = reader
                        .one(w.pid, false, check_env)
                        .is_some_and(|c| c.kind == "private" && c.start == w.start);
                    if !ok {
                        unsafe { libc::close(fd) };
                        continue;
                    }
                    pidfd_send_signal(fd, libc::SIGTERM);
                    println!(
                        "Stopping private QA PID {} ({}): {reason}",
                        w.pid,
                        if w.label.is_empty() { "env" } else { &w.label }
                    );
                    pending.insert(w, (fd, Some(Instant::now() + TERM_GRACE)));
                } else if let Some((fd, deadline_opt)) = pending.get_mut(&w) {
                    if let Some(dl) = *deadline_opt {
                        if Instant::now() >= dl {
                            let ok = reader
                                .one(w.pid, false, check_env)
                                .is_some_and(|c| c.kind == "private" && c.start == w.start);
                            if ok {
                                pidfd_send_signal(*fd, libc::SIGKILL);
                                *deadline_opt = None;
                                println!(
                                    "Private QA PID {} ({}) exceeded shutdown grace period",
                                    w.pid,
                                    if w.label.is_empty() { "env" } else { &w.label }
                                );
                            }
                        }
                    }
                }
            }
            !pending.is_empty() || workloads.iter().any(|w| w.kind == "private")
        };

        thread::sleep(if active { POLL_SECONDS } else { IDLE_POLL_SECONDS });
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn decision_priority_rules() {
        let p1 = Workload { pid: 10, start: 1, kind: "private", label: "a.scope".into() };
        let p2 = Workload { pid: 11, start: 2, kind: "private", label: "b.scope".into() };
        let game = Workload { pid: 20, start: 3, kind: "interactive", label: "steam_app_123".into() };

        assert_eq!(decisions(&[p1.clone(), p2.clone()], Some(10 << 30), 4 << 30).get(&11), Some(&"another private QA workload started first"));
        assert!(!decisions(&[p1.clone(), p2.clone()], Some(10 << 30), 4 << 30).contains_key(&10));
        assert_eq!(decisions(&[p1.clone(), p2.clone()], Some(2 << 30), 4 << 30).len(), 2);
        assert_eq!(decisions(&[p1, p2, game], Some(10 << 30), 4 << 30).len(), 2);
    }
}

use std::collections::{HashMap, HashSet};
use std::env;
use std::fs::{self, OpenOptions};
use std::io::{self, Read, Write};
use std::os::unix::fs::PermissionsExt;
use std::os::unix::io::AsRawFd;
use std::path::{Path, PathBuf};
use std::process::{Child, Command, Stdio};
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::{SystemTime, UNIX_EPOCH};

use base64::engine::general_purpose::STANDARD as B64;
#[cfg(test)]
use base64::Engine;
use serde::{Deserialize, Serialize};
use serde_json::Value;
use sha2::{Digest, Sha256};

use crate::keyboard_layout::hypr_request;

static STOP_REQUESTED: AtomicBool = AtomicBool::new(false);

extern "C" fn handle_signal(_sig: libc::c_int) {
    STOP_REQUESTED.store(true, Ordering::SeqCst);
}

fn install_signal_handlers() {
    unsafe {
        let mut sa: libc::sigaction = std::mem::zeroed();
        sa.sa_sigaction = handle_signal as *const () as usize;
        libc::sigemptyset(&mut sa.sa_mask);
        sa.sa_flags = 0; // Do not set SA_RESTART so waitpid wakes immediately.
        libc::sigaction(libc::SIGTERM, &sa, std::ptr::null_mut());
        libc::sigaction(libc::SIGINT, &sa, std::ptr::null_mut());
    }
}

pub fn run_watch() -> Result<(), String> {
    install_signal_handlers();
    let self_exe = env::current_exe().map_err(|e| e.to_string())?;
    let mut children: Vec<Child> = Vec::with_capacity(2);

    for kind in ["text", "image"] {
        match Command::new("wl-paste")
            .args([
                "--type",
                kind,
                "--watch",
                self_exe.to_str().ok_or("invalid exe path")?,
                "clipboard-capture",
            ])
            .spawn()
        {
            Ok(c) => children.push(c),
            Err(e) => {
                for c in &mut children {
                    unsafe {
                        libc::kill(c.id() as libc::pid_t, libc::SIGTERM);
                    }
                    let _ = c.wait();
                }
                return Err(format!("clipboard watcher requires wl-clipboard: {e}"));
            }
        }
    }

    let mut status_err: Option<String> = None;
    while !STOP_REQUESTED.load(Ordering::SeqCst) {
        let mut raw_status: libc::c_int = 0;
        let pid = unsafe { libc::waitpid(-1, &mut raw_status, 0) };
        if pid < 0 {
            let err = io::Error::last_os_error();
            if err.raw_os_error() == Some(libc::EINTR) {
                continue;
            }
            status_err = Some(format!("waitpid failed: {err}"));
            break;
        }
        if pid > 0 {
            status_err = Some("Clipboard watcher exited; service restart required".to_string());
            break;
        }
    }

    for child in &mut children {
        if let Ok(None) = child.try_wait() {
            unsafe {
                libc::kill(child.id() as libc::pid_t, libc::SIGTERM);
            }
            let _ = child.wait();
        }
    }

    if let Some(e) = status_err {
        if !STOP_REQUESTED.load(Ordering::SeqCst) {
            return Err(e);
        }
    }
    Ok(())
}

#[derive(Debug, Default, Deserialize)]
#[serde(rename_all = "camelCase")]
struct ClipboardPolicy {
    #[serde(default)]
    paused: bool,
    #[serde(default)]
    excluded_apps: Vec<String>,
    #[serde(default)]
    max_bytes: Option<u64>,
    #[serde(default)]
    max_entries: Option<i64>,
    #[serde(default)]
    max_age_days: Option<i64>,
}

#[derive(Debug, Default, Serialize, Deserialize)]
struct PinEntry {
    data: String,
    entry: String,
}

#[derive(Debug, Default, Serialize, Deserialize)]
struct StoreData {
    #[serde(default)]
    pins: HashMap<String, PinEntry>,
    #[serde(default)]
    seen: HashMap<String, f64>,
}

fn sha256_hex(bytes: &[u8]) -> String {
    let mut h = Sha256::new();
    h.update(bytes);
    let digest = h.finalize();
    let mut out = String::with_capacity(64);
    for b in digest {
        use std::fmt::Write;
        let _ = write!(out, "{b:02x}");
    }
    out
}

fn glob_match_ci(text: &str, pattern: &str) -> bool {
    fn inner(t: &[char], p: &[char]) -> bool {
        let (mut ti, mut pi) = (0usize, 0usize);
        let mut star_pi: Option<usize> = None;
        let mut star_ti = 0usize;
        while ti < t.len() {
            if pi < p.len() && (p[pi] == '?' || p[pi] == t[ti]) {
                ti += 1;
                pi += 1;
            } else if pi < p.len() && p[pi] == '*' {
                star_pi = Some(pi);
                pi += 1;
                star_ti = ti;
            } else if let Some(sp) = star_pi {
                pi = sp + 1;
                star_ti += 1;
                ti = star_ti;
            } else {
                return false;
            }
        }
        while pi < p.len() && p[pi] == '*' {
            pi += 1;
        }
        pi == p.len()
    }
    let tc: Vec<char> = text.to_lowercase().chars().collect();
    let pc: Vec<char> = pattern.to_lowercase().chars().collect();
    inner(&tc, &pc)
}

fn capture_allowed(policy: &ClipboardPolicy, foreground: Option<&str>, state: &str) -> bool {
    if policy.paused || matches!(state, "sensitive" | "nil" | "clear") {
        return false;
    }
    let has_patterns = policy.excluded_apps.iter().any(|p| !p.is_empty());
    if has_patterns && foreground.unwrap_or("").is_empty() {
        return false;
    }
    let fg = foreground.unwrap_or("");
    !policy
        .excluded_apps
        .iter()
        .filter(|p| !p.is_empty())
        .any(|p| glob_match_ci(fg, p))
}

fn read_policy(path: &Path) -> Result<ClipboardPolicy, String> {
    if !path.exists() {
        return Ok(ClipboardPolicy::default());
    }
    let raw = fs::read_to_string(path).map_err(|e| e.to_string())?;
    let val: Value = serde_json::from_str(&raw).map_err(|e| e.to_string())?;
    let sub = val
        .get("desktopExpansion")
        .and_then(|v| v.get("clipboard"))
        .cloned()
        .unwrap_or_else(|| Value::Object(serde_json::Map::new()));
    serde_json::from_value(sub).map_err(|e| e.to_string())
}

fn foreground_app() -> Option<String> {
    let raw = hypr_request("j/activewindow").ok()?;
    let val: Value = serde_json::from_str(&raw).ok()?;
    val.get("class")
        .and_then(Value::as_str)
        .filter(|s| !s.is_empty())
        .or_else(|| {
            val.get("initialClass")
                .and_then(Value::as_str)
                .filter(|s| !s.is_empty())
        })
        .map(String::from)
}

fn run_cmd(program: &str, args: &[&str], input: Option<&[u8]>) -> Result<Vec<u8>, String> {
    let mut cmd = Command::new(program);
    cmd.args(args)
        .stdout(Stdio::piped())
        .stderr(Stdio::null());
    if input.is_some() {
        cmd.stdin(Stdio::piped());
    }
    let mut child = cmd.spawn().map_err(|e| format!("{program} failed: {e}"))?;
    if let Some(bytes) = input {
        if let Some(mut stdin) = child.stdin.take() {
            let _ = stdin.write_all(bytes);
        }
    }
    let output = child
        .wait_with_output()
        .map_err(|e| format!("{program} wait failed: {e}"))?;
    if !output.status.success() {
        return Err(format!("{program} exited with {}", output.status));
    }
    Ok(output.stdout)
}

fn save_store(dir: &Path, path: &Path, data: &StoreData) -> Result<(), String> {
    let tmp = dir.join(format!("state.tmp.{}", std::process::id()));
    let bytes = serde_json::to_vec(data).map_err(|e| e.to_string())?;
    {
        let mut f = OpenOptions::new()
            .create(true)
            .write(true)
            .truncate(true)
            .open(&tmp)
            .map_err(|e| e.to_string())?;
        f.write_all(&bytes).map_err(|e| e.to_string())?;
        f.sync_all().map_err(|e| e.to_string())?;
    }
    fs::rename(&tmp, path).map_err(|e| {
        let _ = fs::remove_file(&tmp);
        e.to_string()
    })
}

fn retention_plan(
    store: &StoreData,
    rows: &[(String, Vec<u8>)],
    policy: &ClipboardPolicy,
    now: f64,
) -> Vec<String> {
    let age = (policy.max_age_days.unwrap_or(0).max(0) as f64) * 86400.0;
    let limit = policy.max_entries.unwrap_or(0).max(0) as usize;
    let unpinned: Vec<(&str, String)> = rows
        .iter()
        .filter_map(|(entry, content)| {
            let key = sha256_hex(content);
            (!store.pins.contains_key(&key)).then_some((entry.as_str(), key))
        })
        .collect();

    let mut expired: HashSet<&str> = HashSet::new();
    if age > 0.0 {
        for (entry, key) in &unpinned {
            if let Some(&ts) = store.seen.get(key) {
                if now - ts > age {
                    expired.insert(*entry);
                }
            }
        }
    }
    if limit > 0 {
        let remaining: Vec<&str> = unpinned
            .iter()
            .map(|(e, _)| *e)
            .filter(|e| !expired.contains(e))
            .collect();
        if remaining.len() > limit {
            for e in &remaining[limit..] {
                expired.insert(*e);
            }
        }
    }
    rows.iter()
        .filter(|(e, _)| expired.contains(e.as_str()))
        .map(|(e, _)| e.clone())
        .collect()
}

fn cliphist_rows() -> Result<Vec<(String, Vec<u8>)>, String> {
    let list_raw = run_cmd("cliphist", &["list"], None)?;
    let list_str = String::from_utf8_lossy(&list_raw);
    let mut rows = Vec::new();
    for line in list_str.lines() {
        if line.is_empty() {
            continue;
        }
        let decoded = run_cmd("cliphist", &["decode"], Some(line.as_bytes()))?;
        rows.push((line.to_string(), decoded));
    }
    Ok(rows)
}

fn now_secs() -> f64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs_f64())
        .unwrap_or(0.0)
}

pub fn run_capture() -> Result<(), String> {
    let home = env::var_os("HOME")
        .map(PathBuf::from)
        .unwrap_or_else(|| PathBuf::from("/"));
    let cfg_base = env::var_os("XDG_CONFIG_HOME")
        .filter(|s| !s.is_empty())
        .map(PathBuf::from)
        .unwrap_or_else(|| home.join(".config"));
    let state_base = env::var_os("XDG_STATE_HOME")
        .filter(|s| !s.is_empty())
        .map(PathBuf::from)
        .unwrap_or_else(|| home.join(".local/state"));

    let config_path = cfg_base.join("illogical-impulse/config.json");
    let state_dir = state_base.join("illogical-impulse/clipboard");
    fs::create_dir_all(&state_dir).map_err(|e| e.to_string())?;
    let _ = fs::set_permissions(&state_dir, fs::Permissions::from_mode(0o700));

    let lock_path = state_dir.join("lock");
    let lock_file = OpenOptions::new()
        .create(true)
        .read(true)
        .write(true)
        .truncate(false)
        .open(&lock_path)
        .map_err(|e| e.to_string())?;
    let _ = fs::set_permissions(&lock_path, fs::Permissions::from_mode(0o600));
    if unsafe { libc::flock(lock_file.as_raw_fd(), libc::LOCK_EX) } != 0 {
        return Err("failed to lock clipboard state".to_string());
    }

    let state_path = state_dir.join("state.json");
    let mut store: StoreData = if state_path.exists() {
        let raw = fs::read_to_string(&state_path).map_err(|e| e.to_string())?;
        serde_json::from_str(&raw).map_err(|e| e.to_string())?
    } else {
        StoreData::default()
    };

    let policy = read_policy(&config_path)?;
    let has_excluded = policy.excluded_apps.iter().any(|p| !p.is_empty());
    let fg = if has_excluded { foreground_app() } else { None };
    let clip_state = env::var("CLIPBOARD_STATE").unwrap_or_else(|_| "data".to_string());
    if !capture_allowed(&policy, fg.as_deref(), &clip_state) {
        return Ok(());
    }

    let max_bytes = policy.max_bytes.unwrap_or(16_777_216);
    let mut content = Vec::new();
    io::stdin()
        .take(max_bytes.saturating_add(1))
        .read_to_end(&mut content)
        .map_err(|e| e.to_string())?;
    if content.is_empty() || (content.len() as u64) > max_bytes {
        return Ok(());
    }

    run_cmd("cliphist", &["store"], Some(&content))?;
    store.seen.insert(sha256_hex(&content), now_secs());
    save_store(&state_dir, &state_path, &store)?;

    if policy.max_entries.unwrap_or(0) > 0 || policy.max_age_days.unwrap_or(0) > 0 {
        let rows = cliphist_rows()?;
        let selected = retention_plan(&store, &rows, &policy, now_secs());
        if !selected.is_empty() {
            for entry in &selected {
                let _ = run_cmd("cliphist", &["delete"], Some(entry.as_bytes()));
            }
            let remaining = cliphist_rows()?;
            let hashes: HashSet<String> = remaining.iter().map(|(_, c)| sha256_hex(c)).collect();
            store.seen.retain(|k, _| hashes.contains(k));
            save_store(&state_dir, &state_path, &store)?;
        }
    }

    let qs_cfg = env::var("qsConfig").unwrap_or_else(|_| "ii".to_string());
    let _ = run_cmd("qs", &["-c", &qs_cfg, "ipc", "call", "cliphistService", "update"], None);
    let _ = B64; // keep base64 dependency validated for StoreData pins schema compatibility
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn policy_glob_and_sensitive_states() {
        let mut p = ClipboardPolicy::default();
        assert!(capture_allowed(&p, Some("kitty"), "data"));
        assert!(!capture_allowed(&p, Some("kitty"), "sensitive"));
        assert!(!capture_allowed(&p, Some("kitty"), "clear"));
        p.excluded_apps = vec!["*Keepass*".into(), "Bitwarden".into()];
        assert!(!capture_allowed(&p, Some("org.keepassxc.KeePassXC"), "data"));
        assert!(!capture_allowed(&p, Some("bitwarden"), "data"));
        assert!(!capture_allowed(&p, None, "data"));
        assert!(capture_allowed(&p, Some("firefox"), "data"));
    }

    #[test]
    fn retention_keeps_pinned_and_prunes_oldest_unpinned() {
        let mut store = StoreData::default();
        let pinned_bytes = b"keep-me".to_vec();
        store.pins.insert(
            sha256_hex(&pinned_bytes),
            PinEntry {
                data: B64.encode(&pinned_bytes),
                entry: "1\tkeep-me".into(),
            },
        );
        let rows = vec![
            ("1\tkeep-me".into(), pinned_bytes),
            ("2\tnew".into(), b"new".to_vec()),
            ("3\told".into(), b"old".to_vec()),
        ];
        store.seen.insert(sha256_hex(b"old"), 10.0);
        let p = ClipboardPolicy {
            max_entries: Some(1),
            ..Default::default()
        };
        assert_eq!(retention_plan(&store, &rows, &p, 100.0), vec!["3\told"]);
    }
}

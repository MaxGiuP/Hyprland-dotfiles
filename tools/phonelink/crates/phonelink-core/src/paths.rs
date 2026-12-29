use std::env;
use std::fs;
use std::os::unix::fs::PermissionsExt;
use std::path::{Path, PathBuf};

use anyhow::{Context, Result};

pub fn home_dir() -> PathBuf {
    env::var_os("HOME")
        .map(PathBuf::from)
        .unwrap_or_else(|| PathBuf::from("/tmp"))
}

pub fn runtime_bridge_dir() -> PathBuf {
    let runtime = env::var_os("XDG_RUNTIME_DIR")
        .map(PathBuf::from)
        .unwrap_or_else(|| PathBuf::from(format!("/run/user/{}", unsafe { libc::geteuid() })));
    runtime.join("linmax-desktop-bridge")
}

pub fn ensure_runtime_bridge_dir() -> Result<PathBuf> {
    let dir = runtime_bridge_dir();
    if !dir.exists() {
        fs::create_dir_all(&dir)
            .with_context(|| format!("create runtime bridge dir {}", dir.display()))?;
    }
    let _ = fs::set_permissions(&dir, fs::Permissions::from_mode(0o700));
    Ok(dir)
}

pub fn socket_path() -> PathBuf {
    runtime_bridge_dir().join("phonelink.sock")
}

pub fn phonelink_state_path() -> PathBuf {
    runtime_bridge_dir().join("phonelink.json")
}

pub fn kdeconnect_compat_state_path() -> PathBuf {
    runtime_bridge_dir().join("kdeconnect.json")
}

pub fn config_path() -> PathBuf {
    let base = env::var_os("XDG_CONFIG_HOME")
        .map(PathBuf::from)
        .unwrap_or_else(|| home_dir().join(".config"));
    base.join("phonelink/config.json")
}

pub fn cache_dir() -> PathBuf {
    let base = env::var_os("XDG_CACHE_HOME")
        .map(PathBuf::from)
        .unwrap_or_else(|| home_dir().join(".cache"));
    base.join("phonelink")
}

pub fn downloads_cache_dir() -> PathBuf {
    cache_dir().join("downloads")
}

pub fn photos_cache_dir() -> PathBuf {
    cache_dir().join("photos")
}

pub fn thumbs_cache_dir() -> PathBuf {
    cache_dir().join("thumbs")
}

pub fn google_web_data_dir() -> PathBuf {
    let base = env::var_os("XDG_DATA_HOME")
        .map(PathBuf::from)
        .unwrap_or_else(|| home_dir().join(".local/share"));
    base.join("phonelink/google-web/data")
}

pub fn google_web_cache_dir() -> PathBuf {
    cache_dir().join("google-web/cache")
}

pub fn google_web_cookies_path() -> PathBuf {
    let base = env::var_os("XDG_DATA_HOME")
        .map(PathBuf::from)
        .unwrap_or_else(|| home_dir().join(".local/share"));
    base.join("phonelink/google-web/cookies.sqlite")
}

pub fn colors_json_path() -> PathBuf {
    let state = env::var_os("XDG_STATE_HOME")
        .map(PathBuf::from)
        .unwrap_or_else(|| home_dir().join(".local/state"));
    state.join("quickshell/user/generated/colors.json")
}

pub fn pictures_dir() -> PathBuf {
    home_dir().join("Pictures")
}

pub fn default_download_dir() -> PathBuf {
    home_dir().join("Downloads/Pixel10")
}

pub fn expand_tilde(input: &str) -> PathBuf {
    if let Some(rest) = input.strip_prefix("~/") {
        home_dir().join(rest)
    } else if input == "~" {
        home_dir()
    } else {
        PathBuf::from(input)
    }
}

pub fn atomic_write(path: &Path, bytes: &[u8]) -> Result<()> {
    if let Some(parent) = path.parent() {
        fs::create_dir_all(parent)
            .with_context(|| format!("create parent dir {}", parent.display()))?;
    }
    let pid = std::process::id();
    let nanos = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_nanos())
        .unwrap_or(0);
    let tmp = path.with_extension(format!("tmp.{pid}.{nanos}"));
    fs::write(&tmp, bytes).with_context(|| format!("write temp file {}", tmp.display()))?;
    fs::rename(&tmp, path)
        .with_context(|| format!("rename {} -> {}", tmp.display(), path.display()))?;
    Ok(())
}

pub fn atomic_write_json<T: serde::Serialize>(path: &Path, value: &T) -> Result<String> {
    let mut json = serde_json::to_string(value).context("serialize JSON")?;
    json.push('\n');
    atomic_write(path, json.as_bytes())?;
    Ok(json)
}

pub fn fnv1a_hex(input: &str) -> String {
    let mut hash: u64 = 0xcbf29ce484222325;
    for b in input.as_bytes() {
        hash ^= *b as u64;
        hash = hash.wrapping_mul(0x100000001b3);
    }
    format!("{hash:016x}")
}

pub fn now_ms() -> i64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_millis() as i64)
        .unwrap_or(0)
}

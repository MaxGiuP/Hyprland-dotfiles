use std::fs;
use std::path::PathBuf;
use std::process::Stdio;
use std::time::Duration;

use anyhow::{anyhow, Context, Result};
use phonelink_core::paths::{
    default_download_dir, fnv1a_hex, photos_cache_dir, thumbs_cache_dir,
};
use phonelink_core::{AndroidAppItem, PhotoItem, RemoteFileItem};
use tokio::process::Command;
use tokio::time::timeout;

use crate::telemetry::pretty_app_name;

pub fn parse_scrcpy_list_apps(output: &str, pinned: &[String]) -> Vec<AndroidAppItem> {
    let mut apps = Vec::new();
    for raw in output.lines() {
        let trimmed = raw.trim_start();
        let (system, rest) = if let Some(r) = trimmed.strip_prefix("* ") {
            (false, r)
        } else if let Some(r) = trimmed.strip_prefix("- ") {
            (true, r)
        } else {
            continue;
        };
        let rest = rest.trim();
        let Some((name, package)) = rest.rsplit_once(char::is_whitespace) else {
            continue;
        };
        let pkg = package.trim();
        if !pkg.contains('.') {
            continue;
        }
        apps.push(AndroidAppItem {
            name: name.trim().to_string(),
            package: pkg.to_string(),
            system,
            pinned: pinned.iter().any(|p| p == pkg),
        });
    }
    apps.sort_by(|a, b| {
        b.pinned
            .cmp(&a.pinned)
            .then_with(|| a.system.cmp(&b.system))
            .then_with(|| a.name.to_lowercase().cmp(&b.name.to_lowercase()))
    });
    apps
}

pub async fn list_installed_apps(serial: &str, pinned: &[String]) -> Vec<AndroidAppItem> {
    let mut cmd = Command::new("scrcpy");
    cmd.args(["-s", serial, "--list-apps"])
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .kill_on_drop(true);
    if let Ok(Ok(out)) = timeout(Duration::from_secs(9), cmd.output()).await {
        let parsed = parse_scrcpy_list_apps(&String::from_utf8_lossy(&out.stdout), pinned);
        if !parsed.is_empty() {
            return parsed;
        }
    }

    // Fallback: adb pm list packages -3
    let mut pm = Command::new("adb");
    pm.args(["-s", serial, "shell", "pm", "list", "packages", "-3"])
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .kill_on_drop(true);
    let Ok(Ok(out)) = timeout(Duration::from_secs(5), pm.output()).await else {
        return Vec::new();
    };
    let mut apps: Vec<AndroidAppItem> = String::from_utf8_lossy(&out.stdout)
        .lines()
        .filter_map(|line| {
            let pkg = line.trim().strip_prefix("package:")?.trim();
            if pkg.is_empty() {
                return None;
            }
            Some(AndroidAppItem {
                name: pretty_app_name(pkg),
                package: pkg.to_string(),
                system: false,
                pinned: pinned.iter().any(|p| p == pkg),
            })
        })
        .collect();
    apps.sort_by(|a, b| {
        b.pinned
            .cmp(&a.pinned)
            .then_with(|| a.name.to_lowercase().cmp(&b.name.to_lowercase()))
    });
    apps
}

pub async fn list_recent_photos(serial: &str, limit: usize) -> Vec<PhotoItem> {
    let script = format!(
        "ls -1t /sdcard/DCIM/Camera/*.jpg /sdcard/DCIM/Camera/*.jpeg /sdcard/DCIM/Camera/*.png /sdcard/Pictures/Screenshots/*.png 2>/dev/null | head -n {limit} | while IFS= read -r f; do stat -c '%n|%s|%Y' \"$f\" 2>/dev/null; done"
    );
    let mut cmd = Command::new("adb");
    cmd.args(["-s", serial, "shell", &script])
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .kill_on_drop(true);
    let Ok(Ok(out)) = timeout(Duration::from_secs(6), cmd.output()).await else {
        return Vec::new();
    };
    let thumbs_dir = thumbs_cache_dir();
    let photos_dir = photos_cache_dir();

    String::from_utf8_lossy(&out.stdout)
        .lines()
        .filter_map(|line| {
            let mut parts = line.trim().splitn(3, '|');
            let remote_path = parts.next()?.trim().to_string();
            let size_bytes = parts.next()?.trim().parse::<u64>().unwrap_or(0);
            let modified_ts = parts.next()?.trim().parse::<i64>().unwrap_or(0);
            if remote_path.is_empty() {
                return None;
            }
            let name = remote_path
                .rsplit('/')
                .next()
                .unwrap_or(&remote_path)
                .to_string();
            let hash = fnv1a_hex(&remote_path);
            let thumb_candidate = thumbs_dir.join(format!("{hash}.jpg"));
            let full_candidate = photos_dir.join(format!("{hash}_{name}"));
            Some(PhotoItem {
                remote_path,
                name,
                modified_ts,
                size_bytes,
                local_thumb: thumb_candidate
                    .exists()
                    .then(|| thumb_candidate.to_string_lossy().to_string()),
                local_full: full_candidate
                    .exists()
                    .then(|| full_candidate.to_string_lossy().to_string()),
            })
        })
        .collect()
}

pub async fn ensure_photo_thumbnail(serial: &str, remote_path: &str) -> Result<String> {
    let photos_dir = photos_cache_dir();
    let thumbs_dir = thumbs_cache_dir();
    fs::create_dir_all(&photos_dir).context("create photos cache dir")?;
    fs::create_dir_all(&thumbs_dir).context("create thumbs cache dir")?;

    let name = remote_path.rsplit('/').next().unwrap_or("photo.jpg");
    let hash = fnv1a_hex(remote_path);
    let full_path = photos_dir.join(format!("{hash}_{name}"));
    let thumb_path = thumbs_dir.join(format!("{hash}.jpg"));

    if thumb_path.exists() {
        return Ok(thumb_path.to_string_lossy().to_string());
    }

    if !full_path.exists() {
        let mut pull = Command::new("adb");
        pull.args([
            "-s",
            serial,
            "pull",
            remote_path,
            &full_path.to_string_lossy(),
        ])
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::piped())
        .kill_on_drop(true);
        let out = timeout(Duration::from_secs(20), pull.output())
            .await
            .map_err(|_| anyhow!("photo pull timed out"))?
            .context("spawn adb pull")?;
        if !out.status.success() {
            return Err(anyhow!(
                "adb pull failed: {}",
                String::from_utf8_lossy(&out.stderr).trim()
            ));
        }
    }

    let mut ff = Command::new("ffmpeg");
    ff.args([
        "-y",
        "-loglevel",
        "error",
        "-i",
        &full_path.to_string_lossy(),
        "-frames:v",
        "1",
        "-vf",
        "scale=360:-1",
        &thumb_path.to_string_lossy(),
    ])
    .stdin(Stdio::null())
    .stdout(Stdio::null())
    .stderr(Stdio::piped())
    .kill_on_drop(true);
    let out = timeout(Duration::from_secs(10), ff.output())
        .await
        .map_err(|_| anyhow!("ffmpeg thumbnail timed out"))?
        .context("spawn ffmpeg")?;
    if !out.status.success() {
        return Ok(full_path.to_string_lossy().to_string());
    }
    Ok(thumb_path.to_string_lossy().to_string())
}

pub async fn list_remote_dir(serial: &str, path: &str) -> Result<Vec<RemoteFileItem>> {
    let clean = path.trim_end_matches('/');
    let dir = if clean.is_empty() { "/sdcard" } else { clean };
    let escaped = dir.replace('\'', "'\\''");
    let script = format!(
        "for f in '{escaped}'/*; do [ -e \"$f\" ] || continue; stat -c '%F|%s|%Y|%n' \"$f\" 2>/dev/null; done | head -n 150"
    );
    let mut cmd = Command::new("adb");
    cmd.args(["-s", serial, "shell", &script])
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .kill_on_drop(true);
    let out = timeout(Duration::from_secs(6), cmd.output())
        .await
        .map_err(|_| anyhow!("list_remote_dir timed out"))?
        .context("spawn adb shell ls")?;
    if !out.status.success() {
        return Err(anyhow!("{}", String::from_utf8_lossy(&out.stderr).trim()));
    }
    let mut items: Vec<RemoteFileItem> = String::from_utf8_lossy(&out.stdout)
        .lines()
        .filter_map(|line| {
            let mut parts = line.trim().splitn(4, '|');
            let kind = parts.next()?.trim();
            let size_bytes = parts.next()?.trim().parse::<u64>().unwrap_or(0);
            let modified_ts = parts.next()?.trim().parse::<i64>().unwrap_or(0);
            let full = parts.next()?.trim().to_string();
            let name = full.rsplit('/').next().unwrap_or(&full).to_string();
            Some(RemoteFileItem {
                path: full,
                name,
                is_dir: kind.contains("directory"),
                size_bytes,
                modified_ts,
            })
        })
        .collect();
    items.sort_by(|a, b| {
        b.is_dir
            .cmp(&a.is_dir)
            .then_with(|| a.name.to_lowercase().cmp(&b.name.to_lowercase()))
    });
    Ok(items)
}

pub async fn push_files(serial: &str, local_paths: &[String], remote_dir: &str) -> Result<String> {
    if local_paths.is_empty() {
        return Err(anyhow!("No files specified"));
    }
    let target = if remote_dir.trim().is_empty() {
        "/sdcard/Download"
    } else {
        remote_dir.trim()
    };
    let mut count = 0usize;
    for path in local_paths {
        let mut cmd = Command::new("adb");
        cmd.args(["-s", serial, "push", path, target])
            .stdin(Stdio::null())
            .stdout(Stdio::piped())
            .stderr(Stdio::piped())
            .kill_on_drop(true);
        let out = timeout(Duration::from_secs(120), cmd.output())
            .await
            .map_err(|_| anyhow!("adb push timed out for {path}"))?
            .context("spawn adb push")?;
        if !out.status.success() {
            return Err(anyhow!(
                "Push failed for {path}: {}",
                String::from_utf8_lossy(&out.stderr).trim()
            ));
        }
        count += 1;
    }
    Ok(format!("Sent {count} file(s) to {target}"))
}

pub async fn pull_file(
    serial: &str,
    remote_path: &str,
    local_dir: Option<&str>,
    to_clipboard: bool,
) -> Result<String> {
    let dest_dir = local_dir
        .filter(|s| !s.trim().is_empty())
        .map(PathBuf::from)
        .unwrap_or_else(default_download_dir);
    fs::create_dir_all(&dest_dir).context("create download dir")?;
    let name = remote_path.rsplit('/').next().unwrap_or("file");
    let dest = dest_dir.join(name);

    let mut cmd = Command::new("adb");
    cmd.args(["-s", serial, "pull", remote_path, &dest.to_string_lossy()])
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .kill_on_drop(true);
    let out = timeout(Duration::from_secs(120), cmd.output())
        .await
        .map_err(|_| anyhow!("adb pull timed out"))?
        .context("spawn adb pull")?;
    if !out.status.success() {
        return Err(anyhow!(
            "Pull failed: {}",
            String::from_utf8_lossy(&out.stderr).trim()
        ));
    }

    if to_clipboard {
        let lower = name.to_lowercase();
        let mime = if lower.ends_with(".png") {
            "image/png"
        } else if lower.ends_with(".jpg") || lower.ends_with(".jpeg") {
            "image/jpeg"
        } else {
            "application/octet-stream"
        };
        if let Ok(bytes) = fs::read(&dest) {
            if mime.starts_with("image/") {
                let mut cp = Command::new("wl-copy");
                cp.args(["--type", mime])
                    .stdin(Stdio::piped())
                    .stdout(Stdio::null())
                    .stderr(Stdio::null());
                if let Ok(mut child) = cp.spawn() {
                    if let Some(mut stdin) = child.stdin.take() {
                        use tokio::io::AsyncWriteExt;
                        let _ = stdin.write_all(&bytes).await;
                    }
                    let _ = child.wait().await;
                }
            }
        }
    }

    Ok(dest.to_string_lossy().to_string())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_scrcpy_list_apps_output() {
        let sample = "\
 * WhatsApp                        com.whatsapp
 * Messages                        com.google.android.apps.messaging
 - Settings                        com.android.settings
 * Instagram                       com.instagram.android
";
        let apps = parse_scrcpy_list_apps(sample, &["com.instagram.android".into()]);
        assert_eq!(apps.len(), 4);
        assert_eq!(apps[0].package, "com.instagram.android");
        assert!(apps[0].pinned);
        assert!(!apps[3].system || apps[3].package == "com.android.settings");
        assert_eq!(apps[3].package, "com.android.settings");
    }
}

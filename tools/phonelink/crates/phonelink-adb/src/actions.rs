use std::fs;
use std::io::Write;
use std::process::{Child, ChildStdin, Command as StdCommand, Stdio};
use std::sync::Mutex;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use anyhow::{anyhow, Context, Result};
use phonelink_core::paths::pictures_dir;
use tokio::io::AsyncWriteExt;
use tokio::process::Command;
use tokio::time::timeout;

fn spawn_detached(program: &str, args: &[String]) -> Result<()> {
    StdCommand::new(program)
        .args(args)
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn()
        .with_context(|| format!("launch {program}"))?;
    Ok(())
}

pub fn launch_scrcpy_mirror(serial: &str, turn_screen_off: bool, max_fps: u16) -> Result<()> {
    let fps = if max_fps == 0 { 120 } else { max_fps };
    let mut args = vec![
        "-s".into(),
        serial.into(),
        "--window-title=Pixel 10 — Phone Link".into(),
        "--video-codec=h265".into(),
        "--audio-codec=opus".into(),
        format!("--max-fps={fps}"),
        "--stay-awake".into(),
    ];
    if turn_screen_off {
        args.push("--turn-screen-off".into());
    }
    spawn_detached("scrcpy", &args)
}

pub fn launch_scrcpy_app(
    serial: &str,
    package: &str,
    app_name: &str,
    virtual_display: bool,
) -> Result<()> {
    let title = if app_name.trim().is_empty() {
        package
    } else {
        app_name.trim()
    };
    let mut args = vec![
        "-s".into(),
        serial.into(),
        format!("--window-title={title} — Pixel 10"),
        "--audio-codec=opus".into(),
    ];
    if virtual_display {
        args.push("--new-display=1080x2400/420".into());
        args.push("--flex-display".into());
        args.push(format!("--start-app=+{package}"));
    } else {
        args.push(format!("--start-app={package}"));
    }
    spawn_detached("scrcpy", &args)
}

pub fn launch_continuity_camera(serial: &str, facing: &str) -> Result<()> {
    let side = if facing.eq_ignore_ascii_case("front") {
        "front"
    } else {
        "back"
    };
    let args = vec![
        "-s".into(),
        serial.into(),
        format!("--window-title=Pixel 10 Camera ({side})"),
        "--video-source=camera".into(),
        format!("--camera-facing={side}"),
        "--camera-fps=60".into(),
    ];
    spawn_detached("scrcpy", &args)
}

pub async fn capture_screenshot(serial: &str, to_clipboard: bool) -> Result<String> {
    let mut cmd = Command::new("adb");
    cmd.args(["-s", serial, "exec-out", "screencap", "-p"])
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .kill_on_drop(true);
    let out = timeout(Duration::from_secs(8), cmd.output())
        .await
        .map_err(|_| anyhow!("screencap timed out"))?
        .context("spawn adb screencap")?;
    if !out.status.success() || out.stdout.is_empty() {
        return Err(anyhow!(
            "screencap failed: {}",
            String::from_utf8_lossy(&out.stderr).trim()
        ));
    }

    let pics = pictures_dir();
    fs::create_dir_all(&pics).context("create Pictures directory")?;
    let ts = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0);
    let path = pics.join(format!("Pixel10_Screenshot_{ts}.png"));
    fs::write(&path, &out.stdout).context("write screenshot PNG")?;

    if to_clipboard {
        let mut cp = Command::new("wl-copy");
        cp.args(["--type", "image/png"])
            .stdin(Stdio::piped())
            .stdout(Stdio::null())
            .stderr(Stdio::null());
        if let Ok(mut child) = cp.spawn() {
            if let Some(mut stdin) = child.stdin.take() {
                let _ = stdin.write_all(&out.stdout).await;
            }
            let _ = child.wait().await;
        }
    }

    Ok(path.to_string_lossy().to_string())
}

pub async fn capture_screencap_bytes(serial: &str) -> Result<Vec<u8>> {
    let mut cmd = Command::new("adb");
    cmd.args(["-s", serial, "exec-out", "screencap", "-p"])
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .kill_on_drop(true);
    let out = timeout(Duration::from_secs(6), cmd.output())
        .await
        .map_err(|_| anyhow!("screencap timed out"))?
        .context("spawn screencap")?;
    if !out.status.success() || out.stdout.is_empty() {
        return Err(anyhow!("screencap returned empty output"));
    }
    Ok(out.stdout)
}

pub async fn push_clipboard(serial: &str, text: Option<&str>) -> Result<String> {
    let payload = match text {
        Some(t) if !t.is_empty() => t.to_string(),
        _ => {
            let mut paste = Command::new("wl-paste");
            paste
                .args(["--no-newline"])
                .stdin(Stdio::null())
                .stdout(Stdio::piped())
                .stderr(Stdio::null());
            let out = timeout(Duration::from_secs(2), paste.output())
                .await
                .map_err(|_| anyhow!("wl-paste timed out"))?
                .context("spawn wl-paste")?;
            String::from_utf8_lossy(&out.stdout).to_string()
        }
    };
    if payload.is_empty() {
        return Err(anyhow!("Desktop clipboard is empty"));
    }

    // Escape for adb input text (handles spaces and common punctuation)
    let escaped = escape_adb_input_text(&payload);
    let shell_cmd = format!(
        "cmd clipboard set text '{}' >/dev/null 2>&1 || input text \"{}\"",
        payload.replace('\'', "'\\''"),
        escaped
    );
    adb_shell_quick(serial, &shell_cmd).await?;
    Ok("Clipboard pushed to Pixel 10".to_string())
}

pub async fn pull_clipboard(serial: &str) -> Result<String> {
    let out = adb_shell_quick_out(serial, "cmd clipboard get-text 2>/dev/null || echo ''").await?;
    let trimmed = out.trim_end().to_string();
    if !trimmed.is_empty() {
        let mut cp = Command::new("wl-copy");
        cp.stdin(Stdio::piped())
            .stdout(Stdio::null())
            .stderr(Stdio::null());
        if let Ok(mut child) = cp.spawn() {
            if let Some(mut stdin) = child.stdin.take() {
                let _ = stdin.write_all(trimmed.as_bytes()).await;
            }
            let _ = child.wait().await;
        }
    }
    Ok(trimmed)
}

fn escape_adb_input_text(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    for c in s.chars() {
        match c {
            ' ' => out.push_str("%s"),
            '"' | '\\' | '$' | '`' | '&' | ';' | '|' | '<' | '>' | '(' | ')' => {
                out.push('\\');
                out.push(c);
            }
            '\n' | '\r' => out.push_str("%s"),
            _ => out.push(c),
        }
    }
    out
}

pub async fn ring_phone(serial: &str) -> Result<()> {
    let script = "input keyevent 224; cmd media_session volume --stream 3 --set 15 >/dev/null 2>&1; cmd notification post -S bigtext -t 'Phone Link' 'find_me' 'Finding your Pixel 10 from Arch Linux' >/dev/null 2>&1; am start -a android.intent.action.VIEW -d 'content://settings/system/ringtone' >/dev/null 2>&1 || true";
    adb_shell_quick(serial, script).await
}

pub async fn ping_phone(serial: &str, message: &str) -> Result<()> {
    let msg = if message.trim().is_empty() {
        "Ping from Phone Link"
    } else {
        message.trim()
    }
    .replace('\'', "'\\''");
    let script = format!(
        "cmd notification post -S bigtext -t 'Phone Link' 'ping' '{msg}' >/dev/null 2>&1"
    );
    adb_shell_quick(serial, &script).await
}

pub async fn lock_phone(serial: &str, lock: bool) -> Result<()> {
    let keycode = if lock { 223 } else { 224 };
    adb_shell_quick(serial, &format!("input keyevent {keycode}")).await
}

pub async fn media_control(serial: &str, action: &str, volume: Option<i32>) -> Result<()> {
    let cmd = match action {
        "play-pause" | "toggle" => "input keyevent 85".to_string(),
        "play" => "input keyevent 126".to_string(),
        "pause" => "input keyevent 127".to_string(),
        "next" => "input keyevent 87".to_string(),
        "prev" | "previous" => "input keyevent 88".to_string(),
        "volume" => {
            let pct = volume.unwrap_or(50).clamp(0, 100);
            let step = (pct as f32 / 100.0 * 15.0).round() as i32;
            format!("cmd media_session volume --stream 3 --set {step} >/dev/null 2>&1")
        }
        other => return Err(anyhow!("Unknown media action: {other}")),
    };
    adb_shell_quick(serial, &cmd).await
}

pub async fn adb_shell_quick(serial: &str, script: &str) -> Result<()> {
    let _ = adb_shell_quick_out(serial, script).await?;
    Ok(())
}

pub async fn adb_shell_quick_out(serial: &str, script: &str) -> Result<String> {
    let mut cmd = Command::new("adb");
    cmd.args(["-s", serial, "shell", script])
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .kill_on_drop(true);
    let out = timeout(Duration::from_secs(4), cmd.output())
        .await
        .map_err(|_| anyhow!("adb shell command timed out"))?
        .context("spawn adb shell")?;
    if !out.status.success() {
        return Err(anyhow!("{}", String::from_utf8_lossy(&out.stderr).trim()));
    }
    Ok(String::from_utf8_lossy(&out.stdout).to_string())
}

struct InputShellInner {
    serial: String,
    child: Child,
    stdin: ChildStdin,
}

/// Persistent `adb -s <serial> shell` stdin pipe for <15ms touch/swipe/key injection
/// inside the embedded GTK4 Pixel 10 bezel.
pub struct PersistentInputShell {
    inner: Mutex<Option<InputShellInner>>,
}

impl Default for PersistentInputShell {
    fn default() -> Self {
        Self::new()
    }
}

impl PersistentInputShell {
    pub fn new() -> Self {
        Self {
            inner: Mutex::new(None),
        }
    }

    pub fn send_line(&self, serial: &str, line: &str) {
        if serial.is_empty() {
            return;
        }
        let Ok(mut guard) = self.inner.lock() else {
            return;
        };
        let needs_respawn = match guard.as_mut() {
            Some(s) if s.serial == serial => s.child.try_wait().ok().flatten().is_some(),
            _ => true,
        };
        if needs_respawn {
            if let Some(mut old) = guard.take() {
                let _ = old.child.kill();
                let _ = old.child.wait();
            }
            let Ok(mut child) = StdCommand::new("adb")
                .args(["-s", serial, "shell"])
                .stdin(Stdio::piped())
                .stdout(Stdio::null())
                .stderr(Stdio::null())
                .spawn()
            else {
                return;
            };
            let Some(stdin) = child.stdin.take() else {
                let _ = child.kill();
                return;
            };
            *guard = Some(InputShellInner {
                serial: serial.to_string(),
                child,
                stdin,
            });
        }
        if let Some(shell) = guard.as_mut() {
            if writeln!(shell.stdin, "{line}").is_err() || shell.stdin.flush().is_err() {
                let _ = shell.child.kill();
                let _ = shell.child.wait();
                *guard = None;
            }
        }
    }

    pub fn tap(&self, serial: &str, x: u32, y: u32) {
        self.send_line(serial, &format!("input tap {x} {y}"));
    }

    pub fn swipe(&self, serial: &str, x1: u32, y1: u32, x2: u32, y2: u32, duration_ms: u32) {
        self.send_line(
            serial,
            &format!("input swipe {x1} {y1} {x2} {y2} {duration_ms}"),
        );
    }

    pub fn keyevent(&self, serial: &str, code: u32) {
        self.send_line(serial, &format!("input keyevent {code}"));
    }
}

impl Drop for PersistentInputShell {
    fn drop(&mut self) {
        if let Ok(mut guard) = self.inner.lock() {
            if let Some(mut s) = guard.take() {
                let _ = s.child.kill();
                let _ = s.child.wait();
            }
        }
    }
}

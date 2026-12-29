use std::env;
use std::fs::{self, OpenOptions};
use std::io::{Read, Write};
use std::os::unix::io::AsRawFd;
use std::os::unix::net::UnixStream;
use std::path::PathBuf;
use std::process::Command;
use std::time::Duration;

use serde::Deserialize;

#[derive(Debug, Clone, Deserialize)]
struct Keyboard {
    #[serde(default)]
    name: String,
    #[serde(default)]
    main: bool,
    #[serde(default)]
    layout: String,
    #[serde(default)]
    variant: String,
    #[serde(default)]
    options: String,
    #[serde(default)]
    active_layout_index: Option<i64>,
}

#[derive(Debug, Deserialize)]
struct Devices {
    #[serde(default)]
    keyboards: Vec<Keyboard>,
}

#[derive(Debug, PartialEq, Eq)]
pub enum SwitchCmd {
    None,
    All(usize),
    Batch(Vec<(String, usize)>),
}

fn profile(kb: &Keyboard) -> (&str, &str, &str) {
    (&kb.layout, &kb.variant, &kb.options)
}

fn valid_device_name(name: &str) -> bool {
    !name.is_empty()
        && name != "all"
        && name
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'_' | b'.' | b'+' | b':' | b'-'))
}

fn next_group(keyboards: &[Keyboard]) -> Result<SwitchCmd, String> {
    let mut main = keyboards
        .iter()
        .find(|kb| kb.main)
        .ok_or_else(|| "No primary keyboard".to_string())?;

    let main_prof = profile(main);
    let peers: Vec<&Keyboard> = keyboards
        .iter()
        .filter(|kb| profile(kb) == main_prof)
        .collect();

    if main.name.starts_with("hl-virtual-keyboard-") {
        if let Some(hw) = peers
            .iter()
            .copied()
            .find(|kb| !kb.name.starts_with("hl-virtual-keyboard-"))
        {
            main = hw;
        }
    }

    let layouts: Vec<&str> = main.layout.split(',').collect();
    if layouts.len() < 2 {
        return Ok(SwitchCmd::None);
    }
    let idx = main
        .active_layout_index
        .ok_or_else(|| "Invalid keyboard layout group".to_string())?;
    if idx < 0 || (idx as usize) >= layouts.len() || layouts.iter().any(|l| l.is_empty()) {
        return Err("Invalid keyboard layout group".to_string());
    }
    let target = ((idx as usize) + 1) % layouts.len();
    if peers.len() == keyboards.len() {
        return Ok(SwitchCmd::All(target));
    }

    let mut targets = Vec::new();
    for kb in peers {
        if kb.active_layout_index != Some(target as i64) {
            if !valid_device_name(&kb.name) {
                return Err("Invalid keyboard name".to_string());
            }
            targets.push((kb.name.clone(), target));
        }
    }
    Ok(SwitchCmd::Batch(targets))
}

pub fn hyprland_socket_path() -> Option<PathBuf> {
    let rt = env::var_os("XDG_RUNTIME_DIR")?;
    let sig = env::var_os("HYPRLAND_INSTANCE_SIGNATURE")?;
    Some(PathBuf::from(rt).join("hypr").join(sig).join(".socket.sock"))
}

pub fn hypr_request(cmd: &str) -> Result<String, String> {
    if let Some(path) = hyprland_socket_path() {
        if let Ok(mut stream) = UnixStream::connect(&path) {
            let _ = stream.set_read_timeout(Some(Duration::from_secs(2)));
            let _ = stream.set_write_timeout(Some(Duration::from_secs(2)));
            if stream.write_all(cmd.as_bytes()).is_ok() {
                let mut out = String::new();
                if stream.read_to_string(&mut out).is_ok() {
                    return Ok(out);
                }
            }
        }
    }

    // Fallback to hyprctl if direct socket is unavailable.
    let output = if cmd == "j/devices" {
        Command::new("hyprctl").args(["-j", "devices"]).output()
    } else if let Some(batch) = cmd.strip_prefix("[[BATCH]]") {
        Command::new("hyprctl").args(["--batch", batch]).output()
    } else {
        let parts: Vec<&str> = cmd.split_whitespace().collect();
        Command::new("hyprctl").args(parts).output()
    }
    .map_err(|e| format!("failed to run hyprctl: {e}"))?;

    if !output.status.success() {
        return Err(format!("hyprctl failed with status {}", output.status));
    }
    String::from_utf8(output.stdout).map_err(|e| e.to_string())
}

fn acquire_lock() -> Result<fs::File, String> {
    let rt = env::var_os("XDG_RUNTIME_DIR")
        .filter(|s| !s.is_empty())
        .map(PathBuf::from)
        .unwrap_or_else(|| PathBuf::from("/tmp"));
    let lock_path = rt.join("ii-keyboard-layout.lock");
    let file = OpenOptions::new()
        .create(true)
        .read(true)
        .write(true)
        .truncate(false)
        .open(lock_path)
        .map_err(|e| e.to_string())?;
    let rc = unsafe { libc::flock(file.as_raw_fd(), libc::LOCK_EX) };
    if rc != 0 {
        return Err("failed to lock keyboard layout switch".to_string());
    }
    Ok(file)
}

pub fn run_next() -> Result<(), String> {
    let _lock = acquire_lock()?;
    let raw = hypr_request("j/devices")?;
    let devices: Devices = serde_json::from_str(&raw).map_err(|e| e.to_string())?;
    let cmd = next_group(&devices.keyboards)?;
    let reply = match cmd {
        SwitchCmd::None => return Ok(()),
        SwitchCmd::All(target) => hypr_request(&format!("switchxkblayout all {target}"))?,
        SwitchCmd::Batch(items) => {
            if items.is_empty() {
                return Ok(());
            }
            let batch = items
                .into_iter()
                .map(|(name, t)| format!("switchxkblayout {name} {t}"))
                .collect::<Vec<_>>()
                .join("; ");
            hypr_request(&format!("[[BATCH]]{batch}"))?
        }
    };
    let lines: Vec<&str> = reply.trim().lines().collect();
    if lines.is_empty() || lines.iter().any(|l| l.trim() != "ok") {
        return Err("Hyprland rejected the keyboard layout change".to_string());
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn kb(name: &str, main: bool, layout: &str, variant: &str, idx: Option<i64>) -> Keyboard {
        Keyboard {
            name: name.into(),
            main,
            layout: layout.into(),
            variant: variant.into(),
            options: String::new(),
            active_layout_index: idx,
        }
    }

    #[test]
    fn cycles_matching_keyboards_and_prefers_hardware_over_virtual() {
        let kbs = vec![
            kb("physical", false, "it,de", "", Some(1)),
            kb("hl-virtual-keyboard-osk", true, "it,de", "", Some(0)),
        ];
        assert_eq!(next_group(&kbs).unwrap(), SwitchCmd::All(0));
    }

    #[test]
    fn mixed_profiles_use_batch_and_reject_bad_names() {
        let kbs = vec![
            kb("other", false, "de,it", "", Some(0)),
            kb("---main-1", true, "it,de", "", Some(1)),
            kb("remapper", false, "it,de", "", Some(1)),
            kb("custom", false, "it,de", ",nodeadkeys", Some(1)),
        ];
        assert_eq!(
            next_group(&kbs).unwrap(),
            SwitchCmd::Batch(vec![("---main-1".into(), 0), ("remapper".into(), 0)])
        );

        let bad = vec![
            kb("bad;name", true, "it,de", "", Some(0)),
            kb("other", false, "us", "", Some(0)),
        ];
        assert!(next_group(&bad).is_err());
    }
}

use std::collections::HashMap;
use std::process::Stdio;
use std::time::Duration;

use anyhow::{anyhow, Context, Result};
use phonelink_core::{CallInfo, MediaInfo, PhoneNotificationItem};
use tokio::process::Command;
use tokio::time::timeout;

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct AdbDeviceEntry {
    pub serial: String,
    pub state: String,
    pub model: String,
    pub transport: String, // "wifi" | "usb"
}

#[derive(Clone, Debug, Default)]
pub struct DeviceTelemetry {
    pub model: String,
    pub android_version: String,
    pub screen_width: u32,
    pub screen_height: u32,
    pub screen_awake: bool,
    pub locked: bool,
    pub battery: i32,
    pub charging: bool,
    pub temperature_c: Option<f32>,
    pub wifi_ssid: Option<String>,
    pub media: MediaInfo,
    pub call: CallInfo,
    pub notifications: Vec<PhoneNotificationItem>,
}

pub fn parse_adb_devices(output: &str) -> Vec<AdbDeviceEntry> {
    let mut entries = Vec::new();
    for line in output.lines().skip(1) {
        let trimmed = line.trim();
        if trimmed.is_empty() || trimmed.starts_with('*') {
            continue;
        }
        let mut parts = trimmed.split_whitespace();
        let Some(serial) = parts.next() else {
            continue;
        };
        let Some(state) = parts.next() else {
            continue;
        };
        let mut model = String::new();
        for tok in parts {
            if let Some(m) = tok.strip_prefix("model:") {
                model = m.replace('_', " ");
            }
        }
        let transport = if serial.contains(':') || serial.contains("_adb-tls-connect") {
            "wifi".to_string()
        } else {
            "usb".to_string()
        };
        entries.push(AdbDeviceEntry {
            serial: serial.to_string(),
            state: state.to_string(),
            model,
            transport,
        });
    }
    entries
}

pub async fn list_adb_devices() -> Vec<AdbDeviceEntry> {
    let mut cmd = Command::new("adb");
    cmd.args(["devices", "-l"])
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .kill_on_drop(true);
    let Ok(Ok(out)) = timeout(Duration::from_secs(3), cmd.output()).await else {
        return Vec::new();
    };
    parse_adb_devices(&String::from_utf8_lossy(&out.stdout))
}

pub async fn probe_device(serial: &str) -> Result<DeviceTelemetry> {
    let script = r#"
echo "===PROP==="
getprop ro.product.model
getprop ro.build.version.release
echo "===SIZE==="
wm size
echo "===BATTERY==="
dumpsys battery
echo "===DISPLAY==="
dumpsys power 2>/dev/null | grep -E 'mWakefulness=|mHoldingDisplaySuspendBlocker=' | head -n 4
dumpsys window policy 2>/dev/null | grep -E 'showing=|mInputRestricted=' | head -n 4
echo "===MEDIA==="
dumpsys media_session 2>/dev/null | head -n 90
echo "===TELEPHONY==="
dumpsys telephony.registry 2>/dev/null | grep -E 'mCallState=|mCallIncomingNumber=' | head -n 8
echo "===WIFI==="
dumpsys wifi 2>/dev/null | grep -m1 'mWifiInfo'
echo "===NOTIF==="
dumpsys notification --noredact 2>/dev/null | head -n 360
"#;
    let mut cmd = Command::new("adb");
    cmd.args(["-s", serial, "shell", script])
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .kill_on_drop(true);
    let output = timeout(Duration::from_millis(3200), cmd.output())
        .await
        .map_err(|_| anyhow!("adb telemetry probe timed out"))?
        .context("spawn adb shell probe")?;
    if !output.status.success() {
        return Err(anyhow!(
            "adb shell failed: {}",
            String::from_utf8_lossy(&output.stderr).trim()
        ));
    }
    let text = String::from_utf8_lossy(&output.stdout);
    Ok(parse_telemetry_sections(&text))
}

fn split_sections(raw: &str) -> HashMap<String, String> {
    let mut map = HashMap::new();
    let mut current = String::new();
    let mut buf = String::new();
    for line in raw.lines() {
        if let Some(name) = line.strip_prefix("===").and_then(|s| s.strip_suffix("===")) {
            if !current.is_empty() {
                map.insert(std::mem::take(&mut current), std::mem::take(&mut buf));
            }
            current = name.to_string();
        } else {
            buf.push_str(line);
            buf.push('\n');
        }
    }
    if !current.is_empty() {
        map.insert(current, buf);
    }
    map
}

pub fn parse_telemetry_sections(raw: &str) -> DeviceTelemetry {
    let sections = split_sections(raw);
    let mut t = DeviceTelemetry {
        screen_width: 1080,
        screen_height: 2424,
        battery: -1,
        media: MediaInfo {
            volume_pct: -1,
            ..Default::default()
        },
        ..Default::default()
    };

    if let Some(prop) = sections.get("PROP") {
        let mut lines = prop.lines().map(str::trim).filter(|l| !l.is_empty());
        if let Some(model) = lines.next() {
            t.model = model.to_string();
        }
        if let Some(ver) = lines.next() {
            t.android_version = ver.to_string();
        }
    }

    if let Some(size) = sections.get("SIZE") {
        if let Some((w, h)) = parse_wm_size(size) {
            t.screen_width = w;
            t.screen_height = h;
        }
    }

    if let Some(bat) = sections.get("BATTERY") {
        let (lvl, charging, temp) = parse_battery(bat);
        t.battery = lvl;
        t.charging = charging;
        t.temperature_c = temp;
    }

    if let Some(disp) = sections.get("DISPLAY") {
        t.screen_awake = disp.contains("mWakefulness=Awake");
        t.locked = disp.contains("showing=true") || disp.contains("mInputRestricted=true");
    }

    if let Some(media) = sections.get("MEDIA") {
        t.media = parse_media_session(media);
    }

    if let Some(tel) = sections.get("TELEPHONY") {
        t.call = parse_telephony(tel);
    }

    if let Some(wifi) = sections.get("WIFI") {
        t.wifi_ssid = parse_wifi_ssid(wifi);
    }

    if let Some(notif) = sections.get("NOTIF") {
        t.notifications = parse_notifications(notif);
    }

    t
}

pub fn parse_wm_size(text: &str) -> Option<(u32, u32)> {
    let mut best = None;
    for line in text.lines() {
        if let Some((_, rhs)) = line.split_once(':') {
            let dim = rhs.trim();
            if let Some((w, h)) = dim.split_once('x') {
                if let (Ok(w), Ok(h)) = (w.trim().parse::<u32>(), h.trim().parse::<u32>()) {
                    best = Some((w, h));
                }
            }
        }
    }
    best
}

pub fn parse_battery(text: &str) -> (i32, bool, Option<f32>) {
    let mut level = -1;
    let mut charging = false;
    let mut temp = None;
    for line in text.lines() {
        let l = line.trim();
        if let Some(v) = l.strip_prefix("level:") {
            level = v.trim().parse::<i32>().unwrap_or(-1);
        } else if l == "AC powered: true"
            || l == "USB powered: true"
            || l == "Wireless powered: true"
            || l == "status: 2"
        {
            charging = true;
        } else if let Some(v) = l.strip_prefix("temperature:") {
            if let Ok(tenths) = v.trim().parse::<f32>() {
                temp = Some(tenths / 10.0);
            }
        }
    }
    (level, charging, temp)
}

pub fn parse_media_session(text: &str) -> MediaInfo {
    let mut info = MediaInfo {
        volume_pct: -1,
        ..Default::default()
    };
    let mut cur_pkg = String::new();
    let mut cur_playing = false;
    let mut cur_title = String::new();
    let mut cur_artist = String::new();
    let mut best_score = -1i32;

    let flush = |best_score: &mut i32,
                 info: &mut MediaInfo,
                 pkg: &str,
                 playing: bool,
                 title: &str,
                 artist: &str| {
        if pkg.is_empty() && title.is_empty() {
            return;
        }
        let score = (if playing { 10 } else { 0 }) + (if !title.is_empty() { 3 } else { 0 });
        if score > *best_score {
            *best_score = score;
            info.app = pretty_app_name(pkg);
            info.playing = playing;
            info.title = title.to_string();
            info.artist = artist.to_string();
        }
    };

    for raw in text.lines() {
        let l = raw.trim();
        if let Some(rest) = l.strip_prefix("package=") {
            flush(
                &mut best_score,
                &mut info,
                &cur_pkg,
                cur_playing,
                &cur_title,
                &cur_artist,
            );
            cur_pkg = rest.split_whitespace().next().unwrap_or("").to_string();
            cur_playing = false;
            cur_title.clear();
            cur_artist.clear();
        } else if l.contains("state=PlaybackState") {
            cur_playing = l.contains("state=3(") || l.contains("state=PLAYING");
        } else if let Some(idx) = l.find("description=") {
            let desc = l[idx + "description=".len()..].trim();
            if desc != "null" && !desc.is_empty() {
                let mut parts = desc.split(',').map(str::trim);
                if let Some(title) = parts.next() {
                    if title != "null" {
                        cur_title = title.to_string();
                    }
                }
                if let Some(artist) = parts.next() {
                    if artist != "null" {
                        cur_artist = artist.to_string();
                    }
                }
            }
        }
    }
    flush(
        &mut best_score,
        &mut info,
        &cur_pkg,
        cur_playing,
        &cur_title,
        &cur_artist,
    );
    info
}

pub fn parse_telephony(text: &str) -> CallInfo {
    let mut state_num = 0;
    let mut number = String::new();
    for line in text.lines() {
        let l = line.trim();
        if let Some(v) = l.strip_prefix("mCallState=") {
            if let Ok(n) = v.trim().parse::<i32>() {
                if n > state_num {
                    state_num = n;
                }
            }
        } else if let Some(v) = l.strip_prefix("mCallIncomingNumber=") {
            let cand = v.trim();
            if !cand.is_empty() && cand != "null" {
                number = cand.to_string();
            }
        }
    }
    let state = match state_num {
        1 => "ringing",
        2 => "offhook",
        _ => "idle",
    }
    .to_string();
    CallInfo {
        state,
        number,
        contact: String::new(),
    }
}

pub fn parse_wifi_ssid(text: &str) -> Option<String> {
    if let Some(idx) = text.find("SSID: ") {
        let after = &text[idx + 6..];
        let ssid = after.split(',').next().unwrap_or("").trim().trim_matches('"');
        if !ssid.is_empty() && ssid != "<unknown ssid>" {
            return Some(ssid.to_string());
        }
    }
    None
}

pub fn pretty_app_name(pkg: &str) -> String {
    let known = match pkg {
        "com.google.android.apps.messaging" => Some("Messages"),
        "com.whatsapp" => Some("WhatsApp"),
        "com.google.android.gm" => Some("Gmail"),
        "com.instagram.android" => Some("Instagram"),
        "com.spotify.music" => Some("Spotify"),
        "com.google.android.apps.youtube.music" => Some("YT Music"),
        "com.google.android.youtube" => Some("YouTube"),
        "com.google.android.dialer" => Some("Phone"),
        "org.telegram.messenger" => Some("Telegram"),
        "com.discord" => Some("Discord"),
        _ => None,
    };
    if let Some(name) = known {
        return name.to_string();
    }
    let tail = pkg.rsplit('.').next().unwrap_or(pkg);
    let mut chars = tail.chars();
    match chars.next() {
        Some(first) => format!("{}{}", first.to_uppercase(), chars.as_str()),
        None => pkg.to_string(),
    }
}

pub fn parse_notifications(text: &str) -> Vec<PhoneNotificationItem> {
    let mut items = Vec::new();
    let mut cur_pkg = String::new();
    let mut cur_id = String::new();
    let mut cur_title = String::new();
    let mut cur_text = String::new();
    let mut cur_ticker = String::new();
    let mut cur_when: i64 = 0;

    let flush = |items: &mut Vec<PhoneNotificationItem>,
                 pkg: &mut String,
                 id: &mut String,
                 title: &mut String,
                 body: &mut String,
                 ticker: &mut String,
                 when: &mut i64| {
        if !pkg.is_empty()
            && *pkg != "android"
            && *pkg != "com.android.systemui"
            && (!title.is_empty() || !body.is_empty() || !ticker.is_empty())
            && items.len() < 15
        {
            let app_name = pretty_app_name(pkg);
            let final_ticker = if !ticker.is_empty() {
                ticker.clone()
            } else if !title.is_empty() {
                format!("{app_name}: {title}")
            } else {
                format!("{app_name}: {body}")
            };
            items.push(PhoneNotificationItem {
                id: if id.is_empty() {
                    format!("{pkg}-{}", items.len())
                } else {
                    id.clone()
                },
                app_name,
                package_name: pkg.clone(),
                title: title.clone(),
                text: body.clone(),
                ticker: final_ticker,
                timestamp: *when,
            });
        }
        pkg.clear();
        id.clear();
        title.clear();
        body.clear();
        ticker.clear();
        *when = 0;
    };

    for raw in text.lines() {
        let l = raw.trim();
        if l.starts_with("NotificationRecord(") {
            flush(
                &mut items,
                &mut cur_pkg,
                &mut cur_id,
                &mut cur_title,
                &mut cur_text,
                &mut cur_ticker,
                &mut cur_when,
            );
            if let Some(p) = extract_token(l, "pkg=") {
                cur_pkg = p;
            }
            if let Some(k) = extract_token(l, "key=") {
                cur_id = k;
            }
        } else if cur_pkg.is_empty() {
            continue;
        } else if let Some(val) = l.strip_prefix("android.title=String (") {
            cur_title = val.trim_end_matches(')').trim().to_string();
        } else if let Some(val) = l.strip_prefix("android.text=String (") {
            cur_text = val.trim_end_matches(')').trim().to_string();
        } else if let Some(val) = l.strip_prefix("tickerText=") {
            let v = val.trim();
            if v != "null" && !v.is_empty() {
                cur_ticker = v.to_string();
            }
        } else if let Some(val) = l.strip_prefix("when=") {
            cur_when = val
                .split_whitespace()
                .next()
                .and_then(|s| s.parse::<i64>().ok())
                .unwrap_or(0);
        }
    }
    flush(
        &mut items,
        &mut cur_pkg,
        &mut cur_id,
        &mut cur_title,
        &mut cur_text,
        &mut cur_ticker,
        &mut cur_when,
    );
    items
}

fn extract_token(line: &str, prefix: &str) -> Option<String> {
    let idx = line.find(prefix)?;
    let rest = &line[idx + prefix.len()..];
    Some(
        rest.split(|c: char| c.is_whitespace() || c == ')' || c == ',')
            .next()
            .unwrap_or("")
            .to_string(),
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_adb_devices_list() {
        let out = "List of devices attached\n\
192.168.0.6:41235\tdevice product:frankel model:Pixel_10 device:frankel transport_id:4\n\
51234ABCD\toffline usb:1-2\n";
        let devs = parse_adb_devices(out);
        assert_eq!(devs.len(), 2);
        assert_eq!(devs[0].transport, "wifi");
        assert_eq!(devs[0].model, "Pixel 10");
        assert_eq!(devs[1].transport, "usb");
    }

    #[test]
    fn parses_batched_telemetry_sections() {
        let raw = "\
===PROP===
Pixel 10
16
===SIZE===
Physical size: 1080x2424
===BATTERY===
  AC powered: false
  USB powered: false
  Wireless powered: true
  level: 78
  temperature: 295
===DISPLAY===
  mWakefulness=Awake
  showing=true
===MEDIA===
  package=com.spotify.music
    state=PlaybackState {state=3(PLAYING), position=1234}
    metadata: size=4, description=Midnight City, M83
===TELEPHONY===
  mCallState=1
  mCallIncomingNumber=+441234567890
===WIFI===
  mWifiInfo SSID: \"HomeWifi5G\", BSSID: aa:bb
===NOTIF===
  NotificationRecord(0x1234: pkg=com.whatsapp user=0 id=1 key=0|com.whatsapp|1)
    tickerText=Bob: On my way
    android.title=String (Bob)
    android.text=String (On my way)
    when=1700000000000
";
        let t = parse_telemetry_sections(raw);
        assert_eq!(t.model, "Pixel 10");
        assert_eq!(t.android_version, "16");
        assert_eq!((t.screen_width, t.screen_height), (1080, 2424));
        assert_eq!(t.battery, 78);
        assert!(t.charging);
        assert_eq!(t.temperature_c, Some(29.5));
        assert!(t.screen_awake);
        assert!(t.locked);
        assert_eq!(t.media.app, "Spotify");
        assert!(t.media.playing);
        assert_eq!(t.media.title, "Midnight City");
        assert_eq!(t.media.artist, "M83");
        assert_eq!(t.call.state, "ringing");
        assert_eq!(t.call.number, "+441234567890");
        assert_eq!(t.wifi_ssid.as_deref(), Some("HomeWifi5G"));
        assert_eq!(t.notifications.len(), 1);
        assert_eq!(t.notifications[0].app_name, "WhatsApp");
        assert_eq!(t.notifications[0].title, "Bob");
    }
}

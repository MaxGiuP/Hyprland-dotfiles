use std::fs::{self, File};
use std::io::Read;
use std::process::Stdio;
use std::time::Duration;

use anyhow::{anyhow, Context, Result};
use phonelink_core::paths::{ensure_runtime_bridge_dir, runtime_bridge_dir};
use phonelink_core::PairingQrInfo;
use tokio::process::Command;
use tokio::time::timeout;

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct MdnsEndpoint {
    pub service_name: String,
    pub ip: String,
    pub port: u16,
}

impl MdnsEndpoint {
    pub fn addr(&self) -> String {
        format!("{}:{}", self.ip, self.port)
    }
}

pub fn random_alnum(len: usize) -> String {
    const ALPHABET: &[u8] = b"ABCDEFGHJKLMNPQRSTUVWXYZ23456789abcdefghijkmnopqrstuvwxyz";
    let mut buf = vec![0u8; len];
    if let Ok(mut f) = File::open("/dev/urandom") {
        let _ = f.read_exact(&mut buf);
    } else {
        let seed = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map(|d| d.as_nanos())
            .unwrap_or(42);
        for (i, b) in buf.iter_mut().enumerate() {
            *b = ((seed >> ((i * 5) % 64)) ^ (i as u128 * 37)) as u8;
        }
    }
    buf.into_iter()
        .map(|b| ALPHABET[(b as usize) % ALPHABET.len()] as char)
        .collect()
}

pub fn random_digits(len: usize) -> String {
    let mut buf = vec![0u8; len];
    if let Ok(mut f) = File::open("/dev/urandom") {
        let _ = f.read_exact(&mut buf);
    }
    buf.into_iter()
        .map(|b| (b'0' + (b % 10)) as char)
        .collect()
}

pub fn format_qr_payload(service_name: &str, password: &str) -> String {
    format!("WIFI:T:ADB;S:{service_name};P:{password};;")
}

pub fn parse_avahi_lines(output: &str) -> Vec<MdnsEndpoint> {
    let mut endpoints = Vec::new();
    for line in output.lines() {
        if !line.starts_with("=;") {
            continue;
        }
        let cols: Vec<&str> = line.split(';').collect();
        // Format: =;iface;IPv4|IPv6;instance;type;domain;hostname;ip;port;txt
        if cols.len() < 9 || cols[2] != "IPv4" {
            continue;
        }
        let service_name = cols[3].replace("\\032", " ").trim().to_string();
        let ip = cols[7].trim().to_string();
        let Ok(port) = cols[8].trim().parse::<u16>() else {
            continue;
        };
        if ip.is_empty() || port == 0 {
            continue;
        }
        let ep = MdnsEndpoint {
            service_name,
            ip,
            port,
        };
        if !endpoints
            .iter()
            .any(|existing: &MdnsEndpoint| existing.ip == ep.ip && existing.port == ep.port)
        {
            endpoints.push(ep);
        }
    }
    endpoints
}

async fn run_cmd_timeout(program: &str, args: &[&str], dur: Duration) -> Result<String> {
    let mut cmd = Command::new(program);
    cmd.args(args)
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .kill_on_drop(true);
    let output = timeout(dur, cmd.output())
        .await
        .map_err(|_| anyhow!("{program} timed out"))?
        .with_context(|| format!("spawn {program}"))?;
    let mut combined = String::from_utf8_lossy(&output.stdout).to_string();
    let stderr = String::from_utf8_lossy(&output.stderr);
    if !stderr.trim().is_empty() && combined.trim().is_empty() {
        combined = stderr.to_string();
    }
    if output.status.success() {
        Ok(combined)
    } else {
        Err(anyhow!("{}", combined.trim()))
    }
}

pub async fn scan_mdns_service(service_type: &str) -> Vec<MdnsEndpoint> {
    let Ok(out) = run_cmd_timeout(
        "avahi-browse",
        &["-rtp", service_type],
        Duration::from_millis(1600),
    )
    .await
    else {
        return Vec::new();
    };
    parse_avahi_lines(&out)
}

pub async fn scan_mdns_endpoints() -> (Vec<MdnsEndpoint>, Vec<MdnsEndpoint>) {
    let (pairing, connect) = tokio::join!(
        scan_mdns_service("_adb-tls-pairing._tcp"),
        scan_mdns_service("_adb-tls-connect._tcp")
    );
    (pairing, connect)
}

pub fn detect_lan_ipv4(target_hint: Option<&str>) -> String {
    let mut candidates = Vec::new();
    if let Some(ip) = target_hint.map(str::trim).filter(|s| !s.is_empty()) {
        candidates.push(format!("{ip}:80"));
    }
    candidates.push("1.1.1.1:80".to_string());

    for target in candidates {
        if let Ok(sock) = std::net::UdpSocket::bind("0.0.0.0:0") {
            if sock.connect(&target).is_ok() {
                if let Ok(addr) = sock.local_addr() {
                    let ip = addr.ip();
                    if !ip.is_loopback() && !ip.is_unspecified() {
                        return ip.to_string();
                    }
                }
            }
        }
    }
    "127.0.0.1".to_string()
}

pub async fn render_qr_png(payload: &str, filename: &str) -> String {
    let _ = ensure_runtime_bridge_dir();
    let final_png = runtime_bridge_dir().join(filename);
    let tmp_png = runtime_bridge_dir().join(format!("{filename}.tmp.{}", std::process::id()));
    let tmp_str = tmp_png.to_string_lossy().to_string();

    match run_cmd_timeout(
        "qrencode",
        &["-t", "PNG", "-s", "10", "-m", "2", "-o", &tmp_str, payload],
        Duration::from_secs(3),
    )
    .await
    {
        Ok(_) => {
            if fs::rename(&tmp_png, &final_png).is_ok() {
                final_png.to_string_lossy().to_string()
            } else {
                let _ = fs::remove_file(&tmp_png);
                String::new()
            }
        }
        Err(_) => {
            let _ = fs::remove_file(&tmp_png);
            String::new()
        }
    }
}

pub fn set_pairing_stage(info: &mut PairingQrInfo, stage: &str) {
    if stage == "adb_scanner" {
        info.stage = "adb_scanner".to_string();
        info.active_qr_image_path = if !info.qr_image_path.is_empty() {
            info.qr_image_path.clone()
        } else {
            info.camera_qr_image_path.clone()
        };
    } else {
        info.stage = "camera_url".to_string();
        info.active_qr_image_path = if !info.camera_qr_image_path.is_empty() {
            info.camera_qr_image_path.clone()
        } else {
            info.qr_image_path.clone()
        };
    }
}

pub async fn generate_smart_pairing_session(
    http_port: u16,
    target_ip_hint: Option<&str>,
) -> Result<PairingQrInfo> {
    let service_name = format!("PHONELINK-{}", random_alnum(6));
    let password = random_digits(8);
    let url_token = random_alnum(16);
    let qr_payload = format_qr_payload(&service_name, &password);
    let lan_ip = detect_lan_ipv4(target_ip_hint);
    let smart_url = format!("http://{lan_ip}:{http_port}/pair?t={url_token}");

    let (camera_qr_image_path, qr_image_path) = tokio::join!(
        render_qr_png(&smart_url, "pairing-camera-qr.png"),
        render_qr_png(&qr_payload, "pairing-qr.png")
    );

    let mut info = PairingQrInfo {
        service_name,
        password,
        qr_payload,
        svg_markup: String::new(),
        qr_image_path,
        stage: "camera_url".to_string(),
        url_token,
        smart_url,
        camera_qr_image_path,
        active_qr_image_path: String::new(),
        detected_phone_ip: None,
        status: "Scan with your Pixel 10 Camera to start".to_string(),
        discovered_pairing_endpoints: Vec::new(),
        discovered_connect_endpoints: Vec::new(),
    };
    set_pairing_stage(&mut info, "camera_url");
    Ok(info)
}

pub async fn generate_pairing_qr() -> Result<PairingQrInfo> {
    generate_smart_pairing_session(27182, None).await
}

pub async fn adb_pair(endpoint: &str, code: &str) -> Result<String> {
    run_cmd_timeout(
        "adb",
        &["pair", endpoint.trim(), code.trim()],
        Duration::from_secs(8),
    )
    .await
}

pub async fn adb_connect(endpoint: &str) -> Result<String> {
    let out = run_cmd_timeout("adb", &["connect", endpoint.trim()], Duration::from_secs(4)).await?;
    let lower = out.to_lowercase();
    if lower.contains("failed") || lower.contains("cannot connect") || lower.contains("refused") {
        return Err(anyhow!("{}", out.trim()));
    }
    Ok(out.trim().to_string())
}

/// Only auto-pair when the mDNS instance name matches our QR session service name.
/// Do NOT blindly fire the QR password at an unrelated `adb-<serial>-...` 6-digit pairing dialog!
pub async fn auto_complete_qr_pairing(
    session: &PairingQrInfo,
    pairing_eps: &[MdnsEndpoint],
    connect_eps: &[MdnsEndpoint],
) -> Option<Result<String>> {
    if session.service_name.is_empty() || session.password.is_empty() {
        return None;
    }
    let matched = pairing_eps
        .iter()
        .find(|ep| ep.service_name.contains(&session.service_name))?;

    let pair_res = adb_pair(&matched.addr(), &session.password).await;
    if let Err(err) = pair_res {
        return Some(Err(err));
    }

    tokio::time::sleep(Duration::from_millis(350)).await;
    let fresh_connect = scan_mdns_service("_adb-tls-connect._tcp").await;
    let candidate = fresh_connect
        .iter()
        .find(|ep| ep.ip == matched.ip)
        .or_else(|| connect_eps.iter().find(|ep| ep.ip == matched.ip))
        .or_else(|| fresh_connect.first());

    if let Some(ep) = candidate {
        match adb_connect(&ep.addr()).await {
            Ok(_) => return Some(Ok(ep.addr())),
            Err(err) => return Some(Err(err)),
        }
    }
    let fallback = format!("{}:5555", matched.ip);
    Some(adb_connect(&fallback).await.map(|_| fallback))
}

pub async fn pair_with_code(endpoint: &str, code: &str) -> Result<String> {
    let trimmed_code = code.trim();
    if trimmed_code.is_empty() {
        return Err(anyhow!("Enter the 6-digit pairing code shown on your Pixel 10"));
    }
    let resolved_endpoint = if endpoint.trim().is_empty() {
        let eps = scan_mdns_service("_adb-tls-pairing._tcp").await;
        eps.first()
            .map(|e| e.addr())
            .ok_or_else(|| {
                anyhow!(
                    "No pairing beacon found yet. Open Wireless debugging → Pair device with pairing code, or enter IP:Port manually."
                )
            })?
    } else {
        endpoint.trim().to_string()
    };

    let pair_out = adb_pair(&resolved_endpoint, trimmed_code).await?;
    let ip = resolved_endpoint.split(':').next().unwrap_or("").trim();
    tokio::time::sleep(Duration::from_millis(300)).await;
    let connect_eps = scan_mdns_service("_adb-tls-connect._tcp").await;
    if let Some(ep) = connect_eps
        .iter()
        .find(|ep| !ip.is_empty() && ep.ip == ip)
        .or_else(|| connect_eps.first())
    {
        if adb_connect(&ep.addr()).await.is_ok() {
            return Ok(format!("Paired & connected to {}", ep.addr()));
        }
    }
    if !ip.is_empty() {
        let fallback = format!("{ip}:5555");
        if adb_connect(&fallback).await.is_ok() {
            return Ok(format!("Paired & connected to {fallback}"));
        }
    }
    Ok(format!("Paired: {}", pair_out.trim()))
}

pub fn parse_wlan0_ipv4(output: &str) -> Option<String> {
    for line in output.lines() {
        if let Some(idx) = line.find("inet ") {
            let after = &line[idx + 5..];
            let ip = after.split('/').next().unwrap_or("").trim();
            if !ip.is_empty() && ip != "127.0.0.1" {
                return Some(ip.to_string());
            }
        }
    }
    None
}

pub async fn promote_usb_to_wireless() -> Result<String> {
    let ip_out = run_cmd_timeout(
        "adb",
        &["-d", "shell", "ip", "-4", "-o", "addr", "show", "wlan0"],
        Duration::from_secs(4),
    )
    .await
    .context("No USB-connected Android device found")?;
    let ip = parse_wlan0_ipv4(&ip_out)
        .ok_or_else(|| anyhow!("Could not determine Pixel 10 wlan0 IPv4 address"))?;
    let _ = run_cmd_timeout("adb", &["-d", "tcpip", "5555"], Duration::from_secs(5))
        .await
        .context("Failed to switch USB ADB to tcpip 5555")?;
    tokio::time::sleep(Duration::from_millis(700)).await;
    let endpoint = format!("{ip}:5555");
    adb_connect(&endpoint).await?;
    Ok(ip)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn formats_android_adb_qr_payload() {
        let p = format_qr_payload("PHONELINK-AB12CD", "12345678");
        assert_eq!(p, "WIFI:T:ADB;S:PHONELINK-AB12CD;P:12345678;;");
    }

    #[test]
    fn parses_avahi_ipv4_endpoints() {
        let sample = "\
+;wlan0;IPv4;adb-1234._adb-tls-connect._tcp.local;_adb-tls-connect._tcp;local
=;wlan0;IPv6;adb-1234._adb-tls-connect._tcp.local;_adb-tls-connect._tcp;local;Android.local;fe80::1;41234;
=;wlan0;IPv4;PHONELINK-XYZ999;_adb-tls-pairing._tcp;local;Android.local;192.168.0.6;39451;\"v=1\"
=;wlan0;IPv4;adb-pixel10\\032phone;_adb-tls-connect._tcp;local;Android.local;192.168.0.6;41235;\"v=1\"
";
        let eps = parse_avahi_lines(sample);
        assert_eq!(eps.len(), 2);
        assert_eq!(eps[0].service_name, "PHONELINK-XYZ999");
        assert_eq!(eps[0].addr(), "192.168.0.6:39451");
        assert_eq!(eps[1].service_name, "adb-pixel10 phone");
        assert_eq!(eps[1].addr(), "192.168.0.6:41235");
    }

    #[test]
    fn parses_wlan0_ipv4_output() {
        let sample = "19: wlan0    inet 192.168.0.6/24 brd 192.168.0.255 scope global wlan0\\       valid_lft forever\n";
        assert_eq!(parse_wlan0_ipv4(sample).as_deref(), Some("192.168.0.6"));
    }

    #[tokio::test]
    async fn qr_auto_pair_ignores_unrelated_code_pairing_sessions() {
        let session = PairingQrInfo {
            service_name: "PHONELINK-UNIQUE1".into(),
            password: "99999999".into(),
            ..Default::default()
        };
        let eps = vec![MdnsEndpoint {
            service_name: "adb-51234PIXEL-abc123".into(),
            ip: "192.168.0.6".into(),
            port: 37777,
        }];
        let res = auto_complete_qr_pairing(&session, &eps, &[]).await;
        assert!(res.is_none());
    }
}

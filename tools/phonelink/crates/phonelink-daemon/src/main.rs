mod mpris;
mod quickshare;

use std::fs;
use std::os::unix::fs::PermissionsExt;
use std::process::Stdio;
use std::sync::Arc;
use std::time::Duration;

use anyhow::{Context, Result};
use phonelink_bt::bluez::{avrcp_control, pair_and_connect, query_bt_phone};
use phonelink_core::paths::{
    atomic_write, default_download_dir, ensure_runtime_bridge_dir, kdeconnect_compat_state_path,
    now_ms, phonelink_state_path, socket_path,
};
use phonelink_core::quickshell_compat::to_compat_payload;
use phonelink_core::{
    PhoneLinkConfig, PhoneNotificationItem, PhoneSnapshot, Request, Response, StreamEvent,
};
use quickshare::QuickShareController;
use tokio::io::{AsyncBufReadExt, AsyncWriteExt, BufReader};
use tokio::net::{UnixListener, UnixStream};
use tokio::sync::{broadcast, Mutex};

struct DaemonState {
    config: PhoneLinkConfig,
    snapshot: PhoneSnapshot,
    quick_share: Option<Arc<QuickShareController>>,
    bt_media_player_path: Option<String>,
    mpris_bus_name: Option<String>,
    google_battery_seen: bool,
    last_phonelink_json: String,
    last_compat_json: String,
    tx: broadcast::Sender<String>,
}

impl DaemonState {
    fn new(config: PhoneLinkConfig) -> Self {
        let (tx, _) = broadcast::channel(32);
        let mut snapshot = PhoneSnapshot::default();
        if !config.device_name.is_empty() {
            snapshot.device_name = config.device_name.clone();
        }
        Self {
            config,
            snapshot,
            quick_share: None,
            bt_media_player_path: None,
            mpris_bus_name: None,
            google_battery_seen: false,
            last_phonelink_json: String::new(),
            last_compat_json: String::new(),
            tx,
        }
    }

    fn broadcast_event(&self, event: &StreamEvent) -> bool {
        if self.tx.receiver_count() == 0 {
            return false;
        }
        match serde_json::to_string(event) {
            Ok(line) => self.tx.send(line).is_ok(),
            Err(_) => false,
        }
    }

    fn publish_if_changed(&mut self) {
        self.snapshot.updated_ms = now_ms();
        if let Ok(json) = serde_json::to_string(&self.snapshot) {
            if json != self.last_phonelink_json {
                let _ = atomic_write(&phonelink_state_path(), format!("{json}\n").as_bytes());
                let event = StreamEvent::Snapshot(Box::new(self.snapshot.clone()));
                if let Ok(ev_line) = serde_json::to_string(&event) {
                    let _ = self.tx.send(ev_line);
                }
                self.last_phonelink_json = json;
            }
        }
        let compat = to_compat_payload(&self.snapshot);
        if let Ok(compat_json) = serde_json::to_string(&compat) {
            if compat_json != self.last_compat_json {
                let _ = atomic_write(
                    &kdeconnect_compat_state_path(),
                    format!("{compat_json}\n").as_bytes(),
                );
                self.last_compat_json = compat_json;
            }
        }
    }
}

type SharedState = Arc<Mutex<DaemonState>>;

fn emit_desktop_alert(title: &str, body: &str) {
    let _ = std::process::Command::new("notify-send")
        .args([
            "-a",
            "Phone Link",
            "--hint=string:desktop-entry:phonelink",
            title,
            body,
        ])
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn();
}

async fn poll_media_once(shared: &SharedState) {
    let has_bt_media = shared.lock().await.bt_media_player_path.is_some();
    if has_bt_media {
        return;
    }
    let mpris = mpris::query_mpris().await;
    let mut st = shared.lock().await;
    if st.bt_media_player_path.is_some() {
        return;
    }
    match mpris {
        Some((bus, info)) => {
            st.mpris_bus_name = Some(bus);
            st.snapshot.media = info;
        }
        None => {
            st.mpris_bus_name = None;
            st.snapshot.media = phonelink_core::MediaInfo {
                volume_pct: -1,
                ..Default::default()
            };
        }
    }
    st.publish_if_changed();
}

async fn poll_bluetooth_once(shared: &SharedState) {
    let config = {
        let st = shared.lock().await;
        st.config.clone()
    };

    let bt_state = query_bt_phone(&config.device_name, config.known_bt_mac.as_deref())
        .await
        .unwrap_or_default();

    let mut st = shared.lock().await;
    st.snapshot.last_error.clear();
    st.snapshot.transport.bt_paired = bt_state.paired;
    st.snapshot.transport.bt_connected = bt_state.connected;
    st.snapshot.transport.bt_mac = bt_state.mac;
    st.bt_media_player_path = bt_state.media_player_path;
    if let Some(bat) = bt_state.battery {
        st.snapshot.battery = bat;
    } else if !st.google_battery_seen && !st.snapshot.transport.adb_connected {
        st.snapshot.battery = -1;
    }
    if let Some(bt_media) = bt_state.media {
        st.snapshot.media = bt_media;
    }
    st.publish_if_changed();
}

async fn handle_request(shared: &SharedState, req: Request) -> Response {
    match req {
        Request::GetSnapshot => {
            let st = shared.lock().await;
            Response::ok_snapshot(st.snapshot.clone())
        }
        Request::Subscribe => Response::ok_msg("subscribed"),
        Request::Refresh => {
            poll_bluetooth_once(shared).await;
            poll_media_once(shared).await;
            let qs = shared.lock().await.quick_share.clone();
            if let Some(ctrl) = qs {
                let _ = ctrl.rescan().await;
            }
            let st = shared.lock().await;
            Response::ok_snapshot(st.snapshot.clone())
        }
        Request::PairBluetooth { mac } => match pair_and_connect(mac.as_deref()).await {
            Ok(msg) => {
                poll_bluetooth_once(shared).await;
                Response::ok_msg(msg)
            }
            Err(e) => Response::err(format!("{e:#}")),
        },
        Request::MediaControl { action, volume } => {
            let (bt_player, cached_mpris) = {
                let st = shared.lock().await;
                (st.bt_media_player_path.clone(), st.mpris_bus_name.clone())
            };
            if action != "volume" {
                if let Some(player) = bt_player {
                    if avrcp_control(&player, &action).await.is_ok() {
                        return Response::ok_msg(format!("Media: {action}"));
                    }
                }
            }
            let bus = match cached_mpris {
                Some(b) => Some(b),
                None => mpris::query_mpris().await.map(|(b, _)| b),
            };
            if let Some(bus_name) = bus {
                match mpris::mpris_control(&bus_name, &action, volume).await {
                    Ok(()) => {
                        tokio::time::sleep(Duration::from_millis(100)).await;
                        poll_media_once(shared).await;
                        return Response::ok_msg(format!("Media: {action}"));
                    }
                    Err(e) => return Response::err(format!("Media control failed: {e:#}")),
                }
            }
            Response::err("No active media player")
        }
        Request::RingPhone => {
            let st = shared.lock().await;
            let sent = st.broadcast_event(&StreamEvent::GoogleAction {
                action: "ring".to_string(),
            });
            if sent {
                Response::ok_msg("Ringing via Find Phone…")
            } else {
                Response::err("Phone Link is not running")
            }
        }
        Request::IngestGoogleTelemetry {
            device_name,
            battery,
            charging,
            wifi_ssid,
            phone_status_text,
            find_needs_attention,
            messages_connected,
            conversations,
            media,
        } => {
            let mut st = shared.lock().await;
            if let Some(name) = device_name.filter(|s| !s.trim().is_empty()) {
                st.snapshot.device_name = name.trim().to_string();
                st.snapshot.model = name.trim().to_string();
            }
            if let Some(b) = battery.filter(|b| (0..=100).contains(b)) {
                st.snapshot.battery = b;
                st.google_battery_seen = true;
            }
            if let Some(c) = charging {
                st.snapshot.charging = c;
            }
            if let Some(ssid) = wifi_ssid.filter(|s| !s.trim().is_empty()) {
                st.snapshot.wifi_ssid = Some(ssid.trim().to_string());
            }
            if let Some(txt) = phone_status_text {
                st.snapshot.phone_status_text = txt;
            }
            if let Some(b) = find_needs_attention {
                st.snapshot.find_needs_attention = b;
            }
            if let Some(b) = messages_connected {
                st.snapshot.messages_connected = b;
            }
            if let Some(convs) = conversations {
                st.snapshot.sms_conversations = convs;
            }
            if let Some(m) = media {
                if st.bt_media_player_path.is_none() {
                    st.snapshot.media = m;
                }
            }
            st.publish_if_changed();
            Response::ok()
        }
        Request::QuickShareSetVisibility { visibility } => {
            let qs = shared.lock().await.quick_share.clone();
            let Some(ctrl) = qs else {
                return Response::err("Quick Share is not running");
            };
            let label = ctrl.set_visibility(&visibility).await;
            let mut st = shared.lock().await;
            st.snapshot.quick_share.visibility = label.clone();
            st.config.quick_share_visible = label != "hidden";
            let _ = st.config.save();
            st.publish_if_changed();
            Response::ok_msg(match label.as_str() {
                "hidden" => "Quick Share hidden",
                "temporarily" => "Visible for 1 minute",
                _ => "Visible to nearby devices",
            })
        }
        Request::QuickShareSetAutoAccept { enabled } => {
            let mut st = shared.lock().await;
            st.snapshot.quick_share.auto_accept = enabled;
            st.config.quick_share_auto_accept = enabled;
            let _ = st.config.save();
            st.publish_if_changed();
            Response::ok_msg(if enabled {
                "Auto-accept enabled"
            } else {
                "Auto-accept disabled"
            })
        }
        Request::QuickShareScan => {
            let qs = shared.lock().await.quick_share.clone();
            let Some(ctrl) = qs else {
                return Response::err("Quick Share is not running");
            };
            match ctrl.rescan().await {
                Ok(()) => Response::ok_msg("Scanning for nearby devices…"),
                Err(e) => Response::err(format!("Scan failed: {e:#}")),
            }
        }
        Request::QuickShareRespond { transfer_id, accept } => {
            let (qs, active_id) = {
                let st = shared.lock().await;
                (
                    st.quick_share.clone(),
                    st.snapshot
                        .quick_share
                        .active_transfer
                        .as_ref()
                        .map(|t| t.id.clone()),
                )
            };
            let Some(ctrl) = qs else {
                return Response::err("Quick Share is not running");
            };
            let id = if transfer_id.is_empty() {
                active_id.unwrap_or_default()
            } else {
                transfer_id
            };
            if id.is_empty() {
                return Response::err("No active transfer");
            }
            match ctrl.respond(&id, accept) {
                Ok(()) => Response::ok_msg(if accept {
                    "Accepted transfer"
                } else {
                    "Declined transfer"
                }),
                Err(e) => Response::err(format!("{e:#}")),
            }
        }
        Request::QuickShareCancel { transfer_id } => {
            let (qs, active_id) = {
                let st = shared.lock().await;
                (
                    st.quick_share.clone(),
                    st.snapshot
                        .quick_share
                        .active_transfer
                        .as_ref()
                        .map(|t| t.id.clone()),
                )
            };
            let Some(ctrl) = qs else {
                return Response::err("Quick Share is not running");
            };
            let id = if transfer_id.is_empty() {
                active_id.unwrap_or_default()
            } else {
                transfer_id
            };
            if id.is_empty() {
                return Response::err("No active transfer");
            }
            match ctrl.cancel(&id) {
                Ok(()) => Response::ok_msg("Transfer cancelled"),
                Err(e) => Response::err(format!("{e:#}")),
            }
        }
        Request::QuickShareSendFiles {
            peer_id,
            local_paths,
        } => {
            let (qs, peer) = {
                let st = shared.lock().await;
                let needle = peer_id.to_lowercase();
                let found = st
                    .snapshot
                    .quick_share
                    .peers
                    .iter()
                    .find(|p| p.id == peer_id || p.name.to_lowercase().contains(&needle))
                    .cloned();
                (st.quick_share.clone(), found)
            };
            let Some(ctrl) = qs else {
                return Response::err("Quick Share is not running");
            };
            let Some(peer) = peer else {
                return Response::err("Device not found nearby");
            };
            match ctrl.send_files(&peer, local_paths).await {
                Ok(msg) => Response::ok_msg(msg),
                Err(e) => Response::err(format!("{e:#}")),
            }
        }
        Request::IngestGoogleNotification {
            app_name,
            title,
            body,
        } => {
            let mut st = shared.lock().await;
            let dup = st
                .snapshot
                .notifications
                .iter()
                .take(5)
                .any(|n| n.title == title && n.text == body);
            if !dup {
                let item = PhoneNotificationItem {
                    id: format!("google-{}", now_ms()),
                    app_name,
                    package_name: "com.google.android.apps.messaging".into(),
                    title: title.clone(),
                    text: body.clone(),
                    ticker: format!("{title}: {body}"),
                    timestamp: now_ms(),
                };
                st.snapshot.notifications.insert(0, item);
                st.snapshot.notifications.truncate(15);
                st.publish_if_changed();
            }
            Response::ok()
        }
        Request::LaunchMirror {
            turn_screen_off,
            max_fps,
        } => {
            let devs = phonelink_adb::telemetry::list_adb_devices().await;
            let Some(dev) = devs.into_iter().find(|d| d.state == "device") else {
                return Response::err(
                    "Connect Pixel 10 via USB or Wireless Debugging to mirror screen",
                );
            };
            {
                let mut st = shared.lock().await;
                st.snapshot.transport.adb_connected = true;
                st.snapshot.transport.adb_serial = dev.serial.clone();
                st.snapshot.transport.adb_transport = Some(dev.transport.clone());
                st.publish_if_changed();
            }
            match phonelink_adb::actions::launch_scrcpy_mirror(&dev.serial, turn_screen_off, max_fps)
            {
                Ok(()) => Response::ok_msg("Launching Pixel 10 screen mirror…"),
                Err(e) => Response::err(format!("Failed to launch screen mirror: {e:#}")),
            }
        }
        Request::LaunchCamera { facing } => {
            let devs = phonelink_adb::telemetry::list_adb_devices().await;
            let Some(dev) = devs.into_iter().find(|d| d.state == "device") else {
                return Response::err(
                    "Connect Pixel 10 via USB or Wireless Debugging to use camera",
                );
            };
            match phonelink_adb::actions::launch_continuity_camera(&dev.serial, &facing) {
                Ok(()) => Response::ok_msg(format!("Launching Pixel 10 {facing} camera…")),
                Err(e) => Response::err(format!("Failed to launch camera: {e:#}")),
            }
        }
        Request::CaptureScreenshot { to_clipboard } => {
            let devs = phonelink_adb::telemetry::list_adb_devices().await;
            let Some(dev) = devs.into_iter().find(|d| d.state == "device") else {
                return Response::err(
                    "Connect Pixel 10 via USB or Wireless Debugging to capture screenshot",
                );
            };
            match phonelink_adb::actions::capture_screenshot(&dev.serial, to_clipboard).await {
                Ok(path) => Response {
                    ok: true,
                    message: Some(format!("Saved screenshot: {path}")),
                    local_path: Some(path),
                    ..Response::default()
                },
                Err(e) => Response::err(format!("Screenshot failed: {e:#}")),
            }
        }
        _ => Response::err("Use Google apps in Phone Link for this action"),
    }
}

async fn handle_client(stream: UnixStream, shared: SharedState) {
    let (read_half, mut write_half) = stream.into_split();
    let mut reader = BufReader::new(read_half);
    let mut line = String::new();

    match reader.read_line(&mut line).await {
        Ok(0) | Err(_) => return,
        Ok(_) => {}
    }

    let req: Request = match serde_json::from_str(line.trim()) {
        Ok(r) => r,
        Err(e) => {
            let resp = Response::err(format!("Invalid request JSON: {e}"));
            if let Ok(mut out) = serde_json::to_string(&resp) {
                out.push('\n');
                let _ = write_half.write_all(out.as_bytes()).await;
            }
            return;
        }
    };

    if matches!(req, Request::Subscribe) {
        let (initial, mut rx) = {
            let st = shared.lock().await;
            (st.snapshot.clone(), st.tx.subscribe())
        };
        let ev = StreamEvent::Snapshot(Box::new(initial));
        if let Ok(mut payload) = serde_json::to_string(&ev) {
            payload.push('\n');
            if write_half.write_all(payload.as_bytes()).await.is_err() {
                return;
            }
        }
        loop {
            match rx.recv().await {
                Ok(mut ev_line) => {
                    ev_line.push('\n');
                    if write_half.write_all(ev_line.as_bytes()).await.is_err() {
                        break;
                    }
                }
                Err(broadcast::error::RecvError::Lagged(_)) => continue,
                Err(broadcast::error::RecvError::Closed) => break,
            }
        }
        return;
    }

    let resp = handle_request(&shared, req).await;
    if let Ok(mut out) = serde_json::to_string(&resp) {
        out.push('\n');
        let _ = write_half.write_all(out.as_bytes()).await;
    }
}

#[tokio::main]
async fn main() -> Result<()> {
    let args: Vec<String> = std::env::args().collect();
    let once = args.iter().any(|a| a == "--once");

    ensure_runtime_bridge_dir()?;
    let _ = fs::create_dir_all(default_download_dir());

    let config = PhoneLinkConfig::load();
    let shared = Arc::new(Mutex::new(DaemonState::new(config)));

    match quickshare::start_quick_share(Arc::clone(&shared)).await {
        Ok(ctrl) => {
            let mut st = shared.lock().await;
            st.quick_share = Some(Arc::new(ctrl));
            eprintln!("[phonelinkd] Google Quick Share active");
        }
        Err(e) => {
            eprintln!("[phonelinkd] Google Quick Share failed to start: {e:#}");
        }
    }

    poll_bluetooth_once(&shared).await;
    poll_media_once(&shared).await;

    if once {
        let st = shared.lock().await;
        println!("{}", serde_json::to_string_pretty(&st.snapshot)?);
        return Ok(());
    }

    let sock = socket_path();
    if sock.exists() {
        let _ = fs::remove_file(&sock);
    }
    let listener = UnixListener::bind(&sock)
        .with_context(|| format!("bind Unix socket {}", sock.display()))?;
    let _ = fs::set_permissions(&sock, fs::Permissions::from_mode(0o600));

    let poller_state = Arc::clone(&shared);
    tokio::spawn(async move {
        let mut tick: u32 = 0;
        loop {
            tokio::time::sleep(Duration::from_secs(2)).await;
            tick = tick.wrapping_add(1);
            if tick % 5 == 0 {
                poll_bluetooth_once(&poller_state).await;
            }
            poll_media_once(&poller_state).await;
        }
    });

    eprintln!("[phonelinkd] listening on {}", sock.display());

    loop {
        tokio::select! {
            accepted = listener.accept() => {
                match accepted {
                    Ok((stream, _)) => {
                        let st = Arc::clone(&shared);
                        tokio::spawn(async move {
                            handle_client(stream, st).await;
                        });
                    }
                    Err(e) => {
                        eprintln!("[phonelinkd] accept error: {e}");
                    }
                }
            }
            _ = tokio::signal::ctrl_c() => {
                break;
            }
        }
    }

    let _ = fs::remove_file(&sock);
    Ok(())
}

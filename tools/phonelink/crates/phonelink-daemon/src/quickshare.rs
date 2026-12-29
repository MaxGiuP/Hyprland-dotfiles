use std::fs;
use std::process::Stdio;
use std::sync::Arc;
use std::time::{Duration, Instant};

use anyhow::{anyhow, Result};
use phonelink_core::paths::{expand_tilde, now_ms};
use phonelink_core::{QuickSharePeer, QuickShareTransfer};
use rqs_lib::channel::{ChannelAction, ChannelDirection, ChannelMessage, TransferType};
use rqs_lib::{DeviceType, EndpointInfo, OutboundPayload, SendInfo, State, Visibility, RQS};
use tokio::io::AsyncWriteExt;
use tokio::sync::{broadcast, mpsc, Mutex};

use crate::{emit_desktop_alert, SharedState};

pub struct QuickShareController {
    rqs: Arc<Mutex<RQS>>,
    send_tx: mpsc::Sender<SendInfo>,
    msg_tx: broadcast::Sender<ChannelMessage>,
    shared: SharedState,
}

fn spawn_discovery_listener(mut disc_rx: broadcast::Receiver<EndpointInfo>, shared: SharedState) {
    tokio::spawn(async move {
        while let Ok(ep) = disc_rx.recv().await {
            let mut st = shared.lock().await;
            let peers = &mut st.snapshot.quick_share.peers;
            if ep.present == Some(false) {
                peers.retain(|p| p.id != ep.id && p.id != ep.fullname);
            } else if let (Some(ip), Some(port_s)) = (ep.ip, ep.port) {
                if let Ok(port) = port_s.parse::<u16>() {
                    let id = if ep.id.is_empty() {
                        ep.fullname
                    } else {
                        ep.id
                    };
                    let peer = QuickSharePeer {
                        id: id.clone(),
                        name: ep.name.unwrap_or_else(|| "Android Device".into()),
                        ip,
                        port,
                        device_type: device_type_label(&ep.rtype),
                    };
                    if let Some(existing) = peers.iter_mut().find(|p| p.id == id) {
                        *existing = peer;
                    } else {
                        peers.push(peer);
                    }
                }
            }
            st.publish_if_changed();
        }
    });
}

pub fn parse_visibility(vis: &str) -> Visibility {
    match vis.trim().to_ascii_lowercase().as_str() {
        "hidden" | "invisible" | "off" => Visibility::Invisible,
        "temporarily" | "temp" | "temporary" => Visibility::Temporarily,
        _ => Visibility::Visible,
    }
}

pub fn visibility_label(vis: Visibility) -> &'static str {
    match vis {
        Visibility::Visible => "visible",
        Visibility::Invisible => "hidden",
        Visibility::Temporarily => "temporarily",
    }
}

fn device_type_label(dt: &Option<DeviceType>) -> String {
    match dt {
        Some(DeviceType::Phone) => "phone".into(),
        Some(DeviceType::Tablet) => "tablet".into(),
        Some(DeviceType::Laptop) => "laptop".into(),
        _ => "device".into(),
    }
}

fn advertised_pc_name() -> String {
    fs::read_to_string("/etc/hostname")
        .map(|s| s.trim().to_string())
        .ok()
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| "Arch Desktop".to_string())
}

async fn copy_to_wayland_clipboard(text: &str) {
    let mut cmd = tokio::process::Command::new("wl-copy");
    cmd.stdin(Stdio::piped())
        .stdout(Stdio::null())
        .stderr(Stdio::null());
    if let Ok(mut child) = cmd.spawn() {
        if let Some(mut stdin) = child.stdin.take() {
            let _ = stdin.write_all(text.as_bytes()).await;
        }
        let _ = child.wait().await;
    }
}

pub async fn start_quick_share(shared: SharedState) -> Result<QuickShareController> {
    let (initial_vis, download_dir, auto_accept) = {
        let st = shared.lock().await;
        let vis = if st.config.quick_share_visible {
            Visibility::Visible
        } else {
            Visibility::Invisible
        };
        let dl = expand_tilde(&st.config.download_dir);
        (vis, dl, st.config.quick_share_auto_accept)
    };
    let _ = fs::create_dir_all(&download_dir);
    let download_dir_str = download_dir.to_string_lossy().to_string();

    let mut rqs = RQS::new(initial_vis, None, Some(download_dir));
    let (send_tx, _ble_rx) = rqs.run().await?;
    let msg_tx = rqs.message_sender.clone();
    let mut msg_rx = rqs.message_sender.subscribe();

    let (disc_tx, disc_rx) = broadcast::channel::<EndpointInfo>(32);
    rqs.discovery(disc_tx)?;

    let rqs_arc = Arc::new(Mutex::new(rqs));

    {
        let mut st = shared.lock().await;
        st.snapshot.quick_share.active = true;
        st.snapshot.quick_share.visibility = visibility_label(initial_vis).to_string();
        st.snapshot.quick_share.advertised_name = advertised_pc_name();
        st.snapshot.quick_share.auto_accept = auto_accept;
        st.publish_if_changed();
    }

    // Peer discovery task (_FC9F5ED42C8A._tcp.local.)
    spawn_discovery_listener(disc_rx, Arc::clone(&shared));

    // Transfer state & consent listener
    let shared_msg = Arc::clone(&shared);
    let msg_tx_consent = msg_tx.clone();
    tokio::spawn(async move {
        let mut last_progress_push = Instant::now() - Duration::from_secs(1);
        while let Ok(msg) = msg_rx.recv().await {
            if msg.direction != ChannelDirection::LibToFront {
                continue;
            }
            let Some(state) = msg.state else {
                continue;
            };
            let meta = msg.meta;
            let direction = match msg.rtype {
                Some(TransferType::Outbound) => "outbound",
                _ => "inbound",
            }
            .to_string();

            let peer_name = meta
                .as_ref()
                .and_then(|m| m.source.as_ref())
                .map(|s| s.name.clone())
                .filter(|n| !n.is_empty())
                .unwrap_or_else(|| "Nearby Device".into());
            let pin_code = meta.as_ref().and_then(|m| m.pin_code.clone());
            let files = meta
                .as_ref()
                .and_then(|m| m.files.clone())
                .unwrap_or_default();
            let text_payload = meta.as_ref().and_then(|m| m.text_payload.clone());
            let text_type = meta
                .as_ref()
                .and_then(|m| m.text_type.as_ref())
                .map(|t| format!("{t:?}"));
            let total_bytes = meta.as_ref().map(|m| m.total_bytes).unwrap_or(0);
            let ack_bytes = meta.as_ref().map(|m| m.ack_bytes).unwrap_or(0);
            let dest_dir = meta
                .as_ref()
                .and_then(|m| m.destination.clone())
                .unwrap_or_else(|| download_dir_str.clone());

            match state {
                State::WaitingForUserConsent => {
                    let transfer = QuickShareTransfer {
                        id: msg.id.clone(),
                        direction,
                        peer_name: peer_name.clone(),
                        pin_code: pin_code.clone(),
                        state: "waiting_consent".into(),
                        files,
                        text_payload,
                        text_type,
                        total_bytes,
                        ack_bytes,
                        destination_dir: dest_dir,
                        timestamp_ms: now_ms(),
                    };
                    let auto_accept_now = {
                        let mut st = shared_msg.lock().await;
                        st.snapshot.quick_share.active_transfer = Some(transfer);
                        st.publish_if_changed();
                        st.config.quick_share_auto_accept
                    };
                    if auto_accept_now {
                        let _ = msg_tx_consent.send(ChannelMessage {
                            id: msg.id,
                            direction: ChannelDirection::FrontToLib,
                            action: Some(ChannelAction::AcceptTransfer),
                            ..Default::default()
                        });
                    } else {
                        let pin = pin_code.unwrap_or_else(|| "----".into());
                        emit_desktop_alert(
                            &format!("Google Quick Share — {peer_name}"),
                            &format!("PIN {pin} · Open Phone Link to accept transfer"),
                        );
                    }
                }
                State::ReceivingFiles | State::SendingFiles => {
                    let mut st = shared_msg.lock().await;
                    let transfer = QuickShareTransfer {
                        id: msg.id,
                        direction,
                        peer_name,
                        pin_code,
                        state: "transferring".into(),
                        files,
                        text_payload,
                        text_type,
                        total_bytes,
                        ack_bytes,
                        destination_dir: dest_dir,
                        timestamp_ms: now_ms(),
                    };
                    st.snapshot.quick_share.active_transfer = Some(transfer);
                    if last_progress_push.elapsed() >= Duration::from_millis(150) {
                        st.publish_if_changed();
                        last_progress_push = Instant::now();
                    }
                }
                State::Finished => {
                    let transfer = QuickShareTransfer {
                        id: msg.id,
                        direction: direction.clone(),
                        peer_name: peer_name.clone(),
                        pin_code,
                        state: "finished".into(),
                        files: files.clone(),
                        text_payload: text_payload.clone(),
                        text_type,
                        total_bytes,
                        ack_bytes: total_bytes.max(ack_bytes),
                        destination_dir: dest_dir.clone(),
                        timestamp_ms: now_ms(),
                    };
                    {
                        let mut st = shared_msg.lock().await;
                        st.snapshot.quick_share.active_transfer = None;
                        st.snapshot.quick_share.history.insert(0, transfer);
                        st.snapshot.quick_share.history.truncate(20);
                        st.publish_if_changed();
                    }
                    if let Some(ref txt) = text_payload {
                        if !txt.is_empty() && direction == "inbound" {
                            copy_to_wayland_clipboard(txt).await;
                            emit_desktop_alert("Quick Share Text Copied", txt);
                        }
                    } else if direction == "inbound" {
                        let summary = if files.is_empty() {
                            format!("Saved to {dest_dir}")
                        } else {
                            format!("{} → {dest_dir}", files.join(", "))
                        };
                        emit_desktop_alert(
                            &format!("Quick Share Received ({peer_name})"),
                            &summary,
                        );
                    }
                }
                State::Rejected | State::Cancelled | State::Disconnected => {
                    let mut st = shared_msg.lock().await;
                    let had_active = st
                        .snapshot
                        .quick_share
                        .active_transfer
                        .as_ref()
                        .is_some_and(|t| t.id == msg.id);
                    if had_active {
                        if let Some(mut old) = st.snapshot.quick_share.active_transfer.take() {
                            old.state = format!("{state:?}").to_ascii_lowercase();
                            old.timestamp_ms = now_ms();
                            st.snapshot.quick_share.history.insert(0, old);
                            st.snapshot.quick_share.history.truncate(20);
                        }
                        st.publish_if_changed();
                    }
                }
                _ => {}
            }
        }
    });

    Ok(QuickShareController {
        rqs: rqs_arc,
        send_tx,
        msg_tx,
        shared,
    })
}

impl QuickShareController {
    pub async fn rescan(&self) -> Result<()> {
        let current_vis = {
            let st = self.shared.lock().await;
            st.snapshot.quick_share.visibility.clone()
        };
        let mut rqs = self.rqs.lock().await;
        rqs.stop_discovery();
        let (disc_tx, disc_rx) = broadcast::channel::<EndpointInfo>(32);
        rqs.discovery(disc_tx)?;
        let vis = parse_visibility(&current_vis);
        rqs.change_visibility(vis);
        drop(rqs);
        spawn_discovery_listener(disc_rx, Arc::clone(&self.shared));
        Ok(())
    }

    pub async fn set_visibility(&self, vis_str: &str) -> String {
        let vis = parse_visibility(vis_str);
        self.rqs.lock().await.change_visibility(vis);
        visibility_label(vis).to_string()
    }

    pub fn respond(&self, transfer_id: &str, accept: bool) -> Result<()> {
        let action = if accept {
            ChannelAction::AcceptTransfer
        } else {
            ChannelAction::RejectTransfer
        };
        self.msg_tx
            .send(ChannelMessage {
                id: transfer_id.to_string(),
                direction: ChannelDirection::FrontToLib,
                action: Some(action),
                ..Default::default()
            })
            .map_err(|_| anyhow!("Quick Share channel closed"))?;
        Ok(())
    }

    pub fn cancel(&self, transfer_id: &str) -> Result<()> {
        self.msg_tx
            .send(ChannelMessage {
                id: transfer_id.to_string(),
                direction: ChannelDirection::FrontToLib,
                action: Some(ChannelAction::CancelTransfer),
                ..Default::default()
            })
            .map_err(|_| anyhow!("Quick Share channel closed"))?;
        Ok(())
    }

    pub async fn send_files(
        &self,
        peer: &QuickSharePeer,
        local_paths: Vec<String>,
    ) -> Result<String> {
        if local_paths.is_empty() {
            return Err(anyhow!("No files specified"));
        }
        let info = SendInfo {
            id: peer.id.clone(),
            name: peer.name.clone(),
            addr: format!("{}:{}", peer.ip, peer.port),
            ob: OutboundPayload::Files(local_paths.clone()),
        };
        self.send_tx
            .send(info)
            .await
            .map_err(|_| anyhow!("Quick Share sender unavailable"))?;
        Ok(format!(
            "Sending {} file(s) to {} via Google Quick Share",
            local_paths.len(),
            peer.name
        ))
    }
}

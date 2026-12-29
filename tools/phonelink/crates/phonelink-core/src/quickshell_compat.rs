use serde::Serialize;

use crate::model::{CallInfo, MediaInfo, PhoneSnapshot, QuickShareTransfer, TransportState};
use crate::paths::{default_download_dir, google_web_cookies_path};

#[derive(Clone, Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct CompatCapabilities {
    pub ping: bool,
    pub ring: bool,
    pub clipboard: bool,
    pub lock: bool,
    pub storage: bool,
    pub share: bool,
    pub sms: bool,
    pub mpris: bool,
    pub remote_commands: bool,
}

#[derive(Clone, Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct CompatNotification {
    pub app_name: String,
    pub package_name: String,
    pub title: String,
    pub text: String,
    pub ticker: String,
    pub icon_path: String,
}

#[derive(Clone, Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct CompatSmsConversation {
    pub contact: String,
    pub address: String,
    pub body: String,
    pub timestamp: i64,
    pub thread_id: i64,
    pub read: bool,
    pub sent: bool,
}

#[derive(Clone, Debug, Serialize)]
pub struct CompatRemoteCommand {
    pub id: String,
    pub name: String,
}

#[derive(Clone, Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct CompatQuickSharePeer {
    pub id: String,
    pub name: String,
    pub device_type: String,
}

#[derive(Clone, Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct CompatQuickShareTransfer {
    pub id: String,
    pub direction: String,
    pub peer_name: String,
    pub pin_code: Option<String>,
    pub state: String,
    pub files: Vec<String>,
    pub text_payload: Option<String>,
    pub total_bytes: u64,
    pub ack_bytes: u64,
    pub destination_dir: String,
}

impl From<&QuickShareTransfer> for CompatQuickShareTransfer {
    fn from(tr: &QuickShareTransfer) -> Self {
        Self {
            id: tr.id.clone(),
            direction: tr.direction.clone(),
            peer_name: tr.peer_name.clone(),
            pin_code: tr.pin_code.clone(),
            state: tr.state.clone(),
            files: tr.files.clone(),
            text_payload: tr.text_payload.clone(),
            total_bytes: tr.total_bytes,
            ack_bytes: tr.ack_bytes,
            destination_dir: tr.destination_dir.clone(),
        }
    }
}

#[derive(Clone, Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct CompatQuickShare {
    pub active: bool,
    pub visibility: String,
    pub advertised_name: String,
    pub auto_accept: bool,
    pub peers: Vec<CompatQuickSharePeer>,
    pub active_transfer: Option<CompatQuickShareTransfer>,
    pub history: Vec<CompatQuickShareTransfer>,
}

#[derive(Clone, Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct CompatDevice {
    pub id: String,
    pub name: String,
    pub available: bool,
    pub google_signed_in: bool,
    pub notification_count: usize,
    pub notifications: Vec<CompatNotification>,
    pub battery: i32,
    pub charging: bool,
    pub remote_commands: Vec<CompatRemoteCommand>,
    pub mount_point: String,
    pub sms_conversations: Vec<CompatSmsConversation>,
    pub capabilities: CompatCapabilities,
    pub quick_share: CompatQuickShare,
    pub phone_status_text: String,
    pub messages_connected: bool,
    pub find_needs_attention: bool,
    pub media: MediaInfo,
    pub transport: TransportState,
    pub call: CallInfo,
    pub model: String,
    pub android_version: String,
    pub wifi_ssid: Option<String>,
    pub sms_status_hint: String,
}

#[derive(Clone, Debug, Serialize)]
pub struct CompatPayload {
    pub devices: Vec<CompatDevice>,
    pub error: String,
}

pub fn to_compat_payload(snapshot: &PhoneSnapshot) -> CompatPayload {
    let notifications: Vec<CompatNotification> = snapshot
        .notifications
        .iter()
        .take(12)
        .map(|n| CompatNotification {
            app_name: n.app_name.clone(),
            package_name: n.package_name.clone(),
            title: n.title.clone(),
            text: n.text.clone(),
            ticker: if n.ticker.is_empty() {
                format!("{}: {}", n.app_name, n.title)
            } else {
                n.ticker.clone()
            },
            icon_path: String::new(),
        })
        .collect();

    let sms_conversations: Vec<CompatSmsConversation> = snapshot
        .sms_conversations
        .iter()
        .take(20)
        .map(|c| CompatSmsConversation {
            contact: if c.contact.is_empty() {
                c.address.clone()
            } else {
                c.contact.clone()
            },
            address: c.address.clone(),
            body: c.body.clone(),
            timestamp: c.timestamp,
            thread_id: c.thread_id,
            read: c.read,
            sent: c.sent,
        })
        .collect();

    let remote_commands = vec![
        CompatRemoteCommand {
            id: "quickshare".to_string(),
            name: "Quick Share".to_string(),
        },
        CompatRemoteCommand {
            id: "messages".to_string(),
            name: "Messages".to_string(),
        },
        CompatRemoteCommand {
            id: "photos".to_string(),
            name: "Photos".to_string(),
        },
        CompatRemoteCommand {
            id: "find".to_string(),
            name: "Find Phone".to_string(),
        },
        CompatRemoteCommand {
            id: "contacts".to_string(),
            name: "Contacts".to_string(),
        },
    ];

    let quick_share = CompatQuickShare {
        active: snapshot.quick_share.active,
        visibility: snapshot.quick_share.visibility.clone(),
        advertised_name: snapshot.quick_share.advertised_name.clone(),
        auto_accept: snapshot.quick_share.auto_accept,
        peers: snapshot
            .quick_share
            .peers
            .iter()
            .map(|p| CompatQuickSharePeer {
                id: p.id.clone(),
                name: p.name.clone(),
                device_type: p.device_type.clone(),
            })
            .collect(),
        active_transfer: snapshot
            .quick_share
            .active_transfer
            .as_ref()
            .map(CompatQuickShareTransfer::from),
        history: snapshot
            .quick_share
            .history
            .iter()
            .take(6)
            .map(CompatQuickShareTransfer::from)
            .collect(),
    };

    let device = CompatDevice {
        id: snapshot.device_id.clone(),
        name: if snapshot.device_name.is_empty() {
            "Pixel 10".to_string()
        } else {
            snapshot.device_name.clone()
        },
        available: snapshot.is_available() || snapshot.quick_share.active,
        google_signed_in: google_web_cookies_path().exists(),
        notification_count: notifications.len(),
        notifications,
        battery: snapshot.battery,
        charging: snapshot.charging,
        remote_commands,
        mount_point: default_download_dir().to_string_lossy().to_string(),
        sms_conversations,
        capabilities: CompatCapabilities {
            ping: snapshot.transport.adb_connected,
            ring: true,
            clipboard: snapshot.transport.adb_connected,
            lock: snapshot.transport.adb_connected,
            storage: true,
            share: true,
            sms: true,
            mpris: true,
            remote_commands: true,
        },
        quick_share,
        phone_status_text: snapshot.phone_status_text.clone(),
        messages_connected: snapshot.messages_connected,
        find_needs_attention: snapshot.find_needs_attention,
        media: snapshot.media.clone(),
        transport: snapshot.transport.clone(),
        call: snapshot.call.clone(),
        model: snapshot.model.clone(),
        android_version: snapshot.android_version.clone(),
        wifi_ssid: snapshot.wifi_ssid.clone(),
        sms_status_hint: snapshot.sms_status_hint.clone(),
    };

    CompatPayload {
        devices: vec![device],
        error: snapshot.last_error.clone(),
    }
}

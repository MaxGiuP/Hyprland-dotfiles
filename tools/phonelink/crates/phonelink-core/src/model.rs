use serde::{Deserialize, Serialize};

#[derive(Clone, Debug, Default, Serialize, Deserialize, PartialEq)]
pub struct TransportState {
    pub adb_connected: bool,
    pub adb_serial: String,
    pub adb_transport: Option<String>, // "wifi" | "usb"
    pub lan_ip: Option<String>,
    pub bt_paired: bool,
    pub bt_connected: bool,
    pub bt_mac: Option<String>,
    pub obex_map_ready: bool,
}

#[derive(Clone, Debug, Default, Serialize, Deserialize, PartialEq)]
pub struct MediaInfo {
    pub app: String,
    pub title: String,
    pub artist: String,
    pub playing: bool,
    pub volume_pct: i32,
}

#[derive(Clone, Debug, Default, Serialize, Deserialize, PartialEq)]
pub struct PhoneNotificationItem {
    pub id: String,
    pub app_name: String,
    pub package_name: String,
    pub title: String,
    pub text: String,
    pub ticker: String,
    pub timestamp: i64,
}

#[derive(Clone, Debug, Default, Serialize, Deserialize, PartialEq)]
pub struct SmsConversationItem {
    pub contact: String,
    pub address: String,
    pub body: String,
    pub timestamp: i64,
    pub thread_id: i64,
    pub read: bool,
    pub sent: bool,
}

#[derive(Clone, Debug, Default, Serialize, Deserialize, PartialEq)]
pub struct SmsMessageItem {
    pub id: String,
    pub address: String,
    pub contact: String,
    pub body: String,
    pub timestamp: i64,
    pub sent: bool,
}

#[derive(Clone, Debug, Default, Serialize, Deserialize, PartialEq)]
pub struct AndroidAppItem {
    pub name: String,
    pub package: String,
    pub system: bool,
    pub pinned: bool,
}

#[derive(Clone, Debug, Default, Serialize, Deserialize, PartialEq)]
pub struct PhotoItem {
    pub remote_path: String,
    pub name: String,
    pub modified_ts: i64,
    pub size_bytes: u64,
    pub local_thumb: Option<String>,
    pub local_full: Option<String>,
}

#[derive(Clone, Debug, Default, Serialize, Deserialize, PartialEq)]
pub struct RemoteFileItem {
    pub path: String,
    pub name: String,
    pub is_dir: bool,
    pub size_bytes: u64,
    pub modified_ts: i64,
}

#[derive(Clone, Debug, Serialize, Deserialize, PartialEq)]
pub struct CallInfo {
    pub state: String, // "idle" | "ringing" | "offhook"
    pub number: String,
    pub contact: String,
}

impl Default for CallInfo {
    fn default() -> Self {
        Self {
            state: "idle".to_string(),
            number: String::new(),
            contact: String::new(),
        }
    }
}

#[derive(Clone, Debug, Default, Serialize, Deserialize, PartialEq)]
pub struct PairingQrInfo {
    pub service_name: String,
    pub password: String,
    pub qr_payload: String,
    pub svg_markup: String,
    #[serde(default)]
    pub qr_image_path: String,
    #[serde(default)]
    pub stage: String, // "camera_url" | "adb_scanner"
    #[serde(default)]
    pub url_token: String,
    #[serde(default)]
    pub smart_url: String,
    #[serde(default)]
    pub camera_qr_image_path: String,
    #[serde(default)]
    pub active_qr_image_path: String,
    #[serde(default)]
    pub detected_phone_ip: Option<String>,
    pub status: String,
    pub discovered_pairing_endpoints: Vec<String>,
    pub discovered_connect_endpoints: Vec<String>,
}

#[derive(Clone, Debug, Default, Serialize, Deserialize, PartialEq)]
pub struct QuickSharePeer {
    pub id: String,
    pub name: String,
    pub ip: String,
    pub port: u16,
    pub device_type: String,
}

#[derive(Clone, Debug, Default, Serialize, Deserialize, PartialEq)]
pub struct QuickShareTransfer {
    pub id: String,
    pub direction: String, // "inbound" | "outbound"
    pub peer_name: String,
    pub pin_code: Option<String>,
    pub state: String, // "waiting_consent" | "transferring" | "finished" | "rejected" | "cancelled"
    pub files: Vec<String>,
    pub text_payload: Option<String>,
    pub text_type: Option<String>,
    pub total_bytes: u64,
    pub ack_bytes: u64,
    pub destination_dir: String,
    pub timestamp_ms: i64,
}

#[derive(Clone, Debug, Serialize, Deserialize, PartialEq)]
pub struct QuickShareState {
    pub active: bool,
    pub visibility: String, // "visible" | "temporarily" | "hidden"
    pub advertised_name: String,
    pub auto_accept: bool,
    pub peers: Vec<QuickSharePeer>,
    pub active_transfer: Option<QuickShareTransfer>,
    pub history: Vec<QuickShareTransfer>,
}

impl Default for QuickShareState {
    fn default() -> Self {
        Self {
            active: false,
            visibility: "visible".to_string(),
            advertised_name: "Arch Desktop".to_string(),
            auto_accept: false,
            peers: Vec::new(),
            active_transfer: None,
            history: Vec::new(),
        }
    }
}

#[derive(Clone, Debug, Serialize, Deserialize, PartialEq)]
pub struct PhoneSnapshot {
    pub device_id: String,
    pub device_name: String,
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
    pub transport: TransportState,
    pub media: MediaInfo,
    pub call: CallInfo,
    pub notifications: Vec<PhoneNotificationItem>,
    pub sms_conversations: Vec<SmsConversationItem>,
    pub sms_status_hint: String,
    pub apps: Vec<AndroidAppItem>,
    pub photos: Vec<PhotoItem>,
    pub pairing: PairingQrInfo,
    #[serde(default)]
    pub quick_share: QuickShareState,
    #[serde(default)]
    pub phone_status_text: String,
    #[serde(default)]
    pub messages_connected: bool,
    #[serde(default)]
    pub find_needs_attention: bool,
    pub last_error: String,
    pub updated_ms: i64,
}

impl Default for PhoneSnapshot {
    fn default() -> Self {
        Self {
            device_id: "pixel10".to_string(),
            device_name: "Pixel 10".to_string(),
            model: "Pixel 10".to_string(),
            android_version: String::new(),
            screen_width: 1080,
            screen_height: 2424,
            screen_awake: false,
            locked: false,
            battery: -1,
            charging: false,
            temperature_c: None,
            wifi_ssid: None,
            transport: TransportState::default(),
            media: MediaInfo {
                volume_pct: -1,
                ..MediaInfo::default()
            },
            call: CallInfo::default(),
            notifications: Vec::new(),
            sms_conversations: Vec::new(),
            sms_status_hint: String::new(),
            apps: Vec::new(),
            photos: Vec::new(),
            pairing: PairingQrInfo::default(),
            quick_share: QuickShareState::default(),
            phone_status_text: String::new(),
            messages_connected: false,
            find_needs_attention: false,
            last_error: String::new(),
            updated_ms: 0,
        }
    }
}

impl PhoneSnapshot {
    pub fn is_available(&self) -> bool {
        self.transport.adb_connected || self.transport.bt_connected
    }
}

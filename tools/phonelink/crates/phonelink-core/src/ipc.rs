use serde::{Deserialize, Serialize};

use crate::model::{
    MediaInfo, PhoneSnapshot, RemoteFileItem, SmsConversationItem, SmsMessageItem,
};

#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(tag = "type", rename_all = "snake_case")]
pub enum Request {
    GetSnapshot,
    Subscribe,
    Refresh,
    StartQrPairing,
    SetQrStage {
        stage: String,
    },
    PairWithCode {
        endpoint: String,
        code: String,
    },
    ConnectTcp {
        endpoint: String,
    },
    EnableUsbWireless,
    PairBluetooth {
        mac: Option<String>,
    },
    LaunchMirror {
        turn_screen_off: bool,
        max_fps: u16,
    },
    LaunchApp {
        package: String,
        app_name: String,
        virtual_display: bool,
    },
    LaunchCamera {
        facing: String,
    },
    RingPhone,
    PingPhone {
        message: String,
    },
    LockPhone {
        lock: bool,
    },
    CaptureScreenshot {
        to_clipboard: bool,
    },
    PushClipboard {
        text: Option<String>,
    },
    PullClipboard,
    MediaControl {
        action: String,
        volume: Option<i32>,
    },
    ListDir {
        path: String,
    },
    PushFiles {
        local_paths: Vec<String>,
        remote_dir: String,
    },
    PullFile {
        remote_path: String,
        local_dir: Option<String>,
        to_clipboard: bool,
    },
    RefreshPhotos,
    EnsurePhotoThumb {
        remote_path: String,
    },
    GetSmsThread {
        address_or_thread: String,
    },
    SendSms {
        destination: String,
        body: String,
    },
    DialCall {
        number: String,
    },
    CallAction {
        action: String,
    },
    TogglePinApp {
        package: String,
    },
    QuickShareSetVisibility {
        visibility: String,
    },
    QuickShareSetAutoAccept {
        enabled: bool,
    },
    QuickShareScan,
    QuickShareRespond {
        transfer_id: String,
        accept: bool,
    },
    QuickShareCancel {
        transfer_id: String,
    },
    QuickShareSendFiles {
        peer_id: String,
        local_paths: Vec<String>,
    },
    IngestGoogleNotification {
        app_name: String,
        title: String,
        body: String,
    },
    IngestGoogleTelemetry {
        #[serde(default)]
        device_name: Option<String>,
        #[serde(default)]
        battery: Option<i32>,
        #[serde(default)]
        charging: Option<bool>,
        #[serde(default)]
        wifi_ssid: Option<String>,
        #[serde(default)]
        phone_status_text: Option<String>,
        #[serde(default)]
        find_needs_attention: Option<bool>,
        #[serde(default)]
        messages_connected: Option<bool>,
        #[serde(default)]
        conversations: Option<Vec<SmsConversationItem>>,
        #[serde(default)]
        media: Option<MediaInfo>,
    },
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct Response {
    pub ok: bool,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub message: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub error: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub snapshot: Option<Box<PhoneSnapshot>>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub files: Option<Vec<RemoteFileItem>>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub messages: Option<Vec<SmsMessageItem>>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub local_path: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub text: Option<String>,
}

impl Response {
    pub fn ok() -> Self {
        Self {
            ok: true,
            ..Self::default()
        }
    }

    pub fn ok_msg(msg: impl Into<String>) -> Self {
        Self {
            ok: true,
            message: Some(msg.into()),
            ..Self::default()
        }
    }

    pub fn ok_snapshot(snapshot: PhoneSnapshot) -> Self {
        Self {
            ok: true,
            snapshot: Some(Box::new(snapshot)),
            ..Self::default()
        }
    }

    pub fn err(msg: impl Into<String>) -> Self {
        Self {
            ok: false,
            error: Some(msg.into()),
            ..Self::default()
        }
    }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(tag = "event", rename_all = "snake_case")]
pub enum StreamEvent {
    Snapshot(Box<PhoneSnapshot>),
    MediaCommand {
        action: String,
        volume: Option<i32>,
    },
    GoogleAction {
        action: String,
    },
}

use std::fs;
use std::path::Path;

use anyhow::Result;
use serde::{Deserialize, Serialize};

use crate::paths::{atomic_write_json, config_path};

fn default_true() -> bool {
    true
}

#[derive(Clone, Debug, Serialize, Deserialize, PartialEq)]
pub struct PhoneLinkConfig {
    pub device_name: String,
    pub known_ips: Vec<String>,
    pub known_bt_mac: Option<String>,
    pub pinned_apps: Vec<String>,
    pub download_dir: String,
    #[serde(default = "default_true")]
    pub quick_share_visible: bool,
    #[serde(default)]
    pub quick_share_auto_accept: bool,
}

impl Default for PhoneLinkConfig {
    fn default() -> Self {
        Self {
            device_name: "Pixel 10".to_string(),
            known_ips: Vec::new(),
            known_bt_mac: None,
            pinned_apps: vec![
                "com.whatsapp".to_string(),
                "com.google.android.apps.messaging".to_string(),
                "com.google.android.gm".to_string(),
                "com.instagram.android".to_string(),
                "com.google.android.GoogleCamera".to_string(),
            ],
            download_dir: "~/Downloads/Pixel10".to_string(),
            quick_share_visible: true,
            quick_share_auto_accept: false,
        }
    }
}

impl PhoneLinkConfig {
    pub fn load() -> Self {
        Self::load_from(&config_path())
    }

    pub fn load_from(path: &Path) -> Self {
        match fs::read_to_string(path) {
            Ok(raw) => serde_json::from_str(&raw).unwrap_or_default(),
            Err(_) => Self::default(),
        }
    }

    pub fn save(&self) -> Result<()> {
        self.save_to(&config_path())
    }

    pub fn save_to(&self, path: &Path) -> Result<()> {
        let _ = atomic_write_json(path, self)?;
        Ok(())
    }

    pub fn remember_ip(&mut self, ip: &str) -> bool {
        let clean = ip.trim();
        if clean.is_empty() || clean == "127.0.0.1" {
            return false;
        }
        if self.known_ips.first().map(|s| s.as_str()) == Some(clean) {
            return false;
        }
        self.known_ips.retain(|x| x != clean);
        self.known_ips.insert(0, clean.to_string());
        self.known_ips.truncate(6);
        true
    }

    pub fn toggle_pin_app(&mut self, package: &str) -> bool {
        if let Some(pos) = self.pinned_apps.iter().position(|p| p == package) {
            self.pinned_apps.remove(pos);
            false
        } else {
            self.pinned_apps.push(package.to_string());
            true
        }
    }
}

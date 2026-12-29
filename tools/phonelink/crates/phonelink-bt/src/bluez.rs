use std::collections::HashMap;
use std::time::Duration;

use anyhow::{anyhow, Context, Result};
use phonelink_core::MediaInfo;
use zbus::zvariant::{OwnedObjectPath, OwnedValue, Value};
use zbus::{Connection, Proxy};

type ManagedObjects = HashMap<OwnedObjectPath, HashMap<String, HashMap<String, OwnedValue>>>;

#[derive(Clone, Debug, Default)]
pub struct BtPhoneState {
    pub paired: bool,
    pub connected: bool,
    pub mac: Option<String>,
    pub name: Option<String>,
    pub object_path: Option<String>,
    pub battery: Option<i32>,
    pub media: Option<MediaInfo>,
    pub media_player_path: Option<String>,
}

fn prop_str(props: &HashMap<String, OwnedValue>, key: &str) -> Option<String> {
    props
        .get(key)
        .and_then(|v| String::try_from(v.clone()).ok())
}

fn prop_bool(props: &HashMap<String, OwnedValue>, key: &str) -> bool {
    props
        .get(key)
        .and_then(|v| bool::try_from(v.clone()).ok())
        .unwrap_or(false)
}

fn prop_u8(props: &HashMap<String, OwnedValue>, key: &str) -> Option<u8> {
    props.get(key).and_then(|v| u8::try_from(v.clone()).ok())
}

pub async fn query_bt_phone(
    device_name_hint: &str,
    known_mac: Option<&str>,
) -> Result<BtPhoneState> {
    let conn = Connection::system()
        .await
        .context("connect to system D-Bus for BlueZ")?;
    let obj_mgr = Proxy::new(
        &conn,
        "org.bluez",
        "/",
        "org.freedesktop.DBus.ObjectManager",
    )
    .await?;
    let objects: ManagedObjects = obj_mgr.call("GetManagedObjects", &()).await?;

    let mut best: Option<BtPhoneState> = None;
    let hint_lower = device_name_hint.to_lowercase();

    for (path, ifaces) in &objects {
        let Some(dev) = ifaces.get("org.bluez.Device1") else {
            continue;
        };
        let icon = prop_str(dev, "Icon").unwrap_or_default();
        let name = prop_str(dev, "Name").unwrap_or_default();
        let mac = prop_str(dev, "Address").unwrap_or_default();
        let mac_match = known_mac.is_some_and(|m| m.eq_ignore_ascii_case(&mac));
        let name_match = !hint_lower.is_empty() && name.to_lowercase().contains(&hint_lower);
        let is_phone = icon == "phone" || name.to_lowercase().contains("pixel");
        if !mac_match && !name_match && !is_phone {
            continue;
        }
        let battery = ifaces
            .get("org.bluez.Battery1")
            .and_then(|b| prop_u8(b, "Percentage"))
            .map(|p| p as i32);
        let candidate = BtPhoneState {
            paired: prop_bool(dev, "Paired"),
            connected: prop_bool(dev, "Connected"),
            mac: (!mac.is_empty()).then_some(mac),
            name: (!name.is_empty()).then_some(name),
            object_path: Some(path.as_str().to_string()),
            battery,
            media: None,
            media_player_path: None,
        };
        if mac_match || candidate.connected || best.is_none() {
            best = Some(candidate);
        }
    }

    let mut state = best.unwrap_or_default();
    if let Some(dev_path) = state.object_path.clone() {
        for (path, ifaces) in &objects {
            if !path.as_str().starts_with(&dev_path) {
                continue;
            }
            if let Some(mp) = ifaces.get("org.bluez.MediaPlayer1") {
                let status = prop_str(mp, "Status").unwrap_or_default();
                let mut title = String::new();
                let mut artist = String::new();
                if let Some(track_val) = mp.get("Track") {
                    if let Ok(dict) =
                        HashMap::<String, OwnedValue>::try_from(track_val.clone())
                    {
                        title = prop_str(&dict, "Title").unwrap_or_default();
                        artist = prop_str(&dict, "Artist").unwrap_or_default();
                    }
                }
                state.media = Some(MediaInfo {
                    app: "Bluetooth".to_string(),
                    title,
                    artist,
                    playing: status == "playing",
                    volume_pct: -1,
                });
                state.media_player_path = Some(path.as_str().to_string());
                break;
            }
        }
    }

    Ok(state)
}

pub async fn pair_and_connect(target_mac_or_name: Option<&str>) -> Result<String> {
    let conn = Connection::system()
        .await
        .context("connect to system D-Bus")?;
    let adapter = Proxy::new(&conn, "org.bluez", "/org/bluez/hci0", "org.bluez.Adapter1").await?;
    let _ = adapter.call::<_, _, ()>("StartDiscovery", &()).await;
    tokio::time::sleep(Duration::from_secs(3)).await;

    let obj_mgr = Proxy::new(
        &conn,
        "org.bluez",
        "/",
        "org.freedesktop.DBus.ObjectManager",
    )
    .await?;
    let objects: ManagedObjects = obj_mgr.call("GetManagedObjects", &()).await?;
    let needle = target_mac_or_name.unwrap_or("pixel").to_lowercase();

    let mut found_path: Option<String> = None;
    let mut found_label = String::new();
    for (path, ifaces) in &objects {
        let Some(dev) = ifaces.get("org.bluez.Device1") else {
            continue;
        };
        let mac = prop_str(dev, "Address").unwrap_or_default();
        let name = prop_str(dev, "Name").unwrap_or_default();
        let icon = prop_str(dev, "Icon").unwrap_or_default();
        if mac.to_lowercase() == needle
            || name.to_lowercase().contains(&needle)
            || (needle == "pixel" && icon == "phone")
        {
            found_path = Some(path.as_str().to_string());
            found_label = format!("{} ({})", if name.is_empty() { "Phone" } else { &name }, mac);
            break;
        }
    }

    let _ = adapter.call::<_, _, ()>("StopDiscovery", &()).await;
    let Some(path) = found_path else {
        return Err(anyhow!(
            "Pixel 10 not found in Bluetooth scan. Open Bluetooth settings on your phone so it is discoverable."
        ));
    };

    let dev = Proxy::new(&conn, "org.bluez", path.as_str(), "org.bluez.Device1").await?;
    let props = Proxy::new(
        &conn,
        "org.bluez",
        path.as_str(),
        "org.freedesktop.DBus.Properties",
    )
    .await?;
    let paired: bool = props
        .call::<_, _, OwnedValue>("Get", &("org.bluez.Device1", "Paired"))
        .await
        .ok()
        .and_then(|v| bool::try_from(v).ok())
        .unwrap_or(false);
    if !paired {
        dev.call::<_, _, ()>("Pair", &())
            .await
            .context("Bluetooth Pair failed")?;
    }
    let _ = props
        .call::<_, _, ()>("Set", &("org.bluez.Device1", "Trusted", Value::Bool(true)))
        .await;
    let _ = dev.call::<_, _, ()>("Connect", &()).await;
    Ok(format!("Paired & connected {found_label}"))
}

pub async fn avrcp_control(player_path: &str, action: &str) -> Result<()> {
    let conn = Connection::system().await?;
    let mp = Proxy::new(
        &conn,
        "org.bluez",
        player_path,
        "org.bluez.MediaPlayer1",
    )
    .await?;
    let method = match action {
        "play" => "Play",
        "pause" => "Pause",
        "next" => "Next",
        "prev" | "previous" => "Previous",
        "play-pause" | "toggle" => {
            let status: String = mp
                .get_property("Status")
                .await
                .unwrap_or_else(|_| "paused".into());
            if status == "playing" {
                "Pause"
            } else {
                "Play"
            }
        }
        other => return Err(anyhow!("Unsupported AVRCP action: {other}")),
    };
    mp.call::<_, _, ()>(method, &()).await?;
    Ok(())
}

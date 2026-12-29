use std::collections::HashMap;

use anyhow::{anyhow, Context, Result};
use phonelink_core::MediaInfo;
use zbus::zvariant::{OwnedValue, Value};
use zbus::{Connection, Proxy};

fn prop_str(map: &HashMap<String, OwnedValue>, key: &str) -> Option<String> {
    map.get(key)
        .and_then(|v| String::try_from(v.clone()).ok())
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty())
}

fn prop_artist(map: &HashMap<String, OwnedValue>) -> String {
    if let Some(val) = map.get("xesam:artist") {
        if let Ok(list) = Vec::<String>::try_from(val.clone()) {
            let joined = list
                .into_iter()
                .map(|s| s.trim().to_string())
                .filter(|s| !s.is_empty())
                .collect::<Vec<_>>()
                .join(", ");
            if !joined.is_empty() {
                return joined;
            }
        }
        if let Ok(single) = String::try_from(val.clone()) {
            if !single.trim().is_empty() {
                return single.trim().to_string();
            }
        }
    }
    prop_str(map, "xesam:album").unwrap_or_default()
}

pub async fn query_mpris() -> Option<(String, MediaInfo)> {
    let conn = Connection::session().await.ok()?;
    let dbus = Proxy::new(
        &conn,
        "org.freedesktop.DBus",
        "/org/freedesktop/DBus",
        "org.freedesktop.DBus",
    )
    .await
    .ok()?;
    let names: Vec<String> = dbus.call("ListNames", &()).await.ok()?;

    let mut best: Option<(i32, String, MediaInfo)> = None;
    for name in names {
        if !name.starts_with("org.mpris.MediaPlayer2.")
            || name == "org.mpris.MediaPlayer2.playerctld"
        {
            continue;
        }
        let props = match Proxy::new(
            &conn,
            name.as_str(),
            "/org/mpris/MediaPlayer2",
            "org.freedesktop.DBus.Properties",
        )
        .await
        {
            Ok(p) => p,
            Err(_) => continue,
        };

        let status: String = props
            .call::<_, _, OwnedValue>("Get", &("org.mpris.MediaPlayer2.Player", "PlaybackStatus"))
            .await
            .ok()
            .and_then(|v| String::try_from(v).ok())
            .unwrap_or_default();
        let playing = status.eq_ignore_ascii_case("playing");

        let meta_map: HashMap<String, OwnedValue> = props
            .call::<_, _, OwnedValue>("Get", &("org.mpris.MediaPlayer2.Player", "Metadata"))
            .await
            .ok()
            .and_then(|v| HashMap::<String, OwnedValue>::try_from(v).ok())
            .unwrap_or_default();

        let title = prop_str(&meta_map, "xesam:title").unwrap_or_default();
        let artist = prop_artist(&meta_map);

        let vol_pct: i32 = props
            .call::<_, _, OwnedValue>("Get", &("org.mpris.MediaPlayer2.Player", "Volume"))
            .await
            .ok()
            .and_then(|v| f64::try_from(v).ok())
            .map(|v| (v.clamp(0.0, 1.0) * 100.0).round() as i32)
            .unwrap_or(-1);

        let identity = props
            .call::<_, _, OwnedValue>("Get", &("org.mpris.MediaPlayer2", "Identity"))
            .await
            .ok()
            .and_then(|v| String::try_from(v).ok())
            .map(|s| s.trim().to_string())
            .filter(|s| !s.is_empty())
            .unwrap_or_else(|| {
                name.trim_start_matches("org.mpris.MediaPlayer2.")
                    .split('.')
                    .next()
                    .unwrap_or("Media")
                    .to_string()
            });

        let mut score = 0;
        if playing {
            score += 8;
        }
        if !title.is_empty() {
            score += 4;
        }
        if !artist.is_empty() {
            score += 3;
        }
        if status.eq_ignore_ascii_case("paused") {
            score += 2;
        }
        if score == 0 {
            continue;
        }

        let info = MediaInfo {
            app: identity,
            title,
            artist,
            playing,
            volume_pct: vol_pct,
        };
        if best.as_ref().is_none_or(|(bs, _, _)| score > *bs) {
            best = Some((score, name, info));
        }
    }

    best.map(|(_, bus, info)| (bus, info))
}

pub async fn mpris_control(bus_name: &str, action: &str, volume: Option<i32>) -> Result<()> {
    let conn = Connection::session()
        .await
        .context("connect to session D-Bus")?;
    if action == "volume" {
        let vol = volume.ok_or_else(|| anyhow!("missing volume value"))?;
        let props = Proxy::new(
            &conn,
            bus_name,
            "/org/mpris/MediaPlayer2",
            "org.freedesktop.DBus.Properties",
        )
        .await?;
        let v = (vol.clamp(0, 100) as f64) / 100.0;
        props
            .call::<_, _, ()>(
                "Set",
                &("org.mpris.MediaPlayer2.Player", "Volume", Value::F64(v)),
            )
            .await
            .context("set MPRIS volume")?;
        return Ok(());
    }

    let player = Proxy::new(
        &conn,
        bus_name,
        "/org/mpris/MediaPlayer2",
        "org.mpris.MediaPlayer2.Player",
    )
    .await?;
    let method = match action {
        "play" => "Play",
        "pause" => "Pause",
        "play-pause" | "toggle" => "PlayPause",
        "next" => "Next",
        "prev" | "previous" => "Previous",
        other => return Err(anyhow!("Unsupported media action: {other}")),
    };
    player.call::<_, _, ()>(method, &()).await?;
    Ok(())
}

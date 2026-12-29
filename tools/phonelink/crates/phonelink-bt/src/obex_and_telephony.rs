use std::collections::HashMap;
use std::process::Stdio;
use std::time::Duration;

use anyhow::{anyhow, Context, Result};
use phonelink_core::{SmsConversationItem, SmsMessageItem};
use tokio::process::Command;
use tokio::time::timeout;
use zbus::zvariant::{OwnedObjectPath, Value};
use zbus::{Connection, Proxy};

pub async fn ensure_obex_service() -> bool {
    let status = timeout(
        Duration::from_secs(3),
        Command::new("systemctl")
            .args(["--user", "start", "obex.service"])
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .status(),
    )
    .await;
    matches!(status, Ok(Ok(s)) if s.success())
}

pub async fn check_obex_map_ready(bt_mac: &str) -> bool {
    if !ensure_obex_service().await {
        return false;
    }
    let Ok(conn) = Connection::session().await else {
        return false;
    };
    let Ok(client) = Proxy::new(
        &conn,
        "org.bluez.obex",
        "/org/bluez/obex",
        "org.bluez.obex.Client1",
    )
    .await
    else {
        return false;
    };
    let mut args: HashMap<&str, Value<'_>> = HashMap::new();
    args.insert("Target", Value::from("map"));
    let res: Result<OwnedObjectPath, _> = client.call("CreateSession", &(bt_mac, args)).await;
    if let Ok(session_path) = res {
        let _ = client
            .call::<_, _, ()>("RemoveSession", &(session_path,))
            .await;
        true
    } else {
        false
    }
}

pub fn parse_adb_sms_rows(output: &str) -> Vec<SmsConversationItem> {
    let mut seen_threads = HashMap::<i64, SmsConversationItem>::new();
    for line in output.lines() {
        let trimmed = line.trim();
        if !trimmed.starts_with("Row:") {
            continue;
        }
        let thread_id = field_val(trimmed, "thread_id=")
            .and_then(|s| s.parse::<i64>().ok())
            .unwrap_or(0);
        let address = field_val(trimmed, "address=").unwrap_or_default();
        let body = field_val(trimmed, "body=").unwrap_or_default();
        let timestamp = field_val(trimmed, "date=")
            .and_then(|s| s.parse::<i64>().ok())
            .unwrap_or(0);
        let read = field_val(trimmed, "read=")
            .and_then(|s| s.parse::<i32>().ok())
            .unwrap_or(1)
            != 0;
        let msg_type = field_val(trimmed, "type=")
            .and_then(|s| s.parse::<i32>().ok())
            .unwrap_or(1);
        if address.is_empty() && body.is_empty() {
            continue;
        }
        let item = SmsConversationItem {
            contact: address.clone(),
            address,
            body,
            timestamp,
            thread_id,
            read,
            sent: msg_type == 2,
        };
        seen_threads
            .entry(thread_id)
            .and_modify(|existing| {
                if item.timestamp > existing.timestamp {
                    *existing = item.clone();
                }
            })
            .or_insert(item);
    }
    let mut out: Vec<SmsConversationItem> = seen_threads.into_values().collect();
    out.sort_by_key(|c| std::cmp::Reverse(c.timestamp));
    out.truncate(25);
    out
}

pub fn parse_adb_sms_messages(output: &str, filter: &str) -> Vec<SmsMessageItem> {
    let mut out = Vec::new();
    let needle = filter.trim();
    for line in output.lines() {
        let trimmed = line.trim();
        if !trimmed.starts_with("Row:") {
            continue;
        }
        let id = field_val(trimmed, "_id=").unwrap_or_default();
        let thread_id = field_val(trimmed, "thread_id=").unwrap_or_default();
        let address = field_val(trimmed, "address=").unwrap_or_default();
        let body = field_val(trimmed, "body=").unwrap_or_default();
        let timestamp = field_val(trimmed, "date=")
            .and_then(|s| s.parse::<i64>().ok())
            .unwrap_or(0);
        let msg_type = field_val(trimmed, "type=")
            .and_then(|s| s.parse::<i32>().ok())
            .unwrap_or(1);
        if !needle.is_empty() && thread_id != needle && address != needle {
            continue;
        }
        out.push(SmsMessageItem {
            id,
            contact: address.clone(),
            address,
            body,
            timestamp,
            sent: msg_type == 2,
        });
    }
    out.sort_by_key(|m| m.timestamp);
    out
}

fn field_val(line: &str, key: &str) -> Option<String> {
    let idx = line.find(key)?;
    let after = &line[idx + key.len()..];
    let known_keys = [", thread_id=", ", address=", ", body=", ", date=", ", read=", ", type=", ", _id="];
    let mut end = after.len();
    for k in known_keys {
        if let Some(pos) = after.find(k) {
            if pos < end {
                end = pos;
            }
        }
    }
    Some(after[..end].trim().to_string())
}

pub async fn fetch_sms_via_adb(serial: &str) -> Result<Vec<SmsConversationItem>, String> {
    let mut cmd = Command::new("adb");
    cmd.args([
        "-s",
        serial,
        "shell",
        "content query --uri content://sms --projection _id:thread_id:address:body:date:read:type --sort \"date DESC\"",
    ])
    .stdin(Stdio::null())
    .stdout(Stdio::piped())
    .stderr(Stdio::piped())
    .kill_on_drop(true);
    let out = timeout(Duration::from_secs(4), cmd.output())
        .await
        .map_err(|_| "SMS query timed out".to_string())?
        .map_err(|e| format!("SMS query failed: {e}"))?;
    let stdout = String::from_utf8_lossy(&out.stdout);
    let stderr = String::from_utf8_lossy(&out.stderr);
    if !out.status.success()
        || stdout.contains("Permission Denial")
        || stderr.contains("Permission Denial")
        || stdout.contains("SecurityException")
        || stderr.contains("SecurityException")
    {
        return Err(
            "Pair Bluetooth (MAP) for background SMS sync, or stream Google Messages in 1 click"
                .to_string(),
        );
    }
    Ok(parse_adb_sms_rows(&stdout))
}

pub async fn fetch_sms_thread_via_adb(
    serial: &str,
    address_or_thread: &str,
) -> Result<Vec<SmsMessageItem>> {
    let mut cmd = Command::new("adb");
    cmd.args([
        "-s",
        serial,
        "shell",
        "content query --uri content://sms --projection _id:thread_id:address:body:date:read:type --sort \"date DESC\"",
    ])
    .stdin(Stdio::null())
    .stdout(Stdio::piped())
    .stderr(Stdio::piped())
    .kill_on_drop(true);
    let out = timeout(Duration::from_secs(4), cmd.output())
        .await
        .map_err(|_| anyhow!("SMS thread query timed out"))?
        .context("spawn adb sms thread query")?;
    let stdout = String::from_utf8_lossy(&out.stdout);
    Ok(parse_adb_sms_messages(&stdout, address_or_thread))
}

pub async fn send_sms_via_adb_intent(serial: &str, destination: &str, body: &str) -> Result<String> {
    let dest = destination.trim().replace('\'', "");
    let escaped_body = body.replace('\'', "'\\''");
    let script = format!(
        "am start -a android.intent.action.SENDTO -d 'smsto:{dest}' --es sms_body '{escaped_body}' >/dev/null 2>&1"
    );
    let mut cmd = Command::new("adb");
    cmd.args(["-s", serial, "shell", &script])
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::piped())
        .kill_on_drop(true);
    let out = timeout(Duration::from_secs(4), cmd.output())
        .await
        .map_err(|_| anyhow!("send SMS intent timed out"))?
        .context("spawn adb send SMS")?;
    if !out.status.success() {
        return Err(anyhow!("{}", String::from_utf8_lossy(&out.stderr).trim()));
    }
    Ok(format!("Opened SMS draft to {dest} on Pixel 10"))
}

pub async fn dial_call_via_adb(serial: &str, number: &str) -> Result<String> {
    let num = number.trim().replace(' ', "");
    if num.is_empty() {
        return Err(anyhow!("Enter a phone number"));
    }
    let script = format!(
        "am start -a android.intent.action.CALL -d 'tel:{num}' >/dev/null 2>&1 || am start -a android.intent.action.DIAL -d 'tel:{num}' >/dev/null 2>&1"
    );
    let mut cmd = Command::new("adb");
    cmd.args(["-s", serial, "shell", &script])
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::piped())
        .kill_on_drop(true);
    let out = timeout(Duration::from_secs(4), cmd.output())
        .await
        .map_err(|_| anyhow!("dial timed out"))?
        .context("spawn adb dial")?;
    if !out.status.success() {
        return Err(anyhow!("{}", String::from_utf8_lossy(&out.stderr).trim()));
    }
    Ok(format!("Dialing {num} on Pixel 10"))
}

pub async fn call_action_via_adb(serial: &str, action: &str) -> Result<()> {
    let keycode = match action {
        "answer" => 5,
        "hangup" | "reject" | "end" => 6,
        other => return Err(anyhow!("Unknown call action: {other}")),
    };
    let mut cmd = Command::new("adb");
    cmd.args(["-s", serial, "shell", "input", "keyevent", &keycode.to_string()])
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null());
    let _ = timeout(Duration::from_secs(3), cmd.output()).await;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_adb_sms_rows() {
        let sample = "\
Row: 0 _id=10, thread_id=4, address=+44123456, body=See you soon, date=1700000002000, read=0, type=1
Row: 1 _id=9, thread_id=4, address=+44123456, body=On my way, date=1700000001000, read=1, type=2
";
        let convs = parse_adb_sms_rows(sample);
        assert_eq!(convs.len(), 1);
        assert_eq!(convs[0].body, "See you soon");
        assert!(!convs[0].read);
        let msgs = parse_adb_sms_messages(sample, "4");
        assert_eq!(msgs.len(), 2);
        assert!(msgs[0].sent);
        assert!(!msgs[1].sent);
    }
}

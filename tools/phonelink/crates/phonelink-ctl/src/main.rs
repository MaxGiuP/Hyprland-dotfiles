use std::process::{Command, Stdio};

use anyhow::{anyhow, Context, Result};
use clap::{Parser, Subcommand};
use phonelink_core::paths::{default_download_dir, socket_path};
use phonelink_core::{Request, Response};
use tokio::io::{AsyncBufReadExt, AsyncWriteExt, BufReader};
use tokio::net::UnixStream;

#[derive(Parser)]
#[command(name = "phonelinkctl", about = "Control the native Rust Phone Link daemon")]
struct Cli {
    #[command(subcommand)]
    cmd: Cmd,
}

#[derive(Subcommand)]
enum Cmd {
    Status {
        #[arg(long)]
        json: bool,
    },
    Open {
        #[arg(long)]
        tab: Option<String>,
    },
    Mirror {
        #[arg(long)]
        screen_off: bool,
        #[arg(long, default_value_t = 120)]
        fps: u16,
    },
    App {
        package: String,
        #[arg(long, default_value = "")]
        name: String,
        #[arg(long)]
        mirror_main: bool,
    },
    Camera {
        #[arg(long, default_value = "back")]
        facing: String,
    },
    Ring,
    Ping {
        #[arg(default_value = "Ping from Phone Link")]
        message: String,
    },
    Lock,
    Unlock,
    Screenshot {
        #[arg(long)]
        clipboard: bool,
    },
    ClipboardPush {
        text: Option<String>,
    },
    Media {
        action: String,
        value: Option<i32>,
    },
    Push {
        files: Vec<String>,
        #[arg(long, default_value = "/sdcard/Download")]
        dir: String,
    },
    Pull {
        remote: String,
        #[arg(long)]
        dir: Option<String>,
        #[arg(long)]
        clipboard: bool,
    },
    Sms {
        destination: String,
        body: String,
    },
    Call {
        number: String,
    },
    Answer,
    Hangup,
    PairCode {
        endpoint: String,
        code: String,
    },
    Connect {
        endpoint: String,
    },
    UsbWireless,
    PairBluetooth {
        mac: Option<String>,
    },
    QsStatus,
    QsScan,
    QsAutoAccept {
        enabled: String,
    },
    QsCancel {
        #[arg(default_value = "")]
        transfer_id: String,
    },
    QsAccept {
        #[arg(default_value = "")]
        transfer_id: String,
    },
    QsReject {
        #[arg(default_value = "")]
        transfer_id: String,
    },
    QsVisibility {
        visibility: String,
    },
    QsSend {
        peer: String,
        files: Vec<String>,
    },
    /// Drop-in compatibility handler for Quickshell KdeConnectService.qml calls
    Compat {
        #[arg(trailing_var_arg = true, allow_hyphen_values = true)]
        args: Vec<String>,
    },
}

async fn send_request(req: &Request) -> Result<Response> {
    let sock = socket_path();
    let stream = UnixStream::connect(&sock)
        .await
        .with_context(|| format!("connect to phonelinkd at {}", sock.display()))?;
    let (read_half, mut write_half) = stream.into_split();
    let mut line = serde_json::to_string(req)?;
    line.push('\n');
    write_half.write_all(line.as_bytes()).await?;

    let mut reader = BufReader::new(read_half);
    let mut resp_line = String::new();
    reader.read_line(&mut resp_line).await?;
    let resp: Response = serde_json::from_str(resp_line.trim())
        .with_context(|| format!("parse daemon response: {}", resp_line.trim()))?;
    Ok(resp)
}

fn spawn_ui(tab: Option<&str>) -> Result<()> {
    let bin = std::env::var_os("HOME")
        .map(|h| std::path::PathBuf::from(h).join(".local/bin/phonelink"))
        .unwrap_or_else(|| std::path::PathBuf::from("phonelink"));
    let mut cmd = Command::new(bin);
    if let Some(t) = tab {
        cmd.args(["--tab", t]);
    }
    cmd.stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn()
        .context("launch phonelink UI")?;
    Ok(())
}

async fn handle_compat(args: &[String]) -> Result<()> {
    let mut i = 0usize;
    let mut ping = false;
    let mut ping_msg = String::new();
    let mut ring = false;
    let mut send_clipboard = false;
    let mut lock = false;
    let mut unlock = false;
    let mut mount = false;
    let mut share_file: Option<String> = None;
    let mut share_text: Option<String> = None;
    let mut exec_cmd: Option<String> = None;
    let mut send_sms: Option<String> = None;
    let mut destination: Option<String> = None;
    let mut list_devices = false;
    let mut id_only = false;

    while i < args.len() {
        match args[i].as_str() {
            "--device" | "-d" => i += 1,
            "--ping" => ping = true,
            "--ping-msg" => {
                i += 1;
                if let Some(v) = args.get(i) {
                    ping_msg = v.clone();
                }
            }
            "--ring" => ring = true,
            "--send-clipboard" => send_clipboard = true,
            "--lock" => lock = true,
            "--unlock" => unlock = true,
            "--mount" => mount = true,
            "--share" => {
                i += 1;
                share_file = args.get(i).cloned();
            }
            "--share-text" => {
                i += 1;
                share_text = args.get(i).cloned();
            }
            "--execute-command" => {
                i += 1;
                exec_cmd = args.get(i).cloned();
            }
            "--send-sms" => {
                i += 1;
                send_sms = args.get(i).cloned();
            }
            "--destination" => {
                i += 1;
                destination = args.get(i).cloned();
            }
            "--list-devices" | "--list-available" => list_devices = true,
            "--id-only" => id_only = true,
            _ => {}
        }
        i += 1;
    }

    if list_devices {
        let resp = send_request(&Request::GetSnapshot).await?;
        if let Some(snap) = resp.snapshot {
            if snap.is_available() || !snap.device_id.is_empty() {
                if id_only {
                    println!("{}", snap.device_id);
                } else {
                    println!("- {}: {}", snap.device_name, snap.device_id);
                }
            }
        }
        return Ok(());
    }

    if mount {
        let dir = default_download_dir();
        let _ = std::fs::create_dir_all(&dir);
        let _ = Command::new("xdg-open").arg(dir).spawn();
        return Ok(());
    }

    if let Some(cmd_id) = exec_cmd {
        match cmd_id.as_str() {
            "open-ui" | "quickshare" => return spawn_ui(Some("quickshare")),
            "messages" => return spawn_ui(Some("messages")),
            "photos" => return spawn_ui(Some("photos")),
            "find" => return spawn_ui(Some("find")),
            "contacts" => return spawn_ui(Some("contacts")),
            "mirror" => {
                let resp = send_request(&Request::LaunchMirror {
                    turn_screen_off: false,
                    max_fps: 120,
                })
                .await?;
                if resp.ok {
                    return print_or_err(resp);
                }
                return spawn_ui(Some("pro"));
            }
            "mirror-dark" => {
                let resp = send_request(&Request::LaunchMirror {
                    turn_screen_off: true,
                    max_fps: 120,
                })
                .await?;
                if resp.ok {
                    return print_or_err(resp);
                }
                return spawn_ui(Some("pro"));
            }
            "webcam" => {
                let resp = send_request(&Request::LaunchCamera {
                    facing: "back".into(),
                })
                .await?;
                if resp.ok {
                    return print_or_err(resp);
                }
                return spawn_ui(Some("pro"));
            }
            "screenshot" => {
                let resp =
                    send_request(&Request::CaptureScreenshot { to_clipboard: true }).await?;
                if resp.ok {
                    return print_or_err(resp);
                }
                return spawn_ui(Some("pro"));
            }
            other => return Err(anyhow!("Unknown remote command: {other}")),
        }
    }

    if ring {
        let resp = send_request(&Request::RingPhone).await?;
        if resp.ok {
            return print_or_err(resp);
        }
        return spawn_ui(Some("find"));
    }
    if ping {
        return print_or_err(send_request(&Request::PingPhone { message: ping_msg }).await?);
    }
    if send_clipboard {
        return print_or_err(send_request(&Request::PushClipboard { text: None }).await?);
    }
    if lock {
        return print_or_err(send_request(&Request::LockPhone { lock: true }).await?);
    }
    if unlock {
        return print_or_err(send_request(&Request::LockPhone { lock: false }).await?);
    }
    if let Some(path) = share_file {
        let snap_resp = send_request(&Request::GetSnapshot).await?;
        if let Some(snap) = snap_resp.snapshot {
            if snap.transport.adb_connected {
                return print_or_err(
                    send_request(&Request::PushFiles {
                        local_paths: vec![path],
                        remote_dir: "/sdcard/Download".into(),
                    })
                    .await?,
                );
            }
            let target_peer = snap
                .quick_share
                .peers
                .iter()
                .find(|p| p.name.to_lowercase().contains("pixel"))
                .or_else(|| snap.quick_share.peers.first())
                .cloned();
            if let Some(peer) = target_peer {
                return print_or_err(
                    send_request(&Request::QuickShareSendFiles {
                        peer_id: peer.id,
                        local_paths: vec![path],
                    })
                    .await?,
                );
            }
        }
        let _ = send_request(&Request::QuickShareScan).await;
        return spawn_ui(Some("quickshare"));
    }
    if let Some(text) = share_text {
        let snap_resp = send_request(&Request::GetSnapshot).await?;
        let adb_connected = snap_resp
            .snapshot
            .as_ref()
            .is_some_and(|s| s.transport.adb_connected);
        if adb_connected {
            return print_or_err(
                send_request(&Request::PushClipboard { text: Some(text) }).await?,
            );
        }
        if let Ok(mut child) = Command::new("wl-copy")
            .stdin(Stdio::piped())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .spawn()
        {
            if let Some(mut stdin) = child.stdin.take() {
                use std::io::Write;
                let _ = stdin.write_all(text.as_bytes());
            }
            let _ = child.wait();
        }
        return spawn_ui(Some("messages"));
    }
    if let (Some(body), Some(dest)) = (send_sms, destination) {
        return print_or_err(
            send_request(&Request::SendSms {
                destination: dest,
                body,
            })
            .await?,
        );
    }

    Ok(())
}

fn print_or_err(resp: Response) -> Result<()> {
    if resp.ok {
        if let Some(m) = resp.message {
            println!("{m}");
        } else if let Some(p) = resp.local_path {
            println!("{p}");
        }
        Ok(())
    } else {
        Err(anyhow!(
            "{}",
            resp.error.unwrap_or_else(|| "Request failed".into())
        ))
    }
}

#[tokio::main]
async fn main() -> Result<()> {
    let cli = Cli::parse();
    match cli.cmd {
        Cmd::Status { json } => {
            let resp = send_request(&Request::GetSnapshot).await?;
            let snap = resp.snapshot.ok_or_else(|| anyhow!("Missing snapshot"))?;
            if json {
                println!("{}", serde_json::to_string_pretty(&snap)?);
            } else {
                let status = if snap.transport.adb_connected {
                    format!(
                        "connected ({}, {})",
                        snap.transport.adb_transport.as_deref().unwrap_or("adb"),
                        snap.transport.adb_serial
                    )
                } else if snap.transport.bt_connected {
                    "bluetooth-only".to_string()
                } else {
                    "offline (ready to pair)".to_string()
                };
                println!(
                    "{} — {} | battery: {}%{} | apps: {} | photos: {}",
                    snap.device_name,
                    status,
                    snap.battery,
                    if snap.charging { " (charging)" } else { "" },
                    snap.apps.len(),
                    snap.photos.len()
                );
            }
            Ok(())
        }
        Cmd::Open { tab } => spawn_ui(tab.as_deref()),
        Cmd::Mirror { screen_off, fps } => {
            let resp = send_request(&Request::LaunchMirror {
                turn_screen_off: screen_off,
                max_fps: fps,
            })
            .await?;
            if resp.ok {
                print_or_err(resp)
            } else {
                spawn_ui(Some("pro"))
            }
        }
        Cmd::App {
            package,
            name,
            mirror_main,
        } => print_or_err(
            send_request(&Request::LaunchApp {
                package,
                app_name: name,
                virtual_display: !mirror_main,
            })
            .await?,
        ),
        Cmd::Camera { facing } => {
            print_or_err(send_request(&Request::LaunchCamera { facing }).await?)
        }
        Cmd::Ring => {
            let resp = send_request(&Request::RingPhone).await?;
            if resp.ok {
                print_or_err(resp)
            } else {
                spawn_ui(Some("find"))
            }
        }
        Cmd::Ping { message } => {
            print_or_err(send_request(&Request::PingPhone { message }).await?)
        }
        Cmd::Lock => print_or_err(send_request(&Request::LockPhone { lock: true }).await?),
        Cmd::Unlock => print_or_err(send_request(&Request::LockPhone { lock: false }).await?),
        Cmd::Screenshot { clipboard } => print_or_err(
            send_request(&Request::CaptureScreenshot {
                to_clipboard: clipboard,
            })
            .await?,
        ),
        Cmd::ClipboardPush { text } => {
            print_or_err(send_request(&Request::PushClipboard { text }).await?)
        }
        Cmd::Media { action, value } => {
            print_or_err(send_request(&Request::MediaControl { action, volume: value }).await?)
        }
        Cmd::Push { files, dir } => print_or_err(
            send_request(&Request::PushFiles {
                local_paths: files,
                remote_dir: dir,
            })
            .await?,
        ),
        Cmd::Pull {
            remote,
            dir,
            clipboard,
        } => print_or_err(
            send_request(&Request::PullFile {
                remote_path: remote,
                local_dir: dir,
                to_clipboard: clipboard,
            })
            .await?,
        ),
        Cmd::Sms { destination, body } => {
            print_or_err(send_request(&Request::SendSms { destination, body }).await?)
        }
        Cmd::Call { number } => print_or_err(send_request(&Request::DialCall { number }).await?),
        Cmd::Answer => print_or_err(
            send_request(&Request::CallAction {
                action: "answer".into(),
            })
            .await?,
        ),
        Cmd::Hangup => print_or_err(
            send_request(&Request::CallAction {
                action: "hangup".into(),
            })
            .await?,
        ),
        Cmd::PairCode { endpoint, code } => {
            print_or_err(send_request(&Request::PairWithCode { endpoint, code }).await?)
        }
        Cmd::Connect { endpoint } => {
            print_or_err(send_request(&Request::ConnectTcp { endpoint }).await?)
        }
        Cmd::UsbWireless => print_or_err(send_request(&Request::EnableUsbWireless).await?),
        Cmd::PairBluetooth { mac } => {
            print_or_err(send_request(&Request::PairBluetooth { mac }).await?)
        }
        Cmd::QsStatus => {
            let resp = send_request(&Request::GetSnapshot).await?;
            let snap = resp.snapshot.ok_or_else(|| anyhow!("Missing snapshot"))?;
            println!("{}", serde_json::to_string_pretty(&snap.quick_share)?);
            Ok(())
        }
        Cmd::QsScan => print_or_err(send_request(&Request::QuickShareScan).await?),
        Cmd::QsAutoAccept { enabled } => {
            let on = matches!(
                enabled.trim().to_ascii_lowercase().as_str(),
                "true" | "1" | "on" | "yes"
            );
            print_or_err(
                send_request(&Request::QuickShareSetAutoAccept { enabled: on }).await?,
            )
        }
        Cmd::QsCancel { transfer_id } => print_or_err(
            send_request(&Request::QuickShareCancel { transfer_id }).await?,
        ),
        Cmd::QsAccept { transfer_id } => print_or_err(
            send_request(&Request::QuickShareRespond {
                transfer_id,
                accept: true,
            })
            .await?,
        ),
        Cmd::QsReject { transfer_id } => print_or_err(
            send_request(&Request::QuickShareRespond {
                transfer_id,
                accept: false,
            })
            .await?,
        ),
        Cmd::QsVisibility { visibility } => print_or_err(
            send_request(&Request::QuickShareSetVisibility { visibility }).await?,
        ),
        Cmd::QsSend { peer, files } => print_or_err(
            send_request(&Request::QuickShareSendFiles {
                peer_id: peer,
                local_paths: files,
            })
            .await?,
        ),
        Cmd::Compat { args } => handle_compat(&args).await,
    }
}

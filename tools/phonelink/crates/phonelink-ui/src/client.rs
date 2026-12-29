use std::process::{Command, Stdio};
use std::time::Duration;

use phonelink_core::paths::socket_path;
use phonelink_core::{Request, Response, StreamEvent};
use tokio::io::{AsyncBufReadExt, AsyncWriteExt, BufReader};
use tokio::net::UnixStream;

pub fn ensure_daemon_running() {
    if socket_path().exists() {
        return;
    }
    let _ = Command::new("systemctl")
        .args(["--user", "start", "phonelinkd.service"])
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status();
}

pub fn spawn_event_subscriber(tx: async_channel::Sender<StreamEvent>) {
    std::thread::spawn(move || {
        let rt = tokio::runtime::Builder::new_current_thread()
            .enable_all()
            .build()
            .expect("create subscriber tokio runtime");
        rt.block_on(async move {
            loop {
                let sock = socket_path();
                if let Ok(stream) = UnixStream::connect(&sock).await {
                    let (read_half, mut write_half) = stream.into_split();
                    if let Ok(mut line) = serde_json::to_string(&Request::Subscribe) {
                        line.push('\n');
                        if write_half.write_all(line.as_bytes()).await.is_ok() {
                            let mut reader = BufReader::new(read_half);
                            let mut buf = String::new();
                            while let Ok(n) = reader.read_line(&mut buf).await {
                                if n == 0 {
                                    break;
                                }
                                if let Ok(ev) = serde_json::from_str::<StreamEvent>(buf.trim()) {
                                    if tx.send(ev).await.is_err() {
                                        return;
                                    }
                                }
                                buf.clear();
                            }
                        }
                    }
                }
                tokio::time::sleep(Duration::from_secs(2)).await;
            }
        });
    });
}

pub fn rpc_async(req: Request, on_done: impl FnOnce(Response) + 'static) {
    let (tx, rx) = async_channel::bounded::<Response>(1);
    std::thread::spawn(move || {
        let rt = tokio::runtime::Builder::new_current_thread()
            .enable_all()
            .build();
        let resp = match rt {
            Ok(rt) => rt.block_on(send_rpc_once(&req)),
            Err(e) => Response::err(format!("Runtime error: {e}")),
        };
        let _ = tx.send_blocking(resp);
    });
    gtk4::glib::MainContext::default().spawn_local(async move {
        if let Ok(resp) = rx.recv().await {
            on_done(resp);
        }
    });
}

async fn send_rpc_once(req: &Request) -> Response {
    let sock = socket_path();
    let stream = match UnixStream::connect(&sock).await {
        Ok(s) => s,
        Err(e) => {
            return Response::err(format!(
                "phonelinkd is not running ({}): {e}",
                sock.display()
            ))
        }
    };
    let (read_half, mut write_half) = stream.into_split();
    let mut line = match serde_json::to_string(req) {
        Ok(s) => s,
        Err(e) => return Response::err(format!("Serialize error: {e}")),
    };
    line.push('\n');
    if let Err(e) = write_half.write_all(line.as_bytes()).await {
        return Response::err(format!("Socket write error: {e}"));
    }
    let mut reader = BufReader::new(read_half);
    let mut resp_line = String::new();
    if let Err(e) = reader.read_line(&mut resp_line).await {
        return Response::err(format!("Socket read error: {e}"));
    }
    serde_json::from_str(resp_line.trim())
        .unwrap_or_else(|e| Response::err(format!("Invalid daemon response: {e}")))
}

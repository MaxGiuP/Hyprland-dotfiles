//! Native Rust replacement for `~/.local/share/ii-brave-bridge/bridge.py`.

use std::collections::{HashMap, HashSet};
use std::fs;
use std::io::{BufRead, BufReader, Read, Write};
use std::net::{TcpListener, TcpStream};
use std::os::unix::fs::PermissionsExt;
use std::os::unix::net::{UnixListener, UnixStream};
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{mpsc, Arc, Mutex};
use std::thread;
use std::time::Duration;

use base64::engine::general_purpose::STANDARD as BASE64;
use base64::Engine;
use serde_json::{json, Value};

const WS_GUID: &str = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11";

fn sha1(data: &[u8]) -> [u8; 20] {
    let mut h0: u32 = 0x67452301;
    let mut h1: u32 = 0xEFCDAB89;
    let mut h2: u32 = 0x98BADCFE;
    let mut h3: u32 = 0x10325476;
    let mut h4: u32 = 0xC3D2E1F0;

    let bit_len = (data.len() as u64) * 8;
    let mut msg = Vec::with_capacity(data.len() + 72);
    msg.extend_from_slice(data);
    msg.push(0x80);
    while (msg.len() % 64) != 56 {
        msg.push(0);
    }
    msg.extend_from_slice(&bit_len.to_be_bytes());

    let mut w = [0u32; 80];
    for chunk in msg.chunks_exact(64) {
        for i in 0..16 {
            w[i] = u32::from_be_bytes([
                chunk[i * 4],
                chunk[i * 4 + 1],
                chunk[i * 4 + 2],
                chunk[i * 4 + 3],
            ]);
        }
        for i in 16..80 {
            w[i] = (w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16]).rotate_left(1);
        }
        let (mut a, mut b, mut c, mut d, mut e) = (h0, h1, h2, h3, h4);
        for (i, &wi) in w.iter().enumerate() {
            let (f, k) = match i {
                0..=19 => ((b & c) | ((!b) & d), 0x5A827999u32),
                20..=39 => (b ^ c ^ d, 0x6ED9EBA1u32),
                40..=59 => ((b & c) | (b & d) | (c & d), 0x8F1BBCDCu32),
                _ => (b ^ c ^ d, 0xCA62C1D6u32),
            };
            let temp = a
                .rotate_left(5)
                .wrapping_add(f)
                .wrapping_add(e)
                .wrapping_add(k)
                .wrapping_add(wi);
            e = d;
            d = c;
            c = b.rotate_left(30);
            b = a;
            a = temp;
        }
        h0 = h0.wrapping_add(a);
        h1 = h1.wrapping_add(b);
        h2 = h2.wrapping_add(c);
        h3 = h3.wrapping_add(d);
        h4 = h4.wrapping_add(e);
    }

    let mut out = [0u8; 20];
    out[0..4].copy_from_slice(&h0.to_be_bytes());
    out[4..8].copy_from_slice(&h1.to_be_bytes());
    out[8..12].copy_from_slice(&h2.to_be_bytes());
    out[12..16].copy_from_slice(&h3.to_be_bytes());
    out[16..20].copy_from_slice(&h4.to_be_bytes());
    out
}

fn ws_encode_frame(payload: &[u8], opcode: u8) -> Vec<u8> {
    let n = payload.len();
    let mut out = Vec::with_capacity(n + 10);
    out.push(0x80 | (opcode & 0x0F));
    if n < 126 {
        out.push(n as u8);
    } else if n < 65536 {
        out.push(126);
        out.extend_from_slice(&(n as u16).to_be_bytes());
    } else {
        out.push(127);
        out.extend_from_slice(&(n as u64).to_be_bytes());
    }
    out.extend_from_slice(payload);
    out
}

fn ws_read_frame(stream: &mut TcpStream) -> Option<(u8, bool, Vec<u8>)> {
    let mut hdr = [0u8; 2];
    stream.read_exact(&mut hdr).ok()?;
    let fin = (hdr[0] & 0x80) != 0;
    let opcode = hdr[0] & 0x0F;
    let masked = (hdr[1] & 0x80) != 0;
    let mut len = (hdr[1] & 0x7F) as usize;
    if len == 126 {
        let mut ext = [0u8; 2];
        stream.read_exact(&mut ext).ok()?;
        len = u16::from_be_bytes(ext) as usize;
    } else if len == 127 {
        let mut ext = [0u8; 8];
        stream.read_exact(&mut ext).ok()?;
        let l64 = u64::from_be_bytes(ext);
        if l64 > 16 * 1024 * 1024 {
            return None;
        }
        len = l64 as usize;
    }
    let mut mask = [0u8; 4];
    if masked {
        stream.read_exact(&mut mask).ok()?;
    }
    let mut data = vec![0u8; len];
    if len > 0 {
        stream.read_exact(&mut data).ok()?;
    }
    if masked {
        for (i, b) in data.iter_mut().enumerate() {
            *b ^= mask[i & 3];
        }
    }
    Some((opcode, fin, data))
}

fn strip_brave_suffix(title: &str) -> String {
    let s = title.trim();
    for suf in [" - Brave", " — Brave", " – Brave"] {
        if let Some(stripped) = s.strip_suffix(suf) {
            return stripped.trim().to_string();
        }
    }
    s.to_string()
}

fn hyprland_query_json(cmd: &str) -> Option<Value> {
    let runtime = std::env::var_os("XDG_RUNTIME_DIR")?;
    let sig = std::env::var_os("HYPRLAND_INSTANCE_SIGNATURE")?;
    let sock_path = PathBuf::from(runtime)
        .join("hypr")
        .join(sig)
        .join(".socket.sock");
    let mut stream = UnixStream::connect(sock_path).ok()?;
    let _ = stream.set_read_timeout(Some(Duration::from_millis(500)));
    let _ = stream.set_write_timeout(Some(Duration::from_millis(500)));
    stream.write_all(cmd.as_bytes()).ok()?;
    let mut buf = Vec::new();
    stream.read_to_end(&mut buf).ok()?;
    serde_json::from_slice(&buf).ok()
}

fn active_brave_title_from_hyprland() -> String {
    let (Some(monitors_val), Some(clients_val)) = (
        hyprland_query_json("j/monitors"),
        hyprland_query_json("j/clients"),
    ) else {
        return String::new();
    };
    let (Some(monitors), Some(clients)) = (monitors_val.as_array(), clients_val.as_array()) else {
        return String::new();
    };
    let mut focused_ws: Option<i64> = None;
    let mut visible_ws: HashSet<i64> = HashSet::new();
    for m in monitors {
        if let Some(id) = m.pointer("/activeWorkspace/id").and_then(Value::as_i64) {
            visible_ws.insert(id);
            if m.get("focused").and_then(Value::as_bool) == Some(true) {
                focused_ws = Some(id);
            }
        }
    }
    let mut best: Option<((i32, i32, i64), String)> = None;
    for c in clients {
        let cls = c
            .get("class")
            .or_else(|| c.get("initialClass"))
            .and_then(Value::as_str)
            .unwrap_or("")
            .to_ascii_lowercase();
        if cls != "brave-browser" && cls != "brave" {
            continue;
        }
        if c.get("mapped").and_then(Value::as_bool) == Some(false)
            || c.get("hidden").and_then(Value::as_bool) == Some(true)
        {
            continue;
        }
        let ws = c.pointer("/workspace/id").and_then(Value::as_i64);
        let k0 = if ws.is_some() && ws == focused_ws { 0 } else { 1 };
        let k1 = if ws.is_some_and(|w| visible_ws.contains(&w)) { 0 } else { 1 };
        let k2 = c.get("focusHistoryID").and_then(Value::as_i64).unwrap_or(999_999);
        let key = (k0, k1, k2);
        if best.as_ref().is_none_or(|(bk, _)| key < *bk) {
            let t = c.get("title").and_then(Value::as_str).unwrap_or("");
            best = Some((key, strip_brave_suffix(t)));
        }
    }
    best.map(|(_, t)| t).unwrap_or_default()
}

struct SharedState {
    conn_id: u64,
    ws_writer: Option<TcpStream>,
    pending: HashMap<String, mpsc::Sender<Value>>,
}

struct Bridge {
    state: Mutex<SharedState>,
    next_conn_id: AtomicU64,
    next_req_id: AtomicU64,
    expected_ext_id: String,
    expected_origin: String,
    stop: AtomicBool,
}

impl Bridge {
    fn is_connected(&self) -> bool {
        self.state.lock().unwrap().ws_writer.is_some()
    }

    fn send_ws_frame(&self, bytes: &[u8], expected_conn: Option<u64>) -> bool {
        let mut st = self.state.lock().unwrap();
        if let Some(id) = expected_conn {
            if st.conn_id != id {
                return false;
            }
        }
        let Some(ref mut w) = st.ws_writer else {
            return false;
        };
        w.write_all(bytes).is_ok() && w.flush().is_ok()
    }

    fn call_extension(&self, cmd: &str, args: Value, timeout_s: f64) -> Value {
        let req_id = format!("r{:016x}", self.next_req_id.fetch_add(1, Ordering::Relaxed));
        let (tx, rx) = mpsc::channel();
        let payload = json!({ "id": req_id, "cmd": cmd, "args": args });
        let bytes = ws_encode_frame(payload.to_string().as_bytes(), 0x1);
        {
            let mut st = self.state.lock().unwrap();
            let mut w = {
                let Some(ref w) = st.ws_writer else {
                    return json!({ "ok": false, "error": "Brave extension is not connected." });
                };
                match w.try_clone() {
                    Ok(c) => c,
                    Err(e) => return json!({ "ok": false, "error": format!("Failed to clone socket: {e}") }),
                }
            };
            st.pending.insert(req_id.clone(), tx);
            if w.write_all(&bytes).is_err() || w.flush().is_err() {
                st.pending.remove(&req_id);
                return json!({ "ok": false, "error": "Failed to write to Brave extension." });
            }
        }
        let dur = Duration::from_secs_f64(timeout_s.clamp(0.5, 240.0));
        match rx.recv_timeout(dur) {
            Ok(resp) => resp,
            Err(_) => {
                self.state.lock().unwrap().pending.remove(&req_id);
                json!({ "ok": false, "error": format!("Extension RPC '{cmd}' timed out after {timeout_s:.1}s.") })
            }
        }
    }

    fn handle_ws_client(self: &Arc<Self>, mut stream: TcpStream) {
        let _ = stream.set_nodelay(true);
        let _ = stream.set_read_timeout(Some(Duration::from_secs(5)));
        let mut raw_hdrs = Vec::with_capacity(1024);
        let mut byte = [0u8; 1];
        while raw_hdrs.len() < 16384 {
            match stream.read(&mut byte) {
                Ok(1) => {
                    raw_hdrs.push(byte[0]);
                    if raw_hdrs.ends_with(b"\r\n\r\n") {
                        break;
                    }
                }
                _ => return,
            }
        }
        if !raw_hdrs.ends_with(b"\r\n\r\n") {
            return;
        }
        let hdr_text = String::from_utf8_lossy(&raw_hdrs);
        let mut lines = hdr_text.split("\r\n");
        let req_line = lines.next().unwrap_or("");
        let mut headers: HashMap<String, String> = HashMap::new();
        for ln in lines {
            if let Some((k, v)) = ln.split_once(':') {
                headers.insert(k.trim().to_ascii_lowercase(), v.trim().to_string());
            }
        }
        let origin = headers.get("origin").map(String::as_str).unwrap_or("");
        let ws_key = headers
            .get("sec-websocket-key")
            .map(String::as_str)
            .unwrap_or("");
        let upgrade_ok = headers
            .get("upgrade")
            .is_some_and(|v| v.eq_ignore_ascii_case("websocket"));
        if !req_line.starts_with("GET /ws ")
            || !upgrade_ok
            || origin != self.expected_origin
            || ws_key.is_empty()
        {
            let _ = stream.write_all(
                b"HTTP/1.1 403 Forbidden\r\nContent-Type: text/plain\r\nContent-Length: 9\r\nConnection: close\r\n\r\nForbidden",
            );
            return;
        }
        let accept = BASE64.encode(sha1(format!("{ws_key}{WS_GUID}").as_bytes()));
        let resp = format!(
            "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: {accept}\r\n\r\n"
        );
        if stream.write_all(resp.as_bytes()).is_err() || stream.flush().is_err() {
            return;
        }
        let _ = stream.set_read_timeout(None);
        let Ok(writer_clone) = stream.try_clone() else {
            return;
        };
        let my_id = self.next_conn_id.fetch_add(1, Ordering::Relaxed) + 1;
        {
            let mut st = self.state.lock().unwrap();
            st.conn_id = my_id;
            if let Some(old) = st.ws_writer.take() {
                let _ = old.shutdown(std::net::Shutdown::Both);
            }
            st.ws_writer = Some(writer_clone);
        }
        println!("[ii-brave-bridge] extension connected (origin={origin})");

        let mut chunks: Vec<u8> = Vec::new();
        let mut msg_opcode: u8 = 0;
        while !self.stop.load(Ordering::Relaxed) {
            let Some((opcode, fin, data)) = ws_read_frame(&mut stream) else {
                break;
            };
            match opcode {
                0x8 => {
                    let close_frame = ws_encode_frame(&[], 0x8);
                    let _ = self.send_ws_frame(&close_frame, Some(my_id));
                    break;
                }
                0x9 => {
                    let pong = ws_encode_frame(&data, 0xA);
                    if !self.send_ws_frame(&pong, Some(my_id)) {
                        break;
                    }
                }
                0xA => {}
                0x0 => chunks.extend_from_slice(&data),
                other => {
                    msg_opcode = other;
                    chunks = data;
                }
            }
            if fin && (opcode == 0x1 || opcode == 0x0) && msg_opcode == 0x1 {
                let text = String::from_utf8_lossy(&chunks);
                if let Ok(msg) = serde_json::from_str::<Value>(&text) {
                    if let Some(obj) = msg.as_object() {
                        match obj.get("type").and_then(Value::as_str) {
                            Some("ping") => {
                                let ts = obj.get("ts").cloned().unwrap_or(Value::Null);
                                let pong_json = json!({ "type": "pong", "ts": ts }).to_string();
                                let frame = ws_encode_frame(pong_json.as_bytes(), 0x1);
                                let _ = self.send_ws_frame(&frame, Some(my_id));
                            }
                            Some("hello") => {}
                            _ => {
                                let req_id = obj
                                    .get("id")
                                    .and_then(Value::as_str)
                                    .unwrap_or("")
                                    .to_string();
                                if let Some(tx) = self.state.lock().unwrap().pending.remove(&req_id)
                                {
                                    let _ = tx.send(msg);
                                }
                            }
                        }
                    }
                }
                chunks.clear();
                msg_opcode = 0;
            }
        }

        let mut st = self.state.lock().unwrap();
        if st.conn_id == my_id {
            st.ws_writer = None;
            for (_, tx) in st.pending.drain() {
                let _ = tx.send(json!({ "ok": false, "error": "Brave extension disconnected." }));
            }
        }
    }

    fn handle_unix_client(self: &Arc<Self>, mut stream: UnixStream) {
        let _ = stream.set_read_timeout(Some(Duration::from_secs(5)));
        let _ = stream.set_write_timeout(Some(Duration::from_secs(5)));
        let mut line = String::new();
        {
            let mut reader = BufReader::new(&stream);
            if reader.read_line(&mut line).unwrap_or(0) == 0 {
                return;
            }
        }
        let resp = match serde_json::from_str::<Value>(&line) {
            Ok(Value::Object(req)) => {
                let cmd = req
                    .get("cmd")
                    .and_then(Value::as_str)
                    .unwrap_or("")
                    .trim()
                    .to_string();
                let mut args = req
                    .get("args")
                    .and_then(Value::as_object)
                    .cloned()
                    .unwrap_or_default();
                let timeout_s = req.get("timeout").and_then(Value::as_f64).unwrap_or(8.0);
                if cmd == "bridge_status" {
                    let connected = self.is_connected();
                    let mut out = json!({
                        "ok": true,
                        "daemon": true,
                        "extension_connected": connected,
                        "extension_id": self.expected_ext_id,
                    });
                    if connected && args.get("deep").and_then(Value::as_bool) == Some(true) {
                        let ext_st = self.call_extension("status", json!({}), 2.0);
                        let ext_res = if ext_st.get("ok").and_then(Value::as_bool) == Some(true) {
                            ext_st.get("result").cloned().unwrap_or(Value::Null)
                        } else {
                            Value::Null
                        };
                        out.as_object_mut()
                            .unwrap()
                            .insert("extension_status".to_string(), ext_res);
                    }
                    out
                } else {
                    if !args.contains_key("window_id")
                        && args
                            .get("active_window_title")
                            .and_then(Value::as_str)
                            .unwrap_or("")
                            .is_empty()
                    {
                        let title = active_brave_title_from_hyprland();
                        if !title.is_empty() {
                            args.insert("active_window_title".to_string(), Value::String(title));
                        }
                    }
                    self.call_extension(&cmd, Value::Object(args), timeout_s)
                }
            }
            Ok(_) => json!({ "ok": false, "error": "Invalid JSON request." }),
            Err(e) => json!({ "ok": false, "error": e.to_string() }),
        };
        let _ = stream.write_all(resp.to_string().as_bytes());
        let _ = stream.write_all(b"\n");
        let _ = stream.flush();
    }
}

fn default_socket_path() -> PathBuf {
    let runtime = std::env::var_os("XDG_RUNTIME_DIR")
        .map(PathBuf::from)
        .unwrap_or_else(|| PathBuf::from(format!("/run/user/{}", unsafe { libc::getuid() })));
    runtime.join("ii-brave-bridge.sock")
}

pub fn run() -> Result<(), String> {
    let home = PathBuf::from(std::env::var_os("HOME").unwrap_or_default());
    let meta_path = home.join(".local/share/ii-brave-bridge/ext_id.json");
    let meta_raw = fs::read_to_string(&meta_path)
        .map_err(|e| format!("failed to read {}: {e}", meta_path.display()))?;
    let meta: Value = serde_json::from_str(&meta_raw)
        .map_err(|e| format!("invalid {}: {e}", meta_path.display()))?;
    let ext_id = meta
        .get("extension_id")
        .and_then(Value::as_str)
        .ok_or_else(|| "ext_id.json missing extension_id".to_string())?
        .to_string();
    let ws_port = meta.get("ws_port").and_then(Value::as_u64).unwrap_or(18931) as u16;

    let sock_path = default_socket_path();
    if let Some(parent) = sock_path.parent() {
        let _ = fs::create_dir_all(parent);
    }
    if sock_path.exists() {
        let _ = fs::remove_file(&sock_path);
    }

    let ws_listener = TcpListener::bind(("127.0.0.1", ws_port))
        .map_err(|e| format!("failed to bind 127.0.0.1:{ws_port}: {e}"))?;
    let unix_listener = UnixListener::bind(&sock_path)
        .map_err(|e| format!("failed to bind {}: {e}", sock_path.display()))?;
    let _ = fs::set_permissions(&sock_path, fs::Permissions::from_mode(0o600));

    let bridge = Arc::new(Bridge {
        state: Mutex::new(SharedState {
            conn_id: 0,
            ws_writer: None,
            pending: HashMap::new(),
        }),
        next_conn_id: AtomicU64::new(0),
        next_req_id: AtomicU64::new(0),
        expected_origin: format!("chrome-extension://{ext_id}"),
        expected_ext_id: ext_id.clone(),
        stop: AtomicBool::new(false),
    });

    println!(
        "[ii-brave-bridge] listening ws=127.0.0.1:{ws_port}/ws sock={} ext={ext_id}",
        sock_path.display()
    );

    let ws_bridge = Arc::clone(&bridge);
    thread::spawn(move || {
        for conn in ws_listener.incoming() {
            match conn {
                Ok(stream) => {
                    let b = Arc::clone(&ws_bridge);
                    thread::spawn(move || b.handle_ws_client(stream));
                }
                Err(_) => break,
            }
        }
    });

    for conn in unix_listener.incoming() {
        match conn {
            Ok(stream) => {
                let b = Arc::clone(&bridge);
                thread::spawn(move || b.handle_unix_client(stream));
            }
            Err(_) => break,
        }
    }
    let _ = fs::remove_file(&sock_path);
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn rfc6455_accept_key_and_suffix_strip() {
        let key = "dGhlIHNhbXBsZSBub25jZQ==";
        let accept = BASE64.encode(sha1(format!("{key}{WS_GUID}").as_bytes()));
        assert_eq!(accept, "s3pPLMBiTxaQ9kYGzzhZRbK+xOo=");
        assert_eq!(strip_brave_suffix("YouTube - Brave"), "YouTube");
        assert_eq!(strip_brave_suffix("Docs — Brave"), "Docs");
    }
}

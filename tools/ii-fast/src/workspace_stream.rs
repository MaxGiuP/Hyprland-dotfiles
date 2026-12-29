use std::env;
use std::io::{BufRead, BufReader, Write};
use std::os::unix::net::UnixStream;
use std::thread;
use std::time::{Duration, Instant};

const EVENT_PREFIXES: &[&[u8]] = &[
    b"workspace>>",
    b"workspacev2>>",
    b"focusedmon>>",
    b"focusedmonv2>>",
    b"activewindowv2>>",
];
const MAX_EVENT_BYTES: usize = 64 * 1024;
const STABLE_CONNECTION_SECONDS: f64 = 5.0;

fn configured_seconds(name: &str, default: f64, min: f64, max: f64) -> f64 {
    env::var(name)
        .ok()
        .and_then(|v| v.parse::<f64>().ok())
        .filter(|v| v.is_finite() && *v >= min && *v <= max)
        .unwrap_or(default)
}

pub fn should_forward(line: &[u8]) -> bool {
    if !line.ends_with(b"\n") || line.len() > MAX_EVENT_BYTES {
        return false;
    }
    EVENT_PREFIXES.iter().any(|p| line.starts_with(p))
}

fn forward_connection(socket_path: &str, connect_timeout: Duration) -> Result<f64, String> {
    let stream = UnixStream::connect(socket_path).map_err(|e| e.to_string())?;
    let _ = stream.set_read_timeout(Some(connect_timeout));
    let _ = stream.set_read_timeout(None);
    let connected_at = Instant::now();

    let mut reader = BufReader::new(stream);
    let stdout = std::io::stdout();
    let mut out = stdout.lock();
    let mut buf = Vec::with_capacity(512);

    loop {
        buf.clear();
        let n = reader.read_until(b'\n', &mut buf).unwrap_or(0);
        if n == 0 {
            break;
        }
        if buf.len() > MAX_EVENT_BYTES {
            while !buf.ends_with(b"\n") {
                buf.clear();
                let more = reader.read_until(b'\n', &mut buf).unwrap_or(0);
                if more == 0 {
                    return Ok(connected_at.elapsed().as_secs_f64());
                }
            }
            continue;
        }
        if !should_forward(&buf) {
            continue;
        }
        if out.write_all(&buf).is_err() || out.flush().is_err() {
            return Err("OUTPUT_CLOSED".to_string());
        }
    }
    Ok(connected_at.elapsed().as_secs_f64())
}

pub fn run(socket_path: &str) -> Result<(), String> {
    let initial_backoff = configured_seconds("QS_WORKSPACE_EVENT_INITIAL_BACKOFF", 0.25, 0.05, 5.0);
    let max_backoff = configured_seconds(
        "QS_WORKSPACE_EVENT_MAX_BACKOFF",
        15.0,
        initial_backoff,
        60.0,
    );
    let connect_timeout = Duration::from_secs_f64(configured_seconds(
        "QS_WORKSPACE_EVENT_CONNECT_TIMEOUT",
        5.0,
        0.1,
        30.0,
    ));

    let mut backoff = initial_backoff;
    loop {
        let age = match forward_connection(socket_path, connect_timeout) {
            Ok(a) => a,
            Err(e) if e == "OUTPUT_CLOSED" => return Ok(()),
            Err(_) => 0.0,
        };
        let stable = age >= STABLE_CONNECTION_SECONDS;
        if stable {
            backoff = initial_backoff;
        }
        thread::sleep(Duration::from_secs_f64(backoff));
        if !stable {
            backoff = (backoff * 2.0).min(max_backoff);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn filters_prefixes_and_rejects_fragments_and_oversized() {
        assert!(should_forward(b"workspace>>2\n"));
        assert!(should_forward(b"workspacev2>>2,2\n"));
        assert!(should_forward(b"focusedmon>>MON,1\n"));
        assert!(should_forward(b"focusedmonv2>>MON,1\n"));
        assert!(should_forward(b"activewindowv2>>55aa\n"));
        assert!(!should_forward(b"windowtitle>>foo\n"));
        assert!(!should_forward(b"workspace>>2"));
        let mut big = b"workspace>>".to_vec();
        big.resize(MAX_EVENT_BYTES + 1, b'a');
        big.push(b'\n');
        assert!(!should_forward(&big));
    }
}

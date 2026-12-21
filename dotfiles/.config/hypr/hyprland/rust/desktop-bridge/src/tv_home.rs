//! Private, local IPC shared by the TV launcher, controller and phone bridge.
use anyhow::{bail, Context, Result};
use serde_json::Value;
use std::env;
use std::io::{BufRead, BufReader, Read, Write};
use std::os::unix::net::UnixStream;
use std::path::PathBuf;
use std::time::Duration;

pub const MAX_REQUEST: u64 = 16 * 1024;

pub fn runtime_dir() -> PathBuf {
    let root = env::var_os("XDG_RUNTIME_DIR")
        .map(PathBuf::from)
        .unwrap_or_else(|| PathBuf::from(format!("/run/user/{}", unsafe { libc::geteuid() })));
    root.join(if env::var("TV_HOME_TEST").as_deref() == Ok("1") {
        "tv-home-test"
    } else {
        "tv-home"
    })
}

pub fn active() -> bool {
    runtime_dir().join("active").exists()
}

pub fn request(value: &Value) -> Result<Value> {
    let mut stream = UnixStream::connect(runtime_dir().join("control.sock"))
        .context("TV Home is not running; start tv-home.service")?;
    stream.set_read_timeout(Some(Duration::from_secs(5)))?;
    stream.set_write_timeout(Some(Duration::from_secs(2)))?;
    writeln!(stream, "{value}")?;
    let mut line = String::new();
    BufReader::new(stream)
        .take(256 * 1024)
        .read_line(&mut line)?;
    let result: Value = serde_json::from_str(&line).context("Invalid TV Home response")?;
    if result.get("ok").and_then(Value::as_bool) != Some(true) {
        bail!(
            "{}",
            result["error"].as_str().unwrap_or("TV Home request failed")
        );
    }
    Ok(result)
}

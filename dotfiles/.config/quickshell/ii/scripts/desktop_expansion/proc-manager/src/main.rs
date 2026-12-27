use std::collections::{HashMap, HashSet};
use std::env;
use std::fs;
use std::os::unix::fs::MetadataExt;
use std::path::Path;
use std::process;
use std::thread;
use std::time::{Duration, Instant};

// Linux x86_64 syscall numbers for pidfd_open / pidfd_send_signal.
#[cfg(target_arch = "x86_64")]
const SYS_PIDFD_OPEN: i64 = 434;
#[cfg(target_arch = "x86_64")]
const SYS_PIDFD_SEND_SIGNAL: i64 = 424;

#[cfg(target_arch = "aarch64")]
const SYS_PIDFD_OPEN: i64 = 434;
#[cfg(target_arch = "aarch64")]
const SYS_PIDFD_SEND_SIGNAL: i64 = 424;

const SIGTERM: i32 = 15;
const SIGKILL: i32 = 9;
const _SC_CLK_TCK: i32 = 2;
const _SC_PAGESIZE: i32 = 30;

extern "C" {
    fn getuid() -> u32;
    fn sysconf(name: i32) -> i64;
    fn close(fd: i32) -> i32;
    fn syscall(num: i64, ...) -> i64;
}

const PROTECTED_NAMES: &[&str] = &[
    "bash",
    "zsh",
    "fish",
    "sh",
    "dash",
    "nu",
    "quickshell",
    "qs",
    "Hyprland",
    "systemd",
    "dbus-daemon",
    "dbus-broker",
    "kwin_wayland",
    "gnome-shell",
    "sway",
    "Xorg",
    "Xwayland",
    "sshd",
    "login",
    "agetty",
];

#[derive(Clone, Debug)]
struct ProcInfo {
    pid: i32,
    ppid: i32,
    start: u64,
    ticks: u64,
    uid: u32,
    name: String,
    command: String,
    memory: u64,
    cpu: f64,
    gpu: f64,
    gpu_mem: u64,
    protected: bool,
}

#[derive(Clone, Debug, Default)]
struct GpuSummary {
    available: bool,
    utilization: f64,
    memory_used_mb: u64,
    memory_total_mb: u64,
}

fn clk_tck() -> f64 {
    let v = unsafe { sysconf(_SC_CLK_TCK) };
    if v > 0 { v as f64 } else { 100.0 }
}

fn page_size() -> u64 {
    let v = unsafe { sysconf(_SC_PAGESIZE) };
    if v > 0 { v as u64 } else { 4096 }
}

fn current_uid() -> u32 {
    unsafe { getuid() }
}

fn parse_stat_line(pid: i32, raw: &str, uid: u32, cmdline: &str, pg_size: u64) -> Option<ProcInfo> {
    let open = raw.find('(')?;
    let close = raw.rfind(')')?;
    if close <= open || close + 2 > raw.len() {
        return None;
    }
    let name = raw[open + 1..close].to_string();
    let fields: Vec<&str> = raw[close + 2..].split_whitespace().collect();
    // fields[0]=state, [1]=ppid, [11]=utime, [12]=stime, [19]=starttime, [21]=rss
    if fields.len() <= 21 {
        return None;
    }
    let ppid = fields[1].parse::<i32>().ok()?;
    let utime = fields[11].parse::<u64>().ok()?;
    let stime = fields[12].parse::<u64>().ok()?;
    let start = fields[19].parse::<u64>().ok()?;
    let rss_pages = fields[21].parse::<i64>().unwrap_or(0).max(0) as u64;
    let command = if cmdline.trim().is_empty() {
        name.clone()
    } else {
        cmdline.trim().to_string()
    };
    Some(ProcInfo {
        pid,
        ppid,
        start,
        ticks: utime.saturating_add(stime),
        uid,
        name,
        command,
        memory: rss_pages.saturating_mul(pg_size),
        cpu: 0.0,
        gpu: 0.0,
        gpu_mem: 0,
        protected: false,
    })
}

fn parse_nvidia_pmon(raw: &str) -> HashMap<i32, (f64, u64)> {
    let mut map: HashMap<i32, (f64, u64)> = HashMap::new();
    for line in raw.lines() {
        let trimmed = line.trim();
        if trimmed.is_empty() || trimmed.starts_with('#') {
            continue;
        }
        let cols: Vec<&str> = trimmed.split_whitespace().collect();
        // Format from `nvidia-smi pmon -c 1 -s um`:
        // gpu pid type sm mem enc dec jpg ofa fb ccpm command
        // Minimum 10 columns (fb at index 9, or older drivers without jpg/ofa: fb at index 7).
        if cols.len() < 8 {
            continue;
        }
        let Ok(pid) = cols[1].parse::<i32>() else {
            continue;
        };
        let sm: f64 = cols[3].parse::<f64>().unwrap_or(0.0).max(0.0);
        // Locate `fb` MB column: when `cols.len() >= 11` (with jpg/ofa/ccpm), `fb` is cols[9];
        // when 9-10 cols (no jpg/ofa), `fb` is cols[7].
        let fb_idx = if cols.len() >= 11 { 9 } else { 7 };
        let fb_mb: u64 = cols.get(fb_idx).and_then(|s| s.parse::<u64>().ok()).unwrap_or(0);
        let fb_bytes = fb_mb.saturating_mul(1048576);
        let entry = map.entry(pid).or_insert((0.0, 0));
        entry.0 += sm;
        entry.1 = entry.1.saturating_add(fb_bytes);
    }
    map
}

fn query_nvidia_gpu() -> (HashMap<i32, (f64, u64)>, GpuSummary) {
    let mut summary = GpuSummary::default();
    let per_proc = match process::Command::new("nvidia-smi")
        .args(["pmon", "-c", "1", "-s", "um"])
        .output()
    {
        Ok(out) if out.status.success() => {
            parse_nvidia_pmon(&String::from_utf8_lossy(&out.stdout))
        }
        _ => HashMap::new(),
    };

    if let Ok(out) = process::Command::new("nvidia-smi")
        .args([
            "--query-gpu=utilization.gpu,memory.used,memory.total",
            "--format=csv,noheader,nounits",
        ])
        .output()
    {
        if out.status.success() {
            let txt = String::from_utf8_lossy(&out.stdout);
            let mut max_util: f64 = 0.0;
            let mut used_mb: u64 = 0;
            let mut total_mb: u64 = 0;
            let mut found = false;
            for line in txt.lines() {
                let parts: Vec<&str> = line.split(',').map(|s| s.trim()).collect();
                if parts.len() >= 3 {
                    let u = parts[0].parse::<f64>().unwrap_or(0.0);
                    let um = parts[1].parse::<u64>().unwrap_or(0);
                    let tm = parts[2].parse::<u64>().unwrap_or(0);
                    if u > max_util {
                        max_util = u;
                    }
                    used_mb = used_mb.saturating_add(um);
                    total_mb = total_mb.saturating_add(tm);
                    found = true;
                }
            }
            if found {
                summary.available = true;
                summary.utilization = max_util;
                summary.memory_used_mb = used_mb;
                summary.memory_total_mb = total_mb;
            }
        }
    }

    (per_proc, summary)
}

fn read_process(pid: i32, pg_size: u64) -> Option<ProcInfo> {
    let proc_dir = Path::new("/proc").join(pid.to_string());
    let meta = fs::metadata(&proc_dir).ok()?;
    let raw_stat = fs::read_to_string(proc_dir.join("stat")).ok()?;
    let cmd_bytes = fs::read(proc_dir.join("cmdline")).unwrap_or_default();
    let cmd_str: String = cmd_bytes
        .split(|&b| b == 0)
        .filter(|part| !part.is_empty())
        .map(|part| String::from_utf8_lossy(part).into_owned())
        .collect::<Vec<_>>()
        .join(" ");
    parse_stat_line(pid, &raw_stat, meta.uid(), &cmd_str, pg_size)
}

fn snapshot(pg_size: u64) -> HashMap<i32, ProcInfo> {
    let mut map = HashMap::with_capacity(256);
    let Ok(entries) = fs::read_dir("/proc") else {
        return map;
    };
    for entry in entries.flatten() {
        let fname = entry.file_name();
        let Some(s) = fname.to_str() else { continue };
        if !s.bytes().all(|b| b.is_ascii_digit()) {
            continue;
        }
        if let Ok(pid) = s.parse::<i32>() {
            if let Some(info) = read_process(pid, pg_size) {
                map.insert(pid, info);
            }
        }
    }
    map
}

fn protected_pids(pg_size: u64) -> HashSet<i32> {
    let mut set = HashSet::new();
    set.insert(1);
    let mut pid = process::id() as i32;
    while pid > 1 && !set.contains(&pid) {
        set.insert(pid);
        match read_process(pid, pg_size) {
            Some(info) => pid = info.ppid,
            None => break,
        }
    }
    set
}

fn is_protected(info: &ProcInfo, prot_pids: &HashSet<i32>, my_uid: u32) -> bool {
    prot_pids.contains(&info.pid)
        || PROTECTED_NAMES.contains(&info.name.as_str())
        || info.uid != my_uid
}

fn json_escape(s: &str) -> String {
    let mut out = String::with_capacity(s.len() + 2);
    out.push('"');
    for ch in s.chars() {
        match ch {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            '\n' => out.push_str("\\n"),
            '\r' => out.push_str("\\r"),
            '\t' => out.push_str("\\t"),
            c if (c as u32) < 0x20 => out.push_str(&format!("\\u{:04x}", c as u32)),
            c => out.push(c),
        }
    }
    out.push('"');
    out
}

// Minimal JSON field extractors for the flat/shallow request objects from DesktopSystemTools.qml.
fn extract_json_string(raw: &str, key: &str) -> Option<String> {
    let needle = format!("\"{}\"", key);
    let mut idx = raw.find(&needle)? + needle.len();
    let bytes = raw.as_bytes();
    while idx < bytes.len() && (bytes[idx].is_ascii_whitespace() || bytes[idx] == b':') {
        idx += 1;
    }
    if idx >= bytes.len() || bytes[idx] != b'"' {
        return None;
    }
    idx += 1;
    let mut out = String::new();
    let mut chars = raw[idx..].chars();
    while let Some(ch) = chars.next() {
        if ch == '"' {
            return Some(out);
        }
        if ch == '\\' {
            match chars.next()? {
                '"' => out.push('"'),
                '\\' => out.push('\\'),
                'n' => out.push('\n'),
                'r' => out.push('\r'),
                't' => out.push('\t'),
                'u' => {
                    let hex: String = chars.by_ref().take(4).collect();
                    if let Ok(code) = u32::from_str_radix(&hex, 16) {
                        if let Some(decoded) = char::from_u32(code) {
                            out.push(decoded);
                        }
                    }
                }
                other => out.push(other),
            }
        } else {
            out.push(ch);
        }
    }
    None
}

fn extract_json_bool(raw: &str, key: &str) -> Option<bool> {
    let needle = format!("\"{}\"", key);
    let mut idx = raw.find(&needle)? + needle.len();
    let bytes = raw.as_bytes();
    while idx < bytes.len() && (bytes[idx].is_ascii_whitespace() || bytes[idx] == b':') {
        idx += 1;
    }
    let rest = &raw[idx..];
    if rest.starts_with("true") {
        Some(true)
    } else if rest.starts_with("false") {
        Some(false)
    } else {
        None
    }
}

fn extract_json_u64(raw: &str, key: &str) -> Option<u64> {
    let needle = format!("\"{}\"", key);
    let mut idx = raw.find(&needle)? + needle.len();
    let bytes = raw.as_bytes();
    while idx < bytes.len() && (bytes[idx].is_ascii_whitespace() || bytes[idx] == b':') {
        idx += 1;
    }
    let start = idx;
    while idx < bytes.len() && bytes[idx].is_ascii_digit() {
        idx += 1;
    }
    if idx == start {
        return None;
    }
    raw[start..idx].parse::<u64>().ok()
}

fn extract_json_object<'a>(raw: &'a str, key: &str) -> Option<&'a str> {
    let needle = format!("\"{}\"", key);
    let mut idx = raw.find(&needle)? + needle.len();
    let bytes = raw.as_bytes();
    while idx < bytes.len() && (bytes[idx].is_ascii_whitespace() || bytes[idx] == b':') {
        idx += 1;
    }
    if idx >= bytes.len() || bytes[idx] != b'{' {
        return None;
    }
    let start = idx;
    let mut depth = 0usize;
    let mut in_str = false;
    let mut esc = false;
    for (offset, b) in raw[start..].bytes().enumerate() {
        if in_str {
            if esc {
                esc = false;
            } else if b == b'\\' {
                esc = true;
            } else if b == b'"' {
                in_str = false;
            }
            continue;
        }
        match b {
            b'"' => in_str = true,
            b'{' => depth += 1,
            b'}' => {
                depth -= 1;
                if depth == 0 {
                    return Some(&raw[start..=start + offset]);
                }
            }
            _ => {}
        }
    }
    None
}

fn handle_processes(query: &str, sort: &str) -> String {
    let pg = page_size();
    let tck = clk_tck();
    let my_pid = process::id() as i32;
    let my_uid = current_uid();

    let first = snapshot(pg);
    let begin = Instant::now();
    // Query NVIDIA GPU stats concurrently with the 150ms CPU delta sleep (zero added latency).
    let gpu_handle = thread::spawn(query_nvidia_gpu);
    thread::sleep(Duration::from_millis(150));
    let second = snapshot(pg);
    let elapsed = begin.elapsed().as_secs_f64().max(0.01);
    let (gpu_map, gpu_summary) = gpu_handle.join().unwrap_or_default();

    let prot = protected_pids(pg);
    let q_low = query.to_lowercase();
    let mut rows: Vec<ProcInfo> = Vec::with_capacity(second.len());

    for (pid, mut info) in second {
        if pid == my_pid {
            continue;
        }
        if let Some(before) = first.get(&pid) {
            if before.start == info.start {
                let delta = info.ticks.saturating_sub(before.ticks) as f64;
                let pct = (delta / tck / elapsed) * 100.0;
                info.cpu = (pct * 10.0).round() / 10.0;
            }
        }
        if let Some(&(sm, vram)) = gpu_map.get(&pid) {
            info.gpu = (sm * 10.0).round() / 10.0;
            info.gpu_mem = vram;
        }
        info.protected = is_protected(&info, &prot, my_uid);
        if q_low.is_empty()
            || info.command.to_lowercase().contains(&q_low)
            || info.name.to_lowercase().contains(&q_low)
            || info.pid.to_string().contains(&q_low)
        {
            rows.push(info);
        }
    }

    match sort {
        "memory" => rows.sort_by(|a, b| b.memory.cmp(&a.memory).then_with(|| a.pid.cmp(&b.pid))),
        "gpu" => rows.sort_by(|a, b| {
            b.gpu
                .partial_cmp(&a.gpu)
                .unwrap_or(std::cmp::Ordering::Equal)
                .then_with(|| b.gpu_mem.cmp(&a.gpu_mem))
                .then_with(|| b.cpu.partial_cmp(&a.cpu).unwrap_or(std::cmp::Ordering::Equal))
        }),
        "gpu_mem" => rows.sort_by(|a, b| {
            b.gpu_mem
                .cmp(&a.gpu_mem)
                .then_with(|| b.gpu.partial_cmp(&a.gpu).unwrap_or(std::cmp::Ordering::Equal))
        }),
        "command" => rows.sort_by(|a, b| {
            a.command
                .to_lowercase()
                .cmp(&b.command.to_lowercase())
                .then_with(|| a.pid.cmp(&b.pid))
        }),
        "pid" => rows.sort_by(|a, b| a.pid.cmp(&b.pid)),
        _ => rows.sort_by(|a, b| {
            b.cpu
                .partial_cmp(&a.cpu)
                .unwrap_or(std::cmp::Ordering::Equal)
                .then_with(|| b.memory.cmp(&a.memory))
        }),
    }

    let mut items_json = String::from("[");
    for (idx, r) in rows.iter().enumerate() {
        if idx > 0 {
            items_json.push(',');
        }
        items_json.push_str(&format!(
            "{{\"pid\":{},\"start\":{},\"ticks\":{},\"ppid\":{},\"uid\":{},\"name\":{},\"command\":{},\"memory\":{},\"cpu\":{:.1},\"gpu\":{:.1},\"gpuMemory\":{},\"cpuLabel\":\"Sampled CPU % (one core = 100%)\",\"protected\":{}}}",
            r.pid,
            r.start,
            r.ticks,
            r.ppid,
            r.uid,
            json_escape(&r.name),
            json_escape(&r.command),
            r.memory,
            r.cpu,
            r.gpu,
            r.gpu_mem,
            if r.protected { "true" } else { "false" }
        ));
    }
    items_json.push(']');

    format!(
        "{{\"ok\":true,\"data\":{{\"available\":true,\"engine\":\"rust\",\"gpuSummary\":{{\"available\":{},\"utilization\":{:.1},\"memoryUsedMb\":{},\"memoryTotalMb\":{}}},\"items\":{}}}}}",
        if gpu_summary.available { "true" } else { "false" },
        gpu_summary.utilization,
        gpu_summary.memory_used_mb,
        gpu_summary.memory_total_mb,
        items_json
    )
}

fn handle_terminate(req: &str) -> Result<String, String> {
    if extract_json_bool(req, "confirmed") != Some(true) {
        return Err("Explicit confirmation is required".to_string());
    }
    let force = extract_json_bool(req, "force").unwrap_or(false);
    let identity = extract_json_object(req, "identity")
        .ok_or_else(|| "Missing process identity".to_string())?;
    let pid = extract_json_u64(identity, "pid")
        .ok_or_else(|| "Missing process PID".to_string())? as i32;
    let expected_start = extract_json_u64(identity, "start")
        .ok_or_else(|| "Missing process start timestamp".to_string())?;

    let pg = page_size();
    let my_uid = current_uid();
    let prot = protected_pids(pg);

    // Open kernel pidfd BEFORE checking identity so signal can never hit a reused PID.
    let fd = unsafe { syscall(SYS_PIDFD_OPEN, pid as i64, 0i64) as i32 };
    if fd < 0 {
        return Err("Process no longer exists or cannot be opened; refresh first".to_string());
    }

    let result = (|| -> Result<(), String> {
        let current = read_process(pid, pg)
            .ok_or_else(|| "Process exited before signal could be sent".to_string())?;
        if current.start != expected_start {
            return Err("Process identity changed; refresh first".to_string());
        }
        if is_protected(&current, &prot, my_uid) {
            return Err("Protected session or unowned process".to_string());
        }
        let sig = if force { SIGKILL } else { SIGTERM };
        let rc = unsafe { syscall(SYS_PIDFD_SEND_SIGNAL, fd as i64, sig as i64, 0usize, 0i64) };
        if rc < 0 {
            return Err("Failed to deliver signal to process".to_string());
        }
        Ok(())
    })();

    unsafe {
        close(fd);
    }

    result?;
    let msg = if force {
        "Force termination signal sent"
    } else {
        "Graceful termination signal sent"
    };
    Ok(format!(
        "{{\"ok\":true,\"data\":{{\"message\":{},\"engine\":\"rust\"}}}}",
        json_escape(msg)
    ))
}

fn error_json(msg: &str) -> String {
    format!(
        "{{\"ok\":false,\"error\":{},\"data\":{{\"available\":false,\"items\":[]}}}}",
        json_escape(msg)
    )
}

fn main() {
    let args: Vec<String> = env::args().collect();
    if args.len() < 2 {
        println!("{}", error_json("Missing JSON request argument"));
        process::exit(1);
    }
    let req = &args[1];
    let op = extract_json_string(req, "op").unwrap_or_default();

    match op.as_str() {
        "processes" => {
            let query = extract_json_string(req, "query").unwrap_or_default();
            let sort = extract_json_string(req, "sort").unwrap_or_else(|| "cpu".to_string());
            println!("{}", handle_processes(&query, &sort));
        }
        "terminate" => match handle_terminate(req) {
            Ok(out) => println!("{}", out),
            Err(err) => {
                println!("{}", error_json(&err));
                process::exit(1);
            }
        },
        _ => {
            println!("{}", error_json("Unknown process manager operation"));
            process::exit(1);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_stat_with_spaces_and_parens_in_comm() {
        let raw = "4242 (Web (Content) Foo) S 100 4242 100 0 -1 4194304 10 0 0 0 120 35 0 0 20 0 8 0 987654 100000 500 18446744073709551615";
        let parsed = parse_stat_line(4242, raw, 1000, "/usr/bin/firefox --content", 4096).unwrap();
        assert_eq!(parsed.pid, 4242);
        assert_eq!(parsed.name, "Web (Content) Foo");
        assert_eq!(parsed.ppid, 100);
        assert_eq!(parsed.ticks, 155);
        assert_eq!(parsed.start, 987654);
        assert_eq!(parsed.memory, 500 * 4096);
        assert_eq!(parsed.command, "/usr/bin/firefox --content");
    }

    #[test]
    fn extracts_request_fields_and_nested_identity() {
        let req = r#"{"op":"terminate","identity":{"pid":1234,"start":998877,"name":"sleep"},"force":true,"confirmed":true}"#;
        assert_eq!(extract_json_string(req, "op").as_deref(), Some("terminate"));
        assert_eq!(extract_json_bool(req, "force"), Some(true));
        assert_eq!(extract_json_bool(req, "confirmed"), Some(true));
        let ident = extract_json_object(req, "identity").unwrap();
        assert_eq!(extract_json_u64(ident, "pid"), Some(1234));
        assert_eq!(extract_json_u64(ident, "start"), Some(998877));
    }

    #[test]
    fn protects_session_and_unowned_processes() {
        let mut prot = HashSet::new();
        prot.insert(1);
        let qs = ProcInfo {
            pid: 500,
            ppid: 1,
            start: 10,
            ticks: 10,
            uid: 1000,
            name: "quickshell".to_string(),
            command: "quickshell".to_string(),
            memory: 1024,
            cpu: 0.0,
            gpu: 0.0,
            gpu_mem: 0,
            protected: false,
        };
        let other_user = ProcInfo {
            pid: 501,
            ppid: 1,
            start: 10,
            ticks: 10,
            uid: 0,
            name: "nginx".to_string(),
            command: "nginx".to_string(),
            memory: 1024,
            cpu: 0.0,
            gpu: 0.0,
            gpu_mem: 0,
            protected: false,
        };
        let normal = ProcInfo {
            pid: 502,
            ppid: 10,
            start: 10,
            ticks: 10,
            uid: 1000,
            name: "sleep".to_string(),
            command: "sleep 60".to_string(),
            memory: 1024,
            cpu: 0.0,
            gpu: 0.0,
            gpu_mem: 0,
            protected: false,
        };
        assert!(is_protected(&qs, &prot, 1000));
        assert!(is_protected(&other_user, &prot, 1000));
        assert!(!is_protected(&normal, &prot, 1000));
    }

    #[test]
    fn parses_nvidia_pmon_output() {
        let sample = "# gpu pid type sm mem enc dec jpg ofa fb ccpm command\n\
                      0 3502 G 14 2 - - - - 143 0 Hyprland\n\
                      0 1891032 C - - - - - - 1168 0 python\n";
        let map = parse_nvidia_pmon(sample);
        assert_eq!(map.get(&3502), Some(&(14.0, 143 * 1048576)));
        assert_eq!(map.get(&1891032), Some(&(0.0, 1168 * 1048576)));
    }
}

use std::collections::{BTreeMap, HashMap, HashSet};
use std::fs::{self, File};
use std::io::{self, Read, Seek, SeekFrom, Write};
use std::os::unix::fs::MetadataExt;
use std::os::unix::io::AsRawFd;
use std::path::{Path, PathBuf};
use std::time::{SystemTime, UNIX_EPOCH};

use serde::{Deserialize, Serialize};
use serde_json::{json, Value};

const FINAL_STAGE_WORDS: &[&str] = &[
    "push",
    "commit",
    "reload",
    "restart_quickshell",
    "verify",
    "screenshot",
    "ship",
    "finish",
    "final",
    "cleanup",
    "wrap",
];
const TEST_CMD_WORDS: &[&str] = &[
    "pytest",
    "cargo test",
    "npm test",
    "vitest",
    "jest",
    "unittest",
    "ctest",
];
const BUILD_CMD_WORDS: &[&str] = &[
    "cargo build",
    "cargo check",
    "npm run build",
    "make",
    "ninja",
    "cmake",
    "makepkg",
    "tsc",
];
const PUSH_CMD_WORDS: &[&str] = &["git push", "git commit", "restart_quickshell.sh"];

const TAIL_BYTES: u64 = 262_144;
const TURN_START_TAIL_BYTES: u64 = 2 * 1024 * 1024;

#[derive(Clone)]
struct StaticProcInfo {
    args: Vec<String>,
    cmdline: String,
    exe: String,
}

#[derive(Clone)]
struct ProcInfo {
    pid: i32,
    ppid: i32,
    comm: String,
    exe: String,
    args: Vec<String>,
    cmdline: String,
    state: char,
    cpu_pct: f64,
    mem_mb: f64,
    elapsed_sec: i64,
    started_at: i64,
}

#[derive(Clone)]
struct CachedTranscript {
    mtime_ns: i64,
    size: u64,
    objs: Vec<Value>,
    turn_started_at: Option<f64>,
}

#[derive(Default)]
struct CollectorState {
    mem_cpu_ts: f64,
    mem_cpu: HashMap<String, u64>,
    static_proc_cache: HashMap<(i32, u64), StaticProcInfo>,
    other_uid_pids: HashSet<i32>,
    stale_brain_cache: HashMap<String, (f64, Option<f64>)>,
    transcript_cache: HashMap<String, CachedTranscript>,
    clk_tck: f64,
    page_size: u64,
    uid: u32,
    self_pid: i32,
}

impl CollectorState {
    fn new() -> Self {
        let clk_tck = unsafe { libc::sysconf(libc::_SC_CLK_TCK) };
        let page_size = unsafe { libc::sysconf(libc::_SC_PAGESIZE) };
        let uid = unsafe { libc::getuid() };
        let self_pid = std::process::id() as i32;
        Self {
            mem_cpu_ts: 0.0,
            mem_cpu: HashMap::new(),
            static_proc_cache: HashMap::new(),
            other_uid_pids: HashSet::new(),
            stale_brain_cache: HashMap::new(),
            transcript_cache: HashMap::new(),
            clk_tck: if clk_tck > 0 { clk_tck as f64 } else { 100.0 },
            page_size: if page_size > 0 { page_size as u64 } else { 4096 },
            uid,
            self_pid,
        }
    }
}

#[derive(Serialize, Deserialize)]
struct CpuCacheFile {
    ts: f64,
    procs: HashMap<String, u64>,
}

fn now_epoch_f64() -> f64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs_f64())
        .unwrap_or(0.0)
}

fn mtime_epoch_f64(meta: &fs::Metadata) -> f64 {
    meta.modified()
        .ok()
        .and_then(|t| t.duration_since(UNIX_EPOCH).ok())
        .map(|d| d.as_secs_f64())
        .unwrap_or(0.0)
}

fn mtime_ns(meta: &fs::Metadata) -> i64 {
    meta.mtime()
        .saturating_mul(1_000_000_000)
        .saturating_add(meta.mtime_nsec())
}

fn round1(v: f64) -> f64 {
    (v * 10.0).round() / 10.0
}

fn round2(v: f64) -> f64 {
    (v * 100.0).round() / 100.0
}

fn days_from_civil(y: i64, m: u32, d: u32) -> i64 {
    let y = y - if m <= 2 { 1 } else { 0 };
    let era = if y >= 0 { y } else { y - 399 } / 400;
    let yoe = (y - era * 400) as u64;
    let m = m as u64;
    let d = d as u64;
    let doy = (153 * (if m > 2 { m - 3 } else { m + 9 }) + 2) / 5 + d - 1;
    let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    era * 146_097 + doe as i64 - 719_468
}

fn parse_iso_epoch(raw: &str) -> Option<f64> {
    let s = raw.trim();
    if s.len() < 19 {
        return None;
    }
    let b = s.as_bytes();
    if b[4] != b'-' || b[7] != b'-' || (b[10] != b'T' && b[10] != b' ') || b[13] != b':' || b[16] != b':' {
        return None;
    }
    let year: i64 = s.get(0..4)?.parse().ok()?;
    let month: u32 = s.get(5..7)?.parse().ok()?;
    let day: u32 = s.get(8..10)?.parse().ok()?;
    let hour: i64 = s.get(11..13)?.parse().ok()?;
    let min: i64 = s.get(14..16)?.parse().ok()?;
    let sec: i64 = s.get(17..19)?.parse().ok()?;
    if !(1..=12).contains(&month) || !(1..=31).contains(&day) || hour > 23 || min > 59 || sec > 60 {
        return None;
    }

    let mut idx = 19usize;
    let mut frac = 0.0f64;
    if idx < b.len() && b[idx] == b'.' {
        idx += 1;
        let start = idx;
        while idx < b.len() && b[idx].is_ascii_digit() {
            idx += 1;
        }
        if idx > start {
            let mut scale = 0.1f64;
            for &ch in &b[start..idx] {
                frac += ((ch - b'0') as f64) * scale;
                scale *= 0.1;
            }
        }
    }

    let mut offset_sec: i64 = 0;
    if idx < b.len() {
        if b[idx] == b'Z' || b[idx] == b'z' {
            offset_sec = 0;
        } else if (b[idx] == b'+' || b[idx] == b'-') && idx + 5 < b.len() {
            let sign = if b[idx] == b'+' { 1 } else { -1 };
            let oh: i64 = s.get(idx + 1..idx + 3)?.parse().ok()?;
            let om_start = if b.get(idx + 3) == Some(&b':') {
                idx + 4
            } else {
                idx + 3
            };
            let om: i64 = s.get(om_start..om_start + 2)?.parse().ok()?;
            offset_sec = sign * (oh * 3600 + om * 60);
        }
    }

    let days = days_from_civil(year, month, day);
    let secs = days * 86_400 + hour * 3_600 + min * 60 + sec - offset_sec;
    Some(secs as f64 + frac)
}

fn find_uuid(s: &str) -> Option<String> {
    let b = s.as_bytes();
    if b.len() < 36 {
        return None;
    }
    let is_hex = |c: u8| c.is_ascii_hexdigit();
    for i in 0..=b.len() - 36 {
        let seg = &b[i..i + 36];
        if seg[8] != b'-' || seg[13] != b'-' || seg[18] != b'-' || seg[23] != b'-' {
            continue;
        }
        let ok = seg[0..8].iter().all(|&c| is_hex(c))
            && seg[9..13].iter().all(|&c| is_hex(c))
            && seg[14..18].iter().all(|&c| is_hex(c))
            && seg[19..23].iter().all(|&c| is_hex(c))
            && seg[24..36].iter().all(|&c| is_hex(c));
        if ok {
            return Some(s[i..i + 36].to_string());
        }
    }
    None
}

fn find_ci(haystack: &str, needle_lower: &str) -> Option<usize> {
    let h_low = haystack.to_ascii_lowercase();
    h_low.find(needle_lower)
}

fn strip_xml_blocks(input: &str) -> String {
    let mut s = input.to_string();
    for tag in ["additional_metadata", "user_settings_change", "system_message"] {
        let open_pat = format!("<{tag}>");
        let close_pat = format!("</{tag}>");
        loop {
            let Some(start) = find_ci(&s, &open_pat) else {
                break;
            };
            let rest = &s[start + open_pat.len()..];
            let Some(rel_end) = find_ci(rest, &close_pat) else {
                break;
            };
            let end = start + open_pat.len() + rel_end + close_pat.len();
            s.replace_range(start..end, " ");
        }
    }
    s
}

fn strip_attached_screenshot(input: &str) -> String {
    let mut s = input.to_string();
    const PAT: &str = "[Attached screenshot file:";
    while let Some(start) = s.find(PAT) {
        if let Some(rel_end) = s[start..].find(']') {
            s.replace_range(start..start + rel_end + 1, " ");
        } else {
            break;
        }
    }
    s
}

fn truncate_chars(s: &str, max_chars: usize) -> String {
    let count = s.chars().count();
    if count <= max_chars {
        return s.to_string();
    }
    let prefix: String = s.chars().take(max_chars.saturating_sub(1)).collect();
    format!("{}…", prefix.trim_end())
}

fn collapse_ws(s: &str) -> String {
    s.split_whitespace().collect::<Vec<_>>().join(" ")
}

fn extract_user_task_summary(raw_content: &str) -> String {
    let body = if let Some(start) = find_ci(raw_content, "<user_request>") {
        let after = &raw_content[start + "<user_request>".len()..];
        if let Some(end) = find_ci(after, "</user_request>") {
            after[..end].trim().to_string()
        } else {
            strip_xml_blocks(raw_content)
        }
    } else {
        strip_xml_blocks(raw_content)
    };
    let no_shot = strip_attached_screenshot(&body);
    let cleaned = collapse_ws(&no_shot);
    truncate_chars(&cleaned, 160)
}

fn compact_model_name(raw: &str) -> String {
    let mut s = raw.trim().to_string();
    if s.is_empty() {
        return String::new();
    }
    if let Some(rest) = s.strip_prefix("models/") {
        s = rest.to_string();
    }
    let low = s.to_ascii_lowercase();
    if low.starts_with("gemini-4-") {
        s = s[9..].to_string();
    } else if low.starts_with("gemini-") {
        s = format!("Gemini {}", &s[7..]);
    }
    let replaced = s.replace('_', "-");
    replaced
        .split('-')
        .filter(|p| !p.is_empty())
        .map(|p| {
            let mut ch = p.chars();
            match ch.next() {
                None => String::new(),
                Some(first) => {
                    let up: String = first.to_uppercase().collect();
                    let rest: String = ch.as_str().to_lowercase();
                    format!("{up}{rest}")
                }
            }
        })
        .collect::<Vec<_>>()
        .join(" ")
}

fn read_tail_lines(path: &Path, max_bytes: u64) -> Vec<String> {
    let Ok(mut fh) = File::open(path) else {
        return Vec::new();
    };
    let Ok(meta) = fh.metadata() else {
        return Vec::new();
    };
    let size = meta.len();
    let mut buf = Vec::new();
    if size > max_bytes {
        if fh.seek(SeekFrom::Start(size - max_bytes)).is_err() {
            return Vec::new();
        }
        if fh.read_to_end(&mut buf).is_err() {
            return Vec::new();
        }
        if let Some(nl) = buf.iter().position(|&b| b == b'\n') {
            buf.drain(..=nl);
        }
    } else if fh.read_to_end(&mut buf).is_err() {
        return Vec::new();
    }
    String::from_utf8_lossy(&buf)
        .lines()
        .map(ToString::to_string)
        .collect()
}

fn find_turn_start_epoch(path: &Path, tail_objs: &[Value], fallback_epoch: f64) -> f64 {
    for obj in tail_objs.iter().rev() {
        if obj.get("type").and_then(Value::as_str) == Some("USER_INPUT") {
            if let Some(ts) = obj
                .get("created_at")
                .and_then(Value::as_str)
                .and_then(parse_iso_epoch)
            {
                return ts;
            }
        }
    }
    for line in read_tail_lines(path, TURN_START_TAIL_BYTES).into_iter().rev() {
        if line.contains("\"USER_INPUT\"") {
            if let Ok(obj) = serde_json::from_str::<Value>(&line) {
                if obj.get("type").and_then(Value::as_str) == Some("USER_INPUT") {
                    if let Some(ts) = obj
                        .get("created_at")
                        .and_then(Value::as_str)
                        .and_then(parse_iso_epoch)
                    {
                        return ts;
                    }
                }
            }
        }
    }
    if let Some(first) = tail_objs.first() {
        if let Some(ts) = first
            .get("created_at")
            .and_then(Value::as_str)
            .and_then(parse_iso_epoch)
        {
            return ts;
        }
    }
    fallback_epoch
}

fn basename_str(s: &str) -> &str {
    s.rsplit('/').next().unwrap_or(s)
}

fn clean_arg(args: &serde_json::Map<String, Value>, key: &str) -> String {
    let raw = match args.get(key) {
        Some(Value::String(s)) => s.trim().to_string(),
        Some(other) if !other.is_null() => other.to_string().trim().to_string(),
        _ => return String::new(),
    };
    let unquoted = if raw.len() >= 2
        && ((raw.starts_with('"') && raw.ends_with('"'))
            || (raw.starts_with('\'') && raw.ends_with('\'')))
    {
        raw[1..raw.len() - 1].trim()
    } else {
        raw.as_str()
    };
    unquoted.trim_matches('"').to_string()
}

fn parse_tc_args(tc: &Value) -> serde_json::Map<String, Value> {
    match tc.get("args") {
        Some(Value::Object(map)) => map.clone(),
        Some(Value::String(s)) => serde_json::from_str::<Value>(s)
            .ok()
            .and_then(|v| v.as_object().cloned())
            .unwrap_or_default(),
        _ => serde_json::Map::new(),
    }
}

fn summarize_tool_call(tc: &Value) -> (&'static str, String) {
    let name = tc
        .get("name")
        .or_else(|| tc.get("tool_name"))
        .and_then(Value::as_str)
        .unwrap_or("")
        .trim();
    let args = parse_tc_args(tc);

    match name {
        "run_command" => {
            let summary = clean_arg(&args, "toolSummary");
            let raw_cmd = clean_arg(&args, "CommandLine");
            let cmd = raw_cmd.lines().next().unwrap_or("").trim();
            let label = if !summary.is_empty() {
                summary
            } else if !cmd.is_empty() {
                truncate_chars(cmd, 49)
            } else {
                "shell command".to_string()
            };
            ("command", format!("Running: {label}"))
        }
        "edit_file" | "write_file" => {
            let path = clean_arg(&args, "Path");
            let target = basename_str(&path);
            let target = if target.is_empty() { "file" } else { target };
            let verb = if name == "write_file" {
                "Writing"
            } else {
                "Editing"
            };
            ("editing", format!("{verb} {target}"))
        }
        "read_file" => {
            let path = clean_arg(&args, "Path");
            let target = basename_str(&path);
            let target = if target.is_empty() { "file" } else { target };
            ("reading", format!("Reading {target}"))
        }
        "invoke_subagent" => {
            let role = clean_arg(&args, "Role");
            let role = if role.is_empty() {
                "subagent"
            } else {
                role.as_str()
            };
            ("subagent", format!("Subagent: {role}"))
        }
        "search_web" => {
            let q = clean_arg(&args, "query");
            if !q.is_empty() {
                let short: String = q.chars().take(36).collect();
                ("searching", format!("Searching: {short}"))
            } else {
                ("searching", "Web search".to_string())
            }
        }
        "update_steps" => ("planning", "Updating checklist".to_string()),
        "" => ("thinking", "Thinking…".to_string()),
        other => {
            let clean = other.replace("mcp_", "").replace('_', " ");
            let short: String = clean.chars().take(38).collect();
            ("tool", format!("Tool: {short}"))
        }
    }
}

fn analyze_brain_transcript(
    state: &mut CollectorState,
    conv_id: &str,
    transcript_path: &Path,
    now_epoch: f64,
    has_live_owner: bool,
) -> Option<Value> {
    let meta = fs::metadata(transcript_path).ok()?;
    let mtime = mtime_epoch_f64(&meta);
    let mtime_age = (now_epoch - mtime).max(0.0);
    let cur_mtime_ns = mtime_ns(&meta);
    let cur_size = meta.len();

    let tr_key = transcript_path.to_string_lossy().to_string();
    let (objs, cached_turn_start) = match state.transcript_cache.get(&tr_key) {
        Some(c) if c.mtime_ns == cur_mtime_ns && c.size == cur_size => {
            (c.objs.clone(), c.turn_started_at)
        }
        _ => {
            let lines = read_tail_lines(transcript_path, TAIL_BYTES);
            if lines.is_empty() {
                return None;
            }
            let mut parsed = Vec::with_capacity(lines.len());
            for ln in lines {
                if let Ok(v) = serde_json::from_str::<Value>(&ln) {
                    if v.is_object() {
                        parsed.push(v);
                    }
                }
            }
            if parsed.is_empty() {
                return None;
            }
            state.transcript_cache.insert(
                tr_key.clone(),
                CachedTranscript {
                    mtime_ns: cur_mtime_ns,
                    size: cur_size,
                    objs: parsed.clone(),
                    turn_started_at: None,
                },
            );
            (parsed, None)
        }
    };

    let last = objs.last()?;
    let last_type = last.get("type").and_then(Value::as_str).unwrap_or("");
    let last_status = last.get("status").and_then(Value::as_str).unwrap_or("");
    let last_tcs: Vec<&Value> = last
        .get("tool_calls")
        .and_then(Value::as_array)
        .map(|arr| arr.iter().filter(|v| v.is_object()).collect())
        .unwrap_or_default();

    let mut turn_start_idx = 0usize;
    for (idx, obj) in objs.iter().enumerate().rev() {
        if obj.get("type").and_then(Value::as_str) == Some("USER_INPUT") {
            turn_start_idx = idx;
            break;
        }
    }
    let turn_objs = &objs[turn_start_idx..];

    let turn_started_at = if let Some(ts) = cached_turn_start {
        ts
    } else {
        let ts = find_turn_start_epoch(transcript_path, &objs, mtime);
        if let Some(entry) = state.transcript_cache.get_mut(&tr_key) {
            entry.turn_started_at = Some(ts);
        }
        ts
    };

    let mut model_label = String::new();
    for o in objs.iter().rev() {
        if let Some(m) = o.get("model").and_then(Value::as_str) {
            if !m.is_empty() {
                model_label = compact_model_name(m);
                break;
            }
        }
    }

    let mut task_summary = String::new();
    for o in turn_objs.iter().rev() {
        if o.get("type").and_then(Value::as_str) == Some("USER_INPUT") {
            if let Some(content) = o.get("content").and_then(Value::as_str) {
                task_summary = extract_user_task_summary(content);
                if !task_summary.is_empty() {
                    break;
                }
            }
        }
    }
    if task_summary.is_empty() {
        for o in objs.iter().rev() {
            if o.get("type").and_then(Value::as_str) == Some("USER_INPUT") {
                if let Some(content) = o.get("content").and_then(Value::as_str) {
                    task_summary = extract_user_task_summary(content);
                    if !task_summary.is_empty() {
                        break;
                    }
                }
            }
        }
    }

    let is_finished_turn =
        last_type == "PLANNER_RESPONSE" && last_tcs.is_empty() && last_status == "DONE";
    let is_canceled = last_status == "CANCELED";

    if !has_live_owner && (is_finished_turn || is_canceled || mtime_age > 120.0) {
        return None;
    }

    let agent_state = if !is_finished_turn && !is_canceled && mtime_age < 1200.0 {
        "working"
    } else {
        "waiting"
    };

    let mut latest_steps: Option<Vec<Value>> = None;
    'steps_search: for o in turn_objs.iter().rev() {
        if let Some(tcs) = o.get("tool_calls").and_then(Value::as_array) {
            for tc in tcs.iter().rev() {
                if tc.get("name").and_then(Value::as_str) == Some("update_steps") {
                    let args = parse_tc_args(tc);
                    let raw_steps = match args.get("steps") {
                        Some(Value::Array(arr)) => Some(arr.clone()),
                        Some(Value::String(s)) => serde_json::from_str::<Value>(s)
                            .ok()
                            .and_then(|v| v.as_array().cloned()),
                        _ => None,
                    };
                    if let Some(arr) = raw_steps {
                        let filtered: Vec<Value> =
                            arr.into_iter().filter(|v| v.is_object()).collect();
                        if !filtered.is_empty() {
                            latest_steps = Some(filtered);
                            break 'steps_search;
                        }
                    }
                }
            }
        }
    }

    let mut tools_used_in_turn: Vec<String> = Vec::new();
    let mut commands_in_turn: Vec<String> = Vec::new();
    let mut verbose_log: Vec<String> = Vec::new();

    let push_verbose = |log: &mut Vec<String>, entry: String| {
        let txt = collapse_ws(&entry);
        if !txt.is_empty() && log.last().map(String::as_str) != Some(txt.as_str()) {
            log.push(txt);
        }
    };

    for o in turn_objs {
        let otype = o.get("type").and_then(Value::as_str).unwrap_or("");
        if otype == "PLANNER_RESPONSE" {
            if let Some(thought) = o.get("thinking").and_then(Value::as_str) {
                let first_line = thought.trim().lines().next().unwrap_or("").trim();
                if !first_line.is_empty() {
                    let clipped = truncate_chars(first_line, 125);
                    push_verbose(&mut verbose_log, format!("💭 {clipped}"));
                }
            }
        }
        let has_tcs = o
            .get("tool_calls")
            .and_then(Value::as_array)
            .map(|a| !a.is_empty())
            .unwrap_or(false);
        if let Some(tcs) = o.get("tool_calls").and_then(Value::as_array) {
            for tc in tcs {
                if !tc.is_object() {
                    continue;
                }
                let tname = tc.get("name").and_then(Value::as_str).unwrap_or("");
                if !tname.is_empty() {
                    tools_used_in_turn.push(tname.to_string());
                }
                if tname == "run_command" {
                    let args = parse_tc_args(tc);
                    let sum = args.get("toolSummary").and_then(Value::as_str).unwrap_or("");
                    let cmd = args.get("CommandLine").and_then(Value::as_str).unwrap_or("");
                    commands_in_turn.push(format!("{} {}", sum, cmd).to_lowercase());
                }
                if !tname.is_empty() && tname != "update_steps" {
                    let (kind, detail) = summarize_tool_call(tc);
                    let prefix = match kind {
                        "command" => "⚡",
                        "editing" => "✏️",
                        "reading" => "📖",
                        "subagent" => "🤖",
                        "searching" => "🔍",
                        "planning" => "📋",
                        _ => "🔧",
                    };
                    push_verbose(&mut verbose_log, format!("{prefix} {detail}"));
                }
            }
        }
        if otype == "PLANNER_RESPONSE" && !has_tcs {
            let final_txt = o
                .get("response")
                .or_else(|| o.get("content"))
                .and_then(Value::as_str)
                .unwrap_or("")
                .trim();
            if let Some(first_final) = final_txt.lines().next() {
                let first_final = first_final.trim();
                if !first_final.is_empty() {
                    let clipped = truncate_chars(first_final, 135);
                    push_verbose(&mut verbose_log, format!("✓ {clipped}"));
                }
            }
        }
    }

    if verbose_log.len() > 14 {
        let start = verbose_log.len() - 14;
        verbose_log.drain(..start);
    }

    let mut clean_steps: Vec<Value> = Vec::new();
    if let Some(ref steps) = latest_steps {
        for s in steps.iter().take(10) {
            let title = s.get("title").and_then(Value::as_str).unwrap_or("").trim();
            if !title.is_empty() {
                let st = s
                    .get("status")
                    .and_then(Value::as_str)
                    .unwrap_or("pending")
                    .trim();
                clean_steps.push(json!({ "status": st, "title": title }));
            }
        }
    }

    let progress: f64;
    let mut step_text = String::new();
    let mut step_title = String::new();
    let mut nearly_finished = false;
    let stage_label: String;

    if let Some(ref steps) = latest_steps {
        let total = steps.len();
        let done = steps
            .iter()
            .filter(|s| {
                matches!(
                    s.get("status").and_then(Value::as_str),
                    Some("done") | Some("skipped")
                )
            })
            .count();
        let in_prog: Vec<&Value> = steps
            .iter()
            .filter(|s| s.get("status").and_then(Value::as_str) == Some("in_progress"))
            .collect();
        step_text = format!("{done}/{total}");
        if let Some(ip) = in_prog.first() {
            step_title = ip
                .get("title")
                .and_then(Value::as_str)
                .unwrap_or("")
                .trim()
                .to_string();
        } else if done >= total && total > 0 {
            step_title = steps
                .last()
                .and_then(|s| s.get("title"))
                .and_then(Value::as_str)
                .unwrap_or("")
                .trim()
                .to_string();
        }

        if agent_state == "working" {
            let active_bonus = if done < total { 1 } else { 0 }.max(in_prog.len()) as f64;
            let raw_frac = (done as f64 + 0.55 * active_bonus) / (total.max(1) as f64);
            progress = round2(raw_frac.clamp(0.08, 0.96));
            let title_low = step_title.to_lowercase();
            nearly_finished = (total >= 2 && done >= total - 1)
                || progress >= 0.75
                || FINAL_STAGE_WORDS.iter().any(|w| title_low.contains(w));
            stage_label = if !step_title.is_empty() {
                step_title.clone()
            } else {
                format!("Step {} of {}", total.min(done + 1), total)
            };
        } else {
            progress = if !is_canceled {
                1.0
            } else {
                round2(done as f64 / total.max(1) as f64)
            };
            stage_label = if is_canceled {
                "Canceled".to_string()
            } else {
                "Completed".to_string()
            };
        }
    } else if agent_state == "working" {
        let has_edits = tools_used_in_turn
            .iter()
            .any(|t| t == "edit_file" || t == "write_file");
        let last_two_cmds = if commands_in_turn.len() > 2 {
            &commands_in_turn[commands_in_turn.len() - 2..]
        } else {
            &commands_in_turn[..]
        };
        let has_push = last_two_cmds
            .iter()
            .any(|c| PUSH_CMD_WORDS.iter().any(|w| c.contains(w)));
        let has_tests = last_two_cmds
            .iter()
            .any(|c| TEST_CMD_WORDS.iter().any(|w| c.contains(w)));
        let tcount = tools_used_in_turn.len() as f64;
        if has_push {
            progress = 0.90;
            nearly_finished = true;
            stage_label = "Wrapping up & pushing".to_string();
        } else if has_edits && has_tests {
            progress = 0.82;
            nearly_finished = true;
            stage_label = "Verifying tests".to_string();
        } else if has_edits {
            progress = round2((0.48 + 0.03 * tcount).min(0.74));
            stage_label = "Editing & building".to_string();
        } else if tcount >= 3.0 {
            progress = round2((0.24 + 0.035 * tcount).min(0.46));
            stage_label = "Analyzing workspace".to_string();
        } else if tcount >= 1.0 {
            progress = round2((0.14 + 0.04 * tcount).min(0.26));
            stage_label = "Inspecting context".to_string();
        } else {
            progress = 0.12;
            stage_label = "Starting task".to_string();
        }
    } else {
        progress = if is_canceled { 0.0 } else { 1.0 };
        stage_label = if is_canceled {
            "Canceled".to_string()
        } else {
            "Idle · Ready".to_string()
        };
    }

    let (activity_kind, status_detail) = if agent_state == "working" {
        let meaningful: Vec<&&Value> = last_tcs
            .iter()
            .filter(|tc| tc.get("name").and_then(Value::as_str) != Some("update_steps"))
            .collect();
        if last_type == "PLANNER_RESPONSE" && !meaningful.is_empty() {
            summarize_tool_call(meaningful[meaningful.len() - 1])
        } else if last_type == "PLANNER_RESPONSE" && !last_tcs.is_empty() {
            (
                "planning",
                if !step_title.is_empty() {
                    format!("Working: {step_title}")
                } else {
                    "Planning steps…".to_string()
                },
            )
        } else {
            (
                "thinking",
                if !step_title.is_empty() {
                    format!("Thinking · {step_title}")
                } else {
                    "Thinking…".to_string()
                },
            )
        }
    } else {
        (
            "idle",
            if is_canceled {
                "Canceled".to_string()
            } else {
                "Waiting for prompt".to_string()
            },
        )
    };

    let turn_elapsed = if agent_state == "working" {
        (now_epoch - turn_started_at).max(0.0) as i64
    } else {
        0
    };
    let short_id: String = conv_id.chars().take(8).collect();

    Some(json!({
        "convId": conv_id,
        "shortId": short_id,
        "model": model_label,
        "state": agent_state,
        "activityKind": activity_kind,
        "statusText": status_detail,
        "stageLabel": stage_label,
        "stepText": step_text,
        "progress": progress,
        "nearlyFinished": agent_state == "working" && nearly_finished,
        "turnStartedAt": if agent_state == "working" { turn_started_at as i64 } else { 0 },
        "turnElapsedSec": turn_elapsed,
        "lastUpdateAgeSec": mtime_age.max(0.0) as i64,
        "taskSummary": task_summary,
        "toolCount": tools_used_in_turn.len(),
        "steps": clean_steps,
        "verboseLog": verbose_log,
    }))
}

fn detect_cli_provider(exe_name: &str, args: &[String]) -> Option<&'static str> {
    match exe_name {
        "claude" => return Some("Claude Code"),
        "codex" => return Some("Codex"),
        "hermes" => return Some("Hermes"),
        "gemini" => return Some("Gemini CLI"),
        "opencode" => return Some("OpenCode"),
        "aider" => return Some("Aider"),
        _ => {}
    }
    let script = args.get(1).map(String::as_str).unwrap_or("");
    if exe_name.starts_with("python") {
        let base = basename_str(script);
        if script.ends_with("/hermes_cli/main.py") || base == "hermes" {
            return Some("Hermes");
        }
        if base == "aider" || (script == "-m" && args.get(2).map(String::as_str) == Some("aider")) {
            return Some("Aider");
        }
    }
    if exe_name == "node" {
        for (marker, label) in [
            ("/@openai/codex/", "Codex"),
            ("/@anthropic-ai/claude-code/", "Claude Code"),
            ("/@google/gemini-cli/", "Gemini CLI"),
            ("/opencode-ai/", "OpenCode"),
        ] {
            if script.contains(marker) {
                return Some(label);
            }
        }
    }
    None
}

fn extract_test_target(cmdline: &str) -> Option<&str> {
    for tok in cmdline.split_whitespace() {
        let base = basename_str(tok);
        if base.ends_with("_test.py") || (base.starts_with("test_") && base.ends_with(".py")) {
            return Some(base);
        }
    }
    None
}

fn extract_py_basename(cmdline: &str) -> Option<&str> {
    for tok in cmdline.split_whitespace() {
        let base = basename_str(tok);
        if base.ends_with(".py") {
            return Some(base);
        }
    }
    None
}

fn classify_child_command(
    comm: &str,
    cmdline: &str,
    cpu_pct: f64,
    parent_nearly_done: bool,
) -> Option<(String, String, bool)> {
    let low = cmdline.to_lowercase();
    if (low.contains("launch_mcp.mjs") || low.contains("gemcad_mcp") || low.contains("jev --mcp"))
        && cpu_pct < 1.0
    {
        return None;
    }
    if low.contains("agent_process_telemetry.py") || low.contains("agent-telemetry") {
        return None;
    }
    if PUSH_CMD_WORDS.iter().any(|w| low.contains(w)) {
        return Some((
            "git / deploy".to_string(),
            "Wrapping up & pushing".to_string(),
            true,
        ));
    }
    if TEST_CMD_WORDS.iter().any(|w| low.contains(w)) {
        let detail = if let Some(m) = extract_test_target(cmdline) {
            format!("Testing {m}")
        } else {
            "Running test suite".to_string()
        };
        let name = if low.contains("pytest") {
            "pytest".to_string()
        } else {
            comm.to_string()
        };
        return Some((name, detail, true));
    }
    if BUILD_CMD_WORDS.iter().any(|w| low.contains(w)) {
        return Some((
            comm.to_string(),
            "Compiling / building".to_string(),
            parent_nearly_done,
        ));
    }
    if low.contains("quickshell") || comm == "qs" {
        return Some((
            "quickshell".to_string(),
            "UI verification / IPC".to_string(),
            parent_nearly_done,
        ));
    }
    if low.contains("agenkit") {
        return Some((
            "agenkit".to_string(),
            "Indexing codebase memory".to_string(),
            parent_nearly_done,
        ));
    }
    if comm.starts_with("python") {
        let label = extract_py_basename(cmdline)
            .unwrap_or("python3 script")
            .to_string();
        return Some((label, "Executing script".to_string(), parent_nearly_done));
    }
    if matches!(
        comm,
        "git" | "rg" | "grep" | "find" | "curl" | "ffmpeg" | "node" | "cargo" | "rustc" | "pacman"
    ) {
        return Some((
            comm.to_string(),
            format!("Running {comm}"),
            parent_nearly_done,
        ));
    }
    None
}

fn load_cpu_cache(path: &Path) -> (f64, HashMap<String, u64>) {
    let Ok(raw) = fs::read_to_string(path) else {
        return (0.0, HashMap::new());
    };
    let Ok(parsed) = serde_json::from_str::<CpuCacheFile>(&raw) else {
        return (0.0, HashMap::new());
    };
    (parsed.ts, parsed.procs)
}

fn save_cpu_cache(path: &Path, ts: f64, procs: &HashMap<String, u64>) {
    if let Some(parent) = path.parent() {
        let _ = fs::create_dir_all(parent);
    }
    let tmp = path.with_extension("tmp");
    let data = CpuCacheFile {
        ts,
        procs: procs.clone(),
    };
    if let Ok(json_bytes) = serde_json::to_vec(&data) {
        use std::os::unix::fs::OpenOptionsExt;
        if let Ok(mut f) = fs::OpenOptions::new()
            .write(true)
            .create(true)
            .truncate(true)
            .mode(0o600)
            .open(&tmp)
        {
            if f.write_all(&json_bytes).is_ok() {
                let _ = fs::rename(&tmp, path);
            }
        }
    }
}

fn is_spawned_by_live(ancestors: &[i32], live_pids: &HashSet<i32>) -> bool {
    !live_pids.is_empty() && ancestors.iter().any(|pid| live_pids.contains(pid))
}

fn collect(state: &mut CollectorState, use_disk_cache: bool) -> Value {
    let now_mono = now_epoch_f64();
    let uptime_sec: f64 = fs::read_to_string("/proc/uptime")
        .ok()
        .and_then(|s| s.split_whitespace().next()?.parse().ok())
        .unwrap_or(0.0);

    let runtime_dir = std::env::var_os("XDG_RUNTIME_DIR")
        .map(PathBuf::from)
        .unwrap_or_else(|| PathBuf::from(format!("/tmp/ii-runtime-{}", state.uid)));
    let cache_path = runtime_dir.join("ii-agent-process-telemetry.json");

    let (prev_ts, prev_cpu) = if use_disk_cache {
        load_cpu_cache(&cache_path)
    } else {
        (state.mem_cpu_ts, state.mem_cpu.clone())
    };
    let dt = if prev_ts > 0.0 {
        (now_mono - prev_ts).max(0.25)
    } else {
        0.0
    };

    let mut procs: BTreeMap<i32, ProcInfo> = BTreeMap::new();
    let mut new_cpu: HashMap<String, u64> = HashMap::new();
    let mut seen_static_keys: HashSet<(i32, u64)> = HashSet::new();
    let mut live_pids: HashSet<i32> = HashSet::new();

    if let Ok(entries) = fs::read_dir("/proc") {
        for entry in entries.flatten() {
            let fname = entry.file_name();
            let Some(name_str) = fname.to_str() else {
                continue;
            };
            if !name_str.bytes().all(|b| b.is_ascii_digit()) {
                continue;
            }
            let Ok(pid) = name_str.parse::<i32>() else {
                continue;
            };
            live_pids.insert(pid);
            if pid == state.self_pid {
                continue;
            }
            if !use_disk_cache && state.other_uid_pids.contains(&pid) {
                continue;
            }
            let pdir = entry.path();
            let Ok(meta) = fs::metadata(&pdir) else {
                continue;
            };
            if meta.uid() != state.uid {
                if !use_disk_cache {
                    state.other_uid_pids.insert(pid);
                }
                continue;
            }
            let Ok(stat_raw) = fs::read_to_string(pdir.join("stat")) else {
                continue;
            };
            let (Some(lparen), Some(rparen)) = (stat_raw.find('('), stat_raw.rfind(')')) else {
                continue;
            };
            if rparen <= lparen || rparen + 2 >= stat_raw.len() {
                continue;
            }
            let comm = stat_raw[lparen + 1..rparen].to_string();
            let fields: Vec<&str> = stat_raw[rparen + 2..].split_whitespace().collect();
            if fields.len() < 20 {
                continue;
            }
            let pstate = fields[0].chars().next().unwrap_or('S');
            if pstate == 'Z' || pstate == 'X' {
                continue;
            }
            let ppid: i32 = fields[1].parse().unwrap_or(0);
            let utime: u64 = fields[11].parse().unwrap_or(0);
            let stime: u64 = fields[12].parse().unwrap_or(0);
            let start_ticks: u64 = fields[19].parse().unwrap_or(0);
            let rss_pages: u64 = fields.get(21).and_then(|s| s.parse().ok()).unwrap_or(0);

            let total_ticks = utime.saturating_add(stime);
            let key = format!("{pid}:{start_ticks}");
            new_cpu.insert(key.clone(), total_ticks);
            let cpu_pct = if dt > 0.0 {
                if let Some(&prev_ticks) = prev_cpu.get(&key) {
                    let delta = total_ticks.saturating_sub(prev_ticks) as f64;
                    round1((delta / state.clk_tck / dt) * 100.0)
                } else {
                    0.0
                }
            } else {
                0.0
            };

            let elapsed_sec = if uptime_sec > 0.0 {
                (uptime_sec - (start_ticks as f64 / state.clk_tck)).max(0.0) as i64
            } else {
                0
            };
            let started_at = now_mono as i64 - elapsed_sec;
            let mem_mb = round1((rss_pages * state.page_size) as f64 / (1024.0 * 1024.0));

            let static_key = (pid, start_ticks);
            seen_static_keys.insert(static_key);
            let static_info = if !use_disk_cache {
                state.static_proc_cache.get(&static_key).cloned()
            } else {
                None
            };
            let info_static = static_info.unwrap_or_else(|| {
                let args: Vec<String> = fs::read(pdir.join("cmdline"))
                    .map(|raw| {
                        raw.split(|&b| b == 0)
                            .filter(|s| !s.is_empty())
                            .map(|s| String::from_utf8_lossy(s).to_string())
                            .collect()
                    })
                    .unwrap_or_default();
                let cmdline = args.join(" ").trim().to_string();
                let exe = fs::read_link(pdir.join("exe"))
                    .ok()
                    .and_then(|p| p.file_name().map(|n| n.to_string_lossy().to_string()))
                    .unwrap_or_else(|| comm.clone());
                let st = StaticProcInfo { args, cmdline, exe };
                if !use_disk_cache {
                    state.static_proc_cache.insert(static_key, st.clone());
                }
                st
            });

            procs.insert(
                pid,
                ProcInfo {
                    pid,
                    ppid,
                    comm,
                    exe: info_static.exe,
                    args: info_static.args,
                    cmdline: info_static.cmdline,
                    state: pstate,
                    cpu_pct,
                    mem_mb,
                    elapsed_sec,
                    started_at,
                },
            );
        }
    }

    if use_disk_cache {
        save_cpu_cache(&cache_path, now_mono, &new_cpu);
    } else {
        state.mem_cpu_ts = now_mono;
        state.mem_cpu = new_cpu;
        state.other_uid_pids.retain(|pid| live_pids.contains(pid));
        state
            .static_proc_cache
            .retain(|k, _| seen_static_keys.contains(k));
        if state.transcript_cache.len() > 64 {
            let excess = state.transcript_cache.len() - 32;
            let keys: Vec<String> = state.transcript_cache.keys().take(excess).cloned().collect();
            for k in keys {
                state.transcript_cache.remove(&k);
            }
        }
    }

    let ancestors_of = |pid: i32| -> Vec<i32> {
        let mut chain = vec![pid];
        let mut cur = procs.get(&pid).map(|p| p.ppid).unwrap_or(0);
        for _ in 0..24 {
            if cur == 0 || chain.contains(&cur) {
                break;
            }
            chain.push(cur);
            let Some(p) = procs.get(&cur) else {
                break;
            };
            cur = p.ppid;
        }
        chain
    };

    let mut children_map: HashMap<i32, Vec<i32>> = HashMap::new();
    for p in procs.values() {
        children_map.entry(p.ppid).or_default().push(p.pid);
    }

    let descendants_of = |root_pid: i32| -> Vec<i32> {
        let mut out = Vec::new();
        let mut stack = children_map.get(&root_pid).cloned().unwrap_or_default();
        let mut seen = HashSet::new();
        seen.insert(root_pid);
        while let Some(c) = stack.pop() {
            if !seen.insert(c) {
                continue;
            }
            out.push(c);
            if let Some(ch) = children_map.get(&c) {
                stack.extend(ch.iter().copied());
            }
        }
        out
    };

    let live_daemon_pids: HashSet<i32> = procs
        .values()
        .filter(|p| p.cmdline.contains("quick_agent_gemini_live.py"))
        .map(|p| p.pid)
        .collect();

    let home = std::env::var_os("HOME")
        .map(PathBuf::from)
        .unwrap_or_else(|| PathBuf::from("/tmp"));
    let cli_brain_dir = home.join(".gemini/antigravity-cli/brain");
    let ide_brain_dir = home.join(".gemini/antigravity/brain");

    let mut agents: Vec<Value> = Vec::new();
    let mut claimed_convs: HashSet<String> = HashSet::new();
    let mut agent_root_meta: HashMap<i32, (String, bool)> = HashMap::new();

    // Snapshot keys to avoid borrowing `procs` while mutating `state`
    let pid_list: Vec<i32> = procs.keys().copied().collect();
    for pid in pid_list {
        let Some(info) = procs.get(&pid) else {
            continue;
        };
        let exe = info.exe.as_str();
        let cmd = info.cmdline.as_str();

        // A) Antigravity CLI (`agy`)
        if exe == "agy" {
            let mut conv_id = String::new();
            let pdir_fd = PathBuf::from(format!("/proc/{pid}/fd"));
            if let Ok(fds) = fs::read_dir(&pdir_fd) {
                for fd in fds.flatten() {
                    let Ok(target) = fs::read_link(fd.path()) else {
                        continue;
                    };
                    let target_s = target.to_string_lossy();
                    if target_s.contains("/presence/") && target_s.ends_with(".lock") {
                        if let Some(id) = find_uuid(basename_str(&target_s)) {
                            conv_id = id;
                            break;
                        }
                    } else if conv_id.is_empty()
                        && target_s.contains("/conversations/")
                        && target_s.contains(".db")
                    {
                        if let Some(id) = find_uuid(basename_str(&target_s)) {
                            conv_id = id;
                        }
                    }
                }
            }

            let meta = if !conv_id.is_empty() {
                claimed_convs.insert(conv_id.clone());
                let tr_path = cli_brain_dir
                    .join(&conv_id)
                    .join(".system_generated/logs/transcript.jsonl");
                if tr_path.exists() {
                    analyze_brain_transcript(state, &conv_id, &tr_path, now_mono, true)
                } else {
                    None
                }
            } else {
                None
            };

            let ancs = ancestors_of(pid);
            let from_live = is_spawned_by_live(&ancs, &live_daemon_pids);
            let desc = descendants_of(pid);
            let desc_cpu: f64 = desc
                .iter()
                .filter_map(|d| procs.get(d).map(|p| p.cpu_pct))
                .sum();
            let tree_cpu = round1(info.cpu_pct + desc_cpu);

            let ag_state = meta
                .as_ref()
                .and_then(|m| m.get("state").and_then(Value::as_str))
                .unwrap_or(if tree_cpu >= 0.8 { "working" } else { "waiting" });
            let turn_started = meta
                .as_ref()
                .and_then(|m| m.get("turnStartedAt").and_then(Value::as_i64))
                .unwrap_or(0);
            let started_at = if turn_started > 0 {
                turn_started
            } else {
                info.started_at
            };
            let elapsed = if ag_state == "working" {
                meta.as_ref()
                    .and_then(|m| m.get("turnElapsedSec").and_then(Value::as_i64))
                    .unwrap_or(info.elapsed_sec)
            } else {
                info.elapsed_sec
            };
            let nearly = meta
                .as_ref()
                .and_then(|m| m.get("nearlyFinished").and_then(Value::as_bool))
                .unwrap_or(false);
            let short_prov = if from_live { "Live Agent" } else { "agy" };

            let model = meta
                .as_ref()
                .and_then(|m| m.get("model").and_then(Value::as_str))
                .filter(|s| !s.is_empty())
                .unwrap_or("Gemini");
            let status_text = meta
                .as_ref()
                .and_then(|m| m.get("statusText").and_then(Value::as_str))
                .unwrap_or(if ag_state == "working" {
                    "Working"
                } else {
                    "Waiting for prompt"
                });
            let stage_label = meta
                .as_ref()
                .and_then(|m| m.get("stageLabel").and_then(Value::as_str))
                .unwrap_or("");
            let step_text = meta
                .as_ref()
                .and_then(|m| m.get("stepText").and_then(Value::as_str))
                .unwrap_or("");
            let progress = meta
                .as_ref()
                .and_then(|m| m.get("progress").and_then(Value::as_f64))
                .unwrap_or(if ag_state == "working" { 0.35 } else { 1.0 });
            let task_summary = meta
                .as_ref()
                .and_then(|m| m.get("taskSummary").and_then(Value::as_str))
                .unwrap_or("");
            let tool_count = meta
                .as_ref()
                .and_then(|m| m.get("toolCount").and_then(Value::as_u64))
                .unwrap_or(0);
            let steps = meta
                .as_ref()
                .and_then(|m| m.get("steps"))
                .cloned()
                .unwrap_or_else(|| json!([]));
            let verbose_log = meta
                .as_ref()
                .and_then(|m| m.get("verboseLog"))
                .cloned()
                .unwrap_or_else(|| json!([]));

            agent_root_meta.insert(pid, (short_prov.to_string(), nearly));
            agents.push(json!({
                "id": format!("agy:{pid}"),
                "provider": if from_live { "Live System Agent" } else { "Antigravity CLI" },
                "shortProvider": short_prov,
                "icon": if from_live { "engineering" } else { "auto_awesome" },
                "pid": pid,
                "ancestors": ancs,
                "spawnedByLive": from_live,
                "convId": conv_id,
                "model": model,
                "state": ag_state,
                "statusText": status_text,
                "stageLabel": stage_label,
                "stepText": step_text,
                "progress": progress,
                "nearlyFinished": nearly,
                "startedAt": started_at,
                "elapsedSec": elapsed,
                "sessionStartedAt": info.started_at,
                "sessionElapsedSec": info.elapsed_sec,
                "cpuPct": tree_cpu,
                "taskSummary": task_summary,
                "toolCount": tool_count,
                "steps": steps,
                "verboseLog": verbose_log,
            }));
            continue;
        }

        // B) Skip Live Voice transport processes
        if cmd.contains("quick_agent_gemini_live.py") {
            continue;
        }

        if cmd.contains("quick_agent.py")
            && !cmd.contains("quick_agent_voice.py")
            && !cmd.contains("--list-models")
            && !cmd.contains("--gemini-key-status")
            && !cmd.contains("--state-read")
        {
            let ancs = ancestors_of(pid);
            let from_live = is_spawned_by_live(&ancs, &live_daemon_pids);
            let short_prov = if from_live { "Live Agent" } else { "Sidebar" };
            let nearly = info.elapsed_sec >= 8;
            agent_root_meta.insert(pid, (short_prov.to_string(), nearly));
            agents.push(json!({
                "id": format!("quick-agent:{pid}"),
                "provider": if from_live { "Live System Agent" } else { "Sidebar Agent" },
                "shortProvider": short_prov,
                "icon": if from_live { "engineering" } else { "smart_toy" },
                "pid": pid,
                "ancestors": ancs,
                "spawnedByLive": from_live,
                "convId": "",
                "model": "Auto Router",
                "state": "working",
                "statusText": "Answering sidebar request…",
                "stageLabel": "Generating reply",
                "stepText": "",
                "progress": 0.65,
                "nearlyFinished": nearly,
                "startedAt": info.started_at,
                "elapsedSec": info.elapsed_sec,
                "sessionStartedAt": info.started_at,
                "sessionElapsedSec": info.elapsed_sec,
                "cpuPct": info.cpu_pct,
                "taskSummary": "",
                "toolCount": 0,
                "steps": [],
                "verboseLog": [],
            }));
            continue;
        }

        // C) Other CLI Coding Agents
        if let Some(cli_prov) = detect_cli_provider(exe, &info.args) {
            let ancs = ancestors_of(pid);
            let from_live = is_spawned_by_live(&ancs, &live_daemon_pids);
            let desc = descendants_of(pid);
            let desc_cpu: f64 = desc
                .iter()
                .filter_map(|d| procs.get(d).map(|p| p.cpu_pct))
                .sum();
            let tree_cpu = round1(info.cpu_pct + desc_cpu);
            let has_active_child = desc.iter().any(|d| {
                procs
                    .get(d)
                    .map(|p| (p.comm != "node" && p.comm != "sh") || p.cpu_pct >= 0.8)
                    .unwrap_or(false)
            });
            let is_working = tree_cpu >= 0.6 || has_active_child;
            let child_cmds = desc
                .iter()
                .filter_map(|d| procs.get(d).map(|p| p.cmdline.to_lowercase()))
                .collect::<Vec<_>>()
                .join(" ");
            let nearly = is_working
                && (PUSH_CMD_WORDS.iter().any(|w| child_cmds.contains(w))
                    || TEST_CMD_WORDS.iter().any(|w| child_cmds.contains(w)));
            let short_prov = cli_prov.split_whitespace().next().unwrap_or(cli_prov);
            agent_root_meta.insert(pid, (short_prov.to_string(), nearly));
            agents.push(json!({
                "id": format!("cli:{pid}"),
                "provider": cli_prov,
                "shortProvider": short_prov,
                "icon": "terminal",
                "pid": pid,
                "ancestors": ancs,
                "spawnedByLive": from_live,
                "convId": "",
                "model": cli_prov,
                "state": if is_working { "working" } else { "waiting" },
                "statusText": if nearly {
                    "Verifying & wrapping up"
                } else if is_working {
                    "Working"
                } else {
                    "Waiting for prompt"
                },
                "stageLabel": if nearly {
                    "Final checks"
                } else if is_working {
                    "Active session"
                } else {
                    "Idle"
                },
                "stepText": "",
                "progress": if nearly { 0.85 } else if is_working { 0.45 } else { 1.0 },
                "nearlyFinished": nearly,
                "startedAt": info.started_at,
                "elapsedSec": info.elapsed_sec,
                "sessionStartedAt": info.started_at,
                "sessionElapsedSec": info.elapsed_sec,
                "cpuPct": tree_cpu,
                "taskSummary": "",
                "toolCount": 0,
                "steps": [],
                "verboseLog": [],
            }));
        }
    }

    // D) Recently active unclaimed brain transcripts
    let ide_pid = procs
        .values()
        .find(|p| p.exe == "antigravity" || p.exe == "language_server")
        .map(|p| p.pid)
        .unwrap_or(0);
    let ide_ancestors = if ide_pid > 0 {
        ancestors_of(ide_pid)
    } else {
        Vec::new()
    };

    for (brain_root, label, icon) in [
        (&cli_brain_dir, "Subagent", "account_tree"),
        (&ide_brain_dir, "Antigravity IDE", "deployed_code"),
    ] {
        if !brain_root.is_dir() {
            continue;
        }
        let mut candidates: Vec<(f64, String, PathBuf)> = Vec::new();
        if let Ok(entries) = fs::read_dir(brain_root) {
            for d in entries.flatten() {
                let dpath = d.path();
                if !dpath.is_dir() {
                    continue;
                }
                let Some(dname) = d.file_name().to_str().map(ToString::to_string) else {
                    continue;
                };
                if claimed_convs.contains(&dname) {
                    continue;
                }
                let tr = dpath.join(".system_generated/logs/transcript.jsonl");
                let tr_key = tr.to_string_lossy().to_string();
                if !use_disk_cache {
                    if let Some(&(checked_at, prev_mtime)) = state.stale_brain_cache.get(&tr_key) {
                        if (now_mono - checked_at) < 30.0
                            && prev_mtime
                                .map(|pm| (now_mono - pm) > 600.0)
                                .unwrap_or(true)
                        {
                            continue;
                        }
                    }
                }
                let Ok(meta) = fs::metadata(&tr) else {
                    if !use_disk_cache {
                        state.stale_brain_cache.insert(tr_key, (now_mono, None));
                    }
                    continue;
                };
                let mtime = mtime_epoch_f64(&meta);
                if !use_disk_cache {
                    if (now_mono - mtime) > 600.0 {
                        state
                            .stale_brain_cache
                            .insert(tr_key, (now_mono, Some(mtime)));
                    } else {
                        state.stale_brain_cache.remove(&tr_key);
                    }
                }
                if (now_mono - mtime) <= 180.0 {
                    candidates.push((mtime, dname, tr));
                }
            }
        }
        candidates.sort_by(|a, b| b.0.total_cmp(&a.0));

        for (_, cid, tr) in candidates.into_iter().take(6) {
            if let Some(meta) = analyze_brain_transcript(state, &cid, &tr, now_mono, false) {
                if meta.get("state").and_then(Value::as_str) == Some("working") {
                    claimed_convs.insert(cid.clone());
                    let short_id: String = cid.chars().take(8).collect();
                    let short_prov = label.split_whitespace().next().unwrap_or(label);
                    let is_ide = label == "Antigravity IDE";
                    let turn_started = meta
                        .get("turnStartedAt")
                        .and_then(Value::as_i64)
                        .unwrap_or(0);
                    let turn_elapsed = meta
                        .get("turnElapsedSec")
                        .and_then(Value::as_i64)
                        .unwrap_or(0);
                    agents.push(json!({
                        "id": format!("brain:{short_id}"),
                        "provider": label,
                        "shortProvider": short_prov,
                        "icon": icon,
                        "pid": if is_ide { ide_pid } else { 0 },
                        "ancestors": if is_ide { ide_ancestors.clone() } else { Vec::<i32>::new() },
                        "convId": cid,
                        "model": meta.get("model").and_then(Value::as_str).filter(|s| !s.is_empty()).unwrap_or("Gemini"),
                        "state": "working",
                        "statusText": meta.get("statusText").cloned().unwrap_or(json!("")),
                        "stageLabel": meta.get("stageLabel").cloned().unwrap_or(json!("")),
                        "stepText": meta.get("stepText").cloned().unwrap_or(json!("")),
                        "progress": meta.get("progress").cloned().unwrap_or(json!(0.2)),
                        "nearlyFinished": meta.get("nearlyFinished").cloned().unwrap_or(json!(false)),
                        "startedAt": turn_started,
                        "elapsedSec": turn_elapsed,
                        "sessionStartedAt": turn_started,
                        "sessionElapsedSec": turn_elapsed,
                        "cpuPct": 0.0,
                        "spawnedByLive": false,
                        "taskSummary": meta.get("taskSummary").cloned().unwrap_or(json!("")),
                        "toolCount": meta.get("toolCount").cloned().unwrap_or(json!(0)),
                        "steps": meta.get("steps").cloned().unwrap_or(json!([])),
                        "verboseLog": meta.get("verboseLog").cloned().unwrap_or(json!([])),
                    }));
                }
            }
        }
    }

    agents.sort_by(|a, b| {
        let sa = if a.get("state").and_then(Value::as_str) == Some("working") {
            0
        } else {
            1
        };
        let sb = if b.get("state").and_then(Value::as_str) == Some("working") {
            0
        } else {
            1
        };
        let na = if a.get("nearlyFinished").and_then(Value::as_bool) == Some(true) {
            0
        } else {
            1
        };
        let nb = if b.get("nearlyFinished").and_then(Value::as_bool) == Some(true) {
            0
        } else {
            1
        };
        let ca = a.get("cpuPct").and_then(Value::as_f64).unwrap_or(0.0);
        let cb = b.get("cpuPct").and_then(Value::as_f64).unwrap_or(0.0);
        let ea = a.get("elapsedSec").and_then(Value::as_i64).unwrap_or(0);
        let eb = b.get("elapsedSec").and_then(Value::as_i64).unwrap_or(0);
        sa.cmp(&sb)
            .then(na.cmp(&nb))
            .then_with(|| cb.total_cmp(&ca))
            .then(ea.cmp(&eb))
    });

    // 2. Processes & active agent sub-processes
    let total_user_procs = procs.len();
    let running_r_procs = procs
        .values()
        .filter(|p| p.state == 'R' || p.state == 'D')
        .count();
    let cpu_active_procs = procs
        .values()
        .filter(|p| p.cpu_pct >= 0.5 || p.state == 'R' || p.state == 'D')
        .count();
    let total_user_cpu = round1(procs.values().map(|p| p.cpu_pct).sum());

    let mut process_rows: Vec<Value> = Vec::new();
    let mut seen_proc_pids: HashSet<i32> = HashSet::new();

    // Priority A: agent child tasks
    let mut root_pids_sorted: Vec<i32> = agent_root_meta.keys().copied().collect();
    root_pids_sorted.sort_unstable();
    for root_pid in root_pids_sorted {
        let (ref short_prov, parent_nearly) = agent_root_meta[&root_pid];
        for dpid in descendants_of(root_pid) {
            if seen_proc_pids.contains(&dpid) || agent_root_meta.contains_key(&dpid) {
                continue;
            }
            let Some(p) = procs.get(&dpid) else {
                continue;
            };
            if matches!(p.comm.as_str(), "bash" | "sh" | "zsh" | "fish")
                && children_map
                    .get(&dpid)
                    .map(|c| !c.is_empty())
                    .unwrap_or(false)
            {
                continue;
            }
            let Some((clean_name, status_label, nearly)) =
                classify_child_command(&p.comm, &p.cmdline, p.cpu_pct, parent_nearly)
            else {
                continue;
            };
            seen_proc_pids.insert(dpid);
            process_rows.push(json!({
                "pid": dpid,
                "name": clean_name,
                "detail": format!("↳ {short_prov} · {status_label}"),
                "status": if nearly { "nearly_finished" } else { "working" },
                "statusText": status_label,
                "agentChild": true,
                "parentAgent": short_prov,
                "cpuPct": p.cpu_pct,
                "memMb": p.mem_mb,
                "startedAt": p.started_at,
                "elapsedSec": p.elapsed_sec,
                "nearlyFinished": nearly,
            }));
        }
    }

    // Priority B: top active user workloads
    let mut workload_candidates: Vec<&ProcInfo> = procs.values().collect();
    workload_candidates.sort_by(|a, b| {
        let aa = if a.state == 'R' || a.state == 'D' || a.cpu_pct >= 0.5 {
            1
        } else {
            0
        };
        let ab = if b.state == 'R' || b.state == 'D' || b.cpu_pct >= 0.5 {
            1
        } else {
            0
        };
        ab.cmp(&aa)
            .then_with(|| b.cpu_pct.total_cmp(&a.cpu_pct))
            .then_with(|| b.mem_mb.total_cmp(&a.mem_mb))
    });

    let mut grouped_apps: HashSet<String> = HashSet::new();
    for p in workload_candidates {
        if seen_proc_pids.contains(&p.pid) || agent_root_meta.contains_key(&p.pid) {
            continue;
        }
        let low = p.cmdline.to_lowercase();
        if low.contains("agent_process_telemetry.py") || low.contains("agent-telemetry") {
            continue;
        }
        let is_helper = low.contains("--type=renderer")
            || low.contains("--type=zygote")
            || low.contains("--type=utility")
            || low.contains("--type=gpu-process");
        if is_helper && p.cpu_pct < 3.0 {
            continue;
        }

        let (app_name, status_text, nearly) = if low.contains("quick_agent_voice.py") {
            (
                "Wake-Word Daemon".to_string(),
                "Listening (LE Audio)".to_string(),
                false,
            )
        } else if low.contains("ffmpeg") && low.contains("bluez_input") {
            (
                "Bluetooth Mic Stream".to_string(),
                "Streaming 32 kHz mono".to_string(),
                false,
            )
        } else if TEST_CMD_WORDS.iter().any(|w| low.contains(w)) {
            ("pytest".to_string(), "Running tests".to_string(), true)
        } else if BUILD_CMD_WORDS.iter().any(|w| low.contains(w)) {
            (p.comm.clone(), "Building".to_string(), false)
        } else if PUSH_CMD_WORDS.iter().any(|w| low.contains(w)) {
            (p.comm.clone(), "Pushing / reloading".to_string(), true)
        } else if p.exe == "quickshell" || p.exe == "qs" {
            let n = if !low.contains("settings.qml") {
                "Quickshell UI"
            } else {
                "Quickshell Settings"
            };
            let st = if p.cpu_pct >= 1.0 {
                "Active"
            } else {
                "Running"
            };
            (n.to_string(), st.to_string(), false)
        } else if p.exe == "antigravity" {
            let n = if is_helper {
                "Antigravity Renderer"
            } else {
                "Antigravity"
            };
            let st = if p.cpu_pct >= 1.5 {
                "Active"
            } else {
                "Running"
            };
            (n.to_string(), st.to_string(), false)
        } else if low.contains("brave") {
            let st = if p.cpu_pct >= 1.5 {
                "Active"
            } else {
                "Running"
            };
            ("Brave Browser".to_string(), st.to_string(), false)
        } else {
            let st = if p.cpu_pct >= 1.0 || p.state == 'R' {
                "Active CPU"
            } else {
                "Running"
            };
            (p.comm.clone(), st.to_string(), false)
        };

        if grouped_apps.contains(&app_name) && p.cpu_pct < 5.0 {
            continue;
        }
        grouped_apps.insert(app_name.clone());
        seen_proc_pids.insert(p.pid);

        process_rows.push(json!({
            "pid": p.pid,
            "name": app_name,
            "detail": format!("PID {} · {:.0} MB", p.pid, p.mem_mb),
            "status": if nearly {
                "nearly_finished"
            } else if p.cpu_pct >= 0.8 || p.state == 'R' {
                "working"
            } else {
                "running"
            },
            "statusText": status_text,
            "agentChild": false,
            "parentAgent": "",
            "cpuPct": p.cpu_pct,
            "memMb": p.mem_mb,
            "startedAt": p.started_at,
            "elapsedSec": p.elapsed_sec,
            "nearlyFinished": nearly,
        }));
        if process_rows.len() >= 8 {
            break;
        }
    }

    let working_agents = agents
        .iter()
        .filter(|a| a.get("state").and_then(Value::as_str) == Some("working"))
        .count();
    let nearly_done_agents = agents
        .iter()
        .filter(|a| {
            a.get("state").and_then(Value::as_str) == Some("working")
                && a.get("nearlyFinished").and_then(Value::as_bool) == Some(true)
        })
        .count();
    let agent_child_tasks = process_rows
        .iter()
        .filter(|pr| pr.get("agentChild").and_then(Value::as_bool) == Some(true))
        .count();
    let active_workloads = cpu_active_procs.max(agent_child_tasks);

    json!({
        "timestamp": now_mono as i64,
        "summary": {
            "workingAgents": working_agents,
            "totalAgents": agents.len(),
            "nearlyFinishedAgents": nearly_done_agents,
            "activeProcesses": active_workloads,
            "runningKernelProcesses": running_r_procs,
            "totalProcesses": total_user_procs,
            "agentSubprocesses": agent_child_tasks,
            "totalCpuPct": total_user_cpu,
        },
        "agents": agents,
        "processes": process_rows,
    })
}

fn canonical_json(snap: &Value) -> String {
    let mut map: BTreeMap<&str, &Value> = BTreeMap::new();
    if let Some(v) = snap.get("summary") {
        map.insert("summary", v);
    }
    if let Some(v) = snap.get("agents") {
        map.insert("agents", v);
    }
    if let Some(v) = snap.get("processes") {
        map.insert("processes", v);
    }
    serde_json::to_string(&map).unwrap_or_default()
}

pub fn run(watch: bool) -> Result<(), String> {
    let mut state = CollectorState::new();
    if !watch {
        let snap = collect(&mut state, true);
        let out = serde_json::to_string(&snap).map_err(|e| e.to_string())?;
        let stdout = io::stdout();
        let mut handle = stdout.lock();
        handle
            .write_all(out.as_bytes())
            .and_then(|_| handle.write_all(b"\n"))
            .and_then(|_| handle.flush())
            .map_err(|e| e.to_string())?;
        return Ok(());
    }

    let mut last_canonical = String::new();
    let mut force_emit = true;
    let mut ui_open = false;
    let stdin = io::stdin();
    let stdin_fd = stdin.as_raw_fd();
    let mut buf: Vec<u8> = Vec::new();
    let stdout = io::stdout();

    loop {
        let snap = collect(&mut state, false);
        let last_working = snap
            .get("summary")
            .and_then(|s| s.get("workingAgents"))
            .and_then(Value::as_u64)
            .unwrap_or(0);
        let canon = canonical_json(&snap);
        if force_emit || canon != last_canonical {
            last_canonical = canon;
            force_emit = false;
            if let Ok(line) = serde_json::to_string(&snap) {
                let mut handle = stdout.lock();
                if handle
                    .write_all(line.as_bytes())
                    .and_then(|_| handle.write_all(b"\n"))
                    .and_then(|_| handle.flush())
                    .is_err()
                {
                    break;
                }
            }
        }

        let timeout_ms: i32 = match (last_working > 0, ui_open) {
            (true, true) => 2000,
            (true, false) => 4000,
            (false, true) => 5000,
            (false, false) => 8000,
        };

        let mut pfd = libc::pollfd {
            fd: stdin_fd,
            events: libc::POLLIN,
            revents: 0,
        };
        let rc = unsafe { libc::poll(&mut pfd, 1, timeout_ms) };
        if rc < 0 {
            let err = io::Error::last_os_error();
            if err.kind() == io::ErrorKind::Interrupted {
                continue;
            }
            break;
        }
        if rc > 0 {
            let mut chunk = [0u8; 4096];
            let n = unsafe { libc::read(stdin_fd, chunk.as_mut_ptr() as *mut libc::c_void, chunk.len()) };
            if n <= 0 {
                break;
            }
            buf.extend_from_slice(&chunk[..n as usize]);
            while let Some(pos) = buf.iter().position(|&b| b == b'\n') {
                let line: Vec<u8> = buf.drain(..=pos).collect();
                let cmd = String::from_utf8_lossy(&line).trim().to_lowercase();
                if cmd == "quit" {
                    return Ok(());
                } else if cmd == "ui_open" {
                    if !ui_open {
                        ui_open = true;
                        force_emit = true;
                    }
                } else if cmd == "ui_closed" {
                    ui_open = false;
                } else {
                    force_emit = true;
                }
            }
        }
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn write_transcript(dir: &Path, entries: &[Value]) -> PathBuf {
        let tr = dir.join(".system_generated/logs/transcript.jsonl");
        fs::create_dir_all(tr.parent().unwrap()).unwrap();
        let mut body = String::new();
        for e in entries {
            body.push_str(&serde_json::to_string(e).unwrap());
            body.push('\n');
        }
        fs::write(&tr, body).unwrap();
        tr
    }

    #[test]
    fn working_agent_early_step_not_nearly_finished() {
        let dir = std::env::temp_dir().join(format!("ii-fast-at-1-{}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        let tr = write_transcript(
            &dir,
            &[
                json!({"type": "USER_INPUT", "status": "DONE", "created_at": "2026-12-22T02:30:00Z"}),
                json!({
                    "type": "PLANNER_RESPONSE",
                    "status": "DONE",
                    "model": "gemini-4-carbon-high",
                    "created_at": "2026-12-22T02:30:05Z",
                    "tool_calls": [
                        {
                            "name": "update_steps",
                            "args": {
                                "steps": serde_json::to_string(&json!([
                                    {"status": "in_progress", "title": "Inspect codebase"},
                                    {"status": "pending", "title": "Implement UI"},
                                    {"status": "pending", "title": "Run tests"},
                                    {"status": "pending", "title": "Reload and push"}
                                ])).unwrap()
                            }
                        },
                        {"name": "read_file", "args": {"Path": "\"/tmp/foo.qml\""}}
                    ]
                }),
            ],
        );
        let mut st = CollectorState::new();
        let res = analyze_brain_transcript(
            &mut st,
            "11111111-2222-3333-4444-555555555555",
            &tr,
            now_epoch_f64(),
            true,
        )
        .unwrap();
        assert_eq!(res["state"], "working");
        assert_eq!(res["stepText"], "0/4");
        assert_eq!(res["nearlyFinished"], false);
        assert_eq!(res["statusText"], "Reading foo.qml");
        assert_eq!(res["model"], "Carbon High");
        assert!(res["turnElapsedSec"].as_i64().unwrap() > 0);
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn working_agent_final_step_marks_nearly_finished() {
        let dir = std::env::temp_dir().join(format!("ii-fast-at-2-{}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        let tr = write_transcript(
            &dir,
            &[
                json!({"type": "USER_INPUT", "status": "DONE", "created_at": "2026-12-22T02:35:00Z"}),
                json!({
                    "type": "PLANNER_RESPONSE",
                    "status": "DONE",
                    "model": "gemini-4-neon-medium",
                    "created_at": "2026-12-22T02:37:00Z",
                    "tool_calls": [
                        {
                            "name": "update_steps",
                            "args": {
                                "steps": [
                                    {"status": "done", "title": "Inspect codebase"},
                                    {"status": "done", "title": "Implement UI"},
                                    {"status": "done", "title": "Run tests"},
                                    {"status": "in_progress", "title": "Reload and push"}
                                ]
                            }
                        },
                        {"name": "run_command", "args": {"toolSummary": "Reload shell and push"}}
                    ]
                }),
            ],
        );
        let mut st = CollectorState::new();
        let res = analyze_brain_transcript(
            &mut st,
            "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee",
            &tr,
            now_epoch_f64(),
            true,
        )
        .unwrap();
        assert_eq!(res["state"], "working");
        assert_eq!(res["stepText"], "3/4");
        assert_eq!(res["nearlyFinished"], true);
        assert!(res["progress"].as_f64().unwrap() >= 0.85);
        assert_eq!(res["statusText"], "Running: Reload shell and push");
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn finished_and_canceled_turns_are_waiting() {
        let dir = std::env::temp_dir().join(format!("ii-fast-at-3-{}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        let tr_done = write_transcript(
            &dir.join("done"),
            &[
                json!({"type": "USER_INPUT", "status": "DONE", "created_at": "2026-12-22T02:30:00Z"}),
                json!({"type": "PLANNER_RESPONSE", "status": "DONE", "created_at": "2026-12-22T02:31:00Z", "tool_calls": [], "content": "All set."}),
            ],
        );
        let mut st = CollectorState::new();
        let r_done = analyze_brain_transcript(
            &mut st,
            "12345678-1234-1234-1234-1234567890ab",
            &tr_done,
            now_epoch_f64(),
            true,
        )
        .unwrap();
        assert_eq!(r_done["state"], "waiting");
        assert_eq!(r_done["nearlyFinished"], false);

        let tr_cancel = write_transcript(
            &dir.join("cancel"),
            &[
                json!({"type": "USER_INPUT", "status": "DONE", "created_at": "2026-12-22T02:30:00Z"}),
                json!({"type": "GENERIC", "status": "CANCELED", "created_at": "2026-12-22T02:30:10Z", "tool_calls": []}),
            ],
        );
        let r_cancel = analyze_brain_transcript(
            &mut st,
            "87654321-1234-1234-1234-1234567890ab",
            &tr_cancel,
            now_epoch_f64(),
            true,
        )
        .unwrap();
        assert_eq!(r_cancel["state"], "waiting");
        assert_eq!(r_cancel["statusText"], "Canceled");
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn extracts_user_request_and_verbose_log() {
        let dir = std::env::temp_dir().join(format!("ii-fast-at-4-{}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        let tr = write_transcript(
            &dir,
            &[
                json!({
                    "type": "USER_INPUT",
                    "status": "DONE",
                    "created_at": "2026-12-22T18:10:00Z",
                    "content": "<USER_REQUEST>\nFix audio scene switching in Quickshell sidebar\n</USER_REQUEST>\n<ADDITIONAL_METADATA>\ntime\n</ADDITIONAL_METADATA>"
                }),
                json!({
                    "type": "PLANNER_RESPONSE",
                    "status": "DONE",
                    "model": "gemini-4-carbon-high",
                    "created_at": "2026-12-22T18:10:04Z",
                    "thinking": "Inspect AudioScenes.qml and check profile switching.",
                    "tool_calls": [
                        {"name": "read_file", "args": {"Path": "/tmp/AudioScenes.qml"}},
                        {"name": "edit_file", "args": {"Path": "/tmp/AudioScenes.qml"}},
                        {"name": "run_command", "args": {"toolSummary": "Run audio scenes tests", "CommandLine": "pytest -q"}}
                    ]
                }),
            ],
        );
        let mut st = CollectorState::new();
        let res = analyze_brain_transcript(
            &mut st,
            "99999999-2222-3333-4444-555555555555",
            &tr,
            now_epoch_f64(),
            true,
        )
        .unwrap();
        assert_eq!(res["taskSummary"], "Fix audio scene switching in Quickshell sidebar");
        assert_eq!(res["toolCount"], 3);
        let joined = res["verboseLog"]
            .as_array()
            .unwrap()
            .iter()
            .filter_map(Value::as_str)
            .collect::<Vec<_>>()
            .join("\n");
        assert!(joined.contains("Reading AudioScenes.qml"));
        assert!(joined.contains("Editing AudioScenes.qml"));
        assert!(joined.contains("Running: Run audio scenes tests"));
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn live_collect_schema() {
        let mut st = CollectorState::new();
        let payload = collect(&mut st, false);
        assert!(payload.get("summary").is_some());
        assert!(payload.get("agents").and_then(Value::as_array).is_some());
        assert!(payload.get("processes").and_then(Value::as_array).is_some());
        assert!(payload["summary"]["totalProcesses"].as_u64().unwrap() > 0);
        let wa = payload["summary"]["workingAgents"].as_u64().unwrap();
        let ta = payload["summary"]["totalAgents"].as_u64().unwrap();
        assert!(ta >= wa);
    }
}

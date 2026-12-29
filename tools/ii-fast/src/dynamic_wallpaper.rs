//! Native Rust replacement for `scripts/colors/dynamic_wallpaper.py`.

use std::fs::{self, OpenOptions};
use std::io::Write;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::sync::atomic::{AtomicBool, Ordering};
use std::thread;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use serde::{Deserialize, Serialize};
use serde_json::Value;

const EXTENSIONS: &[&str] = &["jpg", "jpeg", "png", "webp", "avif", "bmp"];
const PERIODS: &[&str] = &["morning", "day", "evening", "night"];
const DEFAULT_LAT: f64 = 51.6714842;
const DEFAULT_LON: f64 = -1.2779715;

static RUNNING: AtomicBool = AtomicBool::new(true);

extern "C" fn handle_stop(_sig: libc::c_int) {
    RUNNING.store(false, Ordering::SeqCst);
}

#[derive(Clone)]
struct Args {
    command: String,
    directory: PathBuf,
    interval: i64,
    latitude: f64,
    longitude: f64,
    schedule_mode: String,
    morning_time: String,
    day_time: String,
    evening_time: String,
    night_time: String,
    auto_mode: bool,
    prefer_time: bool,
}

#[derive(Serialize, Deserialize)]
struct RotationState {
    path: String,
    period: String,
    applied_at: f64,
}

#[derive(Clone, Copy, Debug)]
struct LocalDate {
    year: i32,
    month: u32,
    day: u32,
    yday: i32, // 1..=366
}

fn home_dir() -> PathBuf {
    PathBuf::from(std::env::var_os("HOME").unwrap_or_default())
}

fn state_dir() -> PathBuf {
    let base = std::env::var_os("XDG_STATE_HOME")
        .map(PathBuf::from)
        .unwrap_or_else(|| home_dir().join(".local/state"));
    base.join("quickshell/dynamic-wallpaper")
}

fn config_path() -> PathBuf {
    home_dir().join(".config/illogical-impulse/config.json")
}

fn switchwall_path() -> PathBuf {
    home_dir().join(".config/quickshell/ii/scripts/colors/switchwall.sh")
}

fn pid_file() -> PathBuf {
    state_dir().join("dynamic-wallpaper.pid")
}

fn log_file() -> PathBuf {
    state_dir().join("dynamic-wallpaper.log")
}

fn rotation_state_file() -> PathBuf {
    state_dir().join("last-rotation.json")
}

fn which_qs() -> String {
    if let Some(paths) = std::env::var_os("PATH") {
        for dir in std::env::split_paths(&paths) {
            let p = dir.join("qs");
            if p.is_file() {
                return p.to_string_lossy().into_owned();
            }
        }
    }
    home_dir().join(".local/bin/qs").to_string_lossy().into_owned()
}

fn unix_now() -> f64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs_f64())
        .unwrap_or(0.0)
}

fn local_tm(ts: i64) -> libc::tm {
    let mut tm: libc::tm = unsafe { std::mem::zeroed() };
    let t = ts as libc::time_t;
    unsafe { libc::localtime_r(&t, &mut tm) };
    tm
}

fn fmt_local(ts: i64, with_date: bool) -> String {
    let tm = local_tm(ts);
    if with_date {
        format!(
            "{:04}-{:02}-{:02} {:02}:{:02}:{:02}",
            tm.tm_year + 1900,
            tm.tm_mon + 1,
            tm.tm_mday,
            tm.tm_hour,
            tm.tm_min,
            tm.tm_sec
        )
    } else {
        format!("{:02}:{:02}", tm.tm_hour, tm.tm_min)
    }
}

fn log_msg(msg: &str) {
    let _ = fs::create_dir_all(state_dir());
    let ts = unix_now() as i64;
    let line = format!("[{}] {msg}\n", fmt_local(ts, true));
    if let Ok(mut f) = OpenOptions::new().create(true).append(true).open(log_file()) {
        let _ = f.write_all(line.as_bytes());
    }
    print!("{line}");
}

fn read_config() -> Value {
    fs::read_to_string(config_path())
        .ok()
        .and_then(|s| serde_json::from_str(&s).ok())
        .unwrap_or_else(|| Value::Object(serde_json::Map::new()))
}

fn current_wallpaper() -> String {
    read_config()
        .pointer("/background/wallpaperPath")
        .and_then(Value::as_str)
        .unwrap_or("")
        .to_string()
}

fn canonical_path(p: &Path) -> String {
    let expanded = expand_tilde(p);
    fs::canonicalize(&expanded)
        .unwrap_or(expanded)
        .to_string_lossy()
        .into_owned()
}

fn expand_tilde(p: &Path) -> PathBuf {
    let s = p.to_string_lossy();
    if s == "~" {
        return home_dir();
    }
    if let Some(rest) = s.strip_prefix("~/") {
        return home_dir().join(rest);
    }
    p.to_path_buf()
}

fn normalize_base_dir(dir: &Path) -> PathBuf {
    let exp = expand_tilde(dir);
    if exp.file_name().and_then(|n| n.to_str()) == Some("current") {
        if let Some(parent) = exp.parent() {
            if parent.exists() && PERIODS.iter().any(|per| parent.join(per).is_dir()) {
                return parent.to_path_buf();
            }
        }
    }
    exp
}

fn period_directory(base: &Path, period: &str) -> PathBuf {
    let cand = base.join(period);
    if cand.is_dir() { cand } else { base.to_path_buf() }
}

fn is_wallpaper_ext(p: &Path) -> bool {
    p.extension()
        .and_then(|e| e.to_str())
        .is_some_and(|e| EXTENSIONS.contains(&e.to_ascii_lowercase().as_str()))
}

fn wallpaper_is_usable(path: &str) -> bool {
    if path.is_empty() {
        return false;
    }
    let p = expand_tilde(Path::new(path));
    p.is_file() && is_wallpaper_ext(&p)
}

fn wallpaper_matches_period(path: &str, base: &Path, period: &str, prefer_time: bool) -> bool {
    if !wallpaper_is_usable(path) {
        return false;
    }
    let cand = expand_tilde(Path::new(path));
    let expected = if prefer_time { period_directory(base, period) } else { base.to_path_buf() };
    let (Ok(cr), Ok(er)) = (fs::canonicalize(cand), fs::canonicalize(expected)) else {
        return false;
    };
    cr.starts_with(er)
}

fn collect_wallpapers(dir: &Path, recursive: bool, out: &mut Vec<PathBuf>) {
    let Ok(entries) = fs::read_dir(dir) else { return };
    for entry in entries.flatten() {
        let p = entry.path();
        let name = entry.file_name();
        let ns = name.to_string_lossy();
        if ns.starts_with('.') {
            continue;
        }
        if p.is_file() && is_wallpaper_ext(&p) {
            out.push(p);
        } else if recursive && p.is_dir() {
            collect_wallpapers(&p, true, out);
        }
    }
}

fn read_rotation_state() -> Option<RotationState> {
    let text = fs::read_to_string(rotation_state_file()).ok()?;
    let st: RotationState = serde_json::from_str(&text).ok()?;
    if !PERIODS.contains(&st.period.as_str()) {
        return None;
    }
    Some(st)
}

fn write_rotation_state(path: &Path, period: &str) -> Option<RotationState> {
    let _ = fs::create_dir_all(state_dir());
    let st = RotationState {
        path: canonical_path(path),
        period: period.to_string(),
        applied_at: unix_now(),
    };
    let tmp = rotation_state_file().with_extension("tmp");
    let data = format!("{}\n", serde_json::to_string_pretty(&st).ok()?);
    fs::write(&tmp, data).ok()?;
    fs::rename(&tmp, rotation_state_file()).ok()?;
    Some(st)
}

fn days_from_civil(y: i32, m: u32, d: u32) -> i64 {
    let y = y as i64 - if m <= 2 { 1 } else { 0 };
    let era = y.div_euclid(400);
    let yoe = y.rem_euclid(400);
    let mp = if m > 2 { m as i64 - 3 } else { m as i64 + 9 };
    let doy = (153 * mp + 2) / 5 + d as i64 - 1;
    let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    era * 146097 + doe - 719468
}

fn local_date_plus(base_ts: i64, delta_days: i64) -> LocalDate {
    let tm = local_tm(base_ts + delta_days * 86400);
    LocalDate {
        year: tm.tm_year + 1900,
        month: (tm.tm_mon + 1) as u32,
        day: tm.tm_mday as u32,
        yday: tm.tm_yday + 1,
    }
}

fn local_midnight_ts(d: LocalDate) -> i64 {
    let mut tm: libc::tm = unsafe { std::mem::zeroed() };
    tm.tm_year = d.year - 1900;
    tm.tm_mon = d.month as i32 - 1;
    tm.tm_mday = d.day as i32;
    tm.tm_isdst = -1;
    unsafe { libc::mktime(&mut tm) as i64 }
}

fn sunrise_sunset(d: LocalDate, lat: f64, lon: f64) -> (i64, i64) {
    let zenith = 90.833f64;
    let n = d.yday as f64;
    let lng_hour = lon / 15.0;
    let calc = |is_rise: bool| -> Option<i64> {
        let base_h = if is_rise { 6.0 } else { 18.0 };
        let t = n + ((base_h - lng_hour) / 24.0);
        let mean_anom = (0.9856 * t) - 3.289;
        let mut true_long = mean_anom
            + 1.916 * mean_anom.to_radians().sin()
            + 0.020 * (2.0 * mean_anom).to_radians().sin()
            + 282.634;
        true_long = true_long.rem_euclid(360.0);
        let mut ra = (0.91764 * true_long.to_radians().tan()).atan().to_degrees().rem_euclid(360.0);
        let l_quad = (true_long / 90.0).floor() * 90.0;
        let ra_quad = (ra / 90.0).floor() * 90.0;
        ra = (ra + (l_quad - ra_quad)) / 15.0;
        let sin_dec = 0.39782 * true_long.to_radians().sin();
        let cos_dec = sin_dec.asin().cos();
        let cos_h = (zenith.to_radians().cos() - sin_dec * lat.to_radians().sin())
            / (cos_dec * lat.to_radians().cos());
        if !(-1.0..=1.0).contains(&cos_h) {
            return None;
        }
        let ha = if is_rise {
            360.0 - cos_h.acos().to_degrees()
        } else {
            cos_h.acos().to_degrees()
        } / 15.0;
        let lmt = ha + ra - (0.06571 * t) - 6.622;
        let utc_hour = (lmt - lng_hour).rem_euclid(24.0);
        let utc_day_start = days_from_civil(d.year, d.month, d.day) * 86400;
        Some(utc_day_start + (utc_hour * 3600.0) as i64)
    };
    let mid = local_midnight_ts(d);
    match (calc(true), calc(false)) {
        (Some(sr), Some(ss)) => (sr, ss),
        _ => (mid + 7 * 3600, mid + 19 * 3600),
    }
}

fn schedule_for(d: LocalDate, lat: f64, lon: f64) -> (i64, i64, i64, i64, i64, i64) {
    let (sr, ss) = sunrise_sunset(d, lat, lon);
    let daylight = (ss - sr).max(7200);
    let morning_start = sr - 1800;
    let morning_end = sr + (14400).min((daylight as f64 * 0.35) as i64);
    let evening_start = ss - (7200).min((daylight as f64 * 0.22) as i64);
    let evening_end = ss + 35 * 60;
    (sr, ss, morning_start, morning_end, evening_start, evening_end)
}

fn parse_hhmm(val: &str, fallback: &str) -> (i32, i32) {
    let parse_one = |s: &str| -> Option<(i32, i32)> {
        let (hs, ms) = s.trim().split_once(':')?;
        let h: i32 = hs.parse().ok()?;
        let m: i32 = ms.parse().ok()?;
        if (0..=23).contains(&h) && (0..=59).contains(&m) {
            Some((h, m))
        } else {
            None
        }
    };
    parse_one(val).or_else(|| parse_one(fallback)).unwrap_or((6, 0))
}

fn manual_points(d: LocalDate, args: &Args) -> Vec<(&'static str, i64)> {
    let mid = local_midnight_ts(d);
    let items = [
        ("morning", &args.morning_time, "06:00"),
        ("day", &args.day_time, "10:30"),
        ("evening", &args.evening_time, "17:30"),
        ("night", &args.night_time, "21:30"),
    ];
    let mut pts: Vec<(&'static str, i64)> = items
        .into_iter()
        .map(|(per, v, fb)| {
            let (h, m) = parse_hhmm(v, fb);
            (per, mid + (h as i64) * 3600 + (m as i64) * 60)
        })
        .collect();
    pts.sort_by_key(|&(_, ts)| ts);
    pts
}

fn period_for_args(now_ts: i64, args: &Args) -> &'static str {
    let d = local_date_plus(now_ts, 0);
    if args.schedule_mode == "manual" {
        let pts = manual_points(d, args);
        let mut cur = pts.last().unwrap().0;
        for (per, starts_at) in pts {
            if now_ts >= starts_at {
                cur = per;
            } else {
                break;
            }
        }
        return cur;
    }
    let (_, _, ms, me, es, ee) = schedule_for(d, args.latitude, args.longitude);
    if ms <= now_ts && now_ts < me {
        "morning"
    } else if me <= now_ts && now_ts < es {
        "day"
    } else if es <= now_ts && now_ts < ee {
        "evening"
    } else {
        "night"
    }
}

fn next_transition_after(now_ts: i64, args: &Args) -> i64 {
    let mut pts = Vec::with_capacity(8);
    for dd in [0i64, 1] {
        let d = local_date_plus(now_ts, dd);
        if args.schedule_mode == "manual" {
            for (_, ts) in manual_points(d, args) {
                pts.push(ts);
            }
        } else {
            let (_, _, ms, me, es, ee) = schedule_for(d, args.latitude, args.longitude);
            pts.extend_from_slice(&[ms, me, es, ee]);
        }
    }
    pts.into_iter()
        .filter(|&ts| ts > now_ts + 1)
        .min()
        .unwrap_or(now_ts + 3600)
}

fn schedule_status_lines(now_ts: i64, args: &Args) -> Vec<String> {
    if args.schedule_mode == "manual" {
        let (mh, mm) = parse_hhmm(&args.morning_time, "06:00");
        let (dh, dm) = parse_hhmm(&args.day_time, "10:30");
        let (eh, em) = parse_hhmm(&args.evening_time, "17:30");
        let (nh, nm) = parse_hhmm(&args.night_time, "21:30");
        return vec![
            "schedule=manual".into(),
            format!("morning={mh:02}:{mm:02}"),
            format!("day={dh:02}:{dm:02}"),
            format!("evening={eh:02}:{em:02}"),
            format!("night={nh:02}:{nm:02}"),
        ];
    }
    let d = local_date_plus(now_ts, 0);
    let (sr, ss, ms, me, es, ee) = schedule_for(d, args.latitude, args.longitude);
    vec![
        "schedule=sunrise-sunset".into(),
        format!("sunrise={}", fmt_local(sr, false)),
        format!("sunset={}", fmt_local(ss, false)),
        format!("morning={}", fmt_local(ms, false)),
        format!("day={}", fmt_local(me, false)),
        format!("evening={}", fmt_local(es, false)),
        format!("night={}", fmt_local(ee, false)),
    ]
}

fn configured_mode() -> &'static str {
    if let Ok(out) = Command::new("gsettings")
        .args(["get", "org.gnome.desktop.interface", "color-scheme"])
        .stderr(Stdio::null())
        .output()
    {
        if out.status.success() {
            let s = String::from_utf8_lossy(&out.stdout);
            return if s.trim().trim_matches('\'') == "prefer-dark" { "dark" } else { "light" };
        }
    }
    let tm = local_tm(unix_now() as i64);
    if (7..18).contains(&tm.tm_hour) { "light" } else { "dark" }
}

fn desired_mode(period: &str, auto_mode: bool) -> &'static str {
    if !auto_mode {
        return configured_mode();
    }
    if matches!(period, "morning" | "day") { "light" } else { "dark" }
}

fn choose_wallpaper(base: &Path, previous: &str, period: &str, prefer_time: bool) -> Result<PathBuf, String> {
    let search_dir = if prefer_time { period_directory(base, period) } else { base.to_path_buf() };
    let mut pool = Vec::new();
    collect_wallpapers(&search_dir, !prefer_time, &mut pool);
    if pool.is_empty() && prefer_time {
        collect_wallpapers(base, true, &mut pool);
    }
    if pool.is_empty() {
        return Err(format!("No wallpapers found in {}", search_dir.display()));
    }
    pool.sort();
    let filtered: Vec<PathBuf> = if pool.len() > 1 {
        let f: Vec<PathBuf> = pool.iter().filter(|p| p.to_string_lossy() != previous).cloned().collect();
        if f.is_empty() { pool } else { f }
    } else {
        pool
    };
    let nanos = SystemTime::now().duration_since(UNIX_EPOCH).map(|d| d.subsec_nanos() as usize).unwrap_or(0);
    let idx = (nanos ^ (std::process::id() as usize).wrapping_mul(2654435761)) % filtered.len();
    Ok(filtered[idx].clone())
}

fn apply_wallpaper(path: &Path, mode: &str, period: &str) -> i32 {
    let name = path.file_name().and_then(|n| n.to_str()).unwrap_or("");
    log_msg(&format!("apply period={period} {name} mode={mode}"));
    let qs = which_qs();
    let is_dark = if mode == "dark" { "true" } else { "false" };
    if let Ok(st) = Command::new(&qs)
        .args(["-c", "ii", "ipc", "call", "wallpapers", "applyDynamic", &path.to_string_lossy(), is_dark])
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status()
    {
        if st.success() {
            return 0;
        }
    }
    Command::new(switchwall_path())
        .args(["--image", &path.to_string_lossy(), "--mode", mode])
        .status()
        .ok()
        .and_then(|s| s.code())
        .unwrap_or(1)
}

fn game_defers_wallpaper() -> bool {
    let qs = which_qs();
    let Ok(out) = Command::new(&qs)
        .args(["-c", "ii", "ipc", "call", "gameMode", "status"])
        .stderr(Stdio::null())
        .output()
    else {
        return false;
    };
    if !out.status.success() {
        return false;
    }
    serde_json::from_slice::<Value>(&out.stdout)
        .ok()
        .and_then(|v| v.get("deferBackgroundWork").and_then(Value::as_bool))
        == Some(true)
}

fn read_pid() -> Option<i32> {
    fs::read_to_string(pid_file()).ok()?.trim().parse().ok()
}

fn is_running(pid: Option<i32>) -> bool {
    let Some(p) = pid.filter(|&p| p > 0) else { return false };
    unsafe { libc::kill(p, 0) == 0 }
}

fn stop_existing() {
    let my_pid = std::process::id() as i32;
    if let Some(pid) = read_pid() {
        if pid != my_pid && is_running(Some(pid)) {
            unsafe { libc::kill(pid, libc::SIGTERM) };
            log_msg(&format!("stopped pid {pid}"));
            for _ in 0..20 {
                if !is_running(Some(pid)) {
                    break;
                }
                thread::sleep(Duration::from_millis(100));
            }
        }
    }
    let _ = fs::remove_file(pid_file());
}

fn wait_for_deadline(seconds: i64) {
    let prev = unix_now();
    let deadline = prev + (seconds.max(1) as f64);
    let mut last = prev;
    while RUNNING.load(Ordering::SeqCst) {
        let now = unix_now();
        if now >= deadline || now < last {
            return;
        }
        last = now;
        let rem = (deadline - now).clamp(0.2, 15.0);
        thread::sleep(Duration::from_secs_f64(rem));
    }
}

fn parse_args(raw: &[String]) -> Args {
    let cfg = read_config();
    let dyn_cfg = cfg.pointer("/background/dynamic");
    let get_str = |k: &str, def: &str| -> String {
        dyn_cfg
            .and_then(|d| d.get(k))
            .and_then(Value::as_str)
            .unwrap_or(def)
            .to_string()
    };
    let mut args = Args {
        command: "next".to_string(),
        directory: PathBuf::from(get_str("directory", &home_dir().join("Pictures/Wallpapers/dynamic-system").to_string_lossy())),
        interval: dyn_cfg.and_then(|d| d.get("intervalSeconds")).and_then(Value::as_i64).unwrap_or(1200),
        latitude: dyn_cfg.and_then(|d| d.get("latitude")).and_then(Value::as_f64).unwrap_or(DEFAULT_LAT),
        longitude: dyn_cfg.and_then(|d| d.get("longitude")).and_then(Value::as_f64).unwrap_or(DEFAULT_LON),
        schedule_mode: if get_str("scheduleMode", "sun").eq_ignore_ascii_case("manual") { "manual".into() } else { "sun".into() },
        morning_time: get_str("morningTime", "06:00"),
        day_time: get_str("dayTime", "10:30"),
        evening_time: get_str("eveningTime", "17:30"),
        night_time: get_str("nightTime", "21:30"),
        auto_mode: dyn_cfg.and_then(|d| d.get("autoMode")).and_then(Value::as_bool).unwrap_or(true),
        prefer_time: dyn_cfg.and_then(|d| d.get("preferTime")).and_then(Value::as_bool).unwrap_or(true),
    };

    let mut i = 0;
    while i < raw.len() {
        let a = raw[i].as_str();
        let next = |idx: &mut usize| -> Option<String> {
            if *idx + 1 < raw.len() {
                *idx += 1;
                Some(raw[*idx].clone())
            } else {
                None
            }
        };
        match a {
            "start" | "stop" | "status" | "next" | "run" | "period" => args.command = a.to_string(),
            "--directory" | "-d" => { if let Some(v) = next(&mut i) { args.directory = PathBuf::from(v); } }
            "--interval" | "-i" => { if let Some(v) = next(&mut i) { if let Ok(n) = v.parse() { args.interval = n; } } }
            "--latitude" => { if let Some(v) = next(&mut i) { if let Ok(n) = v.parse() { args.latitude = n; } } }
            "--longitude" => { if let Some(v) = next(&mut i) { if let Ok(n) = v.parse() { args.longitude = n; } } }
            "--schedule-mode" => { if let Some(v) = next(&mut i) { args.schedule_mode = if v == "manual" { "manual".into() } else { "sun".into() }; } }
            "--morning-time" => { if let Some(v) = next(&mut i) { args.morning_time = v; } }
            "--day-time" => { if let Some(v) = next(&mut i) { args.day_time = v; } }
            "--evening-time" => { if let Some(v) = next(&mut i) { args.evening_time = v; } }
            "--night-time" => { if let Some(v) = next(&mut i) { args.night_time = v; } }
            "--auto-mode" => args.auto_mode = true,
            "--no-auto-mode" => args.auto_mode = false,
            "--prefer-time" => args.prefer_time = true,
            "--no-prefer-time" => args.prefer_time = false,
            _ => {}
        }
        i += 1;
    }
    args.directory = normalize_base_dir(&args.directory);
    args
}

fn run_daemon(args: &Args) -> Result<(), String> {
    if is_running(read_pid()) {
        return Err(format!("Already running with pid {}", read_pid().unwrap_or(0)));
    }
    let _ = fs::create_dir_all(state_dir());
    let my_pid = std::process::id() as i32;
    let _ = fs::write(pid_file(), my_pid.to_string());
    RUNNING.store(true, Ordering::SeqCst);
    unsafe {
        libc::signal(libc::SIGTERM, handle_stop as *const () as libc::sighandler_t);
        libc::signal(libc::SIGINT, handle_stop as *const () as libc::sighandler_t);
    }

    log_msg(&format!(
        "started base={} interval={}s schedule={} lat={} lon={}",
        args.directory.display(),
        args.interval,
        args.schedule_mode,
        args.latitude,
        args.longitude
    ));

    let mut first = true;
    while RUNNING.load(Ordering::SeqCst) {
        let now_ts = unix_now() as i64;
        let period = period_for_args(now_ts, args);
        let cfg_wall = current_wallpaper();
        let cfg_usable = wallpaper_is_usable(&cfg_wall);
        let cfg_valid = wallpaper_matches_period(&cfg_wall, &args.directory, period, args.prefer_time);
        let mut rot = read_rotation_state();
        let cfg_name = Path::new(&cfg_wall).file_name().and_then(|n| n.to_str()).unwrap_or("");

        if first && cfg_valid {
            rot = write_rotation_state(Path::new(&cfg_wall), period);
            log_msg(&format!("restore period={period} {cfg_name} (restarted rotation timer)"));
        } else if rot.is_none() && cfg_valid {
            rot = write_rotation_state(Path::new(&cfg_wall), period);
            log_msg(&format!("preserve period={period} {cfg_name} (initialized rotation timer)"));
        } else if let Some(ref st) = rot {
            if cfg_valid && !cfg_wall.is_empty() && canonical_path(Path::new(&st.path)) != canonical_path(Path::new(&cfg_wall)) {
                rot = write_rotation_state(Path::new(&cfg_wall), period);
                log_msg(&format!("preserve period={period} {cfg_name} (adopted current wallpaper)"));
            }
        }

        let due_at = rot
            .as_ref()
            .map(|r| r.applied_at + (args.interval.max(1) as f64))
            .unwrap_or(0.0);
        let rotation_due = match rot {
            None => true,
            Some(ref r) => r.period != period || unix_now() >= due_at,
        };

        if rot.is_none() && !cfg_usable {
            if first {
                log_msg("preserve: waiting for configured wallpaper before initializing rotation timer");
            }
        } else if rotation_due {
            if game_defers_wallpaper() {
                first = false;
                wait_for_deadline(60);
                continue;
            }
            let prev = if cfg_usable {
                cfg_wall.as_str()
            } else {
                rot.as_ref().map(|r| r.path.as_str()).unwrap_or("")
            };
            if let Ok(sel) = choose_wallpaper(&args.directory, prev, period, args.prefer_time) {
                let res = apply_wallpaper(&sel, desired_mode(period, args.auto_mode), period);
                if res == 0 {
                    rot = write_rotation_state(&sel, period);
                } else {
                    log_msg(&format!("apply failed status={res}; retrying shortly"));
                }
            }
        } else if first {
            let rem = (due_at - unix_now()).ceil().max(0.0) as i64;
            log_msg(&format!("resume period={period} {cfg_name} next rotation in {rem}s"));
        }

        first = false;
        let now_after = unix_now() as i64;
        let to_trans = next_transition_after(now_after, args) - now_after;
        let to_int = rot
            .as_ref()
            .map(|r| (r.applied_at + (args.interval.max(1) as f64) - unix_now()).ceil() as i64)
            .unwrap_or(30);
        let sleep_s = to_trans.min(to_int.max(1)).max(1);
        wait_for_deadline(sleep_s);
    }

    if read_pid() == Some(my_pid) {
        let _ = fs::remove_file(pid_file());
    }
    log_msg("stopped");
    Ok(())
}

pub fn run(raw_args: &[String]) -> Result<(), String> {
    let args = parse_args(raw_args);
    let now_ts = unix_now() as i64;
    match args.command.as_str() {
        "stop" => {
            stop_existing();
            Ok(())
        }
        "status" => {
            let pid = read_pid();
            let running = is_running(pid);
            let period = period_for_args(now_ts, &args);
            println!("{} {}", if running { "running" } else { "stopped" }, pid.map(|p| p.to_string()).unwrap_or_default());
            println!("directory={}", args.directory.display());
            println!("period={period}");
            for line in schedule_status_lines(now_ts, &args) {
                println!("{line}");
            }
            let next_tr = next_transition_after(now_ts, &args);
            println!("next_transition={}", fmt_local(next_tr, false));
            if let Some(st) = read_rotation_state() {
                let applied = st.applied_at as i64;
                let int_due = applied + args.interval.max(1);
                println!("last_rotation={}", fmt_local(applied, true));
                println!("last_wallpaper={}", st.path);
                println!("next_rotation={}", fmt_local(int_due.min(next_tr), true));
            }
            println!("log={}", log_file().display());
            Ok(())
        }
        "period" => {
            println!("{}", period_for_args(now_ts, &args));
            for line in schedule_status_lines(now_ts, &args) {
                println!("{line}");
            }
            println!("next={}", fmt_local(next_transition_after(now_ts, &args), false));
            Ok(())
        }
        "next" => {
            let period = period_for_args(now_ts, &args);
            let sel = choose_wallpaper(&args.directory, &current_wallpaper(), period, args.prefer_time)?;
            let rc = apply_wallpaper(&sel, desired_mode(period, args.auto_mode), period);
            if rc == 0 {
                let _ = write_rotation_state(&sel, period);
                Ok(())
            } else {
                Err(format!("wallpaper apply failed with exit code {rc}"))
            }
        }
        "run" => run_daemon(&args),
        "start" => {
            stop_existing();
            let _ = fs::create_dir_all(state_dir());
            let exe = std::env::current_exe().map_err(|e| e.to_string())?;
            let out_f = OpenOptions::new()
                .create(true)
                .append(true)
                .open(state_dir().join("launcher.out"))
                .map_err(|e| e.to_string())?;
            let err_f = out_f.try_clone().map_err(|e| e.to_string())?;
            Command::new(exe)
                .args([
                    "dynamic-wallpaper",
                    "run",
                    "--directory",
                    &args.directory.to_string_lossy(),
                    "--interval",
                    &args.interval.to_string(),
                    "--latitude",
                    &args.latitude.to_string(),
                    "--longitude",
                    &args.longitude.to_string(),
                    "--schedule-mode",
                    &args.schedule_mode,
                    "--morning-time",
                    &args.morning_time,
                    "--day-time",
                    &args.day_time,
                    "--evening-time",
                    &args.evening_time,
                    "--night-time",
                    &args.night_time,
                    if args.auto_mode { "--auto-mode" } else { "--no-auto-mode" },
                    if args.prefer_time { "--prefer-time" } else { "--no-prefer-time" },
                ])
                .stdout(out_f)
                .stderr(err_f)
                .spawn()
                .map_err(|e| e.to_string())?;
            thread::sleep(Duration::from_millis(300));
            if let Some(pid) = read_pid() {
                println!("started pid={pid}");
            } else {
                println!("starting; pid not written yet");
            }
            Ok(())
        }
        other => Err(format!("unknown dynamic-wallpaper command: {other}")),
    }
}

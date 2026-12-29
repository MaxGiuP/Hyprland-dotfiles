//! Native Rust replacement for `scripts/audio/bt_audio_guard.py`.

use std::collections::{HashMap, HashSet};
use std::fs;
use std::io::{BufRead, BufReader};
use std::path::PathBuf;
use std::process::{Command, Stdio};
use std::sync::atomic::{AtomicBool, AtomicI32, Ordering};
use std::sync::Arc;
use std::thread;
use std::time::{Duration, Instant, SystemTime};

use serde_json::Value;

const POLL_S: Duration = Duration::from_secs(2);
const IDLE_POLL_S: Duration = Duration::from_secs(15);
const EVENT_IDLE_POLL_S: Duration = Duration::from_secs(120);
const OFF_GRACE_S: Duration = Duration::from_secs(4);
const HFP_IDLE_GRACE_S: Duration = Duration::from_millis(2500);
const CONNECT_RETRY_S: Duration = Duration::from_secs(15);
const STACK_EVENT_WINDOW_S: f64 = 20.0;
const RECONNECT_FOR_S: f64 = 90.0;
const A2DP_SINK_UUID: &str = "0000110b-0000-1000-8000-00805f9b34fb";
const BAP_ASCS_UUID: &str = "0000184e-0000-1000-8000-00805f9b34fb";

extern "C" {
    fn ii_bluez_agent_run(wake_fd: i32, out_ready: *mut i32) -> i32;
}

fn log_msg(msg: &str) {
    println!("[bt-audio-guard] {msg}");
}

fn signal_eventfd(fd: i32) {
    if fd < 0 {
        return;
    }
    let one: u64 = 1;
    unsafe {
        let _ = libc::write(fd, (&one as *const u64) as *const libc::c_void, 8);
    }
}

fn drain_eventfd(fd: i32) {
    let mut buf = [0u8; 8];
    while unsafe { libc::read(fd, buf.as_mut_ptr() as *mut libc::c_void, 8) } == 8 {}
}

fn run_cmd(args: &[&str]) -> Option<(bool, String)> {
    let out = Command::new(args[0])
        .args(&args[1..])
        .stdin(Stdio::null())
        .stderr(Stdio::null())
        .output()
        .ok()?;
    Some((out.status.success(), String::from_utf8_lossy(&out.stdout).into_owned()))
}

fn pactl_json(kind: &str) -> Vec<Value> {
    let Some((true, out)) = run_cmd(&["pactl", "-f", "json", "list", kind]) else {
        return Vec::new();
    };
    serde_json::from_str::<Value>(&out)
        .ok()
        .and_then(|v| v.as_array().cloned())
        .unwrap_or_default()
}

struct ConfigCache {
    path: PathBuf,
    mtime: Option<SystemTime>,
    size: u64,
    disabled: HashSet<String>,
}

impl ConfigCache {
    fn new() -> Self {
        let home = PathBuf::from(std::env::var_os("HOME").unwrap_or_default());
        Self {
            path: home.join(".config/bt-audio-guard.json"),
            mtime: None,
            size: 0,
            disabled: HashSet::new(),
        }
    }

    fn disabled_adapters(&mut self) -> &HashSet<String> {
        let Ok(meta) = fs::metadata(&self.path) else {
            self.mtime = None;
            self.size = 0;
            self.disabled.clear();
            return &self.disabled;
        };
        let mt = meta.modified().ok();
        let sz = meta.len();
        if self.mtime == mt && self.size == sz {
            return &self.disabled;
        }
        self.mtime = mt;
        self.size = sz;
        self.disabled.clear();
        if let Ok(text) = fs::read_to_string(&self.path) {
            if let Ok(val) = serde_json::from_str::<Value>(&text) {
                if let Some(arr) = val.get("disabled_adapters").and_then(Value::as_array) {
                    for a in arr {
                        if let Some(s) = a.as_str() {
                            self.disabled.insert(s.to_ascii_uppercase());
                        }
                    }
                }
            }
        }
        &self.disabled
    }
}

fn is_a2dp(profile: &str) -> bool {
    profile.starts_with("a2dp") || matches!(profile, "bap-duplex" | "bap-sink")
}

fn is_hfp(profile: &str) -> bool {
    profile.starts_with("headset-head-unit")
        || profile.starts_with("hfp")
        || profile.starts_with("hsp")
}

fn best_a2dp_profile(profiles: &serde_json::Map<String, Value>, preferred: &str) -> String {
    let mut cands: Vec<(i64, String)> = Vec::new();
    let mut names: HashSet<String> = HashSet::new();
    for (name, info) in profiles {
        if !is_a2dp(name) {
            continue;
        }
        if let Some(av) = info.get("available") {
            if av.as_bool() == Some(false)
                || av.as_str().is_some_and(|s| s.eq_ignore_ascii_case("no"))
            {
                continue;
            }
        }
        let desc = info
            .get("description")
            .and_then(Value::as_str)
            .unwrap_or("")
            .to_ascii_lowercase();
        if desc.contains("ldac")
            || desc.contains("aac")
            || name.ends_with("-aac")
            || name.ends_with("-ldac")
        {
            continue;
        }
        let mut prio = info.get("priority").and_then(Value::as_i64).unwrap_or(0);
        if name == "bap-duplex" {
            prio += 30_000;
        } else if name == "bap-sink" {
            prio += 20_000;
        } else if name.contains("sbc_xq") || desc.contains("sbc-xq") {
            prio += 500;
        }
        names.insert(name.clone());
        cands.push((prio, name.clone()));
    }
    if names.contains("bap-duplex") {
        return "bap-duplex".to_string();
    }
    if !preferred.is_empty() && names.contains(preferred) {
        return preferred.to_string();
    }
    cands.sort_by(|a, b| b.0.cmp(&a.0).then_with(|| b.1.cmp(&a.1)));
    cands.into_iter().next().map(|(_, n)| n).unwrap_or_default()
}

fn bluez_address(card: &Value) -> String {
    if let Some(addr) = card.pointer("/properties/api.bluez5.address").and_then(Value::as_str) {
        if !addr.is_empty() {
            return addr.to_ascii_uppercase();
        }
    }
    let name = card.get("name").and_then(Value::as_str).unwrap_or("");
    if let Some(rest) = name.strip_prefix("bluez_card.") {
        return rest.replace('_', ":").to_ascii_uppercase();
    }
    String::new()
}

fn sink_volume_percent(sink: Option<&Value>) -> Option<i64> {
    let vol = sink?.get("volume")?.as_object()?;
    for ch in vol.values() {
        if let Some(s) = ch.get("value_percent").and_then(Value::as_str) {
            if let Ok(p) = s.trim_end_matches('%').trim().parse::<i64>() {
                return Some(p);
            }
        }
    }
    None
}

fn movable_sink_input(si: &Value) -> bool {
    let props = si.get("properties");
    if props.and_then(|p| p.get("node.dont-reconnect")).and_then(Value::as_str).is_some_and(|s| s.eq_ignore_ascii_case("true")) {
        return false;
    }
    if props.and_then(|p| p.get("node.virtual")).and_then(Value::as_str).is_some_and(|s| s.eq_ignore_ascii_case("true")) {
        return false;
    }
    let media = props.and_then(|p| p.get("media.name")).and_then(Value::as_str).unwrap_or("");
    if media.contains("Combined Sound output") || media.starts_with("output.CombinedStereo") {
        return false;
    }
    let node_name = props.and_then(|p| p.get("node.name")).and_then(Value::as_str).unwrap_or("");
    !node_name.starts_with("output.CombinedStereo")
}

fn busctl_get_prop(path: &str, iface: &str, prop: &str) -> Option<String> {
    let (ok, out) = run_cmd(&["busctl", "get-property", "org.bluez", path, iface, prop])?;
    if ok { Some(out) } else { None }
}

fn device_supports_le_audio(path: &str) -> bool {
    if path.is_empty() {
        return false;
    }
    busctl_get_prop(path, "org.bluez.Device1", "UUIDs")
        .is_some_and(|s| s.to_ascii_lowercase().contains(BAP_ASCS_UUID))
}

fn set_preferred_bearer(path: &str, bearer: &str) -> bool {
    if path.is_empty() || !matches!(bearer, "le" | "bredr" | "last-seen") {
        return false;
    }
    if busctl_get_prop(path, "org.bluez.Device1", "PreferredBearer")
        .is_some_and(|s| s.contains(&format!("\"{bearer}\"")))
    {
        return true;
    }
    run_cmd(&[
        "busctl",
        "set-property",
        "org.bluez",
        path,
        "org.bluez.Device1",
        "PreferredBearer",
        "s",
        bearer,
    ])
    .is_some_and(|(ok, _)| ok)
}

fn is_bearer_connected(path: &str, iface: &str) -> bool {
    busctl_get_prop(path, iface, "Connected")
        .is_some_and(|s| s.to_ascii_lowercase().contains("true"))
}

fn connect_best_bearer(path: &str) {
    if path.is_empty() {
        return;
    }
    if device_supports_le_audio(path) {
        set_preferred_bearer(path, "le");
        let _ = run_cmd(&["busctl", "call", "--timeout=8", "org.bluez", path, "org.bluez.Bearer.LE1", "Connect"]);
        if is_bearer_connected(path, "org.bluez.Bearer.LE1") {
            return;
        }
        log_msg(&format!("{path}: LE1 connect did not come up; falling back to Classic BREDR1"));
        set_preferred_bearer(path, "bredr");
        let _ = run_cmd(&["busctl", "call", "--timeout=10", "org.bluez", path, "org.bluez.Bearer.BREDR1", "Connect"]);
        let _ = run_cmd(&["busctl", "call", "--timeout=8", "org.bluez", path, "org.bluez.Device1", "ConnectProfile", "s", A2DP_SINK_UUID]);
    } else {
        let _ = run_cmd(&["busctl", "call", "--timeout=10", "org.bluez", path, "org.bluez.Device1", "Connect"]);
    }
}

fn bluetoothd_pid() -> String {
    run_cmd(&["pidof", "bluetoothd"])
        .filter(|(ok, _)| *ok)
        .map(|(_, s)| s.trim().to_string())
        .unwrap_or_default()
}

fn list_adapters() -> Vec<(String, String, bool)> {
    let Some((true, out)) = run_cmd(&["busctl", "tree", "--list", "org.bluez"]) else {
        return Vec::new();
    };
    let mut res = Vec::new();
    for line in out.lines() {
        let path = line.trim();
        if path.matches('/').count() == 3 && path.contains("/hci") {
            let addr = busctl_get_prop(path, "org.bluez.Adapter1", "Address")
                .and_then(|s| s.split('"').nth(1).map(|a| a.to_ascii_uppercase()))
                .unwrap_or_default();
            let powered = busctl_get_prop(path, "org.bluez.Adapter1", "Powered")
                .is_some_and(|s| s.contains("true"));
            res.push((path.to_string(), addr, powered));
        }
    }
    res
}

fn adapters_powered(adapters: &[(String, String, bool)], off: &HashSet<String>) -> bool {
    let wanted: Vec<_> = adapters.iter().filter(|(_, a, _)| !off.contains(a)).collect();
    !wanted.is_empty() && wanted.iter().all(|(_, _, p)| *p)
}

struct CardState {
    announced: bool,
    last_a2dp: String,
    off_since: Option<Instant>,
    hfp_idle_since: Option<Instant>,
    last_connect_try: Option<Instant>,
    last_codec_fix: Option<Instant>,
    a2dp_volume: Option<i64>,
    hfp_synced_sink: Option<i64>,
}

struct ReconnectJob {
    path: String,
    until: Instant,
    next: Instant,
}

struct Guard {
    cfg: ConfigCache,
    cards: HashMap<String, CardState>,
    started: bool,
    bt_pid: String,
    powered: bool,
    last_stack_event: Option<Instant>,
    recent_disconnects: HashMap<String, (Instant, String)>,
    reconnect: HashMap<String, ReconnectJob>,
    paths: HashMap<String, String>,
    verified_pairable: HashSet<String>,
    verified_bearers: HashMap<String, String>,
}

impl Guard {
    fn new() -> Self {
        let mut cfg = ConfigCache::new();
        let adapters = list_adapters();
        let powered = adapters_powered(&adapters, cfg.disabled_adapters());
        Self {
            cfg,
            cards: HashMap::new(),
            started: false,
            bt_pid: bluetoothd_pid(),
            powered,
            last_stack_event: None,
            recent_disconnects: HashMap::new(),
            reconnect: HashMap::new(),
            paths: HashMap::new(),
            verified_pairable: HashSet::new(),
            verified_bearers: HashMap::new(),
        }
    }

    fn needs_fast_poll(&self) -> bool {
        !self.recent_disconnects.is_empty()
            || !self.reconnect.is_empty()
            || self.cards.values().any(|st| {
                st.off_since.is_some() || st.hfp_idle_since.is_some() || !st.announced
            })
    }

    fn watch_stack(&mut self, now: Instant) {
        let off = self.cfg.disabled_adapters().clone();
        let adapters = list_adapters();
        let active_paths: HashSet<String> = adapters
            .iter()
            .filter(|(_, a, p)| !off.contains(a) && *p)
            .map(|(path, _, _)| path.clone())
            .collect();
        self.verified_pairable.retain(|p| active_paths.contains(p));
        for (path, addr, powered) in &adapters {
            if off.contains(addr) {
                if *powered {
                    log_msg(&format!("powering off disabled adapter {addr} ({path})"));
                    let _ = run_cmd(&["busctl", "set-property", "org.bluez", path, "org.bluez.Adapter1", "Powered", "b", "false"]);
                }
                continue;
            }
            if !*powered || self.verified_pairable.contains(path) {
                continue;
            }
            if let Some(p) = busctl_get_prop(path, "org.bluez.Adapter1", "Pairable") {
                let low = p.to_ascii_lowercase();
                if low.contains("false") {
                    log_msg(&format!("enabling Pairable on adapter {addr} ({path})"));
                    let _ = run_cmd(&["busctl", "set-property", "org.bluez", path, "org.bluez.Adapter1", "PairableTimeout", "u", "0"]);
                    if run_cmd(&["busctl", "set-property", "org.bluez", path, "org.bluez.Adapter1", "Pairable", "b", "true"])
                        .is_some_and(|(ok, _)| ok)
                    {
                        self.verified_pairable.insert(path.clone());
                    }
                } else if low.contains("true") {
                    self.verified_pairable.insert(path.clone());
                }
            }
        }

        let pid = bluetoothd_pid();
        let powered = adapters_powered(&adapters, &off);
        if pid != self.bt_pid || powered != self.powered {
            if pid != self.bt_pid {
                log_msg(&format!("bluetoothd restarted ({} -> {})", self.bt_pid, pid));
                self.verified_pairable.clear();
                self.verified_bearers.clear();
            } else {
                log_msg(&format!("adapter power changed (all powered: {powered})"));
                self.verified_pairable.clear();
            }
            self.last_stack_event = Some(now);
            self.bt_pid = pid;
            self.powered = powered;
        }

        let disc_keys: Vec<String> = self.recent_disconnects.keys().cloned().collect();
        for card in disc_keys {
            let (t, path) = self.recent_disconnects[&card].clone();
            let near_stack = self.last_stack_event.is_some_and(|ev| {
                let diff = if now >= ev { now.duration_since(ev) } else { ev.duration_since(now) };
                let d_t = if t >= ev { t.duration_since(ev) } else { ev.duration_since(t) };
                diff.as_secs_f64() <= STACK_EVENT_WINDOW_S || d_t.as_secs_f64() <= STACK_EVENT_WINDOW_S
            });
            if near_stack {
                log_msg(&format!("{card}: dropped by Bluetooth stack reset, will reconnect"));
                self.reconnect.insert(
                    card.clone(),
                    ReconnectJob {
                        path,
                        until: now + Duration::from_secs_f64(RECONNECT_FOR_S),
                        next: now,
                    },
                );
                self.recent_disconnects.remove(&card);
            } else if now.duration_since(t).as_secs_f64() > STACK_EVENT_WINDOW_S {
                self.recent_disconnects.remove(&card);
            }
        }

        let job_keys: Vec<String> = self.reconnect.keys().cloned().collect();
        for card in job_keys {
            let expired = self.reconnect[&card].until < now;
            if expired {
                log_msg(&format!("{card}: reconnect window expired"));
                self.reconnect.remove(&card);
            } else if now >= self.reconnect[&card].next {
                let job = self.reconnect.get_mut(&card).unwrap();
                job.next = now + CONNECT_RETRY_S;
                let dev_path = job.path.clone();
                thread::spawn(move || connect_best_bearer(&dev_path));
            }
        }
    }

    fn set_profile(card: &str, profile: &str, why: &str) {
        log_msg(&format!("{card}: -> {profile} ({why})"));
        let _ = run_cmd(&["pactl", "set-card-profile", card, profile]);
    }

    fn announce(card_name: &str, addr: &str, sinks: &[Value], sources: &[Value]) -> bool {
        let mac = addr.replace(':', "_").to_ascii_uppercase();
        let prefix = format!("BLUEZ_OUTPUT.{mac}");
        let Some(sink_name) = sinks
            .iter()
            .filter_map(|s| s.get("name").and_then(Value::as_str))
            .find(|n| n.to_ascii_uppercase().starts_with(&prefix))
        else {
            return false;
        };
        log_msg(&format!("{card_name}: connected -> default output {sink_name}, moving playback"));
        let _ = run_cmd(&["pactl", "set-default-sink", sink_name]);
        for si in pactl_json("sink-inputs") {
            if movable_sink_input(&si) {
                if let Some(idx) = si.get("index").and_then(Value::as_i64) {
                    let _ = run_cmd(&["pactl", "move-sink-input", &idx.to_string(), sink_name]);
                }
            }
        }
        let p1 = format!("BLUEZ_INPUT.{mac}");
        let p2 = format!("BLUEZ_INPUT.{}", addr.to_ascii_uppercase());
        if let Some(src_name) = sources
            .iter()
            .filter_map(|s| s.get("name").and_then(Value::as_str))
            .find(|n| {
                let up = n.to_ascii_uppercase();
                (up.starts_with(&p1) || up.starts_with(&p2)) && !n.ends_with(".monitor")
            })
        {
            let _ = run_cmd(&["pactl", "set-default-source", src_name]);
        }
        true
    }

    fn tick(&mut self) {
        let now = Instant::now();
        let cards: Vec<Value> = pactl_json("cards")
            .into_iter()
            .filter(|c| c.get("name").and_then(Value::as_str).is_some_and(|n| n.starts_with("bluez_card.")))
            .collect();
        let active_paths: HashSet<String> = cards
            .iter()
            .filter_map(|c| c.pointer("/properties/api.bluez5.path").and_then(Value::as_str).map(String::from))
            .collect();
        self.verified_bearers.retain(|p, _| active_paths.contains(p));

        let (sinks, sources, outputs, src_by_idx) = if !cards.is_empty() {
            let sk = pactl_json("sinks");
            let sr = pactl_json("sources");
            let any_hfp = cards.iter().any(|c| is_hfp(c.get("active_profile").and_then(Value::as_str).unwrap_or("")));
            let (outs, map) = if any_hfp {
                let o = pactl_json("source-outputs");
                let m: HashMap<i64, String> = sr
                    .iter()
                    .filter_map(|s| Some((s.get("index")?.as_i64()?, s.get("name")?.as_str()?.to_string())))
                    .collect();
                (o, m)
            } else {
                (Vec::new(), HashMap::new())
            };
            (sk, sr, outs, map)
        } else {
            (Vec::new(), Vec::new(), Vec::new(), HashMap::new())
        };

        self.watch_stack(now);
        let mut seen = HashSet::new();
        for card in &cards {
            let name = card.get("name").and_then(Value::as_str).unwrap_or("").to_string();
            seen.insert(name.clone());
            self.reconnect.remove(&name);
            let path = card.pointer("/properties/api.bluez5.path").and_then(Value::as_str).unwrap_or("").to_string();
            if !path.is_empty() {
                self.paths.insert(name.clone(), path.clone());
            }
            let addr = bluez_address(card);
            let profile = card.get("active_profile").and_then(Value::as_str).unwrap_or("").to_string();
            let empty_map = serde_json::Map::new();
            let profiles = card.get("profiles").and_then(Value::as_object).unwrap_or(&empty_map);

            if !path.is_empty() {
                let desired = if profile.starts_with("bap") {
                    "le"
                } else if profile.starts_with("a2dp") {
                    "bredr"
                } else {
                    ""
                };
                if !desired.is_empty() && self.verified_bearers.get(&path).map(String::as_str) != Some(desired) {
                    if set_preferred_bearer(&path, desired) {
                        self.verified_bearers.insert(path.clone(), desired.to_string());
                    }
                }
            }

            let st = self.cards.entry(name.clone()).or_insert_with(|| {
                log_msg(&format!("{name}: tracking ({profile})"));
                CardState {
                    announced: !self.started,
                    last_a2dp: String::new(),
                    off_since: None,
                    hfp_idle_since: None,
                    last_connect_try: None,
                    last_codec_fix: None,
                    a2dp_volume: None,
                    hfp_synced_sink: None,
                }
            });

            let sink_prefix = format!("BLUEZ_OUTPUT.{}", addr.replace(':', "_"));
            let sink = sinks.iter().find(|s| {
                s.get("name")
                    .and_then(Value::as_str)
                    .is_some_and(|n| n.to_ascii_uppercase().starts_with(&sink_prefix))
            });

            if is_a2dp(&profile) {
                st.off_since = None;
                st.hfp_idle_since = None;
                st.hfp_synced_sink = None;
                st.last_a2dp = profile.clone();
                if let Some(vol) = sink_volume_percent(sink) {
                    st.a2dp_volume = Some(vol);
                }
                if profile == "bap-sink" && best_a2dp_profile(profiles, "") == "bap-duplex" {
                    Self::set_profile(&name, "bap-duplex", "enable permanent 48kHz+32kHz LE Audio full-duplex");
                    st.announced = false;
                }
                let codec = sink
                    .and_then(|s| s.pointer("/properties/api.bluez5.codec"))
                    .and_then(Value::as_str)
                    .unwrap_or("")
                    .to_ascii_lowercase();
                if matches!(codec.as_str(), "ldac" | "aac")
                    && st.last_codec_fix.is_none_or(|t| now.duration_since(t) > Duration::from_secs(1))
                {
                    st.last_codec_fix = Some(now);
                    let target = best_a2dp_profile(profiles, "");
                    if !target.is_empty() && target != profile {
                        Self::set_profile(&name, &target, &format!("{} plays silence on WH-1000XM6", codec.to_ascii_uppercase()));
                    }
                }
                if !st.announced {
                    st.announced = Self::announce(&name, &addr, &sinks, &sources);
                }
            } else if profile == "off" {
                st.hfp_idle_since = None;
                let since = *st.off_since.get_or_insert(now);
                if now.duration_since(since) >= OFF_GRACE_S {
                    let target = best_a2dp_profile(profiles, &st.last_a2dp);
                    if !target.is_empty() {
                        Self::set_profile(&name, &target, "headset connected but audio was off");
                        st.off_since = Some(now);
                    } else if !path.is_empty()
                        && st.last_connect_try.is_none_or(|t| now.duration_since(t) >= CONNECT_RETRY_S)
                    {
                        st.last_connect_try = Some(now);
                        log_msg(&format!("{name}: audio profile missing, reconnecting best bearer"));
                        connect_best_bearer(&path);
                    }
                }
            } else if is_hfp(&profile) {
                st.off_since = None;
                if let (Some(sk), Some(target_vol)) = (sink, st.a2dp_volume) {
                    let idx = sk.get("index").and_then(Value::as_i64);
                    if st.hfp_synced_sink != idx {
                        st.hfp_synced_sink = idx;
                        let cur_vol = sink_volume_percent(Some(sk));
                        if cur_vol != Some(target_vol) {
                            if let Some(sname) = sk.get("name").and_then(Value::as_str) {
                                log_msg(&format!("{name}: call-mode volume {cur_vol:?}% -> {target_vol}% (match stereo)"));
                                let _ = run_cmd(&["pactl", "set-sink-volume", sname, &format!("{target_vol}%")]);
                            }
                        }
                    }
                }
                let mic_busy = outputs.iter().any(|o| {
                    !addr.is_empty()
                        && o.get("source")
                            .and_then(Value::as_i64)
                            .and_then(|id| src_by_idx.get(&id))
                            .is_some_and(|sn| sn.to_ascii_uppercase().contains(&addr))
                });
                if mic_busy {
                    st.hfp_idle_since = None;
                } else {
                    let since = *st.hfp_idle_since.get_or_insert(now);
                    if now.duration_since(since) >= HFP_IDLE_GRACE_S {
                        let target = best_a2dp_profile(profiles, &st.last_a2dp);
                        if !target.is_empty() {
                            Self::set_profile(&name, &target, "call mode with no mic users");
                        }
                        st.hfp_idle_since = Some(now);
                    }
                }
            }
        }

        let gone: Vec<String> = self
            .cards
            .keys()
            .filter(|k| !seen.contains(*k))
            .cloned()
            .collect();
        for g in gone {
            log_msg(&format!("{g}: disconnected"));
            self.cards.remove(&g);
            if let Some(p) = self.paths.get(&g).cloned() {
                self.recent_disconnects.insert(g, (now, p));
            }
        }
        self.started = true;
    }
}

pub fn run() -> Result<(), String> {
    let wake_fd = unsafe { libc::eventfd(0, libc::EFD_NONBLOCK | libc::EFD_CLOEXEC) };
    if wake_fd < 0 {
        return Err("failed to create eventfd".to_string());
    }

    let dbus_ready = Arc::new(AtomicI32::new(0));
    let dbus_ready_bg = Arc::clone(&dbus_ready);
    thread::Builder::new()
        .name("bluez-agent".into())
        .spawn(move || unsafe {
            ii_bluez_agent_run(wake_fd, dbus_ready_bg.as_ptr());
        })
        .map_err(|e| e.to_string())?;

    let pactl_live = Arc::new(AtomicBool::new(false));
    let pactl_live_bg = Arc::clone(&pactl_live);
    thread::Builder::new()
        .name("pactl-sub".into())
        .spawn(move || loop {
            if let Ok(mut child) = Command::new("pactl")
                .arg("subscribe")
                .stdout(Stdio::piped())
                .stderr(Stdio::null())
                .spawn()
            {
                pactl_live_bg.store(true, Ordering::Release);
                if let Some(stdout) = child.stdout.take() {
                    let reader = BufReader::new(stdout);
                    for line in reader.lines().map_while(Result::ok) {
                        if line.contains("card")
                            || line.contains("'new' on sink")
                            || line.contains("'remove' on sink")
                            || line.contains("source-output")
                        {
                            signal_eventfd(wake_fd);
                        }
                    }
                }
                let _ = child.wait();
                pactl_live_bg.store(false, Ordering::Release);
            }
            thread::sleep(Duration::from_secs(2));
        })
        .map_err(|e| e.to_string())?;

    let mut guard = Guard::new();
    log_msg("started");

    loop {
        guard.tick();
        let wait = if guard.needs_fast_poll() {
            POLL_S
        } else if dbus_ready.load(Ordering::Acquire) == 1 && pactl_live.load(Ordering::Acquire) {
            EVENT_IDLE_POLL_S
        } else {
            IDLE_POLL_S
        };
        let mut pfd = libc::pollfd {
            fd: wake_fd,
            events: libc::POLLIN,
            revents: 0,
        };
        let rc = unsafe { libc::poll(&mut pfd, 1, wait.as_millis() as libc::c_int) };
        if rc > 0 {
            thread::sleep(Duration::from_millis(150));
            drain_eventfd(wake_fd);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn prefers_bap_duplex_and_skips_ldac_aac() {
        let profiles: serde_json::Map<String, Value> = serde_json::from_value(serde_json::json!({
            "a2dp-sink-ldac": { "available": "yes", "priority": 900, "description": "LDAC" },
            "a2dp-sink-aac": { "available": "yes", "priority": 800, "description": "AAC" },
            "a2dp-sink-sbc_xq": { "available": "yes", "priority": 100, "description": "SBC-XQ" },
            "bap-sink": { "available": "yes", "priority": 50, "description": "LE Audio Sink" },
            "bap-duplex": { "available": "yes", "priority": 10, "description": "LE Audio Duplex" }
        }))
        .unwrap();
        assert_eq!(best_a2dp_profile(&profiles, "a2dp-sink-sbc_xq"), "bap-duplex");
        assert!(is_a2dp("bap-duplex"));
        assert!(is_hfp("headset-head-unit-msbc"));
    }
}

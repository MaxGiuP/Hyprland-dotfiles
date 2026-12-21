use serde_json::{json, Value};
use std::{
    fs,
    io::{Read, Seek, SeekFrom},
    os::unix::fs::OpenOptionsExt,
    os::unix::fs::{MetadataExt, PermissionsExt},
    path::{Path, PathBuf},
    time::{SystemTime, UNIX_EPOCH},
};
fn provider(exe: &str, args: &[&str]) -> Option<&'static str> {
    let names = ["hermes", "codex", "claude", "gemini", "opencode", "aider"];
    if let Some(p) = names.iter().find(|p| **p == exe) {
        return Some(p);
    }
    let script = args.first().copied().unwrap_or("");
    if exe.starts_with("python") {
        if script.ends_with("/hermes_cli/main.py")
            || Path::new(script).file_name()?.to_str()? == "hermes"
        {
            return Some("hermes");
        }
        if Path::new(script).file_name()?.to_str()? == "aider"
            || (script == "-m" && args.get(1) == Some(&"aider"))
        {
            return Some("aider");
        }
    }
    if exe == "node" {
        for (marker, p) in [
            ("/@openai/codex/", "codex"),
            ("/@anthropic-ai/claude-code/", "claude"),
            ("/@google/gemini-cli/", "gemini"),
            ("/opencode-ai/", "opencode"),
        ] {
            if script.contains(marker) {
                return Some(p);
            }
        }
    }
    None
}
fn bounded(path: &Path, limit: u64) -> Option<Vec<u8>> {
    let m = fs::symlink_metadata(path).ok()?;
    if !m.is_file() || m.uid() != unsafe { libc::getuid() } || m.len() > limit {
        return None;
    }
    let mut b = Vec::new();
    fs::OpenOptions::new()
        .read(true)
        .custom_flags(libc::O_NOFOLLOW)
        .open(path)
        .ok()?
        .take(limit + 1)
        .read_to_end(&mut b)
        .ok()?;
    if b.len() as u64 > limit {
        return None;
    }
    Some(b)
}
fn stat(path: &Path) -> Option<(u32, u64, char)> {
    let s = String::from_utf8(bounded(&path.join("stat"), 4096)?).ok()?;
    let fields: Vec<_> = s.get(s.rfind(')')? + 2..)?.split_whitespace().collect();
    Some((
        fields.get(1)?.parse().ok()?,
        fields.get(19)?.parse().ok()?,
        fields.first()?.chars().next()?,
    ))
}
fn now() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_secs()
}
fn scan(procroot: &Path) -> Vec<Value> {
    let mut rows = Vec::new();
    let mut wrappers = Vec::new();
    let Ok(entries) = fs::read_dir(procroot) else {
        return rows;
    };
    for e in entries.take(8192).flatten() {
        let path = e.path();
        let Ok(pid) = e.file_name().to_string_lossy().parse::<u32>() else {
            continue;
        };
        let Some((parent, start, state)) = stat(&path) else {
            continue;
        };
        if state == 'Z' || state == 'X' {
            continue;
        }
        let Ok(exe) = fs::read_link(path.join("exe")) else {
            continue;
        };
        let exe = exe.file_name().and_then(|s| s.to_str()).unwrap_or("");
        let Some(bytes) = bounded(&path.join("cmdline"), 32768) else {
            continue;
        };
        let args: Vec<_> = bytes
            .split(|b| *b == 0)
            .filter_map(|b| std::str::from_utf8(b).ok())
            .collect();
        let Some(p) = provider(exe, args.get(1..).unwrap_or(&[])) else {
            continue;
        };
        if exe != p {
            wrappers.push(pid as u64);
        }
        let mut ancestors = vec![pid];
        let mut cursor = parent;
        for _ in 0..32 {
            if cursor == 0 || ancestors.contains(&cursor) {
                break;
            }
            ancestors.push(cursor);
            let Some((next, _, _)) = stat(&procroot.join(cursor.to_string())) else {
                break;
            };
            cursor = next;
        }
        rows.push(json!({"id":format!("process:{pid}:{start}"),"provider":p,"pid":pid,"parentPid":parent,"ancestors":ancestors,"start":start,"status":"running","kind":"process"}));
        if rows.len() >= 256 {
            break;
        }
    }
    // Only the nearest recognised wrapper owns its native worker. Native-to-native
    // ancestry and nested wrappers represent independently spawned agents.
    let inventory = rows.clone();
    rows.retain(|row| {
        if wrappers.contains(&row["pid"].as_u64().unwrap()) {
            return true;
        }
        let parent = row["ancestors"]
            .as_array()
            .unwrap()
            .iter()
            .skip(1)
            .find_map(|pid| inventory.iter().find(|r| r["pid"] == *pid));
        !parent
            .map(|p| {
                wrappers.contains(&p["pid"].as_u64().unwrap())
                    && p["provider"] == row["provider"]
                    && p["start"].as_u64() <= row["start"].as_u64()
            })
            .unwrap_or(false)
    });
    rows.sort_by_key(|v| v["pid"].as_u64());
    rows
}
fn token(s: &str) -> bool {
    !s.is_empty()
        && s.len() <= 64
        && s.bytes()
            .all(|b| b.is_ascii_alphanumeric() || b"_-".contains(&b))
}
fn valid_registration(v: &Value, procroot: &Path, time: u64) -> bool {
    let Some(object) = v.as_object() else {
        return false;
    };
    if object.keys().any(|k| {
        ![
            "id",
            "provider",
            "pid",
            "start",
            "expires",
            "status",
            "kind",
            "parentPid",
        ]
        .contains(&k.as_str())
    }) {
        return false;
    }
    if object
        .get("kind")
        .map(|k| !["child", "process"].contains(&k.as_str().unwrap_or("")))
        .unwrap_or(false)
        || object
            .get("status")
            .map(|s| !["running", "working", "waiting"].contains(&s.as_str().unwrap_or("")))
            .unwrap_or(false)
        || object
            .get("parentPid")
            .map(|p| {
                p.as_u64()
                    .filter(|p| *p > 0 && *p <= u32::MAX as u64)
                    .is_none()
            })
            .unwrap_or(false)
    {
        return false;
    }
    let Some(id) = v["id"].as_str() else {
        return false;
    };
    let Some(p) = v["provider"].as_str() else {
        return false;
    };
    let Some(pid) = v["pid"]
        .as_u64()
        .filter(|p| *p > 0 && *p <= u32::MAX as u64)
    else {
        return false;
    };
    let Some(exp) = v["expires"].as_u64() else {
        return false;
    };
    token(id)
        && token(p)
        && exp > time
        && exp <= time + 300
        && stat(&procroot.join(pid.to_string()))
            .map(|(_, s, z)| Some(s) == v["start"].as_u64() && z != 'Z' && z != 'X')
            .unwrap_or(false)
        && ["running", "working", "waiting"].contains(&v["status"].as_str().unwrap_or("running"))
}
fn registrations(rows: &mut Vec<Value>, dir: &Path, procroot: &Path) {
    let Ok(entries) = fs::read_dir(dir) else {
        return;
    };
    for e in entries.take(128).flatten() {
        let Some(b) = bounded(&e.path(), 4096) else {
            continue;
        };
        let Ok(v) = serde_json::from_slice::<Value>(&b) else {
            continue;
        };
        if !valid_registration(&v, procroot, now()) {
            continue;
        }
        if v["kind"] != "child" {
            if let Some(r) = rows
                .iter_mut()
                .find(|r| r["pid"] == v["pid"] && r["start"] == v["start"])
            {
                r["status"] = json!(v["status"].as_str().unwrap_or("running"));
                continue;
            }
        }
        rows.push(json!({"id":format!("registered:{}:{}:{}",v["pid"],v["start"],v["id"].as_str().unwrap()),"provider":v["provider"],"pid":v["pid"],"parentPid":v["parentPid"].as_u64().unwrap_or(0),"start":v["start"],"status":v["status"].as_str().unwrap_or("running"),"kind":if v["kind"]=="child"{"child"}else{"process"}}));
    }
}
fn delegation(rows: &mut Vec<Value>, home: &Path) {
    // Manifests carry no owner PID or heartbeat. Recent log activity is a bounded observation,
    // never claimed to be proof that an in-process child is still alive.
    let Ok(entries) = fs::read_dir(home.join("cache/delegation/live")) else {
        return;
    };
    let mut dirs: Vec<_> = entries
        .take(1024)
        .flatten()
        .map(|e| e.path())
        .filter(|p| {
            p.file_name()
                .and_then(|s| s.to_str())
                .map(token)
                .unwrap_or(false)
        })
        .collect();
    dirs.sort_by_key(|p| std::cmp::Reverse(fs::metadata(p).and_then(|m| m.modified()).ok()));
    for d in dirs.into_iter().take(32) {
        if !fs::symlink_metadata(&d)
            .map(|m| m.is_dir() && m.uid() == unsafe { libc::getuid() })
            .unwrap_or(false)
        {
            continue;
        }
        let Some(b) = bounded(&d.join("manifest.json"), 65536) else {
            continue;
        };
        let Ok(v) = serde_json::from_slice::<Value>(&b) else {
            continue;
        };
        if !v["completed"].is_null() {
            continue;
        }
        let Some(tasks) = v["tasks"].as_array() else {
            continue;
        };
        for task in tasks.iter().take(32) {
            if task["status"] != "running" {
                continue;
            }
            let Some(i) = task["index"].as_u64().filter(|i| *i < 256) else {
                continue;
            };
            let p = d.join(format!("task-{i}.log"));
            let Ok(m) = fs::symlink_metadata(&p) else {
                continue;
            };
            if !m.is_file() || m.uid() != unsafe { libc::getuid() } {
                continue;
            }
            let age = m
                .modified()
                .ok()
                .and_then(|t| SystemTime::now().duration_since(t).ok())
                .map(|t| t.as_secs())
                .unwrap_or(u64::MAX);
            if age > 120 {
                continue;
            }
            let Ok(mut f) = fs::OpenOptions::new()
                .read(true)
                .custom_flags(libc::O_NOFOLLOW)
                .open(p)
            else {
                continue;
            };
            let _ = f.seek(SeekFrom::End(-(m.len().min(2048) as i64)));
            let mut tail = String::new();
            if f.take(2048).read_to_string(&mut tail).is_err() {
                continue;
            }
            if tail
                .lines()
                .any(|l| l.get(9..18).map(|r| r.trim() == "final").unwrap_or(false))
            {
                continue;
            }
            rows.push(json!({"id":format!("hermes:{}:{i}",d.file_name().unwrap().to_string_lossy()),"provider":"hermes","pid":0,"parentPid":0,"status":"recent","kind":"child"}));
        }
    }
}
fn installed(name: &str) -> Option<PathBuf> {
    std::env::var_os("PATH").and_then(|p| {
        std::env::split_paths(&p).map(|d| d.join(name)).find(|p| {
            p.is_file()
                && fs::metadata(p)
                    .map(|m| m.permissions().mode() & 0o111 != 0)
                    .unwrap_or(false)
        })
    })
}
fn registry() -> PathBuf {
    std::env::var_os("XDG_RUNTIME_DIR")
        .map(PathBuf::from)
        .unwrap_or_else(|| {
            std::env::temp_dir().join(format!("agent-desk-{}", unsafe { libc::getuid() }))
        })
        .join("agent-desk")
}
fn main() {
    let args: Vec<_> = std::env::args().collect();
    let result = (|| -> Result<(), String> {
        match args.get(1).map(String::as_str).unwrap_or("scan") {
            "scan" => {
                let mut rows = scan(Path::new("/proc"));
                registrations(&mut rows, &registry(), Path::new("/proc"));
                let home = std::env::var_os("HERMES_HOME")
                    .map(PathBuf::from)
                    .unwrap_or_else(|| {
                        PathBuf::from(std::env::var_os("HOME").unwrap_or_default()).join(".hermes")
                    });
                delegation(&mut rows, &home);
                let providers:Vec<_>=["hermes","codex","claude","gemini","opencode","aider"].into_iter().map(|p|json!({"id":p,"installed":installed(p).is_some(),"resume":matches!(p,"hermes"|"codex"|"claude")})).collect();
                println!("{}", json!({"sessions":rows,"providers":providers}));
            }
            "register" => {
                let mut b = String::new();
                std::io::stdin()
                    .take(4097)
                    .read_to_string(&mut b)
                    .map_err(|_| "read failed")?;
                if b.len() > 4096 {
                    return Err("record too large".into());
                }
                let v: Value = serde_json::from_str(&b).map_err(|_| "invalid JSON")?;
                if !valid_registration(&v, Path::new("/proc"), now()) {
                    return Err("invalid or expired registration".into());
                }
                let dir = registry();
                fs::create_dir_all(&dir).map_err(|_| "registry unavailable")?;
                let metadata = fs::symlink_metadata(&dir).map_err(|_| "registry unavailable")?;
                if !metadata.is_dir() || metadata.uid() != unsafe { libc::getuid() } {
                    return Err("unsafe registry".into());
                }
                fs::set_permissions(&dir, fs::Permissions::from_mode(0o700))
                    .map_err(|_| "registry permissions")?;
                let dest = dir.join(format!(
                    "{}-{}-{}.json",
                    v["pid"],
                    v["start"],
                    v["id"].as_str().unwrap()
                ));
                let tmp = dest.with_extension("tmp");
                {
                    use std::io::Write;
                    let mut file = fs::OpenOptions::new()
                        .write(true)
                        .create(true)
                        .truncate(true)
                        .mode(0o600)
                        .custom_flags(libc::O_NOFOLLOW)
                        .open(&tmp)
                        .map_err(|_| "write failed")?;
                    file.write_all(b.as_bytes()).map_err(|_| "write failed")?;
                }
                fs::set_permissions(&tmp, fs::Permissions::from_mode(0o600))
                    .map_err(|_| "permissions failed")?;
                fs::rename(tmp, dest).map_err(|_| "rename failed")?;
            }
            "launch" => {
                let p = args.get(2).ok_or("provider required")?;
                if !["hermes", "codex", "claude", "gemini", "opencode", "aider"]
                    .contains(&p.as_str())
                {
                    return Err("unsupported provider".into());
                }
                let exe = installed(p).ok_or("provider not installed")?;
                let resume = args.get(3).map(String::as_str) == Some("resume");
                let extra = if resume {
                    match p.as_str() {
                        "hermes" => Some("--continue"),
                        "codex" => Some("resume"),
                        "claude" => Some("--continue"),
                        _ => return Err("resume not supported".into()),
                    }
                } else {
                    None
                };
                let (terminal, flags) = [
                    ("kitty", vec!["-1"]),
                    ("foot", vec![]),
                    ("alacritty", vec!["-e"]),
                    ("wezterm", vec!["start", "--"]),
                    ("konsole", vec!["-e"]),
                ]
                .into_iter()
                .find_map(|(p, a)| installed(p).map(|x| (x, a)))
                .ok_or("terminal not installed")?;
                let mut cmd = std::process::Command::new(terminal);
                cmd.args(flags).arg(exe);
                if let Some(a) = extra {
                    cmd.arg(a);
                }
                cmd.spawn().map_err(|_| "launch failed")?;
            }
            _ => return Err("unknown command".into()),
        }
        Ok(())
    })();
    if let Err(e) = result {
        eprintln!("{e}");
        std::process::exit(1)
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn rejects_unrecognized_registration_fields() {
        let pid = std::process::id();
        let (_, start, _) = stat(&Path::new("/proc").join(pid.to_string())).unwrap();
        let mut v = json!({"id":"test","provider":"custom","pid":pid,"start":start,"expires":now()+60,"status":"running"});
        assert!(valid_registration(&v, Path::new("/proc"), now()));
        v["prompt"] = json!("secret");
        assert!(!valid_registration(&v, Path::new("/proc"), now()));
    }
    fn fixture_process(root: &Path, pid: u32, parent: u32, start: u64, exe: &str, args: &[&str]) {
        let dir = root.join(pid.to_string());
        fs::create_dir_all(&dir).unwrap();
        let mut fields = vec!["0".to_string(); 20];
        fields[0] = "S".into();
        fields[1] = parent.to_string();
        fields[19] = start.to_string();
        fs::write(
            dir.join("stat"),
            format!("{pid} (fixture) {}", fields.join(" ")),
        )
        .unwrap();
        let _ = fs::remove_file(dir.join("exe"));
        std::os::unix::fs::symlink(format!("/fixture/{exe}"), dir.join("exe")).unwrap();
        fs::write(dir.join("cmdline"), format!("{exe}\0{}\0", args.join("\0"))).unwrap();
    }
    #[test]
    fn wrapper_worker_is_one_stable_session_not_independent_agents() {
        let root = std::env::temp_dir().join(format!("agent-desk-dedup-{}", std::process::id()));
        fs::create_dir_all(&root).unwrap();
        fixture_process(
            &root,
            100,
            1,
            10,
            "node",
            &["/opt/@openai/codex/bin/codex.js"],
        );
        fixture_process(&root, 101, 100, 11, "codex", &[]);
        fixture_process(&root, 102, 1, 12, "codex", &[]);
        fixture_process(&root, 103, 102, 13, "codex", &[]);
        let first = scan(&root);
        assert_eq!(
            first.len(),
            3,
            "wrapper/native worker must not be counted twice"
        );
        assert_eq!(first[0]["id"], "process:100:10");
        assert_eq!(first, scan(&root), "identity must be stable across scans");
        let registered = root.join("registrations");
        fs::create_dir_all(&registered).unwrap();
        fs::write(registered.join("child.json"), json!({"id":"explicit_child","provider":"codex","pid":101,"start":11,"expires":now()+60,"kind":"child","parentPid":100}).to_string()).unwrap();
        let mut with_child = scan(&root);
        registrations(&mut with_child, &registered, &root);
        assert_eq!(
            with_child.len(),
            4,
            "explicit registered children survive wrapper collapse"
        );
        assert!(with_child
            .iter()
            .any(|r| r["kind"] == "child" && r["pid"] == 101));
        fixture_process(&root, 104, 101, 15, "codex", &[]);
        assert!(
            scan(&root).iter().any(|r| r["pid"] == 104),
            "native worker's spawned agents remain independent"
        );
        fs::remove_dir_all(root.join("104")).unwrap();
        fixture_process(&root, 101, 100, 14, "codex", &[]);
        assert_eq!(
            first,
            scan(&root),
            "worker replacement must preserve wrapper identity"
        );
        fixture_process(
            &root,
            100,
            1,
            20,
            "node",
            &["/opt/@openai/codex/bin/codex.js"],
        );
        let reused = scan(&root);
        assert_eq!(
            reused.len(),
            4,
            "reused newer parent PID is not the old worker's wrapper"
        );
        assert!(reused.iter().any(|r| r["id"] == "process:100:20"));
        fs::remove_dir_all(root).unwrap();
    }
    #[test]
    fn executable_not_prompt_identifies_agents() {
        assert_eq!(
            provider("python3", &["/opt/hermes-agent/hermes_cli/main.py", "chat"]),
            Some("hermes")
        );
        assert_eq!(provider("bash", &["-c", "codex secret prompt"]), None);
        assert_eq!(
            provider(
                "node",
                &["/opt/node_modules/@google/gemini-cli/dist/index.js"]
            ),
            Some("gemini")
        );
        assert_eq!(provider("codex", &[]), Some("codex"));
    }
}

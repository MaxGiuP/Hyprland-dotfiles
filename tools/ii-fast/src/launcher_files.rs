use std::collections::{HashSet, VecDeque};
use std::env;
use std::fs;
use std::os::unix::fs::PermissionsExt;
use std::path::{Component, Path, PathBuf};
use std::time::{Duration, Instant};

const BLOCKED_EXTS: &[&str] = &[".desktop", ".service", ".sh", ".exe", ".appimage"];
const SKIP_DIRS: &[&str] = &["node_modules", "__pycache__", "venv"];

fn home_dir() -> PathBuf {
    env::var_os("HOME")
        .filter(|s| !s.is_empty())
        .map(PathBuf::from)
        .unwrap_or_else(|| PathBuf::from("/"))
}

fn parse_user_dirs(home: &Path) -> Vec<PathBuf> {
    let mut desktop = home.join("Desktop");
    let mut documents = home.join("Documents");
    let mut download = home.join("Downloads");

    let cfg_base = env::var_os("XDG_CONFIG_HOME")
        .filter(|s| !s.is_empty())
        .map(PathBuf::from)
        .unwrap_or_else(|| home.join(".config"));
    let cfg_path = cfg_base.join("user-dirs.dirs");

    if let Ok(text) = fs::read_to_string(cfg_path) {
        for line in text.lines() {
            let (slot, rest) = if let Some(r) = line.strip_prefix("XDG_DESKTOP_DIR=\"$HOME/") {
                (&mut desktop, r)
            } else if let Some(r) = line.strip_prefix("XDG_DOCUMENTS_DIR=\"$HOME/") {
                (&mut documents, r)
            } else if let Some(r) = line.strip_prefix("XDG_DOWNLOAD_DIR=\"$HOME/") {
                (&mut download, r)
            } else {
                continue;
            };
            if let Some(rel) = rest.strip_suffix('"') {
                *slot = home.join(rel);
            }
        }
    }

    let mut seen = HashSet::new();
    let mut out = Vec::new();
    for folder in [desktop, documents, download] {
        if !seen.insert(folder.clone()) {
            continue;
        }
        if !folder.starts_with(home) || folder == home {
            continue;
        }
        let Ok(meta) = fs::symlink_metadata(&folder) else {
            continue;
        };
        if meta.file_type().is_symlink() || !meta.is_dir() {
            continue;
        }
        let Ok(resolved) = fs::canonicalize(&folder) else {
            continue;
        };
        if resolved != folder {
            continue;
        }
        let Ok(rel) = folder.strip_prefix(home) else {
            continue;
        };
        let has_hidden = rel.components().any(|c| match c {
            Component::Normal(s) => s.to_string_lossy().starts_with('.'),
            _ => false,
        });
        if has_hidden {
            continue;
        }
        out.push(folder);
    }
    out
}

fn is_printable(s: &str) -> bool {
    !s.chars().any(|c| c.is_control())
}

pub fn lookup(query: &str, home: &Path) -> Vec<String> {
    let text = query.to_lowercase();
    let text = text.trim();
    let char_len = text.chars().count();
    if !(2..=120).contains(&char_len) {
        return Vec::new();
    }

    let mut hits: Vec<(bool, bool, usize, String)> = Vec::new();
    let mut queue: VecDeque<(PathBuf, usize)> =
        parse_user_dirs(home).into_iter().map(|p| (p, 0)).collect();
    let mut budget: usize = 4000;
    let deadline = Instant::now() + Duration::from_millis(120);

    while let Some((dir, depth)) = queue.pop_front() {
        if budget == 0 || Instant::now() >= deadline {
            break;
        }
        let Ok(entries) = fs::read_dir(&dir) else {
            continue;
        };
        for entry_res in entries {
            let Ok(entry) = entry_res else { continue };
            if budget == 0 || Instant::now() >= deadline {
                break;
            }
            budget -= 1;

            let name_os = entry.file_name();
            let Some(name) = name_os.to_str() else { continue };
            if name.starts_with('.') || !is_printable(name) {
                continue;
            }
            let Ok(ft) = entry.file_type() else { continue };
            if ft.is_symlink() {
                continue;
            }
            let path = entry.path();
            if ft.is_dir() {
                if depth < 2 && !SKIP_DIRS.contains(&name) {
                    queue.push_back((path, depth + 1));
                }
                continue;
            }
            if !ft.is_file() {
                continue;
            }
            let folded = name.to_lowercase();
            if !folded.contains(text) || BLOCKED_EXTS.iter().any(|ext| folded.ends_with(ext)) {
                continue;
            }
            let Ok(meta) = fs::symlink_metadata(&path) else {
                continue;
            };
            if meta.permissions().mode() & 0o111 != 0 {
                continue;
            }
            if let Some(p_str) = path.to_str() {
                hits.push((
                    folded != text,
                    !folded.starts_with(text),
                    name.chars().count(),
                    p_str.to_string(),
                ));
            }
        }
    }

    hits.sort();
    hits.into_iter().take(10).map(|h| h.3).collect()
}

pub fn run(query: &str) -> Result<(), String> {
    let results = lookup(query, &home_dir());
    let out = serde_json::to_string(&results).map_err(|e| e.to_string())?;
    println!("{out}");
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::lookup;
    use std::fs;
    use std::os::unix::fs::{symlink, PermissionsExt};
    use std::path::PathBuf;
    use std::time::{SystemTime, UNIX_EPOCH};

    fn tmp_home(tag: &str) -> PathBuf {
        let nanos = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let dir = std::env::temp_dir().join(format!("ii-fast-lf-{tag}-{nanos}"));
        fs::create_dir_all(&dir).unwrap();
        dir
    }

    #[test]
    fn ranks_and_filters_files_like_python_reference() {
        let home = tmp_home("rank");
        let notes = home.join("Documents/Notes");
        let dl = home.join("Downloads");
        fs::create_dir_all(&notes).unwrap();
        fs::create_dir_all(&dl).unwrap();

        let monday = notes.join("Monday Report.txt");
        let hidden = notes.join(".private Report.txt");
        let pdf = dl.join("report.pdf");
        let desktop = dl.join("report.desktop");
        let exec_file = dl.join("report_bin");
        let link = home.join("Documents/Report link");

        fs::write(&monday, "not for display").unwrap();
        fs::write(&hidden, "x").unwrap();
        fs::write(&pdf, "x").unwrap();
        fs::write(&desktop, "x").unwrap();
        fs::write(&exec_file, "x").unwrap();
        let mut perms = fs::metadata(&exec_file).unwrap().permissions();
        perms.set_mode(0o755);
        fs::set_permissions(&exec_file, perms).unwrap();
        symlink(&monday, &link).unwrap();

        let hits = lookup("Report", &home);
        let names: Vec<_> = hits
            .iter()
            .map(|p| std::path::Path::new(p).file_name().unwrap().to_str().unwrap())
            .collect();
        assert_eq!(names, vec!["report.pdf", "Monday Report.txt"]);
        assert!(lookup("not for display", &home).is_empty());
        assert!(lookup("a", &home).is_empty());

        let _ = fs::remove_dir_all(&home);
    }
}

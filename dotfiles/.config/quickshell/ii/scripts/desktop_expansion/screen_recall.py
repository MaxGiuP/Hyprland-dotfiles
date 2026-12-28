#!/usr/bin/env python3
"""Zero-daemon local OCR screen memory vault (SQLite FTS5).

Privacy guarantees:
- Refuses to capture or index private/incognito/password-manager windows.
- Redacts secrets (private keys, API tokens, passwords) before storing.
- Pipes grim directly into tesseract in memory (no temporary PNG files).
- Database directory is mode 0700 and DB file is mode 0600.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import sqlite3
import stat
import subprocess
import sys
import time

PRIVATE_WINDOW_RE = re.compile(
    r"(incognito|inprivate|private\s+browsing|tor\s+browser|bitwarden|keepass|"
    r"1password|vaultwarden|polkit|hyprlock|pinentry|password|passphrase)",
    re.I,
)
SENSITIVE_TEXT_RE = re.compile(
    r"(-----BEGIN [^\n]*PRIVATE KEY-----[\s\S]*?-----END [^\n]*PRIVATE KEY-----"
    r"|-----BEGIN [^\n]*PRIVATE KEY-----"
    r"|\b(?:ghp_|github_pat_|sk-)[A-Za-z0-9_-]{8,}"
    r"|\bAKIA[A-Z0-9]{16}\b"
    r"|(?P<label>\b(?:password|passwd|secret|token|api[_-]?key|access[_-]?key)\s*[\"']?\s*[:=]\s*)(?P<val>[^\s\"',;]{4,}))",
    re.I,
)
TOKEN_RE = re.compile(r"[A-Za-z0-9_.\-/+]+")
MAX_BODY_CHARS = 12000
MAX_ENTRIES = 1000


def default_db_path() -> Path:
    state = Path(os.environ.get("XDG_STATE_HOME", str(Path.home() / ".local/state")))
    return state / "quickshell/user/screen-recall/recall.sqlite"


def ensure_db(db_path: Path | None = None) -> Path:
    path = db_path or default_db_path()
    path.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
    try:
        os.chmod(path.parent, 0o700)
    except OSError:
        pass
    if path.is_symlink():
        raise ValueError("Refusing to use symlinked recall database")
    conn = sqlite3.connect(str(path), timeout=5)
    try:
        conn.execute(
            """
            CREATE TABLE IF NOT EXISTS entries (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                created_at REAL NOT NULL,
                last_seen REAL NOT NULL,
                app_class TEXT NOT NULL DEFAULT '',
                window_title TEXT NOT NULL DEFAULT '',
                workspace TEXT NOT NULL DEFAULT '',
                source TEXT NOT NULL DEFAULT 'manual',
                text_hash TEXT NOT NULL UNIQUE,
                body TEXT NOT NULL
            )
            """
        )
        conn.execute(
            """
            CREATE VIRTUAL TABLE IF NOT EXISTS entries_fts USING fts5(
                window_title,
                app_class,
                body,
                content='entries',
                content_rowid='id',
                tokenize='unicode61'
            )
            """
        )
        conn.execute(
            """
            CREATE TRIGGER IF NOT EXISTS entries_ai AFTER INSERT ON entries BEGIN
                INSERT INTO entries_fts(rowid, window_title, app_class, body)
                VALUES (new.id, new.window_title, new.app_class, new.body);
            END
            """
        )
        conn.execute(
            """
            CREATE TRIGGER IF NOT EXISTS entries_ad AFTER DELETE ON entries BEGIN
                INSERT INTO entries_fts(entries_fts, rowid, window_title, app_class, body)
                VALUES ('delete', old.id, old.window_title, old.app_class, old.body);
            END
            """
        )
        conn.execute(
            """
            CREATE TRIGGER IF NOT EXISTS entries_au AFTER UPDATE OF window_title, app_class, body ON entries BEGIN
                INSERT INTO entries_fts(entries_fts, rowid, window_title, app_class, body)
                VALUES ('delete', old.id, old.window_title, old.app_class, old.body);
                INSERT INTO entries_fts(rowid, window_title, app_class, body)
                VALUES (new.id, new.window_title, new.app_class, new.body);
            END
            """
        )
        conn.commit()
    finally:
        conn.close()
    try:
        if path.exists():
            info = path.lstat()
            if stat.S_ISREG(info.st_mode):
                os.chmod(path, 0o600)
    except OSError:
        pass
    return path


def is_private_window(app_class: str, window_title: str) -> bool:
    return bool(PRIVATE_WINDOW_RE.search(f"{app_class} {window_title}"))


def redact_secrets(text: str) -> str:
    def _replace(match: re.Match[str]) -> str:
        label = match.group("label")
        if label:
            return f"{label}[REDACTED]"
        return "[REDACTED]"

    return SENSITIVE_TEXT_RE.sub(_replace, text)


def normalize_text(text: str) -> str:
    lines = [re.sub(r"[ \t]+", " ", line).strip() for line in text.replace("\r\n", "\n").splitlines()]
    compact = "\n".join(line for line in lines if line)
    return compact[:MAX_BODY_CHARS]


def build_fts_query(raw_query: str) -> str:
    tokens = TOKEN_RE.findall(raw_query.strip())
    if not tokens:
        return ""
    # Quote every token so characters like '-', '+', '.', '/' never trigger FTS5 syntax errors.
    escaped = []
    for token in tokens[:10]:
        safe = token.replace('"', '""')
        if len(safe) >= 2:
            escaped.append(f'"{safe}"*')
        else:
            escaped.append(f'"{safe}"')
    return " AND ".join(escaped)


def ingest(
    text: str,
    app_class: str = "",
    window_title: str = "",
    workspace: str = "",
    source: str = "manual",
    db_path: Path | None = None,
    now: float | None = None,
    max_entries: int = MAX_ENTRIES,
) -> dict:
    if is_private_window(app_class, window_title):
        return {"stored": False, "skipped": True, "reason": "private_window"}
    cleaned = normalize_text(redact_secrets(text or ""))
    if not cleaned:
        return {"stored": False, "skipped": True, "reason": "empty_text"}

    path = ensure_db(db_path)
    stamp = time.time() if now is None else now
    digest = hashlib.sha256(cleaned.encode("utf-8")).hexdigest()
    word_count = len(cleaned.split())
    app_clean = (app_class or "").strip()[:120]
    title_clean = redact_secrets((window_title or "").strip())[:240]
    ws_clean = str(workspace or "").strip()[:32]

    conn = sqlite3.connect(str(path), timeout=5)
    try:
        existing = conn.execute("SELECT id FROM entries WHERE text_hash = ?", (digest,)).fetchone()
        if existing:
            conn.execute(
                "UPDATE entries SET last_seen = ?, window_title = COALESCE(NULLIF(?, ''), window_title) WHERE id = ?",
                (stamp, title_clean, existing[0]),
            )
            conn.commit()
            return {"stored": False, "duplicate": True, "id": existing[0], "words": word_count}

        cursor = conn.execute(
            """
            INSERT INTO entries (created_at, last_seen, app_class, window_title, workspace, source, text_hash, body)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?)
            """,
            (stamp, stamp, app_clean, title_clean, ws_clean, source, digest, cleaned),
        )
        entry_id = cursor.lastrowid

        # Prune oldest rows when exceeding max_entries.
        count = conn.execute("SELECT COUNT(*) FROM entries").fetchone()[0]
        if count > max_entries:
            excess = count - max_entries
            conn.execute(
                "DELETE FROM entries WHERE id IN (SELECT id FROM entries ORDER BY last_seen ASC, id ASC LIMIT ?)",
                (excess,),
            )
        conn.commit()
        return {"stored": True, "id": entry_id, "words": word_count, "appClass": app_clean, "windowTitle": title_clean}
    finally:
        conn.close()


def _format_row(row: tuple, snippet_text: str | None = None) -> dict:
    entry_id, created_at, last_seen, app_class, window_title, workspace, source, body = row
    preview = snippet_text if snippet_text is not None else body[:280].replace("\n", " ")
    return {
        "id": entry_id,
        "createdAt": created_at,
        "lastSeen": last_seen,
        "appClass": app_class,
        "windowTitle": window_title,
        "workspace": workspace,
        "source": source,
        "snippet": preview,
        "body": body,
    }


def query_entries(
    query: str = "",
    days: int = 0,
    app_filter: str = "",
    limit: int = 25,
    db_path: Path | None = None,
    now: float | None = None,
) -> list[dict]:
    path = ensure_db(db_path)
    stamp = time.time() if now is None else now
    bounded = max(1, min(100, int(limit)))
    where_clauses: list[str] = []
    params: list[object] = []

    if days and days > 0:
        where_clauses.append("e.last_seen >= ?")
        params.append(stamp - days * 86400)
    if app_filter.strip():
        where_clauses.append("LOWER(e.app_class) LIKE ?")
        params.append(f"%{app_filter.strip().lower()}%")

    fts_expr = build_fts_query(query)
    conn = sqlite3.connect(str(path), timeout=5)
    try:
        if not fts_expr:
            where_sql = f"WHERE {' AND '.join(where_clauses)}" if where_clauses else ""
            rows = conn.execute(
                f"""
                SELECT e.id, e.created_at, e.last_seen, e.app_class, e.window_title, e.workspace, e.source, e.body
                FROM entries e
                {where_sql}
                ORDER BY e.last_seen DESC, e.id DESC
                LIMIT ?
                """,
                (*params, bounded),
            ).fetchall()
            return [_format_row(r) for r in rows]

        all_where = ["entries_fts MATCH ?", *where_clauses]
        rows = conn.execute(
            f"""
            SELECT e.id, e.created_at, e.last_seen, e.app_class, e.window_title, e.workspace, e.source, e.body,
                   snippet(entries_fts, 2, '[', ']', '…', 24)
            FROM entries_fts
            JOIN entries e ON e.id = entries_fts.rowid
            WHERE {' AND '.join(all_where)}
            ORDER BY bm25(entries_fts), e.last_seen DESC
            LIMIT ?
            """,
            (fts_expr, *params, bounded),
        ).fetchall()
        return [_format_row(r[:8], snippet_text=r[8]) for r in rows]
    finally:
        conn.close()


def delete_entry(entry_id: int, db_path: Path | None = None) -> dict:
    path = ensure_db(db_path)
    conn = sqlite3.connect(str(path), timeout=5)
    try:
        cur = conn.execute("DELETE FROM entries WHERE id = ?", (int(entry_id),))
        conn.commit()
        return {"deleted": cur.rowcount > 0}
    finally:
        conn.close()


def clear_all(db_path: Path | None = None) -> dict:
    path = ensure_db(db_path)
    conn = sqlite3.connect(str(path), timeout=5)
    try:
        conn.execute("DELETE FROM entries")
        conn.commit()
        conn.execute("VACUUM")
        return {"cleared": True}
    finally:
        conn.close()


def installed_tesseract_langs() -> list[str]:
    if not shutil.which("tesseract"):
        return []
    try:
        out = subprocess.run(["tesseract", "--list-langs"], capture_output=True, text=True, timeout=5)
        langs = [line.strip() for line in out.stdout.splitlines()[1:] if line.strip() and line.strip() != "osd"]
        return langs or ["eng"]
    except (OSError, subprocess.SubprocessError):
        return ["eng"]


def vault_status(db_path: Path | None = None) -> dict:
    path = ensure_db(db_path)
    conn = sqlite3.connect(str(path), timeout=5)
    try:
        row = conn.execute("SELECT COUNT(*), MAX(last_seen) FROM entries").fetchone()
        count = int(row[0] or 0)
        last_seen = float(row[1]) if row[1] is not None else 0.0
    finally:
        conn.close()
    db_bytes = path.stat().st_size if path.exists() else 0
    return {
        "count": count,
        "dbBytes": db_bytes,
        "lastCapturedAt": last_seen,
        "langs": installed_tesseract_langs(),
        "dbPath": str(path),
    }


def _active_window_info() -> dict:
    try:
        out = subprocess.run(["hyprctl", "activewindow", "-j"], capture_output=True, text=True, timeout=3)
        if out.returncode == 0 and out.stdout.strip():
            return json.loads(out.stdout)
    except (OSError, ValueError, subprocess.SubprocessError):
        pass
    return {}


def _focused_monitor_info() -> dict:
    try:
        out = subprocess.run(["hyprctl", "monitors", "-j"], capture_output=True, text=True, timeout=3)
        if out.returncode == 0 and out.stdout.strip():
            monitors = json.loads(out.stdout)
            return next((m for m in monitors if m.get("focused")), monitors[0] if monitors else {})
    except (OSError, ValueError, subprocess.SubprocessError):
        pass
    return {}


def capture_screen(mode: str = "active-window", db_path: Path | None = None) -> dict:
    if not shutil.which("grim") or not shutil.which("tesseract"):
        raise ValueError("grim and tesseract are required for Screen Recall capture")

    app_class = ""
    window_title = ""
    workspace = ""
    geometry = ""

    win = _active_window_info()
    app_class = str(win.get("class") or win.get("initialClass") or "")
    window_title = str(win.get("title") or win.get("initialTitle") or "")
    workspace = str((win.get("workspace") or {}).get("name") or "")

    # Always check privacy before invoking grim.
    if is_private_window(app_class, window_title):
        return {"stored": False, "skipped": True, "reason": "private_window", "appClass": app_class}

    if mode == "active-window":
        at = win.get("at") or []
        size = win.get("size") or []
        if len(at) == 2 and len(size) == 2 and int(size[0]) > 0 and int(size[1]) > 0:
            geometry = f"{int(at[0])},{int(at[1])} {int(size[0])}x{int(size[1])}"
        else:
            mode = "monitor"

    if mode == "monitor":
        mon = _focused_monitor_info()
        if mon.get("width") and mon.get("height"):
            scale = float(mon.get("scale") or 1.0)
            w = max(1, int(round(float(mon["width"]) / scale)))
            h = max(1, int(round(float(mon["height"]) / scale)))
            geometry = f"{int(mon.get('x', 0))},{int(mon.get('y', 0))} {w}x{h}"

    langs = "+".join(installed_tesseract_langs()[:3]) or "eng"
    grim_cmd = ["grim"] + (["-g", geometry] if geometry else []) + ["-"]
    grim_proc = subprocess.Popen(grim_cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    try:
        tess_cmd = ["nice", "-n", "19", "tesseract", "stdin", "stdout", "-l", langs]
        tess_proc = subprocess.run(
            tess_cmd,
            stdin=grim_proc.stdout,
            capture_output=True,
            timeout=20,
        )
        if grim_proc.stdout:
            grim_proc.stdout.close()
        grim_proc.wait(timeout=5)
    except Exception:
        grim_proc.kill()
        grim_proc.wait()
        raise

    ocr_text = tess_proc.stdout.decode("utf-8", errors="replace")
    return ingest(
        ocr_text,
        app_class=app_class,
        window_title=window_title,
        workspace=workspace,
        source=f"ocr:{mode}",
        db_path=db_path,
    )


def dispatch(request: dict) -> dict:
    action = request.get("action", "status")
    if action == "status":
        return vault_status()
    if action == "query":
        return {
            "results": query_entries(
                query=str(request.get("query", "")),
                days=int(request.get("days", 0) or 0),
                app_filter=str(request.get("app", "")),
                limit=int(request.get("limit", 25) or 25),
            )
        }
    if action == "recent":
        return {
            "results": query_entries(
                query="",
                days=int(request.get("days", 0) or 0),
                app_filter=str(request.get("app", "")),
                limit=int(request.get("limit", 25) or 25),
            )
        }
    if action == "ingest":
        return ingest(
            text=str(request.get("text", "")),
            app_class=str(request.get("appClass", "")),
            window_title=str(request.get("windowTitle", "")),
            workspace=str(request.get("workspace", "")),
            source=str(request.get("source", "manual")),
        )
    if action == "capture":
        return capture_screen(mode=str(request.get("mode", "active-window")))
    if action == "delete":
        return delete_entry(int(request["id"]))
    if action == "clear":
        return clear_all()
    raise ValueError(f"Unknown recall action: {action}")


def main() -> int:
    if len(sys.argv) >= 2 and sys.argv[1] in ("ingest", "capture", "status", "query", "clear"):
        sub = sys.argv[1]
        parser = argparse.ArgumentParser()
        parser.add_argument("cmd")
        parser.add_argument("--mode", default="active-window")
        parser.add_argument("--source", default="region-ocr")
        parser.add_argument("--app-class", default="")
        parser.add_argument("--window-title", default="")
        parser.add_argument("--workspace", default="")
        parser.add_argument("--query", default="")
        parser.add_argument("--days", type=int, default=0)
        args = parser.parse_args()
        if sub == "ingest":
            text = sys.stdin.read()
            res = ingest(text, args.app_class, args.window_title, args.workspace, args.source)
        elif sub == "capture":
            res = capture_screen(args.mode)
        elif sub == "status":
            res = vault_status()
        elif sub == "query":
            res = {"results": query_entries(args.query, args.days)}
        else:
            res = clear_all()
        print(json.dumps({"ok": True, "data": res}))
        return 0

    try:
        request = json.loads(sys.argv[1]) if len(sys.argv) > 1 else {"action": "status"}
        print(json.dumps({"ok": True, "data": dispatch(request)}))
        return 0
    except (ValueError, OSError, sqlite3.Error, subprocess.SubprocessError, KeyError, json.JSONDecodeError) as error:
        print(json.dumps({"ok": False, "error": str(error)}))
        return 1


if __name__ == "__main__":
    raise SystemExit(main())

"""Tests for zero-daemon Screen Recall FTS5 vault and privacy guards."""
from __future__ import annotations

import importlib.util
from pathlib import Path
import stat
import tempfile

BASE = Path(__file__).resolve().parents[1]
MOD_PATH = BASE / "scripts/desktop_expansion/screen_recall.py"


def _load():
    spec = importlib.util.spec_from_file_location("screen_recall", MOD_PATH)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def test_ingest_permissions_dedupe_and_fts_search():
    m = _load()
    with tempfile.TemporaryDirectory() as d:
        db = Path(d) / "vault/recall.sqlite"
        r1 = m.ingest(
            "NORD SK500E-111 parameter P500 fault code E016 overvoltage in C++ controller",
            app_class="brave-browser",
            window_title="NORD Drives Manual PDF",
            workspace="2",
            source="region-ocr",
            db_path=db,
            now=1000,
        )
        assert r1["stored"] is True
        assert stat.S_IMODE(db.stat().st_mode) == 0o600
        assert stat.S_IMODE(db.parent.stat().st_mode) == 0o700

        # Exact duplicate updates timestamp instead of inserting a second row.
        dup = m.ingest(
            "NORD SK500E-111 parameter P500 fault code E016 overvoltage in C++ controller",
            app_class="brave-browser",
            window_title="NORD Drives Manual PDF",
            db_path=db,
            now=2000,
        )
        assert dup["stored"] is False and dup["duplicate"] is True

        # Punctuation-heavy FTS5 query must never throw OperationalError.
        hits = m.query_entries("SK500E-111 C++", db_path=db, now=2000)
        assert len(hits) == 1
        assert "overvoltage" in hits[0]["body"]

        # Day filter works cleanly.
        assert len(m.query_entries("overvoltage", days=1, db_path=db, now=2000)) == 1
        assert len(m.query_entries("overvoltage", days=1, db_path=db, now=200000)) == 0


def test_privacy_exclusion_and_secret_redaction():
    m = _load()
    with tempfile.TemporaryDirectory() as d:
        db = Path(d) / "recall.sqlite"
        for app, title in [
            ("brave-browser", "New Tab - Incognito"),
            ("Bitwarden", "Vault"),
            ("keepassxc", "Passwords.kdbx"),
        ]:
            skipped = m.ingest("sensitive text", app_class=app, window_title=title, db_path=db)
            assert skipped["stored"] is False and skipped["reason"] == "private_window"

        stored = m.ingest(
            "api_key=sk-1234567890abcdef and password: mySuperSecretPassword123\nNormal medical note: mitral regurgitation",
            app_class="okular",
            window_title="Cardiology Lecture",
            db_path=db,
        )
        assert stored["stored"] is True
        rows = m.query_entries("mitral", db_path=db)
        assert len(rows) == 1
        body = rows[0]["body"]
        assert "sk-1234567890abcdef" not in body
        assert "mySuperSecretPassword123" not in body
        assert "[REDACTED]" in body


def test_pruning_delete_and_clear():
    m = _load()
    with tempfile.TemporaryDirectory() as d:
        db = Path(d) / "recall.sqlite"
        for i in range(5):
            m.ingest(f"Lecture note entry number {i}", db_path=db, now=100 + i, max_entries=3)
        rows = m.query_entries("", db_path=db)
        assert len(rows) == 3
        assert m.delete_entry(rows[0]["id"], db_path=db)["deleted"] is True
        assert len(m.query_entries("", db_path=db)) == 2
        m.clear_all(db_path=db)
        assert len(m.query_entries("", db_path=db)) == 0

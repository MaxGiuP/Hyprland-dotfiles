"""Unit and integration tests for ii-events flight recorder & POSIX breadcrumb hook."""

from __future__ import annotations

import importlib.util
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time
import unittest

SCRIPT_PATH = Path(__file__).resolve().parents[1] / "scripts" / "system" / "ii_events.py"
EVENT_LOG_SH = Path.home() / ".config" / "hypr" / "hyprland" / "scripts" / "quickshell_event_log.sh"

spec = importlib.util.spec_from_file_location("ii_events", SCRIPT_PATH)
assert spec and spec.loader
ii_events = importlib.util.module_from_spec(spec)
sys.modules["ii_events"] = ii_events
spec.loader.exec_module(ii_events)


class IiEventsTests(unittest.TestCase):
    def test_secret_redaction(self) -> None:
        raw = (
            "Authorization: Bearer eyJhbGciOiJIUzI1NiJ9.abcdef123456 "
            "sk-1234567890abcdefghijklmnop "
            "AIzaSyAbCdEfGhIjKlMnOpQrStUvWxYz12345 "
            "api_key=supersecretvalue123 password='myPassword!'"
        )
        cleaned = ii_events.redact_text(raw)
        self.assertNotIn("eyJhbGciOiJIUzI1NiJ9", cleaned)
        self.assertNotIn("sk-1234567890", cleaned)
        self.assertNotIn("AIzaSyAbCdEf", cleaned)
        self.assertNotIn("supersecretvalue123", cleaned)
        self.assertNotIn("myPassword!", cleaned)
        self.assertIn("[REDACTED]", cleaned)

    def test_fingerprint_normalization_and_dedup(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            state = Path(tmp)
            now = time.time()
            ev1 = ii_events.normalize_event(
                ts=now - 20,
                source="systemd-user",
                subsystem="audio",
                kind="journal_error",
                severity="error",
                subject="pipewire-pulse.service",
                summary="mod.protocol-pulse: 0x55f9d21fea30: card 65 port 0 profiles inconsistent (1 < 2)",
                boot_id="boot1",
            )
            ev2 = ii_events.normalize_event(
                ts=now,
                source="systemd-user",
                subsystem="audio",
                kind="journal_error",
                severity="error",
                subject="pipewire-pulse.service",
                summary="mod.protocol-pulse: 0x55b35d8d3ed0: card 112 port 1 profiles inconsistent (1 < 2)",
                boot_id="boot1",
            )
            self.assertEqual(ev1["fingerprint"], ev2["fingerprint"])
            ii_events.write_events_merged(state, [ev1, ev2])
            loaded = ii_events.load_events(state)
            self.assertEqual(len(loaded), 1)
            self.assertEqual(loaded[0]["count"], 2)
            self.assertIn("(2x)", loaded[0]["summary"])

    def test_coredump_backtrace_extraction_with_ansi_byte_array(self) -> None:
        msg = (
            "\x1b[31mProcess 80419 (wireplumber) of user 1000 dumped core.\x1b[0m\n"
            "Stack trace of thread 99999:\n"
            "#0  0x00001111 n/a (libc.so.6 + 0x1)\n"
            "Stack trace of thread 80419:\n"
            "#0  0x00007f0001 foo (libspa-bluez5.so + 0x1234)\n"
            "#1  0x00007f0002 bar (libwireplumber.so + 0x5678)\n"
            "#2  0x00007f0003 baz (libglib-2.0.so.0 + 0x99)\n"
            "#3  0x00007f0004 q1 (libc.so.6 + 0x10)\n"
            "#4  0x00007f0005 q2 (libc.so.6 + 0x20)\n"
            "#5  0x00007f0006 q3 (libc.so.6 + 0x30)\n"
            "#6  0x00007f0007 q4 (libc.so.6 + 0x40)\n"
            "ELF object binary architecture: AMD x86-64\n"
        )
        entry = {
            "MESSAGE": list(msg.encode("utf-8")),
            "COREDUMP_EXE": "/usr/bin/wireplumber",
            "COREDUMP_COMM": "wireplumber",
            "COREDUMP_PID": "80419",
            "COREDUMP_SIGNAL": "11",
            "COREDUMP_UNIT": "wireplumber.service",
            "__REALTIME_TIMESTAMP": str(int(time.time() * 1_000_000)),
            "_BOOT_ID": "boot1",
        }
        ev = ii_events.parse_coredump_entry(entry)
        self.assertIsNotNone(ev)
        assert ev is not None
        self.assertEqual(ev["evidence"]["signal"], "SIGSEGV")
        self.assertEqual(ev["evidence"]["exit_code"], "dumped")
        self.assertEqual(len(ev["evidence"]["top_frames"]), 6)
        self.assertIn("libspa-bluez5.so", ev["evidence"]["top_frames"][0])
        self.assertNotIn("\x1b", ev["evidence"]["log_tail"][0])

    def test_quickshell_event_log_sh_writes_breadcrumb_without_trace_flag(self) -> None:
        self.assertTrue(EVENT_LOG_SH.is_file())
        with tempfile.TemporaryDirectory() as tmp:
            env = dict(
                os.environ,
                II_EVENTS_STATE_DIR=tmp,
                QS_TRACE_RESTARTS="0",
                QS_EVENT_LOG_DISABLE="0",
                SERVICE_RESULT="signal",
                EXIT_CODE="killed",
                EXIT_STATUS="11",
                QS_CONFIG="ii",
            )
            subprocess.run(
                [str(EVENT_LOG_SH), "service-stop-post", "quickshell.service"],
                env=env,
                check=True,
                timeout=5,
            )
            bc_file = Path(tmp) / "breadcrumbs.jsonl"
            self.assertTrue(bc_file.is_file())
            lines = [json.loads(l) for l in bc_file.read_text(encoding="utf-8").splitlines() if l.strip()]
            self.assertEqual(len(lines), 1)
            self.assertEqual(lines[0]["event"], "service-stop-post")
            self.assertEqual(lines[0]["exit_code"], "killed")
            self.assertEqual(lines[0]["exit_status"], "11")

            cursors = ii_events.load_cursors(Path(tmp))
            events = ii_events.collect_breadcrumbs(Path(tmp), cursors, fetch_journal=False)
            self.assertEqual(len(events), 1)
            self.assertEqual(events[0]["source"], "quickshell")
            self.assertEqual(events[0]["kind"], "crash")
            self.assertEqual(events[0]["severity"], "critical")

    def test_shell_guard_qml_diff_extraction(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            guard = root / "ii-shell-guard"
            cur = guard / "current" / "modules"
            failed = guard / "failed-20261221-185908-123" / "modules"
            cur.mkdir(parents=True)
            failed.mkdir(parents=True)
            (cur / "Bar.qml").write_text("import QtQuick\nItem { width: 10 }\n", encoding="utf-8")
            (failed / "Bar.qml").write_text("import QtQuick\nItem { width: broken }\n", encoding="utf-8")

            cursors = ii_events.load_cursors(root)
            events = ii_events.collect_shell_guard_rollbacks(cursors, guard_dir=guard)
            self.assertEqual(len(events), 1)
            self.assertEqual(events[0]["kind"], "qml_rollback")
            self.assertIn("modules/Bar.qml", events[0]["evidence"]["qml_diff_files"])
            self.assertIn("-Item { width: 10 }", events[0]["evidence"]["qml_diff_excerpt"])
            self.assertIn("+Item { width: broken }", events[0]["evidence"]["qml_diff_excerpt"])
            # Second run should skip already seen dir
            self.assertEqual(ii_events.collect_shell_guard_rollbacks(cursors, guard_dir=guard), [])

    def test_hyprland_tail_preservation_and_retention_cap(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            state = root / "state"
            rt = root / "rt"
            for i in range(4):
                inst = rt / f"sig_{i}"
                inst.mkdir(parents=True)
                log = inst / "hyprland.log"
                payload = ("INFO ok\n" * 6000) + f"ERR from aquamarine ]: drm flip failed {i}\n"
                log.write_text(payload, encoding="utf-8")
                os.utime(log, (1000 + i * 10, 1000 + i * 10))
            cursors = ii_events.load_cursors(state)
            events = ii_events.collect_hyprland(state, cursors, runtime_hypr_dir=rt, crash_dir=root / "nocrashes")
            self.assertEqual(len(events), 4)
            tails = list((state / "hyprland-tails").glob("hyprland-*.log"))
            self.assertEqual(len(tails), ii_events.HYPR_TAIL_KEEP)
            for tail in tails:
                self.assertLessEqual(tail.stat().st_size, ii_events.HYPR_TAIL_BYTES)

    def test_pacman_correlation_and_cluster_brief(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            state = root / "state"
            pacman_log = root / "pacman.log"
            now = time.time()
            pkg_dt = ii_events.iso_utc(now - 3600).replace("Z", "+0000")
            pacman_log.write_text(
                f"[{pkg_dt}] [ALPM] upgraded wireplumber (0.5.7-1 -> 0.5.8-1)\n"
                f"[{pkg_dt}] [ALPM] upgraded bluez (5.78-1 -> 5.79-1)\n",
                encoding="utf-8",
            )
            cursors = ii_events.load_cursors(state)
            pkg_events = ii_events.collect_pacman(cursors, pacman_log=pacman_log)
            self.assertEqual(len(pkg_events), 1)
            crash = ii_events.normalize_event(
                ts=now - 20,
                source="coredump",
                subsystem="audio",
                kind="crash",
                severity="critical",
                subject="wireplumber",
                summary="wireplumber crashed with SIGSEGV",
                boot_id="b1",
                evidence={"signal": "SIGSEGV", "exe": "/usr/bin/wireplumber"},
            )
            bt_err = ii_events.normalize_event(
                ts=now - 10,
                source="kernel",
                subsystem="bluetooth",
                kind="kernel_error",
                severity="error",
                subject="kernel/bluetooth",
                summary="Bluetooth: hci0: corrupted SCO packet",
                boot_id="b1",
            )
            clusters, _ = ii_events.build_clusters(pkg_events + [crash, bt_err], since_sec=86400, boot_id="b1")
            self.assertEqual(len(clusters), 1)
            self.assertEqual(clusters[0]["primary"]["subject"], "wireplumber")
            self.assertEqual(len(clusters[0]["siblings"]), 1)
            self.assertTrue(any("wireplumber" in p for p in clusters[0]["related_packages"]))

    def test_rotation_at_2mb(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            state = Path(tmp)
            events_path = state / "events.jsonl"
            events_path.write_bytes(b"x" * (ii_events.EVENTS_MAX_BYTES + 1024))
            ii_events.rotate_if_needed(events_path, ii_events.EVENTS_MAX_BYTES)
            self.assertFalse(events_path.exists())
            self.assertTrue((state / "events.jsonl.1").is_file())

    def test_cli_emit_status_inspect_tail_brief(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            env = dict(os.environ, II_EVENTS_STATE_DIR=tmp)
            r_emit = subprocess.run(
                [str(SCRIPT_PATH), "emit", "--source", "custom", "--kind", "crash", "--severity", "critical", "--subject", "demo.service", "demo boom api_key=secret123456"],
                env=env,
                capture_output=True,
                text=True,
                check=True,
            )
            emitted = json.loads(r_emit.stdout)
            ev_id = emitted["id"]

            r_status = subprocess.run([str(SCRIPT_PATH), "status", "--json"], env=env, capture_output=True, text=True, check=True)
            status = json.loads(r_status.stdout)
            self.assertTrue(status["ok"])
            self.assertGreaterEqual(status["incident_count_24h"], 1)

            r_brief = subprocess.run([str(SCRIPT_PATH), "brief", "--no-collect", "--json"], env=env, capture_output=True, text=True, check=True)
            brief = json.loads(r_brief.stdout)
            self.assertEqual(brief["incidents"][0]["event_id"], ev_id)
            self.assertNotIn("secret123456", r_brief.stdout)

            r_ins = subprocess.run([str(SCRIPT_PATH), "inspect", ev_id[-6:], "--offline"], env=env, capture_output=True, text=True, check=True)
            self.assertIn("demo.service", r_ins.stdout)
            self.assertIn("[REDACTED]", r_ins.stdout)

            r_tail = subprocess.run([str(SCRIPT_PATH), "tail", "-n", "5", "--json"], env=env, capture_output=True, text=True, check=True)
            tail = json.loads(r_tail.stdout)
            self.assertEqual(len(tail), 1)


if __name__ == "__main__":
    unittest.main()

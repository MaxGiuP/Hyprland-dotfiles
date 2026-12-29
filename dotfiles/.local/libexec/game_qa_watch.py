#!/usr/bin/env python3
"""Yield background game/app QA runs to interactive games and low host memory."""

from __future__ import annotations

import argparse
import json
import os
import re
import signal
import time
from dataclasses import asdict, dataclass
from pathlib import Path

RESERVE = int(float(os.environ.get("GAME_QA_RESERVE_GIB", "4")) * 1024**3)
POLL_SECONDS = 2.0
IDLE_POLL_SECONDS = 5.0
TERM_GRACE = 3.0

PRIVATE_SCOPE_RE = re.compile(r"/(?:[a-zA-Z0-9_.-]+-)?private-qa-([0-9]+)\.scope(?:/|$)")
STEAM_APP_SCOPE_RE = re.compile(r"/app-steam-app([0-9]+)-[0-9]+\.scope(?:/|$)")

WINE_SYSTEM_BINS = {
    "services.exe",
    "winedevice.exe",
    "plugplay.exe",
    "svchost.exe",
    "rpcss.exe",
    "explorer.exe",
    "conhost.exe",
    "tabtip.exe",
    "start.exe",
    "wineboot.exe",
    "winemenubuilder.exe",
    "steam.exe",
    "steamwebhelper.exe",
    "crashpad_handler.exe",
}
LAUNCHER_EXES = {
    "modorganizer.exe",
    "modorganizer2.exe",
    "epicgameslauncher.exe",
    "battle.net.exe",
    "ubisoftconnect.exe",
    "eadesktop.exe",
    "gog galaxy.exe",
    "galaxyclient.exe",
}
LAUNCHER_COMMS = {
    "steam",
    "steamwebhelper",
    "gameoverlayui",
    "pressure-vessel",
    "srt-bwrap",
    "bwrap",
    "reaper",
    "proton",
    "python",
    "python3",
    "bash",
    "sh",
    "zsh",
    "lutris",
    "heroic",
}
ERRORS = (FileNotFoundError, ProcessLookupError, PermissionError, NotADirectoryError, OSError)


@dataclass(frozen=True)
class Workload:
    pid: int
    start: int
    kind: str  # "private" or "interactive"
    label: str = ""


def _argv0_basename(raw_cmdline: bytes) -> str:
    if not raw_cmdline:
        return ""
    first = raw_cmdline.split(b"\x00", 1)[0].strip().replace(b"\\", b"/")
    return first.rsplit(b"/", 1)[-1].decode("utf-8", "replace").lower()


def _scope_key(w: Workload) -> str:
    return w.label if w.label else f"pid:{w.pid}"


def decisions(workloads: list[Workload], available_bytes: int | None) -> dict[int, str]:
    """Return {pid: reason} for private QA processes that should yield."""
    private = sorted((w for w in workloads if w.kind == "private"), key=lambda w: (w.start, w.pid))
    if not private:
        return {}
    if any(w.kind == "interactive" for w in workloads):
        return {w.pid: "interactive game is running" for w in private}
    if available_bytes is not None and available_bytes < RESERVE:
        return {w.pid: "host memory below reserve" for w in private}
    winner = _scope_key(private[0])
    return {
        w.pid: "another private QA workload started first"
        for w in private
        if _scope_key(w) != winner
    }


def _default_cgroup_root(proc: Path) -> Path | None:
    if proc != Path("/proc"):
        return None
    uid = os.getuid()
    root = Path(f"/sys/fs/cgroup/user.slice/user-{uid}.slice/user@{uid}.service")
    return root if root.is_dir() else None


class Reader:
    def __init__(self, proc: Path = Path("/proc"), cgroup_root: Path | None = None):
        self.proc = Path(proc)
        self.cgroup_root = _default_cgroup_root(self.proc) if cgroup_root is None else Path(cgroup_root)

    def available(self) -> int | None:
        try:
            for row in (self.proc / "meminfo").read_text(errors="replace").splitlines():
                if row.startswith("MemAvailable:"):
                    return int(row.split()[1]) * 1024
        except (OSError, ValueError, IndexError):
            pass
        return None

    def _private_scope_dirs(self) -> list[Path]:
        if self.cgroup_root is None:
            return []
        found: list[Path] = []
        for parent in (self.cgroup_root, self.cgroup_root / "app.slice", self.cgroup_root / "background.slice"):
            try:
                entries = os.listdir(parent)
            except ERRORS:
                continue
            for name in entries:
                if name.endswith(".scope") and PRIVATE_SCOPE_RE.search("/" + name):
                    found.append(parent / name)
        return found

    def has_active_private_scope(self) -> bool:
        return bool(self._private_scope_dirs())

    def _is_interactive_steam_process(self, comm: str, argv0: str) -> bool:
        if not argv0 or comm in LAUNCHER_COMMS:
            return False
        if argv0 in WINE_SYSTEM_BINS or argv0 in LAUNCHER_EXES:
            return False
        return True

    def _is_interactive_non_steam(self, comm: str, argv0: str, raw_cmdline: bytes) -> bool:
        if comm in {"gamescope", "gamescope-wl"}:
            args = raw_cmdline.split(b"\x00")
            is_headless = any(args[i : i + 2] == [b"--backend", b"headless"] for i in range(len(args) - 1))
            return not is_headless
        if argv0.endswith(".exe") and argv0 not in WINE_SYSTEM_BINS and argv0 not in LAUNCHER_EXES:
            return True
        return False

    def _has_private_env(self, procdir: Path) -> bool:
        try:
            raw_env = (procdir / "environ").read_bytes()
        except ERRORS:
            return False
        return (
            b"GAME_QA_RUN=1" in raw_env.split(b"\x00")
            or b"SKYRIM_QA_RUN=1" in raw_env.split(b"\x00")
        )

    def one(self, pid: int, include_interactive: bool = True, check_env: bool = True) -> Workload | None:
        procdir = self.proc / str(pid)
        try:
            stat_path = procdir / "stat"
            if stat_path.stat().st_uid != os.getuid():
                return None
            stat_tail = stat_path.read_text(errors="replace").rsplit(")", 1)[1].split()
            start = int(stat_tail[19])
            cgroup = (procdir / "cgroup").read_text(errors="replace").strip()

            # Highest priority safety rule: interactive Steam scopes can never be marked private.
            steam_match = STEAM_APP_SCOPE_RE.search(cgroup)
            if steam_match:
                if not include_interactive or steam_match.group(1) == "0":
                    return None
                comm = (procdir / "comm").read_text(errors="replace").strip().lower()
                raw_cmdline = (procdir / "cmdline").read_bytes()
                argv0 = _argv0_basename(raw_cmdline)
                if self._is_interactive_steam_process(comm, argv0):
                    return Workload(pid, start, "interactive", f"steam_app_{steam_match.group(1)}")
                return None

            if PRIVATE_SCOPE_RE.search(cgroup):
                scope_name = cgroup.rsplit("/", 1)[-1]
                return Workload(pid, start, "private", scope_name)

            if check_env and self._has_private_env(procdir):
                return Workload(pid, start, "private", "")

            if not include_interactive:
                return None

            comm = (procdir / "comm").read_text(errors="replace").strip().lower()
            raw_cmdline = (procdir / "cmdline").read_bytes()
            argv0 = _argv0_basename(raw_cmdline)
            if self._is_interactive_non_steam(comm, argv0, raw_cmdline):
                label = argv0 or comm
                return Workload(pid, start, "interactive", label)
            return None
        except (*ERRORS, ValueError, IndexError):
            return None

    def private_workloads(self) -> list[Workload]:
        if self.cgroup_root is not None:
            result: list[Workload] = []
            seen: set[int] = set()
            for scope_dir in self._private_scope_dirs():
                try:
                    raw = (scope_dir / "cgroup.procs").read_text(errors="replace")
                except ERRORS:
                    continue
                for line in raw.splitlines():
                    line = line.strip()
                    if not line.isdigit():
                        continue
                    pid = int(line)
                    if pid in seen:
                        continue
                    seen.add(pid)
                    w = self.one(pid, include_interactive=False, check_env=False)
                    if w is not None and w.kind == "private":
                        result.append(w)
            return result

        result = []
        try:
            names = os.listdir(self.proc)
        except ERRORS:
            return result
        for name in names:
            if not name.isdigit():
                continue
            w = self.one(int(name), include_interactive=False, check_env=True)
            if w is not None and w.kind == "private":
                result.append(w)
        return result

    def workloads(self, include_idle_interactive: bool = False) -> list[Workload]:
        private = self.private_workloads()
        if not private and not include_idle_interactive:
            return []
        private_pids = {w.pid for w in private}
        found = list(private)
        try:
            names = os.listdir(self.proc)
        except ERRORS:
            return found
        for name in names:
            if not name.isdigit():
                continue
            pid = int(name)
            if pid in private_pids:
                continue
            w = self.one(pid, include_interactive=True, check_env=False)
            if w is not None and w.kind == "interactive":
                found.append(w)
        return found

    def games(self) -> list[Workload]:
        return self.workloads(include_idle_interactive=True)


class Watcher:
    def __init__(
        self,
        reader: Reader,
        openpid=os.pidfd_open,
        send=signal.pidfd_send_signal,
        close=os.close,
        now=time.monotonic,
        log=print,
    ):
        self.reader = reader
        self.openpid = openpid
        self.send = send
        self.close = close
        self.now = now
        self.log = log
        self.pending: dict[Workload, tuple[int, float]] = {}

    def step(self) -> bool:
        if (
            self.reader.cgroup_root is not None
            and not self.pending
            and not self.reader.has_active_private_scope()
        ):
            return False

        workloads = self.reader.workloads(include_idle_interactive=False)
        available = self.reader.available() if any(w.kind == "private" for w in workloads) else None
        reasons = decisions(workloads, available)
        possible = {w: reasons[w.pid] for w in workloads if w.pid in reasons}

        for w in list(self.pending):
            if w not in possible:
                fd, _ = self.pending.pop(w)
                try:
                    self.close(fd)
                except ERRORS:
                    pass

        for w, reason in possible.items():
            try:
                if w not in self.pending:
                    fd = self.openpid(w.pid)
                    try:
                        current = self.reader.one(w.pid, include_interactive=False, check_env=(self.reader.cgroup_root is None))
                        if current is None or current.kind != "private" or current.start != w.start:
                            continue
                        self.send(fd, signal.SIGTERM)
                        self.pending[w] = (fd, self.now() + TERM_GRACE)
                        fd = -1
                        self.log(f"Stopping private QA PID {w.pid} ({w.label or 'env'}): {reason}", flush=True)
                    finally:
                        if fd >= 0:
                            try:
                                self.close(fd)
                            except ERRORS:
                                pass
                else:
                    fd, deadline = self.pending[w]
                    if self.now() >= deadline:
                        current = self.reader.one(w.pid, include_interactive=False, check_env=(self.reader.cgroup_root is None))
                        if current is not None and current.kind == "private" and current.start == w.start:
                            self.send(fd, signal.SIGKILL)
                            self.pending[w] = (fd, float("inf"))
                            self.log(f"Private QA PID {w.pid} ({w.label or 'env'}) exceeded shutdown grace period", flush=True)
            except ERRORS:
                pass
        return bool(self.pending or any(w.kind == "private" for w in workloads))

    def finish(self) -> None:
        for fd, _ in self.pending.values():
            try:
                self.close(fd)
            except ERRORS:
                pass
        self.pending.clear()


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--status",
        action="store_true",
        help="show classifications and planned actions without sending signals",
    )
    args = parser.parse_args()
    reader = Reader()
    if args.status:
        workloads = reader.workloads(include_idle_interactive=True)
        ram = reader.available()
        print(
            json.dumps(
                {
                    "workloads": [asdict(w) for w in workloads],
                    "games": [asdict(w) for w in workloads],
                    "availableBytes": ram,
                    "wouldStop": decisions(workloads, ram),
                },
                indent=2,
            )
        )
        return 0
    watcher = Watcher(reader)
    try:
        while True:
            active = watcher.step()
            time.sleep(POLL_SECONDS if active else IDLE_POLL_SECONDS)
    except KeyboardInterrupt:
        return 0
    finally:
        watcher.finish()


if __name__ == "__main__":
    raise SystemExit(main())

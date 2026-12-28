from __future__ import annotations

import importlib.util
import signal
import sys
from pathlib import Path

import pytest

WATCH_PATH = Path.home() / ".local/libexec/game_qa_watch.py"
RUN_PATH = Path.home() / ".local/bin/game-qa-run"


def _load(name: str, path: Path):
    if path.suffix == "":
        from importlib.machinery import SourceFileLoader

        loader = SourceFileLoader(name, str(path))
        spec = importlib.util.spec_from_loader(name, loader)
    else:
        spec = importlib.util.spec_from_file_location(name, path)
    assert spec and spec.loader
    mod = importlib.util.module_from_spec(spec)
    sys.modules[name] = mod
    spec.loader.exec_module(mod)
    return mod


watch = _load("game_qa_watch_testmod", WATCH_PATH)
runner = _load("game_qa_run_testmod", RUN_PATH)


def _mkproc(
    proc: Path,
    pid: int,
    *,
    comm: str,
    cmdline: list[str],
    cgroup: str,
    start: int = 100,
    environ: dict[str, str] | None = None,
) -> Path:
    d = proc / str(pid)
    d.mkdir(parents=True, exist_ok=True)
    (d / "comm").write_text(comm + "\n")
    (d / "cmdline").write_bytes(b"\x00".join(s.encode() for s in cmdline) + b"\x00")
    (d / "cgroup").write_text(f"0::{cgroup}\n")
    fields = ["S"] + ["0"] * 18 + [str(start)] + ["0"] * 5
    (d / "stat").write_text(f"{pid} ({comm}) " + " ".join(fields) + "\n")
    env_items = [f"{k}={v}".encode() for k, v in (environ or {}).items()]
    (d / "environ").write_bytes(b"\x00".join(env_items) + (b"\x00" if env_items else b""))
    return d


def _mkmem(proc: Path, gib: float) -> None:
    kb = int(gib * 1024 * 1024)
    (proc / "meminfo").write_text(f"MemTotal:       {kb} kB\nMemAvailable:   {kb} kB\n")


def _mkscope(cg_root: Path, slice_name: str, scope_name: str, pids: list[int]) -> Path:
    d = cg_root / slice_name / scope_name
    d.mkdir(parents=True, exist_ok=True)
    (d / "cgroup.procs").write_text("\n".join(str(p) for p in pids) + "\n")
    return d


def test_empty_proc_and_missing_dirs_never_error(tmp_path: Path):
    proc = tmp_path / "proc"
    proc.mkdir()
    _mkmem(proc, 16)
    cg = tmp_path / "cgroup"
    reader = watch.Reader(proc=proc, cgroup_root=cg)
    assert not reader.has_active_private_scope()
    assert reader.workloads() == []
    assert reader.games() == []
    sent: list[tuple[int, int]] = []
    watcher = watch.Watcher(
        reader,
        openpid=lambda pid: pid,
        send=lambda fd, sig: sent.append((fd, sig)),
        close=lambda fd: None,
        log=lambda *a, **kw: None,
    )
    watcher.step()
    assert sent == []
    watcher.finish()


def test_interactive_steam_gamescope_and_wine_preempt_private_qa(tmp_path: Path):
    proc = tmp_path / "proc"
    proc.mkdir()
    _mkmem(proc, 20)
    cg = tmp_path / "cgroup"
    _mkscope(cg, "app.slice", "game-private-qa-500.scope", [500])
    _mkproc(
        proc,
        500,
        comm="worker",
        cmdline=["/usr/bin/python3", "qa.py"],
        cgroup="/user.slice/user-1000.slice/user@1000.service/app.slice/game-private-qa-500.scope",
        start=100,
    )
    # Background Wine daemon must NOT trigger preemption.
    _mkproc(
        proc,
        700,
        comm="winedevice.exe",
        cmdline=["C:\\windows\\system32\\winedevice.exe"],
        cgroup="/user.slice/user-1000.slice/user@1000.service/app.slice/app-other.scope",
        start=200,
    )
    reader = watch.Reader(proc=proc, cgroup_root=cg)
    assert watch.decisions(reader.workloads(), reader.available()) == {}

    # Interactive Steam game preempts private QA (and Steam game itself is never targeted).
    _mkproc(
        proc,
        900,
        comm="Cyberpunk2077",
        cmdline=["Z:\\games\\Cyberpunk2077.exe"],
        cgroup="/user.slice/user-1000.slice/user@1000.service/app.slice/app-steam-app1091500-900.scope",
        start=300,
        environ={"GAME_QA_RUN": "1"},
    )
    sent: list[tuple[int, int]] = []
    now_t = [10.0]
    watcher = watch.Watcher(
        reader,
        openpid=lambda pid: pid,
        send=lambda fd, sig: sent.append((fd, sig)),
        close=lambda fd: None,
        now=lambda: now_t[0],
        log=lambda *a, **kw: None,
    )
    watcher.step()
    assert sent == [(500, signal.SIGTERM)]
    now_t[0] = 10.0 + watch.TERM_GRACE + 0.1
    watcher.step()
    assert sent == [(500, signal.SIGTERM), (500, signal.SIGKILL)]
    watcher.finish()


def test_steam_scope_protected_under_low_ram_and_qa_env(tmp_path: Path):
    proc = tmp_path / "proc"
    proc.mkdir()
    _mkmem(proc, 1)  # Below 4 GiB reserve
    _mkproc(
        proc,
        901,
        comm="DoomEternal",
        cmdline=["Z:\\steam\\DOOMEternalx64vk.exe"],
        cgroup="/user.slice/user-1000.slice/user@1000.service/app.slice/app-steam-app782330-901.scope",
        start=50,
        environ={"GAME_QA_RUN": "1", "SKYRIM_QA_RUN": "1"},
    )
    reader = watch.Reader(proc=proc)
    w = reader.one(901)
    assert w is not None and w.kind == "interactive" and w.label == "steam_app_782330"
    assert watch.decisions(reader.games(), reader.available()) == {}


def test_gamescope_headless_ignored_and_windowed_preempts(tmp_path: Path):
    proc = tmp_path / "proc"
    proc.mkdir()
    _mkmem(proc, 20)
    _mkproc(
        proc,
        10,
        comm="gamescope-wl",
        cmdline=["gamescope", "--backend", "headless", "--", "test"],
        cgroup="/user.slice/user-1000.slice/user@1000.service/app.slice/test.scope",
    )
    reader = watch.Reader(proc=proc)
    assert reader.one(10) is None

    _mkproc(
        proc,
        11,
        comm="gamescope",
        cmdline=["gamescope", "-W", "1920", "-H", "1080", "--", "game"],
        cgroup="/user.slice/user-1000.slice/user@1000.service/app.slice/test.scope",
    )
    w = reader.one(11)
    assert w is not None and w.kind == "interactive"


def test_same_scope_coexists_older_scope_wins_and_low_ram_stops(tmp_path: Path):
    w1a = watch.Workload(100, 10, "private", "game-private-qa-100.scope")
    w1b = watch.Workload(101, 12, "private", "game-private-qa-100.scope")
    w2 = watch.Workload(200, 20, "private", "skyrim-private-qa-200.scope")
    # Sibling PIDs in winning scope coexist; second scope yields.
    assert watch.decisions([w1a, w1b, w2], 20 * 1024**3) == {
        200: "another private QA workload started first"
    }
    # Low RAM stops all private QA processes.
    stopped = watch.decisions([w1a, w1b], 2 * 1024**3)
    assert set(stopped) == {100, 101}


def test_game_qa_run_preflight_and_scope_wrapping(tmp_path: Path):
    proc = tmp_path / "proc"
    proc.mkdir()
    _mkmem(proc, 20)
    assert runner.preflight(proc) is None
    cmd = runner.contained_command(["echo", "hi"], slug="my game/test")
    assert cmd[0] == "/usr/bin/systemd-run"
    assert any(part.startswith("--unit=my-game-test-private-qa-") and part.endswith(".scope") for part in cmd)
    assert "--property=MemoryMax=10G" in cmd

    _mkmem(proc, 4)
    assert "memory available" in (runner.preflight(proc) or "")

    _mkmem(proc, 20)
    _mkproc(
        proc,
        905,
        comm="Portal2",
        cmdline=["/games/portal2_linux"],
        cgroup="/user.slice/user-1000.slice/user@1000.service/app.slice/app-steam-app620-905.scope",
    )
    assert "interactive game is already running" in (runner.preflight(proc) or "")


def test_vanishing_pid_and_bad_meminfo_safe(tmp_path: Path):
    proc = tmp_path / "proc"
    proc.mkdir()
    (proc / "meminfo").write_text("not-valid-meminfo\n")
    reader = watch.Reader(proc=proc)
    assert reader.available() is None
    assert reader.one(999999) is None

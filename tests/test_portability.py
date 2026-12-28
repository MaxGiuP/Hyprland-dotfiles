"""Portability and hygiene checks for the public Hyprland-dotfiles repo."""

from __future__ import annotations

from pathlib import Path
import re
import subprocess


REPO = Path(__file__).resolve().parents[1]


def git_ls_files() -> list[Path]:
    # Include both tracked files and newly added (not yet committed) files under core dirs
    out = subprocess.check_output(
        ["git", "-C", str(REPO), "ls-files", "--cached", "--others", "--exclude-standard"],
        text=True,
    )
    return [REPO / line for line in out.splitlines() if line and (REPO / line).is_file()]


def test_no_hardcoded_linmax_paths():
    offenders: list[str] = []
    for path in git_ls_files():
        rel = str(path.relative_to(REPO))
        if "/tests/" in rel or rel.startswith("tests/") or rel == "DESKTOP.md":
            continue
        if path.is_symlink() or path.suffix.lower() in {".png", ".jpg", ".svg", ".webp", ".woff", ".ttf", ".pyc", ".lock"}:
            continue
        try:
            text = path.read_text(encoding="utf-8")
        except UnicodeDecodeError:
            continue
        if "/home/linmax" in text or 'USER: "linmax"' in text or 'LOGNAME: "linmax"' in text:
            offenders.append(rel)
    assert not offenders, f"Found hardcoded /home/linmax or USER=linmax in: {offenders}"


def test_no_hardcoded_monitors_in_core_lua_or_qml():
    pattern = re.compile(r"\b(DP-1|HDMI-A-1|HDMI-A-2)\b")
    offenders: list[str] = []

    lua_files = list((REPO / "dotfiles/.config/hypr").glob("*.lua")) + list(
        (REPO / "dotfiles/.config/hypr/hyprland").glob("*.lua")
    )
    for path in lua_files:
        text = path.read_text(encoding="utf-8")
        # Ignore comment-only mentions
        code_lines = [ln for ln in text.splitlines() if not ln.lstrip().startswith("--")]
        if pattern.search("\n".join(code_lines)):
            offenders.append(str(path.relative_to(REPO)))

    qml_root = REPO / "dotfiles/.config/quickshell/ii"
    skip_names = {"expansion_overview_smoke.qml", "MoreConfig.qml", "Config.qml"}
    for path in qml_root.rglob("*.qml"):
        rel = str(path.relative_to(REPO))
        if "/tests/" in rel or "/debug/" in rel or path.name in skip_names:
            continue
        text = path.read_text(encoding="utf-8")
        if pattern.search(text):
            offenders.append(rel)

    assert not offenders, f"Found hardcoded monitor connectors in core config: {offenders}"


def test_no_stale_backups_or_elf_binaries():
    bad: list[str] = []
    for path in git_ls_files():
        rel = str(path.relative_to(REPO))
        if rel.endswith((".old", ".new", ".bak")) or "caelestia.bak/" in rel or "installed_listfile" in rel:
            bad.append(rel)
            continue
        if path.is_symlink():
            continue
        try:
            with path.open("rb") as fh:
                if fh.read(4) == b"\x7fELF":
                    bad.append(f"ELF:{rel}")
        except OSError:
            continue
    assert not bad, f"Found stale backups or committed ELF binaries: {bad}"


def test_shell_scripts_syntax():
    scripts = [
        REPO / "install.sh",
        REPO / "update.sh",
        *sorted((REPO / "dotfiles/.config/hypr/hyprland/scripts").glob("*.sh")),
        *sorted((REPO / "plugins").rglob("*.sh")),
    ]
    failed: list[str] = []
    for script in scripts:
        if not script.is_file() or script.name == "fuzzel-emoji.sh":
            continue
        res = subprocess.run(["bash", "-n", str(script)], capture_output=True, text=True)
        if res.returncode != 0:
            failed.append(f"{script.relative_to(REPO)}: {res.stderr.strip()}")
    assert not failed, "Shell syntax errors:\n" + "\n".join(failed)

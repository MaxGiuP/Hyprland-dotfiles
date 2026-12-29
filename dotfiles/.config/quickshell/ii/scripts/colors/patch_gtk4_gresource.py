#!/usr/bin/env python3
"""Patch unitless padding/margin CSS bugs inside a GTK4 WhiteSur GResource."""
from __future__ import annotations

import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path
from xml.sax.saxutils import escape

import gi

gi.require_version("Gio", "2.0")
from gi.repository import Gio  # noqa: E402

PREFIX = "/org/gnome/theme"
CACHE_VERSION = "v1"

_RE_FIRST_UNITLESS = re.compile(
    r"(\b(?:padding|margin)\s*:\s*)([1-9]\d*)(\s+[0-9]+(?:px|em|rem|%)\b)"
)
_RE_SECOND_UNITLESS = re.compile(
    r"(\b(?:padding|margin)\s*:\s*[0-9]+(?:px|em|rem|%)\s+)([1-9]\d*)(\s*;)"
)


def patch_css_text(css: str) -> str:
    css = _RE_FIRST_UNITLESS.sub(r"\1\2px\3", css)
    css = _RE_SECOND_UNITLESS.sub(r"\1\2px\3", css)
    return css


def _atomic_copy(src: Path, dst: Path) -> None:
    dst.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp_name = tempfile.mkstemp(prefix=f".{dst.name}.", dir=dst.parent)
    os.close(fd)
    tmp_path = Path(tmp_name)
    try:
        shutil.copyfile(src, tmp_path)
        tmp_path.chmod(0o644)
        os.replace(tmp_path, dst)
    except Exception:
        tmp_path.unlink(missing_ok=True)
        raise


def _walk_resources(res: Gio.Resource, path: str) -> list[str]:
    entries: list[str] = []
    for child in sorted(res.enumerate_children(path, Gio.ResourceLookupFlags.NONE)):
        full = f"{path.rstrip('/')}/{child}"
        if child.endswith("/"):
            entries.extend(_walk_resources(res, full))
        else:
            entries.append(full)
    return entries


def patch_gresource(src: Path, dst: Path, cache_dir: Path | None = None) -> int:
    if not src.is_file():
        return 0
    compiler = shutil.which("glib-compile-resources")
    if not compiler:
        return 0

    st = src.stat()
    cache_file: Path | None = None
    if cache_dir is not None:
        cache_dir.mkdir(parents=True, exist_ok=True)
        cache_file = cache_dir / f"gtk4-{st.st_size}-{st.st_mtime_ns}-{CACHE_VERSION}.gresource"
        if cache_file.is_file() and cache_file.stat().st_size > 0:
            if dst.resolve() != cache_file.resolve():
                _atomic_copy(cache_file, dst)
            return 0

    res = Gio.Resource.load(str(src))
    entries = _walk_resources(res, PREFIX)
    if not entries:
        return 1

    with tempfile.TemporaryDirectory(prefix="gtk4-gres-patch-") as tmp:
        extract_dir = Path(tmp) / "src"
        extract_dir.mkdir(parents=True, exist_ok=True)

        xml_lines = [
            '<?xml version="1.0" encoding="UTF-8"?>',
            "<gresources>",
            f'  <gresource prefix="{escape(PREFIX)}">',
        ]

        for entry in entries:
            rel = entry[len(PREFIX) :].lstrip("/")
            out_path = extract_dir / rel
            out_path.parent.mkdir(parents=True, exist_ok=True)
            data = res.lookup_data(entry, Gio.ResourceLookupFlags.NONE).get_data() or b""
            if rel.endswith(".css"):
                text = patch_css_text(data.decode("utf-8"))
                out_path.write_text(text, encoding="utf-8")
            else:
                out_path.write_bytes(data)

            if rel.endswith((".css", ".svg")):
                xml_lines.append(f'    <file compressed="true">{escape(rel)}</file>')
            else:
                xml_lines.append(f"    <file>{escape(rel)}</file>")

        xml_lines.append("  </gresource>")
        xml_lines.append("</gresources>")

        xml_path = Path(tmp) / "gtk.gresource.xml"
        xml_path.write_text("\n".join(xml_lines) + "\n", encoding="utf-8")

        compiled = Path(tmp) / "gtk.gresource"
        subprocess.run(
            [
                compiler,
                f"--sourcedir={extract_dir}",
                f"--target={compiled}",
                str(xml_path),
            ],
            check=True,
        )

        if cache_file is not None:
            _atomic_copy(compiled, cache_file)
        _atomic_copy(compiled, dst)

    return 0


def main(argv: list[str]) -> int:
    if len(argv) < 3 or len(argv) > 4:
        print(
            "Usage: patch_gtk4_gresource.py <source_gresource> <target_gresource> [cache_dir]",
            file=sys.stderr,
        )
        return 2
    src = Path(argv[1])
    dst = Path(argv[2])
    cache_dir = Path(argv[3]) if len(argv) == 4 else None
    return patch_gresource(src, dst, cache_dir)


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))

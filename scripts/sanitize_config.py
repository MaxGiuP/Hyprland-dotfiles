#!/usr/bin/env python3
"""Sanitize a live illogical-impulse config.json into a portable repo template."""

from __future__ import annotations

import json
from pathlib import Path
import re
import sys


def sanitize(src: Path, dst: Path) -> None:
    cfg = json.loads(src.read_text(encoding="utf-8"))
    cfg.setdefault("ai", {})["systemPrompt"] = (
        "## Style\n"
        "- Direct, concise, technically rigorous. Prefer crisp bullet points and concrete answers.\n\n"
        "## Desktop Context\n"
        "- Desktop: {DISTRO} Linux with Hyprland (Lua config at ~/.config/hypr/hyprland.lua) and Quickshell (ii / Material You theme at ~/.config/quickshell/ii/).\n"
        "- Environment: {DE} | Time: {DATETIME} | Focused app: {WINDOWCLASS}\n"
    )
    dyn = cfg.setdefault("background", {}).setdefault("dynamic", {})
    dyn["city"] = ""
    dyn["latitude"] = 0
    dyn["longitude"] = 0
    dyn["directory"] = "__HOME__/Pictures/Wallpapers/dynamic-system"
    cfg["background"]["thumbnailPath"] = "__HOME__/Pictures/Wallpapers/dynamic-system/night/04-dark-night.png"
    cfg["background"]["wallpaperPath"] = "__HOME__/Pictures/Wallpapers/dynamic-system/night/04-dark-night.png"

    weather = cfg.setdefault("bar", {}).setdefault("weather", {})
    weather["city"] = ""
    weather["enableGPS"] = True

    exp = cfg.setdefault("desktopExpansion", {})
    exp["bluetoothRetry"] = []
    exp["displayProfiles"] = []

    if "screenRecord" in cfg and isinstance(cfg["screenRecord"], dict):
        cfg["screenRecord"]["savePath"] = "__HOME__/Videos"

    raw = json.dumps(cfg, indent=4) + "\n"
    raw = re.sub(r"/home/[^/\"\\]+", "__HOME__", raw)
    dst.parent.mkdir(parents=True, exist_ok=True)
    dst.write_text(raw, encoding="utf-8")


def main() -> int:
    if len(sys.argv) != 3:
        print(f"Usage: {sys.argv[0]} <src-config.json> <dst-config.json>", file=sys.stderr)
        return 2
    sanitize(Path(sys.argv[1]), Path(sys.argv[2]))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

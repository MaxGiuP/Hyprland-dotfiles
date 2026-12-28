#!/usr/bin/env python3
"""Apply persistent Quickshell effect preferences to the running compositor."""
import argparse
import json
import os
from pathlib import Path
import re
import subprocess
import sys

PRESETS = {"balanced": (7, 3), "fullGlass": (13, 5)}


def build_commands(preset="balanced", reduce_motion=False, accent="#89b4fa", secondary_accent=None):
    size, passes = PRESETS.get(preset, PRESETS["balanced"])
    if not isinstance(accent, str) or not re.fullmatch(r"#[0-9a-fA-F]{6}", accent):
        accent = "#89b4fa"
    if isinstance(secondary_accent, str) and re.fullmatch(r"#[0-9a-fA-F]{6}", secondary_accent):
        border_lua = f'{{colors = {{"rgba({accent[1:]}ee)", "rgba({secondary_accent[1:]}99)"}}, angle = 45}}'
    else:
        border_lua = f'"rgba({accent[1:]}dd)"'
    return [
        f"hl.config({{decoration = {{blur = {{size = {size}, passes = {passes}}}}}}})",
        f'require("hyprland.game_mode").set_desktop_motion({"false" if reduce_motion else "true"})',
        f"hl.config({{general = {{col = {{active_border = {border_lua}}}}}}})",
    ]


def read_json(path):
    try:
        value = json.loads(path.read_text())
        return value if isinstance(value, dict) else {}
    except (OSError, ValueError):
        return {}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--preset", choices=tuple(PRESETS))
    parser.add_argument("--reduce-motion", choices=("true", "false"))
    parser.add_argument("--accent")
    parser.add_argument("--accent-secondary")
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()
    config_dir = Path(os.environ.get("XDG_CONFIG_HOME", Path.home() / ".config"))
    state_dir = Path(os.environ.get("XDG_STATE_HOME", Path.home() / ".local/state"))
    config = read_json(config_dir / "illogical-impulse/config.json")
    theme = read_json(state_dir / "quickshell/user/generated/colors.json")
    preset = args.preset or config.get("appearance", {}).get("effects", {}).get("preset", "balanced")
    reduce_motion = (args.reduce_motion == "true") if args.reduce_motion is not None else bool(config.get("accessibility", {}).get("reduceMotion", False))
    accent = args.accent or theme.get("primary", "#89b4fa")
    secondary_accent = args.accent_secondary or theme.get("tertiary")
    commands = build_commands(preset, reduce_motion, accent, secondary_accent)
    if args.dry_run:
        print("; ".join(commands))
        return 0
    try:
        result = subprocess.run(["hyprctl", "eval", "; ".join(commands)], text=True, capture_output=True, timeout=8)
    except (OSError, subprocess.TimeoutExpired) as error:
        print(f"Desktop effects: {error}", file=sys.stderr)
        return 1
    if result.returncode or any(line.strip() != "ok" for line in result.stdout.splitlines() if line.strip()):
        print(result.stdout + result.stderr, file=sys.stderr)
        return 1
    print(f"Applied {preset} desktop effects (motion {'reduced' if reduce_motion else 'enabled'})")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

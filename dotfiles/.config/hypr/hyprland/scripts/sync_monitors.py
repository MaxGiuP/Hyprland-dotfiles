#!/usr/bin/env python3
"""Dynamic Hyprland monitor layout, workspace-bank & dual-touchscreen mapper.

Uses native Hyprland 0.55+ Lua `hyprctl eval` (`hl.monitor`, `hl.workspace_rule`,
`hl.device`, `hl.dispatch`).

Works out of the box on:
  - 1-monitor laptops / desktops (workspaces 1-10)
  - 2021+ ASUS ZenBook Duo (eDP-1 top + eDP-2 ScreenPad Plus below + dual touchscreens)
  - Arbitrary 2/3+ monitor desktop setups (10-workspace banks per active output)

Optional user override for touchscreen/stylus output mapping:
  ~/.config/illogical-impulse/touch-map.json   e.g. {"ELAN9008:00 ...": "eDP-1"}
"""

from __future__ import annotations

import argparse
import json
import os
from pathlib import Path
import socket
import subprocess
import time


INTERNAL_PREFIXES = ("eDP-", "LVDS-", "DSI-")


def is_internal(name: str) -> bool:
    return name.startswith(INTERNAL_PREFIXES)


def order_monitors(monitors: list[dict]) -> list[dict]:
    """Return active monitors ordered deterministically: primary first."""
    active = [m for m in monitors if not m.get("disabled", False) and m.get("name")]
    if not active:
        return []

    names = {m["name"] for m in active}
    dual_edp = "eDP-1" in names and "eDP-2" in names

    def sort_key(m: dict) -> tuple:
        name = m["name"]
        if dual_edp:
            if name == "eDP-1":
                return (0, 0, 0, name)
            if name == "eDP-2":
                return (1, 0, 0, name)
            return (2, int(m.get("x", 0)), int(m.get("y", 0)), name)
        at_origin = 0 if (int(m.get("x", 0)) == 0 and int(m.get("y", 0)) == 0) else 1
        internal_rank = 0 if is_internal(name) else 1
        area = int(m.get("width", 0)) * int(m.get("height", 0))
        return (internal_rank if at_origin == 0 else 2 + internal_rank, at_origin, -area, name)

    return sorted(active, key=sort_key)


def compute_dual_edp_layout(monitors: list[dict], *, has_saved_layout: bool) -> list[str]:
    """Stack eDP-2 directly underneath eDP-1 when no saved monitor_layout.lua exists."""
    if has_saved_layout:
        return []
    by_name = {m.get("name"): m for m in monitors if not m.get("disabled", False)}
    edp1 = by_name.get("eDP-1")
    edp2 = by_name.get("eDP-2")
    if not edp1 or not edp2:
        return []

    scale1 = float(edp1.get("scale") or 1.0)
    h1 = int(edp1.get("height") or 1080)
    y2 = int(round(h1 / scale1))
    # Only issue rules if eDP-2 is not already positioned directly beneath eDP-1.
    if int(edp1.get("x", 0)) == 0 and int(edp1.get("y", 0)) == 0 and int(edp2.get("x", 0)) == 0 and int(edp2.get("y", 0)) == y2:
        return []
    return [
        f'hl.monitor({{ output = "eDP-1", mode = "preferred", position = "0x0", scale = {scale1:g} }})',
        f'hl.monitor({{ output = "eDP-2", mode = "preferred", position = "0x{y2}", scale = 1 }})',
    ]


def compute_workspace_commands(ordered: list[dict]) -> list[str]:
    """Assign 10-workspace persistent banks across active monitors (max 3 banks)."""
    cmds: list[str] = []
    for bank_idx, mon in enumerate(ordered[:3]):
        name_q = json.dumps(mon["name"])
        start = bank_idx * 10 + 1
        end = start + 9
        for ws in range(start, end + 1):
            extra = ', layout = "scrolling"' if ws == end else ""
            cmds.append(
                f'hl.workspace_rule({{ workspace = "{ws}", monitor = {name_q}, persistent = true{extra} }})'
            )
    return cmds


def compute_touch_commands(
    ordered: list[dict],
    devices: dict,
    user_map: dict[str, str] | None = None,
) -> list[str]:
    """Map touchscreens and styluses to their physical displays."""
    if not ordered:
        return []
    user_map = user_map or {}
    names = {m["name"] for m in ordered}
    internal = [m["name"] for m in ordered if is_internal(m["name"])]
    touch_devs = [d.get("name", "") for d in (devices.get("touch") or []) if d.get("name")]
    tablet_devs = [d.get("name", "") for d in (devices.get("tablets") or []) if d.get("name")]

    cmds: list[str] = []
    dual_edp = "eDP-1" in names and "eDP-2" in names

    def assign(dev_name: str, target: str) -> None:
        cmds.append(f"hl.device({{ name = {json.dumps(dev_name)}, output = {json.dumps(target)} }})")

    for idx, dev in enumerate(touch_devs):
        if dev in user_map and user_map[dev] in names:
            assign(dev, user_map[dev])
        elif dual_edp:
            # On ZenBook Duo (UX482), prefer lower-index ELAN digitizer on eDP-1, second on eDP-2.
            low = dev.lower()
            if "screenpad" in low or "bottom" in low or "secondary" in low:
                assign(dev, "eDP-2")
            elif "main" in low or "primary" in low or "top" in low:
                assign(dev, "eDP-1")
            else:
                assign(dev, "eDP-1" if idx == 0 else "eDP-2")
        elif len(internal) == 1:
            assign(dev, internal[0])

    for idx, dev in enumerate(tablet_devs):
        if dev in user_map and user_map[dev] in names:
            assign(dev, user_map[dev])
        elif dual_edp:
            assign(dev, "eDP-1" if idx == 0 else "eDP-2")
        elif len(internal) == 1:
            assign(dev, internal[0])

    return cmds


def plan_commands(
    monitors: list[dict],
    devices: dict,
    *,
    has_saved_layout: bool = False,
    user_touch_map: dict[str, str] | None = None,
) -> list[str]:
    ordered = order_monitors(monitors)
    if not ordered:
        return []
    cmds: list[str] = []
    cmds.extend(compute_dual_edp_layout(monitors, has_saved_layout=has_saved_layout))
    cmds.extend(compute_workspace_commands(ordered))
    cmds.extend(compute_touch_commands(ordered, devices, user_touch_map))
    return cmds


def hyprctl_json(args: list[str]) -> list | dict | None:
    try:
        out = subprocess.check_output(["hyprctl", "-j", *args], text=True, stderr=subprocess.DEVNULL, timeout=5)
        return json.loads(out)
    except (OSError, subprocess.SubprocessError, ValueError):
        return None


def load_user_touch_map() -> dict[str, str]:
    path = Path(os.environ.get("XDG_CONFIG_HOME", Path.home() / ".config")) / "illogical-impulse/touch-map.json"
    if not path.is_file():
        return {}
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
        return {str(k): str(v) for k, v in data.items()} if isinstance(data, dict) else {}
    except (OSError, ValueError):
        return {}


def apply_once(*, focus_initial: bool = False, dry_run: bool = False) -> int:
    monitors = hyprctl_json(["monitors"])
    devices = hyprctl_json(["devices"]) or {}
    if not isinstance(monitors, list) or not monitors:
        return 0
    saved_layout = Path(os.environ.get("XDG_CONFIG_HOME", Path.home() / ".config")) / "hypr/hyprland/monitor_layout.lua"
    cmds = plan_commands(
        monitors,
        devices,
        has_saved_layout=saved_layout.is_file(),
        user_touch_map=load_user_touch_map(),
    )
    if focus_initial:
        ordered = order_monitors(monitors)
        for bank_idx, mon in enumerate(ordered[:3]):
            raw = json.dumps(f"workspace {mon['name']},{bank_idx * 10 + 1}")
            cmds.append(f"hl.dispatch(hl.dsp.exec_raw({raw}))")
    if dry_run:
        for c in cmds:
            print(c)
        return 0
    if cmds:
        subprocess.run(
            ["hyprctl", "eval", "\n".join(cmds)],
            check=False,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
    return 0


def watch_events() -> int:
    sig = os.environ.get("HYPRLAND_INSTANCE_SIGNATURE")
    runtime = os.environ.get("XDG_RUNTIME_DIR", f"/run/user/{os.getuid()}")
    sock_path = Path(runtime) / "hypr" / (sig or "") / ".socket2.sock"
    if not sig or not sock_path.exists():
        return apply_once(focus_initial=True)

    apply_once(focus_initial=True)
    while True:
        try:
            with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as s:
                s.connect(str(sock_path))
                buf = ""
                while True:
                    chunk = s.recv(4096)
                    if not chunk:
                        break
                    buf += chunk.decode("utf-8", errors="ignore")
                    while "\n" in buf:
                        line, buf = buf.split("\n", 1)
                        if line.startswith(("monitoradded>>", "monitorremoved>>", "monitoraddedv2>>", "monitorremovedv2>>")):
                            time.sleep(0.35)
                            apply_once(focus_initial=False)
        except OSError:
            time.sleep(2)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--watch", action="store_true", help="Listen to Hyprland monitor hotplug events")
    parser.add_argument("--focus-initial", action="store_true", help="Focus the first workspace of each monitor bank")
    parser.add_argument("--dry-run", action="store_true", help="Print planned Hyprland Lua statements without running them")
    args = parser.parse_args(argv)
    if args.watch:
        return watch_events()
    return apply_once(focus_initial=args.focus_initial, dry_run=args.dry_run)


if __name__ == "__main__":
    raise SystemExit(main())

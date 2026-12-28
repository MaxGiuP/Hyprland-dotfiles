#!/usr/bin/env bash

set -euo pipefail

timeout_minutes="${1:-10}"
sleep_after_locked_minutes="${2:-15}"
auto_lock="${3:-1}"
sleep_when_locked="${4:-1}"
display_off_minutes="${5:-1}"
display_off_when_locked="${6:-1}"

case "${timeout_minutes}" in ''|*[!0-9]*) timeout_minutes=10 ;; esac
case "${sleep_after_locked_minutes}" in ''|*[!0-9]*) sleep_after_locked_minutes=15 ;; esac
case "${display_off_minutes}" in ''|*[!0-9]*) display_off_minutes=1 ;; esac
case "${auto_lock}" in 0|1) ;; *) auto_lock=1 ;; esac
case "${sleep_when_locked}" in 0|1) ;; *) sleep_when_locked=1 ;; esac
case "${display_off_when_locked}" in 0|1) ;; *) display_off_when_locked=1 ;; esac

config_path="${XDG_CONFIG_HOME:-$HOME/.config}/hypr/hypridle.conf"

python3 - "$config_path" "$timeout_minutes" "$sleep_after_locked_minutes" "$auto_lock" "$sleep_when_locked" "$display_off_minutes" "$display_off_when_locked" <<'PY'
from pathlib import Path
import re
import subprocess
import sys

path = Path(sys.argv[1])
lock_minutes = max(1, min(240, int(sys.argv[2])))
sleep_after_locked_minutes = max(1, min(240, int(sys.argv[3])))
auto_lock = int(sys.argv[4]) == 1
sleep_when_locked = int(sys.argv[5]) == 1
display_off_minutes = max(1, min(60, int(sys.argv[6])))
display_off_when_locked = int(sys.argv[7]) == 1

lock_seconds = lock_minutes * 60
display_seconds = (lock_minutes + display_off_minutes) * 60
suspend_seconds = (lock_minutes + sleep_after_locked_minutes) * 60

start = "# >>> quickshell managed idle lock >>>"
end = "# <<< quickshell managed idle lock <<<"
parts = [
    f"{start}\n"
    "# Stage 1: unlocked inactivity -> lock (paused by coffee cup / Keep awake).\n"
    "# Manual locking and before_sleep_cmd remain unconditional."
]

if auto_lock:
    parts.append(
        "listener {\n"
        f"    timeout = {lock_seconds}\n"
        "    on-timeout = $lock_cmd\n"
        "    condition_cmd = ~/.config/hypr/hyprland/scripts/quickshell_idle_lock_allowed.sh ii\n"
        "    condition_retry = 15\n"
        "}"
    )

if display_off_when_locked:
    parts.append(
        "# Stage 2a: power down displays once locked (independent of coffee cup).\n"
        "listener {\n"
        f"    timeout = {display_seconds}\n"
        "    on-timeout = ~/.config/hypr/hyprland/scripts/hypr_dispatch.sh dpms off\n"
        "    on-resume = ~/.config/hypr/hyprland/scripts/on-dpms-resume.sh\n"
        "    ignore_inhibit = true\n"
        "    condition_cmd = ~/.config/hypr/hyprland/scripts/quickshell_locked_dpms_allowed.sh ii\n"
        "    condition_retry = 15\n"
        "}"
    )

if sleep_when_locked:
    parts.append(
        "# Stage 2b: fallback suspend after being locked (Quickshell also runs the exact\n"
        "# post-lock timer so manual Super+L locks sleep after the same delay; honors the\n"
        "# lock-screen \"Don't sleep\" toggle).\n"
        "listener {\n"
        f"    timeout = {suspend_seconds}\n"
        "    on-timeout = $suspend_cmd\n"
        "    ignore_inhibit = true\n"
        "    condition_cmd = ~/.config/hypr/hyprland/scripts/quickshell_locked_idle_action_allowed.sh ii\n"
        "    condition_retry = 30\n"
        "}"
    )

parts.append(end)
block = "\n\n".join(parts)

text = path.read_text() if path.exists() else ""
pattern = re.compile(re.escape(start) + r"[\s\S]*?" + re.escape(end), re.MULTILINE)

if pattern.search(text):
    updated = pattern.sub(block, text)
else:
    trimmed = re.sub(r"\s+$", "", text)
    updated = f"{trimmed}\n\n{block}\n" if trimmed else f"{block}\n"

if updated != text:
    path.write_text(updated)
    subprocess.run(["systemctl", "--user", "try-restart", "hypridle.service"], check=True)
PY

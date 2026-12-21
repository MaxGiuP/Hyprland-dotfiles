#!/usr/bin/env sh

set -eu

app_id=""
if [ "${1:-}" = "--app-id" ]; then
  if [ "$#" -lt 3 ]; then
    echo "Usage: $0 [--app-id <desktop-id>] <command> [args...]" >&2
    exit 1
  fi
  app_id="$2"
  shift 2
fi

if [ "$#" -eq 0 ]; then
  echo "Usage: $0 [--app-id <desktop-id>] <command> [args...]" >&2
  exit 1
fi

if [ -z "$app_id" ] && [ "${1:-}" = "gtk-launch" ] && [ "$#" -ge 2 ]; then
  app_id="$2"
fi

unit_name=""
if [ -n "$app_id" ] && command -v systemd-escape >/dev/null 2>&1; then
  clean_id="${app_id%.desktop}"
  if [ -n "$clean_id" ]; then
    escaped_id="$(systemd-escape -- "$clean_id" 2>/dev/null || true)"
    if [ -n "$escaped_id" ]; then
      unit_name="app-Hyprland-${escaped_id}-$$.scope"
    fi
  fi
fi

# Use setsid + exec into systemd-run so launch_detached.sh returns immediately
# and never re-invokes "$@" in a fallback branch if the app later exits non-zero
# or is Force Stopped (SIGKILL -> exit 137) from Mission Center.
if command -v systemd-run >/dev/null 2>&1 && [ -S "${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/bus" ]; then
  if [ -n "$unit_name" ]; then
    if command -v setsid >/dev/null 2>&1; then
      setsid -f systemd-run --user --scope --quiet --collect --slice=app.slice --same-dir \
        --unit="$unit_name" -- "$@" >/dev/null 2>&1
    else
      systemd-run --user --scope --quiet --collect --slice=app.slice --same-dir \
        --unit="$unit_name" -- "$@" >/dev/null 2>&1 &
    fi
    exit 0
  fi

  if command -v setsid >/dev/null 2>&1; then
    setsid -f systemd-run --user --scope --quiet --collect --slice=app.slice --same-dir \
      -- "$@" >/dev/null 2>&1
  else
    systemd-run --user --scope --quiet --collect --slice=app.slice --same-dir \
      -- "$@" >/dev/null 2>&1 &
  fi
  exit 0
fi

if command -v setsid >/dev/null 2>&1; then
  setsid -f "$@" >/dev/null 2>&1
  exit 0
fi

"$@" >/dev/null 2>&1 &

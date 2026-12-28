#!/usr/bin/env bash
# Capture the active window via in-memory OCR into the local Screen Recall FTS5 vault.
set -euo pipefail

script="${HOME}/.config/quickshell/ii/scripts/desktop_expansion/screen_recall.py"
out="$(python3 "$script" capture --mode active-window)"

ok="$(jq -r '.ok // false' <<<"$out" 2>/dev/null || echo false)"
if [[ "$ok" != "true" ]]; then
    err="$(jq -r '.error // "Capture failed"' <<<"$out" 2>/dev/null || echo "Capture failed")"
    notify-send "Screen Recall" "$err" -t 2500 -a "Shell" || true
    exit 1
fi

skipped="$(jq -r '.data.skipped // false' <<<"$out")"
reason="$(jq -r '.data.reason // empty' <<<"$out")"
words="$(jq -r '.data.words // 0' <<<"$out")"
dup="$(jq -r '.data.duplicate // false' <<<"$out")"

if [[ "$skipped" == "true" ]]; then
    if [[ "$reason" == "private_window" ]]; then
        notify-send "Screen Recall" "Skipped private/sensitive window" -t 1800 -a "Shell" || true
    else
        notify-send "Screen Recall" "No readable text found" -t 1800 -a "Shell" || true
    fi
elif [[ "$dup" == "true" ]]; then
    notify-send "Screen Recall" "Already indexed (updated timestamp)" -t 1600 -a "Shell" || true
else
    notify-send "Screen Recall" "Indexed active window (${words} words)" -t 1800 -a "Shell" || true
fi

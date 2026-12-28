#!/usr/bin/env bash
# Keep screenshots in the pipeline. Preserve the clipboard on cancel or empty OCR.
set -euo pipefail
read -r -a options <<< "${SLURP_ARGS:-}"
region=$(slurp "${options[@]}") || exit 0
[[ -n $region ]] || exit 0
if text=$(grim -g "$region" - | tesseract stdin stdout) && [[ $text =~ [^[:space:]] ]]; then
    printf '%s' "$text" | wl-copy
    if [[ "${II_SCREEN_RECALL_HOOK:-1}" != "0" ]]; then
        recall_script="${HOME}/.config/quickshell/ii/scripts/desktop_expansion/screen_recall.py"
        if [[ -f "$recall_script" ]]; then
            win_json="$(hyprctl activewindow -j 2>/dev/null || echo '{}')"
            app_class="$(jq -r '.class // .initialClass // empty' <<<"$win_json" 2>/dev/null || true)"
            win_title="$(jq -r '.title // .initialTitle // empty' <<<"$win_json" 2>/dev/null || true)"
            ws_name="$(jq -r '.workspace.name // empty' <<<"$win_json" 2>/dev/null || true)"
            printf '%s' "$text" | python3 "$recall_script" ingest \
                --source region-ocr \
                --app-class "$app_class" \
                --window-title "$win_title" \
                --workspace "$ws_name" >/dev/null 2>&1 &
        fi
    fi
else
    notify-send 'Screen text' 'No text was copied. Try selecting a clearer region.' || true
    exit 1
fi

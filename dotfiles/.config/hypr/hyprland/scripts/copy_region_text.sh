#!/usr/bin/env bash
# Keep screenshots in the pipeline. Preserve the clipboard on cancel or empty OCR.
set -euo pipefail
read -r -a options <<< "${SLURP_ARGS:-}"
region=$(slurp "${options[@]}") || exit 0
[[ -n $region ]] || exit 0
if text=$(grim -g "$region" - | tesseract stdin stdout) && [[ $text =~ [^[:space:]] ]]; then
    printf '%s' "$text" | wl-copy
else
    notify-send 'Screen text' 'No text was copied. Try selecting a clearer region.' || true
    exit 1
fi

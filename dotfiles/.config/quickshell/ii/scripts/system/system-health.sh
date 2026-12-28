#!/usr/bin/env bash
set -u

action="${1:-snapshot}"

has_tv_mode() {
    local enabled_file="${XDG_CONFIG_HOME:-$HOME/.config}/illogical-impulse/enabled-plugins.txt"
    if [[ -f "$enabled_file" ]] && grep -qx 'tv-mode' "$enabled_file"; then
        return 0
    fi
    systemctl --user list-unit-files tv-mode-daemon.service --no-legend 2>/dev/null | grep -q '^tv-mode-daemon\.service'
}

services=(
    quickshell.service
    kdeconnect-bridge.service
    kdeconnect-cursor-sync.service
)
if has_tv_mode; then
    services+=(tv-mode-daemon.service)
fi

if [[ "$action" == "restart-bridges" ]]; then
    systemctl --user restart "${services[@]:1}"
    exit $?
fi

if [[ "$action" == "open-logs" ]]; then
    exec kitty --class QSHealth --title "Quickshell Health Logs" \
        journalctl --user -u quickshell.service -b -f
fi

declare -A service_states=()
for unit in "${services[@]}"; do
    service_states["$unit"]="unknown"
done

while IFS=$'\t' read -r unit state; do
    [ -n "$unit" ] || continue
    service_states["$unit"]="${state:-unknown}"
done < <(
    systemctl --user show "${services[@]}" --property=Id,ActiveState --no-pager 2>/dev/null \
        | awk -F= '
            function emit() {
                if (id != "")
                    print id "\t" (state != "" ? state : "unknown")
                id = ""
                state = ""
            }
            $1 == "Id" { id = substr($0, 4); next }
            $1 == "ActiveState" { state = substr($0, 13); next }
            NF == 0 { emit() }
            END { emit() }
        '
)

for unit in "${services[@]}"; do
    printf 'service\t%s\t%s\n' "$unit" "${service_states[$unit]}"
done

# Include failed units beyond the core shell bridges. Keep the scopes
# separate and expose partial failures rather than reporting a false zero.
scopes=0
for scope in user system; do
    if failed=$(LC_ALL=C timeout 3s systemctl "--$scope" --failed --type=service --no-legend --no-pager --plain 2>/dev/null); then
        ((scopes+=1))
        while read -r unit _; do
            [[ "$unit" == *.service ]] || continue
            if [[ "$scope" == system ]]; then unit="system/$unit"; fi
            printf 'service\t%s\tfailed\n' "$unit"
        done <<< "$failed"
    fi
done
printf 'failedScopes\t%d\n' "$scopes"
LC_ALL=C df -B1 --output=avail,pcent / 2>/dev/null | awk 'NR==2 {
    gsub(/%/, "", $2)
    printf "disk\t%s\ndiskFree\t%s\n", $2, $1
}'

temperature="$(LC_ALL=C sensors 2>/dev/null | awk '
    /Package id 0:/ {gsub(/[+°C]/, "", $4); print int($4); exit}
    /Tctl:/ {gsub(/[+°C]/, "", $2); print int($2); exit}
')"
printf 'temperature\t%s\n' "${temperature:-0}"

read -r qml_warnings crashes < <(
    journalctl --user -u quickshell.service -b -o cat -p warning --no-pager --quiet 2>/dev/null \
        | awk 'BEGIN { warnings=0; crashes=0 } { warnings++ } /SIGSEGV|dumped core|status=11/ { crashes++ } END { print warnings, crashes }'
)
printf 'warnings\t%s\n' "${qml_warnings:-0}"
printf 'crashes\t%s\n' "${crashes:-0}"

profile="$(powerprofilesctl get 2>/dev/null || printf unknown)"
printf 'power\t%s\n' "$profile"
printf 'complete\t1\n'

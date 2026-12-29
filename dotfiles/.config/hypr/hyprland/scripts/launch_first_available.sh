#!/bin/sh
for cmd in "$@"; do
    [ -z "$cmd" ] && continue
    executable=${cmd%%[[:space:]]*}
    command -v -- "$executable" >/dev/null 2>&1 || continue
    case "$cmd" in
        *[\|\&\;\<\>\(\)\$\`\\\*?\[\]\'\"~]*) exec sh -c "$cmd" ;;
        *) set -- $cmd; exec "$@" ;;
    esac
done
exit 127

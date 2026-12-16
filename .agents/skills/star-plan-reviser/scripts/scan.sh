#!/usr/bin/env bash
# Thin wrapper invoking the shared STAR flow scanner.
target="$(dirname -- "${BASH_SOURCE[0]}")/../../../../.agents/scripts/scan.sh"
[ -r "$target" ] || { printf '%s: cannot load .agents/scripts/scan.sh; run execs/update.sh\n' "${0##*/}" >&2; exit 2; }
exec "${BASH:-bash}" "$target" "$@"

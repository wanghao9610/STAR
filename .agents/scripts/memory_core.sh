#!/usr/bin/env bash
# Shared core for STAR's project-memory index hook (conventions §12).
# Sourced by each harness's thin star_memory.sh adapter.

if declare -F star_memory_run >/dev/null 2>&1; then
    return 0 2>/dev/null || exit 0
fi

# Build one sorted index line per memory file under $1, newest verified date first.
star__memory_entries() { # $1 = store directory, $2 = 180-day cutoff
    local cutoff="$2"
    [ -d "$1" ] || return 0
    set -- "$1"/*.md
    [ -f "$1" ] || return 0
    awk -v cutoff="${cutoff}" '
        # A memory is its frontmatter: type, scope, verified, and summary. A
        # legacy file without summary falls back to its first non-empty body line.
        { sub(/\r$/, "") }
        FNR == 1 { if (pending) emit(); cur = FILENAME; infm = 0; pending = 0; split("", f) }
        FNR == 1 && /^---$/ { infm = 1; next }
        infm == 1 && /^---$/ { infm = 2; if (f["summary"] != "") emit(); else pending = 1; next }
        infm == 1 && match($0, /^[a-z_]+: */) { f[substr($0, 1, index($0, ":") - 1)] = substr($0, RLENGTH + 1) }
        pending && infm == 2 && NF { f["summary"] = $0; emit(); pending = 0 }
        END { if (pending) emit() }
        function emit(    slug, line) {
            slug = cur; sub(/.*\//, "", slug); sub(/\.md$/, "", slug)
            line = "- " f["type"] " · " f["scope"] " · " f["verified"] " · [" slug "](" slug ".md) — " f["summary"]
            if (f["type"] == "env" && cutoff != "" && f["verified"] < cutoff)
                line = line "  [stale: verify before relying on it]"
            print f["verified"] "\t" line
        }
    ' "$@" | LC_ALL=C sort -r | cut -f2-
}

# Atomically create a per-session Kimi dedup marker and prune stale markers.
star__memory_kimi_dedup() { # $1 = raw stdin payload -> returns 1 if already emitted
    local input="$1" sid marker_dir marker tmp
    sid=$(printf '%s' "${input}" | star_json_field session_id 2>/dev/null | LC_ALL=C tr -cd 'A-Za-z0-9._-')
    case "${sid}" in
        ''|.|..) return 0 ;;
    esac
    marker_dir="${TMPDIR:-/tmp}/star-kimi-$(id -u)"
    marker="${marker_dir}/memory_${sid}"
    if [ -d "${marker_dir}" ] && [ -O "${marker_dir}" ] && [ ! -L "${marker_dir}" ]; then
        if [ -f "${marker}" ] && [ -O "${marker}" ] && [ ! -L "${marker}" ]; then
            return 1
        fi
    fi
    if mkdir -p "${marker_dir}" 2>/dev/null && chmod 700 "${marker_dir}" 2>/dev/null && \
       [ -d "${marker_dir}" ] && [ -O "${marker_dir}" ] && [ ! -L "${marker_dir}" ]; then
        tmp="$(mktemp "${marker_dir}/.tmp.XXXXXX" 2>/dev/null)" || tmp=""
        if [ -n "${tmp}" ]; then
            chmod 600 "${tmp}" 2>/dev/null || true
            mv -f -- "${tmp}" "${marker}" 2>/dev/null || rm -f -- "${tmp}" 2>/dev/null || true
        fi
        find "${marker_dir}" -maxdepth 1 -type f -mtime +7 -exec rm -f -- {} + 2>/dev/null || true
    fi
    return 0
}

# Entrypoint called by each harness adapter.
# Usage: star_memory_run <root> <mode> <event> [first_cli_arg]
#   mode: hook | devin | cursor | agy | plain | kimi
star_memory_run() {
    local root="$1" mode="$2" event="$3" arg="${4:-}"
    local list=false input="" cutoff shared machine header ctx
    [ "${arg}" = "--list" ] && list=true

    if ! $list; then
        case "${mode}" in
            plain) ;;
            kimi) input=$(cat) ;;
            *) cat >/dev/null 2>&1 ;;
        esac
    fi

    # Both BSD (-v-180d) and GNU (-d '180 days ago') date spellings for the 180-day cutoff.
    cutoff="$(date -v-180d +%Y-%m-%d 2>/dev/null || date -d '180 days ago' +%Y-%m-%d 2>/dev/null || true)"

    shared="$(star__memory_entries "${root}/.star/memory" "${cutoff}")"
    machine="$(star__memory_entries "${root}/.star/memory/local" "${cutoff}")"
    [ -n "${shared}${machine}" ] || return 0

    if $list; then
        [ -n "${shared}" ] && printf 'Shared (.star/memory/):\n%s\n' "${shared}"
        [ -n "${machine}" ] && printf 'Machine-local (.star/memory/local/):\n%s\n' "${machine}"
        return 0
    fi

    if [ "${mode}" = "kimi" ]; then
        star__memory_kimi_dedup "${input}" || return 0
    fi

    header="STAR project memory — what earlier sessions in this repository learned, recorded under .star/memory/ rather than in your own memory store. Each line is a pointer, not the fact: type · scope · last verified · file — summary. Open the file under .star/memory/ before acting on one. A scope naming a machine or a plan applies only there, and where a memory disagrees with a file in the repository, the file wins. Recording a new one: docs/mds/star-workflow/research-workflow-conventions.md section 12."
    case "${mode}" in
        plain|kimi)
            printf '%s\n' "${header}"
            [ -n "${shared}" ] && printf 'Shared (.star/memory/):\n%s\n' "${shared}"
            [ -n "${machine}" ] && printf 'Machine-local (.star/memory/local/):\n%s\n' "${machine}"
            return 0 ;;
    esac

    ctx="${header}"
    [ -n "${shared}" ] && ctx="${ctx}
Shared (.star/memory/):
${shared}"
    [ -n "${machine}" ] && ctx="${ctx}
Machine-local (.star/memory/local/):
${machine}"
    star_json_context "${mode}" "${event}" "${ctx}"
}

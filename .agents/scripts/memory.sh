#!/usr/bin/env bash
# Shared core for STAR's project-memory index hook across all 9 harnesses
# (conventions §12). Sourced by each harness's thin star_memory.sh adapter.
# Requires Bash 3.2 and POSIX awk (zero jq/Python/Perl dependency).

if declare -F star_memory_run >/dev/null 2>&1; then
    return 0 2>/dev/null || exit 0
fi

_star_mem_dir="${BASH_SOURCE[0]}"
case "${_star_mem_dir}" in */*) _star_mem_dir="${_star_mem_dir%/*}" ;; *) _star_mem_dir=. ;; esac

# Domain configuration (overridden when ported to STAGE/STORY).
STAR_MEMORY_STORE_REL="${STAR_MEMORY_STORE_REL:-.star/memory}"
STAR_MEMORY_HEADER="${STAR_MEMORY_HEADER:-STAR project memory — what earlier sessions in this repository learned, recorded under .star/memory/ rather than in your own memory store. Each line is a pointer, not the fact: type · scope · last verified · file — summary. Open the file under .star/memory/ before acting on one. A scope naming a machine or a plan applies only there, and where a memory disagrees with a file in the repository, the file wins. Recording a new one: docs/mds/star-workflow/research-workflow-conventions.md section 12.}"

# Collect readable regular *.md files from $1 into caller's STAR_MEM_FILES.
# Iterates per entry so a leading directory, broken symlink, or unreadable file
# never causes valid memories beside it to be skipped.
star__memory_collect() { # $1 = store directory
    local dir="$1" f
    STAR_MEM_FILES=()
    [ -d "${dir}" ] || return 0
    for f in "${dir}"/*.md; do
        [ -f "${f}" ] && [ -r "${f}" ] || continue
        STAR_MEM_FILES+=("${f}")
    done
}

# Build one sorted index line per collected memory file, newest verified date
# first. Strips CRLF, anchors frontmatter strictly on FNR == 1 && /^---$/,
# supports quoted `verified:` values, and flags `env` memories older than 180d.
star__memory_entries() { # $1 = 180-day cutoff (YYYY-MM-DD or empty), $2... = readable .md files
    local cutoff="$1"
    shift
    (( $# > 0 )) || return 0
    awk -v cutoff="${cutoff}" '
        # Strip CRLF so Windows-edited memory files parse identically.
        { sub(/\r$/, "") }
        # A memory is its frontmatter: type, scope, verified, and summary. A
        # legacy file without summary falls back to its first non-empty body line.
        FNR == 1 { if (pending) emit(); cur = FILENAME; infm = 0; pending = 0; split("", f) }
        FNR == 1 && /^---$/ { infm = 1; next }
        infm == 1 && /^---$/ { infm = 2; if (f["summary"] != "") emit(); else pending = 1; next }
        infm == 1 && match($0, /^[a-z_]+: */) { f[substr($0, 1, index($0, ":") - 1)] = substr($0, RLENGTH + 1) }
        pending && infm == 2 && NF { f["summary"] = $0; emit(); pending = 0 }
        END { if (pending) emit() }
        function emit(    slug, line, d) {
            slug = cur; sub(/.*\//, "", slug); sub(/\.md$/, "", slug)
            line = "- " f["type"] " · " f["scope"] " · " f["verified"] " · [" slug "](" slug ".md) — " f["summary"]
            # A quoted date ages and sorts as the date it quotes; the line shows it as written.
            d = f["verified"]; gsub(/^["\047]|["\047]$/, "", d)
            if (f["type"] == "env" && cutoff != "" && d < cutoff)
                line = line "  [stale: verify before relying on it]"
            print d "\t" line
        }
    ' "$@" | LC_ALL=C sort -r | cut -f2-
}

# Compute the user-scoped, project-path-hashed Kimi dedup marker path into
# caller's _kimi_marker_dir and _kimi_marker. Returns 1 when no usable session_id.
star__memory_kimi_marker() { # $1 = root, $2 = raw stdin payload
    local root="$1" input="$2" sid uid proj_hash
    _kimi_marker_dir=""
    _kimi_marker=""
    # shellcheck source=json.sh
    source "${_star_mem_dir}/json.sh" || return 1
    sid="$(printf '%s' "${input}" | star_json_field session_id 2>/dev/null | LC_ALL=C tr -cd 'A-Za-z0-9._-')"
    case "${sid}" in
        ''|.|..) return 1 ;;
    esac
    uid="${UID:-$(id -u 2>/dev/null || printf 0)}"
    proj_hash="$(printf '%s' "${root}" | cksum 2>/dev/null | awk '{print $1}' || true)"
    [ -n "${proj_hash}" ] || proj_hash="0"
    _kimi_marker_dir="${TMPDIR:-/tmp}/star-kimi-${uid}"
    _kimi_marker="${_kimi_marker_dir}/memory_${proj_hash}_${sid}"
    return 0
}

# Return 0 if the Kimi dedup marker already exists (owned non-symlink), else 1.
star__memory_kimi_seen() { # $1 = marker_dir, $2 = marker
    [ -n "$1" ] && [ -n "$2" ] && \
    [ -d "$1" ] && [ -O "$1" ] && [ ! -L "$1" ] && \
    [ -f "$2" ] && [ -O "$2" ] && [ ! -L "$2" ]
}

# Atomically create the Kimi dedup marker (0700 dir, 0600 temp+mv) and prune
# stale markers older than 7 days.
star__memory_kimi_mark() { # $1 = marker_dir, $2 = marker
    local marker_dir="$1" marker="$2" tmp=""
    [ -n "${marker_dir}" ] && [ -n "${marker}" ] || return 0
    if mkdir -p "${marker_dir}" 2>/dev/null && chmod 700 "${marker_dir}" 2>/dev/null && \
       [ -d "${marker_dir}" ] && [ -O "${marker_dir}" ] && [ ! -L "${marker_dir}" ]; then
        tmp="$(mktemp "${marker_dir}/.tmp.XXXXXX" 2>/dev/null)" || tmp=""
        if [ -n "${tmp}" ]; then
            chmod 600 "${tmp}" 2>/dev/null || true
            mv -f -- "${tmp}" "${marker}" 2>/dev/null || rm -f -- "${tmp}" 2>/dev/null || true
        fi
        find "${marker_dir}" -maxdepth 1 -type f -mtime +7 -exec rm -f -- {} + 2>/dev/null || true
    fi
}

# Entrypoint called by each harness adapter.
# Usage: star_memory_run <root> <mode> <event> [first_cli_arg]
#   mode: hook | devin | cursor | agy | plain | kimi
star_memory_run() {
    local root="$1" mode="$2" event="$3" arg="${4:-}"
    local list=false input="" cutoff="" shared="" machine="" ctx=""
    local store_rel="${STAR_MEMORY_STORE_REL}"
    local _kimi_marker_dir="" _kimi_marker=""
    local -a STAR_MEM_FILES=() shared_files=() local_files=()

    [ "${arg}" = "--list" ] && list=true

    if ! $list; then
        case "${mode}" in
            plain) ;;
            kimi) input=$(cat) ;;
            *) cat >/dev/null 2>&1 ;;
        esac
    fi

    # Kimi O(1) dedup check BEFORE scanning the memory store or forking date/awk.
    if ! $list && [ "${mode}" = "kimi" ]; then
        if star__memory_kimi_marker "${root}" "${input}"; then
            star__memory_kimi_seen "${_kimi_marker_dir}" "${_kimi_marker}" && return 0
        fi
    fi

    # Collect readable .md files and short-circuit before forking date/awk on an
    # empty store (and without writing a Kimi marker, so a memory added later in
    # the same session is still injected on the next turn).
    star__memory_collect "${root}/${store_rel}"
    if (( ${#STAR_MEM_FILES[@]} > 0 )); then
        shared_files=("${STAR_MEM_FILES[@]}")
    fi
    star__memory_collect "${root}/${store_rel}/local"
    if (( ${#STAR_MEM_FILES[@]} > 0 )); then
        local_files=("${STAR_MEM_FILES[@]}")
    fi
    (( ${#shared_files[@]} > 0 || ${#local_files[@]} > 0 )) || return 0

    # Try native BSD/GNU date spelling first based on OSTYPE.
    case "${OSTYPE:-}" in
        darwin*|*bsd*)
            cutoff="$(date -v-180d +%Y-%m-%d 2>/dev/null || date -d '180 days ago' +%Y-%m-%d 2>/dev/null || true)" ;;
        *)
            cutoff="$(date -d '180 days ago' +%Y-%m-%d 2>/dev/null || date -v-180d +%Y-%m-%d 2>/dev/null || true)" ;;
    esac

    if (( ${#shared_files[@]} > 0 )); then
        shared="$(star__memory_entries "${cutoff}" "${shared_files[@]}")"
    fi
    if (( ${#local_files[@]} > 0 )); then
        machine="$(star__memory_entries "${cutoff}" "${local_files[@]}")"
    fi
    [ -n "${shared}${machine}" ] || return 0

    if $list; then
        [ -n "${shared}" ] && printf 'Shared (%s/):\n%s\n' "${store_rel}" "${shared}"
        [ -n "${machine}" ] && printf 'Machine-local (%s/local/):\n%s\n' "${store_rel}" "${machine}"
        return 0
    fi

    if [ "${mode}" = "kimi" ] && [ -n "${_kimi_marker}" ]; then
        star__memory_kimi_mark "${_kimi_marker_dir}" "${_kimi_marker}"
    fi

    case "${mode}" in
        plain|kimi)
            printf '%s\n' "${STAR_MEMORY_HEADER}"
            [ -n "${shared}" ] && printf 'Shared (%s/):\n%s\n' "${store_rel}" "${shared}"
            [ -n "${machine}" ] && printf 'Machine-local (%s/local/):\n%s\n' "${store_rel}" "${machine}"
            return 0 ;;
    esac

    # shellcheck source=json.sh
    source "${_star_mem_dir}/json.sh" || {
        echo "${0##*/}: cannot load .agents/scripts/json.sh; run execs/update.sh" >&2
        exit 1
    }
    ctx="${STAR_MEMORY_HEADER}"
    [ -n "${shared}" ] && ctx="${ctx}
Shared (${store_rel}/):
${shared}"
    [ -n "${machine}" ] && ctx="${ctx}
Machine-local (${store_rel}/local/):
${machine}"
    star_json_context "${mode}" "${event}" "${ctx}"
}

#!/usr/bin/env bash
# Shared core for STAR's INVOLVE level resolution and edit-gate path checking
# (conventions §7.7, §7.12, §11.8). Sourced by harness involve gates and level helpers.

if declare -F star_involve_env_level >/dev/null 2>&1; then
    return 0 2>/dev/null || exit 0
fi

# Exact .env INVOLVE parser: low / medium / high only as the literal (optionally
# quoted, exported, indented, comment- or CR-terminated); a later malformed line
# overrides an earlier valid one.
star_involve_env_level() { # $1 = project root -> low | medium | high | empty
    [ -r "$1/.env" ] || return 0
    LC_ALL=C awk '
        /^[[:blank:]]*(export[[:blank:]]+)?INVOLVE=/ { sub(/^[^=]*=/, ""); sub(/\r$/, ""); value = $0 }
        END {
            q = sprintf("%c", 39); lv = "(low|medium|high)"
            if (value !~ ("^(" lv "|\"" lv "\"|" q lv q ")([[:blank:]]+#[^\r]*)?[[:blank:]]*$")) exit
            sub(/[[:blank:]].*$/, "", value); gsub(/"/, "", value); gsub(q, "", value); print value
        }' "$1/.env"
}

# Resolve the involve=<level> token from STAR command arguments outside stop=.
# The final token always counts; otherwise the last token before stop= wins.
star_involve_token() { # $1 = command-args text -> low | medium | high | empty
    local args="$1" words=() last word found=""
    args="${args//$'\r'/ }"
    args="${args//$'\n'/ }"
    read -ra words <<< "${args}"
    [[ ${#words[@]} -gt 0 ]] || return 0
    last="${words[${#words[@]} - 1]}"
    case "${last}" in
        involve=low|involve=medium|involve=high) printf '%s' "${last#involve=}"; return 0 ;;
    esac
    for word in "${words[@]}"; do
        case "${word}" in
            stop=*) break ;;
            involve=low|involve=medium|involve=high) found="${word#involve=}" ;;
        esac
    done
    printf '%s' "${found}"
}

# Parse a typed user prompt: exit 1 if not a leading /star* command, else print
# its involve token (or empty if none) and exit 0.
star_involve_prompt_token() { # $1 = prompt text
    local text="$1" args re='^/star(-[a-z][a-z-]*)?([[:space:]]|$)'
    text="${text#"${text%%[![:space:]]*}"}"
    [[ "${text}" =~ ${re} ]] || return 1
    args="${text#"${BASH_REMATCH[0]}"}"
    star_involve_token "${args}"
}

# Resolve the involve level from a transcript (claude or agy), falling back to .env.
star_involve_from_transcript() { # $1 = harness (claude|agy), $2 = transcript_path, $3 = project_root
    local harness="$1" transcript="$2" root="$3" args level
    if [[ -n "${transcript}" && -r "${transcript}" ]]; then
        args="$(star_json_invocations "${harness}" < "${transcript}" 2>/dev/null)"
        if [[ -n "${args}" ]]; then
            level="$(star_involve_token "${args}")"
            [[ -n "${level}" ]] && { printf '%s' "${level}"; return 0; }
        fi
    fi
    star_involve_env_level "${root}"
}

# Normalize a project root path (collapse repeated slashes, trim trailing slash).
star_involve_normalize_root() { # $1 = directory
    local r="$1"
    while [[ "${r}" == *//* ]]; do r="${r//\/\///}"; done
    r="${r%/}"
    printf '%s' "${r:-/}"
}

# Check whether an edited path (absolute or root-relative) sits inside the
# project or a sibling run worktree (<parent>/<name>--wt/<run>/), outside root
# dot-directories and free of `..` traversal.
star_involve_path_ok() { # $1 = root_logical, $2 = root_physical, $3 = edited path
    local root_logical="$1" root_physical="$2" path="${3%$'\r'}"
    local wt_logical wt_physical wt_name_logical wt_name_physical rel
    [[ -n "${path}" ]] || return 1
    while [[ "${path}" == *//* ]]; do path="${path//\/\///}"; done
    while [[ "${path}" == ./* ]]; do path="${path#./}"; done
    wt_logical="$(dirname -- "${root_logical}")/$(basename -- "${root_logical}")--wt"
    wt_physical="$(dirname -- "${root_physical}")/$(basename -- "${root_physical}")--wt"
    wt_name_logical="${wt_logical##*/}"
    wt_name_physical="${wt_physical##*/}"
    rel="${path}"
    case "${path}" in
        /*)
            case "${path}" in
                "${root_physical}"/*) rel="${path#"${root_physical}"/}" ;;
                "${root_logical}"/*) rel="${path#"${root_logical}"/}" ;;
                "${wt_physical}"/*/*) rel="${path#"${wt_physical}"/}"; [[ "${rel}" == .* ]] && return 1; rel="${rel#*/}" ;;
                "${wt_logical}"/*/*) rel="${path#"${wt_logical}"/}"; [[ "${rel}" == .* ]] && return 1; rel="${rel#*/}" ;;
                *) return 1 ;;
            esac ;;
        ../"${wt_name_physical}"/*/*) rel="${path#../"${wt_name_physical}"/}"; [[ "${rel}" == .* ]] && return 1; rel="${rel#*/}" ;;
        ../"${wt_name_logical}"/*/*) rel="${path#../"${wt_name_logical}"/}"; [[ "${rel}" == .* ]] && return 1; rel="${rel#*/}" ;;
    esac
    while [[ "${rel}" == ./* ]]; do rel="${rel#./}"; done
    case "${rel}" in
        ''|.|..|.*|*/..|*/../*) return 1 ;;
    esac
    return 0
}

# Hardened per-user temp state helpers (Devin session involve state).
star_state_read_line() { # $1 = state file -> prints line 1 if dir and file are user-owned non-symlinks
    local state="$1" dir
    dir="$(dirname -- "${state}")"
    [ -d "${dir}" ] && [ -O "${dir}" ] && [ ! -L "${dir}" ] || return 1
    [ -f "${state}" ] && [ -O "${state}" ] && [ ! -L "${state}" ] || return 1
    head -n 1 "${state}" 2>/dev/null
}

star_state_write_line() { # $1 = state file, $2 = line value
    local state="$1" value="$2" dir tmp
    dir="$(dirname -- "${state}")"
    mkdir -p "${dir}" 2>/dev/null && chmod 700 "${dir}" 2>/dev/null || return 1
    [ -d "${dir}" ] && [ -O "${dir}" ] && [ ! -L "${dir}" ] || return 1
    tmp="$(mktemp "${dir}/.tmp.XXXXXX" 2>/dev/null)" || return 1
    if printf '%s\n' "${value}" > "${tmp}" 2>/dev/null && chmod 600 "${tmp}" 2>/dev/null && \
       mv -f -- "${tmp}" "${state}" 2>/dev/null; then
        find "${dir}" -maxdepth 1 -type f -mtime +7 -exec rm -f -- {} + 2>/dev/null || true
        return 0
    fi
    rm -f -- "${tmp}" 2>/dev/null || true
    return 1
}

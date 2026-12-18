#!/usr/bin/env bash
# Shared core for STAR's INVOLVE level resolution, transcript tail-chunk cache,
# edit-gate path checking, Codex apply_patch envelope validation, and Devin
# atomic session state (conventions §7.7, §7.12, §11.8).
# Requires Bash 3.2 and POSIX awk (zero jq/Python/Perl dependency).

if declare -F star_involve_init_root >/dev/null 2>&1; then
    return 0 2>/dev/null || exit 0
fi

_star_inv_dir="${BASH_SOURCE[0]}"
case "${_star_inv_dir}" in */*) _star_inv_dir="${_star_inv_dir%/*}" ;; *) _star_inv_dir=. ;; esac
# shellcheck source=json.sh
source "${_star_inv_dir}/json.sh" || {
    echo "${0##*/}: cannot load .agents/scripts/json.sh; run execs/update.sh" >&2
    exit 1
}

# STAR allows editing sibling run worktrees (<parent>/<name>--wt/<run>/);
# STAGE and STORY set this to 0.
STAR_INVOLVE_ALLOW_WORKTREE="${STAR_INVOLVE_ALLOW_WORKTREE:-1}"

# Pluggable protected relative-path callback (APFS case-insensitive).
# Receives a lowercased relative path (no leading ./ or //). Root dotfiles/
# dotdirs (`.*`) are always blocked by star_involve_rel_ok; override this in
# STAGE/STORY to block mates/, cycls/*/template/, degree/, miles/*/feedback/.
if ! declare -F star_involve_rel_protected >/dev/null 2>&1; then
    star_involve_rel_protected() { return 1; }
fi

# Lowercase ASCII without forking when already lowercase (APFS case-insensitivity).
star_involve_lower() {
    case "$1" in
        *[A-Z]*) printf '%s' "$1" | LC_ALL=C tr 'A-Z' 'a-z' ;;
        *) printf '%s' "$1" ;;
    esac
}

# Normalize a project root path (collapse repeated slashes, trim trailing slash).
star_involve_normalize_root() { # $1 = directory
    local r="$1"
    while [[ "${r}" == *//* ]]; do r="${r//\/\///}"; done
    r="${r%/}"
    printf '%s' "${r:-/}"
}

# Normalize both logical and physical spellings of the project root so symlinked
# workspaces (e.g. macOS /var -> /private/var) match tool paths regardless of
# which spelling the harness passes.
star_involve_init_root() { # $1 = candidate project root path
    local raw="$1" l p
    while [[ "${raw}" == *//* ]]; do raw="${raw//\/\///}"; done
    raw="${raw%/}"
    l="$(cd -- "${raw}" 2>/dev/null && pwd || true)"
    p="$(cd -- "${raw}" 2>/dev/null && pwd -P || true)"
    while [[ "${l}" == *//* ]]; do l="${l//\/\///}"; done
    while [[ "${p}" == *//* ]]; do p="${p//\/\///}"; done
    STAR_ROOT_LOGICAL="${l:-${raw}}"
    STAR_ROOT_LOGICAL="${STAR_ROOT_LOGICAL%/}"
    STAR_ROOT_PHYSICAL="${p:-${STAR_ROOT_LOGICAL}}"
    STAR_ROOT_PHYSICAL="${STAR_ROOT_PHYSICAL%/}"
    # shellcheck disable=SC2034
    STAR_ROOT="${STAR_ROOT_PHYSICAL}"
}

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
    local args="$1" last word found=""
    local -a words=()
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

# Parse a typed user prompt: exit 1 if not a leading /star*, /swarm, or /teamwork
# command (optionally preceded by a single leading slash wrapper), else print
# its involve token (or empty if none) and exit 0.
star_involve_prompt_token() { # $1 = prompt text
    local text="$1" args re='^(/[a-z0-9_-]+[[:space:]]+)?/(star(-[a-z0-9-]+)?|swarm|teamwork)([[:space:]]|$)'
    text="${text#"${text%%[![:space:]]*}"}"
    [[ "${text}" =~ ${re} ]] || return 1
    args="${text#"${BASH_REMATCH[0]}"}"
    star_involve_token "${args}"
}

# low < medium (or unset) < high.
star_involve_rank() { # $1 = level
    case "$1" in
        low) printf 1 ;;
        high) printf 3 ;;
        *) printf 2 ;;
    esac
}

# Return `<size>:<mtime>:<inode>` for a file if `stat` is available, else empty.
star__involve_file_meta() { # $1 = path
    case "${OSTYPE:-}" in
        darwin*|*bsd*)
            stat -f '%z:%Fm:%i' "$1" 2>/dev/null || stat -c '%s:%y:%i' "$1" 2>/dev/null || true ;;
        *)
            stat -c '%s:%y:%i' "$1" 2>/dev/null || stat -f '%z:%Fm:%i' "$1" 2>/dev/null || true ;;
    esac
}

# Scan a transcript for the latest STAR command involvement state using a
# reverse-chunk growing-tail window (256KB -> 2MB -> 16MB -> full) and a
# user-scoped (size:mtime:inode) cache under ${TMPDIR:-/tmp}/star_cache_${UID}/.
# Prints `typed_seen|typed_token|skill_token`.
star_transcript_involve_state() { # $1 = harness (claude|agy|codex|qwen), $2 = transcript path
    local harness="$1" transcript="$2"
    if [[ -z "${transcript}" || ! -r "${transcript}" ]]; then
        printf '0||'
        return 0
    fi

    local meta="" size="" uid cache_dir cache_key cache_name cache_file
    local can_cache=false cached_k="" cached_v=""
    meta="$(star__involve_file_meta "${transcript}")"
    if [[ -n "${meta}" ]]; then
        size="${meta%%:*}"
        uid="${UID:-$(id -u 2>/dev/null || printf 0)}"
        cache_dir="${TMPDIR:-/tmp}/star_cache_${uid}"
        if [[ ! -e "${cache_dir}" ]]; then
            mkdir -p "${cache_dir}" 2>/dev/null && chmod 700 "${cache_dir}" 2>/dev/null || true
        fi
        if [[ -d "${cache_dir}" && ! -L "${cache_dir}" && -O "${cache_dir}" ]]; then
            chmod 700 "${cache_dir}" 2>/dev/null || true
            cache_key="${harness}|${transcript}|${meta}"
            cache_name="${harness}_${transcript//[^A-Za-z0-9._-]/_}"
            if (( ${#cache_name} > 180 )); then
                cache_name="${cache_name:0:85}_${#cache_name}_${cache_name:${#cache_name}-80}"
            fi
            cache_file="${cache_dir}/${cache_name}.cache"
            can_cache=true
            if [[ -f "${cache_file}" && ! -L "${cache_file}" && -O "${cache_file}" && -r "${cache_file}" ]]; then
                { IFS= read -r cached_k && IFS= read -r cached_v; } < "${cache_file}" 2>/dev/null || true
                if [[ "${cached_k}" == "${cache_key}" ]]; then
                    printf '%s' "${cached_v}"
                    return 0
                fi
            fi
        fi
    fi

    # Reverse-chunk growing tail scan: once a suffix window contains a typed `T`
    # command, everything before it is superseded and never needs to be read.
    local records="" found_t=false win
    case "${size}" in
        ''|*[!0-9]*) size="" ;;
    esac
    if [[ -n "${size}" ]] && (( size > 262144 )); then
        for win in 262144 2097152 16777216; do
            (( win < size )) || break
            records="$(tail -c "${win}" "${transcript}" 2>/dev/null | star_json_invocations "${harness}" 1 2>/dev/null || true)"
            case $'\n'"${records}" in
                *$'\n'T$'\t'*) found_t=true; break ;;
            esac
        done
    fi
    if [[ "${found_t}" != true ]]; then
        records="$(star_json_invocations "${harness}" 0 < "${transcript}" 2>/dev/null || true)"
    fi

    local record typed="" typed_seen=0 skill="" typed_tok="" result
    if [[ -n "${records}" ]]; then
        while IFS= read -r record; do
            case "${record}" in
                T$'\t'*) typed="${record#T$'\t'}"; typed_seen=1; skill="" ;;
                S$'\t'*) skill="$(star_involve_token "${record#S$'\t'}")" ;;
            esac
        done <<< "${records}"
    fi
    (( typed_seen )) && typed_tok="$(star_involve_token "${typed}")"
    result="${typed_seen}|${typed_tok}|${skill}"

    if [[ "${can_cache}" == true ]]; then
        local tmp_file
        tmp_file="$(mktemp "${cache_dir}/.tmp.XXXXXX" 2>/dev/null)" || tmp_file=""
        if [[ -n "${tmp_file}" ]]; then
            if printf '%s\n%s\n' "${cache_key}" "${result}" > "${tmp_file}" 2>/dev/null && \
               chmod 600 "${tmp_file}" 2>/dev/null && \
               mv -f -- "${tmp_file}" "${cache_file}" 2>/dev/null; then
                find "${cache_dir}" -maxdepth 1 -type f -mtime +7 -exec rm -f -- {} + 2>/dev/null || true
            else
                rm -f -- "${tmp_file}" 2>/dev/null || true
            fi
        fi
    fi
    printf '%s' "${result}"
}

# Resolve effective involvement level from transcript (4 harnesses: claude, agy,
# codex, qwen, or none) + .env. A Skill parameter can ONLY escalate (low < medium
# < high), never lower below the user's typed command or .env level.
# Prints low, medium, high, or nothing.
star_resolve_involve_level() { # $1 = harness, $2 = transcript path, $3 = project root
    local harness="$1" transcript="$2" root_dir="$3"
    local state="0||" typed_seen="0" typed_tok="" skill="" base=""
    if [[ "${harness}" != "none" && -n "${transcript}" ]]; then
        state="$(star_transcript_involve_state "${harness}" "${transcript}")"
        typed_seen="${state%%|*}"
        state="${state#*|}"
        typed_tok="${state%%|*}"
        skill="${state#*|}"
    fi
    [[ "${typed_seen}" == "1" ]] && base="${typed_tok}"
    [[ -n "${base}" ]] || base="$(star_involve_env_level "${root_dir}")"
    case "${base}" in
        low|medium|high) ;;
        *) base="" ;;
    esac
    if [[ -n "${skill}" ]] && (( $(star_involve_rank "${skill}") > $(star_involve_rank "${base}") )); then
        printf '%s' "${skill}"
    else
        printf '%s' "${base}"
    fi
}

# Compatibility alias for callers using the previous name.
star_involve_from_transcript() { star_resolve_involve_level "$@"; }

# True when a path relative to the project (or worktree) root is safe to
# auto-approve at involve=low: no leading slash, no `..` traversal, no root
# dotfile or dot-directory, and not protected by star_involve_rel_protected
# (matched case-insensitively for macOS APFS).
star_involve_rel_ok() { # $1 = relative path
    local rel="${1%$'\r'}" rel_lc
    while [[ "${rel}" == *//* ]]; do rel="${rel//\/\///}"; done
    while [[ "${rel}" == ./* ]]; do rel="${rel#./}"; done
    [[ -n "${rel}" ]] || return 1
    case "${rel}" in
        /*|.|..|../*|*/..|*/../*) return 1 ;;
        .*) return 1 ;;
    esac
    rel_lc="$(star_involve_lower "${rel}")"
    star_involve_rel_protected "${rel_lc}" && return 1
    return 0
}

# Resolve an absolute path (free of `..` segments) to its physical path by
# walking up to the nearest existing ancestor directory and following any
# symlink encountered (including leaf file symlinks or broken symlinks, up to
# 16 hops). Prints the canonical physical path; returns 1 on symlink loops or
# unresolvable traversal targets.
star__involve_resolve_phys() { # $1 = absolute path (already free of .. and //)
    local cur="$1" tail="" hops=0 target ldir parent pdir base
    while [[ "${cur}" == *//* ]]; do cur="${cur//\/\///}"; done
    [[ "${cur}" == /* ]] || return 1
    while true; do
        while [[ "${cur}" != "/" && "${cur}" == */ ]]; do cur="${cur%/}"; done
        if [[ -d "${cur}" ]]; then
            pdir="$(cd -- "${cur}" 2>/dev/null && pwd -P)" || return 1
            while [[ "${pdir}" == *//* ]]; do pdir="${pdir//\/\///}"; done
            pdir="${pdir%/}"
            if [[ -n "${tail}" ]]; then
                printf '%s/%s' "${pdir}" "${tail}"
            else
                printf '%s' "${pdir:-/}"
            fi
            return 0
        fi
        if [[ -L "${cur}" ]]; then
            (( ++hops <= 16 )) || return 1
            target="$(readlink "${cur}" 2>/dev/null)" || return 1
            [[ -n "${target}" ]] || return 1
            if [[ "${target}" == /* ]]; then
                cur="${target}"
            else
                parent="${cur%/*}"
                [[ -n "${parent}" ]] || parent="/"
                ldir="$(cd -- "${parent}" 2>/dev/null && pwd -P)" || return 1
                while [[ "${ldir}" == *//* ]]; do ldir="${ldir//\/\///}"; done
                ldir="${ldir%/}"
                while [[ "${target}" == ./* || "${target}" == ../* || "${target}" == "." || "${target}" == ".." ]]; do
                    if [[ "${target}" == "." ]]; then
                        target=""
                    elif [[ "${target}" == ./* ]]; then
                        target="${target#./}"
                    elif [[ "${target}" == ".." ]]; then
                        ldir="${ldir%/*}"; target=""
                    else
                        ldir="${ldir%/*}"; target="${target#../}"
                    fi
                done
                cur="${ldir}${target:+/${target}}"
                [[ -n "${cur}" ]] || cur="/"
            fi
            while [[ "${cur}" == *//* ]]; do cur="${cur//\/\///}"; done
            # Reject or physically resolve any remaining mid-path `..` inside a symlink target.
            case "${cur}" in
                */..|*/../*)
                    parent="${cur%/*}"; base="${cur##*/}"
                    [[ -n "${parent}" ]] || parent="/"
                    if [[ -d "${parent}" ]]; then
                        pdir="$(cd -- "${parent}" 2>/dev/null && pwd -P)" || return 1
                        cur="${pdir%/}/${base}"
                    else
                        return 1
                    fi ;;
            esac
            continue
        fi
        [[ "${cur}" != "/" ]] || { printf '/%s' "${tail}"; return 0; }
        base="${cur##*/}"
        cur="${cur%/*}"
        [[ -n "${cur}" ]] || cur="/"
        tail="${base}${tail:+/${tail}}"
    done
}

# Check whether an edited path (absolute or root-relative) sits inside the
# project (or, when STAR_INVOLVE_ALLOW_WORKTREE=1, a sibling run worktree
# <parent>/<name>--wt/<run>/), resolving existing ancestor directories and
# symlinks physically so internal symlinks pointing outside the project or into
# protected directories (e.g. .env, mates/) can never escape the boundary.
# Supports both 1-arg (`star_involve_path_ok <path>`, after star_involve_init_root)
# and 3-arg (`star_involve_path_ok <root_logical> <root_physical> <path>`).
star_involve_path_ok() {
    local root_logical root_physical path
    if (( $# >= 3 )); then
        root_logical="$1"; root_physical="$2"; path="${3%$'\r'}"
    else
        root_logical="${STAR_ROOT_LOGICAL:-}"; root_physical="${STAR_ROOT_PHYSICAL:-${root_logical}}"; path="${1%$'\r'}"
    fi
    local wt_logical wt_physical wt_name_logical wt_name_physical abs_path phys rel rest
    [[ -n "${path}" && -n "${root_physical}" ]] || return 1
    while [[ "${path}" == *//* ]]; do path="${path//\/\///}"; done
    while [[ "${path}" == ./* ]]; do path="${path#./}"; done
    [[ -n "${path}" ]] || return 1

    wt_logical="${root_logical}--wt"
    wt_physical="${root_physical}--wt"
    wt_name_logical="${wt_logical##*/}"
    wt_name_physical="${wt_physical##*/}"

    abs_path=""
    case "${path}" in
        /*)
            case "${path}" in
                */..|*/../*) return 1 ;;
            esac
            abs_path="${path}" ;;
        ../"${wt_name_physical}"/*/*)
            [[ "${STAR_INVOLVE_ALLOW_WORKTREE}" == "1" ]] || return 1
            rest="${path#../"${wt_name_physical}"/}"
            case "${rest}" in
                .*|*/..|*/../*) return 1 ;;
            esac
            abs_path="${wt_physical}/${rest}" ;;
        ../"${wt_name_logical}"/*/*)
            [[ "${STAR_INVOLVE_ALLOW_WORKTREE}" == "1" ]] || return 1
            rest="${path#../"${wt_name_logical}"/}"
            case "${rest}" in
                .*|*/..|*/../*) return 1 ;;
            esac
            abs_path="${wt_physical}/${rest}" ;;
        *)
            case "${path}" in
                .|..|../*|*/..|*/../*) return 1 ;;
            esac
            abs_path="${root_physical}/${path}" ;;
    esac

    phys="$(star__involve_resolve_phys "${abs_path}")" || return 1
    rel=""
    if [[ "${phys}" == "${root_physical}"/* ]]; then
        rel="${phys#"${root_physical}"/}"
    elif [[ "${STAR_INVOLVE_ALLOW_WORKTREE}" == "1" && "${phys}" == "${wt_physical}"/*/* ]]; then
        rel="${phys#"${wt_physical}"/}"
        [[ "${rel}" == .* ]] && return 1
        rel="${rel#*/}"
    else
        return 1
    fi
    star_involve_rel_ok "${rel}"
}

# Map a working directory inside the initialized project root to its relative
# prefix (empty when equal to the root). Physically resolves existing ancestors
# and symlinks so an internal symlink pointing outside the root is rejected.
star_involve_cwd_rel() { # $1 = working directory; prints relative prefix
    local d="$1" phys=""
    [[ -n "${d}" ]] || return 1
    while [[ "${d}" == *//* ]]; do d="${d//\/\///}"; done
    d="${d%/}"
    [[ -n "${d}" ]] || d="/"
    if [[ "${d}" == /* ]]; then
        case "${d}" in */..|*/../*) return 1 ;; esac
        phys="$(star__involve_resolve_phys "${d}")" || return 1
    else
        case "${d}" in ..|../*|*/..|*/../*) return 1 ;; esac
        phys="$(star__involve_resolve_phys "${STAR_ROOT_PHYSICAL}/${d}")" || return 1
    fi
    if [[ "${phys}" == "${STAR_ROOT_PHYSICAL}" ]]; then
        printf ''
        return 0
    fi
    if [[ -n "${STAR_ROOT_PHYSICAL}" && "${phys}" == "${STAR_ROOT_PHYSICAL}"/* ]]; then
        printf '%s' "${phys#"${STAR_ROOT_PHYSICAL}"/}"
        return 0
    fi
    return 1
}

# Validate that stdin (or $1) is a pure Codex `apply_patch` envelope:
# starts on line 1 with `*** Begin Patch`, ends on the last non-blank line with
# `*** End Patch`, has no nested patch boundaries (preventing chained shell
# commands after `*** End Patch`), contains no `Delete File` or `Move to`, and
# names at least one added/updated file. Prints each edited path, one per line.
star_involve_codex_patch_paths() { # optional $1 = patch text (else reads stdin)
    local awk_prog='
        {
            sub(/\r$/, "")
            lines[++n] = $0
        }
        END {
            while (n > 0 && lines[n] ~ /^[[:space:]]*$/) n--
            if (n < 3) exit 1
            if (lines[1] != "*** Begin Patch") exit 1
            if (lines[n] != "*** End Patch") exit 1
            count = 0
            for (i = 2; i < n; i++) {
                line = lines[i]
                if (line == "*** Begin Patch" || line == "*** End Patch") exit 1
                if (line ~ /^\*\*\* (Delete File|Move to): /) exit 1
                if (line ~ /^\*\*\* (Add|Update) File: /) {
                    sub(/^\*\*\* (Add|Update) File: /, "", line)
                    if (line == "") exit 1
                    print line
                    count++
                }
            }
            if (count == 0) exit 1
        }'
    if (( $# > 0 )); then
        printf '%s\n' "$1" | LC_ALL=C awk "${awk_prog}"
    else
        LC_ALL=C awk "${awk_prog}"
    fi
}

# Hardened per-user temp state helpers (Devin UserPromptSubmit session state).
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

star_devin_state_file() { # $1 = session_id -> path, or return 1 for an unusable id
    local sid uid
    sid="$(printf '%s' "$1" | LC_ALL=C tr -cd 'A-Za-z0-9._-')"
    case "${sid}" in ''|.|..) return 1 ;; esac
    uid="${UID:-$(id -u 2>/dev/null || printf 0)}"
    printf '%s/star-devin-involve-%s/%s' "${TMPDIR:-/tmp}" "${uid}" "${sid}"
}

star_devin_involve_low() { # $1 = project root, $2 = session_id (may be empty)
    local state token
    if state="$(star_devin_state_file "${2:-}")" && token="$(star_state_read_line "${state}")"; then
        if [ -n "${token}" ]; then
            [ "${token}" = low ]
            return
        fi
    fi
    [ "$(star_involve_env_level "$1")" = "low" ]
}

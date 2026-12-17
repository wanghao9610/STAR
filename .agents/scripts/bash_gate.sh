#!/usr/bin/env bash
# Shared Bash permission gate core for involve=low (conventions §7.7).
# Parameterized by STAR_BASH_GATE_PROFILE:
#   - research (default in STAR): enforces system/destructive/git/forced-copy
#     red lines while allowing research workflows (pip, conda, python -c,
#     sbatch, ssh, curl, workspace code overwrites).
#   - writing (used in STAGE/STORY): additionally enforces protected-path
#     boundaries (APFS case-insensitive via star_is_protected_rel), tracked-file
#     overwrite blocks, network/package/HPC blocks, and inline-interpreter blocks.
#
# Returns 0 when the command is safe to auto-approve at involve=low, 1 when it
# is empty or crosses a red line (keeping the normal permission prompt).
# Requires Bash 3.2; zero jq/Python/Perl dependency.

if declare -F star_bash_gate_allow >/dev/null 2>&1; then
    return 0 2>/dev/null || exit 0
fi

_star_bg_dir="${BASH_SOURCE[0]}"
case "${_star_bg_dir}" in */*) _star_bg_dir="${_star_bg_dir%/*}" ;; *) _star_bg_dir=. ;; esac
# shellcheck source=shell_heredoc.sh
source "${_star_bg_dir}/shell_heredoc.sh" || {
    echo "${0##*/}: cannot load .agents/scripts/shell_heredoc.sh; run execs/update.sh" >&2
    exit 1
}

STAR_BASH_GATE_PROFILE="${STAR_BASH_GATE_PROFILE:-research}"

# Pluggable protected-path callback for `writing` profile.
# Receives a lowercased path (repeated slashes collapsed, leading ./ stripped).
# Return 0 when protected, 1 otherwise.
if ! declare -F star_is_protected_rel >/dev/null 2>&1; then
    star_is_protected_rel() {
        case "$1" in
            .env|*/.env) return 0 ;;
        esac
        return 1
    }
fi

star__bg_lower() {
    case "$1" in
        *[A-Z]*) printf '%s' "$1" | LC_ALL=C tr 'A-Z' 'a-z' ;;
        *) printf '%s' "$1" ;;
    esac
}

# Flat quote scanner for Pass 2 (mask_quoted all) and Pass 1 single-quoted grep
# patterns (mask_quoted grep).
star__bg_mask_quoted() { # $1 = grep | all, $2 = command text
    local mode="$1" src="$2" out="" c first="" word="" at_start=1 q="" i
    for ((i = 0; i < ${#src}; i++)); do
        c="${src:i:1}"
        if [[ -n "${q}" ]]; then
            if [[ ( "${q}" == s && "${c}" == "'" ) || ( "${q}" == d && "${c}" == '"' ) ]]; then
                q=""; out+="${c}"; continue
            fi
            if [[ "${mode}" == all ]]; then
                case "${c}" in ';'|'&'|'|'|'('|')'|'<'|'>'|[[:space:]]) c='_' ;; esac
                # A quoted word never reads as a flag here; the first pass has
                # the flags, and a message such as "- add x" is not `-a`.
                [[ "${c}" == '-' && "${out: -1}" == [\'\"] ]] && c='_'
            elif [[ "${q}" == s ]]; then
                case "${first##*/}" in
                    grep|egrep|fgrep) case "${c}" in ';'|'&'|'|'|'('|')'|'<'|'>') c=' ' ;; esac ;;
                esac
            fi
            out+="${c}"; continue
        fi
        case "${c}" in
            "'") q=s ;;
            '"') q=d ;;
            ';'|'&'|'|'|'('|')'|$'\n') first=""; word=""; at_start=1; out+="${c}"; continue ;;
            [[:space:]])
                if (( at_start )) && [[ -n "${word}" ]]; then
                    case "${word}" in *=*) ;; *) first="${word}"; at_start=0 ;; esac
                fi
                word=""; out+="${c}"; continue ;;
        esac
        word+="${c}"
        out+="${c}"
    done
    [[ -z "${q}" ]] || { printf '%s' "${src}"; return; }
    printf '%s' "${out}"
}

star__bg_plain_line() { # $1 = command text
    (( ${#1} <= 4000 )) || return 1
    case "$1" in
        *'#'*|*'\'*|*'`'*|*'$('*|*"\$'"*|*'<<'*) return 1 ;;
    esac
    return 0
}

# Check whether a word names a protected path (APFS case-insensitive via
# star_is_protected_rel). A word counts from after its last `=` or `:`, so
# `--data=mates/x` and `HEAD:mates/x` resolve to the path they carry.
star__bg_protected() { # $1 = a word, quotes shed
    local p="$1"
    if [[ "${p}" == ':('*')'* ]]; then
        p="${p#*)}"
    fi
    p="${p##*[=:]}"
    p="$(star__bg_lower "${p}")"
    while [[ "${p}" == *//* ]]; do p="${p//\/\///}"; done
    while [[ "${p}" == ./* ]]; do p="${p#./}"; done
    star_is_protected_rel "${p}"
}

# Whether a pathspec names the whole tree or current directory.
star__bg_is_blanket_pathspec() { # $1 = pathspec word (quotes already shed)
    local p="$1" magic=""
    [[ -n "${p}" ]] || return 1
    if [[ "${p}" == ':('*')'* ]]; then
        magic="${p#:(}"
        magic="${magic%%)*}"
        p="${p#*)}"
        case ",${magic}," in *,exclude,*|*,!*,*) return 1 ;; esac
        [[ -z "${p}" ]] && return 0
    elif [[ "${p}" == ':/'* ]]; then
        p="${p#:/}"
        [[ -z "${p}" ]] && return 0
    fi
    [[ "${p}" == /* ]] && return 1
    while [[ "${p}" == *//* ]]; do p="${p//\/\///}"; done
    while [[ "${p}" == ./* ]]; do p="${p#./}"; done
    while [[ "${p}" == */ || "${p}" == */. ]]; do
        p="${p%/}"
        p="${p%/.}"
    done
    case "${p}" in
        ''|.|'*'|'**') return 0 ;;
    esac
    return 1
}

# Commands that only read the paths they name. A protected path passes through
# these; any other command naming one keeps its prompt in writing profile.
star__bg_reads_only() { # $1 = command name, then its words
    local name="$1" a
    shift
    case "${name}" in
        cat|head|tail|less|more|grep|egrep|fgrep|rg|diff|cmp|comm|ls|tree|du|wc|file|stat|jq|cut|column|nl|od|xxd|hexdump|strings|shasum|sha1sum|sha256sum|sha512sum|md5|md5sum|cksum|b2sum|pdfinfo|pdffonts|texcount|test|'['|realpath|readlink|basename|dirname|cd|pushd|echo|printf|true|false|:|source|.)
            return 0 ;;
        sed)
            for a in "$@"; do case "${a}" in --in-place*) return 1 ;; --*) ;; -i*|-[!-]*i*) return 1 ;; esac; done
            return 0 ;;
        awk|gawk)
            for a in "$@"; do case "${a}" in -i*|--include*) return 1 ;; esac; done
            return 0 ;;
        sort)
            for a in "$@"; do case "${a}" in -o*|--output*) return 1 ;; esac; done
            return 0 ;;
        find)
            for a in "$@"; do case "${a}" in -fprint*|-fls) return 1 ;; esac; done
            return 0 ;;
    esac
    return 1
}

# Dynamic-scoped helpers reading caller's `base`, `root`, `root_lc`, `root_p_lc`.
star__bg_tracked() {
    [[ -n "$1" ]] || return 1
    local p="$1" dir="${base}"
    if [[ -z "${dir}" ]]; then
        [[ "${p}" == /* ]] || return 0
        dir="${root}"
    fi
    [[ "${p}" == /* ]] || p="${dir}/${p}"
    git -C "${dir}" ls-files --error-unmatch -- "${p}" >/dev/null 2>&1
}

star__bg_tracked_file() {
    local p="$1"
    [[ "${p}" == /* || -z "${base}" ]] || p="${base}/${p}"
    [[ -d "${p}" ]] && return 1
    star__bg_tracked "$1"
}

star__bg_writes_over() {
    [[ -n "$1" && "$1" != - ]] || return 1
    star__bg_protected "$1" || star__bg_tracked_file "$1"
}

star__bg_dir_protected() {
    local d="$1" d_lc d_phys d_phys_lc
    [[ -n "${d}" ]] || return 1
    d_lc="$(star__bg_lower "${d}")"
    case "${d_lc}" in
        "${root_lc}"/*) star__bg_protected "${d_lc#"${root_lc}"/}" && return 0 ;;
    esac
    d_phys="$(cd -- "${d}" 2>/dev/null && pwd -P)" || return 1
    d_phys_lc="$(star__bg_lower "${d_phys}")"
    case "${d_phys_lc}" in
        "${root_p_lc}"/*) star__bg_protected "${d_phys_lc#"${root_p_lc}"/}" ;;
        *) return 1 ;;
    esac
}

# Where a mv, cp, ln, install, or rsync lands, one path per line.
star__bg_landing() { # $1 = entry | contents | install | rsync, then words after command name
    local mode="$1" a dest="" want_t=0 want_v=0 opts=1 d n last
    local -a ops=()
    shift
    for a in "$@"; do
        if (( want_t )); then dest="${a}"; want_t=0; continue; fi
        if (( want_v )); then want_v=0; continue; fi
        if (( opts )); then
            case "${a}" in
                --) opts=0; continue ;;
                -t|--target-directory)
                    if [[ "${mode}" != rsync ]]; then want_t=1; continue; fi ;;
                --target-directory=*)
                    if [[ "${mode}" != rsync ]]; then dest="${a#*=}"; continue; fi ;;
                -t?*)
                    if [[ "${mode}" != rsync ]]; then dest="${a#-t}"; continue; fi ;;
                -m|-o|-g)
                    [[ "${mode}" == install ]] && want_v=1
                    continue ;;
                -S|--suffix)
                    [[ "${mode}" != rsync ]] && want_v=1
                    continue ;;
                --*) continue ;;
                -*t)
                    if [[ "${mode}" != rsync ]]; then want_t=1; continue; fi ;;
                -*t?*)
                    if [[ "${mode}" != rsync ]]; then dest="${a#*t}"; continue; fi ;;
                -*) continue ;;
            esac
        fi
        ops+=("${a}")
    done
    n=${#ops[@]}
    if [[ -z "${dest}" ]]; then
        (( n >= 2 )) || return 0
        last=$((n - 1))
        dest="${ops[last]}"
        unset "ops[last]"
    fi
    d="${dest}"
    [[ "${d}" == /* || -z "${base}" ]] || d="${base}/${d}"
    if [[ -d "${d}" ]]; then
        for a in ${ops[@]+"${ops[@]}"}; do
            if [[ "${mode}" == contents || "${mode}" == rsync ]]; then
                case "${a}" in */|.|..|*/.|*/..) printf '%s\n' "${dest}"; continue ;; esac
            fi
            a="${a%/}"
            printf '%s\n' "${dest%/}/${a##*/}"
        done
    else
        printf '%s\n' "${dest}"
    fi
}

# Evaluate one pass (Pass 1 or Pass 2) completely in-process.
# Returns 0 to allow, 1 to leave the decision to the normal permission prompt.
star__bg_check_pass() { # $1 = pass_cmd, $2 = initial base, $3 = bodies, $4 = root, $5 = root_p, $6 = project_dir_var, $7 = profile
    local pass_cmd="$1" base="$2" pass_bodies="$3" root="$4" root_p="$5" project_dir_var="$6" profile="$7"
    local is_writing=0
    [[ "${profile}" == "writing" ]] && is_writing=1

    local root_lc="" root_p_lc=""
    local protected_re="${STAR_BASH_GATE_PROTECTED_RE:-}"
    local line_names=0 body_names=0 in_protected=0
    local pass_cmd_lc="" pass_bodies_lc=""

    # The overwriting redirections the segment split below would tear apart:
    # `>|` (past noclobber) and zsh's `>!` are a plain `>`, and `>&` keeps a
    # marker in place of its `&`, so `>&file` is read as the write it is while
    # `2>&1` stays a descriptor.
    local dup=$'\x1f'
    pass_cmd="${pass_cmd//'>|'/>}"
    pass_cmd="${pass_cmd//'>!'/>}"
    pass_cmd="${pass_cmd//'>&'/>${dup}}"

    if (( is_writing )); then
        root_lc="$(star__bg_lower "${root}")"
        root_p_lc="$(star__bg_lower "${root_p}")"
        if [[ -n "${protected_re}" ]]; then
            pass_cmd_lc="$(star__bg_lower "${pass_cmd}")"
            [[ "${pass_cmd_lc}" =~ ${protected_re} ]] && line_names=1
            if [[ -n "${pass_bodies}" ]]; then
                pass_bodies_lc="$(star__bg_lower "${pass_bodies}")"
                [[ "${pass_bodies_lc}" =~ ${protected_re} ]] && body_names=1
            fi
        elif [[ -n "${pass_bodies}" ]]; then
            local -a bwords=()
            local bw
            read -ra bwords <<< "${pass_bodies//$'\n'/ }"
            for bw in ${bwords[@]+"${bwords[@]}"}; do
                bw="${bw//[\'\"\\]/}"
                if star__bg_protected "${bw}"; then body_names=1; break; fi
            done
        fi
        star__bg_dir_protected "${base}" && in_protected=1
    fi

    local -a dir_stack=()
    local segment w k rest append to_fd i via_shell via_xargs via_source prev t name touches a a_lc skip
    local j preview imp base_p dir pvar_braced pvar_plain top lmode makes_dirs
    local git_dir cdir sub staged worktree listed want_v after_dd vq cluster rest_f staged_f wt_rm
    local c_is_post c_want c_val c_df c_arg c_raw bad_pushd
    local -a tok=() word=() args=() rargs=() opnds=() sargs=() rsargs=() c_urls=()

    pvar_braced=""
    pvar_plain=""
    if [[ -n "${project_dir_var}" ]]; then
        pvar_braced="\${${project_dir_var}}"
        pvar_plain="\$${project_dir_var}"
    fi

    pass_cmd="$(star_protect_pathspec_magic "${pass_cmd}")"
    while IFS= read -r segment; do
        segment="${segment//$'\x1d'/(}"
        segment="${segment//$'\x1e'/)}"
        read -ra tok <<< "${segment}"
        [[ ${#tok[@]} -gt 0 ]] || continue
        word=()
        for w in "${tok[@]}"; do
            w="${w//\$\'/\'}"; w="${w//\$\"/\"}"
            w="${w//[\'\"\\]/}"
            word+=("${w}")
        done

        # In writing profile, inspect redirection targets (`> f`, `>f`, `2>f`, `>>f`).
        if (( is_writing )); then
            for ((k = 0; k < ${#word[@]}; k++)); do
                w="${word[k]}"
                [[ "${w}" == *'>'* ]] || continue
                rest="${w#*>}"
                append=0
                [[ "${rest}" == '>'* ]] && { append=1; rest="${rest#>}"; }
                to_fd=0
                [[ "${rest}" == "${dup}"* ]] && { to_fd=1; rest="${rest#"${dup}"}"; }
                if [[ -z "${rest}" ]]; then
                    rest="${word[k + 1]:-}"
                    k=$((k + 1))
                fi
                [[ -n "${rest}" ]] || continue
                (( to_fd )) && [[ "${rest}" =~ ^[0-9]*-?$ ]] && continue
                star__bg_protected "${rest}" && return 1
                (( in_protected )) && [[ "${rest}" != /* ]] && return 1
                (( append )) || ! star__bg_tracked_file "${rest}" || return 1
            done
        fi

        # Walk past wrappers, shell keywords, assignments, flags and their
        # values, redirections, and a timeout's duration to the command itself.
        # sudo/su/doas are NEVER unwrapped here — they stay red-line commands.
        i=0
        via_shell=0
        via_xargs=0
        via_source=0
        prev=""
        while [[ ${i} -lt ${#word[@]} ]]; do
            t="${word[i]}"
            case "${t}" in
                '<'|'>'|'>>'|'<<<'|[0-9]'>'|[0-9]'>>'|[0-9]'<'|">${dup}"|[0-9]">${dup}")
                    i=$((i + 2)); continue ;;
                '<'*|'>'*|'')
                    i=$((i + 1)); continue ;;
            esac
            case "${prev}:${t}" in
                xargs:-I|xargs:-J|xargs:-a|xargs:-d|xargs:-E|xargs:-L|xargs:-n|xargs:-P|xargs:-s|xargs:-R|xargs:-S|\
                timeout:-s|timeout:-k|env:-u|env:-C|env:-P|env:-a|nice:-n|ionice:-c|ionice:-n|ionice:-p|ionice:-P|ionice:-u|\
                exec:-a|stdbuf:-i|stdbuf:-o|stdbuf:-e|time:-f|time:-o|caffeinate:-t|caffeinate:-w|\
                shell:-o|shell:+o|shell:--rcfile|shell:--init-file)
                    i=$((i + 2)); continue ;;
                env:--split-string=*)
                    t="${t#--split-string=}"; word[i]="${t}"; [[ -n "${t}" ]] && continue ;;
                env:-S?*|env:-[iv0]*S?*)
                    t="${t#*S}"; word[i]="${t}"; [[ -n "${t}" ]] && continue ;;
            esac
            case "${t##*/}" in
                sh|bash|zsh|dash|ksh)
                    via_shell=1; prev=shell; i=$((i + 1)) ;;
                xargs)
                    via_xargs=1; prev="xargs"; i=$((i + 1)) ;;
                source|.)
                    [[ "${word[i + 1]:-}" == '<'* ]] && return 1
                    via_source=1; prev=source; i=$((i + 1)) ;;
                env|command|exec|eval|nohup|setsid|time|nice|ionice|caffeinate|stdbuf|timeout|gtimeout|if|then|else|elif|do|while|until|'!'|'{')
                    prev="${t##*/}"; [[ "${prev}" == gtimeout ]] && prev=timeout; i=$((i + 1)) ;;
                coproc)
                    prev=coproc; i=$((i + 1))
                    [[ "${word[i + 1]:-}" == '{' ]] && i=$((i + 1)) ;;
                *=*|-*)
                    i=$((i + 1)) ;;
                *)
                    if [[ "${t}" =~ ^[0-9]+(\.[0-9]+)?[smhd]?$ ]]; then
                        i=$((i + 1))
                    else
                        break
                    fi ;;
            esac
        done
        if [[ ${i} -ge ${#word[@]} ]]; then
            (( via_shell )) && return 1
            continue
        fi
        name="${t##*/}"
        args=("${word[@]:i+1}")
        rargs=("${tok[@]:i+1}")

        touches=0
        if (( is_writing )); then
            touches=$(( in_protected || body_names || (via_xargs && line_names) ))
            for a in "${word[@]}"; do
                if [[ -n "${protected_re}" ]]; then
                    a_lc="$(star__bg_lower "${a}")"
                    [[ "${a_lc}" =~ ${protected_re} ]] && { touches=1; break; }
                else
                    star__bg_protected "${a}" && { touches=1; break; }
                fi
            done
        fi

        opnds=()
        skip=0
        for a in ${args[@]+"${args[@]}"}; do
            (( skip )) && { skip=0; continue; }
            case "${a}" in
                '<'|'<<<'|'<>'|'>'|'>>'|">${dup}"|[0-9]'<'|[0-9]'<<<'|[0-9]'<>'|[0-9]'>'|[0-9]'>>'|[0-9]">${dup}") skip=1 ;;
                '<'*|'>'*|[0-9]'<'*|[0-9]'>'*) ;;
                *) opnds+=("${a}") ;;
            esac
        done

        case "${name}" in
            rm|rmdir|unlink|shred|srm|trash)
                return 1 ;;
            sudo|su|doas)
                return 1 ;;
            dd|mkfs*|fdisk|parted|diskutil|truncate)
                return 1 ;;
            shutdown|reboot|halt|poweroff|launchctl|systemctl|service)
                return 1 ;;
            kill|pkill|killall)
                return 1 ;;
            modprobe|insmod|kextload|kextunload)
                return 1 ;;
            apt|apt-get|aptitude|yum|dnf|pacman|zypper|brew|port|softwareupdate|installer|tlmgr|mpm)
                return 1 ;;
            crontab)
                return 1 ;;
            cd|pushd)
                dir=""
                bad_pushd=0
                for a in ${args[@]+"${args[@]}"}; do
                    if [[ "${name}" == pushd ]]; then
                        case "${a}" in
                            -n|+[0-9]*|-[0-9]*) bad_pushd=1; break ;;
                        esac
                    fi
                    case "${a}" in -) dir="-"; break ;; -*) ;; *) dir="${a}"; break ;; esac
                done
                if [[ "${name}" == pushd ]]; then
                    if (( bad_pushd )) || [[ -z "${dir}" ]]; then
                        base=""
                        continue
                    fi
                    dir_stack+=("${base}")
                else
                    [[ -n "${dir}" ]] || dir="${HOME:-}"
                fi
                (( is_writing )) && star__bg_protected "${dir}" && in_protected=1
                if [[ -n "${pvar_braced}" ]]; then
                    dir="${dir//"${pvar_braced}"/${root}}"
                    dir="${dir//"${pvar_plain}"/${root}}"
                fi
                # shellcheck disable=SC2088
                case "${dir}" in
                    ''|*'$'*|*'`'*|-) base="" ;;
                    '~') base="${HOME:-}" ;;
                    '~/'*) [[ -n "${HOME:-}" ]] && base="${HOME}/${dir#\~/}" || base="" ;;
                    '~'*) base="" ;;
                    /*) base="${dir}" ;;
                    *) [[ -n "${base}" ]] && base="${base}/${dir}" ;;
                esac
                (( is_writing )) && star__bg_dir_protected "${base}" && in_protected=1
                continue
                ;;
            popd)
                if [[ ${#args[@]} -gt 0 || ${#dir_stack[@]} -eq 0 ]]; then
                    base=""
                else
                    top=$(( ${#dir_stack[@]} - 1 ))
                    base="${dir_stack[top]}"
                    unset "dir_stack[top]"
                    (( is_writing )) && star__bg_dir_protected "${base}" && in_protected=1
                fi
                continue
                ;;
            find)
                for a in ${args[@]+"${args[@]}"}; do
                    case "${a}" in
                        -delete|-exec|-execdir|-ok|-okdir) return 1 ;;
                    esac
                done
                ;;
            mv|cp|ln|install)
                if [[ "${name}" == mv || "${name}" == cp || "${is_writing}" -eq 1 ]]; then
                    for a in ${args[@]+"${args[@]}"}; do
                        case "${a}" in
                            --) break ;;
                            -f|--force) return 1 ;;
                            --*) ;;
                            -*f*) return 1 ;;
                        esac
                    done
                fi
                if (( is_writing )); then
                    case "${name}" in cp) lmode=contents ;; install) lmode=install ;; *) lmode=entry ;; esac
                    while IFS= read -r a; do
                        [[ -n "${a}" ]] || continue
                        star__bg_protected "${a}" && return 1
                        star__bg_tracked "${a}" && return 1
                    done < <(star__bg_landing "${lmode}" ${opnds[@]+"${opnds[@]}"})
                    if [[ "${name}" == cp || "${name}" == install ]]; then
                        (( in_protected || (via_xargs && line_names) )) && return 1
                        makes_dirs=0
                        if [[ "${name}" == install ]]; then
                            for a in ${args[@]+"${args[@]}"}; do
                                case "${a}" in --) break ;; --directory) makes_dirs=1 ;; --*) ;; -*d*) makes_dirs=1 ;; esac
                            done
                        fi
                        (( makes_dirs )) || continue
                    fi
                fi
                ;;
            pip|pip3|pipx|uv|conda|mamba|micromamba|npm|pnpm|yarn|gem|cargo|go|poetry|bundle)
                if (( is_writing )); then
                    for a in ${args[@]+"${args[@]}"}; do
                        case "${a}" in install|i|add|ci|sync|uninstall|remove|update|upgrade|create|get) return 1 ;; esac
                    done
                fi
                ;;
            python|python[0-9]*|php|lua|Rscript|julia|osascript|pwsh|powershell)
                if (( is_writing )); then
                    for ((j = 0; j < ${#args[@]}; j++)); do
                        a="${args[j]}"
                        case "${a}" in
                            --) break ;;
                            -c|-e|-E|--eval|-r|-i|-i*|--in-place*) return 1 ;;
                            -m)
                                if [[ "${name}" == python* && $((j + 1)) -lt ${#args[@]} ]]; then
                                    case "${args[j + 1]}" in
                                        pip|pip3|ensurepip|conda)
                                            for a_lc in "${args[@]}"; do [[ "${a_lc}" == install || "${a_lc}" == uninstall ]] && return 1; done ;;
                                    esac
                                fi ;;
                            --*) ;;
                            -[!-]*[ceEi]*) return 1 ;;
                        esac
                    done
                fi
                ;;
            node|nodejs|deno|bun|perl|ruby)
                if (( is_writing )); then
                    for a in ${args[@]+"${args[@]}"}; do
                        case "${a}" in
                            --) break ;;
                            -c|-e|-E|--eval|-p|--print|-i|-i*|--in-place*) return 1 ;;
                            --*) ;;
                            -[!-]*[ceEpi]*) return 1 ;;
                        esac
                    done
                fi
                ;;
            scp|sftp|ftp|rclone|ssh|mosh|mail|mailx|sendmail|mutt)
                (( is_writing )) && return 1 ;;
            sbatch|srun|salloc|qsub|bsub)
                (( is_writing )) && return 1 ;;
            rsync)
                if (( is_writing )); then
                    for a in ${args[@]+"${args[@]}"}; do
                        case "${a}" in --del|--delete*|--remove-source-files) return 1 ;; -*) ;; *:*) return 1 ;; esac
                    done
                    while IFS= read -r a; do
                        [[ -n "${a}" ]] || continue
                        star__bg_protected "${a}" && return 1
                        star__bg_tracked "${a}" && return 1
                    done < <(star__bg_landing rsync ${opnds[@]+"${opnds[@]}"})
                fi
                ;;
            curl)
                if (( is_writing )); then
                    c_is_post=0; c_want=""; vq=""
                    c_urls=()
                    for ((j = 0; j < ${#args[@]}; j++)); do
                        c_arg="${args[j]}"
                        c_raw="${rargs[j]}"
                        if [[ -n "${vq}" ]]; then
                            star_open_quote "${c_raw}"
                            continue
                        fi
                        if [[ -n "${c_want}" ]]; then
                            case "${c_want}" in
                                o) star__bg_writes_over "${c_arg}" && return 1 ;;
                                X)
                                    case "${c_arg}" in
                                        GET|HEAD) ;;
                                        POST) c_is_post=1 ;;
                                        *) return 1 ;;
                                    esac ;;
                                d)
                                    if [[ "${c_arg}" == @* && "${c_arg}" != @- ]]; then
                                        c_df="${c_arg#@}"
                                        star__bg_protected "${c_df}" && return 1
                                        star__bg_tracked_file "${c_df}" && return 1
                                        case "${c_df}" in /*|..|../*|*/..|*/..*) return 1 ;; esac
                                    fi ;;
                                url) c_urls+=("${c_arg}") ;;
                            esac
                            c_want=""
                            star_open_quote "${c_raw}"
                            continue
                        fi
                        case "${c_arg}" in
                            '<'|'<<'|'<<<'|'<>'|'>'|'>>'|">${dup}"|[0-9]'<'|[0-9]'<<'|[0-9]'<<<'|[0-9]'<>'|[0-9]'>'|[0-9]'>>'|[0-9]">${dup}")
                                c_want=skip ;;
                            '<'*|'>'*|[0-9]'<'*|[0-9]'>'*) ;;
                            --)
                                for ((k = j + 1; k < ${#args[@]}; k++)); do
                                    case "${args[k]}" in
                                        '<'|'<<'|'<<<'|'<>'|'>'|'>>'|">${dup}"|[0-9]'<'|[0-9]'<<'|[0-9]'<<<'|[0-9]'<>'|[0-9]'>'|[0-9]'>>'|[0-9]">${dup}")
                                            k=$((k + 1)) ;;
                                        '<'*|'>'*|[0-9]'<'*|[0-9]'>'*) ;;
                                        *) c_urls+=("${args[k]}") ;;
                                    esac
                                done
                                break ;;
                            -o|--output) c_want=o ;;
                            --output=*) star__bg_writes_over "${c_arg#*=}" && return 1; star_open_quote "${c_raw}" ;;
                            -o?*) star__bg_writes_over "${c_arg#-o}" && return 1; star_open_quote "${c_raw}" ;;
                            -O|--remote-name|--remote-name-all) return 1 ;;
                            -T|-T*|--upload-file|--upload-file=*|-F|-F*|--form|--form=*|--form-string|--form-string=*|-K|-K*|--config|--config=*|--next|-:)
                                return 1 ;;
                            -d|--data|--data-ascii|--data-binary|--data-raw|--data-urlencode|--json)
                                c_is_post=1; c_want=d ;;
                            --data=*|--data-ascii=*|--data-binary=*|--data-raw=*|--data-urlencode=*|--json=*)
                                c_is_post=1
                                c_val="${c_arg#*=}"
                                if [[ "${c_val}" == @* && "${c_val}" != @- ]]; then
                                    c_df="${c_val#@}"
                                    star__bg_protected "${c_df}" && return 1
                                    star__bg_tracked_file "${c_df}" && return 1
                                    case "${c_df}" in /*|..|../*|*/..|*/..*) return 1 ;; esac
                                fi
                                star_open_quote "${c_raw}" ;;
                            -d?*)
                                c_is_post=1
                                c_val="${c_arg#-d}"
                                if [[ "${c_val}" == @* && "${c_val}" != @- ]]; then
                                    c_df="${c_val#@}"
                                    star__bg_protected "${c_df}" && return 1
                                    star__bg_tracked_file "${c_df}" && return 1
                                    case "${c_df}" in /*|..|../*|*/..|*/..*) return 1 ;; esac
                                fi
                                star_open_quote "${c_raw}" ;;
                            -X|--request) c_want=X ;;
                            --request=*)
                                case "${c_arg#*=}" in
                                    GET|HEAD) ;;
                                    POST) c_is_post=1 ;;
                                    *) return 1 ;;
                                esac ;;
                            -X?*)
                                case "${c_arg#-X}" in
                                    GET|HEAD) ;;
                                    POST) c_is_post=1 ;;
                                    *) return 1 ;;
                                esac ;;
                            --url) c_want=url ;;
                            --url=*) c_urls+=("${c_arg#*=}"); star_open_quote "${c_raw}" ;;
                            -H|--header|-A|--user-agent|-e|--referer|-b|--cookie|-c|--cookie-jar|-m|--max-time|--connect-timeout|--retry|--retry-delay|--retry-max-time|-w|--write-out|-x|--proxy|-u|--user|-r|--range|-D|--dump-header|--resolve|--cacert|--cert|--key)
                                c_want=skip ;;
                            -H?*) star_open_quote "${c_raw}" ;;
                            --*=*) star_open_quote "${c_raw}" ;;
                            --*) ;;
                            -[!-]*[FTKO]*) return 1 ;;
                            -[!-]*d) c_is_post=1; c_want=d ;;
                            -[!-]*d?*)
                                c_is_post=1
                                c_val="${c_arg#*d}"
                                if [[ "${c_val}" == @* && "${c_val}" != @- ]]; then
                                    c_df="${c_val#@}"
                                    star__bg_protected "${c_df}" && return 1
                                    star__bg_tracked_file "${c_df}" && return 1
                                    case "${c_df}" in /*|..|../*|*/..|*/..*) return 1 ;; esac
                                fi
                                star_open_quote "${c_raw}" ;;
                            -[!-]*o) c_want=o ;;
                            -[!-]*o?*) star__bg_writes_over "${c_arg#*o}" && return 1; star_open_quote "${c_raw}" ;;
                            -[!-]*X) c_want=X ;;
                            -[!-]*H|-[!-]*A|-[!-]*e|-[!-]*b|-[!-]*c|-[!-]*m|-[!-]*w|-[!-]*x|-[!-]*u|-[!-]*r|-[!-]*D)
                                c_want=skip ;;
                            -*) star_open_quote "${c_raw}" ;;
                            *) c_urls+=("${c_arg}"); star_open_quote "${c_raw}" ;;
                        esac
                    done
                    if (( c_is_post )); then
                        (( ${#c_urls[@]} == 1 )) || return 1
                        case "${c_urls[0]}" in
                            https://api.semanticscholar.org/graph/v1/paper/batch|https://api.semanticscholar.org/graph/v1/paper/batch\?*) ;;
                            *) return 1 ;;
                        esac
                    fi
                fi
                ;;
            wget)
                if (( is_writing )); then
                    for ((j = 0; j < ${#args[@]}; j++)); do
                        case "${args[j]}" in
                            --post-data*|--post-file*|--method*|--body-data*|--body-file*) return 1 ;;
                            -O|--output-document|-[!-]*O) star__bg_writes_over "${args[j + 1]:-}" && return 1 ;;
                            --output-document=*) star__bg_writes_over "${args[j]#*=}" && return 1 ;;
                            -O?*|-[!-]*O?*) star__bg_writes_over "${args[j]#*O}" && return 1 ;;
                        esac
                    done
                fi
                ;;
            gh)
                if (( is_writing )); then
                    case "${args[1]:-}" in view|list|status|diff|checks) ;; *) return 1 ;; esac
                fi
                ;;
            update.sh|*-update.sh)
                if (( is_writing )); then
                    preview=0
                    for a in ${args[@]+"${args[@]}"}; do
                        case "${a}" in --diff|--dry-run|-h|--help) preview=1 ;; esac
                    done
                    (( preview )) || return 1
                fi
                ;;
            import.sh)
                if (( is_writing )); then
                    imp="${t}"
                    while [[ "${imp}" == ./* ]]; do imp="${imp#./}"; done
                    if [[ "${imp}" == "${root}/execs/scpts/import.sh" || "${imp}" == "${root_p}/execs/scpts/import.sh" ]]; then
                        continue
                    fi
                    if [[ "${imp}" == execs/scpts/import.sh && -n "${base}" ]]; then
                        base_p="$(cd -- "${base}" 2>/dev/null && pwd -P)" || base_p="${base}"
                        [[ "${base_p}" == "${root_p}" ]] && continue
                    fi
                fi
                ;;
            tee)
                if (( is_writing )); then
                    append=0
                    for a in ${args[@]+"${args[@]}"}; do
                        case "${a}" in -a|--append) append=1 ;; esac
                    done
                    for a in ${opnds[@]+"${opnds[@]}"}; do
                        case "${a}" in -*) ;; *) (( append )) || ! star__bg_tracked_file "${a}" || return 1 ;; esac
                    done
                fi
                ;;
            git)
                git_dir="${base}"
                j=0
                while [[ ${j} -lt ${#args[@]} ]]; do
                    case "${args[j]}" in
                        -C)
                            cdir="${args[j + 1]:-}"
                            if [[ "${cdir}" == /* ]]; then
                                git_dir="${cdir}"
                            elif [[ -n "${git_dir}" && -n "${cdir}" ]]; then
                                git_dir="${git_dir}/${cdir}"
                            else
                                git_dir=""
                            fi
                            j=$((j + 2)) ;;
                        -C?*)
                            cdir="${args[j]#-C}"
                            if [[ "${cdir}" == /* ]]; then
                                git_dir="${cdir}"
                            elif [[ -n "${git_dir}" ]]; then
                                git_dir="${git_dir}/${cdir}"
                            else
                                git_dir=""
                            fi
                            j=$((j + 1)) ;;
                        -c|--git-dir|--work-tree|--namespace|--exec-path) j=$((j + 2)) ;;
                        -*) j=$((j + 1)) ;;
                        *) break ;;
                    esac
                done
                [[ ${j} -lt ${#args[@]} ]] || continue
                sub="${args[j]}"
                sargs=("${args[@]:j+1}")
                rsargs=("${rargs[@]:j+1}")
                case "${sub}" in
                    push|clean|rm|rebase|filter-branch|filter-repo|update-ref|replace|prune)
                        return 1 ;;
                    pull)
                        (( is_writing )) && return 1 ;;
                    worktree)
                        if (( is_writing )); then
                            case "${sargs[0]:-}" in remove|prune) return 1 ;; esac
                        else
                            wt_rm=0
                            for a in ${sargs[@]+"${sargs[@]}"}; do
                                case "${a}" in
                                    --) break ;;
                                    remove) wt_rm=1 ;;
                                    -f|--for|--forc|--force|--force=*) (( wt_rm )) && return 1 ;;
                                    --*) ;;
                                    -*f*) (( wt_rm )) && return 1 ;;
                                esac
                            done
                        fi
                        ;;
                    reflog)
                        (( is_writing )) && case "${sargs[0]:-}" in expire|delete) return 1 ;; esac ;;
                    gc)
                        if (( is_writing )); then
                            for a in ${sargs[@]+"${sargs[@]}"}; do
                                case "${a}" in --prune*) return 1 ;; esac
                            done
                        fi ;;
                    stash)
                        case "${sargs[0]:-}" in drop|clear) return 1 ;; esac ;;
                    switch)
                        (( is_writing )) && return 1 ;;
                    checkout)
                        if (( is_writing )); then
                            return 1
                        else
                            for a in ${sargs[@]+"${sargs[@]}"}; do
                                star__bg_is_blanket_pathspec "${a}" && return 1
                            done
                        fi ;;
                    restore)
                        staged=0; worktree=0
                        for a in ${sargs[@]+"${sargs[@]}"}; do
                            case "${a}" in
                                --) break ;;
                                -S|--staged) staged=1 ;;
                                -W|--worktree) worktree=1 ;;
                                --*) ;;
                                -*)
                                    [[ "${a}" == *S* ]] && staged=1
                                    [[ "${a}" == *W* ]] && worktree=1 ;;
                            esac
                        done
                        if (( is_writing )); then
                            (( staged && !worktree )) || return 1
                        elif (( !staged || worktree )); then
                            for a in ${sargs[@]+"${sargs[@]}"}; do
                                star__bg_is_blanket_pathspec "${a}" && return 1
                            done
                        fi
                        ;;
                    reset)
                        if (( is_writing )); then
                            for a in ${sargs[@]+"${sargs[@]}"}; do
                                case "${a}" in
                                    --) break ;;
                                    --ha*|--so*|--me*|--ke*) return 1 ;;
                                    -*|HEAD) ;;
                                    *) return 1 ;;
                                esac
                            done
                        else
                            for a in ${sargs[@]+"${sargs[@]}"}; do
                                case "${a}" in
                                    --) break ;;
                                    --ha*) return 1 ;;
                                esac
                            done
                        fi
                        ;;
                    tag)
                        if (( is_writing && ${#sargs[@]} > 0 )); then
                            listed=0
                            for a in "${sargs[@]}"; do
                                case "${a}" in
                                    --) break ;;
                                    -l|--list|-l*|-n*|--contains*|--no-contains*|--points-at*|--merged*|--no-merged*|--sort=*|--column*|--format|--format=*) listed=1 ;;
                                    -a|-s|-u|-d|-f|-m|-F|-v|--an*|--si*|--lo*|--del*|--forc|--force|--force=*|--mes*|--fi*|--ve*) return 1 ;;
                                    --*) ;;
                                    -*[asudfmFv]*) return 1 ;;
                                esac
                            done
                            (( listed )) || return 1
                        fi
                        ;;
                    branch)
                        if (( is_writing )); then
                            for a in ${sargs[@]+"${sargs[@]}"}; do
                                case "${a}" in
                                    --) break ;;
                                    -d|-D|--del*|-f|--forc|--force|--force=*|-m|-M|--mo*|-c|-C|--cop|--copy) return 1 ;;
                                    --*) ;;
                                    -*[dDfmMcC]*) return 1 ;;
                                esac
                            done
                        fi
                        ;;
                    add|stage)
                        if (( is_writing )); then
                            after_dd=0
                            for a in ${sargs[@]+"${sargs[@]}"}; do
                                if (( ! after_dd )); then
                                    case "${a}" in
                                        --) after_dd=1; continue ;;
                                        -A|--al*|-u|--up*|--no-ignore-r*|-f|--for|--forc|--force) return 1 ;;
                                        --*) continue ;;
                                        -*[Auf]*) return 1 ;;
                                        -*) continue ;;
                                    esac
                                fi
                                star__bg_is_blanket_pathspec "${a}" && return 1
                            done
                        fi
                        ;;
                    commit)
                        if (( is_writing )); then
                            want_v=0; after_dd=0; vq=""
                            for ((k = 0; k < ${#sargs[@]}; k++)); do
                                a="${sargs[k]}"
                                if [[ -n "${vq}" ]]; then
                                    star_open_quote "${rsargs[k]}"
                                    continue
                                fi
                                if (( after_dd )); then
                                    star__bg_is_blanket_pathspec "${a}" && return 1
                                    star__bg_protected "${a}" && return 1
                                    continue
                                fi
                                if (( want_v )); then
                                    want_v=0
                                    star_open_quote "${rsargs[k]}"
                                    continue
                                fi
                                case "${a}" in
                                    --) after_dd=1 ;;
                                    -m|--message|-F|--file|-t|--template|-C|--reuse-message|-c|--reedit-message|--fixup|--squash|--author|--date|--cleanup|--trailer|--pathspec-from-file|-U|--unified|--inter-hunk-context)
                                        case "${rsargs[k]}" in
                                            -*\"\"|-*\'\') ;;
                                            *) want_v=1 ;;
                                        esac ;;
                                    --message=*|--file=*|--template=*|--reuse-message=*|--reedit-message=*|--fixup=*|--squash=*|--author=*|--date=*|--cleanup=*|--trailer=*|--pathspec-from-file=*|--unified=*|--inter-hunk-context=*)
                                        star_open_quote "${rsargs[k]}" ;;
                                    --am*|--all) return 1 ;;
                                    --*) ;;
                                    -*)
                                        cluster="${a#-}"; cluster="${cluster%%[uSCcmFtU]*}"
                                        [[ "${cluster}" == *a* ]] && return 1
                                        rest_f="${a#-}"
                                        rest_f="${rest_f#"${cluster}"}"
                                        if [[ "${rest_f}" == [mFtCcU] ]]; then
                                            case "${rsargs[k]}" in
                                                -*\"\"|-*\'\') ;;
                                                *) want_v=1 ;;
                                            esac
                                        elif [[ -n "${rest_f}" ]]; then
                                            star_open_quote "${rsargs[k]}"
                                        fi ;;
                                    *)
                                        star__bg_is_blanket_pathspec "${a}" && return 1
                                        star__bg_protected "${a}" && return 1 ;;
                                esac
                            done
                            (( in_protected )) && return 1
                            [[ -n "${git_dir}" ]] || return 1
                            while IFS= read -r -d '' staged_f; do
                                star__bg_protected "${staged_f}" && return 1
                            done < <(git -C "${git_dir}" diff --cached --name-only -z 2>/dev/null)
                        fi
                        ;;
                    mv)
                        if (( is_writing )); then
                            for a in ${sargs[@]+"${sargs[@]}"}; do
                                case "${a}" in
                                    --) break ;;
                                    -f|--for|--forc|--force) return 1 ;;
                                    --*) ;;
                                    -*f*) return 1 ;;
                                esac
                            done
                        fi
                        ;;
                esac
                if (( is_writing )); then
                    case "${sub}" in
                        status|diff|log|show|blame|annotate|ls-files|ls-tree|grep|cat-file|rev-parse|shortlog|describe|whatchanged|diff-tree|diff-index|diff-files|check-ignore|check-attr|add|stage|commit) ;;
                        *) (( touches )) && return 1 ;;
                    esac
                fi
                continue
                ;;
        esac

        if (( is_writing && touches && !via_source )); then
            star__bg_reads_only "${name}" ${args[@]+"${args[@]}"} || return 1
        fi
    done < <(printf '%s\n' "${pass_cmd}" | tr ';&|()`' '\n\n\n\n\n\n')

    return 0
}

# Main entry point called by thin harness adapters (.claude and .devin).
# Returns 0 when the command is safe to auto-allow at involve=low, 1 otherwise.
star_bash_gate_allow() { # $1 = cmd, $2 = base (opt), $3 = root (opt), $4 = project_dir_var (opt)
    local cmd="$1" base="${2:-}" root="${3:-}" project_dir_var="${4:-}"
    local profile="${STAR_BASH_GATE_PROFILE:-research}"
    local bodies="" bsnl=$'\\\n' root_p quoted pass1_cmd

    [[ -n "${cmd}" ]] || return 1
    [[ -n "${root}" ]] || root="${PWD}"
    [[ -n "${base}" && -d "${base}" ]] || base="${root}"
    root_p="$(cd -- "${root}" 2>/dev/null && pwd -P)" || root_p="${root}"

    star_strip_heredocs
    cmd="${cmd//"${bsnl}"/ }"
    while [[ "${cmd}" == *$'\n' ]]; do cmd="${cmd%$'\n'}"; done
    [[ -n "${cmd//[[:space:]]/}" ]] || return 1

    # Pass 2 (mask_quoted all) runs in-process and can only tighten Pass 1,
    # never loosen it, closing quoted-metacharacter bypasses without forking.
    if (( ${#cmd} <= 4000 )) && [[ "${cmd}" == *[\'\"]* ]]; then
        quoted="$(star__bg_mask_quoted all "${cmd}")"
        if [[ "${quoted}" != "${cmd}" ]]; then
            star__bg_check_pass "${quoted}" "${base}" "${bodies}" "${root}" "${root_p}" "${project_dir_var}" "${profile}" || return 1
        fi
    fi

    # Pass 1: grep-pattern unmasking stays restricted to plain lines where the
    # flat quote scanner is exact.
    pass1_cmd="${cmd}"
    if star__bg_plain_line "${pass1_cmd}"; then
        pass1_cmd="$(star__bg_mask_quoted grep "${pass1_cmd}")"
    fi
    star__bg_check_pass "${pass1_cmd}" "${base}" "${bodies}" "${root}" "${root_p}" "${project_dir_var}" "${profile}"
}

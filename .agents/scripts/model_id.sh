#!/usr/bin/env bash
# Shared core for STAR's model_id provenance hooks across all 9 harnesses
# (conventions §8). Sourced by each harness's thin star_model_id.sh adapter.
# Entrypoint: star_model_id_run <root> <harness> [args...]
#   harness: agy | claude | codex | cursor | devin | dsh | kimi-code | pi | qwen
# Requires Bash 3.2 and POSIX awk (zero jq/Python/Perl dependency).

if declare -F star_model_id_run >/dev/null 2>&1; then
    return 0 2>/dev/null || exit 0
fi

_star_mid_dir="${BASH_SOURCE[0]}"
case "${_star_mid_dir}" in */*) _star_mid_dir="${_star_mid_dir%/*}" ;; *) _star_mid_dir=. ;; esac

# Domain configuration (overridden when ported to STAGE/STORY).
STAR_MODEL_ID_CONVENTIONS="${STAR_MODEL_ID_CONVENTIONS:-research-workflow-conventions section 8}"

star__mid_load_json() {
    # shellcheck source=json.sh
    source "${_star_mid_dir}/json.sh" || {
        echo "${0##*/}: cannot load .agents/scripts/json.sh; run execs/update.sh" >&2
        exit 1
    }
}

# Print the resolved model id from a transcript, preserving a richer matching
# session suffix (e.g. claude-opus-5[1m] over claude-opus-5) when requested.
star__mid_resolve_codex() { # $1 = transcript, $2 = session_model
    local transcript="${1:-}" session_model="${2:-}" resolved=""
    star__mid_load_json
    if [ -n "${transcript}" ] && [ -r "${transcript}" ]; then
        resolved="$(star_json_models codex < "${transcript}" 2>/dev/null || true)"
    fi
    if [ -z "${resolved}" ]; then
        [ -n "${session_model}" ] && [ "${session_model}" != "auto" ] && printf '%s\n' "${session_model}"
        return 0
    fi
    case "${session_model}" in
        "${resolved}"|"${resolved}["*) printf '%s\n' "${session_model}" ;;
        *) printf '%s\n' "${resolved}" ;;
    esac
}

# Pluggable artifact resolver for Codex `--check`. In STAR, a REVIEW_STATE.md
# receipt inherits provenance from its bound CODE_REVIEW_*.md report after
# strict receipt metadata + git hash-object validation. Sets caller's `artifact`.
# STAGE and STORY leave this as a no-op returning 0.
if ! declare -F star__model_id_resolve_artifact >/dev/null 2>&1; then
    star__model_id_resolve_artifact() { # $1 = artifact path (updates caller's `artifact`)
        local target="$1"
        [ "${target##*/}" = "REVIEW_STATE.md" ] || return 0

        local run_dir receipt_root run version='' report='' report_hash='' gate=''
        local key value digest extra report_name bound_hash

        run_dir="$(cd -- "$(dirname -- "${target}")" 2>/dev/null && pwd -P)" || {
            printf '%s\n' "star_model_id.sh: invalid review receipt ${target}: cannot resolve directory" >&2
            return 1
        }
        receipt_root="$(cd -- "${run_dir}/../.." 2>/dev/null && pwd -P)" || {
            printf '%s\n' "star_model_id.sh: invalid review receipt ${target}: cannot resolve root" >&2
            return 1
        }
        run="${run_dir##*/}"
        if [ "${run_dir}" != "${receipt_root}/wkdrs/${run}" ]; then
            printf '%s\n' "star_model_id.sh: invalid review receipt ${target}: expected wkdrs/<run>/REVIEW_STATE.md" >&2
            return 1
        fi
        while IFS=$'\t' read -r key value digest extra || [ -n "${key}" ]; do
            if [ -n "${extra}" ]; then
                printf '%s\n' "star_model_id.sh: invalid review receipt ${target}: invalid metadata" >&2
                return 1
            fi
            case "${key}" in
                version|report|report_hash|gate)
                    if [ -z "${value}" ] || [ -n "${digest}" ]; then
                        printf '%s\n' "star_model_id.sh: invalid review receipt ${target}: invalid metadata" >&2
                        return 1
                    fi
                    case "${key}" in
                        version)
                            [ -z "${version}" ] || { printf '%s\n' "star_model_id.sh: invalid review receipt ${target}: duplicate version" >&2; return 1; }
                            version="${value}" ;;
                        report)
                            [ -z "${report}" ] || { printf '%s\n' "star_model_id.sh: invalid review receipt ${target}: duplicate report" >&2; return 1; }
                            report="${value}" ;;
                        report_hash)
                            [ -z "${report_hash}" ] || { printf '%s\n' "star_model_id.sh: invalid review receipt ${target}: duplicate report_hash" >&2; return 1; }
                            report_hash="${value}" ;;
                        gate)
                            [ -z "${gate}" ] || { printf '%s\n' "star_model_id.sh: invalid review receipt ${target}: duplicate gate" >&2; return 1; }
                            gate="${value}" ;;
                    esac ;;
                path|plan)
                    if [ -z "${value}" ] || [ -z "${digest}" ]; then
                        printf '%s\n' "star_model_id.sh: invalid review receipt ${target}: invalid scope metadata" >&2
                        return 1
                    fi ;;
                *)
                    printf '%s\n' "star_model_id.sh: invalid review receipt ${target}: unknown metadata" >&2
                    return 1 ;;
            esac
        done < "${target}"
        if [ "${version}" != "1" ]; then
            printf '%s\n' "star_model_id.sh: invalid review receipt ${target}: unsupported version" >&2
            return 1
        fi
        case "${gate}" in
            passed|blocked) ;;
            *) printf '%s\n' "star_model_id.sh: invalid review receipt ${target}: invalid gate" >&2; return 1 ;;
        esac
        case "${report}" in
            "wkdrs/${run}/CODE_REVIEW_"*.md) ;;
            *) printf '%s\n' "star_model_id.sh: invalid review receipt ${target}: invalid report path" >&2; return 1 ;;
        esac
        report_name="${report#"wkdrs/${run}/"}"
        case "${report_name}" in
            */*) printf '%s\n' "star_model_id.sh: invalid review receipt ${target}: invalid report path" >&2; return 1 ;;
        esac
        if [ ! -f "${receipt_root}/${report}" ] || [ ! -r "${receipt_root}/${report}" ]; then
            printf '%s\n' "star_model_id.sh: invalid review receipt ${target}: missing report" >&2
            return 1
        fi
        bound_hash="$(git -C "${receipt_root}" hash-object --no-filters -- "${receipt_root}/${report}" 2>/dev/null)" || {
            printf '%s\n' "star_model_id.sh: invalid review receipt ${target}: cannot hash report" >&2
            return 1
        }
        if [ -z "${report_hash}" ] || [ "${bound_hash}" != "${report_hash}" ]; then
            printf '%s\n' "star_model_id.sh: invalid review receipt ${target}: report content changed" >&2
            return 1
        fi
        artifact="${receipt_root}/${report}"
        return 0
    }
fi

# Codex `--check <artifact> <transcript_path> <session_model>`.
star__mid_codex_check() { # $@ = args starting at --check
    if [ "$#" -ne 4 ]; then
        printf '%s\n' "usage: $0 --check <artifact> <transcript_path> <session_model>" >&2
        return 2
    fi
    local artifact="$2" transcript="$3" session_model="$4" expected actual
    if [ ! -r "${artifact}" ]; then
        printf '%s\n' "star_model_id.sh: cannot read artifact: ${artifact}" >&2
        return 1
    fi
    star__model_id_resolve_artifact "${artifact}" || return 1

    expected="$(star__mid_resolve_codex "${transcript}" "${session_model}")"
    [ -n "${expected}" ] || expected="unrecorded"

    # Artifacts use one of three registered shapes: a YAML frontmatter key, an
    # HTML provenance marker in the header comment, or UPSTREAM.md's Markdown key.
    # Read only the header area so prose mentioning model_id cannot masquerade as
    # metadata.
    actual="$(LC_ALL=C awk '
function first_token(value) {
  sub(/^[[:space:]<"\047`]+/, "", value)
  sub(/([[:space:]]|-->|）|。|，|；|[>"\047`),;]).*$/, "", value)
  sub(/\.+$/, "", value)
  return value
}
{ sub(/\r$/, "") }
NR > 40 { exit }
/^[[:space:]]*model_id[[:space:]]*:/ {
  line = $0
  sub(/^[[:space:]]*model_id[[:space:]]*:[[:space:]]*/, "", line)
  print first_token(line)
  exit
}
/<!--/ { in_comment = 1 }
in_comment && /model_id[[:space:]]*:/ {
  line = $0
  sub(/^.*model_id[[:space:]]*:[[:space:]]*/, "", line)
  print first_token(line)
  exit
}
/-->/ { in_comment = 0 }
/^[[:space:]]*-[[:space:]]+\*\*model_id\*\*[[:space:]]*:/ {
  line = $0
  sub(/^[^:]*:[[:space:]]*/, "", line)
  print first_token(line)
  exit
}
' "${artifact}")"

    if [ "${actual}" != "${expected}" ]; then
        [ -n "${actual}" ] || actual="<missing>"
        printf '%s\n' "star_model_id.sh: model_id mismatch in ${artifact}: expected '${expected}', found '${actual}'" >&2
        return 1
    fi
    return 0
}

# Atomically deduplicate Kimi Code's UserPromptSubmit model_id injection per
# (UID, project-path hash, session_id) with 7-day stale marker cleanup.
# Returns 1 when already emitted for this session/project, 0 when it should emit.
star__mid_kimi_dedup() { # $1 = root, $2 = raw stdin payload
    local root="$1" input="$2" sid uid proj_hash marker_dir marker tmp=""
    sid="$(printf '%s' "${input}" | star_json_field session_id 2>/dev/null | LC_ALL=C tr -cd 'A-Za-z0-9._-')"
    case "${sid}" in
        ''|.|..) return 0 ;;
    esac
    uid="${UID:-$(id -u 2>/dev/null || printf 0)}"
    proj_hash="$(printf '%s' "${root}" | cksum 2>/dev/null | awk '{print $1}' || true)"
    [ -n "${proj_hash}" ] || proj_hash="0"
    marker_dir="${TMPDIR:-/tmp}/star-kimi-${uid}"
    marker="${marker_dir}/model_id_${proj_hash}_${sid}"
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

# Unified entrypoint for all 9 harnesses.
# Usage: star_model_id_run <root> <harness> [args...]
star_model_id_run() {
    local root="$1" harness="$2"
    shift 2
    local conv="${STAR_MODEL_ID_CONVENTIONS}"
    local input="" model="" concrete_model="" transcript="" resolved="" found="" delegate=""
    local session_id="" agent_id="" agent_transcript="" self="" self_arg=""
    local transcript_arg="" model_arg="" agent_arg="" ctx="" cfg=""

    case "${harness}" in
        pi)
            model="${1:-}"
            if [ -n "${model}" ]; then
                printf '%s\n' "STAR provenance: this session's runtime-reported model id is ${model}. When a STAR skill records a model_id or a model_trail entry (${conv}), copy this exact string verbatim; do not write 'unrecorded'. If the model changes mid-session, a new line like this one arrives with the new id — the last one you were given is the one writing."
            else
                printf '%s\n' "STAR provenance: the runtime stated no model id for this session. When a STAR skill records a model_id or a model_trail entry (${conv}), write 'unrecorded' and do not guess."
            fi
            return 0
            ;;

        agy)
            star__mid_load_json
            if [ "${1:-}" = "--resolve" ]; then
                transcript="${2:-}"
                model="${3:-}"
                if [ -n "${transcript}" ] && [ -r "${transcript}" ]; then
                    resolved="$(star_json_models agy < "${transcript}" 2>/dev/null || true)"
                fi
                if [ -n "${resolved}" ]; then
                    printf '%s\n' "${resolved}"
                elif [ -n "${model}" ] && [ "${model}" != "auto" ]; then
                    printf '%s\n' "${model}"
                fi
                return 0
            fi
            input="$(cat)"
            star_json_read "${input}" model 'modelName' transcript 'transcriptPath'
            if [ -n "${model}" ] && [ "${model}" != "auto" ]; then
                concrete_model="${model}"
            fi
            self=".agy/hooks/star_model_id.sh"
            printf -v transcript_arg '%q' "${transcript}"
            printf -v model_arg '%q' "${concrete_model}"
            if [ -n "${transcript}" ]; then
                ctx="STAR provenance: read this session's model id when you record it, not from memory — the runtime states it at session start only, and switching models changes it afterwards without firing a hook. Before a STAR skill records a model_id or a model_trail entry (${conv}), run: bash ${self} --resolve ${transcript_arg}${concrete_model:+ ${model_arg}} — then copy what it prints verbatim. Write 'unrecorded' only if it prints nothing, and do not guess."
            elif [ -n "${concrete_model}" ]; then
                ctx="STAR provenance: this session's runtime-reported model id is ${concrete_model}, and the runtime named no transcript to check it against later. When a STAR skill records a model_id or a model_trail entry (${conv}), copy this exact string verbatim; do not write 'unrecorded'."
            else
                ctx="STAR provenance: the runtime stated no concrete model id for this session (modelName=${model:-unset}) and named no transcript to recover it from. If the runtime's own session context names a concrete model id, copy it verbatim; otherwise write 'unrecorded' and do not guess (${conv})."
            fi
            star_json_context agy SessionStart "${ctx}"
            ;;

        claude)
            star__mid_load_json
            if [ "${1:-}" = "--resolve" ]; then
                transcript="${2:-}"
                model="${3:-}"
                if [ -n "${transcript}" ] && [ ! -r "${transcript}" ]; then
                    case "${transcript}" in
                        */subagents/agent-*.jsonl)
                            found="$(find "$(dirname -- "${transcript}")" -type f \
                                -name "$(basename -- "${transcript}")" 2>/dev/null | head -1)"
                            [ -n "${found}" ] && transcript="${found}" ;;
                    esac
                fi
                case "${transcript}" in
                    */subagents/*agent-*.jsonl) delegate=true ;;
                    *) delegate=false ;;
                esac
                if [ -n "${transcript}" ] && [ -r "${transcript}" ]; then
                    resolved="$(star_json_models claude "${delegate}" < "${transcript}" 2>/dev/null || true)"
                fi
                if [ -z "${resolved}" ]; then
                    [ -n "${model}" ] && printf '%s\n' "${model}"
                    return 0
                fi
                case "${model}" in
                    "${resolved}"|"${resolved}["*) printf '%s\n' "${model}" ;;
                    *) printf '%s\n' "${resolved}" ;;
                esac
                return 0
            fi
            input="$(cat)"
            self=".claude/hooks/star_model_id.sh"
            if [ "${1:-}" = "--subagent" ]; then
                star_json_read "${input}" session_id 'session_id' transcript 'transcript_path' agent_id 'agent_id'
                if [ -z "${session_id}" ] || [ -z "${transcript}" ] || [ -z "${agent_id}" ]; then
                    printf '{}\n'
                    return 0
                fi
                case "${transcript}" in
                    */subagents/*agent-*.jsonl) agent_transcript="${transcript}" ;;
                    *) agent_transcript="$(dirname -- "${transcript}")/${session_id}/subagents/agent-${agent_id}.jsonl" ;;
                esac
                printf -v agent_arg '%q' "${agent_transcript}"
                ctx="STAR provenance: this run is a delegate; the model id you record is this delegate's, not the session's. Before a STAR skill records a model_id or a model_trail entry (${conv}), run: bash ${self} --resolve ${agent_arg} — at the moment you write, not earlier — then copy what it prints verbatim. Write 'unrecorded' only if it prints nothing, and do not guess."
                star_json_context hook SubagentStart "${ctx}"
                return 0
            fi
            star_json_read "${input}" model 'model' transcript 'transcript_path'
            printf -v transcript_arg '%q' "${transcript}"
            printf -v model_arg '%q' "${model}"
            if [ -n "${transcript}" ]; then
                ctx="STAR provenance: read this session's model id when you record it, not from memory — the runtime states it at session start only, and /model changes it afterwards without saying so. Before a STAR skill records a model_id or a model_trail entry (${conv}), run: bash ${self} --resolve ${transcript_arg}${model:+ ${model_arg}} — then copy what it prints verbatim. Write 'unrecorded' only if it prints nothing, and do not guess."
            elif [ -n "${model}" ]; then
                ctx="STAR provenance: this session's runtime-reported model id is ${model}, and the runtime named no transcript to check it against later. When a STAR skill records a model_id or a model_trail entry (${conv}), copy this exact string verbatim; do not write 'unrecorded'. If you switch models mid-session, this string is the one you started with, not the one writing."
            else
                ctx="STAR provenance: the runtime stated no model id for this session and named no transcript to recover it from. When a STAR skill records a model_id or a model_trail entry (${conv}), write 'unrecorded' and do not guess."
            fi
            star_json_context hook SessionStart "${ctx}"
            ;;

        codex)
            star__mid_load_json
            if [ "${1:-}" = "--resolve" ]; then
                star__mid_resolve_codex "${2:-}" "${3:-}"
                return 0
            fi
            if [ "${1:-}" = "--check" ]; then
                star__mid_codex_check "$@"
                return $?
            fi
            input="$(cat)"
            star_json_read "${input}" model 'model' transcript 'transcript_path'
            [ "${model}" = "auto" ] && model=""
            self=".codex/hooks/star_model_id.sh"
            printf -v transcript_arg '%q' "${transcript}"
            printf -v model_arg '%q' "${model}"
            ctx="STAR provenance: session_model_id = ${model:-unrecorded}. This is the exact id SessionStart reported, stated directly even when a rollout exists. Before a STAR skill records a model_id or model_trail entry (${conv}), run: bash ${self} --resolve ${transcript_arg} ${model_arg}. Copy its output verbatim; if it prints nothing, use session_model_id, and use 'unrecorded' only when both are absent. Never infer an id from a family description such as 'GPT-5 family'. After writing each artifact, run: bash ${self} --check <artifact> ${transcript_arg} ${model_arg}, replacing <artifact> with its path. A nonzero result blocks reporting completion or committing."
            star_json_context hook SessionStart "${ctx}"
            ;;

        cursor)
            star__mid_load_json
            input="$(cat)"
            star_json_read "${input}" model 'model_id|model'
            if [ -n "${model}" ]; then
                ctx="STAR provenance: this session's runtime-reported model id is ${model}. When a STAR skill records a model_id or a model_trail entry (${conv}), copy this exact string verbatim; do not write 'unrecorded'."
            else
                ctx="STAR provenance: the runtime stated no model id for this session. When a STAR skill records a model_id or a model_trail entry (${conv}), write 'unrecorded' and do not guess."
            fi
            star_json_context cursor sessionStart "${ctx}"
            ;;

        devin)
            star__mid_load_json
            if [ "${1:-}" = "--resolve" ]; then
                model="${3:-}"
                [ -n "${model}" ] && [ "${model}" != "auto" ] && printf '%s\n' "${model}"
                return 0
            fi
            input="$(cat)"
            star_json_read "${input}" model 'model'
            if [ -n "${model}" ]; then
                ctx="STAR provenance: this session's runtime-reported model id is ${model}. When a STAR skill records a model_id or a model_trail entry (${conv}), copy this exact string verbatim; do not write 'unrecorded'. If you switch models mid-session, this string is the one you started with, not the one writing."
            else
                ctx="STAR provenance: the runtime stated no model id for this session and named no transcript to recover it from. When a STAR skill records a model_id or a model_trail entry (${conv}), write 'unrecorded' and do not guess."
            fi
            star_json_context devin SessionStart "${ctx}"
            ;;

        dsh)
            star__mid_load_json
            if [ "${1:-}" = "--resolve" ]; then
                transcript="${2:-${DSH_SESSION_JSONL:-}}"
                [ -n "${transcript}" ] && [ -r "${transcript}" ] || return 0
                case "${transcript}" in
                    *.zst|*.zstd)
                        command -v zstd >/dev/null 2>&1 || return 0
                        resolved="$(zstd -dcq -- "${transcript}" 2>/dev/null | star_json_models dsh 2>/dev/null || true)" ;;
                    *)
                        resolved="$(star_json_models dsh < "${transcript}" 2>/dev/null || true)" ;;
                esac
                [ -n "${resolved}" ] && printf '%s\n' "${resolved}"
                return 0
            fi
            input="$(cat)"
            star_json_read "${input}" transcript 'transcript_path'
            self="${CLAUDE_PROJECT_DIR:-.}/.dsh/hooks/star_model_id.sh"
            printf -v self_arg '%q' "${self}"
            printf -v transcript_arg '%q' "${transcript}"
            if [ -n "${transcript}" ]; then
                ctx="STAR provenance: read this session's model id when you record it, not from memory — DSH states no model at session start, and the route can change afterwards without saying so. Before a STAR skill records a model_id or a model_trail entry (${conv}), run: bash ${self_arg} --resolve ${transcript_arg} — then copy what it prints verbatim. Write 'unrecorded' only if it prints nothing, and do not guess."
            else
                ctx="STAR provenance: DSH named no session log for this session, so the model id cannot be recovered from it. Before a STAR skill records a model_id or a model_trail entry (${conv}), try: bash ${self_arg} --resolve — with no argument it reads DSH_SESSION_JSONL from the shell environment. Write 'unrecorded' if it prints nothing, and do not guess."
            fi
            star_json_context hook SessionStart "${ctx}"
            ;;

        kimi|kimi-code)
            star__mid_load_json
            input="$(cat)"
            star__mid_kimi_dedup "${root}" "${input}" || return 0
            cfg="${KIMI_CODE_HOME:-${HOME}/.kimi-code}/config.toml"
            if [ -f "${cfg}" ]; then
                model="$(LC_ALL=C awk '
                    { sub(/\r$/, "") }
                    /^[[:space:]]*\[/ { exit }
                    /^[[:space:]]*default_model[[:space:]]*=/ {
                        sub(/^[^=]*=[[:space:]]*/, "")
                        q = sprintf("%c", 39)
                        if (substr($0, 1, 1) == "\"") {
                            sub(/^"/, ""); sub(/".*$/, "")
                        } else if (substr($0, 1, 1) == q) {
                            sub("^" q, ""); sub(q ".*$", "")
                        } else {
                            sub(/[[:space:]]*#.*$/, ""); sub(/[[:space:]]+$/, "")
                        }
                        print; exit
                    }' "${cfg}")"
            fi
            if [ -n "${model}" ]; then
                ctx="STAR provenance: this Kimi session has configured default model ${model} (from config.toml; the active model may differ if it was overridden with kimi -m or /model). When a STAR skill records a model_id or a model_trail entry (${conv}), record the model actually answering — normally ${model} — verbatim; do not write 'unrecorded'."
            else
                ctx="STAR provenance: no Kimi default model could be read from config.toml. When a STAR skill records a model_id or a model_trail entry (${conv}), record the model you are running if known, otherwise write 'unrecorded'; do not guess."
            fi
            printf '%s\n' "${ctx}"
            return 0
            ;;

        qwen)
            star__mid_load_json
            if [ "${1:-}" = "--resolve" ]; then
                transcript="${2:-}"
                model="${3:-}"
                if [ -n "${transcript}" ] && [ -r "${transcript}" ]; then
                    resolved="$(star_json_models qwen < "${transcript}" 2>/dev/null || true)"
                fi
                if [ -n "${resolved}" ]; then
                    printf '%s\n' "${resolved}"
                elif [ -n "${model}" ]; then
                    printf '%s\n' "${model}"
                fi
                return 0
            fi
            input="$(cat)"
            star_json_read "${input}" model 'model' transcript 'transcript_path'
            self=".qwen/hooks/star_model_id.sh"
            printf -v transcript_arg '%q' "${transcript}"
            printf -v model_arg '%q' "${model}"
            if [ -n "${transcript}" ]; then
                ctx="STAR provenance: read this session's model id when you record it, not from memory — the runtime states it at session start only, and /model changes it afterwards without saying so. Before a STAR skill records a model_id or a model_trail entry (${conv}), run: bash ${self} --resolve ${transcript_arg}${model:+ ${model_arg}} — then copy what it prints verbatim. Write 'unrecorded' only if it prints nothing, and do not guess."
            elif [ -n "${model}" ]; then
                ctx="STAR provenance: this session's runtime-reported model id is ${model}, and the runtime named no transcript to check it against later. When a STAR skill records a model_id or a model_trail entry (${conv}), copy this exact string verbatim; do not write 'unrecorded'. If you switch models mid-session, this string is the one you started with, not the one writing."
            else
                ctx="STAR provenance: the runtime stated no model id for this session and named no transcript to recover it from. When a STAR skill records a model_id or a model_trail entry (${conv}), write 'unrecorded' and do not guess."
            fi
            star_json_context hook SessionStart "${ctx}"
            ;;

        *)
            printf '%s\n' "star_model_id_run: unknown harness '${harness}'" >&2
            return 2
            ;;
    esac
}

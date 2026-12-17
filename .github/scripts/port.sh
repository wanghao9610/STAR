#!/usr/bin/env bash
# Generate and verify STAR's harness skill trees and derived targets from
# .agents/skills and AGENTS.md.
#
#   bash .github/scripts/port.sh                              # check all targets (default)
#   bash .github/scripts/port.sh --check                      # same as default
#   bash .github/scripts/port.sh --write                      # materialize/sync all targets and prune stale files
#   bash .github/scripts/port.sh --regen                      # re-record .overrides from the selected trees
#   bash .github/scripts/port.sh --tree pi ...                # limit to one or more trees (repeatable)
#   bash .github/scripts/port.sh --print-claude-frontmatter [SKILL]
#                                                             # print Claude-only frontmatter lines
#
# Five target classes are governed from neutral sources (.agents/skills,
# .codex/skills/*/agents/openai.yaml, and AGENTS.md):
#   1. Six harness skill trees: .claude, .cursor, .dsh, .kimi-code, .pi, .qwen
#      (ordered .rules + anchored .overrides; byte-identical files link back to .agents/skills)
#   2. Codex manifest links: .agents/skills/<skill>/agents/openai.yaml -> ../../../../.codex/...
#   3. Pi prompt entry points: .pi/prompts/<skill>.md
#   4. Devin explicit-only (†) wrappers: .devin/skills/<skill>/SKILL.md
#   5. Cursor always-on rule mirror: .cursor/rules/agent-instructions.mdc (from AGENTS.md)
# Plus stale generated entries in skill trees, .pi/prompts, and .devin/skills are
# reported in --check and removed in --write.
#
# Two adaptation inputs per harness live in .github/scripts/port/:
#   <tree>.rules      ordered `pattern<TAB>replacement`, that harness's vocabulary
#   <tree>.overrides  every span the vocabulary cannot reach, anchored by generated
#                     source lines
#
# Claude is an adapter, not the baseline: Stage 1 adapts .agents/skills to Claude
# wording (cached once per run), and Stage 2 adapts Claude wording to each target
# harness. Shared frontmatter (`description`, `disable-model-invocation`, configured
# `argument-hint`, and Claude-only keys) is synced while harness-owned keys
# (`allowed-tools`, etc.) stay preserved.
#
# --regen accepts the selected trees as they stand and rewrites their override files.
# It refuses to overwrite if any override anchor is broken. Run it only after porting
# a passage by hand — never to silence a broken anchor error.
set -uo pipefail

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)"
MODE="check"
MODE_SET=0
TREES=()
PRINT_SKILL=""

while [[ $# -gt 0 ]]; do
    case "$1" in
        --check)
            (( MODE_SET == 0 )) || { echo "port.sh: conflicting mode '$1'" >&2; exit 2; }
            MODE="check"; MODE_SET=1; shift ;;
        --write)
            (( MODE_SET == 0 )) || { echo "port.sh: conflicting mode '$1'" >&2; exit 2; }
            MODE="write"; MODE_SET=1; shift ;;
        --regen)
            (( MODE_SET == 0 )) || { echo "port.sh: conflicting mode '$1'" >&2; exit 2; }
            MODE="regen"; MODE_SET=1; shift ;;
        --print-claude-frontmatter)
            (( MODE_SET == 0 )) || { echo "port.sh: conflicting mode '$1'" >&2; exit 2; }
            MODE="print-claude-frontmatter"; MODE_SET=1; shift
            if [[ $# -gt 0 && "$1" != -* ]]; then
                PRINT_SKILL="$1"; shift
            fi
            ;;
        --tree)
            [[ $# -ge 2 && -n "${2}" ]] || { echo "port.sh: --tree requires a tree name" >&2; exit 2; }
            TREES+=("${2#.}"); shift 2 ;;
        -h|--help)
            awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 { exit }' \
                "${BASH_SOURCE[0]}"
            exit 0 ;;
        *)
            echo "port.sh: unknown argument '$1'" >&2
            exit 2 ;;
    esac
done

command -v perl >/dev/null 2>&1 || { echo "port.sh: perl not found" >&2; exit 2; }

if [[ "${MODE}" == "print-claude-frontmatter" ]]; then
    if [[ ${#TREES[@]} -gt 0 ]]; then
        echo "port.sh: --print-claude-frontmatter cannot be combined with --tree" >&2
        exit 2
    fi
    if [[ -n "${PRINT_SKILL}" ]]; then
        PORT_ROOT="${ROOT_DIR}" perl "${ROOT_DIR}/.github/scripts/port/port.pl" print-claude-frontmatter "${PRINT_SKILL}"
    else
        PORT_ROOT="${ROOT_DIR}" perl "${ROOT_DIR}/.github/scripts/port/port.pl" print-claude-frontmatter
    fi
    exit $?
fi

FILTERED=1
if [[ ${#TREES[@]} -eq 0 ]]; then
    TREES=(claude cursor dsh kimi-code pi qwen)
    FILTERED=0
fi

echo "port: ${MODE} — .agents/skills -> ${#TREES[@]} harness tree(s)"
PORT_ROOT="${ROOT_DIR}" PORT_FILTERED="${FILTERED}" \
    perl "${ROOT_DIR}/.github/scripts/port/port.pl" "${MODE}" "${TREES[@]}"
rc=$?

if [[ "${MODE}" == "check" ]]; then
    if [[ ${rc} -eq 0 ]]; then
        echo "ok  every harness tree and derived target matches .agents/skills and AGENTS.md,"
        echo "    and byte-identical files link back to the authored source"
    else
        cat <<'MSG'

A tree or derived target no longer matches. Either a generated file was edited
directly — port the semantic change to .agents/skills (or AGENTS.md) and re-run
--write — or a generated source line used by an override was reworded. In the
latter case, carry the same change into that harness's record in
.github/scripts/port/<tree>.overrides (its --- lines, and its +++ lines where
the harness wording changes too) and re-run --write. --regen records a tree as
it stands: run it only after porting a passage into the tree by hand, never to
clear an anchor error.

A file reported as one that must be a link, as a link that is no longer shared,
or as a stale generated entry needs neither: --write puts it on the right side.
MSG
    fi
fi
exit ${rc}

#!/usr/bin/env bash
# Single contributor entrypoint for STAR upstream verification.
#
# Runs the independent offline verification suites in parallel and reports
# per-suite status and wall time.
#
#   bash .github/scripts/check_all.sh              full parallel suite (all 5 CI checks)
#   bash .github/scripts/check_all.sh --fast       quick loop: port, consistency, node tests,
#                                                  port-helper and launcher unit tests
#   bash .github/scripts/check_all.sh --with-equiv full suite plus equiv_check.sh --verify-faults
#   bash .github/scripts/check_all.sh --help       show this usage summary
#
# Exits 0 when every selected suite passes, 1 if any fails, 2 on bad arguments.
set -uo pipefail

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)"
cd "${ROOT_DIR}"

FAST=false
WITH_EQUIV=false

while [[ $# -gt 0 ]]; do
    case "$1" in
        --fast)       FAST=true ;;
        --with-equiv) WITH_EQUIV=true ;;
        --help|-h)
            sed -n '2,13p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
            exit 0
            ;;
        *)
            printf 'Unknown option: %s (try --help)\n' "$1" >&2
            exit 2
            ;;
    esac
    shift
done

command -v node >/dev/null 2>&1 || {
    printf 'Required tool missing: node (Node.js 24+ is needed for *.test.mjs)\n' >&2
    exit 1
}

TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/star-check-all.XXXXXX")"
trap 'rm -rf -- "${TMP_DIR}"' EXIT

now_ms() {
    perl -MTime::HiRes=time -e 'printf "%d\n", int(time() * 1000)'
}

NAMES=()
CMDS=()

add_suite() { # $1 = short name, $2 = command string
    NAMES+=("$1")
    CMDS+=("$2")
}

add_suite "port"        "bash .github/scripts/port.sh --check"
add_suite "consistency" "bash .github/scripts/check_consistency.sh"
add_suite "node-tests"  "node --test .github/scripts/tests/*.test.mjs"

if [[ "${FAST}" == true ]]; then
    add_suite "port-helpers" "bash .github/scripts/tests/test_port_helpers.sh"
    add_suite "run-launcher" "bash .github/scripts/tests/test_run_launcher.sh"
else
    add_suite "model-routing" "bash .github/scripts/check_model_routing.sh"
    add_suite "workflow"      "bash .github/scripts/check_workflow.sh"
fi

if [[ "${WITH_EQUIV}" == true ]]; then
    add_suite "equiv-faults" "bash .github/scripts/equiv_check.sh --verify-faults"
fi

total_start="$(now_ms)"
i=0
while (( i < ${#NAMES[@]} )); do
    name="${NAMES[$i]}"
    cmd="${CMDS[$i]}"
    (
        t0="$(now_ms)"
        rc=0
        eval "${cmd}" > "${TMP_DIR}/${name}.log" 2>&1 || rc=$?
        t1="$(now_ms)"
        printf '%d\n%d\n' "${rc}" "$(( t1 - t0 ))" > "${TMP_DIR}/${name}.meta"
    ) &
    i=$(( i + 1 ))
done
wait
total_ms="$(( $(now_ms) - total_start ))"

printf '%-16s %-6s %8s\n' "SUITE" "STATUS" "TIME"
printf '%s\n' "----------------------------------"
failed=0
i=0
while (( i < ${#NAMES[@]} )); do
    name="${NAMES[$i]}"
    rc="$(sed -n '1p' "${TMP_DIR}/${name}.meta" 2>/dev/null || echo 1)"
    ms="$(sed -n '2p' "${TMP_DIR}/${name}.meta" 2>/dev/null || echo 0)"
    secs="$(awk -v m="${ms}" 'BEGIN { printf "%.2fs", m / 1000.0 }')"
    if [[ "${rc}" == "0" ]]; then
        printf '%-16s %-6s %8s\n' "${name}" "PASS" "${secs}"
    else
        printf '%-16s %-6s %8s\n' "${name}" "FAIL" "${secs}"
        failed=$(( failed + 1 ))
    fi
    i=$(( i + 1 ))
done
printf '%s\n' "----------------------------------"
total_secs="$(awk -v m="${total_ms}" 'BEGIN { printf "%.2fs", m / 1000.0 }')"
printf 'Total wall time: %s (%d/%d passed)\n' "${total_secs}" "$(( ${#NAMES[@]} - failed ))" "${#NAMES[@]}"

if (( failed > 0 )); then
    i=0
    while (( i < ${#NAMES[@]} )); do
        name="${NAMES[$i]}"
        rc="$(sed -n '1p' "${TMP_DIR}/${name}.meta" 2>/dev/null || echo 1)"
        if [[ "${rc}" != "0" ]]; then
            printf '\n=== FAIL: %s (exit %s) ===\n' "${name}" "${rc}"
            cat "${TMP_DIR}/${name}.log"
        fi
        i=$(( i + 1 ))
    done
    exit 1
fi
exit 0

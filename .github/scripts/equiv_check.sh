#!/usr/bin/env bash
#
# Equivalence and fault-verification harness for check_consistency.sh.
#
# The acceptance test for any rewrite of that script is not "faster". It is
# "every section still fails on the same input, naming the same file". This runs
# the fault table from equiv_faults.tsv against throwaway copies of HEAD (or the
# current working tree when --working-tree is given).
#
#   bash .github/scripts/equiv_check.sh --verify-faults  verify every fault fails
#                                                        with its expected pattern
#                                                        (no local goldens needed)
#   bash .github/scripts/equiv_check.sh --regen          record local ignored goldens
#                                                        (run BEFORE touching checker)
#   bash .github/scripts/equiv_check.sh                  compare byte-for-byte against
#                                                        recorded local goldens
#
# Options:
#   --verify-faults   Prove every row in equiv_faults.tsv applies cleanly and
#                     triggers its expected failure pattern (clean case passes).
#   --regen           Record local golden outputs under equiv_golden/.
#   --working-tree    Snapshot tracked working-tree files instead of HEAD
#                     (useful when verifying uncommitted edits locally).
#   --help            Show this usage summary.
#
# Exit 0 when every case passes/matches, 1 when any fails/diverges, 2 on harness error.
# Faults use perl -i rather than sed -i, whose BSD and GNU forms disagree about
# the backup-suffix argument.

set -u
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)"
FAULTS="${ROOT}/.github/scripts/equiv_faults.tsv"
GOLDEN="${ROOT}/.github/scripts/equiv_golden"

default_jobs() {
    local cpus=4
    if command -v nproc >/dev/null 2>&1; then
        cpus="$(nproc)"
    elif command -v sysctl >/dev/null 2>&1; then
        cpus="$(sysctl -n hw.ncpu 2>/dev/null || echo 4)"
    fi
    (( cpus > 8 )) && cpus=8
    (( cpus < 2 )) && cpus=2
    printf '%s\n' "${cpus}"
}

JOBS="${EQUIV_JOBS:-$(default_jobs)}"
MODE="compare"
USE_WORKTREE=false

while [[ $# -gt 0 ]]; do
    case "$1" in
        --regen)         MODE="regen" ;;
        --verify-faults) MODE="verify" ;;
        --working-tree)  USE_WORKTREE=true ;;
        --help|-h)
            sed -n '2,28p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
            exit 0
            ;;
        *)
            echo "unknown option: $1 (try --help)" >&2
            exit 2
            ;;
    esac
    shift
done

[[ -f "${FAULTS}" ]] || { echo "no fault table at ${FAULTS}" >&2; exit 2; }
command -v perl >/dev/null || { echo "perl is required" >&2; exit 2; }
git -C "${ROOT}" rev-parse HEAD >/dev/null 2>&1 || { echo "not a git repo" >&2; exit 2; }

if [[ "${MODE}" == "compare" ]]; then
    mkdir -p "${GOLDEN}"
    if ! find "${GOLDEN}" -maxdepth 1 -type f -name '*.txt' -print -quit | grep -q .; then
        echo "no local equivalence goldens; run equiv_check.sh --regen on the clean baseline first, or use --verify-faults" >&2
        exit 2
    fi
elif [[ "${MODE}" == "regen" ]]; then
    mkdir -p "${GOLDEN}"
fi

TMP="$(mktemp -d "${TMPDIR:-/tmp}/star-equiv.XXXXXX")"
trap 'rm -rf "${TMP}"' EXIT

# Build one indexed baseline copy once, then clone it cheaply per fault case.
BASE="${TMP}/base"
mkdir -p "${BASE}"
if [[ "${USE_WORKTREE}" == true ]]; then
    git -C "${ROOT}" ls-files -z | (cd "${ROOT}" && tar --null -T - -cf -) | tar -x -C "${BASE}" || {
        echo "working-tree snapshot failed" >&2
        exit 2
    }
else
    git -C "${ROOT}" archive HEAD | tar -x -C "${BASE}" || {
        echo "git archive HEAD failed" >&2
        exit 2
    }
fi
{ git -C "${BASE}" init -q && git -C "${BASE}" add --all; } >/dev/null 2>&1 || {
    echo "baseline git index initialization failed" >&2
    exit 2
}

run_one() { # $1=id $2=section $3=apply $4=must
    local id="$1" section="$2" apply="$3" must="$4"
    local W="${TMP}/w_${id}"
    cp -a "${BASE}" "${W}" || {
        printf 'COPY-FAILED\n' > "${TMP}/note_${id}"
        return
    }
    local apply_out apply_rc=0
    apply_out="$( cd "${W}" && eval "${apply}" 2>&1 )" || apply_rc=$?
    if (( apply_rc != 0 )); then
        { printf 'apply_exit=%s\n' "${apply_rc}"; printf '%s\n' "${apply_out}"; } > "${TMP}/out_${id}"
        printf 'APPLY-FAILED(exit=%s)\n' "${apply_rc}" > "${TMP}/note_${id}"
        return
    fi
    local out rc=0
    out="$( cd "${W}" && bash .github/scripts/check_consistency.sh 2>&1 )" || rc=$?
    { printf 'exit=%s\n' "${rc}"; printf '%s\n' "${out}"; } > "${TMP}/out_${id}"
    local note="ok"
    if [[ "${must}" == "-" ]]; then
        (( rc == 0 )) || note="EXPECTED-CLEAN-BUT-FAILED(exit=${rc})"
    else
        if (( rc == 0 )); then
            note="FAULT-NOT-CAUGHT"
        elif ! printf '%s' "${out}" | grep -q -- "${must}"; then
            note="CAUGHT-BUT-DOES-NOT-NAME:${must}"
        fi
    fi
    printf '%s\n' "${note}" > "${TMP}/note_${id}"
    rm -rf "${W}"
}

n=0
while IFS=$'\t' read -r id section apply must; do
    [[ -z "${id}" || "${id}" == \#* ]] && continue
    run_one "${id}" "${section}" "${apply}" "${must}" &
    n=$(( n + 1 ))
    (( n % JOBS == 0 )) && wait
done < "${FAULTS}"
wait

same=0; diverged=0; unsound=0
printf '%-8s %-42s %s\n' ID SECTION RESULT
printf '%s\n' "------------------------------------------------------------------------"
while IFS=$'\t' read -r id section apply must; do
    [[ -z "${id}" || "${id}" == \#* ]] && continue
    note="$(cat "${TMP}/note_${id}" 2>/dev/null || echo MISSING)"
    if [[ "${note}" != ok ]]; then
        unsound=$(( unsound + 1 ))
        printf '%-8s %-42s UNSOUND %s\n' "${id}" "${section:0:42}" "${note}"
        if [[ "${MODE}" == "verify" && -f "${TMP}/out_${id}" ]]; then
            sed -n '1,12p' "${TMP}/out_${id}" | sed 's/^/         /'
        fi
        continue
    fi
    if [[ "${MODE}" == "verify" ]]; then
        printf '%-8s %-42s OK\n' "${id}" "${section:0:42}"
        same=$(( same + 1 ))
    elif [[ "${MODE}" == "regen" ]]; then
        cp "${TMP}/out_${id}" "${GOLDEN}/${id}.txt"
        same=$(( same + 1 ))
    elif [[ ! -f "${GOLDEN}/${id}.txt" ]]; then
        printf '%-8s %-42s NO-GOLDEN\n' "${id}" "${section:0:42}"
        diverged=$(( diverged + 1 ))
    elif diff -q "${GOLDEN}/${id}.txt" "${TMP}/out_${id}" >/dev/null; then
        same=$(( same + 1 ))
    else
        printf '%-8s %-42s DIVERGED\n' "${id}" "${section:0:42}"
        diff -u "${GOLDEN}/${id}.txt" "${TMP}/out_${id}" | sed -n '1,12p' | sed 's/^/         /'
        diverged=$(( diverged + 1 ))
    fi
done < "${FAULTS}"
printf '%s\n' "------------------------------------------------------------------------"

if [[ "${MODE}" == "verify" ]]; then
    printf '%s/%s fault cases verified; %s unsound\n' "${same}" "$(( same + unsound ))" "${unsound}"
    (( unsound == 0 )) || exit 1
    exit 0
fi
if [[ "${MODE}" == "regen" ]]; then
    printf '%s golden cases recorded; %s unsound\n' "${same}" "${unsound}"
    (( unsound == 0 )) || { echo "fix the fault table before trusting these goldens" >&2; exit 1; }
    exit 0
fi
printf '%s/%s identical, %s divergent, %s unsound\n' "${same}" "$(( same + diverged ))" "${diverged}" "${unsound}"
(( diverged == 0 && unsound == 0 )) || exit 1

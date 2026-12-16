#!/usr/bin/env bash
# Offline workflow-state regressions with shell tools only.
set -euo pipefail

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)"
for tool in bash awk git perl; do
    command -v "$tool" >/dev/null 2>&1 || { printf 'Required test tool missing: %s\n' "$tool" >&2; exit 1; }
done
JOBS=${JOBS:-4}
[[ $JOBS =~ ^[1-9][0-9]*$ ]] || { printf 'Invalid JOBS value: %s\n' "$JOBS" >&2; exit 2; }

# Fail if any regression or runtime helper tries to invoke removed/forbidden dependencies.
probe=$(mktemp -d "${TMPDIR:-/tmp}/star-workflow-check.XXXXXX")
trap 'rm -rf -- "$probe"' EXIT
export STAR_JQ_PROBE_LOG="$probe/jq.invoked"
export STAR_PYTHON_PROBE_LOG="$probe/python.invoked"
cat > "$probe/jq" <<'BLOCK'
#!/bin/sh
printf '%s\n' "$*" >> "$STAR_JQ_PROBE_LOG"
exit 97
BLOCK
chmod +x "$probe/jq"
for py in python python3; do
    cat > "$probe/$py" <<'BLOCK'
#!/bin/sh
printf '%s\n' "$0 $*" >> "$STAR_PYTHON_PROBE_LOG"
exit 97
BLOCK
    chmod +x "$probe/$py"
done
export PATH="$probe:$PATH"

suite_paths=()
for suite in "${ROOT_DIR}"/.github/scripts/tests/test_*.sh; do
    [[ -f "$suite" ]] || continue
    suite_paths+=("$suite")
done
suites=${#suite_paths[@]}
# A glob that matched nothing would otherwise pass having run no suite at all.
(( suites > 0 )) || { printf 'No shell suites found under .github/scripts/tests/\n' >&2; exit 1; }

pids=()
active=()
reap_one() {
    local remaining p
    while true; do
        remaining=()
        for p in "${active[@]}"; do
            if kill -0 "$p" 2>/dev/null; then
                remaining+=("$p")
            else
                wait "$p" 2>/dev/null || true
            fi
        done
        active=(${remaining[@]+"${remaining[@]}"})
        (( ${#active[@]} < JOBS )) && return 0
        sleep 0.05
    done
}

for ((i = 0; i < suites; i++)); do
    if (( JOBS == 1 )); then
        bash "${suite_paths[i]}"
    else
        (( ${#active[@]} < JOBS )) || reap_one
        (
            rc=0
            bash "${suite_paths[i]}" > "$probe/out.$i" 2>&1 || rc=$?
            printf '%s\n' "$rc" > "$probe/rc.$i"
        ) &
        pid=$!
        pids+=("$pid")
        active+=("$pid")
    fi
done

if (( JOBS > 1 )); then
    for pid in "${pids[@]}"; do
        wait "$pid" || true
    done
    failed=0
    for ((i = 0; i < suites; i++)); do
        rc=$(cat "$probe/rc.$i" 2>/dev/null || printf '1')
        cat "$probe/out.$i"
        if [[ $rc != 0 ]]; then
            printf 'FAILED (%s): %s\n' "$rc" "${suite_paths[i]##*/}" >&2
            failed=1
        fi
    done
    (( failed == 0 )) || exit 1
fi

[[ ! -e "$STAR_JQ_PROBE_LOG" ]] || { printf 'Unexpected jq invocation\n' >&2; exit 1; }
[[ ! -e "$STAR_PYTHON_PROBE_LOG" ]] || { printf 'Unexpected python invocation:\n' >&2; cat "$STAR_PYTHON_PROBE_LOG" >&2; exit 1; }
printf 'PASS: %d shell suites ran without jq or python (JOBS=%d)\n' "$suites" "$JOBS"

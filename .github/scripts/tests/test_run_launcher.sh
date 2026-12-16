#!/usr/bin/env bash
# Discovery needs no runtime; an experiment runs only when explicitly named.
set -euo pipefail
ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../.." && pwd -P)"
fixture="$(mktemp -d)"
fixture="$(cd "$fixture" && pwd -P)"
trap 'rm -rf -- "$fixture"' EXIT
mkdir -p "$fixture/execs/scpts"
cp "$ROOT_DIR/execs/run.sh" "$fixture/execs/run.sh"
: > "$fixture/execs/scpts/.gitkeep"
fail() { printf 'FAIL launcher: %s\n' "$*" >&2; exit 1; }

output=$(bash "$fixture/execs/run.sh")
[[ $output == *'Usage:'* && $output == *'No experiment scripts found'* ]] || fail 'empty project discovery'

cat > "$fixture/execs/scpts/baseline.sh" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$ROOT_DIR" "$PYTHON_BIN" "$@" > "$WORK_DIR/launched.txt"
EOF
# An invalid .env must not be read by discovery commands.
printf 'exit 97\n' > "$fixture/.env"
for option in '' --help --list; do
    if [[ -n $option ]]; then output=$(bash "$fixture/execs/run.sh" "$option")
    else output=$(bash "$fixture/execs/run.sh"); fi
    [[ ! -e "$fixture/wkdrs/launched.txt" ]] || fail 'discovery launched an experiment'
    [[ $option == --help || $output == *baseline* ]] || fail 'discovery omitted named experiment'
done
[[ $(bash "$fixture/execs/run.sh" --list) == baseline ]] || fail 'list included directory placeholder'

mkdir -p "$fixture/code" "$fixture/wkdrs" "$fixture/runtime/bin"
printf '#!/bin/sh\nexit 98\n' > "$fixture/runtime/bin/python"
chmod +x "$fixture/runtime/bin/python"
printf 'CODE_NAME=code\nPYTHON_HOME="%s/runtime"\nCONDA_HOME=\nENV_NAME=\n' "$fixture" > "$fixture/.env"
bash "$fixture/execs/run.sh" baseline --config 'config with spaces.yaml' 'literal $(false)' >/dev/null
# The expected argument deliberately contains literal shell metacharacters.
# shellcheck disable=SC2016
printf '%s\n' "$fixture" "$fixture/runtime/bin/python" --config 'config with spaces.yaml' 'literal $(false)' > "$fixture/expected"
cmp -s "$fixture/expected" "$fixture/wkdrs/launched.txt" || fail 'named experiment arguments or environment changed'

if bash "$fixture/execs/run.sh" missing > "$fixture/error" 2>&1; then fail 'missing experiment accepted'; fi
grep -Fq 'Experiment script not found: missing.sh' "$fixture/error" || fail 'missing experiment diagnostic'
if bash "$fixture/execs/run.sh" 'missing\nname' > "$fixture/error" 2>&1; then fail 'backslash experiment accepted'; fi
[[ "$(wc -l < "$fixture/error" | tr -d ' ')" == 1 ]] && grep -Fq 'missing\nname.sh' "$fixture/error" || fail 'launcher interpreted backslash escapes in error output'

# Unknown option rejected before .env check.
if bash "$fixture/execs/run.sh" --bogus > "$fixture/error" 2>&1; then fail 'unknown option accepted'; fi
grep -Fq 'Unknown option: --bogus' "$fixture/error" || fail 'unknown option diagnostic'

# Missing .env fails clearly.
rm -f "$fixture/.env"
if bash "$fixture/execs/run.sh" baseline > "$fixture/error" 2>&1; then fail 'missing .env accepted'; fi
grep -Fq "Missing $fixture/.env" "$fixture/error" || fail 'missing .env diagnostic'

# CRLF .env fails clearly.
printf 'CODE_NAME=code\r\nPYTHON_HOME="%s/runtime"\r\n' "$fixture" > "$fixture/.env"
if bash "$fixture/execs/run.sh" baseline > "$fixture/error" 2>&1; then fail 'CRLF .env accepted'; fi
grep -Fq 'CRLF' "$fixture/error" || fail 'CRLF .env diagnostic'

# Placeholder CODE_NAME=YOUR_CODE_NAME fails clearly.
printf 'CODE_NAME=YOUR_CODE_NAME\nPYTHON_HOME="%s/runtime"\n' "$fixture" > "$fixture/.env"
if bash "$fixture/execs/run.sh" baseline > "$fixture/error" 2>&1; then fail 'placeholder CODE_NAME accepted'; fi
grep -Fq 'YOUR_CODE_NAME' "$fixture/error" || fail 'placeholder CODE_NAME diagnostic'

# Missing CODE_DIR fails clearly.
printf 'CODE_NAME=no_such_code_dir\nPYTHON_HOME="%s/runtime"\n' "$fixture" > "$fixture/.env"
if bash "$fixture/execs/run.sh" baseline > "$fixture/error" 2>&1; then fail 'missing CODE_DIR accepted'; fi
grep -Fq 'Code directory not found' "$fixture/error" || fail 'missing CODE_DIR diagnostic'

# Missing runtime settings fails clearly.
printf 'CODE_NAME=code\nPYTHON_HOME=\nCONDA_HOME=\nENV_NAME=\n' > "$fixture/.env"
if bash "$fixture/execs/run.sh" baseline > "$fixture/error" 2>&1; then fail 'empty runtime settings accepted'; fi
grep -Fq 'Set PYTHON_HOME' "$fixture/error" || fail 'empty runtime diagnostic'

# python3-only runtime directory falls back from bin/python to bin/python3.
mkdir -p "$fixture/py3only/bin"
printf '#!/bin/sh\nexit 98\n' > "$fixture/py3only/bin/python3"
chmod +x "$fixture/py3only/bin/python3"
printf 'CODE_NAME=code\nPYTHON_HOME="%s/py3only"\nCONDA_HOME=\nENV_NAME=\n' "$fixture" > "$fixture/.env"
rm -f "$fixture/wkdrs/launched.txt"
bash "$fixture/execs/run.sh" baseline --tag py3 >/dev/null
printf '%s\n' "$fixture" "$fixture/py3only/bin/python3" --tag py3 > "$fixture/expected"
cmp -s "$fixture/expected" "$fixture/wkdrs/launched.txt" || fail 'python3-only directory fallback failed'

# Explicit executable path in PYTHON_HOME works directly.
printf 'CODE_NAME=code\nPYTHON_HOME="%s/py3only/bin/python3"\nCONDA_HOME=\nENV_NAME=\n' "$fixture" > "$fixture/.env"
rm -f "$fixture/wkdrs/launched.txt"
bash "$fixture/execs/run.sh" baseline.sh >/dev/null
printf '%s\n' "$fixture" "$fixture/py3only/bin/python3" > "$fixture/expected"
cmp -s "$fixture/expected" "$fixture/wkdrs/launched.txt" || fail 'direct executable PYTHON_HOME or .sh suffix failed'

# --check and --env print resolved runtime variables without launching.
rm -f "$fixture/wkdrs/launched.txt"
for flag in --check --env; do
    out="$(bash "$fixture/execs/run.sh" "$flag")"
    [[ ! -e "$fixture/wkdrs/launched.txt" ]] || fail "$flag launched an experiment"
    grep -Fqx "ROOT_DIR=$fixture" <<<"$out" || fail "$flag omitted ROOT_DIR"
    grep -Fqx "CODE_DIR=$fixture/code" <<<"$out" || fail "$flag omitted CODE_DIR"
    grep -Fqx "PYTHON_BIN=$fixture/py3only/bin/python3" <<<"$out" || fail "$flag omitted PYTHON_BIN"
done
if bash "$fixture/execs/run.sh" --check extra > "$fixture/error" 2>&1; then fail '--check accepted extra args'; fi

# Accepted execs/scpts/ prefix forms and .sh suffix.
for spec in baseline.sh execs/scpts/baseline.sh ./execs/scpts/baseline.sh execs/scpts/baseline; do
    rm -f "$fixture/wkdrs/launched.txt"
    bash "$fixture/execs/run.sh" "$spec" arg1 >/dev/null
    printf '%s\n' "$fixture" "$fixture/py3only/bin/python3" arg1 > "$fixture/expected"
    cmp -s "$fixture/expected" "$fixture/wkdrs/launched.txt" || fail "launcher failed for spec: $spec"
done

# Path traversal and invalid script names rejected.
for bad in '../run.sh' 'execs/scpts/../run.sh' 'execs/scpts/sub/baseline.sh' '/etc/passwd' 'execs/scpts/' '..' '.'; do
    if bash "$fixture/execs/run.sh" "$bad" > "$fixture/error" 2>&1; then
        fail "path traversal or invalid spec accepted: $bad"
    fi
    grep -Fq 'Experiment must be a script name under execs/scpts/.' "$fixture/error" ||
        fail "unexpected diagnostic for bad spec $bad: $(cat "$fixture/error")"
done

# CONDA_HOME + ENV_NAME (both named env and base), including unset variables inside
# conda hook / activate.d scripts under set -u.
mkdir -p "$fixture/conda/bin" "$fixture/conda/conda-meta" \
         "$fixture/conda/envs/research/bin" "$fixture/conda/envs/research/conda-meta"
printf '#!/bin/sh\nexit 98\n' > "$fixture/conda/bin/python"
printf '#!/bin/sh\nexit 98\n' > "$fixture/conda/envs/research/bin/python3"
chmod +x "$fixture/conda/bin/python" "$fixture/conda/envs/research/bin/python3"
cat > "$fixture/conda/bin/conda" <<'EOF'
#!/usr/bin/env bash
if [[ "${1:-}" == "shell.bash" && "${2:-}" == "hook" ]]; then
    cat <<'HOOK'
_star_test_hook_unset="${STAR_CONDA_UNSET_HOOK_VAR}"
conda() {
    if [[ "${1:-}" == "activate" ]]; then
        _star_test_activate_unset="${STAR_CONDA_UNSET_ACTIVATE_VAR}"
        export STAR_TEST_ACTIVATED_ENV="$2"
    fi
}
HOOK
    exit 0
fi
exit 1
EOF
chmod +x "$fixture/conda/bin/conda"
cat > "$fixture/execs/scpts/conda_probe.sh" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$PYTHON_BIN" "${STAR_TEST_ACTIVATED_ENV:-}" > "$WORK_DIR/conda_probe.txt"
EOF

# Named conda env (also exercises python3 fallback inside conda env).
printf 'CODE_NAME=code\nPYTHON_HOME=\nCONDA_HOME="%s/conda"\nENV_NAME=research\n' "$fixture" > "$fixture/.env"
bash "$fixture/execs/run.sh" conda_probe >/dev/null
printf '%s\n' "$fixture/conda/envs/research/bin/python3" "$fixture/conda/envs/research" > "$fixture/expected"
cmp -s "$fixture/expected" "$fixture/wkdrs/conda_probe.txt" || fail 'CONDA_HOME + ENV_NAME activation or set +u failed'

# Base conda env (ENV_NAME=base -> PYTHON_HOME=CONDA_HOME).
printf 'CODE_NAME=code\nPYTHON_HOME=\nCONDA_HOME="%s/conda"\nENV_NAME=base\n' "$fixture" > "$fixture/.env"
check_base="$(bash "$fixture/execs/run.sh" --check)"
grep -Fqx "PYTHON_HOME=$fixture/conda" <<<"$check_base" || fail 'ENV_NAME=base did not resolve PYTHON_HOME to CONDA_HOME'
grep -Fqx "PYTHON_BIN=$fixture/conda/bin/python" <<<"$check_base" || fail 'ENV_NAME=base did not resolve base python'
bash "$fixture/execs/run.sh" conda_probe >/dev/null
printf '%s\n' "$fixture/conda/bin/python" "$fixture/conda" > "$fixture/expected"
cmp -s "$fixture/expected" "$fixture/wkdrs/conda_probe.txt" || fail 'ENV_NAME=base activation failed'

# Fresh timestamps per log() call (not frozen at startup LOG_TIME).
mkdir -p "$fixture/mockbin"
printf '0\n' > "$fixture/date_seq"
cat > "$fixture/mockbin/date" <<EOF
#!/usr/bin/env bash
n="\$(cat "$fixture/date_seq")"
n=\$(( n + 1 ))
printf '%s\n' "\$n" > "$fixture/date_seq"
printf '2026-01-01-00-00-%02d\n' "\$n"
EOF
chmod +x "$fixture/mockbin/date"
printf 'CODE_NAME=code\nPYTHON_HOME="%s/runtime"\nCONDA_HOME=\nENV_NAME=\n' "$fixture" > "$fixture/.env"
log_out="$(PATH="$fixture/mockbin:$PATH" bash "$fixture/execs/run.sh" baseline)"
grep -Fq '[2026-01-01-00-00-01] [INFO] [run.sh] Python:' <<<"$log_out" || fail "first log call did not compute fresh timestamp: $log_out"
grep -Fq '[2026-01-01-00-00-02] [INFO] [run.sh] Experiment:' <<<"$log_out" || fail "second log call reused frozen timestamp: $log_out"

echo 'PASS launcher: discovery, .env/placeholder/CRLF guards, conda base+set+u, python3 fallback, --check/--env, prefix/traversal, fresh timestamps'

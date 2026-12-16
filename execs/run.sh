#!/usr/bin/env bash
set -euo pipefail

#######################################################################
#                          PART 1  Environment                        #
#######################################################################
# Logging
SCRIPT_BASENAME="$(basename "$0")"

log_prefix() {
    printf '[%s] [INFO] [%s]' "$(date "+%Y-%m-%d-%H-%M-%S")" "${SCRIPT_BASENAME}"
}

log() {
    printf '%s %s\n' "$(log_prefix)" "$*"
}

fail() {
    printf '%s [ERROR] %s\n' "$(log_prefix)" "$*" >&2
    exit 1
}

# Project paths are derived from this launcher; machine-specific paths
# are loaded from the project .env file.
EXEC_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
ROOT_DIR="$(cd -- "${EXEC_DIR}/.." && pwd -P)"
ENV_FILE="${ROOT_DIR}/.env"
SCPT_DIR="${EXEC_DIR}/scpts"

# Options that need no runtime are answered before the .env gate, so a user
# who has not configured .env yet can still discover what this launcher does.
usage() {
    cat <<EOF
Usage: bash execs/run.sh <experiment> [arguments...]
       bash execs/run.sh --check

Launch a named experiment from execs/scpts/.
Without arguments, show help and the available experiment scripts.

Options:
  -h, --help      Show this help message.
  -l, --list      List available experiment scripts.
  --check, --env  Print resolved runtime variables without launching.

Examples:
  bash execs/run.sh
  bash execs/run.sh --check
  bash execs/run.sh baseline --config config.yaml
  bash execs/run.sh execs/scpts/baseline.sh --config config.yaml
EOF
}

list_experiments() {
    local script
    local found=0

    for script in "${SCPT_DIR}"/*.sh; do
        [[ -e "${script}" ]] || continue
        printf '%s\n' "$(basename -- "${script}" .sh)"
        found=1
    done

    if (( found == 0 )); then
        log "No experiment scripts found in ${SCPT_DIR}."
    fi
}

CHECK_ONLY=false
case "${1:-}" in
    '')
        usage
        printf '\n'
        list_experiments
        exit 0
        ;;
    -h|--help)
        usage
        exit 0
        ;;
    -l|--list)
        list_experiments
        exit 0
        ;;
    --check|--env)
        (( $# == 1 )) || fail "$1 takes no additional arguments."
        CHECK_ONLY=true
        ;;
    -*)
        fail "Unknown option: $1. Run 'bash execs/run.sh --help' for usage."
        ;;
esac

[[ -f "${ENV_FILE}" ]] || fail "Missing ${ENV_FILE}. Copy .env.example to .env and configure it first."
# update.sh and configure.sh tolerate CRLF, but `source` would keep each \r in the
# value; stop with the cause rather than a misleading path error later.
! grep -q $'\r' "${ENV_FILE}" || fail "${ENV_FILE} has Windows (CRLF) line endings. Convert it to LF line endings first."

set -a
# shellcheck source=/dev/null
source "${ENV_FILE}"
set +a

: "${CODE_NAME:?CODE_NAME must be set in ${ENV_FILE}}"
[[ "${CODE_NAME}" != "YOUR_CODE_NAME" ]] || \
    fail "CODE_NAME is still set to the placeholder YOUR_CODE_NAME in ${ENV_FILE}. Set it to your project's code directory name."

# PYTHON_HOME selects the runtime. An explicit value wins; when it is empty,
# CONDA_HOME and ENV_NAME together derive it (with ENV_NAME=base resolving to
# CONDA_HOME itself).
if [[ -z "${PYTHON_HOME:-}" ]]; then
    [[ -n "${CONDA_HOME:-}" && -n "${ENV_NAME:-}" ]] ||
        fail "Set PYTHON_HOME, or set both CONDA_HOME and ENV_NAME, in ${ENV_FILE}."
    if [[ "${ENV_NAME}" == "base" ]]; then
        PYTHON_HOME="${CONDA_HOME}"
    else
        PYTHON_HOME="${CONDA_HOME}/envs/${ENV_NAME}"
    fi
fi

if [[ -x "${PYTHON_HOME}" && ! -d "${PYTHON_HOME}" ]]; then
    PYTHON_BIN="${PYTHON_HOME}"
elif [[ -x "${PYTHON_HOME}/bin/python" ]]; then
    PYTHON_BIN="${PYTHON_HOME}/bin/python"
elif [[ -x "${PYTHON_HOME}/bin/python3" ]]; then
    PYTHON_BIN="${PYTHON_HOME}/bin/python3"
else
    fail "Python executable not found under PYTHON_HOME (${PYTHON_HOME}). Checked bin/python and bin/python3."
fi

PYTHON_ENV="$(cd -- "$(dirname -- "${PYTHON_BIN}")/.." && pwd -P)"

# Activate through Conda when CONDA_HOME is configured and the environment is a
# Conda one (it has conda-meta); otherwise run the interpreter PYTHON_HOME names
# directly, which is how an explicit venv or bare interpreter is used.
if [[ -n "${CONDA_HOME:-}" && -d "${PYTHON_ENV}/conda-meta" ]]; then
    CONDA_BIN="${CONDA_HOME}/bin/conda"
    [[ -x "${CONDA_BIN}" ]] || fail "Conda executable not found at CONDA_HOME/bin/conda."
    # Capture stderr separately rather than discarding it: a broken CONDA_HOME
    # otherwise dies later with a bare "conda: command not found". Do not fold
    # stderr into stdout — conda writes deprecation warnings there on success,
    # and they would be eval'd as shell code.
    CONDA_HOOK_ERR="$(mktemp "${TMPDIR:-/tmp}/star_conda_hook_err.XXXXXX")"
    trap 'rm -f -- "${CONDA_HOOK_ERR}"' EXIT
    if ! CONDA_HOOK="$("${CONDA_BIN}" shell.bash hook 2>"${CONDA_HOOK_ERR}")"; then
        CONDA_MSG="$(head -n 3 "${CONDA_HOOK_ERR}" 2>/dev/null || true)"
        rm -f -- "${CONDA_HOOK_ERR}"
        trap - EXIT
        fail "conda shell hook failed for CONDA_HOME=${CONDA_HOME}: ${CONDA_MSG:-no error output}"
    fi
    rm -f -- "${CONDA_HOOK_ERR}"
    trap - EXIT
    # Conda's shell hook and activate.d scripts commonly reference unset variables.
    set +u
    eval "${CONDA_HOOK}"
    conda activate "${PYTHON_ENV}"
    set -u
else
    PATH="$(dirname -- "${PYTHON_BIN}"):${PATH}"
    export PATH
fi

# Experiment scripts call `python`. When PYTHON_HOME names a python3-only
# install, that directory has no `python` and the call silently falls through
# to whatever else is on PATH — a different interpreter than the one reported
# above. PYTHON_BIN is exported so scripts can name the selected interpreter explicitly.
export PYTHON_BIN

#######################################################################
#                          PART 2  Project                            #
#######################################################################
CODE_DIR="${ROOT_DIR}/${CODE_NAME}"
DATA_DIR="${ROOT_DIR}/datas"
INIT_DIR="${ROOT_DIR}/inits"
WORK_DIR="${ROOT_DIR}/wkdrs"

[[ -d "${CODE_DIR}" ]] || fail "Code directory not found: ${CODE_DIR}. Check CODE_NAME in ${ENV_FILE}."

export ROOT_DIR CODE_DIR DATA_DIR INIT_DIR WORK_DIR SCPT_DIR

cd "${ROOT_DIR}"

if [[ "${CHECK_ONLY}" == true ]]; then
    printf 'ROOT_DIR=%s\n' "${ROOT_DIR}"
    printf 'CODE_DIR=%s\n' "${CODE_DIR}"
    printf 'DATA_DIR=%s\n' "${DATA_DIR}"
    printf 'INIT_DIR=%s\n' "${INIT_DIR}"
    printf 'WORK_DIR=%s\n' "${WORK_DIR}"
    printf 'SCPT_DIR=%s\n' "${SCPT_DIR}"
    printf 'PYTHON_HOME=%s\n' "${PYTHON_HOME}"
    printf 'PYTHON_ENV=%s\n' "${PYTHON_ENV}"
    printf 'PYTHON_BIN=%s\n' "${PYTHON_BIN}"
    printf 'CONDA_HOME=%s\n' "${CONDA_HOME:-}"
    printf 'ENV_NAME=%s\n' "${ENV_NAME:-}"
    exit 0
fi

#######################################################################
#                          PART 3  Launcher                           #
#######################################################################
EXPERIMENT_NAME="$1"
shift

EXPERIMENT_NAME="${EXPERIMENT_NAME#./}"
EXPERIMENT_NAME="${EXPERIMENT_NAME#execs/scpts/}"
[[ -n "${EXPERIMENT_NAME}" && "${EXPERIMENT_NAME}" != "." && "${EXPERIMENT_NAME}" != ".." && "${EXPERIMENT_NAME}" != */* ]] || \
    fail "Experiment must be a script name under execs/scpts/."
[[ "${EXPERIMENT_NAME}" == *.sh ]] || EXPERIMENT_NAME="${EXPERIMENT_NAME}.sh"

EXPERIMENT_SCRIPT="${SCPT_DIR}/${EXPERIMENT_NAME}"
[[ -f "${EXPERIMENT_SCRIPT}" ]] || fail "Experiment script not found: ${EXPERIMENT_NAME}. Run 'bash execs/run.sh --list' to see available experiments."

log "Python: ${PYTHON_BIN}"
log "Experiment: ${EXPERIMENT_NAME}"

exec bash "${EXPERIMENT_SCRIPT}" "$@"

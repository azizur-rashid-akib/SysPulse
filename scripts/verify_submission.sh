#!/usr/bin/env bash
# =============================================================================
# scripts/verify_submission.sh — CSE 210 final submission smoke checks
# Run from anywhere: ./scripts/verify_submission.sh
# =============================================================================

set -u

VERIFY_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${VERIFY_ROOT}" || { echo "Cannot cd to ${VERIFY_ROOT}" >&2; exit 1; }

VERIFY_FAIL=0

_verify_step() {
  local title="$1"
  shift
  printf '\n======== %s ========\n' "${title}"
  if "$@"; then
    printf '[OK] %s\n' "${title}"
  else
    printf '[FAIL] %s\n' "${title}" >&2
    VERIFY_FAIL=1
  fi
}

_check_git_status() {
  if command -v git &>/dev/null && git rev-parse --is-inside-work-tree &>/dev/null; then
    git status --short
    return 0
  fi
  printf '(git not available or not a repository — skip)\n'
  return 0
}

_check_bash_n() {
  local f
  local rc=0
  while IFS= read -r -d '' f; do
    if ! bash -n "${f}"; then
      printf 'Syntax error: %s\n' "${f}" >&2
      rc=1
    fi
  done < <(find "${VERIFY_ROOT}" -name '*.sh' -print0)
  return "${rc}"
}

_check_executable_bits() {
  local missing=0
  for f in "${VERIFY_ROOT}/syspulse.sh" "${VERIFY_ROOT}/tests/run_tests.sh" "${VERIFY_ROOT}/scripts/verify_submission.sh"; do
    [[ -x "${f}" ]] || { printf 'Not executable: %s (run: chmod +x %s)\n' "${f}" "${f}"; missing=1; }
  done
  return "${missing}"
}

_check_tests() {
  bash "${VERIFY_ROOT}/tests/run_tests.sh"
}

_list_artifacts() {
  printf '%s\n' '--- reports/ ---'
  if [[ -d "${VERIFY_ROOT}/reports" ]]; then
    ls -la "${VERIFY_ROOT}/reports/" 2>/dev/null || dir "${VERIFY_ROOT}/reports/"
  else
    printf '(reports/ missing)\n'
  fi
  printf '\n%s\n' '--- logs/ ---'
  if [[ -d "${VERIFY_ROOT}/logs" ]]; then
    ls -la "${VERIFY_ROOT}/logs/" 2>/dev/null || dir "${VERIFY_ROOT}/logs/"
  else
    printf '(logs/ missing)\n'
  fi
  local tmp_left=0
  if compgen -G "${VERIFY_ROOT}/tests/.tmp_syspulse_*" >/dev/null 2>&1; then
    printf '\n[WARN] Stray test temp dirs found under tests/ (remove before submit)\n'
    tmp_left=1
  fi
  if compgen -G "${VERIFY_ROOT}/config/syspulse.conf.tmp.*" >/dev/null 2>&1; then
    printf '[WARN] Stray config temp files found\n'
    tmp_left=1
  fi
  return "${tmp_left}"
}

_verify_step "Git working tree (git status --short)" _check_git_status
_verify_step "Bash syntax (bash -n on all *.sh)" _check_bash_n
_verify_step "Executable bits (main + test + verify scripts)" _check_executable_bits
_verify_step "Automated tests (tests/run_tests.sh)" _check_tests
_verify_step "Artifact listing (reports/, logs/, temp check)" _list_artifacts

printf '\n========================================\n'
if (( VERIFY_FAIL == 0 )); then
  printf 'Submission verification: PASSED\n'
  exit 0
fi
printf 'Submission verification: FAILED (see messages above)\n' >&2
exit 1
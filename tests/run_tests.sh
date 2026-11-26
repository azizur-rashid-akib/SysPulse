#!/usr/bin/env bash
# =============================================================================
# tests/run_tests.sh - SysPulse Monitor automated checks (CSE 210 lab)
# Run from repo root: ./tests/run_tests.sh
# =============================================================================

set -u

TEST_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export SYSPULSE_ROOT="${TEST_ROOT}"

SYSPULSE_TEST_TMP=""
SYSPULSE_TEST_PASS=0
SYSPULSE_TEST_FAIL=0

_syspulse_test_cleanup() {
  if [[ -n "${SYSPULSE_TEST_TMP}" && -d "${SYSPULSE_TEST_TMP}" ]]; then
    rm -rf "${SYSPULSE_TEST_TMP}"
  fi
}

trap '_syspulse_test_cleanup' EXIT

_syspulse_test_pass() {
  local msg="$1"
  SYSPULSE_TEST_PASS=$((SYSPULSE_TEST_PASS + 1))
  printf '[PASS] %s\n' "${msg}"
}

_syspulse_test_fail() {
  local msg="$1"
  SYSPULSE_TEST_FAIL=$((SYSPULSE_TEST_FAIL + 1))
  printf '[FAIL] %s\n' "${msg}" >&2
}

_assert_true() {
  local desc="$1"
  shift
  if "$@"; then
    _syspulse_test_pass "${desc}"
    return 0
  fi
  _syspulse_test_fail "${desc}"
  return 1
}

_assert_false() {
  local desc="$1"
  shift
  if ! "$@"; then
    _syspulse_test_pass "${desc}"
    return 0
  fi
  _syspulse_test_fail "${desc}"
  return 1
}

_assert_exit() {
  local desc="$1"
  local expected_rc="$2"
  shift 2
  set +u
  "$@"
  local rc=$?
  set -u
  if [[ "${rc}" -eq "${expected_rc}" ]]; then
    _syspulse_test_pass "${desc} (exit ${rc})"
    return 0
  fi
  _syspulse_test_fail "${desc} (expected ${expected_rc}, got ${rc})"
  return 1
}

_assert_file_nonempty() {
  local desc="$1"
  local file="$2"
  if [[ -f "${file}" && -s "${file}" ]]; then
    _syspulse_test_pass "${desc}"
    return 0
  fi
  _syspulse_test_fail "${desc} (missing or empty: ${file})"
  return 1
}

test_help_flag() {
  local out rc
  set +u
  out="$(bash "${TEST_ROOT}/syspulse.sh" --help 2>&1)"
  rc=$?
  set -u
  _assert_exit "syspulse.sh --help returns 0" 0 bash "${TEST_ROOT}/syspulse.sh" --help >/dev/null 2>&1
  if [[ "${out}" == *Usage* ]] && [[ "${out}" == *--snapshot* ]]; then
    _syspulse_test_pass "--help prints usage and CLI flags"
  else
    _syspulse_test_fail "--help output missing expected usage text"
  fi
}

test_common_validators() {
  # shellcheck source=../lib/common.sh
  # shellcheck source=/dev/null
  source "${TEST_ROOT}/lib/common.sh"

  _assert_true "positive int accepts 10" syspulse_is_positive_int 10
  _assert_false "positive int rejects 0" syspulse_is_positive_int 0
  _assert_false "positive int rejects empty" syspulse_is_positive_int ""
  _assert_false "positive int rejects -3" syspulse_is_positive_int -- -3
  _assert_false "positive int rejects abc" syspulse_is_positive_int abc

  _assert_true "nonneg int accepts 0" syspulse_is_nonneg_int 0
  _assert_true "nonneg int accepts 99" syspulse_is_nonneg_int 99
  _assert_false "nonneg int rejects abc" syspulse_is_nonneg_int x

  _assert_true "percent accepts 1" syspulse_is_percent_1_100 1
  _assert_true "percent accepts 100" syspulse_is_percent_1_100 100
  _assert_false "percent rejects 0" syspulse_is_percent_1_100 0
  _assert_false "percent rejects 101" syspulse_is_percent_1_100 101
  _assert_false "percent rejects empty" syspulse_is_percent_1_100 ""

  # shellcheck source=/dev/null
  source "${TEST_ROOT}/modules/disk_io.sh"
  _assert_true "disk size accepts 50M" _disk_validate_min_size 50M
  _assert_true "disk size accepts 1g" _disk_validate_min_size 1g
  _assert_false "disk size rejects empty" _disk_validate_min_size ""
  _assert_false "disk size rejects 0M" _disk_validate_min_size 0M
  _assert_false "disk size rejects bad token" _disk_validate_min_size 10XB
}

test_syntax_and_source() {
  local f
  while IFS= read -r -d '' f; do
    _assert_exit "bash -n $(basename "$f")" 0 bash -n "${f}"
  done < <(find "${TEST_ROOT}" -name '*.sh' -print0)

  _assert_exit "source lib/common.sh" 0 bash -c "set -u; source '${TEST_ROOT}/lib/common.sh'"
  _assert_exit "source modules/cpu_mem.sh" 0 bash -c "set -u; SYSPULSE_ROOT='${TEST_ROOT}'; source '${TEST_ROOT}/lib/common.sh'; source '${TEST_ROOT}/modules/cpu_mem.sh'"
  _assert_exit "source modules/disk_io.sh" 0 bash -c "set -u; SYSPULSE_ROOT='${TEST_ROOT}'; source '${TEST_ROOT}/lib/common.sh'; source '${TEST_ROOT}/modules/disk_io.sh'"
  _assert_exit "source modules/processes.sh" 0 bash -c "set -u; SYSPULSE_ROOT='${TEST_ROOT}'; source '${TEST_ROOT}/lib/common.sh'; source '${TEST_ROOT}/modules/processes.sh'"
  _assert_exit "source modules/alerts_report.sh" 0 bash -c "set -u; SYSPULSE_ROOT='${TEST_ROOT}'; source '${TEST_ROOT}/lib/common.sh'; source '${TEST_ROOT}/modules/cpu_mem.sh'; source '${TEST_ROOT}/modules/disk_io.sh'; source '${TEST_ROOT}/modules/processes.sh'; source '${TEST_ROOT}/modules/alerts_report.sh'"
}

test_report_generation() {
  SYSPULSE_TEST_TMP="$(mktemp -d "${TEST_ROOT}/tests/.tmp_syspulse_XXXXXX" 2>/dev/null || mktemp -d)"
  local reports="${SYSPULSE_TEST_TMP}/reports"
  local logs="${SYSPULSE_TEST_TMP}/logs"
  local conf="${SYSPULSE_TEST_TMP}/syspulse_test.conf"
  mkdir -p "${reports}" "${logs}"

  cat > "${conf}" <<EOF
CPU_THRESHOLD=80
RAM_THRESHOLD=85
DISK_THRESHOLD=90
TOP_PROC_COUNT=10
REFRESH_INTERVAL=5
LOG_PATH=${logs}/syspulse.log
REPORT_PATH=${reports}
EOF

  _assert_exit "--report txt succeeds" 0 \
    bash "${TEST_ROOT}/syspulse.sh" -c "${conf}" --report txt

  local txt_file
  txt_file="$(ls -1 "${reports}"/syspulse_report_*.txt 2>/dev/null | tail -1)"
  _assert_file_nonempty "TXT report created" "${txt_file}"

  _assert_exit "--report md succeeds" 0 \
    bash "${TEST_ROOT}/syspulse.sh" -c "${conf}" --report md

  local md_file
  md_file="$(ls -1 "${reports}"/syspulse_report_*.md 2>/dev/null | tail -1)"
  _assert_file_nonempty "MD report created" "${md_file}"

  rm -f "${reports}/"* 2>/dev/null || true
}

test_invalid_inputs_safe() {
  _assert_exit "inspect_process invalid PID (non-numeric)" 1 \
    bash -c "set -u; SYSPULSE_ROOT='${TEST_ROOT}'; source '${TEST_ROOT}/lib/common.sh'; source '${TEST_ROOT}/modules/processes.sh'; inspect_process notapid"

  _assert_exit "inspect_process invalid PID (99999999)" 1 \
    bash -c "set -u; SYSPULSE_ROOT='${TEST_ROOT}'; source '${TEST_ROOT}/lib/common.sh'; source '${TEST_ROOT}/modules/processes.sh'; inspect_process 99999999" 2>/dev/null

  # shellcheck source=/dev/null
  source "${TEST_ROOT}/lib/common.sh"
  _assert_false "out-of-range threshold 150 rejected" syspulse_is_percent_1_100 150

  _assert_exit "generate_system_report rejects bad format" 1 \
    bash -c "set -u; SYSPULSE_ROOT='${TEST_ROOT}'; source '${TEST_ROOT}/lib/common.sh'; source '${TEST_ROOT}/modules/cpu_mem.sh'; source '${TEST_ROOT}/modules/disk_io.sh'; source '${TEST_ROOT}/modules/processes.sh'; source '${TEST_ROOT}/modules/alerts_report.sh'; syspulse_load_config; generate_system_report xml" 2>/dev/null
}

main() {
  printf 'SysPulse Monitor — test run (root: %s)\n\n' "${TEST_ROOT}"
  test_help_flag
  test_common_validators
  test_syntax_and_source
  test_report_generation
  test_invalid_inputs_safe

  printf '\n========================================\n'
  printf 'Results: %s passed, %s failed\n' "${SYSPULSE_TEST_PASS}" "${SYSPULSE_TEST_FAIL}"
  if (( SYSPULSE_TEST_FAIL > 0 )); then
    exit 1
  fi
  exit 0
}

main "$@"
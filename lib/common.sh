#!/usr/bin/env bash
# =============================================================================
# lib/common.sh - Shared utilities for SysPulse Monitor
# Provides: colors, dependency checks, config loading, validation, logging,
# and safe error helpers used across all modules.
# Intended to run with `set -u` (enabled in syspulse.sh and when sourced below).
# =============================================================================

set -u

# Guard against double-sourcing (parameter expansion on unset is OK with set -u
# only after this file defines defaults)
if [[ -n "${SYSPULSE_COMMON_LOADED:-}" ]]; then
  return 0 2>/dev/null || exit 0
fi
readonly SYSPULSE_COMMON_LOADED=1

# -----------------------------------------------------------------------------
# Project paths (resolved from main script; fall back relative to repo root)
# -----------------------------------------------------------------------------
SYSPULSE_ROOT="${SYSPULSE_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
SYSPULSE_CONFIG="${SYSPULSE_CONFIG:-${SYSPULSE_ROOT}/config/syspulse.conf}"
SYSPULSE_LOG="${SYSPULSE_LOG:-${SYSPULSE_ROOT}/logs/syspulse.log}"
SYSPULSE_REPORTS_DIR="${SYSPULSE_REPORTS_DIR:-${SYSPULSE_ROOT}/reports}"

# -----------------------------------------------------------------------------
# Color / formatting helpers (disabled when not a TTY)
# -----------------------------------------------------------------------------
if [[ -t 1 ]]; then
  readonly C_RESET='\033[0m'
  readonly C_BOLD='\033[1m'
  readonly C_DIM='\033[2m'
  readonly C_RED='\033[0;31m'
  readonly C_GREEN='\033[0;32m'
  readonly C_YELLOW='\033[0;33m'
  readonly C_BLUE='\033[0;34m'
  readonly C_CYAN='\033[0;36m'
else
  readonly C_RESET='' C_BOLD='' C_DIM='' C_RED='' C_GREEN='' C_YELLOW=''
  readonly C_BLUE='' C_CYAN=''
fi

# Print a titled section header
syspulse_header() {
  local title="$1"
  printf '\n%s%s%s\n' "${C_BOLD}${C_CYAN}" "=== ${title} ===" "${C_RESET}"
}

# Info / warn / error to stderr with colors
syspulse_info() {
  printf '%s[INFO]%s %s\n' "${C_BLUE}" "${C_RESET}" "$*" >&2
}

syspulse_warn() {
  printf '%s[WARN]%s %s\n' "${C_YELLOW}" "${C_RESET}" "$*" >&2
}

syspulse_error() {
  printf '%s[ERROR]%s %s\n' "${C_RED}" "${C_RESET}" "$*" >&2
}

syspulse_ok() {
  printf '%s[OK]%s %s\n' "${C_GREEN}" "${C_RESET}" "$*" >&2
}

# -----------------------------------------------------------------------------
# Timestamped logging to logs/syspulse.log
# -----------------------------------------------------------------------------
_syspulse_ensure_log_dir() {
  local log_dir
  log_dir="$(dirname "${SYSPULSE_LOG}")"
  if [[ ! -d "${log_dir}" ]]; then
    mkdir -p "${log_dir}" 2>/dev/null || true
  fi
}

syspulse_log() {
  local level="$1"
  shift
  local msg="$*"
  local ts
  ts="$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null || echo 'unknown-time')"
  _syspulse_ensure_log_dir
  printf '[%s] [%s] %s\n' "${ts}" "${level}" "${msg}" >> "${SYSPULSE_LOG}" 2>/dev/null || \
    syspulse_warn "Could not write to log: ${SYSPULSE_LOG}"
}

# log_info — user-visible info line + INFO log entry
log_info() {
  syspulse_info "$*"
  syspulse_log "INFO" "$*"
}

# log_alert — threshold violations: console (warn/critical) + ALERT log line
log_alert() {
  local severity="${1:-WARN}"
  shift
  local msg="$*"
  case "${severity}" in
    CRITICAL|critical|crit)
      syspulse_error "${msg}"
      syspulse_log "ALERT" "[CRITICAL] ${msg}"
      ;;
    WARN|warn|WARNING|warning)
      syspulse_warn "${msg}"
      syspulse_log "ALERT" "[WARN] ${msg}"
      ;;
    *)
      syspulse_info "${msg}"
      syspulse_log "ALERT" "[${severity}] ${msg}"
      ;;
  esac
}

# -----------------------------------------------------------------------------
# Input validation helpers
# -----------------------------------------------------------------------------

# Returns 0 if arg is a positive integer (1, 2, 10, ...)
syspulse_is_positive_int() {
  local v="${1:-}"
  [[ "${v}" =~ ^[1-9][0-9]*$ ]]
}

# Returns 0 if arg is a non-negative integer (0 allowed)
syspulse_is_nonneg_int() {
  local v="${1:-}"
  [[ "${v}" =~ ^[0-9]+$ ]]
}

# Returns 0 if value is integer percentage 1-100
syspulse_is_percent_1_100() {
  local v="${1:-}"
  syspulse_is_positive_int "${v}" && (( v >= 1 && v <= 100 ))
}

# Prompt until valid positive int or empty for default
syspulse_prompt_positive_int() {
  local prompt="$1"
  local default="${2:-}"
  local input=""
  while true; do
    if [[ -n "${default}" ]]; then
      read -r -p "${prompt} [default: ${default}]: " input
      [[ -z "${input}" ]] && input="${default}"
    else
      read -r -p "${prompt}: " input
    fi
    if syspulse_is_positive_int "${input}"; then
      REPLY="${input}"
      return 0
    fi
    syspulse_warn "Please enter a positive integer."
  done
}

# Prompt for percentage 1-100
syspulse_prompt_percent() {
  local prompt="$1"
  local default="${2:-}"
  local input=""
  while true; do
    if [[ -n "${default}" ]]; then
      read -r -p "${prompt} (1-100) [default: ${default}]: " input
      [[ -z "${input}" ]] && input="${default}"
    else
      read -r -p "${prompt} (1-100): " input
    fi
    if syspulse_is_percent_1_100 "${input}"; then
      REPLY="${input}"
      return 0
    fi
    syspulse_warn "Please enter an integer from 1 to 100."
  done
}

# -----------------------------------------------------------------------------
# Command availability (graceful fallbacks for lab environments)
# -----------------------------------------------------------------------------

# Associative array: tool name -> space-separated alternatives (first match wins)
declare -A SYSPULSE_CMD_ALTERNATES=(
  [CPU_STAT]='mpstat top'
  [IO_STAT]='iostat'
  [MEM]='free'
  [DISK]='df'
  [PS]='ps'
  [AWK]='awk gawk'
)

syspulse_have_cmd() {
  local name="$1"
  command -v "${name}" &>/dev/null
}

# SYSPULSE_AWK: resolved awk binary
syspulse_resolve_tools() {
  local key alt found
  SYSPULSE_AWK=""
  for alt in ${SYSPULSE_CMD_ALTERNATES[AWK]:-awk}; do
    if syspulse_have_cmd "${alt}"; then
      SYSPULSE_AWK="${alt}"
      break
    fi
  done

  SYSPULSE_HAVE_FREE=0
  syspulse_have_cmd free && SYSPULSE_HAVE_FREE=1

  SYSPULSE_HAVE_DF=0
  syspulse_have_cmd df && SYSPULSE_HAVE_DF=1

  SYSPULSE_HAVE_PS=0
  syspulse_have_cmd ps && SYSPULSE_HAVE_PS=1

  SYSPULSE_CPU_TOOL=""
  for alt in ${SYSPULSE_CMD_ALTERNATES[CPU_STAT]}; do
    if syspulse_have_cmd "${alt}"; then
      SYSPULSE_CPU_TOOL="${alt}"
      break
    fi
  done

  SYSPULSE_IO_TOOL=""
  for alt in ${SYSPULSE_CMD_ALTERNATES[IO_STAT]:-iostat}; do
    if syspulse_have_cmd "${alt}"; then
      SYSPULSE_IO_TOOL="${alt}"
      break
    fi
  done

  export SYSPULSE_AWK SYSPULSE_HAVE_FREE SYSPULSE_HAVE_DF SYSPULSE_HAVE_PS
  export SYSPULSE_CPU_TOOL SYSPULSE_IO_TOOL
}

syspulse_print_dependency_status() {
  syspulse_header "Tool Dependencies"
  local status
  if [[ -n "${SYSPULSE_AWK}" ]]; then status="found (${SYSPULSE_AWK})"; else status="MISSING"; fi
  printf '  awk:        %s\n' "${status}"
  printf '  free:       %s\n' "$([[ ${SYSPULSE_HAVE_FREE:-0} -eq 1 ]] && echo found || echo MISSING)"
  printf '  df:         %s\n' "$([[ ${SYSPULSE_HAVE_DF:-0} -eq 1 ]] && echo found || echo MISSING)"
  printf '  ps:         %s\n' "$([[ ${SYSPULSE_HAVE_PS:-0} -eq 1 ]] && echo found || echo MISSING)"
  printf '  CPU tool:   %s\n' "${SYSPULSE_CPU_TOOL:-none (will use /proc fallback)}"
  printf '  I/O tool:   %s\n' "${SYSPULSE_IO_TOOL:-none (limited disk I/O stats)}"
}

# -----------------------------------------------------------------------------
# Threshold config loader with fallback defaults
# Uses a simple key=value parser; unknown keys are ignored.
# -----------------------------------------------------------------------------

# Default associative array for thresholds (Bash 4+)
declare -A SYSPULSE_CFG=(
  [CPU_THRESHOLD]=80
  [RAM_THRESHOLD]=85
  [DISK_THRESHOLD]=90
  [TOP_PROC_COUNT]=10
  [REFRESH_INTERVAL]=5
  [LOG_PATH]="${SYSPULSE_LOG}"
  [REPORT_PATH]="${SYSPULSE_REPORTS_DIR}"
)

syspulse_load_config() {
  local line key val
  if [[ -f "${SYSPULSE_CONFIG}" ]]; then
    while IFS= read -r line || [[ -n "${line}" ]]; do
      # Strip comments and blank lines
      line="${line%%#*}"
      line="$(echo "${line}" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
      [[ -z "${line}" ]] && continue
      if [[ "${line}" =~ ^([A-Za-z_][A-Za-z0-9_]*)=(.*)$ ]]; then
        key="${BASH_REMATCH[1]}"
        val="${BASH_REMATCH[2]}"
        val="${val%\"}"; val="${val#\"}"
        val="${val%\'}"; val="${val#\'}"
        SYSPULSE_CFG["${key}"]="${val}"
      fi
    done < "${SYSPULSE_CONFIG}"
    syspulse_log "INFO" "Loaded config from ${SYSPULSE_CONFIG}"
  else
    syspulse_warn "Config not found (${SYSPULSE_CONFIG}); using built-in defaults."
    syspulse_log "WARN" "Using default config"
  fi

  # Apply path overrides from config
  if [[ -n "${SYSPULSE_CFG[LOG_PATH]:-}" ]]; then
    SYSPULSE_LOG="${SYSPULSE_CFG[LOG_PATH]}"
  fi
  if [[ -n "${SYSPULSE_CFG[REPORT_PATH]:-}" ]]; then
    SYSPULSE_REPORTS_DIR="${SYSPULSE_CFG[REPORT_PATH]}"
  fi

  # Validate numeric thresholds; revert invalid values to defaults
  local -A defaults=(
    [CPU_THRESHOLD]=80
    [RAM_THRESHOLD]=85
    [DISK_THRESHOLD]=90
    [TOP_PROC_COUNT]=10
    [REFRESH_INTERVAL]=5
  )
  local k
  for k in CPU_THRESHOLD RAM_THRESHOLD DISK_THRESHOLD; do
    if ! syspulse_is_percent_1_100 "${SYSPULSE_CFG[$k]:-}"; then
      syspulse_warn "Invalid ${k}=${SYSPULSE_CFG[$k]:-}; resetting to ${defaults[$k]}."
      SYSPULSE_CFG["$k"]="${defaults[$k]}"
    fi
  done
  for k in TOP_PROC_COUNT REFRESH_INTERVAL; do
    if ! syspulse_is_positive_int "${SYSPULSE_CFG[$k]:-}"; then
      syspulse_warn "Invalid ${k}=${SYSPULSE_CFG[$k]:-}; resetting to ${defaults[$k]}."
      SYSPULSE_CFG["$k"]="${defaults[$k]}"
    fi
  done
}

syspulse_cfg_get() {
  local key="$1"
  echo "${SYSPULSE_CFG[$key]:-}"
}

# -----------------------------------------------------------------------------
# Safe error handling (no set -e in interactive mode)
# -----------------------------------------------------------------------------
syspulse_run() {
  local desc="$1"
  shift
  if "$@"; then
    return 0
  else
    local rc=$?
    syspulse_error "${desc} failed (exit ${rc})."
    syspulse_log "ERROR" "${desc} failed (exit ${rc})"
    return "${rc}"
  fi
}

# Ensure reports directory exists
syspulse_ensure_reports_dir() {
  mkdir -p "${SYSPULSE_REPORTS_DIR}" 2>/dev/null || {
    syspulse_warn "Cannot create reports directory: ${SYSPULSE_REPORTS_DIR}"
    return 1
  }
}
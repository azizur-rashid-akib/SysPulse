#!/usr/bin/env bash
# =============================================================================
# syspulse.sh - SysPulse Monitor (CSE 210 OS Lab)
# Main entry: menu-driven CLI, subcommands, trap cleanup
# Usage: ./syspulse.sh | ./syspulse.sh [flags|subcommand]
# =============================================================================

set -u

SYSPULSE_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export SYSPULSE_ROOT

# shellcheck source=lib/common.sh
source "${SYSPULSE_ROOT}/lib/common.sh"
# shellcheck source=modules/cpu_mem.sh
source "${SYSPULSE_ROOT}/modules/cpu_mem.sh"
# shellcheck source=modules/disk_io.sh
source "${SYSPULSE_ROOT}/modules/disk_io.sh"
# shellcheck source=modules/processes.sh
source "${SYSPULSE_ROOT}/modules/processes.sh"
# shellcheck source=modules/alerts_report.sh
source "${SYSPULSE_ROOT}/modules/alerts_report.sh"

SYSPULSE_WATCHING=0

_syspulse_cleanup() {
  SYSPULSE_WATCHING=0
  SYSPULSE_CPU_MEM_WATCH=0
  tput cnorm 2>/dev/null || true
  syspulse_log "INFO" "SysPulse exiting (${1:-EXIT})"
}

trap '_syspulse_cleanup EXIT' EXIT
trap '_syspulse_cleanup INT; exit 130' INT
trap '_syspulse_cleanup TERM; exit 143' TERM

syspulse_print_banner() {
  printf '%s' "${C_BOLD}${C_CYAN}"
  cat <<'BANNER'

  ____            ____        _          
 / ___| _   _ ___|  _ \ _   _| |___  ___ 
 \___ \| | | / __| |_) | | | | / __|/ _ \
  ___) | |_| \__ \  __/| |_| | \__ \  __/
 |____/ \__, |___/_|    \__,_|_|___/\___|
        |___/
  CSE 210 — Operating Systems Lab — System Monitoring Tool
BANNER
  printf '%s\n' "${C_RESET}"
}

syspulse_usage() {
  cat <<EOF
Usage: $(basename "$0") [OPTIONS] [subcommand ...]

Automation / cron flags (run after bootstrap; no menu):
  -h, --help              Show this help
  --snapshot              Quick full system snapshot (stdout)
  --audit                 Run system health audit (HEALTHY/WARNING/CRITICAL)
  --report [fmt]          Write diagnostic report (fmt: txt or md; default txt)
  --watch [seconds]       Live full-system watch (default: REFRESH_INTERVAL)

Global options:
  -c, --config FILE       Path to syspulse.conf
  -i, --interval SEC      Alias for --watch SEC (positive integer)

Interactive menu (no arguments): options 1–5 and 0 exit.

  1) CPU & Memory Monitor
  2) Disk & I/O Monitor
  3) Process Manager
  4) Health Audit, Alerts & Reports
  5) Quick full system snapshot
  0) Exit

Subcommands (legacy / scripting):
  status | cpu-mem | disk | processes | alerts | report | watch | deps | config | help

Examples:
  $(basename "$0")
  $(basename "$0") --audit
  $(basename "$0") --report md
  $(basename "$0") --watch 10
  $(basename "$0") --snapshot
  $(basename "$0") -c ./config/syspulse.conf --report txt
EOF
}

syspulse_bootstrap() {
  local config_override="${1:-}"
  if [[ -n "${config_override}" ]]; then
    SYSPULSE_CONFIG="${config_override}"
  fi
  syspulse_load_config
  if [[ "${SYSPULSE_LOG}" != /* ]]; then
    SYSPULSE_LOG="${SYSPULSE_ROOT}/${SYSPULSE_LOG}"
  fi
  if [[ "${SYSPULSE_REPORTS_DIR}" != /* ]]; then
    SYSPULSE_REPORTS_DIR="${SYSPULSE_ROOT}/${SYSPULSE_REPORTS_DIR}"
  fi
  syspulse_resolve_tools
  syspulse_cpu_mem_init
  syspulse_disk_io_init
  syspulse_processes_init
  syspulse_alerts_init
  syspulse_log "INFO" "SysPulse started (pid $$)"
}

syspulse_cmd_status() {
  syspulse_show_cpu_mem
  syspulse_show_disk_usage
}

syspulse_cmd_config() {
  syspulse_header "Configuration"
  local keys=(CPU_THRESHOLD RAM_THRESHOLD DISK_THRESHOLD TOP_PROC_COUNT REFRESH_INTERVAL)
  local k
  for k in "${keys[@]}"; do
    printf '  %-20s %s\n' "${k}" "$(syspulse_cfg_get "${k}")"
  done
  printf '  %-20s %s\n' "LOG_PATH" "${SYSPULSE_LOG}"
  printf '  %-20s %s\n' "REPORT_PATH" "${SYSPULSE_REPORTS_DIR}"
  printf '  %-20s %s\n' "CONFIG_FILE" "${SYSPULSE_CONFIG}"
}

syspulse_cmd_watch() {
  local interval="${1:-}"
  if [[ -z "${interval}" ]]; then
    interval="$(syspulse_cfg_get REFRESH_INTERVAL)"
  fi
  if ! syspulse_is_positive_int "${interval}"; then
    syspulse_error "Invalid interval: ${interval}"
    return 1
  fi

  SYSPULSE_WATCHING=1
  tput civis 2>/dev/null || true
  syspulse_info "Live watch every ${interval}s — press Ctrl+C to stop."

  while (( SYSPULSE_WATCHING )); do
    clear 2>/dev/null || printf '\033[2J\033[H'
    syspulse_print_banner
    syspulse_quick_full_snapshot
    printf '\n%sRefreshing in %ss (Ctrl+C to exit)%s\n' "${C_DIM}" "${interval}" "${C_RESET}"
    sleep "${interval}" || SYSPULSE_WATCHING=0
  done
}

syspulse_interactive_menu() {
  local choice=""
  while true; do
    syspulse_print_banner
    cat <<MENU

  1) CPU & Memory Monitor
  2) Disk & I/O Monitor
  3) Process Manager
  4) Health Audit, Alerts & Reports
  5) Quick full system snapshot
  0) Exit

MENU
    read -r -p "Select option [0-5]: " choice

    case "${choice}" in
      1)
        local dash_mode=""
        read -r -p "Mode [snapshot/watch] (default: snapshot): " dash_mode
        case "${dash_mode}" in
          watch|w|live)
            syspulse_prompt_positive_int "Refresh interval (seconds)" "$(syspulse_cfg_get REFRESH_INTERVAL)"
            cpu_mem_dashboard watch "${REPLY}"
            ;;
          *)
            cpu_mem_dashboard snapshot
            ;;
        esac
        ;;
      2) disk_io_menu ;;
      3) processes_menu ;;
      4) alerts_report_menu ;;
      5) syspulse_quick_full_snapshot ;;
      0|q|Q)
        syspulse_info "Goodbye."
        break
        ;;
      *)
        syspulse_warn "Invalid choice '${choice}'. Enter 0-5."
        ;;
    esac

    printf '\n'
    read -r -p "Press Enter to return to menu..." _ || true
  done
}

syspulse_dispatch() {
  local cmd="${1:-}"
  shift || true

  case "${cmd}" in
    ""|menu)
      syspulse_interactive_menu
      ;;
    status)
      syspulse_cmd_status
      ;;
    cpu-mem|cpumem)
      cpu_mem_dashboard snapshot
      ;;
    cpu-mem-watch)
      local cm_interval="${1:-}"
      [[ -z "${cm_interval}" ]] && cm_interval="$(syspulse_cfg_get REFRESH_INTERVAL)"
      cpu_mem_dashboard watch "${cm_interval}"
      ;;
    disk)
      if [[ -t 0 ]]; then
        disk_io_menu
      else
        check_disk_usage 0
        check_disk_io
      fi
      ;;
    processes|ps-top)
      if [[ -t 0 ]]; then
        processes_menu
      else
        list_top_processes cpu ""
      fi
      ;;
    alerts|audit)
      run_health_audit
      ;;
    report)
      generate_system_report "${1:-txt}"
      ;;
    watch)
      local interval=""
      if [[ "${1:-}" =~ ^[0-9]+$ ]]; then
        interval="$1"
      fi
      syspulse_cmd_watch "${interval}"
      ;;
    snapshot)
      syspulse_quick_full_snapshot
      ;;
    deps|dependencies)
      syspulse_print_dependency_status
      ;;
    config|show-config)
      syspulse_cmd_config
      ;;
    help)
      syspulse_usage
      ;;
    *)
      syspulse_error "Unknown subcommand: ${cmd}"
      syspulse_usage
      return 1
      ;;
  esac
}

# Run a single non-interactive CLI action (returns 0 on success)
syspulse_run_cli_action() {
  local action="$1"
  local arg="${2:-}"

  case "${action}" in
    snapshot)
      syspulse_quick_full_snapshot
      ;;
    audit)
      run_health_audit
      ;;
    report)
      generate_system_report "${arg:-txt}"
      ;;
    watch)
      local interval="${arg:-}"
      [[ -z "${interval}" ]] && interval="$(syspulse_cfg_get REFRESH_INTERVAL)"
      syspulse_cmd_watch "${interval}"
      ;;
    *)
      syspulse_error "Unknown action: ${action}"
      return 1
      ;;
  esac
}

main() {
  local config_file=""
  local cli_action=""
  local cli_arg=""
  local -a rest=()
  local arg
  local saw_help=0

  while [[ $# -gt 0 ]]; do
    arg="$1"
    case "${arg}" in
      -h|--help)
        saw_help=1
        shift
        ;;
      --snapshot)
        cli_action=snapshot
        shift
        ;;
      --audit)
        cli_action=audit
        shift
        ;;
      --report)
        cli_action=report
        shift
        if [[ $# -gt 0 && "${1:-}" =~ ^(txt|md|TXT|MD|text|markdown)$ ]]; then
          cli_arg="$(echo "$1" | tr '[:upper:]' '[:lower:]')"
          cli_arg="${cli_arg/text/txt}"
          cli_arg="${cli_arg/markdown/md}"
          shift
        else
          cli_arg=txt
        fi
        ;;
      --watch)
        cli_action=watch
        shift
        if [[ $# -gt 0 && "${1:-}" =~ ^[1-9][0-9]*$ ]]; then
          cli_arg="$1"
          shift
        fi
        ;;
      -c|--config)
        [[ $# -lt 2 ]] && { syspulse_error "Missing value for ${arg}"; return 1; }
        config_file="$2"
        shift 2
        ;;
      -i|--interval)
        [[ $# -lt 2 ]] && { syspulse_error "Missing value for ${arg}"; return 1; }
        if ! syspulse_is_positive_int "$2"; then
          syspulse_error "Interval must be a positive integer."
          return 1
        fi
        cli_action=watch
        cli_arg="$2"
        shift 2
        ;;
      --)
        shift
        rest+=("$@")
        break
        ;;
      -*)
        syspulse_error "Unknown option: ${arg}"
        syspulse_usage
        return 1
        ;;
      *)
        rest+=("${arg}")
        shift
        ;;
    esac
  done

  if (( saw_help == 1 )) && [[ -z "${cli_action}" && ${#rest[@]} -eq 0 ]]; then
    syspulse_usage
    return 0
  fi

  syspulse_bootstrap "${config_file}"

  if [[ -n "${cli_action}" ]]; then
    syspulse_run_cli_action "${cli_action}" "${cli_arg}"
    return $?
  fi

  if [[ ${#rest[@]} -eq 0 ]]; then
    syspulse_interactive_menu
  else
    syspulse_dispatch "${rest[@]}"
  fi
}

main "$@"
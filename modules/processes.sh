#!/usr/bin/env bash
# =============================================================================
# modules/processes.sh - Process listing, search, inspect, and signal control
# Sources lib/common.sh when not already loaded via syspulse.sh.
# =============================================================================

if [[ -z "${SYSPULSE_COMMON_LOADED:-}" ]]; then
  _PROC_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
  # shellcheck source=../lib/common.sh
  source "${_PROC_ROOT}/lib/common.sh"
  unset _PROC_ROOT
fi
set -u

syspulse_processes_init() {
  :
}

# ------------------------------------------------------------------------------
# Validation helpers
# ------------------------------------------------------------------------------

_procs_confirm_yn() {
  local prompt="$1"
  local default="${2:-n}"
  local answer=""
  while true; do
    read -r -p "${prompt} [y/N]: " answer
    answer="${answer:-$default}"
    case "${answer}" in
      y|Y|yes|Yes) return 0 ;;
      n|N|no|No|'') return 1 ;;
      *) syspulse_warn "Enter y or n." ;;
    esac
  done
}

_procs_validate_pid() {
  local pid="${1:-}"
  if ! syspulse_is_positive_int "${pid}"; then
    syspulse_error "PID must be a positive integer."
    return 1
  fi
  if kill -0 "${pid}" 2>/dev/null; then
    return 0
  fi
  if [[ -d "/proc/${pid}" ]]; then
    return 0
  fi
  syspulse_warn "PID ${pid} does not exist or is not visible to this user."
  return 1
}

_procs_is_protected_pid() {
  local pid="${1:-}"
  local protected=(1 $$ ${PPID:-0} ${BASHPID:-$$})
  local p
  for p in "${protected[@]}"; do
    [[ -n "${p}" && "${p}" -eq "${pid}" ]] && return 0
  done
  return 1
}

_procs_require_ps() {
  if [[ "${SYSPULSE_HAVE_PS:-0}" -ne 1 ]] && ! command -v ps &>/dev/null; then
    syspulse_error "'ps' is not available."
    return 1
  fi
  return 0
}

_procs_resolve_limit() {
  local limit="${1:-}"
  if [[ -z "${limit}" ]]; then
    limit="$(syspulse_cfg_get TOP_PROC_COUNT)"
  fi
  if ! syspulse_is_positive_int "${limit}"; then
    syspulse_warn "Invalid limit '${limit}'; using 10."
    limit=10
  fi
  echo "${limit}"
}

# ------------------------------------------------------------------------------
# list_top_processes sort_by limit
#   sort_by: cpu | mem
# ------------------------------------------------------------------------------
list_top_processes() {
  local sort_by="${1:-cpu}"
  local limit
  limit="$(_procs_resolve_limit "${2:-}")"

  _procs_require_ps || return 1

  local sort_key="" title=""
  case "${sort_by}" in
    cpu|CPU|CPU%|%cpu)
      sort_key="-%cpu"
      title="Top ${limit} processes by CPU"
      ;;
    mem|memory|MEM|MEM%|%mem)
      sort_key="-%mem"
      title="Top ${limit} processes by Memory"
      ;;
    *)
      syspulse_error "sort_by must be 'cpu' or 'mem' (got '${sort_by}')."
      return 1
      ;;
  esac

  syspulse_header "${title}"
  printf '  %6s %-10s %6s %6s %10s %8s  %s\n' "PID" "USER" "%CPU" "%MEM" "ELAPSED" "TIME" "COMMAND"
  printf '  %6s %-10s %6s %6s %10s %8s  %s\n' "------" "----------" "------" "------" "----------" "--------" "-------"

  local ps_out=""
  ps_out="$(ps -eo pid=,user=,%cpu=,%mem=,etime=,time=,comm= --sort="${sort_key}" 2>/dev/null | head -n "${limit}")"

  if [[ -z "${ps_out}" ]]; then
    # Fallback without elapse fields on busybox ps
    ps_out="$(ps -eo pid,user,%cpu,%mem,comm --sort="${sort_key}" 2>/dev/null | tail -n +2 | head -n "${limit}")"
    if [[ -z "${ps_out}" ]]; then
      syspulse_warn "ps returned no process data."
      return 1
    fi
    while IFS= read -r line; do
      [[ -z "${line}" ]] && continue
      printf '  %s\n' "${line}"
    done <<< "${ps_out}"
  else
    while IFS= read -r line; do
      [[ -z "${line}" ]] && continue
      local pid user cpu mem etime time comm
      read -r pid user cpu mem etime time comm <<< "${line}"
      printf '  %6s %-10s %6s %6s %10s %8s  %s\n' \
        "${pid}" "${user}" "${cpu}" "${mem}" "${etime}" "${time}" "${comm}"
    done <<< "${ps_out}"
  fi

  log_info "Listed top ${limit} processes sorted by ${sort_by}"
  return 0
}

# ------------------------------------------------------------------------------
# search_processes pattern — fixed-string match, exclude matcher itself
# ------------------------------------------------------------------------------
search_processes() {
  local pattern="${1:-}"
  if [[ -z "${pattern}" ]]; then
    syspulse_error "Search pattern cannot be empty."
    return 1
  fi

  _procs_require_ps || return 1

  syspulse_header "Process Search"
  printf '  Pattern: %s\n\n' "${pattern}"
  printf '  %6s %-10s %6s %6s %10s  %s\n' "PID" "USER" "%CPU" "%MEM" "ELAPSED" "COMMAND"
  printf '  %6s %-10s %6s %6s %10s  %s\n' "------" "----------" "------" "------" "----------" "-------"

  local count=0
  local my_pid="$$"
  local line pid user cpu mem etime args

  while IFS= read -r line; do
    [[ -z "${line}" ]] && continue
    pid="$(awk '{print $1}' <<< "${line}")"
    [[ -z "${pid}" ]] && continue
    [[ "${pid}" == "${my_pid}" ]] && continue
    [[ "${line}" == *"grep -F -- ${pattern}"* ]] && continue
    awk '{ printf "  %6s %-10s %6s %6s %10s  ", $1, $2, $3, $4, $5; $1=$2=$3=$4=$5=""; sub(/^ +/,""); print }' <<< "${line}"
    count=$((count + 1))
  done < <(
    ps -eo pid=,user=,%cpu=,%mem=,etime=,args= --no-headers 2>/dev/null \
      | grep -F -- "${pattern}" 2>/dev/null \
      | awk -v me="${my_pid}" '$1 != me {print}' \
      | head -n 100
  )

  if (( count == 0 )); then
    while IFS= read -r line; do
      [[ -z "${line}" ]] && continue
      printf '  %s\n' "${line}"
      count=$((count + 1))
    done < <(
      ps -eo pid,user,%cpu,%mem,comm --no-headers 2>/dev/null \
        | grep -F -- "${pattern}" 2>/dev/null \
        | grep -v grep 2>/dev/null \
        | head -n 50
    )
  fi

  if (( count == 0 )); then
    syspulse_info "No processes matched pattern '${pattern}'."
  else
    log_info "Process search '${pattern}' returned ${count} match(es)"
  fi
  return 0
}

# ------------------------------------------------------------------------------
# inspect_process pid
# ------------------------------------------------------------------------------
_inspect_read_cmdline() {
  local pid="$1"
  local f="/proc/${pid}/cmdline"
  if [[ ! -r "${f}" ]]; then
    echo "(cmdline not readable)"
    return 1
  fi
  local raw content
  raw="$(tr '\0' ' ' < "${f}" 2>/dev/null)"
  content="$(echo "${raw}" | sed 's/[[:space:]]*$//')"
  [[ -z "${content}" ]] && content="(empty cmdline / kernel thread)"
  echo "${content}"
}

inspect_process() {
  local pid="${1:-}"
  if ! syspulse_is_positive_int "${pid}"; then
    syspulse_error "PID must be a positive integer."
    return 1
  fi

  syspulse_header "Inspect Process ${pid}"

  if ! _procs_validate_pid "${pid}"; then
    return 1
  fi

  if _procs_require_ps; then
    printf '%s\n' "--- ps summary ---"
    ps -p "${pid}" -o pid=,ppid=,user=,%cpu=,%mem=,etime=,stat=,comm= 2>/dev/null \
      | sed 's/^/  /' || ps -p "${pid}" -f 2>/dev/null | sed 's/^/  /' || syspulse_warn "ps could not read PID ${pid}."
  fi

  local status_file="/proc/${pid}/status"
  if [[ -r "${status_file}" ]]; then
    printf '\n%s\n' "--- /proc/${pid}/status (selected) ---"
    grep -E '^(Name|State|Pid|PPid|Uid|Gid|VmRSS|VmSize|Threads):' "${status_file}" 2>/dev/null | sed 's/^/  /' \
      || syspulse_warn "Could not parse ${status_file}."
  else
    syspulse_warn "Cannot read ${status_file} (permission denied or process exited)."
  fi

  printf '\n%s\n' "--- Command line ---"
  printf '  %s\n' "$(_inspect_read_cmdline "${pid}")"

  log_info "Inspected process PID ${pid}"
  return 0
}

# ------------------------------------------------------------------------------
# manage_process_signal pid signal_choice [allow_protected]
#   signal_choice: TERM|15|KILL|9|SIGTERM|SIGKILL
# ------------------------------------------------------------------------------
manage_process_signal() {
  local pid="${1:-}"
  local signal_choice="${2:-TERM}"
  local allow_protected="${3:-0}"

  if ! syspulse_is_positive_int "${pid}"; then
    syspulse_error "PID must be a positive integer."
    return 1
  fi

  if ! _procs_validate_pid "${pid}"; then
    return 1
  fi

  if _procs_is_protected_pid "${pid}"; then
    if [[ "${allow_protected}" != "1" ]]; then
      syspulse_error "PID ${pid} is protected (init, this shell, or parent). Operation refused."
      log_alert WARN "Blocked signal to protected PID ${pid}"
      if _procs_confirm_yn "Override protection and continue anyway?" "n"; then
        allow_protected=1
        log_alert WARN "User overrode protection for PID ${pid}"
      else
        return 1
      fi
    fi
  fi

  local sig_num="" sig_name=""
  case "${signal_choice}" in
    TERM|term|SIGTERM|sigterm|15)
      sig_num=15
      sig_name="SIGTERM"
      ;;
    KILL|kill|SIGKILL|sigkill|9)
      sig_num=9
      sig_name="SIGKILL"
      ;;
    *)
      syspulse_error "Unknown signal '${signal_choice}'. Use TERM/15 or KILL/9."
      return 1
      ;;
  esac

  if (( sig_num == 9 )); then
    syspulse_warn "SIGKILL cannot be caught; process will not shut down gracefully."
    if ! _procs_confirm_yn "Confirm SIGKILL to PID ${pid}?" "n"; then
      syspulse_info "Cancelled."
      return 1
    fi
  else
    if ! _procs_confirm_yn "Send SIGTERM to PID ${pid}?" "n"; then
      syspulse_info "Cancelled."
      return 1
    fi
  fi

  local comm=""
  comm="$(ps -p "${pid}" -o comm= 2>/dev/null || echo unknown)"

  if ! kill "-${sig_num}" "${pid}" 2>/dev/null; then
    syspulse_error "kill -${sig_num} ${pid} failed (permission denied or process gone)."
    log_alert WARN "Signal ${sig_name} to PID ${pid} (${comm}) failed"
    return 1
  fi

  if (( sig_num == 9 )); then
    log_alert CRITICAL "Sent ${sig_name} to PID ${pid} (${comm})"
  else
    log_info "Sent ${sig_name} to PID ${pid} (${comm})"
  fi

  sleep 1
  if kill -0 "${pid}" 2>/dev/null; then
    if (( sig_num == 15 )); then
      syspulse_warn "PID ${pid} still running after SIGTERM."
      if _procs_confirm_yn "Send SIGKILL to PID ${pid}?" "n"; then
        manage_process_signal "${pid}" KILL "${allow_protected}"
      fi
    else
      syspulse_warn "PID ${pid} still visible (zombie or new process with same pid)."
    fi
  else
    syspulse_ok "PID ${pid} is no longer running."
  fi
  return 0
}

# ------------------------------------------------------------------------------
# processes_menu — interactive sub-menu
# ------------------------------------------------------------------------------
processes_menu() {
  local choice=""
  while true; do
    syspulse_header "Process Manager"
    cat <<SUBMENU

  1) Top CPU processes
  2) Top memory processes
  3) Search by name/command
  4) Inspect process by PID
  5) Send signal to process
  0) Back to main menu

SUBMENU
    read -r -p "Select option [0-5]: " choice

    case "${choice}" in
      1)
        local lim=""
        read -r -p "Limit [default $(syspulse_cfg_get TOP_PROC_COUNT)]: " lim
        list_top_processes cpu "${lim}"
        ;;
      2)
        local lim2=""
        read -r -p "Limit [default $(syspulse_cfg_get TOP_PROC_COUNT)]: " lim2
        list_top_processes mem "${lim2}"
        ;;
      3)
        local pat=""
        read -r -p "Search pattern: " pat
        search_processes "${pat}"
        ;;
      4)
        local ipid=""
        read -r -p "PID to inspect: " ipid
        inspect_process "${ipid}"
        ;;
      5)
        local spid sig=""
        read -r -p "Target PID: " spid
        printf '  Signals: 1) SIGTERM (15)  2) SIGKILL (9)\n'
        read -r -p "Signal choice [1]: " sig
        case "${sig}" in
          2|9|KILL|kill) manage_process_signal "${spid}" KILL ;;
          *) manage_process_signal "${spid}" TERM ;;
        esac
        ;;
      0|b|B|q|Q)
        syspulse_info "Leaving Process Manager."
        break
        ;;
      *)
        syspulse_warn "Invalid choice '${choice}'. Enter 0-5."
        ;;
    esac

    if [[ "${choice}" =~ ^[1-5]$ ]]; then
      printf '\n'
      read -r -p "Press Enter to continue..." _ || true
    fi
  done
}

# Legacy wrapper for status / reports / global watch
syspulse_show_top_processes() {
  local n
  n="$(syspulse_cfg_get TOP_PROC_COUNT)"
  list_top_processes cpu "${n}"
  printf '\n'
  list_top_processes mem "${n}"
}
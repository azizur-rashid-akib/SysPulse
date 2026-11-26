#!/usr/bin/env bash
# =============================================================================
# modules/alerts_report.sh - Health audit, reports, logs, threshold configuration
# Sources lib/common.sh and relies on cpu_mem, disk_io, processes modules.
# =============================================================================

if [[ -z "${SYSPULSE_COMMON_LOADED:-}" ]]; then
  _ALERTS_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
  # shellcheck source=../lib/common.sh
  source "${_ALERTS_ROOT}/lib/common.sh"
  source "${_ALERTS_ROOT}/modules/cpu_mem.sh"
  source "${_ALERTS_ROOT}/modules/disk_io.sh"
  source "${_ALERTS_ROOT}/modules/processes.sh"
  unset _ALERTS_ROOT
fi
set -u

syspulse_alerts_init() {
  :
}

# ------------------------------------------------------------------------------
# Shared metric collection (legacy + reports)
# ------------------------------------------------------------------------------
syspulse_collect_metrics() {
  calculate_cpu_usage 300 >/dev/null
  get_memory_info || true
  SYSPULSE_METRIC_CPU="${SYSPULSE_CPU_PCT:-0}"
  SYSPULSE_METRIC_MEM="${SYSPULSE_MEM_PCT:-0}"
  SYSPULSE_METRIC_SWAP="${SYSPULSE_SWAP_PCT:-0}"
}

_health_load_over_limit() {
  local load1="${1:-0}"
  local cores="${2:-1}"
  awk -v l="${load1}" -v c="${cores}" 'BEGIN {
    if (l+0 > c*2) { print "CRITICAL"; exit }
    if (l+0 > c) { print "WARNING"; exit }
    print "OK"
  }'
}

# ------------------------------------------------------------------------------
# run_health_audit — overall HEALTHY | WARNING | CRITICAL
# ------------------------------------------------------------------------------
run_health_audit() {
  syspulse_header "System Health Audit"

  local cpu_th ram_th disk_th warn_cpu warn_ram warn_disk
  cpu_th="$(syspulse_cfg_get CPU_THRESHOLD)"
  ram_th="$(syspulse_cfg_get RAM_THRESHOLD)"
  disk_th="$(syspulse_cfg_get DISK_THRESHOLD)"
  warn_cpu=$(( cpu_th > 15 ? cpu_th - 10 : cpu_th ))
  warn_ram=$(( ram_th > 15 ? ram_th - 10 : ram_th ))
  warn_disk=$(( disk_th > 15 ? disk_th - 10 : disk_th ))

  syspulse_collect_metrics

  local crit=0 warn=0 severity="" issues=()

  # CPU
  if (( SYSPULSE_METRIC_CPU >= cpu_th )); then
    issues+=("CRITICAL: CPU ${SYSPULSE_METRIC_CPU}% >= ${cpu_th}%")
    log_alert CRITICAL "Health audit: CPU ${SYSPULSE_METRIC_CPU}% >= threshold ${cpu_th}%"
    crit=$((crit + 1))
  elif (( SYSPULSE_METRIC_CPU >= warn_cpu )); then
    issues+=("WARNING: CPU ${SYSPULSE_METRIC_CPU}% approaching ${cpu_th}%")
    log_alert WARN "Health audit: CPU ${SYSPULSE_METRIC_CPU}% elevated"
    warn=$((warn + 1))
  fi

  # RAM
  if (( SYSPULSE_METRIC_MEM >= ram_th )); then
    issues+=("CRITICAL: RAM ${SYSPULSE_METRIC_MEM}% >= ${ram_th}%")
    log_alert CRITICAL "Health audit: RAM ${SYSPULSE_METRIC_MEM}% >= threshold ${ram_th}%"
    crit=$((crit + 1))
  elif (( SYSPULSE_METRIC_MEM >= warn_ram )); then
    issues+=("WARNING: RAM ${SYSPULSE_METRIC_MEM}% approaching ${ram_th}%")
    log_alert WARN "Health audit: RAM ${SYSPULSE_METRIC_MEM}% elevated"
    warn=$((warn + 1))
  fi

  # Swap (same thresholds as RAM)
  if (( SYSPULSE_METRIC_SWAP >= ram_th )); then
    issues+=("CRITICAL: Swap ${SYSPULSE_METRIC_SWAP}% >= ${ram_th}%")
    log_alert CRITICAL "Health audit: Swap ${SYSPULSE_METRIC_SWAP}% >= threshold ${ram_th}%"
    crit=$((crit + 1))
  elif (( SYSPULSE_METRIC_SWAP >= warn_ram )); then
    issues+=("WARNING: Swap ${SYSPULSE_METRIC_SWAP}% elevated")
    log_alert WARN "Health audit: Swap ${SYSPULSE_METRIC_SWAP}% approaching ${ram_th}%"
    warn=$((warn + 1))
  fi

  # Load average (1m vs CPU cores heuristic)
  local cores load_lvl
  cores="$(nproc 2>/dev/null || echo 1)"
  [[ -z "${cores}" || ! "${cores}" =~ ^[0-9]+$ ]] && cores=1
  load_lvl="$(_health_load_over_limit "${SYSPULSE_LOAD_1:-0}" "${cores}")"
  case "${load_lvl}" in
    CRITICAL)
      issues+=("CRITICAL: Load ${SYSPULSE_LOAD_1} (1m) > 2× CPU cores (${cores})")
      log_alert CRITICAL "Health audit: load average ${SYSPULSE_LOAD_1} critical for ${cores} cores"
      crit=$((crit + 1))
      ;;
    WARNING)
      issues+=("WARNING: Load ${SYSPULSE_LOAD_1} (1m) > CPU cores (${cores})")
      log_alert WARN "Health audit: load average ${SYSPULSE_LOAD_1} elevated"
      warn=$((warn + 1))
      ;;
  esac

  # Disk mounts
  if [[ "${SYSPULSE_HAVE_DF:-0}" -eq 1 ]]; then
    local line pct mount use_num
    while IFS= read -r line; do
      [[ -z "${line}" ]] && continue
      pct="$(awk '{print $5}' <<< "${line}" | tr -d '%')"
      mount="$(awk '{for(i=6;i<=NF;i++) printf $i (i<NF?" ":""); print ""}' <<< "${line}")"
      use_num="${pct:-0}"
      syspulse_is_nonneg_int "${use_num}" || continue
      if (( use_num >= disk_th )); then
        issues+=("CRITICAL: Disk ${mount} at ${use_num}%")
        log_alert CRITICAL "Health audit: disk ${mount} ${use_num}% >= ${disk_th}%"
        crit=$((crit + 1))
      elif (( use_num >= warn_disk )); then
        issues+=("WARNING: Disk ${mount} at ${use_num}%")
        log_alert WARN "Health audit: disk ${mount} ${use_num}% elevated"
        warn=$((warn + 1))
      fi
    done < <(df -hP -x tmpfs -x devtmpfs -x overlay -x squashfs 2>/dev/null | tail -n +2)
  else
    issues+=("WARNING: df unavailable; disk audit skipped")
    warn=$((warn + 1))
  fi

  if (( crit > 0 )); then
    severity="CRITICAL"
  elif (( warn > 0 )); then
    severity="WARNING"
  else
    severity="HEALTHY"
  fi

  printf '\n  %sOverall status:%s ' "${C_BOLD}" "${C_RESET}"
  case "${severity}" in
    HEALTHY) printf '%s%s%s\n' "${C_GREEN}" "${severity}" "${C_RESET}" ;;
    WARNING) printf '%s%s%s\n' "${C_YELLOW}" "${severity}" "${C_RESET}" ;;
    *) printf '%s%s%s\n' "${C_RED}" "${severity}" "${C_RESET}" ;;
  esac

  printf '\n  Metrics:\n'
  printf '    CPU:  %s%%  RAM: %s%%  Swap: %s%%  Load (1m/5m/15m): %s / %s / %s\n' \
    "${SYSPULSE_METRIC_CPU}" "${SYSPULSE_METRIC_MEM}" "${SYSPULSE_METRIC_SWAP}" \
    "${SYSPULSE_LOAD_1:-?}" "${SYSPULSE_LOAD_5:-?}" "${SYSPULSE_LOAD_15:-?}"

  if ((${#issues[@]} > 0)); then
    printf '\n  Findings:\n'
    local item
    for item in "${issues[@]}"; do
      printf '    - %s\n' "${item}"
    done
  else
    syspulse_ok "All monitored metrics within configured limits."
  fi

  log_info "Health audit completed: ${severity} (crit=${crit}, warn=${warn})"
  HEALTH_AUDIT_STATUS="${severity}"
  return 0
}

# ------------------------------------------------------------------------------
# configure_thresholds — validated, backup + atomic write
# ------------------------------------------------------------------------------
configure_thresholds() {
  syspulse_header "Configure Alert Thresholds"

  local cpu ram disk topn
  cpu="$(syspulse_cfg_get CPU_THRESHOLD)"
  ram="$(syspulse_cfg_get RAM_THRESHOLD)"
  disk="$(syspulse_cfg_get DISK_THRESHOLD)"
  topn="$(syspulse_cfg_get TOP_PROC_COUNT)"

  printf '  Current values (from %s):\n' "${SYSPULSE_CONFIG}"
  printf '    CPU_THRESHOLD=%s\n    RAM_THRESHOLD=%s\n    DISK_THRESHOLD=%s\n    TOP_PROC_COUNT=%s\n\n' \
    "${cpu}" "${ram}" "${disk}" "${topn}"

  local new_cpu new_ram new_disk new_top input
  syspulse_prompt_percent "CPU threshold" "${cpu}"
  new_cpu="${REPLY}"
  syspulse_prompt_percent "RAM threshold" "${ram}"
  new_ram="${REPLY}"
  syspulse_prompt_percent "Disk threshold" "${disk}"
  new_disk="${REPLY}"
  syspulse_prompt_positive_int "Top process count" "${topn}"
  new_top="${REPLY}"

  if ! syspulse_is_percent_1_100 "${new_cpu}" || ! syspulse_is_percent_1_100 "${new_ram}" || \
     ! syspulse_is_percent_1_100 "${new_disk}" || ! syspulse_is_positive_int "${new_top}"; then
    syspulse_error "Validation failed; config was not modified."
    return 1
  fi

  read -r -p "Apply changes? [y/N]: " input
  case "${input}" in
    y|Y|yes) ;;
    *) syspulse_info "Cancelled."; return 0 ;;
  esac

  if [[ ! -f "${SYSPULSE_CONFIG}" ]]; then
    syspulse_error "Config file missing: ${SYSPULSE_CONFIG}"
    return 1
  fi

  local tmp backup ts
  tmp="$(mktemp "${SYSPULSE_CONFIG}.XXXXXX" 2>/dev/null || echo "${SYSPULSE_CONFIG}.tmp.$$")"
  ts="$(date '+%Y%m%d_%H%M%S' 2>/dev/null || echo backup)"
  backup="${SYSPULSE_CONFIG}.bak.${ts}"

  _configure_cleanup_tmp() {
    [[ -f "${tmp}" ]] && rm -f "${tmp}"
  }
  trap '_configure_cleanup_tmp' RETURN

  if ! cp -p "${SYSPULSE_CONFIG}" "${backup}" 2>/dev/null; then
    syspulse_error "Could not create backup ${backup}"
    return 1
  fi

  : > "${tmp}"
  local line key
  while IFS= read -r line || [[ -n "${line}" ]]; do
    if [[ "${line}" =~ ^([A-Za-z_][A-Za-z0-9_]*)= ]]; then
      key="${BASH_REMATCH[1]}"
      case "${key}" in
        CPU_THRESHOLD) printf 'CPU_THRESHOLD=%s\n' "${new_cpu}" >> "${tmp}"; continue ;;
        RAM_THRESHOLD) printf 'RAM_THRESHOLD=%s\n' "${new_ram}" >> "${tmp}"; continue ;;
        DISK_THRESHOLD) printf 'DISK_THRESHOLD=%s\n' "${new_disk}" >> "${tmp}"; continue ;;
        TOP_PROC_COUNT) printf 'TOP_PROC_COUNT=%s\n' "${new_top}" >> "${tmp}"; continue ;;
      esac
    fi
    printf '%s\n' "${line}" >> "${tmp}"
  done < "${SYSPULSE_CONFIG}"

  if ! mv "${tmp}" "${SYSPULSE_CONFIG}"; then
    syspulse_error "Atomic update failed; backup kept at ${backup}"
    return 1
  fi
  trap - RETURN

  syspulse_load_config
  log_info "Thresholds updated (backup: ${backup})"
  syspulse_ok "Configuration saved: ${SYSPULSE_CONFIG}"
  return 0
}

# ------------------------------------------------------------------------------
# Report helpers
# ------------------------------------------------------------------------------
_report_os_block() {
  local host kernel os uptime
  host="$(hostname 2>/dev/null || echo unknown)"
  kernel="$(uname -sr 2>/dev/null || echo unknown)"
  os="$(grep -E '^PRETTY_NAME=' /etc/os-release 2>/dev/null | cut -d= -f2- | tr -d '\"' || uname -o 2>/dev/null || echo unknown)"
  uptime="$(uptime -p 2>/dev/null || uptime 2>/dev/null || echo unknown)"
  printf 'Hostname: %s\nKernel: %s\nOS: %s\nUptime: %s\nGenerated: %s\n' \
    "${host}" "${kernel}" "${os}" "${uptime}" "$(date -R 2>/dev/null || date)"
}

_report_disk_table() {
  local disk_th
  disk_th="$(syspulse_cfg_get DISK_THRESHOLD)"
  printf 'Disk threshold: %s%%\n\n' "${disk_th}"
  df -hP -x tmpfs -x devtmpfs -x overlay -x squashfs 2>/dev/null | while IFS= read -r line; do
    [[ "${line}" =~ ^Filesystem ]] && { printf '%s\n' "${line}  Status"; continue; }
    [[ -z "${line}" ]] && continue
    local pct status mount
    pct="$(awk '{print $5}' <<< "${line}" | tr -d '%')"
    mount="$(awk '{for(i=6;i<=NF;i++) printf $i (i<NF?" ":""); print ""}' <<< "${line}")"
    status="OK"
    syspulse_is_nonneg_int "${pct}" && (( pct >= disk_th )) && status="OVER"
    syspulse_is_nonneg_int "${pct}" && (( pct < disk_th && pct >= disk_th - 10 )) && status="WARN"
    printf '%s  %s (%s)\n' "${line}" "${status}" "${mount}"
  done
}

_report_recent_alerts() {
  local n="${1:-30}"
  if [[ ! -f "${SYSPULSE_LOG}" ]]; then
    printf '(no log file at %s)\n' "${SYSPULSE_LOG}"
    return 0
  fi
  if [[ ! -s "${SYSPULSE_LOG}" ]]; then
    printf '(log file is empty)\n'
    return 0
  fi
  grep -E '\[(ALERT|WARN|ERROR)\]' "${SYSPULSE_LOG}" 2>/dev/null | tail -n "${n}" || \
    tail -n "${n}" "${SYSPULSE_LOG}" 2>/dev/null || printf '(unable to read log)\n'
}

# generate_system_report format: txt | md
generate_system_report() {
  local format="${1:-txt}"
  format="$(echo "${format}" | tr '[:upper:]' '[:lower:]')"
  case "${format}" in
    txt|text) format=txt ;;
    md|markdown) format=md ;;
    *)
      syspulse_error "Report format must be txt or md (got '${1}')."
      return 1
      ;;
  esac

  syspulse_ensure_reports_dir || return 1
  syspulse_collect_metrics

  local ts file
  ts="$(date '+%Y%m%d_%H%M%S' 2>/dev/null || echo report)"
  file="${SYSPULSE_REPORTS_DIR}/syspulse_report_${ts}.${format}"

  local top_cpu top_mem alerts
  top_cpu="$(ps -eo pid,user,comm,%cpu,%mem --sort=-%cpu 2>/dev/null | head -n 6)"
  top_mem="$(ps -eo pid,user,comm,%cpu,%mem --sort=-%mem 2>/dev/null | head -n 6)"
  alerts="$(_report_recent_alerts 40)"

  if [[ "${format}" == md ]]; then
    {
      echo "# SysPulse System Diagnostic Report"
      echo ""
      echo "## Host & environment"
      echo '```'
      _report_os_block
      echo '```'
      echo ""
      echo "## Thresholds"
      echo "- CPU: $(syspulse_cfg_get CPU_THRESHOLD)%"
      echo "- RAM: $(syspulse_cfg_get RAM_THRESHOLD)%"
      echo "- Disk: $(syspulse_cfg_get DISK_THRESHOLD)%"
      echo ""
      echo "## CPU & memory"
      echo "| Metric | Value |"
      echo "|--------|-------|"
      echo "| CPU usage | ${SYSPULSE_METRIC_CPU}% |"
      echo "| RAM usage | ${SYSPULSE_METRIC_MEM}% |"
      echo "| Swap usage | ${SYSPULSE_METRIC_SWAP}% |"
      echo "| Load (1m / 5m / 15m) | ${SYSPULSE_LOAD_1:-?} / ${SYSPULSE_LOAD_5:-?} / ${SYSPULSE_LOAD_15:-?} |"
      echo "| RAM total (KiB) | ${SYSPULSE_MEM_TOTAL_KB:-n/a} |"
      echo "| RAM used (KiB) | ${SYSPULSE_MEM_USED_KB:-n/a} |"
      echo "| RAM available (KiB) | ${SYSPULSE_MEM_AVAIL_KB:-n/a} |"
      echo ""
      echo "## Disk usage"
      echo '```'
      _report_disk_table
      echo '```'
      echo ""
      echo "## Top 5 CPU processes"
      echo '```'
      echo "${top_cpu:-n/a}"
      echo '```'
      echo ""
      echo "## Top 5 memory processes"
      echo '```'
      echo "${top_mem:-n/a}"
      echo '```'
      echo ""
      echo "## Recent alerts (log)"
      echo '```'
      echo "${alerts}"
      echo '```'
    } > "${file}"
  else
    {
      echo "SysPulse System Diagnostic Report"
      echo "=================================="
      echo ""
      _report_os_block
      echo ""
      echo "Thresholds: CPU=$(syspulse_cfg_get CPU_THRESHOLD)% RAM=$(syspulse_cfg_get RAM_THRESHOLD)% Disk=$(syspulse_cfg_get DISK_THRESHOLD)%"
      echo ""
      echo "CPU & Memory"
      echo "  CPU usage:      ${SYSPULSE_METRIC_CPU}%"
      echo "  RAM usage:      ${SYSPULSE_METRIC_MEM}%"
      echo "  Swap usage:     ${SYSPULSE_METRIC_SWAP}%"
      echo "  Load averages:  1m=${SYSPULSE_LOAD_1:-?}  5m=${SYSPULSE_LOAD_5:-?}  15m=${SYSPULSE_LOAD_15:-?}"
      echo "  RAM total KiB:  ${SYSPULSE_MEM_TOTAL_KB:-n/a}"
      echo "  RAM used KiB:   ${SYSPULSE_MEM_USED_KB:-n/a}"
      echo "  RAM avail KiB:  ${SYSPULSE_MEM_AVAIL_KB:-n/a}"
      echo ""
      echo "Disk usage"
      _report_disk_table
      echo ""
      echo "Top 5 CPU processes"
      echo "${top_cpu:-n/a}"
      echo ""
      echo "Top 5 memory processes"
      echo "${top_mem:-n/a}"
      echo ""
      echo "Recent alerts (from ${SYSPULSE_LOG})"
      echo "${alerts}"
    } > "${file}"
  fi

  if [[ ! -f "${file}" ]]; then
    syspulse_error "Report file was not created."
    return 1
  fi

  syspulse_ok "Report saved: ${file}"
  log_info "Diagnostic report written: ${file}"
  GENERATED_REPORT_PATH="${file}"
  return 0
}

# ------------------------------------------------------------------------------
# view_or_clear_logs [view|clear|archive] [lines]
# ------------------------------------------------------------------------------
view_or_clear_logs() {
  local action="${1:-view}"
  local lines="${2:-50}"

  if ! syspulse_is_positive_int "${lines}"; then
    syspulse_warn "Invalid line count '${lines}'; using 50."
    lines=50
  fi
  (( lines > 5000 )) && lines=5000

  _syspulse_ensure_log_dir

  if [[ ! -f "${SYSPULSE_LOG}" ]]; then
    syspulse_info "No log file yet at ${SYSPULSE_LOG}"
    return 0
  fi

  case "${action}" in
    view|show)
      syspulse_header "Recent log entries (last ${lines})"
      if [[ ! -s "${SYSPULSE_LOG}" ]]; then
        syspulse_info "Log file is empty."
        return 0
      fi
      tail -n "${lines}" "${SYSPULSE_LOG}" | sed 's/^/  /'
      return 0
      ;;
    clear|truncate)
      local confirm=""
      read -r -p "Clear ${SYSPULSE_LOG}? This cannot be undone. [y/N]: " confirm
      case "${confirm}" in
        y|Y) ;;
        *) syspulse_info "Cancelled."; return 0 ;;
      esac
      : > "${SYSPULSE_LOG}"
      log_info "Log file cleared: ${SYSPULSE_LOG}"
      syspulse_ok "Log cleared."
      return 0
      ;;
    archive)
      local confirm_a=""
      read -r -p "Archive log to logs/ and start fresh? [y/N]: " confirm_a
      case "${confirm_a}" in
        y|Y) ;;
        *) syspulse_info "Cancelled."; return 0 ;;
      esac
      local arch ts
      ts="$(date '+%Y%m%d_%H%M%S' 2>/dev/null || echo arch)"
      arch="$(dirname "${SYSPULSE_LOG}")/syspulse_${ts}.log"
      cp -p "${SYSPULSE_LOG}" "${arch}" 2>/dev/null || {
        syspulse_error "Archive failed."
        return 1
      }
      : > "${SYSPULSE_LOG}"
      log_info "Log archived to ${arch}"
      syspulse_ok "Archived: ${arch}"
      return 0
      ;;
    *)
      syspulse_error "Unknown action '${action}' (view, clear, archive)."
      return 1
      ;;
  esac
}

# ------------------------------------------------------------------------------
# alerts_report_menu
# ------------------------------------------------------------------------------
alerts_report_menu() {
  local choice=""
  while true; do
    syspulse_header "Health Audit, Alerts & Reports"
    cat <<SUBMENU

  1) System health audit
  2) Generate diagnostic report (TXT / MD)
  3) View / manage alert logs
  4) Configure alert thresholds
  0) Back to main menu

SUBMENU
    read -r -p "Select option [0-4]: " choice

    case "${choice}" in
      1)
        run_health_audit
        ;;
      2)
        local fmt=""
        read -r -p "Format [txt/md] (default txt): " fmt
        [[ -z "${fmt}" ]] && fmt=txt
        generate_system_report "${fmt}"
        ;;
      3)
        local sub ln=""
        printf '  a) View  b) Archive  c) Clear\n'
        read -r -p "Action [a]: " sub
        read -r -p "Lines to view [50]: " ln
        [[ -z "${ln}" ]] && ln=50
        case "${sub}" in
          b|B) view_or_clear_logs archive ;;
          c|C) view_or_clear_logs clear ;;
          *) view_or_clear_logs view "${ln}" ;;
        esac
        ;;
      4)
        configure_thresholds
        ;;
      0|q|Q)
        syspulse_info "Leaving alerts & reports."
        break
        ;;
      *)
        syspulse_warn "Invalid choice '${choice}'. Enter 0-4."
        ;;
    esac

    if [[ "${choice}" =~ ^[1-4]$ ]]; then
      printf '\n'
      read -r -p "Press Enter to continue..." _ || true
    fi
  done
}

# ------------------------------------------------------------------------------
# Legacy wrappers
# ------------------------------------------------------------------------------
syspulse_check_alerts() {
  run_health_audit
}

syspulse_generate_report() {
  generate_system_report txt
}

# Quick full snapshot (menu option 5)
syspulse_quick_full_snapshot() {
  syspulse_print_banner
  cpu_mem_dashboard snapshot
  check_disk_usage 0
  list_top_processes cpu 5
  list_top_processes mem 5
  printf '\n'
  run_health_audit
}
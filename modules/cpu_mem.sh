#!/usr/bin/env bash
# =============================================================================
# modules/cpu_mem.sh - CPU and memory monitoring (delta /proc/stat, meminfo)
# Sources lib/common.sh when not already loaded via syspulse.sh.
# =============================================================================

if [[ -z "${SYSPULSE_COMMON_LOADED:-}" ]]; then
  _CPU_MEM_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
  # shellcheck source=../lib/common.sh
  source "${_CPU_MEM_ROOT}/lib/common.sh"
  unset _CPU_MEM_ROOT
fi
set -u

# -----------------------------------------------------------------------------
# Module state (populated by calculate_cpu_usage / get_memory_info)
# Exported names let alerts_report.sh and status commands reuse metrics.
# -----------------------------------------------------------------------------
SYSPULSE_CPU_PCT=0
SYSPULSE_LOAD_1="0.00"
SYSPULSE_LOAD_5="0.00"
SYSPULSE_LOAD_15="0.00"

SYSPULSE_MEM_TOTAL_KB=0
SYSPULSE_MEM_USED_KB=0
SYSPULSE_MEM_AVAIL_KB=0
SYSPULSE_MEM_PCT=0
SYSPULSE_SWAP_TOTAL_KB=0
SYSPULSE_SWAP_USED_KB=0
SYSPULSE_SWAP_PCT=0

# Watch loop control for cpu_mem_dashboard (q/Q or parent Ctrl+C)
SYSPULSE_CPU_MEM_WATCH=0

syspulse_cpu_mem_init() {
  SYSPULSE_CPU_MEM_WATCH=0
}

# Read aggregate jiffies from the first "cpu" line in /proc/stat into locals.
# Args: names of variables to assign (user nice system idle iowait irq softirq steal).
_read_proc_stat_cpu() {
  local line=""
  if [[ ! -r /proc/stat ]]; then
    return 1
  fi
  { read -r line; } < /proc/stat || return 1
  [[ "${line}" =~ ^cpu[[:space:]] ]] || return 1

  local u n s i iw irq si st _
  # shellcheck disable=SC2034
  read -r _ u n s i iw irq si st _ <<< "${line}"
  u=${u:-0}; n=${n:-0}; s=${s:-0}; i=${i:-0}; iw=${iw:-0}
  irq=${irq:-0}; si=${si:-0}; st=${st:-0}

  # Caller passes namerefs in Bash 4.3+; use eval for broader compatibility
  local prefix="$1"
  eval "${prefix}_USER=${u}"
  eval "${prefix}_NICE=${n}"
  eval "${prefix}_SYSTEM=${s}"
  eval "${prefix}_IDLE=${i}"
  eval "${prefix}_IOWAIT=${iw}"
  eval "${prefix}_IRQ=${irq}"
  eval "${prefix}_SOFTIRQ=${si}"
  eval "${prefix}_STEAL=${st}"
}

_proc_stat_totals() {
  local prefix="$1"
  local idle_all active total
  eval "idle_all=\$(( \${${prefix}_IDLE:-0} + \${${prefix}_IOWAIT:-0} ))"
  eval "active=\$(( \${${prefix}_USER:-0} + \${${prefix}_NICE:-0} + \${${prefix}_SYSTEM:-0} + \${${prefix}_IRQ:-0} + \${${prefix}_SOFTIRQ:-0} + \${${prefix}_STEAL:-0} ))"
  total=$((active + idle_all))
  eval "${prefix}_TOTAL=${total}"
  eval "${prefix}_IDLE_SUM=${idle_all}"
}

# calculate_cpu_usage — delta sample over /proc/stat; sets globals + load averages.
# Prints integer CPU % to stdout for $(...) callers.
calculate_cpu_usage() {
  local sample_ms="${1:-1000}"
  local pct=0

  SYSPULSE_LOAD_1="0.00"
  SYSPULSE_LOAD_5="0.00"
  SYSPULSE_LOAD_15="0.00"

  if [[ -r /proc/loadavg ]]; then
    read -r SYSPULSE_LOAD_1 SYSPULSE_LOAD_5 SYSPULSE_LOAD_15 _ < /proc/loadavg || true
  elif command -v uptime &>/dev/null; then
    local up_line loads
    up_line="$(uptime 2>/dev/null || true)"
    loads="$(echo "${up_line}" | sed -n 's/.*load average[s]*: //p' | tr ',' ' ')"
    if [[ -n "${loads}" ]]; then
      read -r SYSPULSE_LOAD_1 SYSPULSE_LOAD_5 SYSPULSE_LOAD_15 <<< "${loads}"
    fi
  fi

  if [[ -r /proc/stat ]]; then
    if _read_proc_stat_cpu "A"; then
      local sleep_secs
      sleep_secs="$(awk -v ms="${sample_ms}" 'BEGIN { if (ms < 100) ms=100; printf "%.3f", ms/1000 }')"
      sleep "${sleep_secs}" 2>/dev/null || sleep 1
      if _read_proc_stat_cpu "B"; then
        _proc_stat_totals "A"
        _proc_stat_totals "B"
        local dt idle_d
        eval "dt=\$(( B_TOTAL - A_TOTAL ))"
        eval "idle_d=\$(( B_IDLE_SUM - A_IDLE_SUM ))"
        if (( dt > 0 )); then
          pct=$(( (dt - idle_d) * 100 / dt ))
          (( pct < 0 )) && pct=0
          (( pct > 100 )) && pct=100
          SYSPULSE_CPU_PCT="${pct}"
          echo "${pct}"
          return 0
        fi
      fi
    fi
  fi

  syspulse_warn "/proc/stat delta unavailable; trying mpstat/top."

  if [[ "${SYSPULSE_CPU_TOOL:-}" == "mpstat" ]]; then
    local raw
    raw="$(mpstat 1 1 2>/dev/null | awk '/Average/ {print 100 - $NF}' | tail -1)"
    if [[ -n "${raw}" ]]; then
      pct="$(awk -v v="${raw}" 'BEGIN { printf "%.0f", v }')"
      SYSPULSE_CPU_PCT="${pct}"
      echo "${pct}"
      return 0
    fi
  fi

  if [[ "${SYSPULSE_CPU_TOOL:-}" == "top" ]] || syspulse_have_cmd top; then
    local raw
    raw="$(top -bn1 2>/dev/null | awk -F',' '/Cpu\(s\)/ {
      for (i=1;i<=NF;i++) if ($i ~ /id/) { gsub(/[^0-9.]/,"",$i); print 100-$i; exit }
    }')"
    if [[ -n "${raw}" ]]; then
      pct="$(awk -v v="${raw}" 'BEGIN { printf "%.0f", v }')"
      SYSPULSE_CPU_PCT="${pct}"
      echo "${pct}"
      return 0
    fi
  fi

  syspulse_warn "Unable to determine CPU usage."
  SYSPULSE_CPU_PCT=0
  echo "0"
  return 1
}

# Parse /proc/meminfo (KiB). Sets SYSPULSE_MEM_* and SYSPULSE_SWAP_* globals.
get_memory_info() {
  local mt ma sf st su cf bf
  mt=0; ma=0; sf=0; st=0; su=0; cf=0; bf=0

  if [[ -r /proc/meminfo ]]; then
    mt="$(awk '/^MemTotal:/ {print $2}' /proc/meminfo)"
    ma="$(awk '/^MemAvailable:/ {print $2}' /proc/meminfo)"
    sf="$(awk '/^SwapFree:/ {print $2}' /proc/meminfo)"
    st="$(awk '/^SwapTotal:/ {print $2}' /proc/meminfo)"
    if [[ -z "${ma}" || "${ma}" -eq 0 ]]; then
      local mf
      mf="$(awk '/^MemFree:/ {print $2}' /proc/meminfo)"
      bf="$(awk '/^Buffers:/ {print $2}' /proc/meminfo)"
      cf="$(awk '/^Cached:/ {print $2}' /proc/meminfo)"
      ma=$(( ${mf:-0} + ${bf:-0} + ${cf:-0} ))
    fi
  elif [[ "${SYSPULSE_HAVE_FREE:-0}" -eq 1 ]]; then
    local line total avail
    line="$(free -k 2>/dev/null | awk '/^Mem:/ {print $2, $7}')"
    read -r total avail <<< "${line}"
    if [[ -z "${avail}" || "${avail}" -eq 0 ]]; then
      avail="$(free -k 2>/dev/null | awk '/^Mem:/ {print $4}')"
    fi
    mt="${total:-0}"
    ma="${avail:-0}"
    st="$(free -k 2>/dev/null | awk '/^Swap:/ {print $2}')"
    sf="$(free -k 2>/dev/null | awk '/^Swap:/ {print $4}')"
  else
    syspulse_warn "Cannot read memory info (/proc/meminfo and free unavailable)."
    SYSPULSE_MEM_PCT=0
    SYSPULSE_SWAP_PCT=0
    return 1
  fi

  mt=${mt:-0}; ma=${ma:-0}; st=${st:-0}; sf=${sf:-0}
  local used=0 sw_used=0 mem_pct=0 swap_pct=0

  if (( mt > 0 )); then
    used=$((mt - ma))
    (( used < 0 )) && used=0
    mem_pct=$(( used * 100 / mt ))
  fi

  if (( st > 0 )); then
    sw_used=$((st - sf))
    (( sw_used < 0 )) && sw_used=0
    swap_pct=$(( sw_used * 100 / st ))
  fi

  SYSPULSE_MEM_TOTAL_KB="${mt}"
  SYSPULSE_MEM_AVAIL_KB="${ma}"
  SYSPULSE_MEM_USED_KB="${used}"
  SYSPULSE_MEM_PCT="${mem_pct}"
  SYSPULSE_SWAP_TOTAL_KB="${st}"
  SYSPULSE_SWAP_USED_KB="${sw_used}"
  SYSPULSE_SWAP_PCT="${swap_pct}"
  return 0
}

# Human-readable MiB from KiB
_cpu_mem_format_mib() {
  local kb="${1:-0}"
  awk -v k="${kb}" 'BEGIN { printf "%.1f MiB", k/1024 }'
}

# render_bar percentage width [warn_pct] [crit_pct]
# Uses Unicode blocks; color reflects warning/critical vs thresholds.
render_bar() {
  local pct="${1:-0}"
  local width="${2:-24}"
  local warn_th="${3:-70}"
  local crit_th="${4:-90}"

  [[ "${width}" =~ ^[0-9]+$ ]] || width=24
  (( width < 5 )) && width=5
  (( pct < 0 )) && pct=0
  (( pct > 100 )) && pct=100

  local filled=$(( pct * width / 100 ))
  local empty=$(( width - filled ))
  local bar_f bar_e color="${C_GREEN}"

  if (( pct >= crit_th )); then
    color="${C_RED}"
  elif (( pct >= warn_th )); then
    color="${C_YELLOW}"
  fi

  bar_f="$(printf '%*s' "${filled}" '' | tr ' ' '█')"
  bar_e="$(printf '%*s' "${empty}" '' | tr ' ' '░')"

  printf '%s%s%s%s %3s%%%s' "${color}" "${bar_f}" "${bar_e}" "${C_RESET}" "${pct}"
}

# Compare metrics to config thresholds; log via log_alert
_cpu_mem_evaluate_thresholds() {
  local quiet="${1:-0}"
  local cpu_th ram_th warn_cpu warn_ram
  cpu_th="$(syspulse_cfg_get CPU_THRESHOLD)"
  ram_th="$(syspulse_cfg_get RAM_THRESHOLD)"
  warn_cpu=$(( cpu_th > 15 ? cpu_th - 10 : cpu_th ))
  warn_ram=$(( ram_th > 15 ? ram_th - 10 : ram_th ))

  if (( SYSPULSE_CPU_PCT >= cpu_th )); then
    log_alert CRITICAL "CPU usage ${SYSPULSE_CPU_PCT}% >= threshold ${cpu_th}%"
  elif (( SYSPULSE_CPU_PCT >= warn_cpu )); then
    if (( quiet )); then
      syspulse_log "ALERT" "[WARN] CPU usage ${SYSPULSE_CPU_PCT}% approaching threshold (${cpu_th}%)"
    else
      log_alert WARN "CPU usage ${SYSPULSE_CPU_PCT}% approaching threshold (${cpu_th}%)"
    fi
  fi

  if (( SYSPULSE_MEM_PCT >= ram_th )); then
    log_alert CRITICAL "RAM usage ${SYSPULSE_MEM_PCT}% >= threshold ${ram_th}%"
  elif (( SYSPULSE_MEM_PCT >= warn_ram )); then
    if (( quiet )); then
      syspulse_log "ALERT" "[WARN] RAM usage ${SYSPULSE_MEM_PCT}% approaching threshold (${ram_th}%)"
    else
      log_alert WARN "RAM usage ${SYSPULSE_MEM_PCT}% approaching threshold (${ram_th}%)"
    fi
  fi
}

# Draw one dashboard frame (snapshot or watch tick)
_cpu_mem_render_dashboard() {
  local quiet="${1:-0}"
  local cpu_th ram_th warn_cpu warn_ram
  cpu_th="$(syspulse_cfg_get CPU_THRESHOLD)"
  ram_th="$(syspulse_cfg_get RAM_THRESHOLD)"
  warn_cpu=$(( cpu_th > 15 ? cpu_th - 10 : cpu_th ))
  warn_ram=$(( ram_th > 15 ? ram_th - 10 : ram_th ))

  calculate_cpu_usage 500 >/dev/null
  get_memory_info || true

  syspulse_header "CPU & Memory Monitor"
  printf '  Load average:  %s (1m)  %s (5m)  %s (15m)\n' \
    "${SYSPULSE_LOAD_1}" "${SYSPULSE_LOAD_5}" "${SYSPULSE_LOAD_15}"
  printf '\n'

  printf '  CPU %-6s ' ""
  render_bar "${SYSPULSE_CPU_PCT}" 28 "${warn_cpu}" "${cpu_th}"
  printf '  (limit %s%%)\n' "${cpu_th}"

  printf '  RAM %-6s ' ""
  render_bar "${SYSPULSE_MEM_PCT}" 28 "${warn_ram}" "${ram_th}"
  printf '  (limit %s%%)\n' "${ram_th}"

  printf '\n  Memory (MiB):\n'
  printf '    Total: %-12s  Used: %-12s  Available: %s\n' \
    "$(_cpu_mem_format_mib "${SYSPULSE_MEM_TOTAL_KB}")" \
    "$(_cpu_mem_format_mib "${SYSPULSE_MEM_USED_KB}")" \
    "$(_cpu_mem_format_mib "${SYSPULSE_MEM_AVAIL_KB}")"

  printf '  Swap (MiB):\n'
  printf '    Total: %-12s  Used: %-12s  Usage: %s%%\n' \
    "$(_cpu_mem_format_mib "${SYSPULSE_SWAP_TOTAL_KB}")" \
    "$(_cpu_mem_format_mib "${SYSPULSE_SWAP_USED_KB}")" \
    "${SYSPULSE_SWAP_PCT}"

  if [[ "${SYSPULSE_HAVE_FREE:-0}" -eq 1 ]]; then
    printf '\n%s  free -h:%s\n' "${C_DIM}" "${C_RESET}"
    free -h 2>/dev/null | sed 's/^/    /' || true
  fi

  _cpu_mem_evaluate_thresholds "${quiet}"
  syspulse_log "INFO" "Dashboard CPU=${SYSPULSE_CPU_PCT}% RAM=${SYSPULSE_MEM_PCT}% load=${SYSPULSE_LOAD_1},${SYSPULSE_LOAD_5},${SYSPULSE_LOAD_15}"
}

# cpu_mem_dashboard mode [interval_seconds]
#   snapshot — single frame
#   watch    — refresh until q/Q or Ctrl+C (uses SYSPULSE_CPU_MEM_WATCH)
cpu_mem_dashboard() {
  local mode="${1:-snapshot}"
  local interval="${2:-}"

  case "${mode}" in
    snapshot|snap|s)
      _cpu_mem_render_dashboard 0
      return 0
      ;;
    watch|live|w)
      if [[ -z "${interval}" ]]; then
        interval="$(syspulse_cfg_get REFRESH_INTERVAL)"
      fi
      if ! syspulse_is_positive_int "${interval}"; then
        syspulse_error "Watch interval must be a positive integer (seconds)."
        return 1
      fi

      SYSPULSE_CPU_MEM_WATCH=1
      SYSPULSE_WATCHING=1
      syspulse_info "Live CPU/RAM dashboard every ${interval}s — press q to quit or Ctrl+C."

      while (( SYSPULSE_CPU_MEM_WATCH )); do
        clear 2>/dev/null || printf '\033[2J\033[H'
        _cpu_mem_render_dashboard 1
        printf '\n%sRefresh: %ss | q=quit | Ctrl+C=exit%s\n' "${C_DIM}" "${interval}" "${C_RESET}"

        local key=""
        if read -r -t "${interval}" -n 1 key 2>/dev/null; then
          case "${key}" in
            q|Q)
              SYSPULSE_CPU_MEM_WATCH=0
              break
              ;;
          esac
        fi
      done

      SYSPULSE_WATCHING=0
      syspulse_info "CPU & memory watch stopped."
      return 0
      ;;
    *)
      syspulse_error "Unknown dashboard mode '${mode}' (use snapshot or watch)."
      return 1
      ;;
  esac
}

# -----------------------------------------------------------------------------
# Legacy wrappers for status, alerts, and reports
# -----------------------------------------------------------------------------
syspulse_get_cpu_percent() {
  calculate_cpu_usage 300
}

syspulse_get_mem_percent() {
  get_memory_info || true
  echo "${SYSPULSE_MEM_PCT}"
}

syspulse_show_cpu_mem() {
  cpu_mem_dashboard snapshot
}
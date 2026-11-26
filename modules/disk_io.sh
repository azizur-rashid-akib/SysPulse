#!/usr/bin/env bash
# =============================================================================
# modules/disk_io.sh - Filesystem usage, I/O stats, large-file finder
# Sources lib/common.sh when not already loaded via syspulse.sh.
# =============================================================================

if [[ -z "${SYSPULSE_COMMON_LOADED:-}" ]]; then
  _DISK_IO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
  # shellcheck source=../lib/common.sh
  source "${_DISK_IO_ROOT}/lib/common.sh"
  unset _DISK_IO_ROOT
fi
set -u

# Pseudo/virtual fstypes excluded from df by default (see check_disk_usage)
readonly -a SYSPULSE_DF_EXCLUDE_FSTYPES=(
  tmpfs devtmpfs overlay squashfs proc sysfs devpts cgroup cgroup2
  binfmt_misc securityfs pstore efivarfs mqueue hugetlbfs debugfs tracefs
  fusectl configfs autofs rpc_pipefs
)

syspulse_disk_io_init() {
  :
}

# Returns 0 if size token is valid for find -size (e.g. 50M, 1G, 500K)
_disk_validate_min_size() {
  local raw="${1:-}"
  raw="$(echo "${raw}" | tr '[:upper:]' '[:lower:]')"
  [[ "${raw}" =~ ^[1-9][0-9]*[kmg]?$ ]]
}

# Normalize size to uppercase suffix for find: 50m -> 50M
_disk_normalize_size() {
  local raw="$1"
  local num suffix
  if [[ "${raw}" =~ ^([0-9]+)([KkMmGg])?$ ]]; then
    num="${BASH_REMATCH[1]}"
    suffix="${BASH_REMATCH[2]:-M}"
    echo "${num}${suffix^^}"
  else
    echo "${raw}"
  fi
}

# Build df -x args for excluded fstypes unless include_pseudo=1
_disk_build_df_cmd() {
  local include_pseudo="${1:-0}"
  local -a cmd=(df -hP)
  local fstype
  if [[ "${include_pseudo}" -eq 0 ]]; then
    for fstype in "${SYSPULSE_DF_EXCLUDE_FSTYPES[@]}"; do
      cmd+=(-x "${fstype}")
    done
  fi
  printf '%s\n' "${cmd[@]}"
}

# Return 1 if mount path is a known pseudo location (extra filter after df)
_disk_is_pseudo_mount() {
  local mnt="$1"
  case "${mnt}" in
    /proc/*|/sys/*|/dev/*|/run/*|/snap/*) return 0 ;;
  esac
  return 1
}

# log_alert for mounts at/above DISK_THRESHOLD; returns alert count in DISK_ALERT_COUNT
_disk_evaluate_thresholds() {
  local include_pseudo="${1:-0}"
  local quiet="${2:-0}"
  local disk_th warn_th count=0
  disk_th="$(syspulse_cfg_get DISK_THRESHOLD)"
  warn_th=$(( disk_th > 15 ? disk_th - 10 : disk_th ))
  DISK_ALERT_COUNT=0

  if [[ "${SYSPULSE_HAVE_DF:-0}" -ne 1 ]]; then
    syspulse_warn "df unavailable; cannot evaluate disk thresholds."
    return 1
  fi

  local -a df_cmd
  mapfile -t df_cmd < <(_disk_build_df_cmd "${include_pseudo}")

  local line pct mount use_num
  while IFS= read -r line; do
    [[ -z "${line}" ]] && continue
    pct="$(awk '{print $5}' <<< "${line}" | tr -d '%')"
    mount="$(awk '{for(i=6;i<=NF;i++) printf $i (i<NF?" ":""); print ""}' <<< "${line}")"
    [[ "${include_pseudo}" -eq 0 ]] && _disk_is_pseudo_mount "${mount}" && continue
    use_num="${pct:-0}"
    if ! syspulse_is_nonneg_int "${use_num}"; then
      continue
    fi
    if (( use_num >= disk_th )); then
      if (( quiet )); then
        syspulse_log "ALERT" "[CRITICAL] Disk ${mount} at ${use_num}% >= threshold ${disk_th}%"
      else
        log_alert CRITICAL "Disk ${mount} at ${use_num}% >= threshold ${disk_th}%"
      fi
      count=$((count + 1))
    elif (( use_num >= warn_th )); then
      if (( quiet )); then
        syspulse_log "ALERT" "[WARN] Disk ${mount} at ${use_num}% approaching threshold (${disk_th}%)"
      else
        log_alert WARN "Disk ${mount} at ${use_num}% approaching threshold (${disk_th}%)"
      fi
      count=$((count + 1))
    fi
  done < <("${df_cmd[@]}" 2>/dev/null | tail -n +2)

  DISK_ALERT_COUNT="${count}"
  return 0
}

# check_disk_usage [include_pseudo: 0|1]
check_disk_usage() {
  local include_pseudo="${1:-0}"
  local disk_th warn_th
  disk_th="$(syspulse_cfg_get DISK_THRESHOLD)"
  warn_th=$(( disk_th > 15 ? disk_th - 10 : disk_th ))

  syspulse_header "Filesystem Usage Overview"

  if [[ "${SYSPULSE_HAVE_DF:-0}" -ne 1 ]]; then
    syspulse_warn "'df' not available; skipping disk usage."
    return 1
  fi

  printf '  Use%% threshold: %s%% (critical)  warn: %s%%\n' "${disk_th}" "${warn_th}"
  if [[ "${include_pseudo}" -eq 1 ]]; then
    printf '  %sIncluding pseudo/virtual filesystems%s\n' "${C_DIM}" "${C_RESET}"
  else
    printf '  %sExcluding tmpfs, devtmpfs, overlay, squashfs, proc, sysfs, ...%s\n' "${C_DIM}" "${C_RESET}"
  fi
  printf '\n'

  local -a df_cmd
  mapfile -t df_cmd < <(_disk_build_df_cmd "${include_pseudo}")

  local out
  out="$("${df_cmd[@]}" 2>/dev/null)"
  if [[ -z "${out}" ]]; then
    syspulse_warn "df returned no output."
    return 1
  fi

  printf '  %-18s %7s %7s %7s %5s  %s\n' "Filesystem" "Size" "Used" "Avail" "Use%" "Mountpoint"

  local line_count=0
  while IFS= read -r line; do
    [[ "${line}" =~ ^Filesystem ]] && continue
    [[ -z "${line}" ]] && continue

    local fs size used avail pct mount use_num color="${C_RESET}"
    fs="$(awk '{print $1}' <<< "${line}")"
    size="$(awk '{print $2}' <<< "${line}")"
    used="$(awk '{print $3}' <<< "${line}")"
    avail="$(awk '{print $4}' <<< "${line}")"
    pct="$(awk '{print $5}' <<< "${line}" | tr -d '%')"
    mount="$(awk '{for(i=6;i<=NF;i++) printf $i (i<NF?" ":""); print ""}' <<< "${line}")"

    [[ "${include_pseudo}" -eq 0 ]] && _disk_is_pseudo_mount "${mount}" && continue

    use_num="${pct:-0}"
    if syspulse_is_nonneg_int "${use_num}" && (( use_num >= disk_th )); then
      color="${C_RED}"
    elif syspulse_is_nonneg_int "${use_num}" && (( use_num >= warn_th )); then
      color="${C_YELLOW}"
    fi

    printf '  %s%-18s %7s %7s %7s %4s%%%s  %s\n' \
      "${color}" "${fs}" "${size}" "${used}" "${avail}" "${pct}" "${C_RESET}" "${mount}"
    line_count=$((line_count + 1))
  done <<< "$(tail -n +2 <<< "${out}")"

  if (( line_count == 0 )); then
    syspulse_info "No mount points matched display filters."
  fi

  _disk_evaluate_thresholds "${include_pseudo}" 1
  syspulse_log "INFO" "check_disk_usage displayed ${line_count} mount(s), alerts=${DISK_ALERT_COUNT:-0}"
  return 0
}

# check_large_files target_dir min_size [max_lines]
check_large_files() {
  local target_dir="${1:-}"
  local min_size="${2:-}"
  local max_lines="${3:-20}"

  if [[ -z "${target_dir}" ]]; then
    syspulse_error "Target directory is required."
    return 1
  fi

  if [[ ! -e "${target_dir}" ]]; then
    syspulse_error "Path does not exist: ${target_dir}"
    return 1
  fi

  if [[ ! -d "${target_dir}" ]]; then
    syspulse_error "Path is not a directory: ${target_dir}"
    return 1
  fi

  if [[ ! -r "${target_dir}" ]]; then
    syspulse_error "Permission denied reading directory: ${target_dir}"
    return 1
  fi

  if [[ -z "${min_size}" ]]; then
    syspulse_error "Minimum size is required (e.g. 50M, 100M, 1G)."
    return 1
  fi

  if ! _disk_validate_min_size "${min_size}"; then
    syspulse_error "Invalid min_size '${min_size}'. Use forms like 50M, 100M, 1G."
    return 1
  fi

  min_size="$(_disk_normalize_size "${min_size}")"
  if ! syspulse_is_positive_int "${max_lines}"; then
    max_lines=20
  fi

  syspulse_header "Large File Finder"
  printf '  Directory: %s\n  Minimum size: +%s\n  Showing top %s files\n\n' \
    "${target_dir}" "${min_size}" "${max_lines}"

  local have_find=0
  command -v find &>/dev/null && have_find=1
  if (( have_find == 0 )); then
    syspulse_error "'find' command not available."
    return 1
  fi

  local tmp_err
  tmp_err="$(mktemp 2>/dev/null || echo "${TMPDIR:-/tmp}/syspulse_find_err_$$")"
  local listed=0

  printf '  %8s  %s\n' "Size" "Path"
  printf '  %8s  %s\n' "--------" "----"

  # -size +N, tab-separated size/path; sort numeric; handle spaces in paths via IFS
  while IFS= read -r line || [[ -n "${line}" ]]; do
    [[ -z "${line}" ]] && continue
    local fsize fpath human
    fsize="${line%%$'\t'*}"
    fpath="${line#*$'\t'}"
    [[ -z "${fpath}" ]] && continue
    human="$(awk -v b="${fsize}" 'BEGIN {
      if (b >= 1073741824) printf "%.2fG", b/1073741824;
      else if (b >= 1048576) printf "%.2fM", b/1048576;
      else if (b >= 1024) printf "%.2fK", b/1024;
      else printf "%dB", b;
    }')"
    printf '  %8s  %s\n' "${human}" "${fpath}"
    listed=$((listed + 1))
  done < <(
    find "${target_dir}" -xdev -type f -size "+${min_size}" -readable \
      -printf '%s\t%p\n' 2>"${tmp_err}" | sort -nr | head -n "${max_lines}"
  )

  local err_lines=0
  if [[ -s "${tmp_err}" ]]; then
    err_lines="$(wc -l < "${tmp_err}" | tr -d ' ')"
    syspulse_warn "Some paths were skipped (${err_lines} permission/stat errors). See log."
    while IFS= read -r eline; do
      syspulse_log "WARN" "find: ${eline}"
    done < "${tmp_err}"
  fi
  rm -f "${tmp_err}" 2>/dev/null || true

  if (( listed == 0 )); then
    syspulse_info "No files found larger than ${min_size} under ${target_dir} (on same filesystem)."
  else
    syspulse_log "INFO" "Listed ${listed} large file(s) under ${target_dir} (+${min_size})"
  fi
  return 0
}

# Format integer for display (no locale-dependent grouping)
_disk_fmt_num() {
  local n="${1:-0}"
  printf '%d' "${n}" 2>/dev/null || echo "0"
}

# Summarize /proc/diskstats (fields 1-14 per disk line, skip partitions heuristically)
_disk_parse_diskstats() {
  if [[ ! -r /proc/diskstats ]]; then
    return 1
  fi

  printf '  %-12s %10s %10s %12s %12s %10s %10s\n' \
    "Device" "Reads" "Writes" "Rd sectors" "Wr sectors" "Rd ms" "Wr ms"
  printf '  %-12s %10s %10s %12s %12s %10s %10s\n' \
    "------------" "----------" "----------" "------------" "------------" "----------" "----------"

  local name rd wr rd_sec wr_sec rd_ms wr_ms
  local count=0
  while read -r _ _ name rd _ rd_sec rd_ms wr _ wr_sec wr_ms _; do
    [[ -z "${name}" ]] && continue
    # Skip partitions (sda1) when whole disk (sda) pattern — show dm-*, nvme*, sd*, vd*, xvd*
    if [[ "${name}" =~ ^(sd[a-z]+[0-9]+|vd[a-z]+[0-9]+|xvd[a-z]+[0-9]+|nvme[0-9]+n[0-9]+p[0-9]+)$ ]]; then
      continue
    fi

    rd=${rd:-0}; wr=${wr:-0}; rd_sec=${rd_sec:-0}; wr_sec=${wr_sec:-0}
    rd_ms=${rd_ms:-0}; wr_ms=${wr_ms:-0}

    printf '  %-12s %10s %10s %12s %12s %10s %10s\n' \
      "${name}" "$(_disk_fmt_num "${rd}")" "$(_disk_fmt_num "${wr}")" \
      "$(_disk_fmt_num "${rd_sec}")" "$(_disk_fmt_num "${wr_sec}")" \
      "$(_disk_fmt_num "${rd_ms}")" "$(_disk_fmt_num "${wr_ms}")"
    count=$((count + 1))
  done < /proc/diskstats

  if (( count == 0 )); then
    syspulse_info "No block devices listed in /proc/diskstats."
    return 1
  fi

  # Sector note + aggregate iowait from /proc/stat (single snapshot)
  local iowait jiffies
  if [[ -r /proc/stat ]]; then
    iowait="$(awk '/^cpu / {print $6}' /proc/stat)"
    printf '\n  %sSnapshot cpu iowait jiffies (aggregate): %s%s\n' "${C_DIM}" "${iowait:-0}" "${C_RESET}"
    printf '  %s(Use delta sampling for utilization; sectors are typically 512 bytes.)%s\n' "${C_DIM}" "${C_RESET}"
  fi
  return 0
}

# check_disk_io — /proc/diskstats primary; iostat -xz fallback summary
check_disk_io() {
  syspulse_header "Disk I/O Activity"

  if _disk_parse_diskstats; then
    syspulse_log "INFO" "Displayed /proc/diskstats summary"
  else
    syspulse_warn "/proc/diskstats not readable."
  fi

  if [[ -n "${SYSPULSE_IO_TOOL:-}" ]] && syspulse_have_cmd iostat; then
    printf '\n%s--- iostat -xz (extended, busy devices) ---%s\n' "${C_BOLD}" "${C_RESET}"
    local iostat_out
    iostat_out="$(iostat -xz 1 2 2>/dev/null || true)"
    if [[ -n "${iostat_out}" ]]; then
      echo "${iostat_out}" | sed 's/^/  /'
    else
      syspulse_warn "iostat -xz produced no output."
    fi
    syspulse_log "INFO" "Displayed iostat -xz snapshot"
  else
    printf '\n%sInstall sysstat (iostat) for extended await/util columns.%s\n' "${C_DIM}" "${C_RESET}"
  fi
  return 0
}

# Threshold alert check only (disk)
check_disk_threshold_alerts() {
  syspulse_header "Disk Threshold Alert Check"
  local disk_th
  disk_th="$(syspulse_cfg_get DISK_THRESHOLD)"
  printf '  Configured DISK_THRESHOLD: %s%%\n\n' "${disk_th}"

  _disk_evaluate_thresholds 0 0

  if (( DISK_ALERT_COUNT == 0 )); then
    syspulse_ok "No filesystems at or above warning level."
  else
    syspulse_warn "${DISK_ALERT_COUNT} filesystem alert(s) logged."
  fi
}

# disk_io_menu — sub-menu loop until Back (0)
disk_io_menu() {
  local choice=""
  while true; do
    syspulse_header "Disk & I/O Monitor"
    cat <<SUBMENU

  1) Filesystem Usage Overview
  2) Disk I/O Activity
  3) Large File Finder (target directory)
  4) Threshold Alert Check
  0) Back to main menu

SUBMENU
    read -r -p "Select option [0-4]: " choice

    case "${choice}" in
      1)
        local inc=""
        read -r -p "Include pseudo filesystems? [y/N]: " inc
        case "${inc}" in
          y|Y|yes|Yes) check_disk_usage 1 ;;
          *) check_disk_usage 0 ;;
        esac
        ;;
      2)
        check_disk_io
        ;;
      3)
        local dir size=""
        read -r -p "Target directory: " dir
        read -r -p "Minimum size (e.g. 50M, 1G) [default 100M]: " size
        [[ -z "${size}" ]] && size="100M"
        check_large_files "${dir}" "${size}"
        ;;
      4)
        check_disk_threshold_alerts
        ;;
      0|b|B|q|Q)
        syspulse_info "Leaving Disk & I/O Monitor."
        break
        ;;
      *)
        syspulse_warn "Invalid choice '${choice}'. Enter 0-4."
        ;;
    esac

    printf '\n'
    if [[ "${choice}" != "0" && "${choice}" != "b" && "${choice}" != "B" && "${choice}" != "q" && "${choice}" != "Q" ]]; then
      read -r -p "Press Enter to continue..." _ || true
    fi
  done
}

# -----------------------------------------------------------------------------
# Legacy wrappers (status, alerts, dispatch)
# -----------------------------------------------------------------------------
syspulse_show_disk_usage() {
  check_disk_usage 0
}

syspulse_show_disk_io() {
  check_disk_io
}
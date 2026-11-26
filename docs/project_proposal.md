# CSE 210: Operating Systems Lab — Project Proposal

## 1. Project Title

**SysPulse Monitor** — Modular Linux System & Process Monitoring Toolkit in Bash

---

## 2. Team Members

| Role | Name | Student ID |
|------|------|------------|
| Team Leader | Md. Monirul Hasan | 20255103087 |
| Member | Abdul Waddud Rihan | 20245103111 |
| Member | Ferdous Srabon | 20255103276 |

---

## 3. Problem Statement and Project Objectives

System administrators and OS lab students frequently inspect CPU utilization, memory/swap usage, filesystem capacity, disk I/O, and active processes across separate CLI commands without unified threshold alerts or diagnostic exports.

**SysPulse Monitor** addresses this by providing a modular, menu-driven and flag-driven Bash utility that:

- Monitors system health across CPU, RAM, swap, disk, load, and processes  
- Detects threshold breaches with configurable limits in `config/syspulse.conf`  
- Safely inspects and manages processes (validation, confirmations, protected PIDs)  
- Logs alerts to `logs/syspulse.log`  
- Generates timestamped diagnostic exports (`.txt` and `.md`) in `reports/`  
- Supports both interactive menus and automation flags (`--audit`, `--report`, `--snapshot`, `--watch`)

---

## 4. Main Features and Functionalities

### CPU & Memory Monitor (`modules/cpu_mem.sh`)

- Computes CPU utilization from `/proc/stat` delta sampling (with `mpstat` / `top` fallbacks)  
- Displays load averages (`1m`, `5m`, `15m`)  
- Reports RAM and swap usage with progress bars and threshold coloring  
- Single snapshot and live watch modes (`cpu_mem_dashboard`)

### Disk & I/O Monitor (`modules/disk_io.sh`)

- Mounted filesystem usage via `df -hP` (pseudo-fs filters)  
- Large-file finder in a validated target directory (`find` + size tokens)  
- Disk I/O summary from `/proc/diskstats` with optional `iostat -xz`  
- Sub-menu: usage, I/O, large files, threshold alert check

### Process Manager (`modules/processes.sh`)

- Top CPU and memory process lists (`ps`, configurable limit)  
- Search by name/command pattern  
- Inspect PID via `ps` and `/proc/<pid>/status` / `cmdline`  
- Send `SIGTERM` / `SIGKILL` after validation, confirmation, and protected-PID rules

### Health Audit, Alerts & Reports (`modules/alerts_report.sh`)

- System health audit: **HEALTHY**, **WARNING**, or **CRITICAL** vs configured thresholds  
- Interactive threshold updates with backup and atomic config write  
- View / archive / clear `logs/syspulse.log`  
- Timestamped `.txt` and `.md` reports under `reports/`

### Entry point (`syspulse.sh`)

Interactive menu (options 1–5, 0 exit) and CLI flags for demos and cron.

---

## 5. How Bash Scripting Will Be Used

The toolkit is organized into modular `.sh` scripts sourced from `syspulse.sh`:

| Construct / practice | Application |
|---------------------|-------------|
| Functions & `local` | Per-module logic (`calculate_cpu_usage`, `check_disk_usage`, etc.) |
| `set -u` | Unbound-variable safety (entry point + `lib/common.sh` + modules) |
| Associative arrays | Config thresholds in `lib/common.sh` |
| `case` statements | Main menu, sub-menus, CLI dispatch |
| Loops | Live watch, health checks, log/report iteration |
| Parameter expansion | Paths, defaults (`${var:-default}`), config keys |
| `trap` | Cleanup on EXIT / INT / TERM for watch modes |
| Input validation | PIDs, percentages, paths, `find` size tokens |
| External tools | `awk`, `grep`, `sed`, `ps`, `df`, `find`, `/proc` reads |

---

## 6. Initial Responsibility Distribution

| Member | Primary deliverables |
|--------|----------------------|
| **Md. Monirul Hasan (Team Leader)** | `syspulse.sh` (entry point, CLI flags, interactive menu), `lib/common.sh`, `modules/cpu_mem.sh`, repository setup, README integration, final report coordination |
| **Abdul Waddud Rihan** | `modules/disk_io.sh` — filesystem checks, large-file finder, disk I/O activity, input validation; disk/I/O manual testing |
| **Ferdous Srabon** | `modules/processes.sh`, `modules/alerts_report.sh`, `tests/run_tests.sh` — process inspection/signals, health audit, threshold configuration, `.txt`/`.md` report export, automated test verification |

**Shared:** `config/syspulse.conf.example`, `docs/`, `scripts/verify_submission.sh`, course submission screenshots (see `docs/report_outline.md`).

---

## 7. Repository and testing (implementation status)

| Artifact | Path |
|----------|------|
| Configuration | `config/syspulse.conf`, `config/syspulse.conf.example` |
| Automated tests | `tests/run_tests.sh` |
| Pre-submit checks | `scripts/verify_submission.sh` |
| Proposal template (blank) | `docs/proposal_template.md` |
| Final report outline | `docs/report_outline.md` |

```bash
chmod +x syspulse.sh tests/run_tests.sh scripts/verify_submission.sh
./scripts/verify_submission.sh
```

---

## 8. References

- Linux manual pages: `proc(5)`, `ps(1)`, `df(1)`, `signal(7)`  
- GNU Bash Reference Manual  
- CSE 210 Operating Systems Lab course materials  

---

*Aligned with the implemented SysPulse Monitor codebase in this repository.*
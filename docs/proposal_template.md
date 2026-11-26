# CSE 210 — Project Proposal (Draft)

> **Submitted copy:** See [`project_proposal.md`](project_proposal.md) for the team’s finalized proposal (Monirul Hasan, Abdul Waddud Rihan, Ferdous Srabon).

**Course:** [Fill in: course number and title — e.g., CSE 210 Operating Systems Lab]  
**Project title:** SysPulse Monitor — System Monitoring Tool  
**Team name:** [Fill in: team name]  
**Semester / term:** [Fill in: e.g., Spring 2026]  
**Proposal due date:** [Fill in: date]  
**Instructor:** [Fill in: instructor name]

---

## 1. Team members and responsibilities

| Name | Student ID | Email | Primary responsibility |
|------|------------|-------|------------------------|
| [Fill in: Member 1] | [Fill in: ID] | [Fill in: email] | Integration — `syspulse.sh`, CLI flags, menu wiring |
| [Fill in: Member 2] | [Fill in: ID] | [Fill in: email] | CPU/RAM — `modules/cpu_mem.sh`, thresholds, dashboard |
| [Fill in: Member 3] | [Fill in: ID] | [Fill in: email] | Disk/I/O — `modules/disk_io.sh`, large-file finder |
| [Fill in: Member 4 — optional] | [Fill in: ID] | [Fill in: email] | Processes — `modules/processes.sh`, signal safety |

**Shared / rotating duties (all members):**

| Area | Owner(s) | Deliverable |
|------|----------|-------------|
| `lib/common.sh` | [Fill in: name(s)] | Validators, `log_alert` / `log_info`, config loader |
| `modules/alerts_report.sh` | [Fill in: name(s)] | Health audit, reports, log management |
| Testing | [Fill in: name(s)] | `tests/run_tests.sh`, manual test matrix |
| Documentation | [Fill in: name(s)] | `README.md`, `docs/*`, `syspulse.conf.example` |
| Demo & screenshots | [Fill in: name(s)] | Capture list in `docs/report_outline.md` |

---

## 2. Problem statement

[Fill in: 2–3 paragraphs describing why system monitoring matters in an OS lab, typical failures on student VMs (full `/`, runaway `gcc`/`java`, memory pressure), and why a modular Bash CLI is appropriate for learning `procfs`, process control, and shell engineering.]

**Example points to expand:**

- Lab users need quick answers: *Is the machine slow because of CPU, RAM, disk, or one process?*
- GUI tools may be unavailable over SSH; scripts must degrade gracefully when `iostat` is missing.
- Threshold-based alerts and archived reports support reproducible demos and TA grading.

---

## 3. Objectives

1. Deliver a **modular** Bash application (`lib/` + `modules/`) with one entry point `syspulse.sh`.
2. Monitor **CPU, RAM, swap, disk, load average, and processes** using Linux interfaces (`/proc`, `ps`, `df`).
3. Support **interactive menus** and **non-interactive flags** (`--audit`, `--report`, `--watch`, `--snapshot`) for cron and grading scripts.
4. Persist **logs** (`logs/syspulse.log`) and **diagnostic reports** (`reports/syspulse_report_*.{txt,md}`).
5. Demonstrate **safe shell practice**: `set -u`, input validation, protected PIDs, config backup on edit.

---

## 4. Feature scope (implemented)

| # | Feature | Module / file | Menu or CLI |
|---|---------|---------------|-------------|
| 1 | CPU & memory dashboard | `cpu_mem.sh` | Menu **1**; `cpu-mem` |
| 2 | Disk & I/O | `disk_io.sh` | Menu **2**; `disk` |
| 3 | Process manager | `processes.sh` | Menu **3**; `processes` |
| 4 | Health audit & reports | `alerts_report.sh` | Menu **4**; `--audit`, `--report` |
| 5 | Full snapshot | `alerts_report.sh` | Menu **5**; `--snapshot` |
| — | Live watch | `syspulse.sh` | `--watch [sec]` |

---

## 5. Technical architecture

```
syspulse.sh  →  lib/common.sh  →  config/syspulse.conf
                    ↓
    cpu_mem.sh | disk_io.sh | processes.sh | alerts_report.sh
                    ↓
              logs/   reports/
```

[Fill in: optional diagram image path or draw in report.]

**Environment:** Bash 4+, Linux or WSL; packages: `procps`, optional `sysstat`.

---

## 6. Sample test plan (proposal stage)

| Test ID | Feature / input | Expected behavior | Status (pre-demo) |
|---------|-----------------|-------------------|-------------------|
| T-01 | `./syspulse.sh --help` | Exit 0; usage lists flags | [Fill in: Pass/Fail] |
| T-02 | Menu **1** snapshot | CPU %, RAM bar, load averages | [Fill in] |
| T-03 | Menu **2** disk overview | `df` table; highlights over threshold | [Fill in] |
| T-04 | Menu **3** top CPU | Sorted list length = `TOP_PROC_COUNT` | [Fill in] |
| T-05 | Menu **4** health audit | Prints HEALTHY/WARNING/CRITICAL | [Fill in] |
| T-06 | `--report md` | Non-empty `.md` under `reports/` | [Fill in] |
| T-07 | Invalid PID inspect | Error message; exit ≠ 0; no crash | [Fill in] |
| T-08 | `tests/run_tests.sh` | All automated tests pass | [Fill in] |

---

## 7. Milestones

| Week | Milestone | Owner |
|------|-----------|-------|
| [Fill in] | Repository scaffold, `common.sh` | [Fill in: name] |
| [Fill in] | CPU/RAM + disk modules | [Fill in: name] |
| [Fill in] | Process + alerts modules | [Fill in: name] |
| [Fill in] | CLI integration + README | [Fill in: name] |
| [Fill in] | Tests, docs, proposal & demo | [Fill in: team] |

---

## 8. Risks and mitigations

| Risk | Impact | Mitigation |
|------|--------|------------|
| Heterogeneous `ps` output | Broken columns | Field-specific `ps -eo` + fallback |
| Accidental `kill` | System instability | Protected PIDs, y/N confirmations |
| Invalid config edit | Corrupt `syspulse.conf` | `.bak` + atomic `mktemp` + `mv` |
| Missing `/proc` (non-Linux) | Empty metrics | Document WSL/Linux requirement; tests skip paths |

---

## 9. Repository

**URL:** [Fill in: GitHub or Origin repository link]  
**Branching model:** [Fill in: e.g., `main` + feature branches]  
**Submission tag:** [Fill in: e.g., `v1.0-submission`]

---

## 10. References

1. Linux Programmer's Manual — `proc(5)`, `ps(1)`, `df(1)`, signal(7)  
2. [Fill in: course slides / textbook chapter]  
3. GNU Bash manual — loops, arrays, `set -u`, traps  

---

## 11. Instructor sign-off (if required)

**Approved:** [Fill in: signature / initials] **Date:** [Fill in]
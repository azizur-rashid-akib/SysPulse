# CSE 210 — Final Project Report (Outline & Draft)

Complete each section for the PDF submission. Replace every `[Fill in: …]` placeholder.

---

## Title page

| Field | Content |
|-------|---------|
| Title | SysPulse Monitor — Modular Linux System & Process Monitoring Toolkit |
| Course | [Fill in: CSE 210 + section] |
| Team | SysPulse Monitor (3 members) |
| Members | Md. Monirul Hasan (20255103087); Abdul Waddud Rihan (20245103111); Ferdous Srabon (20255103276) |
| Date | [Fill in: submission date] |
| Instructor | [Fill in: name] |

---

## Abstract (optional, 150 words)

[Fill in: One paragraph summarizing problem, approach (modular Bash, `/proc`), key features (audit, reports, process control), and outcome (passing automated tests + demo).]

---

## 1. Introduction

### 1.1 Motivation

[Fill in: Why monitoring belongs in an OS course; connection to kernel interfaces and resource management.]

### 1.2 Goals

- [Fill in: measurable goal 1 — e.g., five monitoring subsystems in one menu]
- [Fill in: goal 2 — configurable thresholds in a single file]
- [Fill in: goal 3 — automation via CLI for cron]

### 1.3 Scope and limitations

[Fill in: Linux/WSL only; no GUI; no long-term metrics database; load heuristic vs configurable threshold.]

---

## 2. Project features (user view)

### 2.1 Interactive menu map

| Key | Feature | Primary functions |
|-----|---------|-------------------|
| 1 | CPU & Memory Monitor | `cpu_mem_dashboard` snapshot/watch |
| 2 | Disk & I/O Monitor | `disk_io_menu` |
| 3 | Process Manager | `processes_menu` |
| 4 | Health, Alerts & Reports | `alerts_report_menu` |
| 5 | Quick full snapshot | `syspulse_quick_full_snapshot` |

### 2.2 CLI automation

| Flag | Behavior |
|------|----------|
| `--help` | Usage |
| `--snapshot` | Combined metrics + top processes + audit |
| `--audit` | `run_health_audit` |
| `--report [txt\|md]` | `generate_system_report` |
| `--watch [sec]` | Full-system refresh loop |

[Fill in: 1–2 sentences per feature describing what the grader should see.]

---

## 3. Implementation details

### 3.1 File structure

Reference repository tree in `README.md` (`syspulse.sh`, `lib/`, `modules/`, `config/`, `tests/`, `docs/`, `scripts/`).

### 3.2 Module responsibilities

| File | Responsibility | Key functions |
|------|----------------|---------------|
| `lib/common.sh` | Config, logging, validation | `syspulse_load_config`, `log_alert`, `log_info` |
| `modules/cpu_mem.sh` | CPU/RAM | `calculate_cpu_usage`, `get_memory_info`, `cpu_mem_dashboard` |
| `modules/disk_io.sh` | Disk/I/O | `check_disk_usage`, `check_large_files`, `check_disk_io` |
| `modules/processes.sh` | Processes | `list_top_processes`, `inspect_process`, `manage_process_signal` |
| `modules/alerts_report.sh` | Audit/reports | `run_health_audit`, `generate_system_report`, `configure_thresholds` |

### 3.3 Design highlights

[Fill in: Bullet list on `set -u`, no `set -e` in menus, traps, associative config array, fallbacks.]

### 3.4 Code excerpts

**Excerpt 1 — CPU delta ([Fill in: file:lines]):**  
```bash
[Fill in: paste short snippet]
```

**Excerpt 2 — Health status ([Fill in: file:lines]):**  
```bash
[Fill in: paste short snippet]
```

---

## 4. Screenshot capture checklist

Save images as `docs/screenshots/NN-description.png` (create folder before capture).

| # | Screenshot title | How to capture | Shown in report section |
|---|------------------|----------------|-------------------------|
| S-01 | Main menu | `./syspulse.sh` → menu visible | §2.1 |
| S-02 | CPU/RAM snapshot | Menu **1** → snapshot | §2.1 |
| S-03 | CPU/RAM watch | Menu **1** → watch, 3s interval | §2.1 |
| S-04 | Unicode resource bars | Same as S-02 (crop bars) | §3.3 |
| S-05 | Disk usage table | Menu **2** → option **1** | §2.1 |
| S-06 | Disk I/O stats | Menu **2** → option **2** | §2.1 |
| S-07 | Large file finder | Menu **2** → option **3** with `/var/log` + `50M` | §2.1 |
| S-08 | Top CPU processes | Menu **3** → option **1** | §2.1 |
| S-09 | Process inspect | Menu **3** → inspect valid PID | §2.1 |
| S-10 | Health audit banner | Menu **4** → option **1** or `--audit` | §2.2 |
| S-11 | Report path message | Menu **4** → report TXT or `--report md` | §2.2 |
| S-12 | Log viewer | Menu **4** → view logs | §2.2 |
| S-13 | Threshold editor | Menu **4** → configure (show backup message) | §3.3 |
| S-14 | Quick snapshot | Menu **5** or `--snapshot` | §2.2 |
| S-15 | CLI help | `./syspulse.sh --help` | §2.2 |
| S-16 | Automated tests | `./tests/run_tests.sh` all PASS | §5 |
| S-17 | Verification script | `./scripts/verify_submission.sh` | §5 |

**Checklist before PDF export:**

- [ ] [Fill in: All 17 screenshots captured and labeled]
- [ ] [Fill in: No student PII in terminal history]
- [ ] [Fill in: Font size readable when embedded in PDF]

---

## 5. Testing

### 5.1 Automated regression

```bash
./tests/run_tests.sh
./scripts/verify_submission.sh
```

[Fill in: paste summarized output — pass count, date, environment (WSL distro / kernel).]

### 5.2 Sample test case table (complete for report)

| Test ID | Feature / input | Expected behavior | Actual result | Status |
|---------|-----------------|-------------------|---------------|--------|
| T-01 | `./syspulse.sh --help` | Exit 0; documents `--snapshot`, `--audit`, `--report` | [Fill in] | [Fill in: Pass/Fail] |
| T-02 | `syspulse_is_percent_1_100 101` | Returns false (validator) | [Fill in] | [Fill in] |
| T-03 | `inspect_process abc` | Error message; exit 1 | [Fill in] | [Fill in] |
| T-04 | `inspect_process 99999999` | PID not found; exit 1 | [Fill in] | [Fill in] |
| T-05 | `./syspulse.sh --report txt` | Non-empty `reports/*.txt` | [Fill in] | [Fill in] |
| T-06 | `./syspulse.sh --report md` | Non-empty `reports/*.md` | [Fill in] | [Fill in] |
| T-07 | `generate_system_report xml` | Error; exit 1 | [Fill in] | [Fill in] |
| T-08 | Menu **3** signal cancel | No signal sent on `n` | [Fill in] | [Fill in] |
| T-09 | Protected PID 1 signal | Blocked unless override | [Fill in] | [Fill in] |
| T-10 | `configure_thresholds` cancel | Config unchanged | [Fill in] | [Fill in] |
| T-11 | `bash -n` all `*.sh` | No syntax errors | [Fill in] | [Fill in] |
| T-12 | `tests/run_tests.sh` | 0 failures | [Fill in] | [Fill in] |

### 5.3 Manual exploratory tests

[Fill in: 2–3 paragraphs on stress cases — full disk simulation, high CPU load, permission denied on `/root`.]

---

## 6. GitHub repository

| Item | Detail |
|------|--------|
| URL | [Fill in: repository link] |
| Default branch | [Fill in: main] |
| README | Setup, menu map, CLI, testing, verification |
| Tags | [Fill in: submission tag name] |
| `.gitignore` | Ignores runtime logs/reports; keeps `.gitkeep` |

[Fill in: Screenshot or link to commit history showing module milestones.]

---

## 7. Individual contributions

Use the same names/IDs as the proposal. **Percentages must total 100%** if required by syllabus.

| Member | Student ID | Modules / files | Testing & docs | % effort |
|--------|------------|-------------------|----------------|----------|
| Md. Monirul Hasan | 20255103087 | `syspulse.sh`, `lib/common.sh`, `cpu_mem.sh` | README, report coordination, `verify_submission.sh` | [Fill in: %] |
| Abdul Waddud Rihan | 20245103111 | `disk_io.sh` | Disk/I/O testing, screenshots S-05–S-07 | [Fill in: %] |
| Ferdous Srabon | 20255103276 | `processes.sh`, `alerts_report.sh`, `tests/run_tests.sh` | Health audit, reports, automated tests | [Fill in: %] |
| **Total** | | | | **100%** |

**Narrative (2–3 sentences per member):**  
[Fill in: Describe specific commits or PRs each person owned.]

---

## 8. Challenges and limitations

| Challenge | What we tried | Outcome |
|-----------|---------------|---------|
| [Fill in: e.g., BusyBox `ps`] | [Fill in: fallback format] | [Fill in] |
| [Fill in: e.g., WSL vs Linux paths] | [Fill in] | [Fill in] |
| [Fill in: e.g., `kill` permissions] | [Fill in: UI warnings] | [Fill in] |

**Known limitations:**

- [Fill in: list 3–5 bullets — no historical graphs, load heuristic, etc.]

---

## 9. Conclusion

[Fill in: Restate objectives, state whether met, what you learned about OS interfaces and Bash engineering, optional future work (JSON export, systemd timer, email hooks).]

---

## 10. References

1. `man 5 proc`  
2. `man 1 ps`, `man 1 df`  
3. GNU Bash Reference Manual  
4. [Fill in: course materials]  

---

## Appendix A — Config sample

[Attach or excerpt `config/syspulse.conf.example`.]

## Appendix B — Sample report excerpt

[Paste first 30 lines of a generated `syspulse_report_*.md`.]

## Appendix C — Test log

[Paste output of `tests/run_tests.sh` and `scripts/verify_submission.sh`.]
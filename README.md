# SysPulse Monitor

**CSE 210 — Operating Systems Lab — System Monitoring Tool**

Modular Bash CLI for CPU, memory, disk, process monitoring, health audits, and diagnostic reports—with an interactive menu and automation-friendly flags.

## Requirements

- **Linux** or **WSL** (uses `/proc`, `free`, `df`, `ps`; optional `mpstat` / `top` / `iostat`)
- **Bash 4+** (associative arrays)
- Recommended: `procps`, `sysstat`, `find`, `grep`, `awk`

## Directory structure

```text
SysPulse Monitor/
├── syspulse.sh                 # Main executable
├── config/
│   ├── syspulse.conf           # Active thresholds & paths
│   └── syspulse.conf.example   # Documented reference copy
├── lib/
│   └── common.sh               # Validation, config, logging, colors
├── modules/
│   ├── cpu_mem.sh              # CPU/RAM dashboard
│   ├── disk_io.sh              # Disk & I/O
│   ├── processes.sh            # Process manager
│   └── alerts_report.sh        # Audit, reports, log tools
├── tests/
│   └── run_tests.sh            # Automated regression tests
├── scripts/
│   └── verify_submission.sh    # Pre-submit smoke checks (syntax, tests, artifacts)
├── docs/
│   ├── project_proposal.md       # Submitted team proposal (filled)
│   ├── proposal_template.md    # Blank proposal template
│   └── report_outline.md       # Final PDF report outline
├── logs/                       # Runtime log (gitignored contents)
└── reports/                    # Generated reports (gitignored contents)
```

## Setup (Linux / WSL)

```bash
cd "SysPulse Monitor"
chmod +x syspulse.sh tests/run_tests.sh scripts/verify_submission.sh
cp config/syspulse.conf.example config/syspulse.conf   # if starting fresh
./syspulse.sh --help
./tests/run_tests.sh
```

On Windows without WSL, edit files in the IDE but **run** scripts in WSL or a Linux lab VM.

## Configuration & thresholds

Edit `config/syspulse.conf` (see `config/syspulse.conf.example` for comments on every key):

| Key | Description |
|-----|-------------|
| `CPU_THRESHOLD` | Alert when CPU % ≥ value (1–100) |
| `RAM_THRESHOLD` | Alert when RAM % ≥ value (1–100) |
| `DISK_THRESHOLD` | Alert when any monitored mount Use% ≥ value (1–100) |
| `TOP_PROC_COUNT` | Default process list length |
| `REFRESH_INTERVAL` | Default watch/dashboard refresh (seconds) |
| `LOG_PATH` | Log file (relative to project root or absolute) |
| `REPORT_PATH` | Report output directory |

**Interactive edit:** main menu → **4) Health Audit, Alerts & Reports** → **Configure alert thresholds** (creates `syspulse.conf.bak.<timestamp>` before saving).

**Custom config file:**

```bash
./syspulse.sh -c /path/to/syspulse.conf --audit
```

## Usage

### Interactive menu

```bash
./syspulse.sh
```

| Option | Action |
|--------|--------|
| **1** | CPU & Memory Monitor (snapshot or watch) |
| **2** | Disk & I/O Monitor (sub-menu) |
| **3** | Process Manager (sub-menu) |
| **4** | Health Audit, Alerts & Reports (sub-menu) |
| **5** | Quick full system snapshot |
| **0** | Exit |

### CLI flags (automation / cron)

| Flag | Description |
|------|-------------|
| `--help` / `-h` | Usage and flags |
| `--snapshot` | Full snapshot to stdout |
| `--audit` | Health audit (HEALTHY / WARNING / CRITICAL) |
| `--report [txt\|md]` | Write report under `reports/` (default `txt`) |
| `--watch [sec]` | Live full-system refresh (default from config) |
| `-c FILE` | Alternate config |
| `-i SEC` / `--interval SEC` | Same as `--watch SEC` |

Examples:

```bash
./syspulse.sh --audit
./syspulse.sh --report md
./syspulse.sh --watch 10
./syspulse.sh --snapshot
```

### Legacy subcommands

Still supported for scripts: `status`, `cpu-mem`, `disk`, `processes`, `alerts`, `report`, `watch`, `deps`, `config`, `help`.

## Testing

From the project root:

```bash
chmod +x tests/run_tests.sh
./tests/run_tests.sh
```

The runner checks:

- `syspulse.sh --help` exit status and usage text  
- Validators in `lib/common.sh` (and disk size tokens)  
- `bash -n` and `source` for all shell modules  
- `--report txt` and `--report md` into a **temporary** directory (cleaned on exit)  
- Invalid PIDs / bad report format / out-of-range percentages fail safely  

Exit code **0** = all passed; **1** = one or more failures.

## Final submission verification

Run this sequence on **Linux or WSL** from the project root before uploading to GitHub or submitting the PDF:

```bash
# 1) One-shot script (recommended)
chmod +x scripts/verify_submission.sh
./scripts/verify_submission.sh
```

**Manual equivalent** (same checks the script performs):

```bash
# Repository state
git status

# Syntax on every shell script
find . -name '*.sh' -print0 | xargs -0 -I{} bash -n "{}"

# Regression tests (uses isolated temp dirs; no stray files under tests/)
./tests/run_tests.sh

# Optional: generate sample deliverables for the report appendix
./syspulse.sh --report txt
./syspulse.sh --audit

# Inspect runtime outputs (may be empty until you run the tool)
ls -la reports/
ls -la logs/

# Ensure no leftover test/config temp files
ls tests/.tmp_syspulse_* 2>/dev/null && echo "Remove stray test temps before submit"
ls config/syspulse.conf.tmp.* 2>/dev/null && echo "Remove stray config temps"
```

**Pre-submit checklist**

- [ ] `docs/project_proposal.md` reviewed; `docs/report_outline.md` completed (date, instructor, effort %, screenshots)
- [ ] Screenshots captured per `docs/report_outline.md` §4
- [ ] `config/syspulse.conf.example` present; secrets not committed
- [ ] `./scripts/verify_submission.sh` exits **0**

## Design notes

- **`set -u`** on the entry point and library/modules (menus avoid **`set -e`** so bad input is handled gracefully).
- **`trap`** on EXIT/INT/TERM stops watch loops and restores the terminal.
- Reports and alerts use `logs/syspulse.log`; generated files land in `reports/`.
- See `docs/proposal_template.md` and `docs/report_outline.md` for course submission drafts.

## License / course use

Educational use for CSE 210. Extend under `modules/`; update this README if you change menu numbers or CLI contracts.
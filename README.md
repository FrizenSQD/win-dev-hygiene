# win-dev-hygiene

[![CI](https://github.com/FrizenSQD/win-dev-hygiene/actions/workflows/ci.yml/badge.svg)](https://github.com/FrizenSQD/win-dev-hygiene/actions/workflows/ci.yml)
[![PowerShell 5.1 & 7+](https://img.shields.io/badge/PowerShell-5.1%20%7C%207%2B-5391FE?logo=powershell&logoColor=white)](https://learn.microsoft.com/powershell/)
[![Dependencies](https://img.shields.io/badge/dependencies-zero-22c55e.svg)](#installation)
[![License: MIT](https://img.shields.io/badge/License-MIT-38bdf8.svg)](LICENSE)

**Native Windows developer disk space analyzer, anchor-validated stale artifact scanner, standalone HTML treemap/chart dashboard generator, and safe dry-run-by-default cleaner.**

Works out of the box on both **Windows PowerShell 5.1** (`powershell.exe`) and **PowerShell 7+** (`pwsh`) with **zero external modules or PowerShell Gallery dependencies**.

---

## Why This Exists in 2026

Modern polyglot Windows workstations routinely accumulate tens of gigabytes of forgotten build outputs and caches across AI/ML Python virtual environments (`.venv`, `uv` caches), Rust incremental `target/` trees, Next.js/Turborepo/Vite build caches (`.next`, `.turbo`, `.vite`), Node `node_modules`, .NET `bin`/`obj`, Go module caches, and Maven/Gradle repositories.

Generic disk cleaners are risky for developers: they either miss toolchain-specific bloat or blindly delete folders named `target`, `build`, or `bin` that contain real code, or worse, traverse Windows directory junctions and delete data outside the project tree.

**win-dev-hygiene** solves this with:
- **Anchor-validated detection**: A directory is only classified as a project artifact when its corresponding project anchor file exists nearby (e.g., `node_modules` next to `package.json`, Rust `target` next to `Cargo.toml`, Maven `target` next to `pom.xml`, .NET `bin`/`obj` next to `*.csproj`/`*.fsproj`).
- **Reparse-point safety**: Never traverses symbolic links, directory junctions, or mount points during sizing, scanning, or cleanup. Nested links inside deleted artifacts are unlinked safely without touching external targets.
- **Safe-by-default cleanup**: Runs in `DryRun` mode unless `-Apply` / `--apply` is explicitly provided, backed by multi-layer path guardrails.

---

## Key Features

- **Curated 2026 Ecosystem Catalog**:
  - **Node**: `node_modules` (`package.json`)
  - **Rust**: `target` (`Cargo.toml`)
  - **Python**: `.venv`, `venv`, `__pycache__`, `.pytest_cache`, `.mypy_cache`, `.ruff_cache` (`pyproject.toml`, `requirements*.txt`, `setup.py`, `uv.lock`, `pyvenv.cfg`, `*.py`)
  - **WebBuild**: `.next`, `.nuxt`, `.turbo`, `.parcel-cache`, `.vite`, `.svelte-kit` (`package.json`, framework config files)
  - **.NET**: `bin`, `obj` (`*.csproj`, `*.fsproj`, `*.vbproj`)
  - **Java**: `.gradle`, `build` (`build.gradle*`), `target` (`pom.xml`)
  - **Go**: `dist`, `coverage` (`go.mod`)
- **Read-Only Global User Cache Auditor (`Get-DevGlobalCaches`)**:
  - Audits exact sizes across npm, pnpm, yarn, Cargo (`registry/cache`, `registry/src`, `git`), Go (`GOCACHE`, `GOMODCACHE`), pip, uv, NuGet (`packages`, `v3-cache`), Maven (`.m2/repository`), Gradle (`~/.gradle/caches`), and `%TEMP%` developer build directories.
- **Standalone Dark HTML Dashboard (`Export-DevHygieneReport`)**:
  - Single-file offline HTML report (zero CDN links, zero external fonts/scripts).
  - KPI summary cards (Total Reclaimable, Detected Artifacts/Projects, Top Ecosystem, Files Indexed).
  - Inline SVG horizontal ecosystem bar chart + clickable inline SVG proportional space treemap.
  - Interactive sortable and filterable table (pure vanilla JS) with checkboxes that dynamically generate copy-ready PowerShell cleanup commands.
  - Also exports structured **JSON** and **CSV** reports.
- **Multi-Layer Guardrails (`Clear-DevArtifacts`)**:
  - Dry-run by default; supports standard PowerShell `-WhatIf` and `-Confirm` (`SupportsShouldProcess`).
  - Explicitly refuses drive roots (`C:\`), Windows/system directories (`C:\Windows`, `Program Files`, `ProgramData`), user profile roots (`%USERPROFILE%`, `Desktop`, `Documents`, `.ssh`, `.aws`, etc.), VCS folders (`.git`, `.hg`, `.svn`), reparse points/junctions, and arbitrary non-artifact folders.
  - Skips global caches by default so you can clean them via native package manager commands (`npm cache clean`, `go clean -cache`, `uv cache clean`, etc.).

---

## Installation

### Option 1: Clone or Download Release Zip

```powershell
git clone https://github.com/FrizenSQD/win-dev-hygiene.git
cd win-dev-hygiene
Import-Module .\WinDevHygiene\WinDevHygiene.psd1
```

Or extract `win-dev-hygiene-v1.0.0.zip` from [GitHub Releases](https://github.com/FrizenSQD/win-dev-hygiene/releases) into your PowerShell modules folder:

```powershell
$moduleDest = Join-Path (Split-Path $PROFILE) 'Modules\WinDevHygiene'
Copy-Item -Path .\WinDevHygiene\* -Destination $moduleDest -Recurse -Force
Import-Module WinDevHygiene
```

### Option 2: Direct CLI Wrapper (No Module Install Required)

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\bin\win-dev-hygiene.ps1 --help
```

---

## Usage Examples

### PowerShell Module Cmdlets

```powershell
Import-Module .\WinDevHygiene\WinDevHygiene.psd1

# 1. Scan workspaces for stale artifacts (>= 30 days old, >= 50 MB)
Invoke-DevDiskScan -Path C:\Projects, D:\Work -MinAgeDays 30 -MinSizeMB 50 -Format Table

# 2. Focus on Rust and Node projects and include global package caches
$scan = Invoke-DevDiskScan -Path C:\Projects -Ecosystem Rust,Node -IncludeGlobalCaches

# 3. Export a standalone interactive HTML dashboard (or JSON / CSV)
$scan | Export-DevHygieneReport -OutputPath .\dev-hygiene-report.html -ScannedPaths C:\Projects
$scan | Export-DevHygieneReport -OutputPath .\dev-hygiene-report.json
$scan | Export-DevHygieneReport -OutputPath .\dev-hygiene-report.csv

# 4. Audit global caches only (strictly read-only)
Get-DevGlobalCaches -Format Table

# 5. Preview cleanup safely (DryRun is the default — zero files deleted)
Invoke-DevDiskScan -Path C:\Projects -MinAgeDays 30 | Clear-DevArtifacts

# 6. Apply cleanup to validated stale project artifacts
Invoke-DevDiskScan -Path C:\Projects -MinAgeDays 30 | Clear-DevArtifacts -Apply

# 7. Inspect built-in artifact rules and anchor requirements
Get-DevArtifactCatalog -Scope Project | Format-Table Ecosystem, Name, RiskLevel, AnchorFiles -AutoSize
```

### CLI Wrapper (`bin/win-dev-hygiene.ps1`)

```powershell
# Scan workspace and display formatted table
.\bin\win-dev-hygiene.ps1 scan C:\Projects --min-age 30 --ecosystem Rust,Node

# Scan and output machine-readable JSON
.\bin\win-dev-hygiene.ps1 scan C:\Projects --include-caches --format json

# Inspect global user package caches
.\bin\win-dev-hygiene.ps1 caches --format table

# Generate standalone HTML dashboard report
.\bin\win-dev-hygiene.ps1 report C:\Projects --include-caches --output .\hygiene-report.html

# Preview cleanup (safe dry-run by default)
.\bin\win-dev-hygiene.ps1 clean C:\Projects --min-age 30 --dry-run

# Execute validated cleanup
.\bin\win-dev-hygiene.ps1 clean C:\Projects --min-age 30 --apply
```

---

## Architecture Overview

```text
win-dev-hygiene/
├── WinDevHygiene/
│   ├── WinDevHygiene.psd1          # PowerShell 5.1 & 7+ module manifest (v1.0.0)
│   ├── WinDevHygiene.psm1          # Deterministic module loader exporting Public cmdlets
│   ├── Private/
│   │   ├── ArtifactCatalog.ps1     # Curated 2026 artifact rules, anchor matcher & global cache registry
│   │   ├── DirectorySize.ps1       # Iterative .NET directory metrics engine (reparse-point safe)
│   │   ├── SafetyGuard.ps1         # Multi-layer path guardrails & junction-safe recursive deleter
│   │   ├── Formatting.ps1          # Invariant-culture byte/number formatters & HTML escaping
│   │   └── HtmlReport.ps1          # Standalone dark HTML dashboard (SVG bar chart, SVG treemap, JS)
│   └── Public/
│       ├── Invoke-DevDiskScan.ps1      # Workspace scanner with age/size/ecosystem/depth filters
│       ├── Get-DevGlobalCaches.ps1     # Read-only global cache size discovery
│       ├── Export-DevHygieneReport.ps1 # HTML, JSON, and CSV report exporter
│       ├── Clear-DevArtifacts.ps1      # Safe-by-default cleaner (DryRun / -WhatIf / -Apply)
│       └── Get-DevArtifactCatalog.ps1  # Catalog inspection cmdlet
├── bin/
│   └── win-dev-hygiene.ps1         # POSIX-flag CLI wrapper (scan, caches, report, clean, catalog)
├── tests/
│   └── Run-Tests.ps1               # Zero-dependency native PowerShell test harness (24 tests)
└── .github/workflows/ci.yml        # GitHub Actions matrix (Windows PowerShell 5.1 & PowerShell 7+)
```

---

## Running Tests

The test suite has zero external dependencies (no Pester version friction) and runs real filesystem, Windows directory junction, guardrail, HTML/JSON/CSV export, and CLI end-to-end tests inside isolated temporary sandboxes:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tests\Run-Tests.ps1
```

On PowerShell 7+:

```powershell
pwsh -NoProfile -File .\tests\Run-Tests.ps1
```

---

## License

MIT License — Copyright (c) 2026 [Timur Tugarin (@FrizenSQD)](https://github.com/FrizenSQD). See [LICENSE](LICENSE) for details.

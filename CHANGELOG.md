# Changelog

All notable changes to **win-dev-hygiene** will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.0.0] - 2026-12-06

### Added
- **PowerShell Module (`WinDevHygiene`)** compatible with both Windows PowerShell 5.1 (`Desktop`) and PowerShell 7+ (`Core`) with zero external dependencies.
- **Anchor-Validated Project Artifact Scanner (`Invoke-DevDiskScan`)** covering Node (`node_modules`), Rust (`target`), Python (`.venv`, `venv`, `__pycache__`, `.pytest_cache`, `.mypy_cache`, `.ruff_cache`), WebBuild (`.next`, `.nuxt`, `.turbo`, `.parcel-cache`, `.vite`, `.svelte-kit`), .NET (`bin`, `obj`), Java/Maven/Gradle (`.gradle`, `build`, `target`), and Go (`dist`, `coverage`). Requires nearby project anchor files to prevent false positives.
- **Global User Package Cache Discovery (`Get-DevGlobalCaches`)** for read-only size auditing of npm, pnpm, yarn, Cargo, Go build/mod, pip, uv, NuGet, Maven, Gradle, and `%TEMP%` developer build directories.
- **Reparse-Point-Safe Directory Metrics Engine** using iterative `.NET` filesystem traversal that never follows symbolic links, directory junctions, or mount points.
- **Standalone Dark HTML Dashboard Exporter (`Export-DevHygieneReport`)** with KPI cards, inline SVG horizontal bar chart, inline SVG proportional space treemap, interactive sortable/filterable vanilla JS table, XSS-safe escaping, and copy-ready PowerShell cleanup commands. Also supports JSON and CSV export.
- **Safe-by-Default Artifact Cleaner (`Clear-DevArtifacts`)** operating in DryRun mode unless `-Apply` is explicitly specified, supporting `-WhatIf`/`SupportsShouldProcess`, multi-layer path guardrails (refusing system roots, `C:\Windows`, user profile roots, `.git`, reparse points, and unanchored directories), and junction-safe recursive deletion.
- **CLI Wrapper (`bin/win-dev-hygiene.ps1`)** supporting `scan`, `caches`, `report`, `clean`, `catalog`, `--version`, and `--help`.
- **Zero-Dependency Native Test Suite (`tests/Run-Tests.ps1`)** with 24 automated unit, guardrail, junction-safety, report, and CLI integration tests, plus GitHub Actions CI matrix on Windows PowerShell 5.1 and PowerShell 7+.

<#
.SYNOPSIS
    CLI wrapper for WinDevHygiene - Native Windows Developer Disk Space Analyzer & Safe Cleaner.
.DESCRIPTION
    Supports subcommands: scan, caches, report, clean, catalog, --version, --help.
    Compatible with Windows PowerShell 5.1 and PowerShell 7+.
#>
param(
    [Parameter(ValueFromRemainingArguments = $true)]
    [string[]]$CliArgs
)

$ErrorActionPreference = 'Stop'

$scriptVersion = '1.0.0'
$repoRoot = Split-Path -Parent $PSScriptRoot
$manifestPath = Join-Path -Path (Join-Path -Path $repoRoot -ChildPath 'WinDevHygiene') -ChildPath 'WinDevHygiene.psd1'

function Show-Usage {
    $helpText = @"
win-dev-hygiene v$scriptVersion
Native Windows developer disk space analyzer, stale artifact scanner, HTML report generator, and safe cleaner.

USAGE:
  win-dev-hygiene.ps1 <command> [paths...] [options]

COMMANDS:
  scan      Scan one or more workspace directories for stale developer artifacts
  caches    Inspect global user package caches (read-only: npm, pnpm, cargo, go, pip, uv, nuget, maven, gradle)
  report    Generate a standalone dark HTML dashboard (SVG charts + treemap), JSON, or CSV report
  clean     Preview (dry-run by default) or safely remove validated stale project artifacts
  catalog   Display built-in project artifact rules and anchor files

GLOBAL OPTIONS:
  --help, -h       Show this help text
  --version, -v    Print version and exit

SCAN / REPORT / CLEAN OPTIONS:
  --min-age <days>           Minimum artifact age in days (default: 0)
  --min-size <mb>            Minimum artifact size in MB (default: 0)
  --ecosystem <list>         Comma-separated ecosystems (Node,Rust,Python,WebBuild,DotNet,Java,Go)
  --max-depth <n>            Maximum directory recursion depth (default: 6)
  --include-caches           Include read-only global package caches (scan / report)
  --exclude <path>           Exclude a directory path (repeatable)
  --format <fmt>             Output format:
                               scan / caches : table | json | csv   (default: table)
                               report        : html  | json | csv   (auto-detected from --output)
                               clean         : table | json         (default: table)

REPORT OPTIONS:
  --output, -o <file>        Output file path (required for report)
  --title <text>             Custom HTML/JSON report title

CACHES OPTIONS:
  --include-missing          Include cache paths that do not exist on disk

CLEAN OPTIONS:
  --dry-run                  Preview planned deletions without removing files (default)
  --apply                    Actually delete validated stale project artifacts (enforces all guardrails)

EXAMPLES:
  win-dev-hygiene.ps1 scan C:\Projects --min-age 30 --ecosystem Rust,Node
  win-dev-hygiene.ps1 caches --format table
  win-dev-hygiene.ps1 report C:\Projects --include-caches --output .\dev-hygiene.html
  win-dev-hygiene.ps1 clean C:\Projects --min-age 30 --dry-run
  win-dev-hygiene.ps1 clean C:\Projects --min-age 30 --apply
"@
    Write-Output $helpText
}

function Parse-CommandArguments {
    param(
        [string[]]$Tokens
    )

    $parsed = @{
        Positionals = New-Object 'System.Collections.Generic.List[string]'
        Flags       = @{}
        Repeatable  = @{
            exclude   = New-Object 'System.Collections.Generic.List[string]'
            ecosystem = New-Object 'System.Collections.Generic.List[string]'
        }
    }

    $valueOptions = @('--min-age', '--min-size', '--ecosystem', '--max-depth', '--format', '--output', '-o', '--title', '--exclude', '--scope')
    $switchOptions = @('--include-caches', '--include-missing', '--dry-run', '--apply', '--help', '-h', '--version', '-v')

    $i = 0
    while ($i -lt $Tokens.Count) {
        $tok = $Tokens[$i]

        if ($tok -like '--*=*') {
            $eqIdx = $tok.IndexOf('=')
            $optName = $tok.Substring(0, $eqIdx).ToLowerInvariant()
            $optVal = $tok.Substring($eqIdx + 1)

            if ($optName -eq '--exclude') {
                $parsed.Repeatable['exclude'].Add($optVal)
            }
            elseif ($optName -eq '--ecosystem') {
                $parsed.Repeatable['ecosystem'].Add($optVal)
            }
            elseif ($valueOptions -contains $optName) {
                $parsed.Flags[$optName] = $optVal
            }
            else {
                throw ("Unknown option: '{0}'" -f $optName)
            }
            $i++
            continue
        }

        $lower = $tok.ToLowerInvariant()
        if ($switchOptions -contains $lower) {
            $parsed.Flags[$lower] = $true
            $i++
            continue
        }

        if ($valueOptions -contains $lower) {
            if (($i + 1) -ge $Tokens.Count) {
                throw ("Option '{0}' requires a value." -f $tok)
            }
            $val = $Tokens[$i + 1]
            if ($lower -eq '--exclude') {
                $parsed.Repeatable['exclude'].Add($val)
            }
            elseif ($lower -eq '--ecosystem') {
                $parsed.Repeatable['ecosystem'].Add($val)
            }
            elseif ($lower -eq '-o') {
                $parsed.Flags['--output'] = $val
            }
            else {
                $parsed.Flags[$lower] = $val
            }
            $i += 2
            continue
        }

        if ($tok.StartsWith('-')) {
            throw ("Unknown option: '{0}'. Run with --help to see supported options." -f $tok)
        }

        $parsed.Positionals.Add($tok)
        $i++
    }

    return $parsed
}

function Parse-InvariantInt {
    param([string]$Text, [string]$OptionName)
    $outVal = 0
    if (-not [int]::TryParse($Text, [System.Globalization.NumberStyles]::Integer, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$outVal)) {
        throw ("Invalid integer for {0}: '{1}'" -f $OptionName, $Text)
    }
    return $outVal
}

function Parse-InvariantDouble {
    param([string]$Text, [string]$OptionName)
    $outVal = 0.0
    if (-not [double]::TryParse($Text, [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$outVal)) {
        throw ("Invalid number for {0}: '{1}'" -f $OptionName, $Text)
    }
    return $outVal
}

try {
    if ($null -eq $CliArgs -or $CliArgs.Count -eq 0) {
        Show-Usage
        exit 0
    }

    $first = $CliArgs[0].ToLowerInvariant()
    if ($first -eq '--help' -or $first -eq '-h' -or $first -eq 'help') {
        Show-Usage
        exit 0
    }
    if ($first -eq '--version' -or $first -eq '-v' -or $first -eq 'version') {
        Write-Output ("win-dev-hygiene {0}" -f $scriptVersion)
        exit 0
    }

    if (-not (Test-Path -LiteralPath $manifestPath)) {
        throw ("Module manifest not found at '{0}'." -f $manifestPath)
    }

    Import-Module -Name $manifestPath -Force -ErrorAction Stop

    $subArgs = @()
    if ($CliArgs.Count -gt 1) {
        $subArgs = @($CliArgs[1..($CliArgs.Count - 1)])
    }
    $parsed = Parse-CommandArguments -Tokens $subArgs

    if ($parsed.Flags.ContainsKey('--help') -or $parsed.Flags.ContainsKey('-h')) {
        Show-Usage
        exit 0
    }
    if ($parsed.Flags.ContainsKey('--version') -or $parsed.Flags.ContainsKey('-v')) {
        Write-Output ("win-dev-hygiene {0}" -f $scriptVersion)
        exit 0
    }

    switch ($first) {
        'scan' {
            $scanParams = @{}
            if ($parsed.Positionals.Count -gt 0) {
                $scanParams['Path'] = $parsed.Positionals.ToArray()
            }
            if ($parsed.Flags.ContainsKey('--min-age')) {
                $scanParams['MinAgeDays'] = Parse-InvariantInt -Text $parsed.Flags['--min-age'] -OptionName '--min-age'
            }
            if ($parsed.Flags.ContainsKey('--min-size')) {
                $scanParams['MinSizeMB'] = Parse-InvariantDouble -Text $parsed.Flags['--min-size'] -OptionName '--min-size'
            }
            if ($parsed.Flags.ContainsKey('--max-depth')) {
                $scanParams['MaxDepth'] = Parse-InvariantInt -Text $parsed.Flags['--max-depth'] -OptionName '--max-depth'
            }
            if ($parsed.Repeatable['ecosystem'].Count -gt 0) {
                $scanParams['Ecosystem'] = $parsed.Repeatable['ecosystem'].ToArray()
            }
            if ($parsed.Repeatable['exclude'].Count -gt 0) {
                $scanParams['ExcludePath'] = $parsed.Repeatable['exclude'].ToArray()
            }
            if ($parsed.Flags.ContainsKey('--include-caches')) {
                $scanParams['IncludeGlobalCaches'] = $true
            }

            $fmt = if ($parsed.Flags.ContainsKey('--format')) { $parsed.Flags['--format'] } else { 'Table' }
            $scanParams['Format'] = $fmt

            $output = Invoke-DevDiskScan @scanParams
            Write-Output $output
            exit 0
        }

        'caches' {
            $cacheParams = @{}
            if ($parsed.Repeatable['ecosystem'].Count -gt 0) {
                $cacheParams['Ecosystem'] = $parsed.Repeatable['ecosystem'].ToArray()
            }
            if ($parsed.Flags.ContainsKey('--min-size')) {
                $cacheParams['MinSizeMB'] = Parse-InvariantDouble -Text $parsed.Flags['--min-size'] -OptionName '--min-size'
            }
            if ($parsed.Flags.ContainsKey('--include-missing')) {
                $cacheParams['IncludeMissing'] = $true
            }
            $fmt = if ($parsed.Flags.ContainsKey('--format')) { $parsed.Flags['--format'] } else { 'Table' }
            $cacheParams['Format'] = $fmt

            $output = Get-DevGlobalCaches @cacheParams
            Write-Output $output
            exit 0
        }

        'report' {
            if (-not $parsed.Flags.ContainsKey('--output') -or [string]::IsNullOrWhiteSpace($parsed.Flags['--output'])) {
                throw 'The report command requires --output <file-path> (e.g., --output .\hygiene-report.html).'
            }

            $scanParams = @{ Format = 'Object' }
            $roots = if ($parsed.Positionals.Count -gt 0) { $parsed.Positionals.ToArray() } else { @((Get-Location).Path) }
            $scanParams['Path'] = $roots

            if ($parsed.Flags.ContainsKey('--min-age')) {
                $scanParams['MinAgeDays'] = Parse-InvariantInt -Text $parsed.Flags['--min-age'] -OptionName '--min-age'
            }
            if ($parsed.Flags.ContainsKey('--min-size')) {
                $scanParams['MinSizeMB'] = Parse-InvariantDouble -Text $parsed.Flags['--min-size'] -OptionName '--min-size'
            }
            if ($parsed.Flags.ContainsKey('--max-depth')) {
                $scanParams['MaxDepth'] = Parse-InvariantInt -Text $parsed.Flags['--max-depth'] -OptionName '--max-depth'
            }
            if ($parsed.Repeatable['ecosystem'].Count -gt 0) {
                $scanParams['Ecosystem'] = $parsed.Repeatable['ecosystem'].ToArray()
            }
            if ($parsed.Repeatable['exclude'].Count -gt 0) {
                $scanParams['ExcludePath'] = $parsed.Repeatable['exclude'].ToArray()
            }
            if ($parsed.Flags.ContainsKey('--include-caches')) {
                $scanParams['IncludeGlobalCaches'] = $true
            }

            $scanResults = @(Invoke-DevDiskScan @scanParams)

            $exportParams = @{
                InputObject  = $scanResults
                OutputPath   = $parsed.Flags['--output']
                ScannedPaths = $roots
            }
            if ($parsed.Flags.ContainsKey('--format')) {
                $exportParams['Format'] = $parsed.Flags['--format']
            }
            if ($parsed.Flags.ContainsKey('--title')) {
                $exportParams['Title'] = $parsed.Flags['--title']
            }

            $reportResult = Export-DevHygieneReport @exportParams
            Write-Output ("Report written: {0} ({1}, {2} item(s), {3} reclaimable, {4} bytes)" -f `
                $reportResult.OutputPath, `
                $reportResult.Format, `
                $reportResult.ItemCount, `
                $reportResult.TotalReclaimableFormatted, `
                $reportResult.FileSizeBytes)
            exit 0
        }

        'clean' {
            $scanParams = @{ Format = 'Object' }
            if ($parsed.Positionals.Count -gt 0) {
                $scanParams['Path'] = $parsed.Positionals.ToArray()
            }
            if ($parsed.Flags.ContainsKey('--min-age')) {
                $scanParams['MinAgeDays'] = Parse-InvariantInt -Text $parsed.Flags['--min-age'] -OptionName '--min-age'
            }
            if ($parsed.Flags.ContainsKey('--min-size')) {
                $scanParams['MinSizeMB'] = Parse-InvariantDouble -Text $parsed.Flags['--min-size'] -OptionName '--min-size'
            }
            if ($parsed.Flags.ContainsKey('--max-depth')) {
                $scanParams['MaxDepth'] = Parse-InvariantInt -Text $parsed.Flags['--max-depth'] -OptionName '--max-depth'
            }
            if ($parsed.Repeatable['ecosystem'].Count -gt 0) {
                $scanParams['Ecosystem'] = $parsed.Repeatable['ecosystem'].ToArray()
            }
            if ($parsed.Repeatable['exclude'].Count -gt 0) {
                $scanParams['ExcludePath'] = $parsed.Repeatable['exclude'].ToArray()
            }

            $scanResults = @(Invoke-DevDiskScan @scanParams)

            $cleanParams = @{
                InputObject = $scanResults
            }
            if ($parsed.Flags.ContainsKey('--dry-run')) {
                $cleanParams['DryRun'] = $true
            }
            if ($parsed.Flags.ContainsKey('--apply')) {
                $cleanParams['Apply'] = $true
            }

            $summary = Clear-DevArtifacts @cleanParams
            $fmt = if ($parsed.Flags.ContainsKey('--format')) { $parsed.Flags['--format'].ToLowerInvariant() } else { 'table' }

            if ($fmt -eq 'json') {
                Write-Output (ConvertTo-Json -InputObject $summary -Depth 6)
            }
            else {
                Write-Output ("Mode: {0}" -f $summary.Mode)
                if ($summary.Actions.Count -gt 0) {
                    $tbl = ($summary.Actions | Select-Object Status, Ecosystem, @{ Name = 'Size'; Expression = { $_.SizeFormatted } }, Path, Reason | Format-Table -AutoSize | Out-String).TrimEnd()
                    Write-Output $tbl
                }
                else {
                    Write-Output 'No matching artifacts found to clean.'
                }
                Write-Output ''
                if ($summary.Mode -eq 'Apply') {
                    Write-Output ("Summary: Deleted={0}, Blocked={1}, Skipped={2}, Failed={3}, Reclaimed={4}" -f `
                        $summary.DeletedCount, $summary.BlockedCount, $summary.SkippedCount, $summary.FailedCount, $summary.ReclaimedFormatted)
                }
                else {
                    Write-Output ("Summary (DryRun): WouldDelete={0}, Blocked={1}, Skipped={2}, PlannedReclaim={3} (pass --apply to delete)" -f `
                        $summary.WouldDeleteCount, $summary.BlockedCount, $summary.SkippedCount, $summary.PlannedFormatted)
                }
            }
            exit 0
        }

        'catalog' {
            $catParams = @{}
            if ($parsed.Flags.ContainsKey('--scope')) {
                $catParams['Scope'] = $parsed.Flags['--scope']
            }
            if ($parsed.Repeatable['ecosystem'].Count -gt 0) {
                $catParams['Ecosystem'] = $parsed.Repeatable['ecosystem'].ToArray()
            }
            $entries = @(Get-DevArtifactCatalog @catParams)
            $fmt = if ($parsed.Flags.ContainsKey('--format')) { $parsed.Flags['--format'].ToLowerInvariant() } else { 'table' }
            if ($fmt -eq 'json') {
                Write-Output (ConvertTo-Json -InputObject $entries -Depth 5)
            }
            else {
                $tbl = ($entries | Select-Object Scope, Ecosystem, Name, Category, RiskLevel, AnchorFiles | Format-Table -AutoSize | Out-String).TrimEnd()
                Write-Output $tbl
            }
            exit 0
        }

        default {
            throw ("Unknown command: '{0}'. Run 'win-dev-hygiene.ps1 --help' for usage." -f $CliArgs[0])
        }
    }
}
catch {
    [Console]::Error.WriteLine(('ERROR: {0}' -f $_.Exception.Message))
    exit 1
}

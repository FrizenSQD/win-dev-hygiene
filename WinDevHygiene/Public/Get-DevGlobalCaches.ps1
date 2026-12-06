function Get-DevGlobalCaches {
    <#
    .SYNOPSIS
        Discovers global Windows developer package caches and computes their exact sizes (read-only).
    .DESCRIPTION
        Scans standard and environment-overridden Windows cache locations for npm, pnpm, yarn,
        Cargo, Go build/mod caches, pip, uv, NuGet, Maven, Gradle, and temporary build directories.
        Strictly read-only and skips symbolic links and directory junctions.
    .PARAMETER Ecosystem
        Filter caches by ecosystem (e.g., Node, Rust, Go, Python, DotNet, Java).
    .PARAMETER MinSizeMB
        Only return caches whose size is greater than or equal to this threshold in MB.
    .PARAMETER IncludeMissing
        Include cache locations that do not currently exist on disk (with SizeBytes = 0).
    .PARAMETER CustomLocations
        Optional hashtable of custom cache names to paths (or config hashtables) for auditing or testing.
    .PARAMETER Format
        Output format: Object (default), Table, Json, or Csv.
    .EXAMPLE
        Get-DevGlobalCaches
    .EXAMPLE
        Get-DevGlobalCaches -Ecosystem Node,Rust -Format Table
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject[]])]
    param(
        [Parameter()]
        [string[]]$Ecosystem,

        [Parameter()]
        [ValidateRange(0, 1048576)]
        [double]$MinSizeMB = 0,

        [Parameter()]
        [switch]$IncludeMissing,

        [Parameter()]
        [hashtable]$CustomLocations,

        [Parameter()]
        [ValidateSet('Object', 'Table', 'Json', 'Csv')]
        [string]$Format = 'Object'
    )

    $ecoFilter = ConvertTo-NormalizedEcosystemList -Ecosystem $Ecosystem
    $minBytes = [int64][Math]::Round($MinSizeMB * 1MB)
    $definitions = Get-DevGlobalCacheDefinitions -CustomLocations $CustomLocations
    $referenceUtc = [datetime]::UtcNow
    $results = New-Object 'System.Collections.Generic.List[object]'

    foreach ($def in $definitions) {
        if ($ecoFilter.Count -gt 0 -and ($ecoFilter -notcontains $def.Ecosystem)) {
            continue
        }

        $exists = [System.IO.Directory]::Exists($def.Path)
        if (-not $exists -and -not $IncludeMissing) {
            continue
        }

        $metrics = $null
        if ($exists) {
            $metrics = Get-SafeDirectoryMetrics -Path $def.Path -ReferenceUtc $referenceUtc
            if ($metrics.IsReparsePoint) {
                continue
            }
            if ($metrics.SizeBytes -lt $minBytes) {
                continue
            }
        }
        else {
            if ($minBytes -gt 0) {
                continue
            }
            $metrics = [pscustomobject]@{
                Path                 = $def.Path
                Exists               = $false
                SizeBytes            = [int64]0
                FileCount            = 0
                DirectoryCount       = 0
                LastModifiedUtc      = [datetime]::MinValue
                AgeDays              = 0
                SkippedReparsePoints = 0
                AccessErrors         = 0
            }
        }

        $parentPath = [System.IO.Path]::GetDirectoryName($metrics.Path)
        $sizeMB = [Math]::Round(([double]$metrics.SizeBytes / 1MB), 2)

        $results.Add([pscustomobject]@{
            PSTypeName           = 'WinDevHygiene.ArtifactResult'
            Scope                = 'GlobalCache'
            RuleId               = $def.Id
            Name                 = $def.Name
            Ecosystem            = $def.Ecosystem
            Category             = 'GlobalCache'
            ProjectName          = '<Global Cache>'
            ProjectPath          = $parentPath
            Path                 = $metrics.Path
            Exists               = $metrics.Exists
            SizeBytes            = [int64]$metrics.SizeBytes
            SizeMB               = $sizeMB
            SizeFormatted        = Format-ByteSize -Bytes $metrics.SizeBytes
            FileCount            = [int]$metrics.FileCount
            DirectoryCount       = [int]$metrics.DirectoryCount
            LastModifiedUtc      = $metrics.LastModifiedUtc
            AgeDays              = [int]$metrics.AgeDays
            RiskLevel            = 'Low'
            AnchorFile           = $null
            RebuildHint          = $def.RebuildHint
            Description          = $def.Description
            SkippedReparsePoints = [int]$metrics.SkippedReparsePoints
            AccessErrors         = [int]$metrics.AccessErrors
        })
    }

    $sorted = @($results | Sort-Object -Property SizeBytes -Descending)

    switch ($Format) {
        'Object' { return $sorted }
        'Json' {
            if ($sorted.Count -eq 0) { return '[]' }
            $projected = @($sorted | ForEach-Object {
                $isoTime = if ($_.LastModifiedUtc -gt [datetime]::MinValue) {
                    $_.LastModifiedUtc.ToString('yyyy-MM-ddTHH:mm:ssZ', [System.Globalization.CultureInfo]::InvariantCulture)
                }
                else { $null }
                [pscustomobject]@{
                    Scope                = $_.Scope
                    RuleId               = $_.RuleId
                    Name                 = $_.Name
                    Ecosystem            = $_.Ecosystem
                    Category             = $_.Category
                    Path                 = $_.Path
                    Exists               = $_.Exists
                    SizeBytes            = $_.SizeBytes
                    SizeMB               = $_.SizeMB
                    SizeFormatted        = $_.SizeFormatted
                    FileCount            = $_.FileCount
                    DirectoryCount       = $_.DirectoryCount
                    LastModifiedUtc      = $isoTime
                    AgeDays              = $_.AgeDays
                    RiskLevel            = $_.RiskLevel
                    RebuildHint          = $_.RebuildHint
                    Description          = $_.Description
                    SkippedReparsePoints = $_.SkippedReparsePoints
                    AccessErrors         = $_.AccessErrors
                }
            })
            return (ConvertTo-Json -InputObject $projected -Depth 5)
        }
        'Csv' {
            if ($sorted.Count -eq 0) { return '' }
            return (($sorted | Select-Object Scope, Name, Ecosystem, SizeBytes, SizeMB, SizeFormatted, FileCount, AgeDays, Exists, Path, RebuildHint | ConvertTo-Csv -NoTypeInformation) -join [Environment]::NewLine)
        }
        'Table' {
            if ($sorted.Count -eq 0) { return 'No global developer caches matched the specified filters.' }
            $tableText = ($sorted | Select-Object Name, Ecosystem, @{ Name = 'Size'; Expression = { $_.SizeFormatted } }, @{ Name = 'Files'; Expression = { $_.FileCount } }, @{ Name = 'Age(d)'; Expression = { $_.AgeDays } }, Path | Format-Table -AutoSize | Out-String).TrimEnd()
            return $tableText
        }
    }
}

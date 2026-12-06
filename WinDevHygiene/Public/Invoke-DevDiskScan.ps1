function Invoke-DevDiskScan {
    <#
    .SYNOPSIS
        Scans one or more root directories for stale developer build artifacts and caches.
    .DESCRIPTION
        Recursively inspects developer workspaces using anchor-validated rules so only real
        project artifacts (e.g. node_modules next to package.json, Rust target next to Cargo.toml)
        are flagged. Skips symbolic links, directory junctions, and VCS directories (.git/.hg/.svn).
        Optionally includes global user package caches.
    .PARAMETER Path
        One or more root directories to scan. Defaults to the current working directory.
    .PARAMETER MinAgeDays
        Only include artifacts whose last modification age is at least this many days.
    .PARAMETER MinSizeMB
        Only include artifacts whose size is greater than or equal to this size in MB.
    .PARAMETER Ecosystem
        Filter results to one or more ecosystems (Node, Rust, Python, WebBuild, DotNet, Java, Go).
        Supports comma-separated strings or string arrays (e.g., -Ecosystem Rust,Node).
    .PARAMETER IncludeGlobalCaches
        Also include read-only global user package caches (npm, pnpm, cargo, go, pip, uv, nuget, maven, gradle).
    .PARAMETER MaxDepth
        Maximum directory traversal depth relative to each root path (default: 6).
    .PARAMETER Format
        Output format: Object (default, returns PSCustomObject[]), Table, Json, or Csv.
    .PARAMETER ExcludePath
        Optional list of directory paths to exclude from scanning.
    .EXAMPLE
        Invoke-DevDiskScan -Path C:\Projects -MinAgeDays 30 -MinSizeMB 50
    .EXAMPLE
        Invoke-DevDiskScan -Path C:\Projects -Ecosystem Rust,Node -IncludeGlobalCaches -Format Table
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject[]])]
    param(
        [Parameter(Position = 0, ValueFromPipeline = $true)]
        [string[]]$Path,

        [Parameter()]
        [ValidateRange(0, 36500)]
        [int]$MinAgeDays = 0,

        [Parameter()]
        [ValidateRange(0, 1048576)]
        [double]$MinSizeMB = 0,

        [Parameter()]
        [string[]]$Ecosystem,

        [Parameter()]
        [switch]$IncludeGlobalCaches,

        [Parameter()]
        [ValidateRange(1, 32)]
        [int]$MaxDepth = 6,

        [Parameter()]
        [ValidateSet('Object', 'Table', 'Json', 'Csv')]
        [string]$Format = 'Object',

        [Parameter()]
        [string[]]$ExcludePath
    )

    begin {
        $collectedRoots = New-Object 'System.Collections.Generic.List[string]'
    }

    process {
        if ($null -ne $Path -and $Path.Count -gt 0) {
            foreach ($p in $Path) {
                if (-not [string]::IsNullOrWhiteSpace($p)) {
                    $collectedRoots.Add($p)
                }
            }
        }
    }

    end {
        if ($collectedRoots.Count -eq 0) {
            $collectedRoots.Add((Get-Location).Path)
        }

        $ecoFilter = ConvertTo-NormalizedEcosystemList -Ecosystem $Ecosystem
        $knownEcosystems = Get-DevKnownEcosystems
        foreach ($ef in $ecoFilter) {
            if ($knownEcosystems -notcontains $ef) {
                Write-Warning ("Unknown ecosystem filter '{0}'. Known ecosystems: {1}" -f $ef, ($knownEcosystems -join ', '))
            }
        }

        $normalizedExcludes = New-Object 'System.Collections.Generic.List[string]'
        if ($null -ne $ExcludePath) {
            foreach ($ex in $ExcludePath) {
                if (-not [string]::IsNullOrWhiteSpace($ex)) {
                    try {
                        $normalizedExcludes.Add((Get-NormalizedFullPath -Path $ex))
                    }
                    catch {
                        continue
                    }
                }
            }
        }

        $ignoredDirNames = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
        foreach ($ig in @('.git', '.hg', '.svn', '$recycle.bin', 'system volume information', 'perflogs', 'recovery')) {
            [void]$ignoredDirNames.Add($ig)
        }

        $ruleIndex = Get-DevArtifactRuleIndex
        $minBytes = [int64][Math]::Round($MinSizeMB * 1MB)
        $referenceUtc = [datetime]::UtcNow
        $seenArtifacts = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
        $results = New-Object 'System.Collections.Generic.List[object]'

        foreach ($rawRoot in $collectedRoots) {
            $resolvedRoot = $null
            try {
                $resolvedRoot = Get-NormalizedFullPath -Path $rawRoot
            }
            catch {
                Write-Error ("Invalid scan path '{0}': {1}" -f $rawRoot, $_.Exception.Message)
                continue
            }

            if (-not [System.IO.Directory]::Exists($resolvedRoot)) {
                Write-Error ("Scan path does not exist: '{0}'" -f $resolvedRoot)
                continue
            }

            $rootDirInfo = New-Object System.IO.DirectoryInfo($resolvedRoot)
            if (Test-IsReparsePoint -Target $rootDirInfo) {
                Write-Warning ("Skipping reparse point / symlink root: '{0}'" -f $resolvedRoot)
                continue
            }

            $stack = New-Object 'System.Collections.Generic.Stack[object]'
            $stack.Push([pscustomobject]@{
                Dir   = $rootDirInfo
                Depth = 0
            })

            while ($stack.Count -gt 0) {
                $frame = $stack.Pop()
                $currentDir = $frame.Dir
                $depth = [int]$frame.Depth

                # Check exclude list
                $isExcluded = $false
                foreach ($exPath in $normalizedExcludes) {
                    if (Test-PathIsUnderDirectory -CandidatePath $currentDir.FullName -BaseDirectory $exPath) {
                        $isExcluded = $true
                        break
                    }
                }
                if ($isExcluded) {
                    continue
                }

                # Skip reparse points completely (never follow symlinks or directory junctions)
                if (Test-IsReparsePoint -Target $currentDir) {
                    continue
                }

                # Skip VCS / OS reserved directories
                if ($depth -gt 0 -and $ignoredDirNames.Contains($currentDir.Name)) {
                    continue
                }

                # Check if current directory matches a curated artifact rule with valid anchor
                $matchInfo = Find-MatchingArtifactRule -Directory $currentDir -RuleIndex $ruleIndex
                if ($null -ne $matchInfo) {
                    $rule = $matchInfo.Rule
                    $artifactFullPath = Get-NormalizedFullPath -Path $currentDir.FullName

                    # Do not descend into matched artifacts (prevents double-counting nested node_modules, etc.)
                    if (-not $seenArtifacts.Add($artifactFullPath)) {
                        continue
                    }

                    if ($ecoFilter.Count -gt 0 -and ($ecoFilter -notcontains $rule.Ecosystem)) {
                        continue
                    }

                    $metrics = Get-SafeDirectoryMetrics -Path $artifactFullPath -ReferenceUtc $referenceUtc
                    if ($metrics.IsReparsePoint) {
                        continue
                    }

                    if ($metrics.AgeDays -lt $MinAgeDays) {
                        continue
                    }

                    if ($metrics.SizeBytes -lt $minBytes) {
                        continue
                    }

                    $parentDir = $currentDir.Parent
                    $projectName = if ($null -ne $parentDir) { $parentDir.Name } else { $currentDir.Name }
                    $projectPath = if ($null -ne $parentDir) { $parentDir.FullName } else { $artifactFullPath }
                    $sizeMB = [Math]::Round(([double]$metrics.SizeBytes / 1MB), 2)

                    $results.Add([pscustomobject]@{
                        PSTypeName           = 'WinDevHygiene.ArtifactResult'
                        Scope                = 'Project'
                        RuleId               = $rule.Id
                        Name                 = $currentDir.Name
                        Ecosystem            = $rule.Ecosystem
                        Category             = $rule.Category
                        ProjectName          = $projectName
                        ProjectPath          = $projectPath
                        Path                 = $artifactFullPath
                        Exists               = $true
                        SizeBytes            = [int64]$metrics.SizeBytes
                        SizeMB               = $sizeMB
                        SizeFormatted        = Format-ByteSize -Bytes $metrics.SizeBytes
                        FileCount            = [int]$metrics.FileCount
                        DirectoryCount       = [int]$metrics.DirectoryCount
                        LastModifiedUtc      = $metrics.LastModifiedUtc
                        AgeDays              = [int]$metrics.AgeDays
                        RiskLevel            = $rule.RiskLevel
                        AnchorFile           = $matchInfo.AnchorFile
                        RebuildHint          = $rule.RebuildHint
                        Description          = $rule.Description
                        SkippedReparsePoints = [int]$metrics.SkippedReparsePoints
                        AccessErrors         = [int]$metrics.AccessErrors
                    })
                    continue
                }

                # Descend into child directories if within MaxDepth
                if ($depth -lt $MaxDepth) {
                    $subDirs = $null
                    try {
                        $subDirs = $currentDir.EnumerateDirectories()
                    }
                    catch {
                        continue
                    }

                    $enumerator = $null
                    try {
                        $enumerator = $subDirs.GetEnumerator()
                        while ($true) {
                            $hasNext = $false
                            try {
                                $hasNext = $enumerator.MoveNext()
                            }
                            catch {
                                break
                            }
                            if (-not $hasNext) {
                                break
                            }

                            $child = $enumerator.Current
                            if ($null -eq $child) {
                                continue
                            }

                            if ($ignoredDirNames.Contains($child.Name)) {
                                continue
                            }

                            if (Test-IsReparsePoint -Target $child) {
                                continue
                            }

                            $stack.Push([pscustomobject]@{
                                Dir   = $child
                                Depth = $depth + 1
                            })
                        }
                    }
                    finally {
                        if ($null -ne $enumerator) {
                            $enumerator.Dispose()
                        }
                    }
                }
            }
        }

        if ($IncludeGlobalCaches) {
            $cacheParams = @{
                MinSizeMB = $MinSizeMB
                Format    = 'Object'
            }
            if ($ecoFilter.Count -gt 0) {
                $cacheParams['Ecosystem'] = $ecoFilter
            }
            $caches = Get-DevGlobalCaches @cacheParams
            foreach ($c in $caches) {
                if ($c.AgeDays -ge $MinAgeDays) {
                    $normCachePath = Get-NormalizedFullPath -Path $c.Path
                    if ($seenArtifacts.Add($normCachePath)) {
                        $results.Add($c)
                    }
                }
            }
        }

        $sorted = @($results | Sort-Object -Property SizeBytes -Descending)

        switch ($Format) {
            'Object' { return $sorted }
            'Json' {
                if ($sorted.Count -eq 0) { return '[]' }
                $projected = @($sorted | ForEach-Object {
                    [pscustomobject]@{
                        Scope                = $_.Scope
                        RuleId               = $_.RuleId
                        Name                 = $_.Name
                        Ecosystem            = $_.Ecosystem
                        Category             = $_.Category
                        ProjectName          = $_.ProjectName
                        ProjectPath          = $_.ProjectPath
                        Path                 = $_.Path
                        SizeBytes            = $_.SizeBytes
                        SizeMB               = $_.SizeMB
                        SizeFormatted        = $_.SizeFormatted
                        FileCount            = $_.FileCount
                        DirectoryCount       = $_.DirectoryCount
                        LastModifiedUtc      = $_.LastModifiedUtc.ToString('yyyy-MM-ddTHH:mm:ssZ', [System.Globalization.CultureInfo]::InvariantCulture)
                        AgeDays              = $_.AgeDays
                        RiskLevel            = $_.RiskLevel
                        AnchorFile           = $_.AnchorFile
                        RebuildHint          = $_.RebuildHint
                        SkippedReparsePoints = $_.SkippedReparsePoints
                        AccessErrors         = $_.AccessErrors
                    }
                })
                return (ConvertTo-Json -InputObject $projected -Depth 5)
            }
            'Csv' {
                if ($sorted.Count -eq 0) { return '' }
                $csvRows = $sorted | Select-Object Scope, ProjectName, Name, Ecosystem, Category, SizeBytes, SizeMB, SizeFormatted, FileCount, AgeDays, RiskLevel, AnchorFile, @{ Name = 'LastModifiedUtc'; Expression = { $_.LastModifiedUtc.ToString('yyyy-MM-ddTHH:mm:ssZ', [System.Globalization.CultureInfo]::InvariantCulture) } }, Path, RebuildHint
                return (($csvRows | ConvertTo-Csv -NoTypeInformation) -join [Environment]::NewLine)
            }
            'Table' {
                if ($sorted.Count -eq 0) {
                    return 'No developer artifacts matched the specified scan filters.'
                }
                $totalBytes = [int64]0
                foreach ($item in $sorted) { $totalBytes += [int64]$item.SizeBytes }
                $tableStr = ($sorted | Select-Object Scope, ProjectName, Name, Ecosystem, @{ Name = 'Size'; Expression = { $_.SizeFormatted } }, @{ Name = 'Age(d)'; Expression = { $_.AgeDays } }, @{ Name = 'Files'; Expression = { $_.FileCount } }, RiskLevel, Path | Format-Table -AutoSize | Out-String).TrimEnd()
                return ($tableStr + [Environment]::NewLine + [Environment]::NewLine + ('Summary: {0} artifact(s), total reclaimable: {1}' -f $sorted.Count, (Format-ByteSize -Bytes $totalBytes)))
            }
        }
    }
}

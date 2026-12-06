function Clear-DevArtifacts {
    <#
    .SYNOPSIS
        Safely previews or removes stale developer artifacts with strict guardrails.
    .DESCRIPTION
        Safe by default: runs in DryRun mode (deleting zero files) unless -Apply is explicitly
        specified without -DryRun or -WhatIf. Enforces multi-layer safety checks before touching
        any directory (refuses drive roots, Windows/system directories, user profile roots,
        VCS metadata directories such as .git, reparse points/symlinks/junctions, and unknown
        directories without a valid project anchor).
    .PARAMETER InputObject
        Scan result objects from Invoke-DevDiskScan (accepts pipeline input).
    .PARAMETER Path
        Explicit artifact directory paths to preview or remove.
    .PARAMETER DryRun
        Explicitly force DryRun mode (default when -Apply is omitted). Takes precedence over -Apply.
    .PARAMETER Apply
        Actually delete validated stale artifact directories. Without -Apply, no files are deleted.
    .PARAMETER IncludeGlobalCaches
        Allow cleaning GlobalCache items from pipeline results. Disabled by default so global caches
        can be cleared with native package manager commands instead.
    .EXAMPLE
        Invoke-DevDiskScan -Path C:\Projects -MinAgeDays 30 | Clear-DevArtifacts
    .EXAMPLE
        Invoke-DevDiskScan -Path C:\Projects -MinAgeDays 30 | Clear-DevArtifacts -Apply
    .EXAMPLE
        Clear-DevArtifacts -Path 'C:\Projects\old-app\node_modules' -Apply
    #>
    [CmdletBinding(DefaultParameterSetName = 'FromScan', SupportsShouldProcess = $true, ConfirmImpact = 'Medium')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(ValueFromPipeline = $true, ParameterSetName = 'FromScan')]
        [AllowNull()]
        [AllowEmptyCollection()]
        [object[]]$InputObject,

        [Parameter(Mandatory = $true, Position = 0, ParameterSetName = 'ByPath')]
        [string[]]$Path,

        [Parameter()]
        [switch]$DryRun,

        [Parameter()]
        [switch]$Apply,

        [Parameter()]
        [switch]$IncludeGlobalCaches
    )

    begin {
        $candidates = New-Object 'System.Collections.Generic.List[object]'
        $ruleIndex = Get-DevArtifactRuleIndex
    }

    process {
        if ($PSCmdlet.ParameterSetName -eq 'ByPath') {
            foreach ($p in $Path) {
                $candidates.Add([pscustomobject]@{
                    Path      = $p
                    Scope     = 'Project'
                    Ecosystem = 'Unknown'
                    Name      = if (-not [string]::IsNullOrWhiteSpace($p)) { [System.IO.Path]::GetFileName($p.TrimEnd('\', '/')) } else { '' }
                })
            }
        }
        else {
            if ($null -ne $InputObject) {
                foreach ($item in $InputObject) {
                    if ($null -eq $item) { continue }
                    if ($item -is [string]) {
                        $candidates.Add([pscustomobject]@{
                            Path      = $item
                            Scope     = 'Project'
                            Ecosystem = 'Unknown'
                            Name      = [System.IO.Path]::GetFileName($item.TrimEnd('\', '/'))
                        })
                    }
                    elseif ($null -ne $item.PSObject.Properties['Path']) {
                        $scopeVal = if ($null -ne $item.PSObject.Properties['Scope']) { [string]$item.Scope } else { 'Project' }
                        $ecoVal = if ($null -ne $item.PSObject.Properties['Ecosystem']) { [string]$item.Ecosystem } else { 'Unknown' }
                        $nameVal = if ($null -ne $item.PSObject.Properties['Name']) { [string]$item.Name } else { [System.IO.Path]::GetFileName(([string]$item.Path).TrimEnd('\', '/')) }
                        $candidates.Add([pscustomobject]@{
                            Path      = [string]$item.Path
                            Scope     = $scopeVal
                            Ecosystem = $ecoVal
                            Name      = $nameVal
                        })
                    }
                }
            }
        }
    }

    end {
        if ($DryRun.IsPresent -and $Apply.IsPresent) {
            Write-Warning 'Both -DryRun and -Apply were specified. Running in safe DryRun mode (zero files will be deleted).'
        }

        $isDryRun = (-not $Apply.IsPresent) -or $DryRun.IsPresent
        $modeLabel = if ($isDryRun -or $WhatIfPreference) { 'DryRun' } else { 'Apply' }

        $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
        $actions = New-Object 'System.Collections.Generic.List[object]'

        $deletedCount = 0
        $wouldDeleteCount = 0
        $skippedCount = 0
        $blockedCount = 0
        $failedCount = 0
        $reclaimedBytes = [int64]0
        $plannedBytes = [int64]0

        foreach ($cand in $candidates) {
            $rawPath = [string]$cand.Path
            $dedupeKey = $rawPath
            try {
                if (-not [string]::IsNullOrWhiteSpace($rawPath)) {
                    $dedupeKey = Get-NormalizedFullPath -Path $rawPath
                }
            }
            catch {
                $dedupeKey = $rawPath
            }

            if (-not $seen.Add($dedupeKey)) {
                continue
            }

            # Skip global caches by default unless explicitly opted in
            if ($cand.Scope -eq 'GlobalCache' -and -not $IncludeGlobalCaches.IsPresent) {
                $skippedCount++
                $actions.Add([pscustomobject]@{
                    Path          = $dedupeKey
                    Name          = $cand.Name
                    Ecosystem     = $cand.Ecosystem
                    Scope         = $cand.Scope
                    Status        = 'Skipped'
                    Reason        = 'Global caches are read-only by default. Use native tool cleanup command or pass -IncludeGlobalCaches.'
                    Bytes         = [int64]0
                    SizeFormatted = '0 B'
                })
                continue
            }

            # Strict multi-layer safety guardrail verification
            $allowCache = ($cand.Scope -eq 'GlobalCache' -and $IncludeGlobalCaches.IsPresent)
            $guard = Test-SafeArtifactPath -Path $rawPath -RequireKnownArtifact $true -AllowGlobalCache $allowCache -RuleIndex $ruleIndex
            if (-not $guard.IsSafe) {
                $blockedCount++
                Write-Warning $guard.Reason
                $actions.Add([pscustomobject]@{
                    Path          = $guard.FullPath
                    Name          = $cand.Name
                    Ecosystem     = $cand.Ecosystem
                    Scope         = $cand.Scope
                    Status        = 'Blocked'
                    Reason        = $guard.Reason
                    Bytes         = [int64]0
                    SizeFormatted = '0 B'
                })
                continue
            }

            $resolvedEco = $cand.Ecosystem
            if (($resolvedEco -eq 'Unknown' -or [string]::IsNullOrWhiteSpace($resolvedEco)) -and $null -ne $guard.MatchedRule) {
                if ($null -ne $guard.MatchedRule.PSObject.Properties['Rule']) {
                    $resolvedEco = $guard.MatchedRule.Rule.Ecosystem
                }
                elseif ($null -ne $guard.MatchedRule.PSObject.Properties['Ecosystem']) {
                    $resolvedEco = $guard.MatchedRule.Ecosystem
                }
            }

            $metrics = Get-SafeDirectoryMetrics -Path $guard.FullPath
            if ($metrics.IsReparsePoint) {
                $blockedCount++
                $reason = 'Refused: target became a reparse point before cleanup.'
                Write-Warning $reason
                $actions.Add([pscustomobject]@{
                    Path          = $guard.FullPath
                    Name          = $cand.Name
                    Ecosystem     = $resolvedEco
                    Scope         = $cand.Scope
                    Status        = 'Blocked'
                    Reason        = $reason
                    Bytes         = [int64]0
                    SizeFormatted = '0 B'
                })
                continue
            }

            $sizeBytes = [int64]$metrics.SizeBytes
            $sizeLabel = Format-ByteSize -Bytes $sizeBytes

            if ($isDryRun) {
                $wouldDeleteCount++
                $plannedBytes += $sizeBytes
                $actions.Add([pscustomobject]@{
                    Path          = $guard.FullPath
                    Name          = $cand.Name
                    Ecosystem     = $resolvedEco
                    Scope         = $cand.Scope
                    Status        = 'WouldDelete'
                    Reason        = 'DryRun mode: pass -Apply to remove this validated artifact.'
                    Bytes         = $sizeBytes
                    SizeFormatted = $sizeLabel
                })
                continue
            }

            # Apply mode: respect PowerShell ShouldProcess (-WhatIf / -Confirm)
            if ($PSCmdlet.ShouldProcess($guard.FullPath, ('Delete stale developer artifact ({0})' -f $sizeLabel))) {
                $removal = Remove-DirectorySafely -Path $guard.FullPath
                if ($removal.Success) {
                    $deletedCount++
                    $reclaimedBytes += $sizeBytes
                    $actions.Add([pscustomobject]@{
                        Path          = $guard.FullPath
                        Name          = $cand.Name
                        Ecosystem     = $resolvedEco
                        Scope         = $cand.Scope
                        Status        = 'Deleted'
                        Reason        = ('Deleted {0} file(s), {1} dir(s), unlinked {2} nested link(s).' -f $removal.RemovedFiles, $removal.RemovedDirectories, $removal.UnlinkedReparsePoints)
                        Bytes         = $sizeBytes
                        SizeFormatted = $sizeLabel
                    })
                }
                else {
                    $failedCount++
                    Write-Warning ("Failed to remove '{0}': {1}" -f $guard.FullPath, $removal.Error)
                    $actions.Add([pscustomobject]@{
                        Path          = $guard.FullPath
                        Name          = $cand.Name
                        Ecosystem     = $resolvedEco
                        Scope         = $cand.Scope
                        Status        = 'Failed'
                        Reason        = $removal.Error
                        Bytes         = [int64]0
                        SizeFormatted = '0 B'
                    })
                }
            }
            else {
                $wouldDeleteCount++
                $plannedBytes += $sizeBytes
                $actions.Add([pscustomobject]@{
                    Path          = $guard.FullPath
                    Name          = $cand.Name
                    Ecosystem     = $resolvedEco
                    Scope         = $cand.Scope
                    Status        = 'WouldDelete'
                    Reason        = 'Skipped by ShouldProcess (-WhatIf or user confirmation declined).'
                    Bytes         = $sizeBytes
                    SizeFormatted = $sizeLabel
                })
            }
        }

        return [pscustomobject]@{
            PSTypeName         = 'WinDevHygiene.CleanupSummary'
            Mode               = $modeLabel
            TotalCandidates    = $actions.Count
            DeletedCount       = $deletedCount
            WouldDeleteCount   = $wouldDeleteCount
            SkippedCount       = $skippedCount
            BlockedCount       = $blockedCount
            FailedCount        = $failedCount
            ReclaimedBytes     = $reclaimedBytes
            ReclaimedFormatted = Format-ByteSize -Bytes $reclaimedBytes
            PlannedBytes       = $plannedBytes
            PlannedFormatted   = Format-ByteSize -Bytes $plannedBytes
            Actions            = $actions.ToArray()
        }
    }
}

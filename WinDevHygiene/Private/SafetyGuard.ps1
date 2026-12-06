# Multi-layer safety guardrails and reparse-point-safe directory deletion.
# Refuses system roots, Windows directories, user profile roots, VCS dirs, and reparse points.
# Compatible with Windows PowerShell 5.1 and PowerShell 7+.

function Get-NormalizedFullPath {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    $full = [System.IO.Path]::GetFullPath($Path)
    $root = [System.IO.Path]::GetPathRoot($full)
    if ($full.Length -gt $root.Length) {
        return $full.TrimEnd('\', '/')
    }
    return $full
}

function Test-PathIsUnderDirectory {
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$CandidatePath,

        [Parameter(Mandatory = $true)]
        [string]$BaseDirectory
    )

    $normCandidate = Get-NormalizedFullPath -Path $CandidatePath
    $normBase = Get-NormalizedFullPath -Path $BaseDirectory

    if ([string]::Equals($normCandidate, $normBase, [System.StringComparison]::OrdinalIgnoreCase)) {
        return $true
    }

    $prefix = $normBase.TrimEnd('\', '/') + '\'
    return $normCandidate.StartsWith($prefix, [System.StringComparison]::OrdinalIgnoreCase)
}

function Test-SafeArtifactPath {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$Path,

        [Parameter()]
        [bool]$RequireKnownArtifact = $true,

        [Parameter()]
        [bool]$AllowGlobalCache = $false,

        [Parameter()]
        [hashtable]$RuleIndex
    )

    if ([string]::IsNullOrWhiteSpace($Path)) {
        return [pscustomobject]@{
            IsSafe = $false
            Reason = 'Path is empty or whitespace.'
            FullPath = $Path
            MatchedRule = $null
        }
    }

    $fullPath = $null
    try {
        $fullPath = Get-NormalizedFullPath -Path $Path
    }
    catch {
        return [pscustomobject]@{
            IsSafe = $false
            Reason = ('Invalid path format: {0}' -f $_.Exception.Message)
            FullPath = $Path
            MatchedRule = $null
        }
    }

    # 1. Block drive roots and UNC share roots (e.g., C:\, D:\, \\server\share)
    $root = [System.IO.Path]::GetPathRoot($fullPath)
    if ([string]::Equals($fullPath.TrimEnd('\', '/'), $root.TrimEnd('\', '/'), [System.StringComparison]::OrdinalIgnoreCase)) {
        return [pscustomobject]@{
            IsSafe = $false
            Reason = ('Refused: drive or volume root is strictly protected ({0}).' -f $fullPath)
            FullPath = $fullPath
            MatchedRule = $null
        }
    }

    # 2. Block critical OS/system directories and everything underneath them
    $systemSubtreeBlocks = New-Object 'System.Collections.Generic.List[string]'
    foreach ($sysVar in @($env:SystemRoot, $env:WINDIR, $env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:ProgramData)) {
        if (-not [string]::IsNullOrWhiteSpace($sysVar)) {
            $systemSubtreeBlocks.Add($sysVar)
        }
    }

    $driveLetterRoot = $root
    if ($driveLetterRoot -match '^[A-Za-z]:\\$') {
        foreach ($relSys in @('Windows', 'Program Files', 'Program Files (x86)', 'ProgramData', 'Recovery', '$Recycle.Bin', 'System Volume Information', 'Boot', 'PerfLogs')) {
            $systemSubtreeBlocks.Add([System.IO.Path]::Combine($driveLetterRoot, $relSys))
        }
    }

    foreach ($blocked in $systemSubtreeBlocks) {
        if (Test-PathIsUnderDirectory -CandidatePath $fullPath -BaseDirectory $blocked) {
            return [pscustomobject]@{
                IsSafe = $false
                Reason = ('Refused: path is inside a protected Windows system directory ({0}).' -f $blocked)
                FullPath = $fullPath
                MatchedRule = $null
            }
        }
    }

    # 3. Block exact sensitive user profile and top-level user directories
    $exactBlocked = New-Object 'System.Collections.Generic.List[string]'
    if ($driveLetterRoot -match '^[A-Za-z]:\\$') {
        $exactBlocked.Add([System.IO.Path]::Combine($driveLetterRoot, 'Users'))
    }

    if (-not [string]::IsNullOrWhiteSpace($env:USERPROFILE)) {
        $exactBlocked.Add($env:USERPROFILE)
        foreach ($sub in @('Desktop', 'Documents', 'Downloads', 'Pictures', 'Videos', 'Music', 'AppData', 'AppData\Local', 'AppData\Roaming', 'AppData\LocalLow', 'OneDrive', 'Contacts', 'Favorites', 'Links', 'Saved Games', 'Searches')) {
            $exactBlocked.Add([System.IO.Path]::Combine($env:USERPROFILE, $sub))
        }
        # Never allow deleting credential/key directories or anything inside them
        foreach ($secretSub in @('.ssh', '.gnupg', '.aws', '.kube', '.azure')) {
            $secretPath = [System.IO.Path]::Combine($env:USERPROFILE, $secretSub)
            if (Test-PathIsUnderDirectory -CandidatePath $fullPath -BaseDirectory $secretPath) {
                return [pscustomobject]@{
                    IsSafe = $false
                    Reason = ('Refused: path targets a protected user credential directory ({0}).' -f $secretPath)
                    FullPath = $fullPath
                    MatchedRule = $null
                }
            }
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($env:TEMP)) {
        $exactBlocked.Add($env:TEMP)
    }

    foreach ($exact in $exactBlocked) {
        $normExact = Get-NormalizedFullPath -Path $exact
        if ([string]::Equals($fullPath, $normExact, [System.StringComparison]::OrdinalIgnoreCase)) {
            return [pscustomobject]@{
                IsSafe = $false
                Reason = ('Refused: protected user or system root directory ({0}).' -f $normExact)
                FullPath = $fullPath
                MatchedRule = $null
            }
        }
    }

    # 4. Block VCS metadata directories (.git, .hg, .svn) anywhere in the path
    $segments = $fullPath.Split(@('\', '/'), [System.StringSplitOptions]::RemoveEmptyEntries)
    foreach ($seg in $segments) {
        $lowerSeg = $seg.ToLowerInvariant()
        if ($lowerSeg -eq '.git' -or $lowerSeg -eq '.hg' -or $lowerSeg -eq '.svn') {
            return [pscustomobject]@{
                IsSafe = $false
                Reason = ('Refused: version control metadata directory ({0}) is strictly protected.' -f $seg)
                FullPath = $fullPath
                MatchedRule = $null
            }
        }
    }

    # 5. Path must exist and be a directory
    if (-not [System.IO.Directory]::Exists($fullPath)) {
        return [pscustomobject]@{
            IsSafe = $false
            Reason = ('Directory does not exist: {0}' -f $fullPath)
            FullPath = $fullPath
            MatchedRule = $null
        }
    }

    # 6. Block reparse points (symlinks, directory junctions, mount points)
    $dirInfo = New-Object System.IO.DirectoryInfo($fullPath)
    if (Test-IsReparsePoint -Target $dirInfo) {
        return [pscustomobject]@{
            IsSafe = $false
            Reason = ('Refused: target path is a reparse point / symlink / junction ({0}).' -f $fullPath)
            FullPath = $fullPath
            MatchedRule = $null
        }
    }

    # Also verify no ancestor directory is a reparse point leading outside expected workspace
    $cursor = $dirInfo.Parent
    while ($null -ne $cursor -and $null -ne $cursor.Parent) {
        if (Test-IsReparsePoint -Target $cursor) {
            return [pscustomobject]@{
                IsSafe = $false
                Reason = ('Refused: ancestor directory is a reparse point / junction ({0}).' -f $cursor.FullName)
                FullPath = $fullPath
                MatchedRule = $null
            }
        }
        $cursor = $cursor.Parent
    }

    # 7. Verify directory matches a known artifact rule (or approved global cache)
    $matched = Find-MatchingArtifactRule -Directory $dirInfo -RuleIndex $RuleIndex
    if ($RequireKnownArtifact -and $null -eq $matched) {
        if ($AllowGlobalCache) {
            $cacheDefs = Get-DevGlobalCacheDefinitions
            $matchedCache = $null
            foreach ($cd in $cacheDefs) {
                try {
                    $normCache = Get-NormalizedFullPath -Path $cd.Path
                    if ([string]::Equals($fullPath, $normCache, [System.StringComparison]::OrdinalIgnoreCase)) {
                        $matchedCache = $cd
                        break
                    }
                }
                catch {
                    continue
                }
            }
            if ($null -ne $matchedCache) {
                return [pscustomobject]@{
                    IsSafe      = $true
                    Reason      = 'Validated known global developer cache.'
                    FullPath    = $fullPath
                    MatchedRule = $matchedCache
                }
            }
        }

        return [pscustomobject]@{
            IsSafe = $false
            Reason = ('Refused: directory is not a recognized developer artifact with a valid project anchor ({0}).' -f $fullPath)
            FullPath = $fullPath
            MatchedRule = $null
        }
    }

    return [pscustomobject]@{
        IsSafe      = $true
        Reason      = 'Validated safe developer artifact.'
        FullPath    = $fullPath
        MatchedRule = $matched
    }
}

function Remove-DirectorySafely {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    if (-not [System.IO.Directory]::Exists($Path)) {
        return [pscustomobject]@{
            Success              = $false
            Error                = 'Directory does not exist.'
            RemovedFiles         = 0
            RemovedDirectories   = 0
            UnlinkedReparsePoints = 0
        }
    }

    $rootInfo = New-Object System.IO.DirectoryInfo($Path)
    if (Test-IsReparsePoint -Target $rootInfo) {
        return [pscustomobject]@{
            Success              = $false
            Error                = 'Refused to delete root reparse point.'
            RemovedFiles         = 0
            RemovedDirectories   = 0
            UnlinkedReparsePoints = 0
        }
    }

    $removedFiles = 0
    $removedDirs = 0
    $unlinkedReparse = 0

    try {
        # Iterative traversal to delete files and nested links without ever following reparse points
        $walkStack = New-Object 'System.Collections.Generic.Stack[System.IO.DirectoryInfo]'
        $deleteOrder = New-Object 'System.Collections.Generic.Stack[System.IO.DirectoryInfo]'
        $walkStack.Push($rootInfo)

        while ($walkStack.Count -gt 0) {
            $current = $walkStack.Pop()
            $deleteOrder.Push($current)

            foreach ($entry in $current.EnumerateFileSystemInfos()) {
                $attrs = $entry.Attributes
                $isReparse = [bool]($attrs -band [System.IO.FileAttributes]::ReparsePoint)

                if ($isReparse) {
                    # Unlink ONLY the symlink/junction itself; NEVER traverse into its target
                    if ($entry -is [System.IO.DirectoryInfo]) {
                        [System.IO.Directory]::Delete($entry.FullName, $false)
                    }
                    else {
                        [System.IO.File]::Delete($entry.FullName)
                    }
                    $unlinkedReparse++
                    continue
                }

                if ($entry -is [System.IO.DirectoryInfo]) {
                    $walkStack.Push($entry)
                }
                else {
                    if ([bool]($attrs -band [System.IO.FileAttributes]::ReadOnly) -or
                        [bool]($attrs -band [System.IO.FileAttributes]::Hidden) -or
                        [bool]($attrs -band [System.IO.FileAttributes]::System)) {
                        [System.IO.File]::SetAttributes($entry.FullName, [System.IO.FileAttributes]::Normal)
                    }
                    [System.IO.File]::Delete($entry.FullName)
                    $removedFiles++
                }
            }
        }

        # Delete now-empty directories bottom-up
        while ($deleteOrder.Count -gt 0) {
            $dirToDelete = $deleteOrder.Pop()
            if ([System.IO.Directory]::Exists($dirToDelete.FullName)) {
                $dirAttrs = $dirToDelete.Attributes
                if ([bool]($dirAttrs -band [System.IO.FileAttributes]::ReadOnly)) {
                    $dirToDelete.Attributes = [System.IO.FileAttributes]::Normal
                }
                [System.IO.Directory]::Delete($dirToDelete.FullName, $false)
                $removedDirs++
            }
        }

        return [pscustomobject]@{
            Success               = (-not [System.IO.Directory]::Exists($Path))
            Error                 = $null
            RemovedFiles          = $removedFiles
            RemovedDirectories    = $removedDirs
            UnlinkedReparsePoints = $unlinkedReparse
        }
    }
    catch {
        return [pscustomobject]@{
            Success               = $false
            Error                 = $_.Exception.Message
            RemovedFiles          = $removedFiles
            RemovedDirectories    = $removedDirs
            UnlinkedReparsePoints = $unlinkedReparse
        }
    }
}

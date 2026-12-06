# Fast, reparse-point-safe directory metrics calculator for WinDevHygiene.
# Uses a compiled C# 5 .NET helper (via Add-Type) for 100x faster traversal on large
# node_modules / Cargo / package caches, with an automatic pure PowerShell fallback.
# Never traverses symbolic links, directory junctions, or mount points.
# Compatible with Windows PowerShell 5.1 and PowerShell 7+.

$script:FastSizerAttempted = $false
$script:FastSizerAvailable = $false

function Initialize-FastDirectorySizer {
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    if ($script:FastSizerAttempted) {
        return $script:FastSizerAvailable
    }

    $script:FastSizerAttempted = $true

    if ('WinDevHygiene.FastDirectorySizer' -as [type]) {
        $script:FastSizerAvailable = $true
        return $true
    }

    $csharpSource = @'
using System;
using System.Collections.Generic;
using System.IO;

namespace WinDevHygiene
{
    public sealed class DirectoryMetricsSnapshot
    {
        public string Path { get; set; }
        public bool Exists { get; set; }
        public bool IsReparsePoint { get; set; }
        public long SizeBytes { get; set; }
        public int FileCount { get; set; }
        public int DirectoryCount { get; set; }
        public DateTime LastModifiedUtc { get; set; }
        public int SkippedReparsePoints { get; set; }
        public int AccessErrors { get; set; }
    }

    public static class FastDirectorySizer
    {
        public static DirectoryMetricsSnapshot Measure(string path)
        {
            DirectoryMetricsSnapshot snap = new DirectoryMetricsSnapshot();
            snap.Path = path;
            snap.LastModifiedUtc = DateTime.MinValue;

            if (string.IsNullOrEmpty(path) || !Directory.Exists(path))
            {
                snap.Exists = false;
                return snap;
            }

            DirectoryInfo rootInfo = new DirectoryInfo(path);
            snap.Path = rootInfo.FullName;
            snap.Exists = true;

            DateTime latestWriteUtc = rootInfo.LastWriteTimeUtc;
            FileAttributes rootAttrs = rootInfo.Attributes;
            if ((int)rootAttrs != -1 && (rootAttrs & FileAttributes.ReparsePoint) != 0)
            {
                snap.IsReparsePoint = true;
                snap.SkippedReparsePoints = 1;
                snap.LastModifiedUtc = latestWriteUtc;
                return snap;
            }

            Stack<DirectoryInfo> stack = new Stack<DirectoryInfo>();
            stack.Push(rootInfo);

            while (stack.Count > 0)
            {
                DirectoryInfo current = stack.Pop();
                try
                {
                    if (current.LastWriteTimeUtc > latestWriteUtc)
                    {
                        latestWriteUtc = current.LastWriteTimeUtc;
                    }
                }
                catch (IOException) { }
                catch (UnauthorizedAccessException) { }

                IEnumerable<FileSystemInfo> entries;
                try
                {
                    entries = current.EnumerateFileSystemInfos();
                }
                catch (UnauthorizedAccessException)
                {
                    snap.AccessErrors++;
                    continue;
                }
                catch (PathTooLongException)
                {
                    snap.AccessErrors++;
                    continue;
                }
                catch (DirectoryNotFoundException)
                {
                    snap.AccessErrors++;
                    continue;
                }
                catch (IOException)
                {
                    snap.AccessErrors++;
                    continue;
                }

                IEnumerator<FileSystemInfo> enumerator = null;
                try
                {
                    enumerator = entries.GetEnumerator();
                    while (true)
                    {
                        bool moved;
                        try
                        {
                            moved = enumerator.MoveNext();
                        }
                        catch (UnauthorizedAccessException)
                        {
                            snap.AccessErrors++;
                            break;
                        }
                        catch (PathTooLongException)
                        {
                            snap.AccessErrors++;
                            break;
                        }
                        catch (IOException)
                        {
                            snap.AccessErrors++;
                            break;
                        }

                        if (!moved)
                        {
                            break;
                        }

                        FileSystemInfo entry = enumerator.Current;
                        if (entry == null)
                        {
                            continue;
                        }

                        try
                        {
                            FileAttributes attrs = entry.Attributes;
                            if ((int)attrs != -1 && (attrs & FileAttributes.ReparsePoint) != 0)
                            {
                                snap.SkippedReparsePoints++;
                                continue;
                            }

                            DirectoryInfo subDir = entry as DirectoryInfo;
                            if (subDir != null)
                            {
                                snap.DirectoryCount++;
                                stack.Push(subDir);
                            }
                            else
                            {
                                FileInfo fi = entry as FileInfo;
                                if (fi != null)
                                {
                                    snap.FileCount++;
                                    snap.SizeBytes += fi.Length;
                                    if (fi.LastWriteTimeUtc > latestWriteUtc)
                                    {
                                        latestWriteUtc = fi.LastWriteTimeUtc;
                                    }
                                }
                            }
                        }
                        catch (UnauthorizedAccessException)
                        {
                            snap.AccessErrors++;
                        }
                        catch (PathTooLongException)
                        {
                            snap.AccessErrors++;
                        }
                        catch (FileNotFoundException)
                        {
                            snap.AccessErrors++;
                        }
                        catch (IOException)
                        {
                            snap.AccessErrors++;
                        }
                    }
                }
                finally
                {
                    if (enumerator != null)
                    {
                        enumerator.Dispose();
                    }
                }
            }

            snap.LastModifiedUtc = latestWriteUtc;
            return snap;
        }
    }
}
'@

    try {
        Add-Type -TypeDefinition $csharpSource -Language CSharp -ErrorAction Stop
        $script:FastSizerAvailable = $true
    }
    catch {
        $script:FastSizerAvailable = $false
    }

    return $script:FastSizerAvailable
}

function Test-IsReparsePoint {
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory = $true)]
        [object]$Target
    )

    try {
        if ($Target -is [System.IO.FileSystemInfo]) {
            $attrs = $Target.Attributes
            if ([int]$attrs -eq -1) {
                return $false
            }
            return [bool]($attrs -band [System.IO.FileAttributes]::ReparsePoint)
        }

        $pathString = [string]$Target
        if ([string]::IsNullOrWhiteSpace($pathString)) {
            return $false
        }

        if (-not [System.IO.Directory]::Exists($pathString) -and -not [System.IO.File]::Exists($pathString)) {
            return $false
        }

        $attrs = [System.IO.File]::GetAttributes($pathString)
        return [bool]($attrs -band [System.IO.FileAttributes]::ReparsePoint)
    }
    catch {
        return $false
    }
}

function Get-SafeDirectoryMetrics {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,

        [Parameter()]
        [datetime]$ReferenceUtc = ([datetime]::UtcNow)
    )

    if (Initialize-FastDirectorySizer) {
        $snap = [WinDevHygiene.FastDirectorySizer]::Measure($Path)
        $ageDays = 0
        if ($snap.Exists -and $snap.LastModifiedUtc -gt [datetime]::MinValue) {
            $ageDays = [int][Math]::Floor(($ReferenceUtc - $snap.LastModifiedUtc).TotalDays)
            if ($ageDays -lt 0) { $ageDays = 0 }
        }
        return [pscustomobject]@{
            Path                 = $snap.Path
            Exists               = $snap.Exists
            IsReparsePoint       = $snap.IsReparsePoint
            SizeBytes            = [int64]$snap.SizeBytes
            FileCount            = [int]$snap.FileCount
            DirectoryCount       = [int]$snap.DirectoryCount
            LastModifiedUtc      = $snap.LastModifiedUtc
            AgeDays              = $ageDays
            SkippedReparsePoints = [int]$snap.SkippedReparsePoints
            AccessErrors         = [int]$snap.AccessErrors
        }
    }

    # Pure PowerShell fallback (for ConstrainedLanguageMode or restricted environments)
    $sizeBytes = [int64]0
    $fileCount = 0
    $directoryCount = 0
    $skippedReparsePoints = 0
    $accessErrors = 0
    $isRootReparse = $false

    if (-not [System.IO.Directory]::Exists($Path)) {
        return [pscustomobject]@{
            Path                 = $Path
            Exists               = $false
            IsReparsePoint       = $false
            SizeBytes            = [int64]0
            FileCount            = 0
            DirectoryCount       = 0
            LastModifiedUtc      = [datetime]::MinValue
            AgeDays              = 0
            SkippedReparsePoints = 0
            AccessErrors         = 0
        }
    }

    $rootInfo = New-Object System.IO.DirectoryInfo($Path)
    $latestWriteUtc = $rootInfo.LastWriteTimeUtc

    if (Test-IsReparsePoint -Target $rootInfo) {
        $isRootReparse = $true
        $skippedReparsePoints = 1
        $ageDays = [Math]::Max(0, [int][Math]::Floor(($ReferenceUtc - $latestWriteUtc).TotalDays))
        return [pscustomobject]@{
            Path                 = $rootInfo.FullName
            Exists               = $true
            IsReparsePoint       = $true
            SizeBytes            = [int64]0
            FileCount            = 0
            DirectoryCount       = 0
            LastModifiedUtc      = $latestWriteUtc
            AgeDays              = $ageDays
            SkippedReparsePoints = $skippedReparsePoints
            AccessErrors         = 0
        }
    }

    $stack = New-Object 'System.Collections.Generic.Stack[System.IO.DirectoryInfo]'
    $stack.Push($rootInfo)

    while ($stack.Count -gt 0) {
        $currentDir = $stack.Pop()

        if ($currentDir.LastWriteTimeUtc -gt $latestWriteUtc) {
            $latestWriteUtc = $currentDir.LastWriteTimeUtc
        }

        $entries = $null
        try {
            $entries = $currentDir.EnumerateFileSystemInfos()
        }
        catch {
            $accessErrors++
            continue
        }

        if ($null -eq $entries) {
            continue
        }

        $enumerator = $null
        try {
            $enumerator = $entries.GetEnumerator()
            while ($true) {
                $moved = $false
                try {
                    $moved = $enumerator.MoveNext()
                }
                catch {
                    $accessErrors++
                    break
                }

                if (-not $moved) {
                    break
                }

                $entry = $enumerator.Current
                if ($null -eq $entry) {
                    continue
                }

                try {
                    $attrs = $entry.Attributes
                    if ([bool]($attrs -band [System.IO.FileAttributes]::ReparsePoint)) {
                        $skippedReparsePoints++
                        continue
                    }

                    if ($entry -is [System.IO.DirectoryInfo]) {
                        $directoryCount++
                        $stack.Push($entry)
                    }
                    elseif ($entry -is [System.IO.FileInfo]) {
                        $fileCount++
                        $sizeBytes += $entry.Length
                        if ($entry.LastWriteTimeUtc -gt $latestWriteUtc) {
                            $latestWriteUtc = $entry.LastWriteTimeUtc
                        }
                    }
                }
                catch {
                    $accessErrors++
                }
            }
        }
        finally {
            if ($null -ne $enumerator) {
                $enumerator.Dispose()
            }
        }
    }

    $computedAge = [int][Math]::Floor(($ReferenceUtc - $latestWriteUtc).TotalDays)
    if ($computedAge -lt 0) {
        $computedAge = 0
    }

    return [pscustomobject]@{
        Path                 = $rootInfo.FullName
        Exists               = $true
        IsReparsePoint       = $isRootReparse
        SizeBytes            = $sizeBytes
        FileCount            = $fileCount
        DirectoryCount       = $directoryCount
        LastModifiedUtc      = $latestWriteUtc
        AgeDays              = $computedAge
        SkippedReparsePoints = $skippedReparsePoints
        AccessErrors         = $accessErrors
    }
}

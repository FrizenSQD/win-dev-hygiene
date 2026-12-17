<#
.SYNOPSIS
    Zero-dependency native PowerShell test suite for WinDevHygiene.
.DESCRIPTION
    Runs unit, guardrail, filesystem safety (including real Windows directory junctions),
    report export, and CLI wrapper integration tests. Compatible with Windows PowerShell 5.1
    and PowerShell 7+. Exits with code 0 on 100% pass or code 1 on any failure.
#>
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'

$repoRoot = Split-Path -Parent $PSScriptRoot
$manifestPath = Join-Path -Path (Join-Path -Path $repoRoot -ChildPath 'WinDevHygiene') -ChildPath 'WinDevHygiene.psd1'
$cliScriptPath = Join-Path -Path (Join-Path -Path $repoRoot -ChildPath 'bin') -ChildPath 'win-dev-hygiene.ps1'

$psExe = if ($PSVersionTable.PSEdition -eq 'Core') {
    (Get-Command pwsh -ErrorAction Stop).Source
}
else {
    Join-Path -Path $PSHOME -ChildPath 'powershell.exe'
}

$script:TotalTests = 0
$script:PassedTests = 0
$script:FailedTests = New-Object 'System.Collections.Generic.List[object]'
$script:SuiteStopwatch = [System.Diagnostics.Stopwatch]::StartNew()

function Assert-True {
    param([bool]$Condition, [string]$Message)
    if (-not $Condition) {
        throw ("Assertion failed: {0}" -f $Message)
    }
}

function Assert-Equal {
    param([object]$Expected, [object]$Actual, [string]$Message)
    if ($Expected -ne $Actual) {
        throw ("Assertion failed ({0}): Expected '{1}', Actual '{2}'" -f $Message, $Expected, $Actual)
    }
}

function Assert-Contains {
    param([string]$Haystack, [string]$Needle, [string]$Message)
    if ([string]::IsNullOrEmpty($Haystack) -or $Haystack.IndexOf($Needle, [System.StringComparison]::OrdinalIgnoreCase) -lt 0) {
        throw ("Assertion failed ({0}): Expected text to contain '{1}'" -f $Message, $Needle)
    }
}

function Invoke-TestCase {
    param(
        [string]$Name,
        [scriptblock]$Body
    )

    $script:TotalTests++
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    try {
        & $Body
        $sw.Stop()
        $script:PassedTests++
        Write-Host ("[PASS] {0} ({1} ms)" -f $Name, $sw.ElapsedMilliseconds) -ForegroundColor Green
    }
    catch {
        $sw.Stop()
        $errMsg = $_.Exception.Message
        $script:FailedTests.Add([pscustomobject]@{
            Name  = $Name
            Error = $errMsg
        })
        Write-Host ("[FAIL] {0} ({1} ms) -> {2}" -f $Name, $sw.ElapsedMilliseconds, $errMsg) -ForegroundColor Red
    }
}

function New-TestSandbox {
    $dir = [System.IO.Path]::Combine([System.IO.Path]::GetTempPath(), 'wdh-test-' + [guid]::NewGuid().ToString('N'))
    [void][System.IO.Directory]::CreateDirectory($dir)
    return $dir
}

function Remove-TestSandbox {
    param([string]$SandboxPath)
    if ([string]::IsNullOrWhiteSpace($SandboxPath) -or -not [System.IO.Directory]::Exists($SandboxPath)) {
        return
    }
    # Safely unlink any remaining reparse points before cleanup
    $root = New-Object System.IO.DirectoryInfo($SandboxPath)
    $stack = New-Object 'System.Collections.Generic.Stack[System.IO.DirectoryInfo]'
    $stack.Push($root)
    while ($stack.Count -gt 0) {
        $cur = $stack.Pop()
        try {
            foreach ($entry in $cur.EnumerateFileSystemInfos()) {
                if ([bool]($entry.Attributes -band [System.IO.FileAttributes]::ReparsePoint)) {
                    if ($entry -is [System.IO.DirectoryInfo]) {
                        [System.IO.Directory]::Delete($entry.FullName, $false)
                    }
                    else {
                        [System.IO.File]::Delete($entry.FullName)
                    }
                }
                elseif ($entry -is [System.IO.DirectoryInfo]) {
                    $stack.Push($entry)
                }
            }
        }
        catch {
            continue
        }
    }
    try {
        [System.IO.Directory]::Delete($SandboxPath, $true)
    }
    catch {
        Remove-Item -LiteralPath $SandboxPath -Recurse -Force -ErrorAction SilentlyContinue
    }
}

function New-SizedFile {
    param(
        [string]$FilePath,
        [int]$SizeBytes = 4096,
        [int]$AgeDays = 0
    )

    $parent = [System.IO.Path]::GetDirectoryName($FilePath)
    if (-not [System.IO.Directory]::Exists($parent)) {
        [void][System.IO.Directory]::CreateDirectory($parent)
    }
    $bytes = New-Object byte[] $SizeBytes
    for ($i = 0; $i -lt $bytes.Length; $i++) {
        $bytes[$i] = [byte](($i % 26) + 65)
    }
    [System.IO.File]::WriteAllBytes($FilePath, $bytes)

    if ($AgeDays -gt 0) {
        $ts = ([datetime]::UtcNow).AddDays(-$AgeDays)
        [System.IO.File]::SetLastWriteTimeUtc($FilePath, $ts)
    }
}

function Set-DirectoryTreeAge {
    param(
        [string]$DirectoryPath,
        [int]$AgeDays
    )

    $ts = ([datetime]::UtcNow).AddDays(-$AgeDays)
    $dirInfo = New-Object System.IO.DirectoryInfo($DirectoryPath)
    $allDirs = New-Object 'System.Collections.Generic.List[System.IO.DirectoryInfo]'
    $stack = New-Object 'System.Collections.Generic.Stack[System.IO.DirectoryInfo]'
    $stack.Push($dirInfo)

    while ($stack.Count -gt 0) {
        $d = $stack.Pop()
        $allDirs.Add($d)
        foreach ($entry in $d.EnumerateFileSystemInfos()) {
            if ([bool]($entry.Attributes -band [System.IO.FileAttributes]::ReparsePoint)) {
                continue
            }
            if ($entry -is [System.IO.DirectoryInfo]) {
                $stack.Push($entry)
            }
            else {
                [System.IO.File]::SetLastWriteTimeUtc($entry.FullName, $ts)
            }
        }
    }

    for ($i = $allDirs.Count - 1; $i -ge 0; $i--) {
        [System.IO.Directory]::SetLastWriteTimeUtc($allDirs[$i].FullName, $ts)
    }
}

function New-DirectoryJunction {
    param(
        [string]$LinkPath,
        [string]$TargetPath
    )

    $parent = [System.IO.Path]::GetDirectoryName($LinkPath)
    if (-not [System.IO.Directory]::Exists($parent)) {
        [void][System.IO.Directory]::CreateDirectory($parent)
    }
    $cmdLine = 'mklink /J "{0}" "{1}"' -f $LinkPath, $TargetPath
    $out = & cmd.exe /c $cmdLine 2>&1
    if ($LASTEXITCODE -ne 0) {
        throw ("Failed to create directory junction '{0}' -> '{1}': {2}" -f $LinkPath, $TargetPath, ($out -join ' '))
    }
}

function Invoke-CliProcess {
    param(
        [string[]]$Arguments
    )

    $fullArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $cliScriptPath) + $Arguments
    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $stdoutLines = & $psExe @fullArgs 2>&1
        $exitCode = $LASTEXITCODE
    }
    finally {
        $ErrorActionPreference = $prevEap
    }
    $text = ($stdoutLines | ForEach-Object { $_.ToString() }) -join [Environment]::NewLine
    return [pscustomobject]@{
        ExitCode = $exitCode
        Output   = $text
    }
}

function ConvertFrom-JsonArray {
    param(
        [string]$JsonText
    )

    $raw = $JsonText | ConvertFrom-Json
    if ($null -eq $raw) {
        return ,@()
    }
    $list = New-Object 'System.Collections.Generic.List[object]'
    if ($raw -is [System.Array]) {
        foreach ($item in $raw) {
            $list.Add($item)
        }
    }
    else {
        $list.Add($raw)
    }
    return ,$list.ToArray()
}

Write-Host ('=== WinDevHygiene Test Suite (PowerShell {0}) ===' -f $PSVersionTable.PSVersion) -ForegroundColor Cyan

# ------------------------------------------------------------------------------
# 1. Module Manifest Validation
# ------------------------------------------------------------------------------
Invoke-TestCase 'Manifest: Test-ModuleManifest validates version, author, and exports' {
    $manifest = Test-ModuleManifest -Path $manifestPath -ErrorAction Stop
    Assert-Equal '1.0.0' $manifest.Version.ToString() 'ModuleVersion'
    Assert-Contains $manifest.Author 'Timur Tugarin' 'Author name'
    Assert-Contains $manifest.Author 'FrizenSQD' 'Author handle'
    Assert-True ($manifest.ExportedFunctions.ContainsKey('Invoke-DevDiskScan')) 'Exports Invoke-DevDiskScan'
    Assert-True ($manifest.ExportedFunctions.ContainsKey('Get-DevGlobalCaches')) 'Exports Get-DevGlobalCaches'
    Assert-True ($manifest.ExportedFunctions.ContainsKey('Export-DevHygieneReport')) 'Exports Export-DevHygieneReport'
    Assert-True ($manifest.ExportedFunctions.ContainsKey('Clear-DevArtifacts')) 'Exports Clear-DevArtifacts'
}

# ------------------------------------------------------------------------------
# 2. Module Import & Exported Functions Check
# ------------------------------------------------------------------------------
Invoke-TestCase 'Module: Imports cleanly and exposes only public functions' {
    Import-Module -Name $manifestPath -Force -ErrorAction Stop
    $cmds = @(Get-Command -Module WinDevHygiene | Select-Object -ExpandProperty Name)
    Assert-True ($cmds -contains 'Invoke-DevDiskScan') 'Invoke-DevDiskScan exported'
    Assert-True ($cmds -contains 'Get-DevGlobalCaches') 'Get-DevGlobalCaches exported'
    Assert-True ($cmds -contains 'Export-DevHygieneReport') 'Export-DevHygieneReport exported'
    Assert-True ($cmds -contains 'Clear-DevArtifacts') 'Clear-DevArtifacts exported'
    Assert-True ($cmds -contains 'Get-DevArtifactCatalog') 'Get-DevArtifactCatalog exported'
    Assert-True ($cmds -notcontains 'Remove-DirectorySafely') 'Private helper must not be exported'
    Assert-True ($cmds -notcontains 'Test-SafeArtifactPath') 'Private guardrail must not be exported'
}

# ------------------------------------------------------------------------------
# 3. Artifact Catalog Inspection
# ------------------------------------------------------------------------------
Invoke-TestCase 'Catalog: Returns curated project rules and global cache entries' {
    $projectRules = @(Get-DevArtifactCatalog -Scope Project)
    $cacheRules = @(Get-DevArtifactCatalog -Scope GlobalCache)
    Assert-True ($projectRules.Count -ge 18) 'At least 18 project artifact rules'
    Assert-True ($cacheRules.Count -ge 10) 'At least 10 global cache entries'
    $rustOnly = @(Get-DevArtifactCatalog -Scope Project -Ecosystem Rust)
    Assert-Equal 1 $rustOnly.Count 'Rust has target rule'
    Assert-Equal 'target' $rustOnly[0].Name 'Rust target name'
}

# ------------------------------------------------------------------------------
# 4. Anchor-Validated Project Artifact Detection (All Ecosystems)
# ------------------------------------------------------------------------------
Invoke-TestCase 'Scan: Detects anchored artifacts across Node, Rust, Python, WebBuild, DotNet, Java, and Go' {
    $sandbox = New-TestSandbox
    try {
        # Node + WebBuild
        New-SizedFile -FilePath (Join-Path $sandbox 'web-app\package.json') -SizeBytes 128
        New-SizedFile -FilePath (Join-Path $sandbox 'web-app\node_modules\lodash\index.js') -SizeBytes 10240
        New-SizedFile -FilePath (Join-Path $sandbox 'web-app\.next\cache\chunk.js') -SizeBytes 8192
        New-SizedFile -FilePath (Join-Path $sandbox 'web-app\.turbo\cache.bin') -SizeBytes 4096

        # Rust
        New-SizedFile -FilePath (Join-Path $sandbox 'rust-cli\Cargo.toml') -SizeBytes 128
        New-SizedFile -FilePath (Join-Path $sandbox 'rust-cli\target\debug\app.exe') -SizeBytes 20480

        # Python
        New-SizedFile -FilePath (Join-Path $sandbox 'py-ml\pyproject.toml') -SizeBytes 128
        New-SizedFile -FilePath (Join-Path $sandbox 'py-ml\.venv\Lib\site-packages\pkg.py') -SizeBytes 12288
        New-SizedFile -FilePath (Join-Path $sandbox 'py-ml\__pycache__\main.cpython-312.pyc') -SizeBytes 2048
        New-SizedFile -FilePath (Join-Path $sandbox 'py-ml\.pytest_cache\v\cache\lastfailed') -SizeBytes 512
        New-SizedFile -FilePath (Join-Path $sandbox 'py-ml\.mypy_cache\3.12\main.meta.json') -SizeBytes 1024

        # DotNet
        New-SizedFile -FilePath (Join-Path $sandbox 'net-api\NetApi.csproj') -SizeBytes 256
        New-SizedFile -FilePath (Join-Path $sandbox 'net-api\bin\Debug\net8.0\NetApi.dll') -SizeBytes 16384
        New-SizedFile -FilePath (Join-Path $sandbox 'net-api\obj\project.assets.json') -SizeBytes 6144

        # Java Maven + Gradle
        New-SizedFile -FilePath (Join-Path $sandbox 'maven-svc\pom.xml') -SizeBytes 256
        New-SizedFile -FilePath (Join-Path $sandbox 'maven-svc\target\classes\App.class') -SizeBytes 4096
        New-SizedFile -FilePath (Join-Path $sandbox 'gradle-svc\build.gradle.kts') -SizeBytes 256
        New-SizedFile -FilePath (Join-Path $sandbox 'gradle-svc\build\libs\app.jar') -SizeBytes 8192
        New-SizedFile -FilePath (Join-Path $sandbox 'gradle-svc\.gradle\8.10\state.bin') -SizeBytes 2048

        # Go
        New-SizedFile -FilePath (Join-Path $sandbox 'go-tool\go.mod') -SizeBytes 128
        New-SizedFile -FilePath (Join-Path $sandbox 'go-tool\dist\tool.exe') -SizeBytes 10240
        New-SizedFile -FilePath (Join-Path $sandbox 'go-tool\coverage\cover.out') -SizeBytes 2048

        $results = @(Invoke-DevDiskScan -Path $sandbox)
        Assert-Equal 15 $results.Count 'Expected 15 anchored artifacts across all ecosystems'

        $ecos = @($results | Select-Object -ExpandProperty Ecosystem -Unique)
        foreach ($expectedEco in @('Node', 'WebBuild', 'Rust', 'Python', 'DotNet', 'Java', 'Go')) {
            Assert-True ($ecos -contains $expectedEco) ("Expected ecosystem '{0}' to be detected" -f $expectedEco)
        }

        $rustItem = $results | Where-Object { $_.ProjectName -eq 'rust-cli' -and $_.Name -eq 'target' }
        Assert-Equal 'Rust' $rustItem.Ecosystem 'Rust target classified as Rust'
        Assert-Equal 'Cargo.toml' $rustItem.AnchorFile 'Rust anchor file recorded'

        $mavenItem = $results | Where-Object { $_.ProjectName -eq 'maven-svc' -and $_.Name -eq 'target' }
        Assert-Equal 'Java' $mavenItem.Ecosystem 'Maven target classified as Java'
        Assert-Equal 'pom.xml' $mavenItem.AnchorFile 'Maven anchor file recorded'
    }
    finally {
        Remove-TestSandbox -SandboxPath $sandbox
    }
}

# ------------------------------------------------------------------------------
# 5. Anti-False-Positive Anchor Validation
# ------------------------------------------------------------------------------
Invoke-TestCase 'Scan: Ignores unanchored target, build, bin, obj, dist, and node_modules folders' {
    $sandbox = New-TestSandbox
    try {
        # Random folders with no project anchors nearby
        New-SizedFile -FilePath (Join-Path $sandbox 'notes\target\important-plan.txt') -SizeBytes 8192
        New-SizedFile -FilePath (Join-Path $sandbox 'notes\build\architecture.md') -SizeBytes 4096
        New-SizedFile -FilePath (Join-Path $sandbox 'scripts\bin\my-tool.ps1') -SizeBytes 2048
        New-SizedFile -FilePath (Join-Path $sandbox '3d-models\obj\mesh.obj') -SizeBytes 4096
        New-SizedFile -FilePath (Join-Path $sandbox 'exports\dist\release.txt') -SizeBytes 2048
        New-SizedFile -FilePath (Join-Path $sandbox 'misc\node_modules\readme.txt') -SizeBytes 2048

        # One real anchored project inside the same tree
        New-SizedFile -FilePath (Join-Path $sandbox 'real-app\package.json') -SizeBytes 64
        New-SizedFile -FilePath (Join-Path $sandbox 'real-app\node_modules\pkg\index.js') -SizeBytes 4096

        $results = @(Invoke-DevDiskScan -Path $sandbox)
        Assert-Equal 1 $results.Count 'Only the real anchored node_modules should be flagged'
        Assert-Equal 'real-app' $results[0].ProjectName 'Flagged project must be real-app'
    }
    finally {
        Remove-TestSandbox -SandboxPath $sandbox
    }
}

# ------------------------------------------------------------------------------
# 6. No Nested Double-Counting
# ------------------------------------------------------------------------------
Invoke-TestCase 'Scan: Does not emit duplicate nested artifacts inside node_modules' {
    $sandbox = New-TestSandbox
    try {
        New-SizedFile -FilePath (Join-Path $sandbox 'monorepo\package.json') -SizeBytes 100
        New-SizedFile -FilePath (Join-Path $sandbox 'monorepo\node_modules\dep-a\package.json') -SizeBytes 100
        New-SizedFile -FilePath (Join-Path $sandbox 'monorepo\node_modules\dep-a\node_modules\dep-b\index.js') -SizeBytes 5000

        $results = @(Invoke-DevDiskScan -Path $sandbox)
        Assert-Equal 1 $results.Count 'Nested node_modules should not be double-reported'
        Assert-Equal 5100 $results[0].SizeBytes 'Top-level node_modules size includes nested files once'
    }
    finally {
        Remove-TestSandbox -SandboxPath $sandbox
    }
}

# ------------------------------------------------------------------------------
# 7. VCS Directory Exclusion
# ------------------------------------------------------------------------------
Invoke-TestCase 'Scan: Never traverses into .git directories' {
    $sandbox = New-TestSandbox
    try {
        New-SizedFile -FilePath (Join-Path $sandbox 'repo\.git\fake-sub\package.json') -SizeBytes 64
        New-SizedFile -FilePath (Join-Path $sandbox 'repo\.git\fake-sub\node_modules\a.js') -SizeBytes 8192

        $results = @(Invoke-DevDiskScan -Path $sandbox)
        Assert-Equal 0 $results.Count 'Artifacts hidden inside .git must be ignored'
    }
    finally {
        Remove-TestSandbox -SandboxPath $sandbox
    }
}

# ------------------------------------------------------------------------------
# 8. Reparse Point / Directory Junction Safety Exclusion
# ------------------------------------------------------------------------------
Invoke-TestCase 'Safety: Skips directory junctions during sizing and scanning' {
    $sandbox = New-TestSandbox
    try {
        # External protected directory with large payload
        $externalDir = Join-Path $sandbox 'external-secret'
        New-SizedFile -FilePath (Join-Path $externalDir 'vault.dat') -SizeBytes 65536
        New-SizedFile -FilePath (Join-Path $externalDir 'package.json') -SizeBytes 64
        New-SizedFile -FilePath (Join-Path $externalDir 'node_modules\secret.js') -SizeBytes 32768

        # Project containing a junction inside node_modules AND a junction pointing to external workspace
        $workspace = Join-Path $sandbox 'workspace'
        New-SizedFile -FilePath (Join-Path $workspace 'app\package.json') -SizeBytes 64
        New-SizedFile -FilePath (Join-Path $workspace 'app\node_modules\real-file.js') -SizeBytes 2048
        New-DirectoryJunction -LinkPath (Join-Path $workspace 'app\node_modules\linked-outside') -TargetPath $externalDir
        New-DirectoryJunction -LinkPath (Join-Path $workspace 'linked-project') -TargetPath $externalDir

        $results = @(Invoke-DevDiskScan -Path $workspace)
        Assert-Equal 1 $results.Count 'Linked project junction must not be traversed'
        Assert-Equal 2048 $results[0].SizeBytes 'Size must exclude files across nested junction'
        Assert-True ($results[0].SkippedReparsePoints -ge 1) 'SkippedReparsePoints must record skipped junction'
    }
    finally {
        Remove-TestSandbox -SandboxPath $sandbox
    }
}

# ------------------------------------------------------------------------------
# 9. Age Filtering (-MinAgeDays)
# ------------------------------------------------------------------------------
Invoke-TestCase 'Filter: -MinAgeDays accurately separates stale and fresh artifacts' {
    $sandbox = New-TestSandbox
    try {
        # Stale project (45 days old)
        New-SizedFile -FilePath (Join-Path $sandbox 'stale-app\package.json') -SizeBytes 64 -AgeDays 45
        New-SizedFile -FilePath (Join-Path $sandbox 'stale-app\node_modules\old.js') -SizeBytes 4096
        Set-DirectoryTreeAge -DirectoryPath (Join-Path $sandbox 'stale-app\node_modules') -AgeDays 45

        # Fresh project (0 days old)
        New-SizedFile -FilePath (Join-Path $sandbox 'fresh-app\package.json') -SizeBytes 64
        New-SizedFile -FilePath (Join-Path $sandbox 'fresh-app\node_modules\new.js') -SizeBytes 4096

        $staleOnly = @(Invoke-DevDiskScan -Path $sandbox -MinAgeDays 30)
        Assert-Equal 1 $staleOnly.Count 'Only stale-app should match -MinAgeDays 30'
        Assert-Equal 'stale-app' $staleOnly[0].ProjectName 'Matched project must be stale-app'
        Assert-True ($staleOnly[0].AgeDays -ge 44) 'AgeDays should reflect ~45 days'

        $allItems = @(Invoke-DevDiskScan -Path $sandbox -MinAgeDays 0)
        Assert-Equal 2 $allItems.Count 'Both stale and fresh should match -MinAgeDays 0'
    }
    finally {
        Remove-TestSandbox -SandboxPath $sandbox
    }
}

# ------------------------------------------------------------------------------
# 10. Size Filtering (-MinSizeMB)
# ------------------------------------------------------------------------------
Invoke-TestCase 'Filter: -MinSizeMB filters artifacts below threshold' {
    $sandbox = New-TestSandbox
    try {
        New-SizedFile -FilePath (Join-Path $sandbox 'tiny-app\Cargo.toml') -SizeBytes 64
        New-SizedFile -FilePath (Join-Path $sandbox 'tiny-app\target\small.bin') -SizeBytes 10240

        New-SizedFile -FilePath (Join-Path $sandbox 'big-app\Cargo.toml') -SizeBytes 64
        New-SizedFile -FilePath (Join-Path $sandbox 'big-app\target\large.bin') -SizeBytes (1536 * 1024) # 1.5 MB

        $filtered = @(Invoke-DevDiskScan -Path $sandbox -MinSizeMB 1)
        Assert-Equal 1 $filtered.Count 'Only artifacts >= 1 MB should match'
        Assert-Equal 'big-app' $filtered[0].ProjectName 'Matched project must be big-app'
    }
    finally {
        Remove-TestSandbox -SandboxPath $sandbox
    }
}

# ------------------------------------------------------------------------------
# 11. Ecosystem Filtering (-Ecosystem Rust,Node)
# ------------------------------------------------------------------------------
Invoke-TestCase 'Filter: -Ecosystem supports comma-separated strings and arrays' {
    $sandbox = New-TestSandbox
    try {
        New-SizedFile -FilePath (Join-Path $sandbox 'n\package.json') -SizeBytes 64
        New-SizedFile -FilePath (Join-Path $sandbox 'n\node_modules\a.js') -SizeBytes 4096
        New-SizedFile -FilePath (Join-Path $sandbox 'r\Cargo.toml') -SizeBytes 64
        New-SizedFile -FilePath (Join-Path $sandbox 'r\target\a.rlib') -SizeBytes 4096
        New-SizedFile -FilePath (Join-Path $sandbox 'p\pyproject.toml') -SizeBytes 64
        New-SizedFile -FilePath (Join-Path $sandbox 'p\.venv\pyvenv.cfg') -SizeBytes 256
        New-SizedFile -FilePath (Join-Path $sandbox 'g\go.mod') -SizeBytes 64
        New-SizedFile -FilePath (Join-Path $sandbox 'g\dist\bin.exe') -SizeBytes 4096

        $csvStyle = @(Invoke-DevDiskScan -Path $sandbox -Ecosystem 'Rust,Node')
        Assert-Equal 2 $csvStyle.Count 'Comma-separated Rust,Node should return 2 items'

        $arrStyle = @(Invoke-DevDiskScan -Path $sandbox -Ecosystem @('Rust', 'Node'))
        Assert-Equal 2 $arrStyle.Count 'Array @("Rust","Node") should return 2 items'

        foreach ($item in $arrStyle) {
            Assert-True (@('Rust', 'Node') -contains $item.Ecosystem) 'Only Rust and Node allowed'
        }
    }
    finally {
        Remove-TestSandbox -SandboxPath $sandbox
    }
}

# ------------------------------------------------------------------------------
# 12. MaxDepth Traversal Enforcement
# ------------------------------------------------------------------------------
Invoke-TestCase 'Filter: -MaxDepth bounds directory recursion accurately' {
    $sandbox = New-TestSandbox
    try {
        # Depth 2: sandbox(0)/shallow(1)/node_modules(2)
        New-SizedFile -FilePath (Join-Path $sandbox 'shallow\package.json') -SizeBytes 64
        New-SizedFile -FilePath (Join-Path $sandbox 'shallow\node_modules\a.js') -SizeBytes 2048

        # Depth 5: sandbox(0)/a(1)/b(2)/c(3)/deep(4)/node_modules(5)
        New-SizedFile -FilePath (Join-Path $sandbox 'a\b\c\deep\package.json') -SizeBytes 64
        New-SizedFile -FilePath (Join-Path $sandbox 'a\b\c\deep\node_modules\b.js') -SizeBytes 2048

        $shallowScan = @(Invoke-DevDiskScan -Path $sandbox -MaxDepth 2)
        Assert-Equal 1 $shallowScan.Count 'MaxDepth 2 should only find shallow project'
        Assert-Equal 'shallow' $shallowScan[0].ProjectName 'Shallow project found'

        $deepScan = @(Invoke-DevDiskScan -Path $sandbox -MaxDepth 6)
        Assert-Equal 2 $deepScan.Count 'MaxDepth 6 should find both shallow and deep projects'
    }
    finally {
        Remove-TestSandbox -SandboxPath $sandbox
    }
}

# ------------------------------------------------------------------------------
# 13. Scan Output Formats (Json, Csv, Table)
# ------------------------------------------------------------------------------
Invoke-TestCase 'Scan Formats: -Format Json returns valid JSON array even for 1 item; Csv and Table work' {
    $sandbox = New-TestSandbox
    try {
        New-SizedFile -FilePath (Join-Path $sandbox 'solo\Cargo.toml') -SizeBytes 64
        New-SizedFile -FilePath (Join-Path $sandbox 'solo\target\app.exe') -SizeBytes 8192

        $jsonOut = Invoke-DevDiskScan -Path $sandbox -Format Json
        Assert-True ($jsonOut.TrimStart().StartsWith('[')) 'JSON output must be a JSON array even for 1 item'
        $parsedJson = $jsonOut | ConvertFrom-Json
        Assert-Equal 1 @($parsedJson).Count 'Parsed JSON has 1 element'
        Assert-Equal 'Rust' @($parsedJson)[0].Ecosystem 'JSON element ecosystem is Rust'

        $csvOut = Invoke-DevDiskScan -Path $sandbox -Format Csv
        $parsedCsv = $csvOut | ConvertFrom-Csv
        Assert-Equal 1 @($parsedCsv).Count 'Parsed CSV has 1 row'
        Assert-Equal '8192' @($parsedCsv)[0].SizeBytes 'CSV SizeBytes matches'

        $tableOut = Invoke-DevDiskScan -Path $sandbox -Format Table
        Assert-Contains $tableOut 'solo' 'Table contains project name'
        Assert-Contains $tableOut 'Summary: 1 artifact(s)' 'Table includes summary line'
    }
    finally {
        Remove-TestSandbox -SandboxPath $sandbox
    }
}

# ------------------------------------------------------------------------------
# 14. Global Caches Discovery (Read-Only)
# ------------------------------------------------------------------------------
Invoke-TestCase 'Global Caches: Get-DevGlobalCaches discovers sizes, filters by ecosystem, and handles missing dirs' {
    $sandbox = New-TestSandbox
    try {
        $fakeNpm = Join-Path $sandbox 'npm-cache'
        $fakeCargo = Join-Path $sandbox 'cargo-cache'
        $missingUv = Join-Path $sandbox 'uv-missing'

        New-SizedFile -FilePath (Join-Path $fakeNpm 'tarball1.tgz') -SizeBytes 10000
        New-SizedFile -FilePath (Join-Path $fakeCargo 'crate1.crate') -SizeBytes 25000

        $custom = @{
            'npm-cache'   = @{ Path = $fakeNpm; Ecosystem = 'Node'; RebuildHint = 'npm cache clean --force' }
            'cargo-cache' = @{ Path = $fakeCargo; Ecosystem = 'Rust'; RebuildHint = 'cargo cache -a' }
            'uv-cache'    = @{ Path = $missingUv; Ecosystem = 'Python'; RebuildHint = 'uv cache clean' }
        }

        $existing = @(Get-DevGlobalCaches -CustomLocations $custom)
        Assert-Equal 2 $existing.Count 'Only existing caches returned by default'
        Assert-Equal 'cargo-cache' $existing[0].Name 'Largest cache sorted first'
        Assert-Equal 25000 $existing[0].SizeBytes 'Exact cargo cache size'

        $withMissing = @(Get-DevGlobalCaches -CustomLocations $custom -IncludeMissing)
        Assert-Equal 3 $withMissing.Count '-IncludeMissing includes non-existent caches'

        $rustOnly = @(Get-DevGlobalCaches -CustomLocations $custom -Ecosystem Rust)
        Assert-Equal 1 $rustOnly.Count 'Ecosystem filter restricts global caches'
    }
    finally {
        Remove-TestSandbox -SandboxPath $sandbox
    }
}

# ------------------------------------------------------------------------------
# 15. Cleaner DryRun Default Behavior
# ------------------------------------------------------------------------------
Invoke-TestCase 'Cleaner: Default invocation without -Apply is DryRun and deletes zero files' {
    $sandbox = New-TestSandbox
    try {
        New-SizedFile -FilePath (Join-Path $sandbox 'app\package.json') -SizeBytes 64
        $nmFile = Join-Path $sandbox 'app\node_modules\pkg\index.js'
        New-SizedFile -FilePath $nmFile -SizeBytes 12345

        $summary = Invoke-DevDiskScan -Path $sandbox | Clear-DevArtifacts
        Assert-Equal 'DryRun' $summary.Mode 'Default mode must be DryRun'
        Assert-Equal 0 $summary.DeletedCount 'DeletedCount must be 0 in DryRun'
        Assert-Equal 1 $summary.WouldDeleteCount 'WouldDeleteCount must be 1'
        Assert-Equal 0 $summary.ReclaimedBytes 'ReclaimedBytes must be 0 in DryRun'
        Assert-Equal 12345 $summary.PlannedBytes 'PlannedBytes matches artifact size'
        Assert-True (Test-Path -LiteralPath $nmFile) 'Artifact file must remain untouched on disk'
    }
    finally {
        Remove-TestSandbox -SandboxPath $sandbox
    }
}

# ------------------------------------------------------------------------------
# 16. Cleaner -DryRun Overrides -Apply
# ------------------------------------------------------------------------------
Invoke-TestCase 'Cleaner: Passing both -DryRun and -Apply stays in safe DryRun mode' {
    $sandbox = New-TestSandbox
    try {
        New-SizedFile -FilePath (Join-Path $sandbox 'app\Cargo.toml') -SizeBytes 64
        $targetFile = Join-Path $sandbox 'app\target\debug.bin'
        New-SizedFile -FilePath $targetFile -SizeBytes 4096

        $summary = Invoke-DevDiskScan -Path $sandbox | Clear-DevArtifacts -DryRun -Apply -WarningAction SilentlyContinue
        Assert-Equal 'DryRun' $summary.Mode 'DryRun must take precedence over Apply'
        Assert-Equal 0 $summary.DeletedCount 'Zero files deleted'
        Assert-True (Test-Path -LiteralPath $targetFile) 'File must still exist'
    }
    finally {
        Remove-TestSandbox -SandboxPath $sandbox
    }
}

# ------------------------------------------------------------------------------
# 17. Cleaner -WhatIf Protection
# ------------------------------------------------------------------------------
Invoke-TestCase 'Cleaner: -WhatIf prevents deletion even when -Apply is set' {
    $sandbox = New-TestSandbox
    try {
        New-SizedFile -FilePath (Join-Path $sandbox 'app\Cargo.toml') -SizeBytes 64
        $targetFile = Join-Path $sandbox 'app\target\debug.bin'
        New-SizedFile -FilePath $targetFile -SizeBytes 8192

        $summary = Invoke-DevDiskScan -Path $sandbox | Clear-DevArtifacts -Apply -WhatIf
        Assert-Equal 'DryRun' $summary.Mode 'WhatIf mode reports DryRun'
        Assert-Equal 0 $summary.DeletedCount 'DeletedCount is 0 under WhatIf'
        Assert-True (Test-Path -LiteralPath $targetFile) 'Artifact must remain intact under WhatIf'
    }
    finally {
        Remove-TestSandbox -SandboxPath $sandbox
    }
}

# ------------------------------------------------------------------------------
# 18. Cleaner Real Deletion with -Apply & Reclaimed Bytes Accounting
# ------------------------------------------------------------------------------
Invoke-TestCase 'Cleaner: -Apply deletes stale artifacts, preserves source code, and accounts bytes accurately' {
    $sandbox = New-TestSandbox
    try {
        $srcFile = Join-Path $sandbox 'rust-svc\src\main.rs'
        $cargoToml = Join-Path $sandbox 'rust-svc\Cargo.toml'
        $targetDir = Join-Path $sandbox 'rust-svc\target'

        New-SizedFile -FilePath $cargoToml -SizeBytes 128
        New-SizedFile -FilePath $srcFile -SizeBytes 512
        New-SizedFile -FilePath (Join-Path $targetDir 'debug\svc.exe') -SizeBytes 20000
        New-SizedFile -FilePath (Join-Path $targetDir 'debug\deps\lib.rlib') -SizeBytes 15000

        # Also make one artifact file ReadOnly to verify clean attribute stripping
        $roFile = Join-Path $targetDir 'debug\readonly.lock'
        New-SizedFile -FilePath $roFile -SizeBytes 5000
        [System.IO.File]::SetAttributes($roFile, [System.IO.FileAttributes]::ReadOnly)

        $summary = Invoke-DevDiskScan -Path $sandbox | Clear-DevArtifacts -Apply
        Assert-Equal 'Apply' $summary.Mode 'Mode should be Apply'
        Assert-Equal 1 $summary.DeletedCount 'DeletedCount should be 1'
        Assert-Equal 0 $summary.FailedCount 'FailedCount should be 0'
        Assert-Equal 40000 $summary.ReclaimedBytes 'ReclaimedBytes must equal exact sum (40000)'
        Assert-True (-not (Test-Path -LiteralPath $targetDir)) 'target directory must be deleted'
        Assert-True (Test-Path -LiteralPath $cargoToml) 'Cargo.toml must be preserved'
        Assert-True (Test-Path -LiteralPath $srcFile) 'Source code must be preserved'
    }
    finally {
        Remove-TestSandbox -SandboxPath $sandbox
    }
}

# ------------------------------------------------------------------------------
# 19. Cleaner Nested Junction Safety During -Apply
# ------------------------------------------------------------------------------
Invoke-TestCase 'Cleaner: -Apply unlinks nested junction inside node_modules without harming external target' {
    $sandbox = New-TestSandbox
    try {
        $externalDir = Join-Path $sandbox 'external-do-not-delete'
        $secretFile = Join-Path $externalDir 'precious.txt'
        New-SizedFile -FilePath $secretFile -SizeBytes 4096

        $appDir = Join-Path $sandbox 'app'
        $nmDir = Join-Path $appDir 'node_modules'
        New-SizedFile -FilePath (Join-Path $appDir 'package.json') -SizeBytes 64
        New-SizedFile -FilePath (Join-Path $nmDir 'local.js') -SizeBytes 2048
        New-DirectoryJunction -LinkPath (Join-Path $nmDir 'ext-link') -TargetPath $externalDir

        $summary = Clear-DevArtifacts -Path $nmDir -Apply
        Assert-Equal 1 $summary.DeletedCount 'node_modules deleted'
        Assert-True (-not (Test-Path -LiteralPath $nmDir)) 'node_modules removed'
        Assert-True (Test-Path -LiteralPath $secretFile) 'CRITICAL: External target file must NOT be deleted!'
    }
    finally {
        Remove-TestSandbox -SandboxPath $sandbox
    }
}

# ------------------------------------------------------------------------------
# 20. Safety Guardrails Refusal on Protected & Unsafe Paths
# ------------------------------------------------------------------------------
Invoke-TestCase 'Guardrails: Refuses C:\, C:\Windows, USERPROFILE, .git, arbitrary folder, and direct junction' {
    $sandbox = New-TestSandbox
    try {
        $gitDir = Join-Path $sandbox 'repo\.git'
        New-SizedFile -FilePath (Join-Path $gitDir 'HEAD') -SizeBytes 64

        $randomDocs = Join-Path $sandbox 'important-docs'
        New-SizedFile -FilePath (Join-Path $randomDocs 'contract.txt') -SizeBytes 1024

        $realTarget = Join-Path $sandbox 'real-outside'
        New-SizedFile -FilePath (Join-Path $realTarget 'keep.txt') -SizeBytes 1024
        New-SizedFile -FilePath (Join-Path $sandbox 'jproj\package.json') -SizeBytes 64
        $junctionArtifact = Join-Path $sandbox 'jproj\node_modules'
        New-DirectoryJunction -LinkPath $junctionArtifact -TargetPath $realTarget

        $unsafePaths = @(
            'C:\',
            $env:SystemRoot,
            $env:USERPROFILE,
            $gitDir,
            $randomDocs,
            $junctionArtifact
        )

        $summary = Clear-DevArtifacts -Path $unsafePaths -Apply -WarningAction SilentlyContinue
        Assert-Equal 0 $summary.DeletedCount 'Zero protected paths may be deleted'
        Assert-Equal $unsafePaths.Count $summary.BlockedCount 'All unsafe paths must be blocked'
        Assert-True (Test-Path -LiteralPath (Join-Path $gitDir 'HEAD')) '.git must remain intact'
        Assert-True (Test-Path -LiteralPath (Join-Path $randomDocs 'contract.txt')) 'Unrecognized folder must remain intact'
        Assert-True (Test-Path -LiteralPath (Join-Path $realTarget 'keep.txt')) 'Junction target must remain intact'
    }
    finally {
        Remove-TestSandbox -SandboxPath $sandbox
    }
}

# ------------------------------------------------------------------------------
# 21. Cleaner Skips Global Caches by Default
# ------------------------------------------------------------------------------
Invoke-TestCase 'Guardrails: Cleaner skips GlobalCache objects unless -IncludeGlobalCaches is set' {
    $sandbox = New-TestSandbox
    try {
        $fakeCache = Join-Path $sandbox 'npm-cache'
        $cacheFile = Join-Path $fakeCache 'pkg.tgz'
        New-SizedFile -FilePath $cacheFile -SizeBytes 8192

        $caches = @(Get-DevGlobalCaches -CustomLocations @{ 'npm-cache' = @{ Path = $fakeCache; Ecosystem = 'Node' } })
        $summary = $caches | Clear-DevArtifacts -Apply
        Assert-Equal 0 $summary.DeletedCount 'GlobalCache must not be deleted by default'
        Assert-Equal 1 $summary.SkippedCount 'GlobalCache should be counted as Skipped'
        Assert-True (Test-Path -LiteralPath $cacheFile) 'GlobalCache file must stay intact'
    }
    finally {
        Remove-TestSandbox -SandboxPath $sandbox
    }
}

# ------------------------------------------------------------------------------
# 22. Standalone HTML Report Export & XSS Safety
# ------------------------------------------------------------------------------
Invoke-TestCase 'Report: Exports dark standalone HTML with KPIs, SVG bar chart, SVG treemap, JS table, and XSS escaping' {
    $sandbox = New-TestSandbox
    try {
        New-SizedFile -FilePath (Join-Path $sandbox 'node-demo\package.json') -SizeBytes 64
        New-SizedFile -FilePath (Join-Path $sandbox 'node-demo\node_modules\a.js') -SizeBytes 16384
        New-SizedFile -FilePath (Join-Path $sandbox 'rust-demo\Cargo.toml') -SizeBytes 64
        New-SizedFile -FilePath (Join-Path $sandbox 'rust-demo\target\app.exe') -SizeBytes 32768

        $scan = @(Invoke-DevDiskScan -Path $sandbox)
        $htmlPath = Join-Path $sandbox 'out\dashboard.html'
        $res = Export-DevHygieneReport -InputObject $scan -OutputPath $htmlPath -Title 'Audit <script>alert(1)</script>' -ScannedPaths @($sandbox)

        Assert-Equal 'Html' $res.Format 'Detected Html format'
        Assert-Equal 2 $res.ItemCount 'Report item count is 2'
        Assert-True (Test-Path -LiteralPath $htmlPath) 'HTML file created'
        Assert-True ($res.FileSizeBytes -gt 4000) 'HTML file has substantive content'

        $html = [System.IO.File]::ReadAllText($htmlPath, [System.Text.Encoding]::UTF8)
        Assert-Contains $html '<!DOCTYPE html>' 'Valid HTML5 doctype'
        Assert-Contains $html 'class="chart-svg"' 'Contains inline SVG horizontal bar chart'
        Assert-Contains $html 'class="treemap-svg"' 'Contains inline SVG treemap'
        Assert-Contains $html 'id="artifacts-table"' 'Contains interactive table'
        Assert-Contains $html 'Clear-DevArtifacts' 'Contains copy-ready PowerShell cleanup command'
        Assert-Contains $html 'Audit &lt;script&gt;alert(1)&lt;/script&gt;' 'Title is properly HTML-escaped against XSS'
        Assert-True ($html.IndexOf('Audit <script>alert(1)</script>') -lt 0) 'Raw unescaped script tag must not appear'
    }
    finally {
        Remove-TestSandbox -SandboxPath $sandbox
    }
}

# ------------------------------------------------------------------------------
# 23. JSON and CSV Report Export (including Empty Scans)
# ------------------------------------------------------------------------------
Invoke-TestCase 'Report: Exports valid JSON and CSV reports for populated and empty scans' {
    $sandbox = New-TestSandbox
    try {
        New-SizedFile -FilePath (Join-Path $sandbox 'go-app\go.mod') -SizeBytes 64
        New-SizedFile -FilePath (Join-Path $sandbox 'go-app\dist\app.exe') -SizeBytes 12000

        $scan = @(Invoke-DevDiskScan -Path $sandbox)
        $jsonPath = Join-Path $sandbox 'reports\scan.json'
        $csvPath = Join-Path $sandbox 'reports\scan.csv'
        $emptyHtmlPath = Join-Path $sandbox 'reports\empty.html'

        $jRes = Export-DevHygieneReport -InputObject $scan -OutputPath $jsonPath
        Assert-Equal 'Json' $jRes.Format 'Auto-detected JSON format'
        $jObj = [System.IO.File]::ReadAllText($jsonPath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
        Assert-Equal 'win-dev-hygiene' $jObj.tool 'JSON metadata tool'
        Assert-Equal 1 $jObj.summary.itemCount 'JSON summary count'
        Assert-Equal 12000 $jObj.summary.totalReclaimableBytes 'JSON reclaimable bytes'

        $cRes = Export-DevHygieneReport -InputObject $scan -OutputPath $csvPath
        Assert-Equal 'Csv' $cRes.Format 'Auto-detected CSV format'
        $csvRows = @(Import-Csv -LiteralPath $csvPath)
        Assert-Equal 1 $csvRows.Count 'CSV contains 1 row'
        Assert-Equal 'Go' $csvRows[0].Ecosystem 'CSV ecosystem column matches'

        $eRes = Export-DevHygieneReport -InputObject @() -OutputPath $emptyHtmlPath
        Assert-Equal 0 $eRes.ItemCount 'Empty report has 0 items'
        $emptyHtml = [System.IO.File]::ReadAllText($emptyHtmlPath, [System.Text.Encoding]::UTF8)
        Assert-Contains $emptyHtml 'All clean!' 'Empty report renders clean state'
    }
    finally {
        Remove-TestSandbox -SandboxPath $sandbox
    }
}

# ------------------------------------------------------------------------------
# 24. CLI Wrapper End-to-End Smoke Tests
# ------------------------------------------------------------------------------
Invoke-TestCase 'CLI: End-to-end tests for --version, --help, scan, caches, report, clean --dry-run, and error handling' {
    $sandbox = New-TestSandbox
    try {
        New-SizedFile -FilePath (Join-Path $sandbox 'cli-app\package.json') -SizeBytes 64
        $nmFile = Join-Path $sandbox 'cli-app\node_modules\mod.js'
        New-SizedFile -FilePath $nmFile -SizeBytes 10240

        $ver = Invoke-CliProcess -Arguments @('--version')
        Assert-Equal 0 $ver.ExitCode '--version exit code'
        Assert-Contains $ver.Output '1.0.0' '--version output'

        $help = Invoke-CliProcess -Arguments @('--help')
        Assert-Equal 0 $help.ExitCode '--help exit code'
        Assert-Contains $help.Output 'USAGE:' '--help output'

        $scanJson = Invoke-CliProcess -Arguments @('scan', $sandbox, '--format', 'json')
        Assert-Equal 0 $scanJson.ExitCode 'cli scan exit code'
        $scanArr = ConvertFrom-JsonArray -JsonText $scanJson.Output
        Assert-Equal 1 $scanArr.Count 'cli scan found 1 artifact'
        Assert-Equal 'Node' $scanArr[0].Ecosystem 'cli scan ecosystem'

        $fakeGoBuild = Join-Path $sandbox 'fake-go-build'
        $fakeGoMod = Join-Path $sandbox 'fake-go-mod'
        New-SizedFile -FilePath (Join-Path $fakeGoBuild 'obj.a') -SizeBytes 6144
        New-SizedFile -FilePath (Join-Path $fakeGoMod 'mod.zip') -SizeBytes 4096

        $prevGoCache = $env:GOCACHE
        $prevGoModCache = $env:GOMODCACHE
        try {
            $env:GOCACHE = $fakeGoBuild
            $env:GOMODCACHE = $fakeGoMod
            $caches = Invoke-CliProcess -Arguments @('caches', '--ecosystem', 'Go', '--format', 'json')
        }
        finally {
            $env:GOCACHE = $prevGoCache
            $env:GOMODCACHE = $prevGoModCache
        }
        Assert-Equal 0 $caches.ExitCode 'cli caches exit code'
        Assert-True ($caches.Output.TrimStart().StartsWith('[')) 'cli caches returns JSON array'
        $cacheArr = ConvertFrom-JsonArray -JsonText $caches.Output
        $goBuildEntries = @($cacheArr | Where-Object { $_.Name -eq 'go-build-cache' })
        Assert-Equal 1 $goBuildEntries.Count 'cli caches discovered isolated go-build-cache'
        Assert-Equal 6144 ([int64]$goBuildEntries[0].SizeBytes) 'cli caches reported exact byte size'

        $repFile = Join-Path $sandbox 'cli-report.html'
        $rep = Invoke-CliProcess -Arguments @('report', $sandbox, '--output', $repFile)
        Assert-Equal 0 $rep.ExitCode 'cli report exit code'
        Assert-True (Test-Path -LiteralPath $repFile) 'cli report file created'

        $cleanDry = Invoke-CliProcess -Arguments @('clean', $sandbox, '--dry-run', '--format', 'json')
        Assert-Equal 0 $cleanDry.ExitCode 'cli clean --dry-run exit code'
        $cleanObj = $cleanDry.Output | ConvertFrom-Json
        Assert-Equal 'DryRun' $cleanObj.Mode 'cli clean mode is DryRun'
        Assert-Equal 0 $cleanObj.DeletedCount 'cli clean deleted 0 files'
        Assert-True (Test-Path -LiteralPath $nmFile) 'cli clean --dry-run preserved file'

        $badCmd = Invoke-CliProcess -Arguments @('nonexistent-subcommand')
        Assert-True ($badCmd.ExitCode -ne 0) 'Unknown subcommand must exit non-zero'
        Assert-Contains $badCmd.Output 'Unknown command' 'Unknown subcommand prints error message'
    }
    finally {
        Remove-TestSandbox -SandboxPath $sandbox
    }
}

# ------------------------------------------------------------------------------
# 25. HTML Report Selection Safety (Empty Default & Visible-Only Filter Scope)
# ------------------------------------------------------------------------------
Invoke-TestCase 'Report: HTML report starts with empty selection and excludes hidden filtered items by default' {
    $sandbox = New-TestSandbox
    try {
        New-SizedFile -FilePath (Join-Path $sandbox 'app-a\package.json') -SizeBytes 64
        New-SizedFile -FilePath (Join-Path $sandbox 'app-a\node_modules\a.js') -SizeBytes 4096

        $scan = @(Invoke-DevDiskScan -Path $sandbox)
        $htmlPath = Join-Path $sandbox 'reports\safety.html'
        $null = Export-DevHygieneReport -InputObject $scan -OutputPath $htmlPath

        $html = [System.IO.File]::ReadAllText($htmlPath, [System.Text.Encoding]::UTF8)
        Assert-Contains $html 'id="include-hidden-chk"' 'Contains explicit Include hidden selected toggle'
        Assert-Contains $html 'visible selected' 'Reports visible selected count separately'
        Assert-Contains $html 'hidden selected' 'Reports hidden selected count separately'
        Assert-Contains $html 'copyBtn.disabled = !canCopy' 'Disables copy button when no active items are selected'
        Assert-True ($html.IndexOf('state.selectedIds[it.id] = true;' + "`n    }`n  });") -lt 0) 'Does not auto-select all project items on load'
    }
    finally {
        Remove-TestSandbox -SandboxPath $sandbox
    }
}

$script:SuiteStopwatch.Stop()

Write-Host ''
Write-Host ('Total: {0} | Passed: {1} | Failed: {2} | Duration: {3} ms' -f `
    $script:TotalTests, $script:PassedTests, $script:FailedTests.Count, $script:SuiteStopwatch.ElapsedMilliseconds) -ForegroundColor Cyan

if ($script:FailedTests.Count -gt 0) {
    Write-Host ''
    Write-Host 'FAILED TESTS:' -ForegroundColor Red
    foreach ($f in $script:FailedTests) {
        Write-Host ('  - {0}: {1}' -f $f.Name, $f.Error) -ForegroundColor Red
    }
    exit 1
}

exit 0

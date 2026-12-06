# Curated 2026 developer artifact catalog and global user cache definitions.
# Every project-level artifact requires a nearby anchor file to prevent false positives.
# Compatible with Windows PowerShell 5.1 and PowerShell 7+.

function Get-DevProjectArtifactRules {
    [CmdletBinding()]
    [OutputType([object[]])]
    param()

    return @(
        [pscustomobject]@{
            Id              = 'node-modules'
            DirectoryName   = 'node_modules'
            Ecosystem       = 'Node'
            Category        = 'Dependencies'
            AnchorFiles     = @('package.json')
            SelfAnchorFiles = @()
            RiskLevel       = 'Medium'
            RebuildHint     = 'npm install (or pnpm install / yarn install)'
            Description     = 'Node.js project dependencies installed by npm, pnpm, yarn, or bun.'
        },
        [pscustomobject]@{
            Id              = 'rust-target'
            DirectoryName   = 'target'
            Ecosystem       = 'Rust'
            Category        = 'BuildOutput'
            AnchorFiles     = @('Cargo.toml')
            SelfAnchorFiles = @()
            RiskLevel       = 'Low'
            RebuildHint     = 'cargo build'
            Description     = 'Rust Cargo compilation artifacts and incremental build caches.'
        },
        [pscustomobject]@{
            Id              = 'python-dot-venv'
            DirectoryName   = '.venv'
            Ecosystem       = 'Python'
            Category        = 'VirtualEnv'
            AnchorFiles     = @('pyproject.toml', 'requirements.txt', 'requirements-*.txt', 'setup.py', 'setup.cfg', 'Pipfile', 'poetry.lock', 'uv.lock', 'manage.py', '*.py')
            SelfAnchorFiles = @('pyvenv.cfg')
            RiskLevel       = 'Medium'
            RebuildHint     = 'uv sync (or python -m venv .venv && pip install -r requirements.txt)'
            Description     = 'Python isolated virtual environment (.venv).'
        },
        [pscustomobject]@{
            Id              = 'python-venv'
            DirectoryName   = 'venv'
            Ecosystem       = 'Python'
            Category        = 'VirtualEnv'
            AnchorFiles     = @('pyproject.toml', 'requirements.txt', 'requirements-*.txt', 'setup.py', 'setup.cfg', 'Pipfile', 'poetry.lock', 'uv.lock', 'manage.py', '*.py')
            SelfAnchorFiles = @('pyvenv.cfg')
            RiskLevel       = 'Medium'
            RebuildHint     = 'python -m venv venv && pip install -r requirements.txt'
            Description     = 'Python isolated virtual environment (venv).'
        },
        [pscustomobject]@{
            Id              = 'python-pycache'
            DirectoryName   = '__pycache__'
            Ecosystem       = 'Python'
            Category        = 'BuildCache'
            AnchorFiles     = @('*.py', 'pyproject.toml', 'setup.py', 'requirements.txt')
            SelfAnchorFiles = @('*.pyc')
            RiskLevel       = 'Low'
            RebuildHint     = 'Automatically regenerated on next Python execution'
            Description     = 'Python bytecode cache directory.'
        },
        [pscustomobject]@{
            Id              = 'python-pytest-cache'
            DirectoryName   = '.pytest_cache'
            Ecosystem       = 'Python'
            Category        = 'TestCache'
            AnchorFiles     = @('pyproject.toml', 'pytest.ini', 'setup.cfg', 'tox.ini', 'conftest.py', 'requirements.txt', '*.py')
            SelfAnchorFiles = @()
            RiskLevel       = 'Low'
            RebuildHint     = 'pytest'
            Description     = 'Pytest test runner cache.'
        },
        [pscustomobject]@{
            Id              = 'python-mypy-cache'
            DirectoryName   = '.mypy_cache'
            Ecosystem       = 'Python'
            Category        = 'BuildCache'
            AnchorFiles     = @('pyproject.toml', 'mypy.ini', '.mypy.ini', 'setup.cfg', '*.py')
            SelfAnchorFiles = @()
            RiskLevel       = 'Low'
            RebuildHint     = 'mypy .'
            Description     = 'Mypy incremental type-checking cache.'
        },
        [pscustomobject]@{
            Id              = 'python-ruff-cache'
            DirectoryName   = '.ruff_cache'
            Ecosystem       = 'Python'
            Category        = 'BuildCache'
            AnchorFiles     = @('pyproject.toml', 'ruff.toml', '.ruff.toml', '*.py')
            SelfAnchorFiles = @()
            RiskLevel       = 'Low'
            RebuildHint     = 'ruff check .'
            Description     = 'Ruff linter and formatter incremental cache.'
        },
        [pscustomobject]@{
            Id              = 'web-nextjs'
            DirectoryName   = '.next'
            Ecosystem       = 'WebBuild'
            Category        = 'BuildOutput'
            AnchorFiles     = @('package.json', 'next.config.js', 'next.config.mjs', 'next.config.ts', 'next.config.cjs')
            SelfAnchorFiles = @()
            RiskLevel       = 'Low'
            RebuildHint     = 'npm run build'
            Description     = 'Next.js compiled pages, server chunks, and webpack/turbopack cache.'
        },
        [pscustomobject]@{
            Id              = 'web-nuxt'
            DirectoryName   = '.nuxt'
            Ecosystem       = 'WebBuild'
            Category        = 'BuildOutput'
            AnchorFiles     = @('package.json', 'nuxt.config.ts', 'nuxt.config.js', 'nuxt.config.mjs')
            SelfAnchorFiles = @()
            RiskLevel       = 'Low'
            RebuildHint     = 'npx nuxi prepare'
            Description     = 'Nuxt generated build and development cache.'
        },
        [pscustomobject]@{
            Id              = 'web-turbo'
            DirectoryName   = '.turbo'
            Ecosystem       = 'WebBuild'
            Category        = 'BuildCache'
            AnchorFiles     = @('package.json', 'turbo.json')
            SelfAnchorFiles = @()
            RiskLevel       = 'Low'
            RebuildHint     = 'npx turbo run build'
            Description     = 'Turborepo local task execution cache.'
        },
        [pscustomobject]@{
            Id              = 'web-parcel-cache'
            DirectoryName   = '.parcel-cache'
            Ecosystem       = 'WebBuild'
            Category        = 'BuildCache'
            AnchorFiles     = @('package.json', '.parcelrc')
            SelfAnchorFiles = @()
            RiskLevel       = 'Low'
            RebuildHint     = 'npx parcel build'
            Description     = 'Parcel bundler persistent cache.'
        },
        [pscustomobject]@{
            Id              = 'web-vite-cache'
            DirectoryName   = '.vite'
            Ecosystem       = 'WebBuild'
            Category        = 'BuildCache'
            AnchorFiles     = @('package.json', 'vite.config.ts', 'vite.config.js', 'vite.config.mjs')
            SelfAnchorFiles = @()
            RiskLevel       = 'Low'
            RebuildHint     = 'npm run dev (or npm run build)'
            Description     = 'Vite pre-bundled dependency cache.'
        },
        [pscustomobject]@{
            Id              = 'web-sveltekit'
            DirectoryName   = '.svelte-kit'
            Ecosystem       = 'WebBuild'
            Category        = 'BuildOutput'
            AnchorFiles     = @('package.json', 'svelte.config.js', 'svelte.config.ts')
            SelfAnchorFiles = @()
            RiskLevel       = 'Low'
            RebuildHint     = 'npm run build'
            Description     = 'SvelteKit generated output and build cache.'
        },
        [pscustomobject]@{
            Id              = 'dotnet-bin'
            DirectoryName   = 'bin'
            Ecosystem       = 'DotNet'
            Category        = 'BuildOutput'
            AnchorFiles     = @('*.csproj', '*.fsproj', '*.vbproj')
            SelfAnchorFiles = @()
            RiskLevel       = 'Low'
            RebuildHint     = 'dotnet build'
            Description     = '.NET compiled binaries and runtime output directory.'
        },
        [pscustomobject]@{
            Id              = 'dotnet-obj'
            DirectoryName   = 'obj'
            Ecosystem       = 'DotNet'
            Category        = 'BuildCache'
            AnchorFiles     = @('*.csproj', '*.fsproj', '*.vbproj')
            SelfAnchorFiles = @()
            RiskLevel       = 'Low'
            RebuildHint     = 'dotnet restore && dotnet build'
            Description     = '.NET MSBuild intermediate object files and NuGet restore assets.'
        },
        [pscustomobject]@{
            Id              = 'java-gradle-cache'
            DirectoryName   = '.gradle'
            Ecosystem       = 'Java'
            Category        = 'BuildCache'
            AnchorFiles     = @('build.gradle', 'build.gradle.kts', 'settings.gradle', 'settings.gradle.kts')
            SelfAnchorFiles = @()
            RiskLevel       = 'Low'
            RebuildHint     = './gradlew build'
            Description     = 'Project-local Gradle build cache and task history.'
        },
        [pscustomobject]@{
            Id              = 'java-gradle-build'
            DirectoryName   = 'build'
            Ecosystem       = 'Java'
            Category        = 'BuildOutput'
            AnchorFiles     = @('build.gradle', 'build.gradle.kts')
            SelfAnchorFiles = @()
            RiskLevel       = 'Low'
            RebuildHint     = './gradlew build'
            Description     = 'Gradle project build output directory.'
        },
        [pscustomobject]@{
            Id              = 'java-maven-target'
            DirectoryName   = 'target'
            Ecosystem       = 'Java'
            Category        = 'BuildOutput'
            AnchorFiles     = @('pom.xml')
            SelfAnchorFiles = @()
            RiskLevel       = 'Low'
            RebuildHint     = 'mvn compile'
            Description     = 'Apache Maven compiled classes and packaged artifacts.'
        },
        [pscustomobject]@{
            Id              = 'go-dist'
            DirectoryName   = 'dist'
            Ecosystem       = 'Go'
            Category        = 'BuildOutput'
            AnchorFiles     = @('go.mod')
            SelfAnchorFiles = @()
            RiskLevel       = 'Low'
            RebuildHint     = 'go build ./...'
            Description     = 'Go release/distribution build output directory (e.g., GoReleaser).'
        },
        [pscustomobject]@{
            Id              = 'go-coverage'
            DirectoryName   = 'coverage'
            Ecosystem       = 'Go'
            Category        = 'TestCache'
            AnchorFiles     = @('go.mod')
            SelfAnchorFiles = @()
            RiskLevel       = 'Low'
            RebuildHint     = 'go test -cover ./...'
            Description     = 'Go test coverage reports and profile artifacts.'
        }
    )
}

function Get-DevArtifactRuleIndex {
    [CmdletBinding()]
    [OutputType([hashtable])]
    param()

    $index = @{}
    foreach ($rule in (Get-DevProjectArtifactRules)) {
        $key = $rule.DirectoryName.ToLowerInvariant()
        if (-not $index.ContainsKey($key)) {
            $index[$key] = New-Object 'System.Collections.Generic.List[object]'
        }
        $index[$key].Add($rule)
    }
    return $index
}

function Find-AnchorInDirectory {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$DirectoryPath,

        [Parameter()]
        [string[]]$Patterns
    )

    if ($null -eq $Patterns -or $Patterns.Count -eq 0) {
        return $null
    }

    if (-not [System.IO.Directory]::Exists($DirectoryPath)) {
        return $null
    }

    foreach ($pattern in $Patterns) {
        if ([string]::IsNullOrWhiteSpace($pattern)) {
            continue
        }

        if ($pattern.IndexOf('*') -lt 0 -and $pattern.IndexOf('?') -lt 0) {
            $candidate = [System.IO.Path]::Combine($DirectoryPath, $pattern)
            if ([System.IO.File]::Exists($candidate)) {
                return $pattern
            }
        }
        else {
            try {
                $enumerator = [System.IO.Directory]::EnumerateFiles($DirectoryPath, $pattern, [System.IO.SearchOption]::TopDirectoryOnly).GetEnumerator()
                try {
                    if ($enumerator.MoveNext()) {
                        return [System.IO.Path]::GetFileName($enumerator.Current)
                    }
                }
                finally {
                    $enumerator.Dispose()
                }
            }
            catch {
                continue
            }
        }
    }

    return $null
}

function Find-MatchingArtifactRule {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [System.IO.DirectoryInfo]$Directory,

        [Parameter()]
        [hashtable]$RuleIndex
    )

    if ($null -eq $RuleIndex) {
        $RuleIndex = Get-DevArtifactRuleIndex
    }

    $nameKey = $Directory.Name.ToLowerInvariant()
    if (-not $RuleIndex.ContainsKey($nameKey)) {
        return $null
    }

    $parentDir = $Directory.Parent
    $parentPath = $null
    if ($null -ne $parentDir) {
        $parentPath = $parentDir.FullName
    }

    foreach ($rule in $RuleIndex[$nameKey]) {
        $matchedAnchor = $null

        if ($null -ne $parentPath) {
            $matchedAnchor = Find-AnchorInDirectory -DirectoryPath $parentPath -Patterns $rule.AnchorFiles
        }

        if ($null -eq $matchedAnchor -and $null -ne $rule.SelfAnchorFiles -and $rule.SelfAnchorFiles.Count -gt 0) {
            $selfMatch = Find-AnchorInDirectory -DirectoryPath $Directory.FullName -Patterns $rule.SelfAnchorFiles
            if ($null -ne $selfMatch) {
                $matchedAnchor = ('{0}/{1}' -f $Directory.Name, $selfMatch)
            }
        }

        if ($null -ne $matchedAnchor) {
            return [pscustomobject]@{
                Rule       = $rule
                AnchorFile = $matchedAnchor
            }
        }
    }

    return $null
}

function Get-DevKnownEcosystems {
    [CmdletBinding()]
    [OutputType([string[]])]
    param()

    return @('Node', 'Rust', 'Python', 'WebBuild', 'DotNet', 'Java', 'Go', 'System')
}

function Get-DevGlobalCacheDefinitions {
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter()]
        [hashtable]$CustomLocations
    )

    $localAppData = $env:LOCALAPPDATA
    $appData = $env:APPDATA
    $userProfile = $env:USERPROFILE
    $tempDir = $env:TEMP

    $defs = New-Object 'System.Collections.Generic.List[object]'

    $addDef = {
        param(
            [string]$Id,
            [string]$Name,
            [string]$Ecosystem,
            [string]$PathValue,
            [string]$RebuildHint,
            [string]$Description
        )

        if (-not [string]::IsNullOrWhiteSpace($PathValue)) {
            $defs.Add([pscustomobject]@{
                Id          = $Id
                Name        = $Name
                Ecosystem   = $Ecosystem
                Path        = $PathValue
                RebuildHint = $RebuildHint
                Description = $Description
            })
        }
    }

    # Node / JS package manager caches
    $npmCache = if (-not [string]::IsNullOrWhiteSpace($env:NPM_CONFIG_CACHE)) {
        $env:NPM_CONFIG_CACHE
    }
    elseif (-not [string]::IsNullOrWhiteSpace($localAppData)) {
        [System.IO.Path]::Combine($localAppData, 'npm-cache')
    }
    else { $null }
    & $addDef 'cache-npm' 'npm-cache' 'Node' $npmCache 'npm cache clean --force' 'npm global tarball and metadata cache.'

    if (-not [string]::IsNullOrWhiteSpace($appData)) {
        $legacyNpm = [System.IO.Path]::Combine($appData, 'npm-cache')
        if ([string]::IsNullOrWhiteSpace($npmCache) -or ($legacyNpm.ToLowerInvariant() -ne $npmCache.ToLowerInvariant())) {
            & $addDef 'cache-npm-roaming' 'npm-cache-roaming' 'Node' $legacyNpm 'npm cache clean --force' 'Legacy roaming npm cache directory.'
        }
    }

    $pnpmStore = if (-not [string]::IsNullOrWhiteSpace($env:PNPM_HOME)) {
        [System.IO.Path]::Combine($env:PNPM_HOME, 'store')
    }
    elseif (-not [string]::IsNullOrWhiteSpace($localAppData)) {
        [System.IO.Path]::Combine($localAppData, 'pnpm', 'store')
    }
    else { $null }
    & $addDef 'cache-pnpm-store' 'pnpm-store' 'Node' $pnpmStore 'pnpm store prune' 'pnpm content-addressable package store.'

    if (-not [string]::IsNullOrWhiteSpace($localAppData)) {
        & $addDef 'cache-pnpm-alt' 'pnpm-store-legacy' 'Node' ([System.IO.Path]::Combine($localAppData, 'pnpm-store')) 'pnpm store prune' 'Alternate pnpm package store path.'
        & $addDef 'cache-yarn' 'yarn-cache' 'Node' ([System.IO.Path]::Combine($localAppData, 'Yarn', 'Cache')) 'yarn cache clean' 'Yarn local package cache.'
    }

    # Rust Cargo caches
    $cargoHome = if (-not [string]::IsNullOrWhiteSpace($env:CARGO_HOME)) {
        $env:CARGO_HOME
    }
    elseif (-not [string]::IsNullOrWhiteSpace($userProfile)) {
        [System.IO.Path]::Combine($userProfile, '.cargo')
    }
    else { $null }

    if (-not [string]::IsNullOrWhiteSpace($cargoHome)) {
        & $addDef 'cache-cargo-registry-cache' 'cargo-registry-cache' 'Rust' ([System.IO.Path]::Combine($cargoHome, 'registry', 'cache')) 'cargo cache -a (or delete registry cache)' 'Downloaded compressed Cargo crate archives (.crate).'
        & $addDef 'cache-cargo-registry-src' 'cargo-registry-src' 'Rust' ([System.IO.Path]::Combine($cargoHome, 'registry', 'src')) 'Re-extracted automatically by cargo build' 'Unpacked Cargo crate source files.'
        & $addDef 'cache-cargo-git' 'cargo-git-cache' 'Rust' ([System.IO.Path]::Combine($cargoHome, 'git')) 'Re-fetched automatically by cargo build' 'Cargo Git dependency clones and checkouts.'
    }

    # Go caches
    $goBuildCache = if (-not [string]::IsNullOrWhiteSpace($env:GOCACHE)) {
        $env:GOCACHE
    }
    elseif (-not [string]::IsNullOrWhiteSpace($localAppData)) {
        [System.IO.Path]::Combine($localAppData, 'go-build')
    }
    else { $null }
    & $addDef 'cache-go-build' 'go-build-cache' 'Go' $goBuildCache 'go clean -cache' 'Go compiler incremental build cache.'

    $goModCache = if (-not [string]::IsNullOrWhiteSpace($env:GOMODCACHE)) {
        $env:GOMODCACHE
    }
    elseif (-not [string]::IsNullOrWhiteSpace($env:GOPATH)) {
        [System.IO.Path]::Combine($env:GOPATH, 'pkg', 'mod')
    }
    elseif (-not [string]::IsNullOrWhiteSpace($userProfile)) {
        [System.IO.Path]::Combine($userProfile, 'go', 'pkg', 'mod')
    }
    else { $null }
    & $addDef 'cache-go-mod' 'go-mod-cache' 'Go' $goModCache 'go clean -modcache' 'Go downloaded module cache.'

    # Python caches (pip & uv)
    $pipCache = if (-not [string]::IsNullOrWhiteSpace($env:PIP_CACHE_DIR)) {
        $env:PIP_CACHE_DIR
    }
    elseif (-not [string]::IsNullOrWhiteSpace($localAppData)) {
        [System.IO.Path]::Combine($localAppData, 'pip', 'Cache')
    }
    else { $null }
    & $addDef 'cache-pip' 'pip-cache' 'Python' $pipCache 'pip cache purge' 'Python pip wheel and HTTP download cache.'

    $uvCache = if (-not [string]::IsNullOrWhiteSpace($env:UV_CACHE_DIR)) {
        $env:UV_CACHE_DIR
    }
    elseif (-not [string]::IsNullOrWhiteSpace($localAppData)) {
        [System.IO.Path]::Combine($localAppData, 'uv', 'cache')
    }
    else { $null }
    & $addDef 'cache-uv' 'uv-cache' 'Python' $uvCache 'uv cache clean' 'Astral uv fast Python package and wheel cache.'

    # .NET NuGet caches
    $nugetPackages = if (-not [string]::IsNullOrWhiteSpace($env:NUGET_PACKAGES)) {
        $env:NUGET_PACKAGES
    }
    elseif (-not [string]::IsNullOrWhiteSpace($userProfile)) {
        [System.IO.Path]::Combine($userProfile, '.nuget', 'packages')
    }
    else { $null }
    & $addDef 'cache-nuget-packages' 'nuget-global-packages' 'DotNet' $nugetPackages 'dotnet nuget locals global-packages --clear' 'NuGet global restored packages store.'

    if (-not [string]::IsNullOrWhiteSpace($localAppData)) {
        & $addDef 'cache-nuget-http' 'nuget-http-cache' 'DotNet' ([System.IO.Path]::Combine($localAppData, 'NuGet', 'v3-cache')) 'dotnet nuget locals http-cache --clear' 'NuGet v3 HTTP response cache.'
    }

    # Java Maven & Gradle global caches
    if (-not [string]::IsNullOrWhiteSpace($userProfile)) {
        & $addDef 'cache-maven' 'maven-repository' 'Java' ([System.IO.Path]::Combine($userProfile, '.m2', 'repository')) 'mvn dependency:purge-local-repository' 'Maven local JAR and POM artifact repository.'
    }

    $gradleHome = if (-not [string]::IsNullOrWhiteSpace($env:GRADLE_USER_HOME)) {
        $env:GRADLE_USER_HOME
    }
    elseif (-not [string]::IsNullOrWhiteSpace($userProfile)) {
        [System.IO.Path]::Combine($userProfile, '.gradle')
    }
    else { $null }
    if (-not [string]::IsNullOrWhiteSpace($gradleHome)) {
        & $addDef 'cache-gradle' 'gradle-caches' 'Java' ([System.IO.Path]::Combine($gradleHome, 'caches')) 'Stop Gradle daemons and clear ~/.gradle/caches' 'Gradle global dependency and build caches.'
    }

    # Temp developer build directories (discovered read-only inside %TEMP%)
    if (-not [string]::IsNullOrWhiteSpace($tempDir) -and [System.IO.Directory]::Exists($tempDir)) {
        $tempPatterns = @(
            @{ Prefix = 'npm-*';       Ecosystem = 'Node';   Label = 'temp-npm-build' },
            @{ Prefix = 'go-build*';   Ecosystem = 'Go';     Label = 'temp-go-build' },
            @{ Prefix = 'pip-*';       Ecosystem = 'Python'; Label = 'temp-pip-build' },
            @{ Prefix = 'cargo-*';     Ecosystem = 'Rust';   Label = 'temp-cargo-build' },
            @{ Prefix = 'pytest-of-*'; Ecosystem = 'Python'; Label = 'temp-pytest' },
            @{ Prefix = 'msbuild*';    Ecosystem = 'DotNet'; Label = 'temp-msbuild' }
        )

        foreach ($tp in $tempPatterns) {
            try {
                $matchedDirs = [System.IO.Directory]::GetDirectories($tempDir, $tp.Prefix, [System.IO.SearchOption]::TopDirectoryOnly)
                $idx = 0
                foreach ($mDir in $matchedDirs) {
                    $idx++
                    $dirLeaf = [System.IO.Path]::GetFileName($mDir)
                    & $addDef ('{0}-{1}' -f $tp.Label, $idx) ('{0} ({1})' -f $tp.Label, $dirLeaf) $tp.Ecosystem $mDir 'Safe to clear when related build tools are closed' ('Temporary developer build directory in %TEMP%: {0}' -f $dirLeaf)
                }
            }
            catch {
                continue
            }
        }
    }

    # Apply CustomLocations override if provided (useful for non-standard setups and tests)
    if ($null -ne $CustomLocations -and $CustomLocations.Count -gt 0) {
        $customDefs = New-Object 'System.Collections.Generic.List[object]'
        foreach ($key in $CustomLocations.Keys) {
            $entry = $CustomLocations[$key]
            if ($entry -is [string]) {
                $customDefs.Add([pscustomobject]@{
                    Id          = ('custom-{0}' -f $key.ToLowerInvariant())
                    Name        = [string]$key
                    Ecosystem   = 'System'
                    Path        = $entry
                    RebuildHint = 'Regenerated automatically by developer toolchain'
                    Description = ('Custom cache location: {0}' -f $key)
                })
            }
            elseif ($entry -is [hashtable] -or $entry -is [pscustomobject]) {
                $eco = if ($null -ne $entry.Ecosystem -and -not [string]::IsNullOrWhiteSpace([string]$entry.Ecosystem)) { [string]$entry.Ecosystem } else { 'System' }
                $hint = if ($null -ne $entry.RebuildHint -and -not [string]::IsNullOrWhiteSpace([string]$entry.RebuildHint)) { [string]$entry.RebuildHint } else { 'Regenerated automatically' }
                $desc = if ($null -ne $entry.Description -and -not [string]::IsNullOrWhiteSpace([string]$entry.Description)) { [string]$entry.Description } else { ('Custom cache location: {0}' -f $key) }
                $customDefs.Add([pscustomobject]@{
                    Id          = ('custom-{0}' -f $key.ToLowerInvariant())
                    Name        = [string]$key
                    Ecosystem   = $eco
                    Path        = [string]$entry.Path
                    RebuildHint = $hint
                    Description = $desc
                })
            }
        }
        return $customDefs.ToArray()
    }

    # Deduplicate by normalized path
    $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    $unique = New-Object 'System.Collections.Generic.List[object]'
    foreach ($d in $defs) {
        try {
            $norm = [System.IO.Path]::GetFullPath($d.Path).TrimEnd('\', '/')
        }
        catch {
            $norm = $d.Path
        }
        if ($seen.Add($norm)) {
            $unique.Add($d)
        }
    }

    return $unique.ToArray()
}

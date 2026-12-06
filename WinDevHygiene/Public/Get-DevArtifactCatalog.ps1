function Get-DevArtifactCatalog {
    <#
    .SYNOPSIS
        Returns the built-in catalog of developer artifact rules and global cache definitions.
    .DESCRIPTION
        Lists all project-level artifact patterns (including required anchor files) and
        global package cache locations recognized by WinDevHygiene.
    .PARAMETER Scope
        Filter catalog entries by scope: All, Project, or GlobalCache.
    .PARAMETER Ecosystem
        Optional ecosystem filter (e.g., Node, Rust, Python, WebBuild, DotNet, Java, Go).
    .EXAMPLE
        Get-DevArtifactCatalog -Ecosystem Rust,Node
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject[]])]
    param(
        [Parameter()]
        [ValidateSet('All', 'Project', 'GlobalCache')]
        [string]$Scope = 'All',

        [Parameter()]
        [string[]]$Ecosystem
    )

    $ecoFilter = ConvertTo-NormalizedEcosystemList -Ecosystem $Ecosystem
    $results = New-Object 'System.Collections.Generic.List[object]'

    if ($Scope -eq 'All' -or $Scope -eq 'Project') {
        foreach ($rule in (Get-DevProjectArtifactRules)) {
            if ($ecoFilter.Count -gt 0 -and ($ecoFilter -notcontains $rule.Ecosystem)) {
                continue
            }
            $results.Add([pscustomobject]@{
                PSTypeName    = 'WinDevHygiene.CatalogEntry'
                Scope         = 'Project'
                Id            = $rule.Id
                Name          = $rule.DirectoryName
                Ecosystem     = $rule.Ecosystem
                Category      = $rule.Category
                AnchorFiles   = ($rule.AnchorFiles -join ', ')
                RiskLevel     = $rule.RiskLevel
                RebuildHint   = $rule.RebuildHint
                Description   = $rule.Description
            })
        }
    }

    if ($Scope -eq 'All' -or $Scope -eq 'GlobalCache') {
        foreach ($cache in (Get-DevGlobalCacheDefinitions)) {
            if ($ecoFilter.Count -gt 0 -and ($ecoFilter -notcontains $cache.Ecosystem)) {
                continue
            }
            $results.Add([pscustomobject]@{
                PSTypeName    = 'WinDevHygiene.CatalogEntry'
                Scope         = 'GlobalCache'
                Id            = $cache.Id
                Name          = $cache.Name
                Ecosystem     = $cache.Ecosystem
                Category      = 'GlobalCache'
                AnchorFiles   = $cache.Path
                RiskLevel     = 'Low'
                RebuildHint   = $cache.RebuildHint
                Description   = $cache.Description
            })
        }
    }

    return $results.ToArray()
}

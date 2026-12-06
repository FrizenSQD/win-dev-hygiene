@{
    RootModule           = 'WinDevHygiene.psm1'
    ModuleVersion        = '1.0.0'
    CompatiblePSEditions = @('Desktop', 'Core')
    GUID                 = 'e4a7c2b1-89d4-4f61-9b3a-7d1e5c820f4a'
    Author               = 'Timur Tugarin (@FrizenSQD)'
    CompanyName          = 'FrizenSQD'
    Copyright            = '(c) 2026 Timur Tugarin. All rights reserved. Licensed under the MIT License.'
    Description          = 'Native Windows developer disk space analyzer, anchor-validated stale artifact scanner, standalone HTML treemap/chart report generator, and safe dry-run cleaner.'
    PowerShellVersion    = '5.1'

    FunctionsToExport    = @(
        'Invoke-DevDiskScan',
        'Get-DevGlobalCaches',
        'Export-DevHygieneReport',
        'Clear-DevArtifacts',
        'Get-DevArtifactCatalog'
    )
    CmdletsToExport      = @()
    VariablesToExport    = @()
    AliasesToExport      = @()

    PrivateData          = @{
        PSData = @{
            Tags         = @('Windows', 'Developer', 'DiskSpace', 'Cleaner', 'DevOps', 'Treemap', 'PowerShell', 'Hygiene')
            LicenseUri   = 'https://github.com/FrizenSQD/win-dev-hygiene/blob/main/LICENSE'
            ProjectUri   = 'https://github.com/FrizenSQD/win-dev-hygiene'
            ReleaseNotes = 'v1.0.0: Initial release with anchor-validated project artifact scanner, global package cache discovery, standalone dark HTML treemap/bar-chart dashboard export, safe dry-run-by-default cleaner with multi-layer guardrails, and CLI wrapper.'
        }
    }
}

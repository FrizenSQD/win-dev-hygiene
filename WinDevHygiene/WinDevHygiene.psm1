# WinDevHygiene PowerShell Module Loader
# Compatible with Windows PowerShell 5.1 and PowerShell 7+ (zero external dependencies).

$privateScripts = @(
    'Formatting.ps1',
    'DirectorySize.ps1',
    'ArtifactCatalog.ps1',
    'SafetyGuard.ps1',
    'HtmlReport.ps1'
)

foreach ($scriptName in $privateScripts) {
    $scriptPath = Join-Path -Path (Join-Path -Path $PSScriptRoot -ChildPath 'Private') -ChildPath $scriptName
    if (Test-Path -LiteralPath $scriptPath) {
        . $scriptPath
    }
    else {
        throw ("WinDevHygiene failed to load required private script: '{0}'" -f $scriptPath)
    }
}

$publicDir = Join-Path -Path $PSScriptRoot -ChildPath 'Public'
$publicFiles = Get-ChildItem -Path $publicDir -Filter '*.ps1' -File -ErrorAction Stop | Sort-Object -Property Name
$exportedFunctions = New-Object 'System.Collections.Generic.List[string]'

foreach ($file in $publicFiles) {
    . $file.FullName
    $exportedFunctions.Add($file.BaseName)
}

Export-ModuleMember -Function $exportedFunctions.ToArray()

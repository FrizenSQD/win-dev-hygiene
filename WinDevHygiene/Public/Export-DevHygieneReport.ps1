function Export-DevHygieneReport {
    <#
    .SYNOPSIS
        Exports developer disk scan results to a standalone HTML dashboard, JSON, or CSV report.
    .DESCRIPTION
        Accepts scan results from Invoke-DevDiskScan or Get-DevGlobalCaches (via pipeline or
        -InputObject) and writes a self-contained dark HTML dashboard (with KPI cards, inline SVG
        charts, treemap, interactive table, and copy-ready PowerShell commands), structured JSON,
        or CSV report.
    .PARAMETER InputObject
        Scan result objects returned by Invoke-DevDiskScan or Get-DevGlobalCaches.
    .PARAMETER OutputPath
        Destination file path for the generated report.
    .PARAMETER Format
        Export format: Html, Json, or Csv. Auto-detected from OutputPath extension if omitted.
    .PARAMETER Title
        Report title displayed in the HTML header and JSON metadata.
    .PARAMETER ScannedPaths
        Optional list of scanned root paths to display in the report header.
    .EXAMPLE
        Invoke-DevDiskScan -Path C:\Projects -IncludeGlobalCaches | Export-DevHygieneReport -OutputPath .\hygiene-report.html
    .EXAMPLE
        Export-DevHygieneReport -InputObject $results -OutputPath .\scan.json -Format Json
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(ValueFromPipeline = $true)]
        [AllowNull()]
        [AllowEmptyCollection()]
        [object[]]$InputObject,

        [Parameter(Mandatory = $true, Position = 0)]
        [string]$OutputPath,

        [Parameter()]
        [ValidateSet('Html', 'Json', 'Csv')]
        [string]$Format,

        [Parameter()]
        [string]$Title = 'Windows Developer Hygiene Report',

        [Parameter()]
        [string[]]$ScannedPaths = @()
    )

    begin {
        $items = New-Object 'System.Collections.Generic.List[object]'
    }

    process {
        if ($null -ne $InputObject) {
            foreach ($entry in $InputObject) {
                if ($null -ne $entry) {
                    $items.Add($entry)
                }
            }
        }
    }

    end {
        $resolvedFormat = $Format
        if ([string]::IsNullOrWhiteSpace($resolvedFormat)) {
            $ext = [System.IO.Path]::GetExtension($OutputPath)
            if ($null -ne $ext) { $ext = $ext.ToLowerInvariant() }
            switch ($ext) {
                '.json' { $resolvedFormat = 'Json' }
                '.csv'  { $resolvedFormat = 'Csv' }
                default { $resolvedFormat = 'Html' }
            }
        }

        $fullOutputPath = [System.IO.Path]::GetFullPath($OutputPath)
        $outDir = [System.IO.Path]::GetDirectoryName($fullOutputPath)
        if (-not [string]::IsNullOrWhiteSpace($outDir) -and -not [System.IO.Directory]::Exists($outDir)) {
            [void][System.IO.Directory]::CreateDirectory($outDir)
        }

        $sorted = @($items.ToArray() | Sort-Object -Property SizeBytes -Descending)
        $totalBytes = [int64]0
        $projectSet = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
        $ecoTotals = @{}

        foreach ($it in $sorted) {
            $sz = [int64]$it.SizeBytes
            $totalBytes += $sz
            if ($it.Scope -ne 'GlobalCache' -and -not [string]::IsNullOrWhiteSpace([string]$it.ProjectPath)) {
                [void]$projectSet.Add([string]$it.ProjectPath)
            }
            $eco = if ([string]::IsNullOrWhiteSpace([string]$it.Ecosystem)) { 'System' } else { [string]$it.Ecosystem }
            if (-not $ecoTotals.ContainsKey($eco)) {
                $ecoTotals[$eco] = [pscustomobject]@{
                    Ecosystem     = $eco
                    Count         = 0
                    TotalBytes    = [int64]0
                    SizeFormatted = '0 B'
                }
            }
            $ecoTotals[$eco].Count++
            $ecoTotals[$eco].TotalBytes += $sz
        }

        foreach ($ecoObj in $ecoTotals.Values) {
            $ecoObj.SizeFormatted = Format-ByteSize -Bytes $ecoObj.TotalBytes
        }

        $content = ''
        switch ($resolvedFormat) {
            'Html' {
                $content = New-DevHygieneHtmlReport -Items $sorted -Title $Title -ScannedPaths $ScannedPaths
            }
            'Json' {
                $projectedItems = @($sorted | ForEach-Object {
                    $iso = if ($_.LastModifiedUtc -is [datetime] -and $_.LastModifiedUtc -gt [datetime]::MinValue) {
                        $_.LastModifiedUtc.ToString('yyyy-MM-ddTHH:mm:ssZ', [System.Globalization.CultureInfo]::InvariantCulture)
                    }
                    else { $null }

                    [pscustomobject]@{
                        Scope           = $_.Scope
                        RuleId          = $_.RuleId
                        ProjectName     = $_.ProjectName
                        ProjectPath     = $_.ProjectPath
                        Name            = $_.Name
                        Ecosystem       = $_.Ecosystem
                        Category        = $_.Category
                        Path            = $_.Path
                        SizeBytes       = [int64]$_.SizeBytes
                        SizeMB          = [double]$_.SizeMB
                        SizeFormatted   = $_.SizeFormatted
                        FileCount       = [int]$_.FileCount
                        DirectoryCount  = [int]$_.DirectoryCount
                        AgeDays         = [int]$_.AgeDays
                        LastModifiedUtc = $iso
                        RiskLevel       = $_.RiskLevel
                        AnchorFile      = $_.AnchorFile
                        RebuildHint     = $_.RebuildHint
                    }
                })

                $payload = [pscustomobject]@{
                    tool         = 'win-dev-hygiene'
                    version      = '1.0.0'
                    title        = $Title
                    generatedUtc = [datetime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ', [System.Globalization.CultureInfo]::InvariantCulture)
                    scannedPaths = @($ScannedPaths)
                    summary      = [pscustomobject]@{
                        itemCount                 = $sorted.Count
                        projectCount              = $projectSet.Count
                        totalReclaimableBytes     = $totalBytes
                        totalReclaimableFormatted = Format-ByteSize -Bytes $totalBytes
                        ecosystems                = @($ecoTotals.Values | Sort-Object -Property TotalBytes -Descending)
                    }
                    items        = $projectedItems
                }
                $content = ConvertTo-Json -InputObject $payload -Depth 6
            }
            'Csv' {
                if ($sorted.Count -eq 0) {
                    $content = '"Scope","ProjectName","Name","Ecosystem","Category","SizeBytes","SizeMB","SizeFormatted","FileCount","AgeDays","RiskLevel","AnchorFile","LastModifiedUtc","Path","RebuildHint"'
                }
                else {
                    $csvRows = $sorted | Select-Object Scope, ProjectName, Name, Ecosystem, Category, SizeBytes, SizeMB, SizeFormatted, FileCount, AgeDays, RiskLevel, AnchorFile, @{
                        Name       = 'LastModifiedUtc'
                        Expression = {
                            if ($_.LastModifiedUtc -is [datetime] -and $_.LastModifiedUtc -gt [datetime]::MinValue) {
                                $_.LastModifiedUtc.ToString('yyyy-MM-ddTHH:mm:ssZ', [System.Globalization.CultureInfo]::InvariantCulture)
                            }
                            else { '' }
                        }
                    }, Path, RebuildHint
                    $content = ($csvRows | ConvertTo-Csv -NoTypeInformation) -join [Environment]::NewLine
                }
            }
        }

        $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
        [System.IO.File]::WriteAllText($fullOutputPath, $content, $utf8NoBom)

        $fileInfo = New-Object System.IO.FileInfo($fullOutputPath)
        return [pscustomobject]@{
            PSTypeName                = 'WinDevHygiene.ReportExportResult'
            OutputPath                = $fullOutputPath
            Format                    = $resolvedFormat
            ItemCount                 = $sorted.Count
            TotalReclaimableBytes     = $totalBytes
            TotalReclaimableFormatted = Format-ByteSize -Bytes $totalBytes
            FileSizeBytes             = [int64]$fileInfo.Length
        }
    }
}

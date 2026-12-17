# Standalone self-contained dark HTML dashboard generator for WinDevHygiene.
# Produces zero-dependency HTML with KPI cards, inline SVG bar chart, inline SVG treemap,
# interactive sortable/filterable table (vanilla JS), and copy-ready PowerShell commands.
# Compatible with Windows PowerShell 5.1 and PowerShell 7+.

function Build-SvgBarChartMarkup {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()]
        [AllowEmptyCollection()]
        [object[]]$EcosystemStats,

        [Parameter()]
        [int64]$TotalBytes = 0
    )

    if ($null -eq $EcosystemStats -or $EcosystemStats.Count -eq 0 -or $TotalBytes -le 0) {
        return '<svg viewBox="0 0 560 140" class="chart-svg" role="img" aria-label="Ecosystem breakdown chart"><rect x="0" y="0" width="560" height="140" rx="8" fill="#0f172a"/><text x="280" y="75" text-anchor="middle" fill="#94a3b8" font-size="14" font-family="Segoe UI, system-ui, sans-serif">No reclaimable artifacts found</text></svg>'
    }

    $rowHeight = 38
    $topPad = 16
    $bottomPad = 14
    $height = $topPad + ($EcosystemStats.Count * $rowHeight) + $bottomPad
    if ($height -lt 140) { $height = 140 }

    $labelWidth = 108
    $barMaxWidth = 290
    $barX = $labelWidth + 10
    $maxEcoBytes = [int64]$EcosystemStats[0].TotalBytes
    if ($maxEcoBytes -le 0) { $maxEcoBytes = 1 }

    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine(('<svg viewBox="0 0 560 {0}" class="chart-svg" role="img" aria-label="Disk space by ecosystem">' -f $height))

    $rowIndex = 0
    foreach ($stat in $EcosystemStats) {
        $y = $topPad + ($rowIndex * $rowHeight)
        $barY = $y + 4
        $textY = $y + 19

        $ratio = [double]$stat.TotalBytes / [double]$maxEcoBytes
        $barWidth = [Math]::Max(4.0, [Math]::Round($ratio * $barMaxWidth, 2))
        $pct = ([double]$stat.TotalBytes / [double]$TotalBytes) * 100.0

        $barWidthStr = ConvertTo-InvariantNumber -Value $barWidth -Format '0.00'
        $pctStr = ConvertTo-InvariantNumber -Value $pct -Format '0.1'
        $color = Get-EcosystemColor -Ecosystem $stat.Ecosystem
        $safeEco = ConvertTo-SafeHtml -Text $stat.Ecosystem
        $safeSize = ConvertTo-SafeHtml -Text (Format-ByteSize -Bytes $stat.TotalBytes)
        $safeCount = ('{0} item{1}' -f $stat.Count, $(if ($stat.Count -eq 1) { '' } else { 's' }))

        [void]$sb.AppendLine('  <g class="bar-row">')
        [void]$sb.AppendLine(('    <title>{0}: {1} ({2}%, {3})</title>' -f $safeEco, $safeSize, $pctStr, $safeCount))
        [void]$sb.AppendLine(('    <text x="{0}" y="{1}" text-anchor="end" fill="#e2e8f0" font-size="12.5" font-weight="600" font-family="Segoe UI, system-ui, sans-serif">{2}</text>' -f $labelWidth, $textY, $safeEco))
        [void]$sb.AppendLine(('    <rect x="{0}" y="{1}" width="{2}" height="20" rx="5" fill="#1e293b"/>' -f $barX, $barY, $barMaxWidth))
        [void]$sb.AppendLine(('    <rect x="{0}" y="{1}" width="{2}" height="20" rx="5" fill="{3}" fill-opacity="0.9"/>' -f $barX, $barY, $barWidthStr, $color))
        [void]$sb.AppendLine(('    <text x="{0}" y="{1}" fill="#cbd5e1" font-size="11.5" font-family="Cascadia Code, Consolas, monospace">{2} ({3}%)</text>' -f ($barX + $barMaxWidth + 10), $textY, $safeSize, $pctStr))
        [void]$sb.AppendLine('  </g>')

        $rowIndex++
    }

    [void]$sb.AppendLine('</svg>')
    return $sb.ToString()
}

function Add-TreemapRectangles {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [object[]]$Items,

        [Parameter(Mandatory = $true)]
        [double]$X,

        [Parameter(Mandatory = $true)]
        [double]$Y,

        [Parameter(Mandatory = $true)]
        [double]$Width,

        [Parameter(Mandatory = $true)]
        [double]$Height,

        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [System.Collections.Generic.List[object]]$OutputList
    )

    if ($null -eq $Items -or $Items.Count -eq 0 -or $Width -le 1.0 -or $Height -le 1.0) {
        return
    }

    if ($Items.Count -eq 1) {
        $OutputList.Add([pscustomobject]@{
            Item   = $Items[0]
            X      = $X
            Y      = $Y
            Width  = $Width
            Height = $Height
        })
        return
    }

    $totalWeight = 0.0
    foreach ($it in $Items) {
        $w = [double]$it.SizeBytes
        if ($w -lt 1.0) { $w = 1.0 }
        $totalWeight += $w
    }

    $half = $totalWeight / 2.0
    $acc = 0.0
    $splitIndex = 0
    for ($i = 0; $i -lt ($Items.Count - 1); $i++) {
        $w = [double]$Items[$i].SizeBytes
        if ($w -lt 1.0) { $w = 1.0 }
        $acc += $w
        $splitIndex = $i + 1
        if ($acc -ge $half) {
            break
        }
    }

    $leftItems = @($Items[0..($splitIndex - 1)])
    $rightItems = @($Items[$splitIndex..($Items.Count - 1)])

    $leftRatio = $acc / $totalWeight
    if ($leftRatio -lt 0.05) { $leftRatio = 0.05 }
    if ($leftRatio -gt 0.95) { $leftRatio = 0.95 }

    if ($Width -ge $Height) {
        $leftW = $Width * $leftRatio
        Add-TreemapRectangles -Items $leftItems -X $X -Y $Y -Width $leftW -Height $Height -OutputList $OutputList
        Add-TreemapRectangles -Items $rightItems -X ($X + $leftW) -Y $Y -Width ($Width - $leftW) -Height $Height -OutputList $OutputList
    }
    else {
        $topH = $Height * $leftRatio
        Add-TreemapRectangles -Items $leftItems -X $X -Y $Y -Width $Width -Height $topH -OutputList $OutputList
        Add-TreemapRectangles -Items $rightItems -X $X -Y ($Y + $topH) -Width $Width -Height ($Height - $topH) -OutputList $OutputList
    }
}

function Build-SvgTreemapMarkup {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()]
        [AllowEmptyCollection()]
        [object[]]$Items
    )

    $width = 560.0
    $height = 260.0

    $positiveItems = @()
    if ($null -ne $Items -and $Items.Count -gt 0) {
        $positiveItems = @($Items | Where-Object { [int64]$_.SizeBytes -gt 0 } | Sort-Object -Property SizeBytes -Descending)
    }

    if ($positiveItems.Count -eq 0) {
        return '<svg viewBox="0 0 560 260" class="treemap-svg" role="img" aria-label="Artifact space treemap"><rect x="0" y="0" width="560" height="260" rx="8" fill="#0f172a"/><text x="280" y="135" text-anchor="middle" fill="#94a3b8" font-size="14" font-family="Segoe UI, system-ui, sans-serif">No sized artifacts to visualize</text></svg>'
    }

    $maxTiles = 16
    $tileItems = New-Object 'System.Collections.Generic.List[object]'
    if ($positiveItems.Count -le $maxTiles) {
        foreach ($p in $positiveItems) { $tileItems.Add($p) }
    }
    else {
        for ($i = 0; $i -lt ($maxTiles - 1); $i++) {
            $tileItems.Add($positiveItems[$i])
        }
        $otherBytes = [int64]0
        $otherCount = 0
        for ($i = ($maxTiles - 1); $i -lt $positiveItems.Count; $i++) {
            $otherBytes += [int64]$positiveItems[$i].SizeBytes
            $otherCount++
        }
        $tileItems.Add([pscustomobject]@{
            ProjectName = ('Other ({0} items)' -f $otherCount)
            Name        = 'misc'
            Ecosystem   = 'System'
            SizeBytes   = $otherBytes
            Path        = ''
            AgeDays     = 0
        })
    }

    $rects = New-Object 'System.Collections.Generic.List[object]'
    Add-TreemapRectangles -Items $tileItems.ToArray() -X 2.0 -Y 2.0 -Width ($width - 4.0) -Height ($height - 4.0) -OutputList $rects

    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine('<svg viewBox="0 0 560 260" class="treemap-svg" role="img" aria-label="Proportional artifact size treemap">')

    $pad = 2.5
    foreach ($r in $rects) {
        $rx = $r.X + $pad
        $ry = $r.Y + $pad
        $rw = [Math]::Max(2.0, $r.Width - ($pad * 2.0))
        $rh = [Math]::Max(2.0, $r.Height - ($pad * 2.0))

        $xStr = ConvertTo-InvariantNumber -Value $rx -Format '0.00'
        $yStr = ConvertTo-InvariantNumber -Value $ry -Format '0.00'
        $wStr = ConvertTo-InvariantNumber -Value $rw -Format '0.00'
        $hStr = ConvertTo-InvariantNumber -Value $rh -Format '0.00'

        $it = $r.Item
        $color = Get-EcosystemColor -Ecosystem $it.Ecosystem
        $labelTitle = if ($it.ProjectName -and $it.ProjectName -ne '<Global Cache>') {
            '{0}/{1}' -f $it.ProjectName, $it.Name
        }
        else {
            $it.Name
        }
        $sizeLabel = Format-ByteSize -Bytes $it.SizeBytes
        $tooltipText = '{0} ({1}) - {2}' -f $labelTitle, $it.Ecosystem, $sizeLabel
        if (-not [string]::IsNullOrWhiteSpace($it.Path)) {
            $tooltipText = '{0} | {1}' -f $tooltipText, $it.Path
        }

        $safeTooltip = ConvertTo-SafeHtml -Text $tooltipText
        $safeFilterTerm = ConvertTo-SafeHtml -Text $it.ProjectName
        if ($it.ProjectName -eq '<Global Cache>' -or $it.ProjectName -like 'Other (*') {
            $safeFilterTerm = ConvertTo-SafeHtml -Text $it.Name
        }

        [void]$sb.AppendLine(('  <g class="treemap-tile" data-filter="{0}">' -f $safeFilterTerm))
        [void]$sb.AppendLine(('    <title>{0}</title>' -f $safeTooltip))
        [void]$sb.AppendLine(('    <rect x="{0}" y="{1}" width="{2}" height="{3}" rx="6" fill="{4}" fill-opacity="0.22" stroke="{4}" stroke-width="1.4"/>' -f $xStr, $yStr, $wStr, $hStr, $color))

        if ($rw -ge 66 -and $rh -ge 34) {
            $maxChars = [int][Math]::Floor(($rw - 14) / 6.8)
            if ($maxChars -lt 4) { $maxChars = 4 }
            $displayLabel = $labelTitle
            if ($displayLabel.Length -gt $maxChars) {
                $displayLabel = $displayLabel.Substring(0, [Math]::Max(1, $maxChars - 3)) + '...'
            }
            $txStr = ConvertTo-InvariantNumber -Value ($rx + 7.0) -Format '0.00'
            $ty1Str = ConvertTo-InvariantNumber -Value ($ry + 17.0) -Format '0.00'
            $ty2Str = ConvertTo-InvariantNumber -Value ($ry + 32.0) -Format '0.00'
            [void]$sb.AppendLine(('    <text x="{0}" y="{1}" fill="#f8fafc" font-size="11.5" font-weight="600" font-family="Segoe UI, system-ui, sans-serif">{2}</text>' -f $txStr, $ty1Str, (ConvertTo-SafeHtml -Text $displayLabel)))
            [void]$sb.AppendLine(('    <text x="{0}" y="{1}" fill="#cbd5e1" font-size="10.5" font-family="Cascadia Code, Consolas, monospace">{2}</text>' -f $txStr, $ty2Str, (ConvertTo-SafeHtml -Text $sizeLabel)))
        }
        elseif ($rw -ge 42 -and $rh -ge 20) {
            $txStr = ConvertTo-InvariantNumber -Value ($rx + 5.0) -Format '0.00'
            $ty1Str = ConvertTo-InvariantNumber -Value ($ry + 14.0) -Format '0.00'
            [void]$sb.AppendLine(('    <text x="{0}" y="{1}" fill="#e2e8f0" font-size="10" font-family="Cascadia Code, Consolas, monospace">{2}</text>' -f $txStr, $ty1Str, (ConvertTo-SafeHtml -Text $sizeLabel)))
        }

        [void]$sb.AppendLine('  </g>')
    }

    [void]$sb.AppendLine('</svg>')
    return $sb.ToString()
}

function New-DevHygieneHtmlReport {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()]
        [AllowEmptyCollection()]
        [object[]]$Items = @(),

        [Parameter()]
        [string]$Title = 'Windows Developer Hygiene Report',

        [Parameter()]
        [string[]]$ScannedPaths = @()
    )

    $normalizedItems = New-Object 'System.Collections.Generic.List[object]'
    if ($null -ne $Items) {
        foreach ($item in $Items) {
            if ($null -ne $item) {
                $normalizedItems.Add($item)
            }
        }
    }

    $sortedItems = @($normalizedItems | Sort-Object -Property SizeBytes -Descending)
    $totalBytes = [int64]0
    $projectBytes = [int64]0
    $cacheBytes = [int64]0
    $totalFiles = [int64]0
    $oldestAge = 0
    $projectSet = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    $ecoMap = @{}

    foreach ($it in $sortedItems) {
        $sz = [int64]$it.SizeBytes
        $totalBytes += $sz
        $totalFiles += [int64]$it.FileCount
        if ([int]$it.AgeDays -gt $oldestAge) {
            $oldestAge = [int]$it.AgeDays
        }

        if ($it.Scope -eq 'GlobalCache') {
            $cacheBytes += $sz
        }
        else {
            $projectBytes += $sz
            if (-not [string]::IsNullOrWhiteSpace($it.ProjectPath)) {
                [void]$projectSet.Add($it.ProjectPath)
            }
        }

        $eco = if ([string]::IsNullOrWhiteSpace($it.Ecosystem)) { 'System' } else { [string]$it.Ecosystem }
        if (-not $ecoMap.ContainsKey($eco)) {
            $ecoMap[$eco] = [pscustomobject]@{
                Ecosystem  = $eco
                TotalBytes = [int64]0
                Count      = 0
            }
        }
        $ecoMap[$eco].TotalBytes += $sz
        $ecoMap[$eco].Count++
    }

    $ecoStats = @($ecoMap.Values | Sort-Object -Property TotalBytes -Descending)
    $topEcoName = 'None'
    $topEcoDetail = '0 B (0%)'
    if ($ecoStats.Count -gt 0 -and $totalBytes -gt 0) {
        $topEco = $ecoStats[0]
        $topEcoName = $topEco.Ecosystem
        $topPct = ([double]$topEco.TotalBytes / [double]$totalBytes) * 100.0
        $topEcoDetail = ('{0} ({1}%)' -f (Format-ByteSize -Bytes $topEco.TotalBytes), (ConvertTo-InvariantNumber -Value $topPct -Format '0.1'))
    }

    $barSvg = Build-SvgBarChartMarkup -EcosystemStats $ecoStats -TotalBytes $totalBytes
    $treemapSvg = Build-SvgTreemapMarkup -Items $sortedItems

    $generatedUtc = [datetime]::UtcNow.ToString('yyyy-MM-dd HH:mm:ss UTC', [System.Globalization.CultureInfo]::InvariantCulture)
    $scannedLabel = if ($null -ne $ScannedPaths -and $ScannedPaths.Count -gt 0) {
        $ScannedPaths -join '; '
    }
    else {
        'Scanned Workspace'
    }

    # Build JSON payload for interactive vanilla JS table & command generator
    $jsItems = New-Object 'System.Collections.Generic.List[object]'
    $idx = 0
    foreach ($it in $sortedItems) {
        $idx++
        $jsItems.Add([pscustomobject]@{
            id          = $idx
            scope       = [string]$it.Scope
            project     = [string]$it.ProjectName
            name        = [string]$it.Name
            ecosystem   = [string]$it.Ecosystem
            category    = [string]$it.Category
            path        = [string]$it.Path
            sizeBytes   = [int64]$it.SizeBytes
            sizeLabel   = Format-ByteSize -Bytes $it.SizeBytes
            ageDays     = [int]$it.AgeDays
            ageLabel    = Format-AgeLabel -AgeDays ([int]$it.AgeDays)
            files       = [int]$it.FileCount
            risk        = [string]$it.RiskLevel
            anchor      = if ($null -ne $it.AnchorFile) { [string]$it.AnchorFile } else { '' }
            rebuildHint = [string]$it.RebuildHint
            color       = Get-EcosystemColor -Ecosystem ([string]$it.Ecosystem)
        })
    }

    $jsonPayload = '[]'
    if ($jsItems.Count -gt 0) {
        $jsonPayload = ConvertTo-Json -InputObject @($jsItems.ToArray()) -Depth 4 -Compress
        # Prevent accidental closing script tags in embedded JSON
        $jsonPayload = $jsonPayload -replace '</', '<\/'
    }

    # Build initial server-rendered table rows (so report is readable even with JS disabled)
    $rowsSb = New-Object System.Text.StringBuilder
    if ($sortedItems.Count -eq 0) {
        [void]$rowsSb.AppendLine('<tr><td colspan="9" class="empty-row">All clean! No stale developer artifacts matched your scan filters.</td></tr>')
    }
    else {
        $rowId = 0
        foreach ($it in $sortedItems) {
            $rowId++
            $isCache = ($it.Scope -eq 'GlobalCache')
            $checkedAttr = if (-not $isCache) { ' checked' } else { '' }
            $color = Get-EcosystemColor -Ecosystem ([string]$it.Ecosystem)
            $riskClass = if ($it.RiskLevel -eq 'Medium') { 'risk-medium' } else { 'risk-low' }
            $scopeBadge = if ($isCache) { '<span class="badge badge-cache">Global Cache</span>' } else { '<span class="badge badge-project">Project</span>' }
            $anchorHtml = if (-not [string]::IsNullOrWhiteSpace([string]$it.AnchorFile)) {
                '<div class="subtext">anchor: ' + (ConvertTo-SafeHtml -Text ([string]$it.AnchorFile)) + '</div>'
            }
            else { '' }

            [void]$rowsSb.AppendLine(('<tr data-id="{0}" data-ecosystem="{1}" data-scope="{2}" data-risk="{3}" data-bytes="{4}" data-age="{5}" data-files="{6}">' -f `
                $rowId, `
                (ConvertTo-SafeHtml -Text ([string]$it.Ecosystem)), `
                (ConvertTo-SafeHtml -Text ([string]$it.Scope)), `
                (ConvertTo-SafeHtml -Text ([string]$it.RiskLevel)), `
                [int64]$it.SizeBytes, `
                [int]$it.AgeDays, `
                [int]$it.FileCount))
            [void]$rowsSb.AppendLine(('  <td class="col-check"><input type="checkbox" class="row-select" data-id="{0}"{1} aria-label="Select artifact"/></td>' -f $rowId, $checkedAttr))
            [void]$rowsSb.AppendLine(('  <td><div class="proj-name">{0}</div>{1}</td>' -f (ConvertTo-SafeHtml -Text ([string]$it.ProjectName)), $scopeBadge))
            [void]$rowsSb.AppendLine(('  <td><span class="mono artifact-name">{0}</span>{1}</td>' -f (ConvertTo-SafeHtml -Text ([string]$it.Name)), $anchorHtml))
            [void]$rowsSb.AppendLine(('  <td><span class="eco-pill" style="--eco:{0}">{1}</span></td>' -f $color, (ConvertTo-SafeHtml -Text ([string]$it.Ecosystem))))
            [void]$rowsSb.AppendLine(('  <td class="num mono">{0}</td>' -f (ConvertTo-SafeHtml -Text (Format-ByteSize -Bytes $it.SizeBytes))))
            [void]$rowsSb.AppendLine(('  <td class="num mono">{0}</td>' -f (ConvertTo-SafeHtml -Text (Format-AgeLabel -AgeDays ([int]$it.AgeDays)))))
            [void]$rowsSb.AppendLine(('  <td class="num mono">{0}</td>' -f ([int]$it.FileCount).ToString('N0', [System.Globalization.CultureInfo]::InvariantCulture)))
            [void]$rowsSb.AppendLine(('  <td><span class="risk-pill {0}">{1}</span></td>' -f $riskClass, (ConvertTo-SafeHtml -Text ([string]$it.RiskLevel))))
            [void]$rowsSb.AppendLine(('  <td class="path-cell"><div class="mono path-text">{0}</div><div class="subtext">Restore: {1}</div></td>' -f (ConvertTo-SafeHtml -Text ([string]$it.Path)), (ConvertTo-SafeHtml -Text ([string]$it.RebuildHint))))
            [void]$rowsSb.AppendLine('</tr>')
        }
    }

    # Build initial copy-ready dry-run command for static fallback
    $projectArtifactPaths = @($sortedItems | Where-Object { $_.Scope -ne 'GlobalCache' } | ForEach-Object { ConvertTo-SingleQuotedPsLiteral -Value ([string]$_.Path) })
    $initialDryRunCmd = if ($projectArtifactPaths.Count -gt 0) {
        $joined = ($projectArtifactPaths | Select-Object -First 25) -join ",`n    "
        "Clear-DevArtifacts -Path @(`n    $joined`n) -DryRun"
    }
    else {
        "# No project artifacts selected for cleanup."
    }

    # Build ecosystem filter options
    $ecoOptionsSb = New-Object System.Text.StringBuilder
    [void]$ecoOptionsSb.AppendLine('<option value="ALL">All Ecosystems</option>')
    foreach ($stat in $ecoStats) {
        $safeEco = ConvertTo-SafeHtml -Text $stat.Ecosystem
        [void]$ecoOptionsSb.AppendLine(('<option value="{0}">{0} ({1})</option>' -f $safeEco, $stat.Count))
    }

    $safeTitle = ConvertTo-SafeHtml -Text $Title
    $safeScanned = ConvertTo-SafeHtml -Text $scannedLabel
    $totalFormatted = ConvertTo-SafeHtml -Text (Format-ByteSize -Bytes $totalBytes)
    $projectFormatted = ConvertTo-SafeHtml -Text (Format-ByteSize -Bytes $projectBytes)
    $cacheFormatted = ConvertTo-SafeHtml -Text (Format-ByteSize -Bytes $cacheBytes)
    $totalFilesFmt = $totalFiles.ToString('N0', [System.Globalization.CultureInfo]::InvariantCulture)
    $oldestLabel = ConvertTo-SafeHtml -Text (Format-AgeLabel -AgeDays $oldestAge)
    $safeTopEco = ConvertTo-SafeHtml -Text $topEcoName
    $safeTopEcoDetail = ConvertTo-SafeHtml -Text $topEcoDetail
    $safeInitialCmd = ConvertTo-SafeHtml -Text $initialDryRunCmd

    $html = @"
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8"/>
<meta name="viewport" content="width=device-width, initial-scale=1"/>
<title>$safeTitle - win-dev-hygiene</title>
<style>
  :root {
    --bg: #080d1a;
    --surface: #10182b;
    --surface-2: #17233b;
    --border: #243352;
    --text: #e2e8f0;
    --muted: #94a3b8;
    --accent: #38bdf8;
    --accent-2: #2dd4bf;
    --warn: #f59e0b;
    --danger: #ef4444;
    --ok: #22c55e;
  }
  * { box-sizing: border-box; }
  body {
    margin: 0;
    padding: 0;
    background: radial-gradient(circle at top right, #13203d 0%, var(--bg) 52%);
    color: var(--text);
    font-family: "Segoe UI", -apple-system, BlinkMacSystemFont, Roboto, sans-serif;
    line-height: 1.5;
  }
  .container {
    max-width: 1380px;
    margin: 0 auto;
    padding: 28px 24px 48px;
  }
  header {
    display: flex;
    flex-wrap: wrap;
    justify-content: space-between;
    align-items: flex-start;
    gap: 16px;
    padding-bottom: 20px;
    border-bottom: 1px solid var(--border);
    margin-bottom: 24px;
  }
  .brand-row {
    display: flex;
    align-items: center;
    gap: 10px;
    margin-bottom: 6px;
  }
  .brand-badge {
    font-size: 11px;
    font-weight: 700;
    letter-spacing: 0.08em;
    text-transform: uppercase;
    padding: 3px 9px;
    border-radius: 999px;
    background: rgba(56, 189, 248, 0.14);
    color: var(--accent);
    border: 1px solid rgba(56, 189, 248, 0.35);
  }
  h1 {
    margin: 0;
    font-size: 26px;
    font-weight: 700;
    letter-spacing: -0.02em;
    color: #f8fafc;
  }
  .meta {
    color: var(--muted);
    font-size: 13px;
    margin-top: 6px;
  }
  .meta code {
    color: #cbd5e1;
    background: var(--surface-2);
    padding: 2px 6px;
    border-radius: 4px;
    font-family: "Cascadia Code", Consolas, monospace;
    font-size: 12px;
  }
  .kpi-grid {
    display: grid;
    grid-template-columns: repeat(4, minmax(210px, 1fr));
    gap: 16px;
    margin-bottom: 24px;
  }
  @media (max-width: 980px) {
    .kpi-grid { grid-template-columns: repeat(2, minmax(180px, 1fr)); }
  }
  @media (max-width: 560px) {
    .kpi-grid { grid-template-columns: 1fr; }
  }
  .kpi-card {
    background: var(--surface);
    border: 1px solid var(--border);
    border-radius: 12px;
    padding: 18px 20px;
  }
  .kpi-label {
    font-size: 12px;
    text-transform: uppercase;
    letter-spacing: 0.07em;
    color: var(--muted);
    font-weight: 600;
  }
  .kpi-value {
    font-size: 28px;
    font-weight: 700;
    color: #f8fafc;
    margin: 6px 0 4px;
    letter-spacing: -0.02em;
  }
  .kpi-value.accent { color: var(--accent); }
  .kpi-sub {
    font-size: 12.5px;
    color: var(--muted);
  }
  .charts-grid {
    display: grid;
    grid-template-columns: 1fr 1fr;
    gap: 18px;
    margin-bottom: 24px;
  }
  @media (max-width: 1020px) {
    .charts-grid { grid-template-columns: 1fr; }
  }
  .panel {
    background: var(--surface);
    border: 1px solid var(--border);
    border-radius: 12px;
    padding: 18px 20px;
    margin-bottom: 22px;
  }
  .charts-grid .panel { margin-bottom: 0; }
  .panel-header {
    display: flex;
    justify-content: space-between;
    align-items: center;
    gap: 12px;
    margin-bottom: 14px;
  }
  .panel-title {
    margin: 0;
    font-size: 15px;
    font-weight: 600;
    color: #f1f5f9;
  }
  .panel-hint {
    font-size: 12px;
    color: var(--muted);
  }
  .chart-svg, .treemap-svg {
    width: 100%;
    height: auto;
    display: block;
  }
  .treemap-tile { cursor: pointer; }
  .treemap-tile:hover rect { fill-opacity: 0.38; stroke-width: 2; }
  .controls {
    display: flex;
    flex-wrap: wrap;
    gap: 10px;
    align-items: center;
    margin-bottom: 14px;
  }
  .controls input[type="search"],
  .controls select {
    background: var(--surface-2);
    color: var(--text);
    border: 1px solid var(--border);
    border-radius: 8px;
    padding: 8px 12px;
    font-size: 13px;
    outline: none;
  }
  .controls input[type="search"] {
    min-width: 240px;
    flex: 1 1 260px;
  }
  .controls input[type="search"]:focus,
  .controls select:focus {
    border-color: var(--accent);
  }
  .btn {
    background: var(--surface-2);
    color: var(--text);
    border: 1px solid var(--border);
    border-radius: 8px;
    padding: 8px 13px;
    font-size: 12.5px;
    font-weight: 600;
    cursor: pointer;
    transition: background 0.15s ease, border-color 0.15s ease;
  }
  .btn:hover { background: #203152; border-color: #3b527e; }
  .btn-primary {
    background: rgba(56, 189, 248, 0.16);
    border-color: rgba(56, 189, 248, 0.45);
    color: #bae6fd;
  }
  .btn-primary:hover { background: rgba(56, 189, 248, 0.28); }
  .btn-active {
    background: var(--accent);
    color: #082f49;
    border-color: var(--accent);
  }
  .table-wrap {
    overflow-x: auto;
    border: 1px solid var(--border);
    border-radius: 10px;
  }
  table {
    width: 100%;
    border-collapse: collapse;
    font-size: 13px;
  }
  thead th {
    background: #0d1527;
    color: #cbd5e1;
    text-align: left;
    padding: 11px 12px;
    font-size: 11.5px;
    text-transform: uppercase;
    letter-spacing: 0.06em;
    border-bottom: 1px solid var(--border);
    white-space: nowrap;
    user-select: none;
  }
  thead th.sortable { cursor: pointer; }
  thead th.sortable:hover { color: #f8fafc; }
  thead th.num, tbody td.num { text-align: right; }
  tbody td {
    padding: 10px 12px;
    border-bottom: 1px solid rgba(36, 51, 82, 0.65);
    vertical-align: top;
  }
  tbody tr:hover { background: rgba(30, 41, 59, 0.45); }
  tbody tr:last-child td { border-bottom: none; }
  .col-check { width: 36px; text-align: center; }
  .mono {
    font-family: "Cascadia Code", Consolas, "Courier New", monospace;
    font-size: 12.2px;
  }
  .proj-name { font-weight: 600; color: #f8fafc; }
  .artifact-name { color: #bae6fd; font-weight: 600; }
  .subtext { font-size: 11.5px; color: var(--muted); margin-top: 2px; }
  .path-cell { max-width: 390px; }
  .path-text { word-break: break-all; color: #cbd5e1; }
  .badge {
    display: inline-block;
    font-size: 10.5px;
    font-weight: 600;
    padding: 1px 7px;
    border-radius: 999px;
    margin-top: 4px;
  }
  .badge-project {
    background: rgba(45, 212, 191, 0.14);
    color: #5eead4;
    border: 1px solid rgba(45, 212, 191, 0.3);
  }
  .badge-cache {
    background: rgba(168, 85, 247, 0.16);
    color: #d8b4fe;
    border: 1px solid rgba(168, 85, 247, 0.32);
  }
  .eco-pill {
    display: inline-flex;
    align-items: center;
    gap: 6px;
    padding: 3px 9px;
    border-radius: 999px;
    font-size: 12px;
    font-weight: 600;
    background: rgba(15, 23, 42, 0.9);
    border: 1px solid var(--eco, #60a5fa);
    color: #f1f5f9;
    white-space: nowrap;
  }
  .eco-pill::before {
    content: "";
    width: 7px;
    height: 7px;
    border-radius: 50%;
    background: var(--eco, #60a5fa);
  }
  .risk-pill {
    display: inline-block;
    padding: 2px 8px;
    border-radius: 6px;
    font-size: 11.5px;
    font-weight: 600;
  }
  .risk-low {
    background: rgba(34, 197, 94, 0.15);
    color: #86efac;
  }
  .risk-medium {
    background: rgba(245, 158, 11, 0.16);
    color: #fcd34d;
  }
  .empty-row {
    text-align: center;
    padding: 32px 16px;
    color: var(--muted);
  }
  .cmd-toolbar {
    display: flex;
    flex-wrap: wrap;
    justify-content: space-between;
    align-items: center;
    gap: 10px;
    margin-bottom: 10px;
  }
  .cmd-modes { display: flex; gap: 8px; align-items: center; }
  pre.cmd-box {
    margin: 0;
    padding: 14px 16px;
    background: #060a14;
    border: 1px solid var(--border);
    border-radius: 8px;
    color: #7dd3fc;
    font-family: "Cascadia Code", Consolas, monospace;
    font-size: 12.5px;
    overflow-x: auto;
    white-space: pre-wrap;
    word-break: break-all;
  }
  footer {
    margin-top: 28px;
    text-align: center;
    color: var(--muted);
    font-size: 12px;
  }
</style>
</head>
<body>
<div class="container">
  <header>
    <div>
      <div class="brand-row">
        <span class="brand-badge">win-dev-hygiene v1.0.0</span>
        <span class="panel-hint">Safe-by-Default Developer Disk Analyzer</span>
      </div>
      <h1>$safeTitle</h1>
      <div class="meta">Generated: <code>$generatedUtc</code> &nbsp;|&nbsp; Scope: <code>$safeScanned</code></div>
    </div>
  </header>

  <section class="kpi-grid" aria-label="Key metrics">
    <div class="kpi-card">
      <div class="kpi-label">Total Reclaimable</div>
      <div class="kpi-value accent">$totalFormatted</div>
      <div class="kpi-sub">Projects: $projectFormatted &bull; Caches: $cacheFormatted</div>
    </div>
    <div class="kpi-card">
      <div class="kpi-label">Detected Artifacts</div>
      <div class="kpi-value">$($sortedItems.Count)</div>
      <div class="kpi-sub">Across $($projectSet.Count) project(s)</div>
    </div>
    <div class="kpi-card">
      <div class="kpi-label">Top Ecosystem</div>
      <div class="kpi-value">$safeTopEco</div>
      <div class="kpi-sub">$safeTopEcoDetail of total</div>
    </div>
    <div class="kpi-card">
      <div class="kpi-label">Files Indexed</div>
      <div class="kpi-value">$totalFilesFmt</div>
      <div class="kpi-sub">Oldest stale artifact: $oldestLabel</div>
    </div>
  </section>

  <section class="charts-grid">
    <div class="panel">
      <div class="panel-header">
        <h2 class="panel-title">Ecosystem Breakdown</h2>
        <span class="panel-hint">Bytes reclaimable per toolchain</span>
      </div>
      $barSvg
    </div>
    <div class="panel">
      <div class="panel-header">
        <h2 class="panel-title">Proportional Space Treemap</h2>
        <span class="panel-hint">Click any tile to filter table</span>
      </div>
      $treemapSvg
    </div>
  </section>

  <section class="panel" style="margin-top: 22px;">
    <div class="panel-header">
      <h2 class="panel-title">Discovered Artifacts &amp; Caches</h2>
      <span class="panel-hint" id="visible-summary">Showing $($sortedItems.Count) of $($sortedItems.Count) items</span>
    </div>

    <div class="controls">
      <input type="search" id="search-input" placeholder="Filter by project, path, artifact, or anchor..."/>
      <select id="eco-filter" aria-label="Filter by ecosystem">
        $($ecoOptionsSb.ToString())
      </select>
      <select id="scope-filter" aria-label="Filter by scope">
        <option value="ALL">All Scopes</option>
        <option value="Project">Project Artifacts</option>
        <option value="GlobalCache">Global Caches</option>
      </select>
      <select id="risk-filter" aria-label="Filter by risk">
        <option value="ALL">All Risk Levels</option>
        <option value="Low">Low Risk</option>
        <option value="Medium">Medium Risk</option>
      </select>
      <button type="button" class="btn" id="btn-select-visible">Select Visible Projects</button>
      <button type="button" class="btn" id="btn-clear-sel">Clear Selection</button>
    </div>

    <div class="table-wrap">
      <table id="artifacts-table">
        <thead>
          <tr>
            <th class="col-check"><input type="checkbox" id="select-all-chk" aria-label="Toggle all visible"/></th>
            <th class="sortable" data-sort="project">Project</th>
            <th class="sortable" data-sort="name">Artifact</th>
            <th class="sortable" data-sort="ecosystem">Ecosystem</th>
            <th class="sortable num" data-sort="sizeBytes">Size &#9660;</th>
            <th class="sortable num" data-sort="ageDays">Age</th>
            <th class="sortable num" data-sort="files">Files</th>
            <th class="sortable" data-sort="risk">Risk</th>
            <th>Path &amp; Rebuild Hint</th>
          </tr>
        </thead>
        <tbody id="artifacts-tbody">
          $($rowsSb.ToString())
        </tbody>
      </table>
    </div>
  </section>

  <section class="panel">
    <div class="panel-header">
      <h2 class="panel-title">Copy-Ready PowerShell Cleanup Command</h2>
      <span class="panel-hint" id="selected-summary">Dry-run is always recommended before applying deletion</span>
    </div>
    <div class="cmd-toolbar">
      <div class="cmd-modes">
        <button type="button" class="btn btn-active" id="mode-dryrun">Dry-Run Preview</button>
        <button type="button" class="btn" id="mode-apply">Apply (-Apply)</button>
        <label class="btn" style="display:inline-flex;align-items:center;gap:6px;cursor:pointer;">
          <input type="checkbox" id="include-hidden-chk"/> Include hidden selected
        </label>
      </div>
      <button type="button" class="btn btn-primary" id="btn-copy-cmd" disabled>Copy Command</button>
    </div>
    <pre class="cmd-box" id="cleanup-command">$safeInitialCmd</pre>
  </section>

  <footer>
    Generated locally by <strong>win-dev-hygiene</strong> &bull; Zero telemetry &bull; Reparse-point safe
  </footer>
</div>

<script id="hygiene-data" type="application/json">$jsonPayload</script>
<script>
(function () {
  var rawNode = document.getElementById('hygiene-data');
  var items = [];
  try {
    items = JSON.parse(rawNode ? rawNode.textContent : '[]');
    if (!Array.isArray(items)) { items = [items]; }
  } catch (e) {
    items = [];
  }

  var state = {
    search: '',
    ecosystem: 'ALL',
    scope: 'ALL',
    risk: 'ALL',
    sortKey: 'sizeBytes',
    sortDir: -1,
    cmdMode: 'dryrun',
    includeHidden: false,
    selectedIds: {}
  };

  var tbody = document.getElementById('artifacts-tbody');
  var searchInput = document.getElementById('search-input');
  var ecoFilter = document.getElementById('eco-filter');
  var scopeFilter = document.getElementById('scope-filter');
  var riskFilter = document.getElementById('risk-filter');
  var visibleSummary = document.getElementById('visible-summary');
  var selectedSummary = document.getElementById('selected-summary');
  var cmdBox = document.getElementById('cleanup-command');
  var selectAllChk = document.getElementById('select-all-chk');
  var includeHiddenChk = document.getElementById('include-hidden-chk');
  var modeDryBtn = document.getElementById('mode-dryrun');
  var modeApplyBtn = document.getElementById('mode-apply');
  var copyBtn = document.getElementById('btn-copy-cmd');

  function escHtml(str) {
    return String(str == null ? '' : str)
      .replace(/&/g, '&amp;')
      .replace(/</g, '&lt;')
      .replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;')
      .replace(/'/g, '&#39;');
  }

  function psQuote(val) {
    return "'" + String(val).replace(/'/g, "''") + "'";
  }

  function formatBytes(bytes) {
    var v = Number(bytes) || 0;
    var units = ['B', 'KB', 'MB', 'GB', 'TB'];
    var u = 0;
    while (v >= 1024 && u < units.length - 1) { v /= 1024; u++; }
    return u === 0 ? Math.round(v) + ' B' : v.toFixed(2) + ' ' + units[u];
  }

  function getFiltered() {
    var q = state.search.trim().toLowerCase();
    return items.filter(function (it) {
      if (state.ecosystem !== 'ALL' && it.ecosystem !== state.ecosystem) return false;
      if (state.scope !== 'ALL' && it.scope !== state.scope) return false;
      if (state.risk !== 'ALL' && it.risk !== state.risk) return false;
      if (q) {
        var hay = (it.project + ' ' + it.name + ' ' + it.path + ' ' + it.ecosystem + ' ' + it.anchor).toLowerCase();
        if (hay.indexOf(q) === -1) return false;
      }
      return true;
    }).sort(function (a, b) {
      var av = a[state.sortKey];
      var bv = b[state.sortKey];
      if (typeof av === 'number' && typeof bv === 'number') {
        return (av - bv) * state.sortDir;
      }
      return String(av).localeCompare(String(bv)) * state.sortDir;
    });
  }

  function updateCommand() {
    var visible = getFiltered();
    var visibleMap = {};
    visible.forEach(function (it) { visibleMap[it.id] = true; });

    var visibleSelCount = 0;
    var hiddenSelCount = 0;
    var selectedProj = [];
    var selectedCaches = [];
    var totalSelBytes = 0;

    items.forEach(function (it) {
      if (!state.selectedIds[it.id]) return;
      var isVis = !!visibleMap[it.id];
      if (isVis) {
        visibleSelCount++;
      } else {
        hiddenSelCount++;
      }
      if (isVis || state.includeHidden) {
        totalSelBytes += (Number(it.sizeBytes) || 0);
        if (it.scope === 'GlobalCache') {
          selectedCaches.push(it);
        } else {
          selectedProj.push(it);
        }
      }
    });

    var activeCount = selectedProj.length + selectedCaches.length;
    var summaryText = visibleSelCount + ' visible selected';
    if (hiddenSelCount > 0) {
      summaryText += ', ' + hiddenSelCount + ' hidden selected' + (state.includeHidden ? ' (included)' : ' (excluded)');
    }
    summaryText += ' (' + formatBytes(totalSelBytes) + ')';
    selectedSummary.textContent = summaryText;

    var canCopy = visibleSelCount > 0 || (state.includeHidden && hiddenSelCount > 0);
    copyBtn.disabled = !canCopy;
    copyBtn.style.opacity = canCopy ? '' : '0.5';
    copyBtn.style.cursor = canCopy ? '' : 'not-allowed';

    var lines = [];
    if (selectedProj.length > 0) {
      var flag = state.cmdMode === 'apply' ? '-Apply' : '-DryRun';
      lines.push('# Clean selected project artifacts (' + selectedProj.length + ' items)');
      lines.push('Clear-DevArtifacts -Path @(');
      selectedProj.forEach(function (it, idx) {
        var comma = idx < selectedProj.length - 1 ? ',' : '';
        lines.push('    ' + psQuote(it.path) + comma);
      });
      lines.push(') ' + flag);
    }

    if (selectedCaches.length > 0) {
      if (lines.length > 0) lines.push('');
      lines.push('# Recommended native commands for selected global caches:');
      selectedCaches.forEach(function (it) {
        lines.push('# [' + it.name + ' - ' + it.sizeLabel + '] ' + it.rebuildHint);
      });
    }

    if (lines.length === 0) {
      if (hiddenSelCount > 0) {
        lines.push('# 0 visible artifacts selected (' + hiddenSelCount + ' hidden by active filters). Enable "Include hidden selected" or adjust filters.');
      } else {
        lines.push('# Select one or more artifacts in the table above to generate a PowerShell cleanup command.');
      }
    }

    cmdBox.textContent = lines.join('\n');
  }

  function render() {
    var visible = getFiltered();
    var visBytes = 0;
    visible.forEach(function (it) { visBytes += (Number(it.sizeBytes) || 0); });
    visibleSummary.textContent = 'Showing ' + visible.length + ' of ' + items.length + ' items (' + formatBytes(visBytes) + ')';

    if (visible.length === 0) {
      tbody.innerHTML = '<tr><td colspan="9" class="empty-row">No artifacts match the active filters.</td></tr>';
      updateCommand();
      return;
    }

    var html = visible.map(function (it) {
      var checked = state.selectedIds[it.id] ? ' checked' : '';
      var scopeBadge = it.scope === 'GlobalCache'
        ? '<span class="badge badge-cache">Global Cache</span>'
        : '<span class="badge badge-project">Project</span>';
      var riskCls = it.risk === 'Medium' ? 'risk-medium' : 'risk-low';
      var anchorHtml = it.anchor ? '<div class="subtext">anchor: ' + escHtml(it.anchor) + '</div>' : '';

      return '<tr>' +
        '<td class="col-check"><input type="checkbox" class="row-select" data-id="' + it.id + '"' + checked + ' aria-label="Select artifact"/></td>' +
        '<td><div class="proj-name">' + escHtml(it.project) + '</div>' + scopeBadge + '</td>' +
        '<td><span class="mono artifact-name">' + escHtml(it.name) + '</span>' + anchorHtml + '</td>' +
        '<td><span class="eco-pill" style="--eco:' + escHtml(it.color) + '">' + escHtml(it.ecosystem) + '</span></td>' +
        '<td class="num mono">' + escHtml(it.sizeLabel) + '</td>' +
        '<td class="num mono">' + escHtml(it.ageLabel) + '</td>' +
        '<td class="num mono">' + (Number(it.files) || 0).toLocaleString('en-US') + '</td>' +
        '<td><span class="risk-pill ' + riskCls + '">' + escHtml(it.risk) + '</span></td>' +
        '<td class="path-cell"><div class="mono path-text">' + escHtml(it.path) + '</div><div class="subtext">Restore: ' + escHtml(it.rebuildHint) + '</div></td>' +
        '</tr>';
    }).join('');

    tbody.innerHTML = html;
    updateCommand();
  }

  tbody.addEventListener('change', function (e) {
    if (e.target && e.target.classList.contains('row-select')) {
      var id = Number(e.target.getAttribute('data-id'));
      if (e.target.checked) { state.selectedIds[id] = true; }
      else { delete state.selectedIds[id]; }
      updateCommand();
    }
  });

  if (selectAllChk) {
    selectAllChk.addEventListener('change', function () {
      var visible = getFiltered();
      visible.forEach(function (it) {
        if (selectAllChk.checked) { state.selectedIds[it.id] = true; }
        else { delete state.selectedIds[it.id]; }
      });
      render();
    });
  }

  document.getElementById('btn-select-visible').addEventListener('click', function () {
    getFiltered().forEach(function (it) {
      if (it.scope !== 'GlobalCache') { state.selectedIds[it.id] = true; }
    });
    render();
  });

  document.getElementById('btn-clear-sel').addEventListener('click', function () {
    state.selectedIds = {};
    if (selectAllChk) selectAllChk.checked = false;
    render();
  });

  searchInput.addEventListener('input', function () { state.search = searchInput.value; render(); });
  ecoFilter.addEventListener('change', function () { state.ecosystem = ecoFilter.value; render(); });
  scopeFilter.addEventListener('change', function () { state.scope = scopeFilter.value; render(); });
  riskFilter.addEventListener('change', function () { state.risk = riskFilter.value; render(); });

  var headers = document.querySelectorAll('thead th.sortable');
  headers.forEach(function (th) {
    th.addEventListener('click', function () {
      var key = th.getAttribute('data-sort');
      if (state.sortKey === key) { state.sortDir = -state.sortDir; }
      else { state.sortKey = key; state.sortDir = (key === 'sizeBytes' || key === 'ageDays' || key === 'files') ? -1 : 1; }
      headers.forEach(function (h) {
        var base = h.textContent.replace(/\s*[\u25B2\u25BC]$/, '');
        h.textContent = h === th ? base + (state.sortDir < 0 ? ' \u25BC' : ' \u25B2') : base;
      });
      render();
    });
  });

  document.querySelectorAll('.treemap-tile').forEach(function (tile) {
    tile.addEventListener('click', function () {
      var term = tile.getAttribute('data-filter') || '';
      if (term && term !== 'misc') {
        searchInput.value = term;
        state.search = term;
        render();
      }
    });
  });

  modeDryBtn.addEventListener('click', function () {
    state.cmdMode = 'dryrun';
    modeDryBtn.classList.add('btn-active');
    modeApplyBtn.classList.remove('btn-active');
    updateCommand();
  });

  modeApplyBtn.addEventListener('click', function () {
    state.cmdMode = 'apply';
    modeApplyBtn.classList.add('btn-active');
    modeDryBtn.classList.remove('btn-active');
    updateCommand();
  });

  if (includeHiddenChk) {
    includeHiddenChk.addEventListener('change', function () {
      state.includeHidden = !!includeHiddenChk.checked;
      updateCommand();
    });
  }

  copyBtn.addEventListener('click', function () {
    if (copyBtn.disabled) return;
    var text = cmdBox.textContent || '';
    function done() {
      var orig = copyBtn.textContent;
      copyBtn.textContent = 'Copied!';
      setTimeout(function () { copyBtn.textContent = orig; }, 1500);
    }
    if (navigator.clipboard && navigator.clipboard.writeText) {
      navigator.clipboard.writeText(text).then(done, function () { fallbackCopy(text, done); });
    } else {
      fallbackCopy(text, done);
    }
  });

  function fallbackCopy(text, cb) {
    var ta = document.createElement('textarea');
    ta.value = text;
    ta.style.position = 'fixed';
    ta.style.opacity = '0';
    document.body.appendChild(ta);
    ta.select();
    try { document.execCommand('copy'); } catch (e) {}
    document.body.removeChild(ta);
    cb();
  }

  render();
})();
</script>
</body>
</html>
"@

    return $html
}

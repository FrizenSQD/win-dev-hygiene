# Formatting and invariant-culture helper functions for WinDevHygiene.
# Compatible with Windows PowerShell 5.1 and PowerShell 7+.

function Format-ByteSize {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [object]$Bytes
    )

    $value = 0.0
    if ($null -ne $Bytes) {
        $value = [double]$Bytes
    }
    if ($value -lt 0) {
        $value = 0.0
    }

    $invariant = [System.Globalization.CultureInfo]::InvariantCulture
    $units = @('B', 'KB', 'MB', 'GB', 'TB')
    $unitIndex = 0

    while ($value -ge 1024.0 -and $unitIndex -lt ($units.Length - 1)) {
        $value = $value / 1024.0
        $unitIndex++
    }

    if ($unitIndex -eq 0) {
        return ('{0} B' -f [int64][Math]::Round($value))
    }

    return ('{0} {1}' -f $value.ToString('0.00', $invariant), $units[$unitIndex])
}

function ConvertTo-InvariantNumber {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [double]$Value,

        [Parameter()]
        [string]$Format = '0.00'
    )

    return $Value.ToString($Format, [System.Globalization.CultureInfo]::InvariantCulture)
}

function ConvertTo-SafeHtml {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()]
        [AllowNull()]
        [AllowEmptyString()]
        [string]$Text
    )

    if ([string]::IsNullOrEmpty($Text)) {
        return ''
    }

    return [System.Net.WebUtility]::HtmlEncode($Text)
}

function ConvertTo-SingleQuotedPsLiteral {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Value
    )

    return "'" + ($Value -replace "'", "''") + "'"
}

function Format-AgeLabel {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [int]$AgeDays
    )

    if ($AgeDays -le 0) {
        return '<1d'
    }
    if ($AgeDays -lt 30) {
        return ('{0}d' -f $AgeDays)
    }
    if ($AgeDays -lt 365) {
        $months = [Math]::Floor($AgeDays / 30)
        return ('{0}d ({1}mo)' -f $AgeDays, $months)
    }

    $years = [Math]::Floor($AgeDays / 365)
    return ('{0}d ({1}y)' -f $AgeDays, $years)
}

function ConvertTo-NormalizedEcosystemList {
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [Parameter()]
        [string[]]$Ecosystem
    )

    if ($null -eq $Ecosystem -or $Ecosystem.Count -eq 0) {
        return @()
    }

    $result = New-Object System.Collections.Generic.List[string]
    foreach ($entry in $Ecosystem) {
        if ([string]::IsNullOrWhiteSpace($entry)) {
            continue
        }
        foreach ($part in ($entry -split ',')) {
            $trimmed = $part.Trim()
            if (-not [string]::IsNullOrWhiteSpace($trimmed)) {
                $result.Add($trimmed)
            }
        }
    }

    return $result.ToArray()
}

function Get-EcosystemColor {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Ecosystem
    )

    switch ($Ecosystem.ToLowerInvariant()) {
        'node'     { return '#38bdf8' }
        'rust'     { return '#f97316' }
        'python'   { return '#facc15' }
        'webbuild' { return '#a855f7' }
        'dotnet'   { return '#818cf8' }
        'java'     { return '#ef4444' }
        'go'       { return '#2dd4bf' }
        'system'   { return '#94a3b8' }
        default    { return '#60a5fa' }
    }
}

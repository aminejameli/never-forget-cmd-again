<#
.SYNOPSIS
    DFCA State module — local frecency tracking (use count & recency) stored in data/state.json.
.DESCRIPTION
    Keeps usage statistics separate from snippets.yaml so snippet libraries stay clean for Git sync.
#>

function Get-DFCASnippetKey {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [PSCustomObject]$Snippet
    )

    $src = if ($Snippet.Source) { $Snippet.Source } else { 'snippets.yaml' }
    return "$src::$($Snippet.Name)"
}

function Get-DFCAState {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$DataPath
    )

    $stateFile = Join-Path $DataPath 'state.json'
    if (-not (Test-Path $stateFile)) {
        return @{}
    }

    try {
        $raw = Get-Content -Path $stateFile -Raw -ErrorAction Stop
        if ([string]::IsNullOrWhiteSpace($raw)) { return @{} }
        $parsed = ConvertFrom-Json -InputObject $raw -AsHashtable -ErrorAction Stop
        if ($parsed -is [hashtable]) { return $parsed }
        return @{}
    }
    catch {
        Write-Verbose "[DFCA] Could not read state.json: $_"
        return @{}
    }
}

function Update-DFCASnippetUsage {
    <#
    .SYNOPSIS
        Increments usage count and records last-used timestamp for a snippet.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$DataPath,

        [Parameter(Mandatory)]
        [string]$SnippetKey
    )

    try {
        if (-not (Test-Path $DataPath)) {
            New-Item -Path $DataPath -ItemType Directory -Force | Out-Null
        }

        $state = Get-DFCAState -DataPath $DataPath
        $now   = [DateTime]::UtcNow.ToString('o')

        if ($state.ContainsKey($SnippetKey) -and $state[$SnippetKey] -is [hashtable]) {
            $state[$SnippetKey]['count']     = ([int]$state[$SnippetKey]['count']) + 1
            $state[$SnippetKey]['last_used'] = $now
        }
        else {
            $state[$SnippetKey] = @{
                count     = 1
                last_used = $now
            }
        }

        $stateFile = Join-Path $DataPath 'state.json'
        $tmpFile   = "$stateFile.tmp"
        $json      = ConvertTo-Json -InputObject $state -Depth 4
        Set-Content -Path $tmpFile -Value $json -Encoding utf8 -ErrorAction Stop
        Move-Item -Path $tmpFile -Destination $stateFile -Force -ErrorAction Stop
    }
    catch {
        Write-Verbose "[DFCA] Could not update state.json: $_"
    }
}

function Get-DFCAFrecencySortedSnippets {
    <#
    .SYNOPSIS
        Orders snippets by frecency (frequency + recency decay), preserving original order for ties.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [PSCustomObject[]]$Snippets,

        [Parameter(Mandatory)]
        [string]$DataPath
    )

    if ($Snippets.Count -le 1) {
        return $Snippets
    }

    $state = Get-DFCAState -DataPath $DataPath
    if ($state.Count -eq 0) {
        return $Snippets
    }

    $nowUtc = [DateTime]::UtcNow
    $scored = for ($i = 0; $i -lt $Snippets.Count; $i++) {
        $s   = $Snippets[$i]
        $key = Get-DFCASnippetKey -Snippet $s
        $score = 0.0

        if ($state.ContainsKey($key) -and $state[$key] -is [System.Collections.IDictionary]) {
            $count = [double]($state[$key]['count'])
            $days  = 0.0
            try {
                $rawLast = $state[$key]['last_used']
                $last = if ($rawLast -is [DateTime]) {
                    $rawLast.ToUniversalTime()
                }
                else {
                    [DateTime]::Parse([string]$rawLast, [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::AdjustToUniversal)
                }
                $days = [Math]::Max(0.0, ($nowUtc - $last).TotalDays)
            }
            catch {
                $days = 30.0
            }
            # Frecency score: frequency weighted by half-life-like recency decay (7-day window)
            $score = $count * (1.0 / (1.0 + ($days / 7.0)))
        }

        [PSCustomObject]@{
            Score   = $score
            Index   = $i
            Snippet = $s
        }
    }

    $sorted = $scored | Sort-Object -Property @{ Expression = 'Score'; Descending = $true }, @{ Expression = 'Index'; Ascending = $true }
    return @($sorted | ForEach-Object { $_.Snippet })
}

Export-ModuleMember -Function @(
    'Get-DFCASnippetKey'
    'Get-DFCAState'
    'Update-DFCASnippetUsage'
    'Get-DFCAFrecencySortedSnippets'
)

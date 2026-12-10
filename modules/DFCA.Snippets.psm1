<#
.SYNOPSIS
    DFCA Snippets module — CRUD, history capture, and import/export operations.
.DESCRIPTION
    Provides atomic YAML & encrypted vault persistence for saving, listing,
    removing, importing, and exporting DFCA snippets.
#>

$script:YamlHeader = @"
# ╔══════════════════════════════════════════════════════════════╗
# ║  DFCA — Don't Forget Commands Again (v2)                     ║
# ║  Add your commands below following this structure            ║
# ╚══════════════════════════════════════════════════════════════╝
"@

# ── Internal Helpers ──────────────────────────────────────────

function Read-DFCAYamlItems {
    param([string]$YamlFile)

    if (-not (Test-Path $YamlFile)) {
        return @()
    }
    $raw = Get-Content -Path $YamlFile -Raw -ErrorAction Stop
    if ([string]::IsNullOrWhiteSpace($raw)) {
        return @()
    }
    $parsed = ConvertFrom-Yaml -Yaml $raw -ErrorAction Stop
    $items = [System.Collections.Generic.List[object]]::new()
    if ($null -ne $parsed) {
        if ($parsed -is [System.Collections.IDictionary]) {
            $items.Add($parsed)
        }
        else {
            foreach ($entry in $parsed) {
                if ($null -ne $entry) { $items.Add($entry) }
            }
        }
    }
    return $items.ToArray()
}

# ── Save ──────────────────────────────────────────────────────

function Save-DFCASnippet {
    <#
    .SYNOPSIS
        Saves a new snippet atomically to a YAML pack or the DPAPI encrypted vault.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][string]$DataPath,
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][string]$Command,
        [string]$Category = 'general',
        [string]$Tags = '',
        [string]$Description = '',
        [string]$SourceFile = 'snippets.yaml',
        [switch]$Vault,
        [switch]$Force
    )

    if (-not (Test-Path $DataPath)) {
        New-Item -Path $DataPath -ItemType Directory -Force | Out-Null
    }

    # Secret detection warning (unless already targeting vault or -Force)
    if (-not $Vault -and -not $Force -and (Get-Command Test-DFCAContainsSecret -ErrorAction SilentlyContinue)) {
        $secretMatches = @(Test-DFCAContainsSecret -Text $Command)
        if ($secretMatches.Count -gt 0) {
            Write-Host ""
            Write-Host "  ⚠  Potential hardcoded secret detected: $($secretMatches -join ', ')" -ForegroundColor Yellow
            Write-Host "     Tip: Use {{secret:variable_name}} placeholders instead of literal secrets." -ForegroundColor DarkGray
            Write-Host ""
            Write-Host "  Choose: [V] Save to encrypted vault  [y] Save in plaintext anyway  [N] Cancel: " -NoNewline -ForegroundColor Cyan
            $choice = Read-Host
            if ($choice -match '^(?i)v$') {
                $Vault = $true
            }
            elseif ($choice -notmatch '^(?i)y(es)?$') {
                Write-Host "  Cancelled." -ForegroundColor DarkGray
                return $false
            }
        }
    }

    $tagItems = if ([string]::IsNullOrWhiteSpace($Tags)) {
        @()
    }
    else {
        @($Tags -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne '' })
    }

    $finalDesc = if ([string]::IsNullOrWhiteSpace($Description)) { $Name } else { $Description }
    $newItem = [ordered]@{
        category    = $Category.Trim().ToLower()
        name        = $Name.Trim()
        command     = $Command
        description = $finalDesc
        tags        = $tagItems
    }

    if ($Vault) {
        $existing = @(Unprotect-DFCAVault -DataPath $DataPath)
        if ($existing | Where-Object { [string]$_['name'] -ieq $newItem['name'] }) {
            Write-Host ""
            Write-Host "  ⚠  A vault snippet named '$($newItem['name'])' already exists!" -ForegroundColor Yellow
            Write-Host "     Use a different name or remove the existing one first." -ForegroundColor DarkGray
            Write-Host ""
            return $false
        }

        $updated = @($existing) + @($newItem)
        $null = Protect-DFCAVault -DataPath $DataPath -Items $updated
        $targetLabel = 'secrets.yaml.enc (🔒 Vault)'
    }
    else {
        $yamlFile = Join-Path $DataPath $SourceFile
        $existing = @(Read-DFCAYamlItems -YamlFile $yamlFile)
        if ($existing | Where-Object { [string]$_['name'] -ieq $newItem['name'] }) {
            Write-Host ""
            Write-Host "  ⚠  A snippet named '$($newItem['name'])' already exists in $SourceFile!" -ForegroundColor Yellow
            Write-Host "     Use a different name or remove the existing one first." -ForegroundColor DarkGray
            Write-Host ""
            return $false
        }

        $updated = @($existing) + @($newItem)
        $null = Write-DFCAYamlAtomic -Path $yamlFile -Items $updated -Header $script:YamlHeader
        $targetLabel = $SourceFile
    }

    Write-Host ""
    Write-Host "  ╔══════════════════════════════════════╗" -ForegroundColor Green
    Write-Host "  ║     ✅ Snippet saved!                ║" -ForegroundColor Green
    Write-Host "  ╚══════════════════════════════════════╝" -ForegroundColor Green
    Write-Host ""
    Write-Host "  Name     : " -NoNewline -ForegroundColor DarkGray
    Write-Host "$($newItem['name'])" -ForegroundColor Cyan
    Write-Host "  Category : " -NoNewline -ForegroundColor DarkGray
    Write-Host "$($newItem['category'])" -ForegroundColor Yellow
    Write-Host "  Storage  : " -NoNewline -ForegroundColor DarkGray
    Write-Host "$targetLabel" -ForegroundColor Magenta
    Write-Host "  Command  : " -NoNewline -ForegroundColor DarkGray
    Write-Host "$(if ($Vault) { '•••••••• (stored in encrypted vault)' } else { $Command })" -ForegroundColor White
    Write-Host "  Tags     : " -NoNewline -ForegroundColor DarkGray
    Write-Host "[$($tagItems -join ', ')]" -ForegroundColor DarkCyan
    Write-Host ""

    return $true
}

# ── Interactive Save ──────────────────────────────────────────

function Invoke-DFCAInteractiveSave {
    <#
    .SYNOPSIS
        Prompts the user for each snippet field interactively.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$DataPath,
        [string]$DefaultCommand = '',
        [string]$SourceFile = 'snippets.yaml',
        [switch]$Vault
    )

    Write-Host ""
    Write-Host "  ╔══════════════════════════════════════╗" -ForegroundColor DarkCyan
    Write-Host "  ║      Save a New Command              ║" -ForegroundColor DarkCyan
    Write-Host "  ╚══════════════════════════════════════╝" -ForegroundColor DarkCyan
    Write-Host ""

    # Command
    if (-not [string]::IsNullOrWhiteSpace($DefaultCommand)) {
        Write-Host "  ▸ Command " -NoNewline -ForegroundColor Yellow
        Write-Host "[Enter to use: $DefaultCommand]: " -NoNewline -ForegroundColor DarkGray
        $cmd = Read-Host
        if ([string]::IsNullOrWhiteSpace($cmd)) { $cmd = $DefaultCommand }
    }
    else {
        Write-Host "  ▸ Command " -NoNewline -ForegroundColor Yellow
        Write-Host "(required): " -NoNewline -ForegroundColor DarkGray
        $cmd = Read-Host
    }

    if ([string]::IsNullOrWhiteSpace($cmd)) {
        Write-Host "  ❌ Command is required. Aborting." -ForegroundColor Red
        return $false
    }

    # Name
    Write-Host "  ▸ Name " -NoNewline -ForegroundColor Yellow
    Write-Host "(required): " -NoNewline -ForegroundColor DarkGray
    $name = Read-Host
    if ([string]::IsNullOrWhiteSpace($name)) {
        Write-Host "  ❌ Name is required. Aborting." -ForegroundColor Red
        return $false
    }

    # Optional fields
    Write-Host "  ▸ Category " -NoNewline -ForegroundColor Yellow
    Write-Host "(default: general): " -NoNewline -ForegroundColor DarkGray
    $cat = Read-Host
    if ([string]::IsNullOrWhiteSpace($cat)) { $cat = 'general' }

    Write-Host "  ▸ Tags " -NoNewline -ForegroundColor Yellow
    Write-Host "(comma-separated): " -NoNewline -ForegroundColor DarkGray
    $tags = Read-Host

    Write-Host "  ▸ Description " -NoNewline -ForegroundColor Yellow
    Write-Host "(optional): " -NoNewline -ForegroundColor DarkGray
    $desc = Read-Host

    return Save-DFCASnippet -DataPath $DataPath -Name $name -Command $cmd -Category $cat -Tags $tags -Description $desc -SourceFile $SourceFile -Vault:$Vault
}

# ── Save Last Command Helper ──────────────────────────────────

function Get-DFCALastHistoryCommand {
    <#
    .SYNOPSIS
        Retrieves the most recent non-dfca command from PSReadLine history or session history.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()

    # Prefer PSReadLine persistent history file (works across pwsh child invocations)
    try {
        $histPath = $null
        if (Get-Command Get-PSReadLineOption -ErrorAction SilentlyContinue) {
            $histPath = (Get-PSReadLineOption).HistorySavePath
        }
        elseif ($IsWindows -or ($PSVersionTable.PSEdition -eq 'Desktop')) {
            $histPath = Join-Path $env:APPDATA 'Microsoft\Windows\PowerShell\PSReadLine\ConsoleHost_history.txt'
        }
        else {
            $histPath = Join-Path $HOME '.local/share/powershell/PSReadLine/ConsoleHost_history.txt'
        }

        if ($histPath -and (Test-Path $histPath)) {
            $recent = Get-Content -Path $histPath -Tail 25 -ErrorAction SilentlyContinue
            for ($i = $recent.Count - 1; $i -ge 0; $i--) {
                $line = $recent[$i].Trim()
                if ($line -and $line -notmatch '^(?i)dfca(\s|$)') {
                    return $line
                }
            }
        }
    }
    catch {
        Write-Verbose "[DFCA] Could not read PSReadLine history: $_"
    }

    # Fallback to current session history
    $sessionHist = Get-History -Count 10 -ErrorAction SilentlyContinue | Sort-Object Id -Descending
    foreach ($entry in $sessionHist) {
        $line = $entry.CommandLine.Trim()
        if ($line -and $line -notmatch '^(?i)dfca(\s|$)') {
            return $line
        }
    }

    return ''
}

# ── List ──────────────────────────────────────────────────────

function Show-DFCASnippetList {
    <#
    .SYNOPSIS
        Prints all snippets in a formatted, color-coded list.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][PSCustomObject[]]$Snippets
    )

    Write-Host ""
    Write-Host "  ╔══════════════════════════════════════╗" -ForegroundColor DarkCyan
    Write-Host "  ║      DFCA — Snippet Library          ║" -ForegroundColor DarkCyan
    Write-Host "  ╚══════════════════════════════════════╝" -ForegroundColor DarkCyan
    Write-Host ""

    $sources = @($Snippets | Select-Object -ExpandProperty Source -Unique)
    $showSource = $sources.Count -gt 1

    $idx = 1
    foreach ($s in $Snippets) {
        $num = "$idx".PadLeft(3)
        Write-Host "  $num. " -NoNewline -ForegroundColor DarkGray
        Write-Host "[$($s.Category)] " -NoNewline -ForegroundColor Yellow
        if ($s.IsSecret) {
            Write-Host "🔒 " -NoNewline -ForegroundColor Magenta
        }
        Write-Host "$($s.Name)" -NoNewline -ForegroundColor Cyan
        if ($showSource) {
            Write-Host " ($($s.Source))" -ForegroundColor DarkGray
        }
        else {
            Write-Host ""
        }

        Write-Host "       $($s.Command)" -ForegroundColor White
        if ($s.Description -and $s.Description -ne $s.Name) {
            Write-Host "       $($s.Description)" -ForegroundColor DarkGray
        }
        if ($s.Tags -and $s.Tags -ne '') {
            Write-Host "       Tags: $($s.Tags)" -ForegroundColor DarkCyan
        }
        Write-Host ""
        $idx++
    }

    Write-Host "  Total: $($Snippets.Count) snippet(s)" -ForegroundColor DarkGray
    Write-Host ""
}

# ── Remove ────────────────────────────────────────────────────

function Remove-DFCASnippet {
    <#
    .SYNOPSIS
        Removes a snippet by name from its YAML file or the encrypted vault atomically.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][string]$DataPath,
        [Parameter(Mandatory)][string]$Name,
        [string]$SourceFile = 'snippets.yaml',
        [switch]$Vault
    )

    if ($Vault -or $SourceFile -eq 'secrets.yaml.enc') {
        $parsed = @(Unprotect-DFCAVault -DataPath $DataPath)
        $filtered = @($parsed | Where-Object { [string]$_['name'] -ne $Name })
        if ($filtered.Count -eq $parsed.Count) {
            Write-Host "  ⚠  No vault snippet named '$Name' found." -ForegroundColor Yellow
            return $false
        }

        $null = Protect-DFCAVault -DataPath $DataPath -Items $filtered
        Write-Host ""
        Write-Host "  ✅ Removed vault snippet: '$Name'" -ForegroundColor Green
        Write-Host "  Remaining in vault: $($filtered.Count) snippet(s)" -ForegroundColor DarkGray
        Write-Host ""
        return $true
    }

    $yamlFile = Join-Path $DataPath $SourceFile
    if (-not (Test-Path $yamlFile)) {
        Write-Host "  ❌ Snippets file not found: $yamlFile" -ForegroundColor Red
        return $false
    }

    $parsed   = @(Read-DFCAYamlItems -YamlFile $yamlFile)
    $filtered = @($parsed | Where-Object { [string]$_['name'] -ne $Name })

    if ($filtered.Count -eq $parsed.Count) {
        Write-Host "  ⚠  No snippet named '$Name' found in $SourceFile." -ForegroundColor Yellow
        return $false
    }

    $null = Write-DFCAYamlAtomic -Path $yamlFile -Items $filtered -Header $script:YamlHeader

    Write-Host ""
    Write-Host "  ✅ Removed snippet: '$Name' (from $SourceFile)" -ForegroundColor Green
    Write-Host "  Remaining: $($filtered.Count) snippet(s)" -ForegroundColor DarkGray
    Write-Host ""

    return $true
}

# ── Import / Export ───────────────────────────────────────────

function Import-DFCASnippets {
    <#
    .SYNOPSIS
        Validates, secret-scans, and imports snippets from an external YAML file.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [Parameter(Mandatory)][string]$DataPath,
        [Parameter(Mandatory)][string]$ImportPath,
        [string]$TargetFile = 'snippets.yaml',
        [switch]$Force
    )

    if (-not (Test-Path $ImportPath)) {
        Write-Host "  ❌ Import file not found: $ImportPath" -ForegroundColor Red
        return 0
    }

    try {
        $incoming = @(Read-DFCAYamlItems -YamlFile $ImportPath)
    }
    catch {
        Write-Host "  ❌ Invalid YAML in '$ImportPath': $_" -ForegroundColor Red
        return 0
    }

    if ($incoming.Count -eq 0) {
        Write-Host "  ⚠  No snippets found in '$ImportPath'." -ForegroundColor Yellow
        return 0
    }

    # Scan incoming snippets for hardcoded secrets
    if (-not $Force -and (Get-Command Test-DFCAContainsSecret -ErrorAction SilentlyContinue)) {
        $flagged = @()
        foreach ($item in $incoming) {
            $hits = @(Test-DFCAContainsSecret -Text ([string]$item['command']))
            if ($hits.Count -gt 0) {
                $flagged += "$($item['name']) ($($hits -join ', '))"
            }
        }
        if ($flagged.Count -gt 0) {
            Write-Host "  ⚠  Potential secrets detected in import file:" -ForegroundColor Yellow
            foreach ($f in $flagged) { Write-Host "     • $f" -ForegroundColor Yellow }
            Write-Host "  Continue importing anyway? [y/N]: " -NoNewline -ForegroundColor Cyan
            $ans = Read-Host
            if ($ans -notmatch '^(?i)y(es)?$') {
                Write-Host "  Import cancelled." -ForegroundColor DarkGray
                return 0
            }
        }
    }

    $destPath = Join-Path $DataPath $TargetFile
    $existing = @(Read-DFCAYamlItems -YamlFile $destPath)
    $existingNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($e in $existing) { [void]$existingNames.Add([string]$e['name']) }

    $added = [System.Collections.Generic.List[object]]::new()
    $skipped = 0
    foreach ($item in $incoming) {
        $nm  = ([string]$item['name']).Trim()
        $cmd = [string]$item['command']
        if ([string]::IsNullOrWhiteSpace($nm) -or [string]::IsNullOrWhiteSpace($cmd)) {
            $skipped++
            continue
        }
        if ($existingNames.Contains($nm)) {
            $skipped++
            continue
        }
        [void]$existingNames.Add($nm)
        $added.Add($item)
    }

    if ($added.Count -gt 0) {
        $merged = @($existing) + @($added.ToArray())
        $null = Write-DFCAYamlAtomic -Path $destPath -Items $merged -Header $script:YamlHeader
    }

    Write-Host "  ✅ Imported $($added.Count) snippet(s) into $TargetFile (skipped $skipped duplicate/invalid)." -ForegroundColor Green
    return $added.Count
}

function Export-DFCASnippets {
    <#
    .SYNOPSIS
        Exports non-vault snippets to a clean, shareable YAML file.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [Parameter(Mandatory)][string]$DataPath,
        [Parameter(Mandatory)][string]$ExportPath
    )

    $snippets = @(Get-DFCASnippets -DataPath $DataPath -IncludeVault $false)
    if ($snippets.Count -eq 0) {
        Write-Host "  ⚠  No non-vault snippets to export." -ForegroundColor Yellow
        return 0
    }

    $items = foreach ($s in $snippets) {
        [ordered]@{
            category    = $s.Category
            name        = $s.Name
            command     = $s.Command
            description = $s.Description
            tags        = $s.TagsList
        }
    }

    $null = Write-DFCAYamlAtomic -Path $ExportPath -Items @($items) -Header $script:YamlHeader
    Write-Host "  ✅ Exported $($snippets.Count) non-vault snippet(s) to: $ExportPath" -ForegroundColor Green
    return $snippets.Count
}

# ── Module Export ─────────────────────────────────────────────
Export-ModuleMember -Function @(
    'Save-DFCASnippet'
    'Invoke-DFCAInteractiveSave'
    'Get-DFCALastHistoryCommand'
    'Show-DFCASnippetList'
    'Remove-DFCASnippet'
    'Import-DFCASnippets'
    'Export-DFCASnippets'
)

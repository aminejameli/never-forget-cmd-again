<#
.SYNOPSIS
    DFCA UI module — safe fzf integration, smart/secret placeholders, and cross-platform clipboard.
#>

$script:Separator = [char]0x2502  # │

# ── fzf Selector ──────────────────────────────────────────────

function Invoke-DFCASelector {
    <#
    .SYNOPSIS
        Presents snippets in fzf with a safe index-based preview, searchable tags,
        and action keybindings.
    .OUTPUTS
        [PSCustomObject] @{ Action = 'copy'|'exec'|'edit'|'delete'|'new'; Snippet = <snippet> }
        or $null if cancelled.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [PSCustomObject[]]$Snippets,

        [string]$InitialQuery = '',

        [switch]$SelectOnly
    )

    if ($Snippets.Count -eq 0) {
        Write-Warning "[DFCA] No snippets to display."
        return $null
    }

    $esc   = [char]27
    $dim   = "$esc[90m"
    $reset = "$esc[0m"
    $sep   = $script:Separator

    # Build display lines: "IDX\t[Category] Name │ Command  #tags"
    $lines = [System.Collections.Generic.List[string]]::new()
    for ($i = 0; $i -lt $Snippets.Count; $i++) {
        $s = $Snippets[$i]
        $lock = if ($s.IsSecret) { '🔒 ' } else { '' }
        $tagPart = if (-not [string]::IsNullOrWhiteSpace($s.Tags)) { "  ${dim}#$($s.Tags)${reset}" } else { '' }
        # Strip any embedded newlines from single-line fzf display
        $cmdOneLine = ($s.Command -replace '[\r\n]+', ' ')
        $line = "$i`t[$($s.Category)] ${lock}$($s.Name) $sep $cmdOneLine$tagPart"
        $lines.Add($line)
    }

    # Write JSON snapshot for the static preview script (never pass raw commands on CLI)
    $snapshotPath = Join-Path ([System.IO.Path]::GetTempPath()) "dfca-snap-$([guid]::NewGuid().ToString('N')).json"
    $previewScript = Join-Path $PSScriptRoot 'DFCA.Preview.ps1'

    try {
        $json = ConvertTo-Json -InputObject @($Snippets) -Depth 4 -Compress
        Set-Content -Path $snapshotPath -Value $json -Encoding utf8 -ErrorAction Stop

        $previewCmd = "pwsh -NoProfile -File `"$previewScript`" -Index {1} -SnapshotPath `"$snapshotPath`""

        $fzfArgs = [System.Collections.Generic.List[string]]::new()
        $fzfArgs.Add('--ansi')
        $fzfArgs.Add('--height=80%')
        $fzfArgs.Add('--layout=reverse')
        $fzfArgs.Add('--border=rounded')
        $fzfArgs.Add("--delimiter=`t")
        $fzfArgs.Add('--with-nth=2..')
        $fzfArgs.Add('--prompt=🔍 DFCA > ')
        $fzfArgs.Add('--header-first')
        $fzfArgs.Add("--preview=$previewCmd")
        $fzfArgs.Add('--preview-window=right:50%:wrap:border-left')
        $fzfArgs.Add('--color=fg:#c0caf5,bg:#1a1b26,hl:#7aa2f7,fg+:#c0caf5,bg+:#292e42,hl+:#7dcfff,info:#7aa2f7,prompt:#f7768e,pointer:#ff9e64,marker:#9ece6a,spinner:#bb9af7,header:#565f89,border:#3b4261')

        if (-not [string]::IsNullOrWhiteSpace($InitialQuery)) {
            $fzfArgs.Add("--query=$InitialQuery")
        }

        if ($SelectOnly) {
            $fzfArgs.Add("--header=  ↑↓ Navigate  $sep  Enter Select  $sep  Esc Cancel")
        }
        else {
            $fzfArgs.Add('--expect=ctrl-x,ctrl-e,ctrl-d,ctrl-n')
            $fzfArgs.Add("--header=  Enter Copy $sep ^X Exec $sep ^E Edit $sep ^D Del $sep ^N New $sep Esc Quit")
        }

        $rawOutput = @($lines | & fzf @fzfArgs)

        if ($rawOutput.Count -eq 0) {
            return $null
        }

        if ($SelectOnly) {
            $selectedLine = $rawOutput[0]
            if ([string]::IsNullOrWhiteSpace($selectedLine)) { return $null }
            $idx = ($selectedLine -split "`t")[0].Trim()
            if ($idx -match '^\d+$') {
                return [PSCustomObject]@{
                    Action  = 'select'
                    Snippet = $Snippets[[int]$idx]
                }
            }
            return $null
        }

        # With --expect: line 0 is key pressed ('' for Enter), line 1 is selected item
        $keyPressed   = $rawOutput[0].Trim().ToLower()
        $selectedLine = if ($rawOutput.Count -gt 1) { $rawOutput[1] } else { '' }

        $action = switch ($keyPressed) {
            'ctrl-x' { 'exec' }
            'ctrl-e' { 'edit' }
            'ctrl-d' { 'delete' }
            'ctrl-n' { 'new' }
            default  { 'copy' }
        }

        if ($action -eq 'new') {
            return [PSCustomObject]@{
                Action  = 'new'
                Snippet = $null
            }
        }

        if ([string]::IsNullOrWhiteSpace($selectedLine)) {
            return $null
        }

        $idx = ($selectedLine -split "`t")[0].Trim()
        if ($idx -match '^\d+$') {
            return [PSCustomObject]@{
                Action  = $action
                Snippet = $Snippets[[int]$idx]
            }
        }

        Write-Warning "[DFCA] Could not parse selection: '$selectedLine'"
        return $null
    }
    catch {
        Write-Error "[DFCA] fzf encountered an error: $_"
        return $null
    }
    finally {
        if (Test-Path $snapshotPath) {
            Remove-Item -Path $snapshotPath -Force -ErrorAction SilentlyContinue
        }
    }
}

# ── Smart & Secret-Aware Placeholders ─────────────────────────

function ConvertFrom-DFCAPlaceholderToken {
    <#
    .SYNOPSIS
        Parses a placeholder token inner string into Name, Default, Choices, and IsSecret.
    .EXAMPLE
        ConvertFrom-DFCAPlaceholderToken -Inner 'port:8080'
        ConvertFrom-DFCAPlaceholderToken -Inner 'env|dev,staging,prod'
        ConvertFrom-DFCAPlaceholderToken -Inner 'secret:api_token'
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Inner
    )

    $work     = $Inner.Trim()
    $isSecret = $false
    $default  = $null
    $choices  = @()

    if ($work -match '^(?i)secret:(.+)$') {
        $isSecret = $true
        $work = $Matches[1].Trim()
    }

    if ($work -match '^([^|:]+)\|(.+)$') {
        $name    = $Matches[1].Trim()
        $choices = @($Matches[2] -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne '' })
    }
    elseif ($work -match '^([^:]+):(.*)$') {
        $name    = $Matches[1].Trim()
        $default = $Matches[2]
    }
    else {
        $name = $work
    }

    if (-not $isSecret -and $name -match '(?i)(password|passwd|secret|token|api_?key|private_?key)') {
        $isSecret = $true
    }

    return [PSCustomObject]@{
        Raw      = "{{$Inner}}"
        Name     = $name
        Default  = $default
        Choices  = $choices
        IsSecret = $isSecret
    }
}

function Resolve-DFCAPlaceholders {
    <#
    .SYNOPSIS
        Finds all {{placeholder}} tokens in a command, prompts the user (supporting defaults,
        choices, and masked secret inputs), and returns resolved + masked command strings.
    .OUTPUTS
        [PSCustomObject] @{ Command = <string>; MaskedCommand = <string>; HasSecrets = <bool> }
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Command,

        [hashtable]$Values = @{},

        [switch]$Quiet
    )

    $pattern = '\{\{([^{}]+)\}\}'
    $matches = [regex]::Matches($Command, $pattern)

    if ($matches.Count -eq 0) {
        return [PSCustomObject]@{
            Command       = $Command
            MaskedCommand = $Command
            HasSecrets    = $false
        }
    }

    # Deduplicate tokens while preserving order
    $seen   = [System.Collections.Generic.HashSet[string]]::new()
    $tokens = [System.Collections.Generic.List[PSCustomObject]]::new()

    foreach ($m in $matches) {
        $rawToken = $m.Value
        if ($seen.Add($rawToken)) {
            $tokens.Add((ConvertFrom-DFCAPlaceholderToken -Inner $m.Groups[1].Value))
        }
    }

    if (-not $Quiet -and $Values.Count -eq 0) {
        Write-Host ""
        Write-Host "  ╔══════════════════════════════════════╗" -ForegroundColor DarkCyan
        Write-Host "  ║      Fill in the placeholders        ║" -ForegroundColor DarkCyan
        Write-Host "  ╚══════════════════════════════════════╝" -ForegroundColor DarkCyan
        Write-Host ""
    }

    $resolved   = $Command
    $masked     = $Command
    $hasSecrets = $false

    foreach ($tok in $tokens) {
        $val = $null

        if ($Values.ContainsKey($tok.Name)) {
            $val = [string]$Values[$tok.Name]
        }
        elseif ($Values.ContainsKey($tok.Raw)) {
            $val = [string]$Values[$tok.Raw]
        }
        elseif ($tok.IsSecret) {
            Write-Host "  🔒 $($tok.Name) (secret): " -NoNewline -ForegroundColor Magenta
            $secStr = Read-Host -AsSecureString
            $val = [System.Net.NetworkCredential]::new('', $secStr).Password
            if ($secStr) { $secStr.Dispose() }
        }
        elseif ($tok.Choices.Count -gt 0) {
            $choiceLabels = for ($c = 0; $c -lt $tok.Choices.Count; $c++) {
                "[$($c + 1)] $($tok.Choices[$c])"
            }
            Write-Host "  ▸ $($tok.Name) " -NoNewline -ForegroundColor Yellow
            Write-Host "($($choiceLabels -join '  ')) [1]: " -NoNewline -ForegroundColor DarkGray
            $inputVal = Read-Host
            if ([string]::IsNullOrWhiteSpace($inputVal)) {
                $val = $tok.Choices[0]
            }
            elseif ($inputVal -match '^\d+$' -and [int]$inputVal -ge 1 -and [int]$inputVal -le $tok.Choices.Count) {
                $val = $tok.Choices[[int]$inputVal - 1]
            }
            else {
                $val = $inputVal
            }
        }
        elseif ($null -ne $tok.Default) {
            Write-Host "  ▸ $($tok.Name) " -NoNewline -ForegroundColor Yellow
            Write-Host "(default: $($tok.Default)): " -NoNewline -ForegroundColor DarkGray
            $inputVal = Read-Host
            $val = if ([string]::IsNullOrWhiteSpace($inputVal)) { $tok.Default } else { $inputVal }
        }
        else {
            Write-Host "  ▸ $($tok.Name): " -NoNewline -ForegroundColor Yellow
            $val = Read-Host
        }

        if ($tok.IsSecret) {
            $hasSecrets = $true
        }

        if ([string]::IsNullOrEmpty($val)) {
            if (-not $Quiet) {
                Write-Warning "  ⚠ Empty value for $($tok.Raw), keeping placeholder."
            }
        }
        else {
            # Literal string replacement — prevents '$' in $val from being treated as regex group
            $resolved = $resolved.Replace($tok.Raw, $val)
            $maskVal  = if ($tok.IsSecret) { '********' } else { $val }
            $masked   = $masked.Replace($tok.Raw, $maskVal)
        }
    }

    return [PSCustomObject]@{
        Command       = $resolved
        MaskedCommand = $masked
        HasSecrets    = $hasSecrets
    }
}

# ── Cross-Platform Clipboard ──────────────────────────────────

function Copy-DFCAToClipboard {
    <#
    .SYNOPSIS
        Copies the resolved command to the system clipboard, displays a masked or plain confirmation,
        and optionally schedules a clipboard auto-clear timer for secrets.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Command,

        [string]$DisplayCommand = '',

        [int]$AutoClearSeconds = 0,

        [switch]$Quiet
    )

    $shown = if (-not [string]::IsNullOrEmpty($DisplayCommand)) { $DisplayCommand } else { $Command }
    $copied = $false

    try {
        if ($IsWindows -or ($PSVersionTable.PSEdition -eq 'Desktop') -or (Get-Command Set-Clipboard -ErrorAction SilentlyContinue)) {
            Set-Clipboard -Value $Command -ErrorAction Stop
            $copied = $true
        }
        elseif ($IsMacOS -and (Get-Command pbcopy -ErrorAction SilentlyContinue)) {
            $Command | & pbcopy
            $copied = $true
        }
        elseif (Get-Command wl-copy -ErrorAction SilentlyContinue) {
            $Command | & wl-copy
            $copied = $true
        }
        elseif (Get-Command xclip -ErrorAction SilentlyContinue) {
            $Command | & xclip -selection clipboard
            $copied = $true
        }
        elseif (Get-Command xsel -ErrorAction SilentlyContinue) {
            $Command | & xsel --clipboard --input
            $copied = $true
        }
    }
    catch {
        Write-Warning "[DFCA] Could not copy to clipboard: $_"
    }

    if ($copied -and $AutoClearSeconds -gt 0 -and (Get-Command Start-DFCAClipboardClearTimer -ErrorAction SilentlyContinue)) {
        Start-DFCAClipboardClearTimer -ExpectedValue $Command -DelaySeconds $AutoClearSeconds
    }

    if ($Quiet) { return }

    if ($copied) {
        Write-Host ""
        Write-Host "  ✅ Copied to clipboard!" -ForegroundColor Green
        Write-Host "  $shown" -ForegroundColor White
        if ($AutoClearSeconds -gt 0) {
            Write-Host "  🔒 Secret detected — clipboard will auto-clear in ${AutoClearSeconds}s." -ForegroundColor Magenta
        }
        Write-Host ""
    }
    else {
        Write-Host ""
        Write-Host "  ── Your command ─────────────────────" -ForegroundColor DarkCyan
        Write-Host "  $shown" -ForegroundColor White
        Write-Host ""
    }
}

# ── Module Export ─────────────────────────────────────────────
Export-ModuleMember -Function @(
    'Invoke-DFCASelector'
    'ConvertFrom-DFCAPlaceholderToken'
    'Resolve-DFCAPlaceholders'
    'Copy-DFCAToClipboard'
)

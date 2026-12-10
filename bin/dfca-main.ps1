#!/usr/bin/env pwsh
<#
.SYNOPSIS
    DFCA v2.0.0 — Don't Forget Commands Again (Main Entry Point)
.DESCRIPTION
    A local-first, security-hardened CLI tool to search, save, and inject complex commands.
#>

param(
    [Alias('h')][switch]$Help,
    [Alias('v')][switch]$Version,
    [Alias('q')][switch]$Quiet,
    [switch]$Save,
    [switch]$SaveLast,
    [switch]$List,
    [switch]$Remove,
    [switch]$Edit,
    [switch]$Exec,
    [switch]$Print,
    [switch]$Vault,
    [switch]$NoVault,
    [switch]$InitShell,
    [switch]$Force,
    [Alias('c')][string]$Command,
    [Alias('n')][string]$Name,
    [Alias('cat')][string]$Category,
    [Alias('t')][string]$Tags,
    [Alias('d')][string]$Description,
    [Alias('pack')][string]$File = 'snippets.yaml',
    [string]$Import,
    [string]$Export,
    [Parameter(Position = 0)][string]$Query = ''
)

Set-StrictMode -Off
$ErrorActionPreference = 'Stop'

$script:DFCAVersion = '2.0.0'

# ── Resolve Paths ─────────────────────────────────────────────
$scriptRoot  = Split-Path -Parent $PSScriptRoot
$modulesPath = Join-Path $scriptRoot 'modules'
$dataPath    = Join-Path $scriptRoot 'data'

# ── Banner & Help ─────────────────────────────────────────────
function Show-DFCABanner {
    Write-Host ""
    Write-Host "  ╔══════════════════════════════════════════════════╗" -ForegroundColor DarkCyan
    Write-Host "  ║   ██████╗ ███████╗ ██████╗ █████╗      v$($script:DFCAVersion)   ║" -ForegroundColor Cyan
    Write-Host "  ║   ██╔══██╗██╔════╝██╔════╝██╔══██╗               ║" -ForegroundColor Cyan
    Write-Host "  ║   ██║  ██║█████╗  ██║     ███████║               ║" -ForegroundColor Cyan
    Write-Host "  ║   ██║  ██║██╔══╝  ██║     ██╔══██║               ║" -ForegroundColor Cyan
    Write-Host "  ║   ██████╔╝██║     ╚██████╗██║  ██║               ║" -ForegroundColor Cyan
    Write-Host "  ║   ╚═════╝ ╚═╝      ╚═════╝╚═╝  ╚═╝               ║" -ForegroundColor Cyan
    Write-Host "  ║   Don't Forget Commands Again · By Amine Jameli  ║" -ForegroundColor DarkGray
    Write-Host "  ╚══════════════════════════════════════════════════╝" -ForegroundColor DarkCyan
    Write-Host ""
}

function Show-DFCAHelp {
    Show-DFCABanner
    Write-Host "  USAGE:" -ForegroundColor Yellow
    Write-Host "    dfca [query] [options]" -ForegroundColor White
    Write-Host ""
    Write-Host "  ACTIONS:" -ForegroundColor Yellow
    Write-Host "    dfca [query]              Fuzzy-search snippets (tags, name, category, command)" -ForegroundColor White
    Write-Host "    dfca --save               Interactive save (or inline with -c -n [-cat -t -d])" -ForegroundColor White
    Write-Host "    dfca --save-last          Save the previous command from your shell history" -ForegroundColor White
    Write-Host "    dfca --list               List all saved snippets (filter with -cat <name>)" -ForegroundColor White
    Write-Host "    dfca --remove             Select and remove a snippet" -ForegroundColor White
    Write-Host "    dfca --edit               Open snippet file in your editor" -ForegroundColor White
    Write-Host "    dfca --import <file>      Validate, secret-scan, and import a YAML pack" -ForegroundColor White
    Write-Host "    dfca --export <file>      Export non-vault snippets to a YAML file" -ForegroundColor White
    Write-Host "    dfca --init-shell         Install opt-in Ctrl+G PSReadLine prompt injection" -ForegroundColor White
    Write-Host "    dfca --version | -v       Show version" -ForegroundColor White
    Write-Host "    dfca --help    | -h       Show this help" -ForegroundColor White
    Write-Host ""
    Write-Host "  SECURITY & OPTIONS:" -ForegroundColor Yellow
    Write-Host "    --vault                   Save snippet into Windows DPAPI encrypted vault" -ForegroundColor White
    Write-Host "    --no-vault                Exclude encrypted vault snippets from search/list" -ForegroundColor White
    Write-Host "    --exec                    Prompt to execute selected command instead of copying" -ForegroundColor White
    Write-Host "    --print                   Output resolved command to stdout (for shell hooks)" -ForegroundColor White
    Write-Host "    --file <name.yaml>        Target a specific snippet pack in data/" -ForegroundColor White
    Write-Host "    -cat <category>           Filter search/list or set category on save" -ForegroundColor White
    Write-Host ""
    Write-Host "  IN-FZF KEYBINDINGS:" -ForegroundColor Yellow
    Write-Host "    Enter  Copy   │  Ctrl+X  Execute   │  Ctrl+E  Edit   │  Ctrl+D  Delete   │  Ctrl+N  New" -ForegroundColor DarkCyan
    Write-Host ""
    Write-Host "  PLACEHOLDER SYNTAX:" -ForegroundColor Yellow
    Write-Host "    {{var}}             Standard prompt" -ForegroundColor White
    Write-Host "    {{port:8080}}       Prompt with default value" -ForegroundColor White
    Write-Host "    {{env|dev,prod}}    Prompt with selectable choices" -ForegroundColor White
    Write-Host "    {{secret:token}}    Masked input + masked display + 30s clipboard auto-clear" -ForegroundColor Magenta
    Write-Host ""
}

if ($Version) {
    Write-Output "dfca v$($script:DFCAVersion)"
    exit 0
}

if ($Help) {
    Show-DFCAHelp
    exit 0
}

# ── Import Modules ────────────────────────────────────────────
try {
    Import-Module (Join-Path $modulesPath 'DFCA.Security.psm1') -Force -ErrorAction Stop
    Import-Module (Join-Path $modulesPath 'DFCA.Utils.psm1')    -Force -ErrorAction Stop
    Import-Module (Join-Path $modulesPath 'DFCA.State.psm1')    -Force -ErrorAction Stop
    Import-Module (Join-Path $modulesPath 'DFCA.UI.psm1')       -Force -ErrorAction Stop
    Import-Module (Join-Path $modulesPath 'DFCA.Snippets.psm1') -Force -ErrorAction Stop
}
catch {
    Write-Host "[DFCA] Failed to load modules from: $modulesPath" -ForegroundColor Red
    Write-Host "       Error: $_" -ForegroundColor Red
    exit 1
}

# ── Helper: Open File in Editor ───────────────────────────────
function Open-DFCAInEditor {
    param([string]$TargetFile)

    if (-not (Test-Path $TargetFile)) {
        Write-Host "  ❌ File not found: $TargetFile" -ForegroundColor Red
        return
    }

    $editor = if ($env:EDITOR) { $env:EDITOR }
              elseif (Get-Command code -ErrorAction SilentlyContinue) { 'code' }
              elseif (Get-Command notepad -ErrorAction SilentlyContinue) { 'notepad' }
              elseif (Get-Command nano -ErrorAction SilentlyContinue) { 'nano' }
              else { $null }

    if ($editor) {
        Write-Host "  📝 Opening $(Split-Path -Leaf $TargetFile) in $editor..." -ForegroundColor DarkGray
        & $editor $TargetFile
    }
    else {
        Write-Host "  ❌ No editor found. Set `$env:EDITOR or install VS Code." -ForegroundColor Red
    }
}

# ── Action: Init Shell (Opt-in PSReadLine Ctrl+G Hook) ────────
function Invoke-DFCAInitShell {
    $profileScript = Join-Path $modulesPath 'DFCA.Profile.ps1'
    $profilePath   = $PROFILE.CurrentUserCurrentHost
    $hookLine      = ". `"$profileScript`" # DFCA v2 PSReadLine Hook"

    $profileDir = Split-Path -Parent $profilePath
    if (-not (Test-Path $profileDir)) {
        New-Item -Path $profileDir -ItemType Directory -Force | Out-Null
    }

    if ((Test-Path $profilePath) -and ((Get-Content -Path $profilePath -Raw) -match 'DFCA\.Profile\.ps1')) {
        Write-Host "  ✅ PSReadLine hook is already configured in: $profilePath" -ForegroundColor Green
        return
    }

    Add-Content -Path $profilePath -Value "`n$hookLine" -Encoding utf8
    Write-Host ""
    Write-Host "  ✅ Added DFCA prompt injection hook (Ctrl+G) to:" -ForegroundColor Green
    Write-Host "     $profilePath" -ForegroundColor DarkGray
    Write-Host "  Open a new PowerShell terminal and press Ctrl+G to inject commands directly." -ForegroundColor Cyan
    Write-Host ""
}

# ── Action: Save / Save-Last ──────────────────────────────────
function Invoke-DFCASave {
    param([string]$DefaultCmd = '')

    if (-not (Install-DFCAYamlModule)) { exit 1 }

    if ([string]::IsNullOrWhiteSpace($Command) -or [string]::IsNullOrWhiteSpace($Name)) {
        Invoke-DFCAInteractiveSave -DataPath $dataPath -DefaultCommand $DefaultCmd -SourceFile $File -Vault:$Vault
    }
    else {
        $cat  = if ([string]::IsNullOrWhiteSpace($Category))    { 'general' } else { $Category }
        $tgs  = if ([string]::IsNullOrWhiteSpace($Tags))        { '' }        else { $Tags }
        $desc = if ([string]::IsNullOrWhiteSpace($Description)) { '' }        else { $Description }

        $null = Save-DFCASnippet -DataPath $dataPath -Name $Name -Command $Command -Category $cat -Tags $tgs -Description $desc -SourceFile $File -Vault:$Vault -Force:$Force
    }
}

# ── Action: List ──────────────────────────────────────────────
function Invoke-DFCAList {
    if (-not (Install-DFCAYamlModule)) { exit 1 }

    $snippets = @(Get-DFCASnippets -DataPath $dataPath -IncludeVault (-not $NoVault) -Category $Category)
    if ($snippets.Count -eq 0) {
        Write-Host "  📭 No snippets saved yet." -ForegroundColor DarkGray
        Write-Host "  Use: dfca --save -c `"your command`" -n `"name`"`n" -ForegroundColor Yellow
        return
    }

    $snippets = @(Get-DFCAFrecencySortedSnippets -Snippets $snippets -DataPath $dataPath)
    Show-DFCASnippetList -Snippets $snippets
}

# ── Action: Remove ────────────────────────────────────────────
function Invoke-DFCARemove {
    param([PSCustomObject]$Preselected = $null)

    if (-not (Install-DFCAYamlModule)) { exit 1 }

    $selected = $Preselected
    if ($null -eq $selected) {
        if (-not (Test-DFCADependency)) { exit 1 }
        $snippets = @(Get-DFCASnippets -DataPath $dataPath -IncludeVault (-not $NoVault) -Category $Category)
        if ($snippets.Count -eq 0) {
            Write-Host "  📭 No snippets to remove." -ForegroundColor DarkGray
            return
        }
        $pick = Invoke-DFCASelector -Snippets $snippets -SelectOnly
        if ($null -eq $pick) { return }
        $selected = $pick.Snippet
    }

    Write-Host ""
    Write-Host "  ⚠  Remove '$($selected.Name)' (from $($selected.Source))?" -ForegroundColor Yellow
    Write-Host "  Command: $(if ($selected.IsSecret) { '•••••••• (vault)' } else { $selected.Command })" -ForegroundColor DarkGray
    Write-Host ""
    Write-Host "  Type 'yes' to confirm: " -NoNewline -ForegroundColor Yellow
    $confirm = Read-Host

    if ($confirm -eq 'yes') {
        $null = Remove-DFCASnippet -DataPath $dataPath -Name $selected.Name -SourceFile $selected.Source -Vault:$selected.IsSecret
    }
    else {
        Write-Host "  Cancelled." -ForegroundColor DarkGray
    }
}

# ── Action: Edit ──────────────────────────────────────────────
function Invoke-DFCAEdit {
    param([string]$TargetSource = $File)

    if ($TargetSource -eq 'secrets.yaml.enc') {
        Write-Host "  🔒 Encrypted vault snippets cannot be edited in plaintext." -ForegroundColor Yellow
        Write-Host "     Remove and re-save with: dfca --remove  then  dfca --save --vault" -ForegroundColor DarkGray
        return
    }

    Open-DFCAInEditor -TargetFile (Join-Path $dataPath $TargetSource)
}

# ── Action: Execute With Confirmation ─────────────────────────
function Invoke-DFCAExecute {
    param(
        [string]$CommandToRun,
        [string]$DisplayCommand
    )

    Write-Host ""
    Write-Host "  ⚡ Execute this command?" -ForegroundColor Yellow
    Write-Host "  $DisplayCommand" -ForegroundColor White
    Write-Host ""
    Write-Host "  Confirm execution [y/N]: " -NoNewline -ForegroundColor Cyan
    $confirm = Read-Host
    if ($confirm -match '^(?i)y(es)?$') {
        Write-Host ""
        Invoke-Expression $CommandToRun
    }
    else {
        Write-Host "  Execution cancelled." -ForegroundColor DarkGray
    }
}

# ── Action: Default (fzf Search) ──────────────────────────────
function Invoke-DFCASearch {
    if (-not (Test-DFCADependency))    { exit 1 }
    if (-not (Install-DFCAYamlModule)) { exit 1 }

    $snippets = @(Get-DFCASnippets -DataPath $dataPath -IncludeVault (-not $NoVault) -Category $Category)
    if ($snippets.Count -eq 0) {
        if (-not $Print) {
            Write-Host "  ❌ No snippets found. Add some with: dfca --save" -ForegroundColor Red
        }
        exit 1
    }

    $snippets = @(Get-DFCAFrecencySortedSnippets -Snippets $snippets -DataPath $dataPath)

    $pick = Invoke-DFCASelector -Snippets $snippets -InitialQuery $Query -SelectOnly:$Print
    if ($null -eq $pick) { exit 0 }

    # Handle in-fzf management actions
    switch ($pick.Action) {
        'new' {
            Invoke-DFCASave
            return
        }
        'edit' {
            Invoke-DFCAEdit -TargetSource $pick.Snippet.Source
            return
        }
        'delete' {
            Invoke-DFCARemove -Preselected $pick.Snippet
            return
        }
    }

    $selected = $pick.Snippet
    $key = Get-DFCASnippetKey -Snippet $selected
    Update-DFCASnippetUsage -DataPath $dataPath -SnippetKey $key

    $resolved = Resolve-DFCAPlaceholders -Command $selected.Command -Quiet:$Print

    if ($Print) {
        Write-Output $resolved.Command
        return
    }

    if ($Exec -or $pick.Action -eq 'exec') {
        Invoke-DFCAExecute -CommandToRun $resolved.Command -DisplayCommand $resolved.MaskedCommand
        return
    }

    $autoClear = if ($resolved.HasSecrets -or $selected.IsSecret) { 30 } else { 0 }
    Copy-DFCAToClipboard -Command $resolved.Command -DisplayCommand $resolved.MaskedCommand -AutoClearSeconds $autoClear -Quiet:$Quiet
}

# ── Router ────────────────────────────────────────────────────
if ($InitShell) {
    Invoke-DFCAInitShell
}
elseif ($SaveLast) {
    $lastCmd = Get-DFCALastHistoryCommand
    if ([string]::IsNullOrWhiteSpace($lastCmd)) {
        Write-Host "  ⚠  Could not find a previous command in history." -ForegroundColor Yellow
    }
    Invoke-DFCASave -DefaultCmd $lastCmd
}
elseif ($Save) {
    Invoke-DFCASave
}
elseif ($Import) {
    if (-not (Install-DFCAYamlModule)) { exit 1 }
    $null = Import-DFCASnippets -DataPath $dataPath -ImportPath $Import -TargetFile $File -Force:$Force
}
elseif ($Export) {
    if (-not (Install-DFCAYamlModule)) { exit 1 }
    $null = Export-DFCASnippets -DataPath $dataPath -ExportPath $Export
}
elseif ($List) {
    Invoke-DFCAList
}
elseif ($Remove) {
    Invoke-DFCARemove
}
elseif ($Edit) {
    Invoke-DFCAEdit -TargetSource $File
}
else {
    Invoke-DFCASearch
}

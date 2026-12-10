<#
.SYNOPSIS
    DFCA Utility module — dependency checks and YAML/Vault loading.
.DESCRIPTION
    Provides helper functions for verifying external dependencies (fzf, powershell-yaml)
    and loading the snippet library from YAML files and the optional DPAPI vault.
#>

# ── Public Functions ──────────────────────────────────────────

function Test-DFCADependency {
    <#
    .SYNOPSIS
        Verifies that fzf is available on the system PATH or known install locations.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $fzf = Get-Command fzf -ErrorAction SilentlyContinue

    # Refresh PATH and check known Windows install locations only if not already found
    if (-not $fzf -and ($IsWindows -or ($PSVersionTable.PSEdition -eq 'Desktop'))) {
        $machinePath = [Environment]::GetEnvironmentVariable('Path', 'Machine')
        $userPath    = [Environment]::GetEnvironmentVariable('Path', 'User')
        $env:Path    = "$machinePath;$userPath"
        $fzf = Get-Command fzf -ErrorAction SilentlyContinue

        if (-not $fzf) {
            $knownPaths = @(
                "$env:LOCALAPPDATA\Microsoft\WinGet\Packages\fzf\fzf.exe"
                "$env:LOCALAPPDATA\Microsoft\WinGet\Links\fzf.exe"
                "$env:ProgramFiles\fzf\fzf.exe"
                "$env:USERPROFILE\scoop\shims\fzf.exe"
                "$env:ChocolateyInstall\bin\fzf.exe"
            )

            foreach ($path in $knownPaths) {
                if ($path -and (Test-Path $path)) {
                    $fzfDir = Split-Path $path -Parent
                    $env:Path += ";$fzfDir"
                    $fzf = Get-Command fzf -ErrorAction SilentlyContinue
                    break
                }
            }
        }
    }

    if (-not $fzf) {
        Write-Error @"
[DFCA] fzf is not installed or not on your PATH.

  Install it with:
    winget install junegunn.fzf      # Windows
    brew install fzf                 # macOS
    sudo apt install fzf             # Debian/Ubuntu

"@
        return $false
    }

    Write-Verbose "[DFCA] fzf found at: $($fzf.Source)"
    return $true
}

function Install-DFCAYamlModule {
    <#
    .SYNOPSIS
        Ensures the powershell-yaml module is available; prompts before installing if missing.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [switch]$AutoApprove
    )

    # Fast path: already loaded or directly importable without expensive ListAvailable scan
    if (Get-Module -Name powershell-yaml) {
        return $true
    }

    try {
        Import-Module powershell-yaml -ErrorAction Stop
        return $true
    }
    catch {
        Write-Verbose "[DFCA] powershell-yaml not immediately importable, checking installed modules..."
    }

    if (Get-Module -ListAvailable -Name powershell-yaml) {
        Import-Module powershell-yaml -ErrorAction Stop
        return $true
    }

    if (-not $AutoApprove) {
        Write-Host ""
        Write-Host "  ⚠  Required PowerShell module 'powershell-yaml' (>= 0.4.0) is not installed." -ForegroundColor Yellow
        Write-Host "  Install from PowerShell Gallery for CurrentUser? [Y/n]: " -NoNewline -ForegroundColor Cyan
        $ans = Read-Host
        if ($ans -and $ans -notmatch '^(?i)y(es)?$') {
            Write-Host "  ❌ Cancelled. Install manually with: Install-Module powershell-yaml -Scope CurrentUser" -ForegroundColor Red
            return $false
        }
    }

    Write-Host "  ⏳ Installing powershell-yaml (>= 0.4.0)..." -ForegroundColor Yellow
    try {
        Install-Module -Name powershell-yaml -MinimumVersion 0.4.0 -Scope CurrentUser -Force -AllowClobber -ErrorAction Stop
        Import-Module powershell-yaml -ErrorAction Stop
        Write-Host "  ✅ powershell-yaml installed successfully." -ForegroundColor Green
        return $true
    }
    catch {
        Write-Error "[DFCA] Failed to install powershell-yaml: $_"
        return $false
    }
}

function ConvertTo-DFCASnippetObject {
    <#
    .SYNOPSIS
        Normalizes a raw YAML dictionary item into a DFCA snippet PSCustomObject.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Item,
        [Parameter(Mandatory)][string]$Source,
        [bool]$IsSecret = $false
    )

    $cat  = [string]($Item['category'])
    $nm   = [string]($Item['name'])
    $cmd  = [string]($Item['command'])
    $desc = [string]($Item['description'])
    $tgs  = $Item['tags']

    $tagArr = if ($tgs -is [System.Collections.IEnumerable] -and $tgs -isnot [string]) {
        @($tgs | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ -ne '' })
    }
    elseif (-not [string]::IsNullOrWhiteSpace([string]$tgs)) {
        @(([string]$tgs -split ',') | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne '' })
    }
    else {
        @()
    }

    return [PSCustomObject]@{
        Category    = if ($cat)  { $cat }  else { 'general' }
        Name        = if ($nm)   { $nm }   else { 'Unnamed' }
        Command     = if ($cmd)  { $cmd }  else { '' }
        Description = if ($desc) { $desc } else { '' }
        Tags        = ($tagArr -join ', ')
        TagsList    = $tagArr
        Source      = $Source
        IsSecret    = $IsSecret
    }
}

function Get-DFCASnippets {
    <#
    .SYNOPSIS
        Loads and parses all YAML snippet files (and optional encrypted vault) from the data directory.
    .PARAMETER DataPath
        Path to the directory containing YAML snippet files.
    .PARAMETER IncludeVault
        Whether to include snippets from secrets.yaml.enc (default: $true).
    .PARAMETER Category
        Optional category filter (case-insensitive).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$DataPath,

        [bool]$IncludeVault = $true,

        [string]$Category = ''
    )

    if (-not (Test-Path $DataPath)) {
        Write-Verbose "[DFCA] Data directory not found: $DataPath"
        return @()
    }

    $allSnippets = [System.Collections.Generic.List[PSCustomObject]]::new()

    $yamlFiles = @(Get-ChildItem -Path $DataPath -Filter '*.yaml' -File -ErrorAction SilentlyContinue | Sort-Object Name)
    foreach ($file in $yamlFiles) {
        try {
            $content = Get-Content -Path $file.FullName -Raw -ErrorAction Stop
            if ([string]::IsNullOrWhiteSpace($content)) { continue }

            $parsed = ConvertFrom-Yaml -Yaml $content -ErrorAction Stop
            if ($null -eq $parsed) { continue }

            foreach ($item in @($parsed)) {
                if ($null -eq $item) { continue }
                $snippet = ConvertTo-DFCASnippetObject -Item $item -Source $file.Name -IsSecret $false
                $allSnippets.Add($snippet)
            }

            Write-Verbose "[DFCA] Loaded snippets from $($file.Name)"
        }
        catch {
            Write-Warning "[DFCA] Failed to parse $($file.Name): $_"
        }
    }

    # Load encrypted vault if present and requested
    if ($IncludeVault -and (Get-Command Unprotect-DFCAVault -ErrorAction SilentlyContinue)) {
        $vaultItems = @(Unprotect-DFCAVault -DataPath $DataPath)
        foreach ($item in $vaultItems) {
            if ($null -eq $item) { continue }
            $snippet = ConvertTo-DFCASnippetObject -Item $item -Source 'secrets.yaml.enc' -IsSecret $true
            $allSnippets.Add($snippet)
        }
    }

    $result = $allSnippets.ToArray()
    if (-not [string]::IsNullOrWhiteSpace($Category)) {
        $result = @($result | Where-Object { $_.Category -ieq $Category })
    }

    Write-Verbose "[DFCA] Total snippets loaded: $($result.Count)"
    return $result
}

# ── Module Export ─────────────────────────────────────────────
Export-ModuleMember -Function @(
    'Test-DFCADependency'
    'Install-DFCAYamlModule'
    'ConvertTo-DFCASnippetObject'
    'Get-DFCASnippets'
)

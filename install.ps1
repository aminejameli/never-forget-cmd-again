#!/usr/bin/env pwsh
#Requires -Version 7.0
<#
.SYNOPSIS
    DFCA v2 Installer — Installs "Don't Forget Commands Again" globally.
.DESCRIPTION
    Copies DFCA to $HOME/.config/dfca/, locks down data/ directory permissions
    to the current user, configures PATH / shims, and optionally installs the
    Ctrl+G PSReadLine prompt injection hook.
.PARAMETER InstallProfileHook
    Adds the Ctrl+G PSReadLine prompt injection hook to your PowerShell $PROFILE.
#>
param(
    [switch]$InstallProfileHook
)

Set-StrictMode -Off
$ErrorActionPreference = 'Stop'

# ── Configuration ─────────────────────────────────────────────
$installDir = Join-Path $HOME '.config' 'dfca'
$binDir     = Join-Path $installDir 'bin'
$dataDir    = Join-Path $installDir 'data'
$sourceRoot = $PSScriptRoot

# ── Banner ────────────────────────────────────────────────────
Write-Host ""
Write-Host "  ╔══════════════════════════════════════════════════╗" -ForegroundColor DarkCyan
Write-Host "  ║   DFCA v2.0.0 Installer                          ║" -ForegroundColor Cyan
Write-Host "  ║   Don't Forget Commands Again                    ║" -ForegroundColor DarkGray
Write-Host "  ╚══════════════════════════════════════════════════╝" -ForegroundColor DarkCyan
Write-Host ""

# ── Step 1: Validate source files ────────────────────────────
foreach ($dir in @('bin', 'modules', 'data')) {
    $path = Join-Path $sourceRoot $dir
    if (-not (Test-Path $path)) {
        Write-Host "  ❌ Missing required directory: $dir" -ForegroundColor Red
        exit 1
    }
}
Write-Host "  ✅ Source files validated." -ForegroundColor Green

# ── Step 2: Prepare install directory ────────────────────────
Write-Host "  ⏳ Installing to: $installDir" -ForegroundColor DarkGray
if (Test-Path $installDir) {
    Write-Host "  ⚠  Existing installation found — updating (your snippets are safe)..." -ForegroundColor Yellow
    foreach ($dir in @('bin', 'modules')) {
        $target = Join-Path $installDir $dir
        if (Test-Path $target) {
            Remove-Item -Path $target -Recurse -Force
        }
    }
}
else {
    New-Item -Path $installDir -ItemType Directory -Force | Out-Null
}

# ── Step 3: Copy project files ────────────────────────────────
foreach ($dir in @('bin', 'modules')) {
    Copy-Item -Path (Join-Path $sourceRoot $dir) -Destination (Join-Path $installDir $dir) -Recurse -Force
}

if (-not (Test-Path $dataDir)) {
    Copy-Item -Path (Join-Path $sourceRoot 'data') -Destination $dataDir -Recurse -Force
    Write-Host "  ✅ Default snippets installed." -ForegroundColor Green
}
else {
    Write-Host "  ✅ Your existing snippets preserved." -ForegroundColor Green
}

# ── Step 4: Harden data/ directory permissions ───────────────
try {
    Import-Module (Join-Path $installDir 'modules' 'DFCA.Security.psm1') -Force -ErrorAction Stop
    if (Set-DFCADataPermissions -DataPath $dataDir) {
        Write-Host "  🔒 Restricted data/ permissions to current user only." -ForegroundColor Green
    }
}
catch {
    Write-Host "  ⚠  Could not harden data/ permissions: $_" -ForegroundColor Yellow
}

# ── Step 5: Create OS-appropriate shims & PATH ───────────────
if ($IsWindows -or ($PSVersionTable.PSEdition -eq 'Desktop')) {
    $cmdShim = Join-Path $binDir 'dfca.cmd'
    $cmdContent = "@echo off`r`npwsh -NoProfile -File `"%~dp0dfca.ps1`" %*`r`n"
    Set-Content -Path $cmdShim -Value $cmdContent -Encoding ascii
    Write-Host "  ✅ CMD shim created (dfca.cmd)." -ForegroundColor Green

    $currentUserPath = [Environment]::GetEnvironmentVariable('Path', 'User')
    $pathEntries     = @($currentUserPath -split ';' | Where-Object { $_ -ne '' })
    if ($pathEntries -notcontains $binDir) {
        $newUserPath = ($pathEntries + $binDir) -join ';'
        [Environment]::SetEnvironmentVariable('Path', $newUserPath, 'User')
        $env:Path += ";$binDir"
        Write-Host "  ✅ Added to User PATH: $binDir" -ForegroundColor Green
    }
    else {
        Write-Host "  ✅ PATH already contains: $binDir" -ForegroundColor Green
    }
}
else {
    $localBin = Join-Path $HOME '.local' 'bin'
    if (-not (Test-Path $localBin)) {
        New-Item -Path $localBin -ItemType Directory -Force | Out-Null
    }
    $unixShim = Join-Path $localBin 'dfca'
    $shimBody = "#!/usr/bin/env sh`nexec pwsh -NoProfile -File `"$binDir/dfca.ps1`" `"`$@`"`n"
    Set-Content -Path $unixShim -Value $shimBody -Encoding utf8
    & chmod +x $unixShim
    Write-Host "  ✅ Unix launcher created: $unixShim" -ForegroundColor Green
}

# ── Step 6: Optional PSReadLine Profile Hook ─────────────────
if ($InstallProfileHook) {
    & (Join-Path $binDir 'dfca-main.ps1') -InitShell
}
else {
    Write-Host "  💡 Tip: Run 'dfca --init-shell' anytime to enable Ctrl+G prompt injection." -ForegroundColor DarkCyan
}

# ── Done ──────────────────────────────────────────────────────
Write-Host ""
Write-Host "  ╔══════════════════════════════════════════════════╗" -ForegroundColor Green
Write-Host "  ║   ✅ DFCA v2.0.0 installed successfully!         ║" -ForegroundColor Green
Write-Host "  ║   Open a NEW terminal and type:  dfca            ║" -ForegroundColor White
Write-Host "  ╚══════════════════════════════════════════════════╝" -ForegroundColor Green
Write-Host ""
Write-Host "  Install location : $installDir" -ForegroundColor DarkGray
Write-Host "  Snippets folder  : $dataDir" -ForegroundColor DarkGray
Write-Host ""

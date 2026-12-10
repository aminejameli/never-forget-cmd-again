<#
.SYNOPSIS
    Safe, static preview renderer for DFCA fzf selector.
.DESCRIPTION
    Receives ONLY an integer index and a JSON snapshot path — never raw command text —
    eliminating shell/argument injection in the fzf preview pane.
#>
param(
    [Parameter(Mandatory)][int]$Index,
    [Parameter(Mandatory)][string]$SnapshotPath
)

$ErrorActionPreference = 'SilentlyContinue'

if (-not (Test-Path $SnapshotPath)) {
    Write-Output "  [DFCA] Preview snapshot unavailable."
    exit 0
}

$raw = Get-Content -Path $SnapshotPath -Raw
$items = @(ConvertFrom-Json -InputObject $raw)

if ($Index -lt 0 -or $Index -ge $items.Count) {
    Write-Output "  [DFCA] No snippet selected."
    exit 0
}

$s = $items[$Index]

$esc     = [char]27
$reset   = "$esc[0m"
$bold    = "$esc[1m"
$dim     = "$esc[90m"
$cyan    = "$esc[36m"
$dCyan   = "$esc[96m"
$yellow  = "$esc[33m"
$green   = "$esc[32m"
$magenta = "$esc[35m"
$white   = "$esc[97m"

# Highlight {{placeholders}} inside command text (strictly string replacement, never executed)
$cmdDisplay = [string]$s.Command
$cmdHighlighted = [regex]::Replace($cmdDisplay, '\{\{([^{}]+)\}\}', {
    param($m)
    $inner = $m.Groups[1].Value
    if ($inner -match '^(?i)secret:' -or $inner -match '(?i)(password|passwd|secret|token|api_?key)') {
        return "${magenta}${bold}$($m.Value)${reset}${white}"
    }
    return "${yellow}${bold}$($m.Value)${reset}${white}"
})

$vaultBadge = if ($s.IsSecret) { " ${magenta}🔒 Vault${reset}" } else { '' }
$sourceName = if ($s.Source) { [string]$s.Source } else { 'snippets.yaml' }

Write-Output ""
Write-Output "  ${cyan}╔══════════════════════════════════════╗${reset}"
Write-Output "  ${cyan}║        DFCA — Command Preview        ║${reset}"
Write-Output "  ${cyan}╚══════════════════════════════════════╝${reset}"
Write-Output ""
Write-Output "  ${dim}Category :${reset} ${yellow}$($s.Category)${reset}"
Write-Output "  ${dim}Name     :${reset} ${green}${bold}$($s.Name)${reset}${vaultBadge}"
Write-Output "  ${dim}Source   :${reset} ${dim}${sourceName}${reset}"

if (-not [string]::IsNullOrWhiteSpace([string]$s.Description)) {
    Write-Output ""
    Write-Output "  ${dim}Description:${reset}"
    Write-Output "  $($s.Description)"
}

if (-not [string]::IsNullOrWhiteSpace([string]$s.Tags)) {
    Write-Output ""
    Write-Output "  ${dim}Tags:${reset} ${dCyan}$($s.Tags)${reset}"
}

Write-Output ""
Write-Output "  ${cyan}── Command ──────────────────────────${reset}"
Write-Output ""
Write-Output "  ${white}${cmdHighlighted}${reset}"
Write-Output ""

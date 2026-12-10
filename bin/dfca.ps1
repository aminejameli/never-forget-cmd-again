# DFCA Launcher - Compatible with Windows PowerShell 5.1 and PowerShell Core 7+
# Intentionally ASCII-only with no param block so both --flag and -Flag work seamlessly.

$mainScript = Join-Path $PSScriptRoot 'dfca-main.ps1'

$switchMap = @{
    '--help'       = 'Help';      '-help'      = 'Help';      '-h' = 'Help'
    '--version'    = 'Version';   '-version'   = 'Version';   '-v' = 'Version'
    '--quiet'      = 'Quiet';     '-quiet'     = 'Quiet';     '-q' = 'Quiet'
    '--save'       = 'Save';      '-save'      = 'Save'
    '--save-last'  = 'SaveLast';  '-savelast'  = 'SaveLast'
    '--list'       = 'List';      '-list'      = 'List'
    '--remove'     = 'Remove';    '-remove'    = 'Remove'
    '--edit'       = 'Edit';      '-edit'      = 'Edit'
    '--exec'       = 'Exec';      '-exec'      = 'Exec'
    '--print'      = 'Print';     '-print'     = 'Print'
    '--vault'      = 'Vault';     '-vault'     = 'Vault'
    '--no-vault'   = 'NoVault';   '-novault'   = 'NoVault'
    '--init-shell' = 'InitShell'; '-initshell' = 'InitShell'
    '--force'      = 'Force';     '-force'     = 'Force'
}

$valueMap = @{
    '-command'     = 'Command';     '-c'    = 'Command'
    '-name'        = 'Name';        '-n'    = 'Name'
    '-category'    = 'Category';    '-cat'  = 'Category'; '--cat' = 'Category'
    '-tags'        = 'Tags';        '-t'    = 'Tags'
    '-description' = 'Description'; '-d'    = 'Description'
    '-file'        = 'File';        '--file' = 'File'; '-pack' = 'File'; '--pack' = 'File'
    '-import'      = 'Import';      '--import' = 'Import'
    '-export'      = 'Export';      '--export' = 'Export'
}

if ($PSVersionTable.PSVersion.Major -lt 7) {
    $pwshCmd = Get-Command pwsh -ErrorAction SilentlyContinue
    if (-not $pwshCmd) {
        Write-Host ""
        Write-Host "  [DFCA] PowerShell Core 7+ (pwsh) is required but not found." -ForegroundColor Red
        Write-Host "  Install it:  winget install Microsoft.PowerShell" -ForegroundColor Yellow
        Write-Host ""
        exit 1
    }
    $pwshArgs = @('-NoProfile', '-File', $PSCommandPath) + $args
    & pwsh @pwshArgs
    exit $LASTEXITCODE
}

$boundParams = @{}
$queryParts  = @()

for ($i = 0; $i -lt $args.Count; $i++) {
    $token = [string]$args[$i]
    $key   = $token.ToLower()

    if ($switchMap.ContainsKey($key)) {
        $boundParams[$switchMap[$key]] = $true
    }
    elseif ($valueMap.ContainsKey($key)) {
        if (($i + 1) -lt $args.Count) {
            $i++
            $boundParams[$valueMap[$key]] = [string]$args[$i]
        }
    }
    else {
        $queryParts += $token
    }
}

if ($queryParts.Count -gt 0) {
    $boundParams['Query'] = ($queryParts -join ' ')
}

& $mainScript @boundParams

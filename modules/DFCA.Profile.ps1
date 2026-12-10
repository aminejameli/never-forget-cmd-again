<#
.SYNOPSIS
    DFCA v2 PSReadLine Profile Hook — Press Ctrl+G to search and inject commands
    directly into the active PowerShell prompt buffer without executing them.
#>

if (Get-Module -Name PSReadLine) {
    $script:DFCAEntryScript = Join-Path (Split-Path -Parent $PSScriptRoot) 'bin' 'dfca-main.ps1'

    Set-PSReadLineKeyHandler -Chord 'Ctrl+g' -BriefDescription 'DFCAInsertCommand' -LongDescription 'Search DFCA snippets and insert into prompt buffer' -ScriptBlock {
        param($key, $arg)

        $line   = $null
        $cursor = $null
        [Microsoft.PowerShell.PSConsoleReadLine]::GetBufferState([ref]$line, [ref]$cursor)

        $initialQuery = if (-not [string]::IsNullOrWhiteSpace($line)) { $line.Trim() } else { '' }

        $result = if ($initialQuery) {
            & $script:DFCAEntryScript -Print -Query $initialQuery
        }
        else {
            & $script:DFCAEntryScript -Print
        }

        $cmdText = ($result | Out-String).Trim()
        if (-not [string]::IsNullOrWhiteSpace($cmdText)) {
            if ($initialQuery) {
                [Microsoft.PowerShell.PSConsoleReadLine]::Replace(0, $line.Length, $cmdText)
            }
            else {
                [Microsoft.PowerShell.PSConsoleReadLine]::Insert($cmdText)
            }
        }
    }
}

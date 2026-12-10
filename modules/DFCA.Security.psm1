<#
.SYNOPSIS
    DFCA Security module — secret scanning, ACL hardening, atomic YAML writes,
    DPAPI encrypted vault, and clipboard auto-clear.
#>

$script:VaultEntropy = [System.Text.Encoding]::UTF8.GetBytes('DFCA-v2-Vault-Entropy')

# ── Secret Scanner ────────────────────────────────────────────

function Test-DFCAContainsSecret {
    <#
    .SYNOPSIS
        Scans a command string for potential hardcoded secrets/credentials.
    .OUTPUTS
        [string[]] Array of matched secret rule names (empty if clean).
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]$Text
    )

    if ([string]::IsNullOrWhiteSpace($Text)) {
        return @()
    }

    $rules = [ordered]@{
        'AWS Access Key'          = 'AKIA[0-9A-Z]{16}'
        'GitHub Token'            = 'gh[pousr]_[A-Za-z0-9_]{20,}'
        'API Secret Key'          = '\bsk-(?:proj-|ant-|live-|test-)?[A-Za-z0-9_-]{20,}'
        'Bearer Token'            = '(?i)Bearer\s+(?!\{\{)[A-Za-z0-9\-._~+/]{12,}=*'
        'Inline URI Credentials'  = '[a-zA-Z][a-zA-Z0-9+.-]*://[^/\s:@{}]+:(?!\{\{)[^/\s@{}]+@'
        'Inline Password/Token'   = '(?i)(?:--password|--passwd|--token|--api-key)\s*[= ]\s*(?!\{\{)["'']?[^\s"'']{4,}'
        'Private Key Material'    = '-----BEGIN [A-Z ]*PRIVATE KEY-----'
    }

    $findings = [System.Collections.Generic.List[string]]::new()
    foreach ($ruleName in $rules.Keys) {
        if ($Text -match $rules[$ruleName]) {
            $findings.Add($ruleName)
        }
    }

    return $findings.ToArray()
}

# ── Directory ACL Hardening ───────────────────────────────────

function Set-DFCADataPermissions {
    <#
    .SYNOPSIS
        Restricts permissions on the DFCA data directory to the current user only.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        [string]$DataPath
    )

    try {
        if (-not (Test-Path $DataPath)) {
            New-Item -Path $DataPath -ItemType Directory -Force | Out-Null
        }

        if ($IsWindows -or ($PSVersionTable.PSEdition -eq 'Desktop')) {
            $acl = Get-Acl -Path $DataPath
            $acl.SetAccessRuleProtection($true, $false)

            # Remove all existing explicit rules
            foreach ($existing in @($acl.Access)) {
                [void]$acl.RemoveAccessRule($existing)
            }

            $currentUser = [System.Security.Principal.WindowsIdentity]::GetCurrent().User
            $rule = [System.Security.AccessControl.FileSystemAccessRule]::new(
                $currentUser,
                [System.Security.AccessControl.FileSystemRights]::FullControl,
                [System.Security.AccessControl.InheritanceFlags]'ContainerInherit, ObjectInherit',
                [System.Security.AccessControl.PropagationFlags]::None,
                [System.Security.AccessControl.AccessControlType]::Allow
            )
            $acl.SetAccessRule($rule)
            Set-Acl -Path $DataPath -AclObject $acl
        }
        else {
            & chmod 700 $DataPath 2>$null
        }

        return $true
    }
    catch {
        Write-Warning "[DFCA] Could not restrict permissions on '$DataPath': $_"
        return $false
    }
}

# ── Atomic YAML Persistence ───────────────────────────────────

function Write-DFCAYamlAtomic {
    <#
    .SYNOPSIS
        Serializes snippet items using ConvertTo-Yaml, validates the output,
        creates a .bak backup, and atomically replaces the target file.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        [string]$Path,

        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]]$Items,

        [string]$Header = ''
    )

    $parentDir = Split-Path -Parent $Path
    if ($parentDir -and -not (Test-Path $parentDir)) {
        New-Item -Path $parentDir -ItemType Directory -Force | Out-Null
    }

    $tmpPath = "$Path.tmp"
    $bakPath = "$Path.bak"

    try {
        $yamlBody = ''
        if ($Items.Count -gt 0) {
            # Normalize to ordered hashtables for clean, deterministic YAML output
            $normalized = foreach ($item in $Items) {
                $tagsArr = @()
                $rawTags = $item['tags']
                if ($rawTags -is [System.Collections.IEnumerable] -and $rawTags -isnot [string]) {
                    $tagsArr = @($rawTags | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ -ne '' })
                }
                elseif (-not [string]::IsNullOrWhiteSpace([string]$rawTags)) {
                    $tagsArr = @(([string]$rawTags -split ',') | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne '' })
                }

                [ordered]@{
                    category    = [string]$item['category']
                    name        = [string]$item['name']
                    command     = [string]$item['command']
                    description = [string]$item['description']
                    tags        = $tagsArr
                }
            }

            $yamlBody = ConvertTo-Yaml -Data @($normalized)
        }

        $fullContent = if ($Header) { "$Header`n$yamlBody" } else { $yamlBody }
        Set-Content -Path $tmpPath -Value $fullContent -Encoding utf8 -ErrorAction Stop

        # Validate that the written file parses cleanly before swapping
        if ($Items.Count -gt 0) {
            $verifyRaw = Get-Content -Path $tmpPath -Raw -ErrorAction Stop
            $null = ConvertFrom-Yaml -Yaml $verifyRaw -ErrorAction Stop
        }

        # Backup existing file before replacing
        if (Test-Path $Path) {
            Copy-Item -Path $Path -Destination $bakPath -Force -ErrorAction SilentlyContinue
        }

        Move-Item -Path $tmpPath -Destination $Path -Force -ErrorAction Stop
        return $true
    }
    catch {
        if (Test-Path $tmpPath) {
            Remove-Item -Path $tmpPath -Force -ErrorAction SilentlyContinue
        }
        throw "Atomic YAML write failed for '$Path': $_"
    }
}

# ── Windows DPAPI Encrypted Vault ─────────────────────────────

function Test-DFCAVaultSupported {
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    if (-not ($IsWindows -or ($PSVersionTable.PSEdition -eq 'Desktop'))) {
        return $false
    }

    try {
        Add-Type -AssemblyName System.Security -ErrorAction SilentlyContinue
        $null = [System.Security.Cryptography.ProtectedData]
        return $true
    }
    catch {
        return $false
    }
}

function Protect-DFCAVault {
    <#
    .SYNOPSIS
        Encrypts snippet items into data/secrets.yaml.enc using Windows DPAPI (CurrentUser).
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        [string]$DataPath,

        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]]$Items
    )

    if (-not (Test-DFCAVaultSupported)) {
        throw "Encrypted vault (Windows DPAPI) is only supported on Windows."
    }

    if (-not (Test-Path $DataPath)) {
        New-Item -Path $DataPath -ItemType Directory -Force | Out-Null
    }

    $vaultPath = Join-Path $DataPath 'secrets.yaml.enc'
    $tmpPath   = "$vaultPath.tmp"
    $bakPath   = "$vaultPath.bak"

    try {
        $yamlText = if ($Items.Count -gt 0) {
            $normalized = foreach ($item in $Items) {
                $tagsArr = @()
                $rawTags = $item['tags']
                if ($rawTags -is [System.Collections.IEnumerable] -and $rawTags -isnot [string]) {
                    $tagsArr = @($rawTags | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ -ne '' })
                }
                elseif (-not [string]::IsNullOrWhiteSpace([string]$rawTags)) {
                    $tagsArr = @(([string]$rawTags -split ',') | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne '' })
                }

                [ordered]@{
                    category    = [string]$item['category']
                    name        = [string]$item['name']
                    command     = [string]$item['command']
                    description = [string]$item['description']
                    tags        = $tagsArr
                }
            }
            ConvertTo-Yaml -Data @($normalized)
        }
        else {
            ''
        }

        $plainBytes = [System.Text.Encoding]::UTF8.GetBytes($yamlText)
        $cipherBytes = [System.Security.Cryptography.ProtectedData]::Protect(
            $plainBytes,
            $script:VaultEntropy,
            [System.Security.Cryptography.DataProtectionScope]::CurrentUser
        )
        $b64 = [Convert]::ToBase64String($cipherBytes)

        Set-Content -Path $tmpPath -Value $b64 -Encoding ascii -ErrorAction Stop
        if (Test-Path $vaultPath) {
            Copy-Item -Path $vaultPath -Destination $bakPath -Force -ErrorAction SilentlyContinue
        }
        Move-Item -Path $tmpPath -Destination $vaultPath -Force -ErrorAction Stop
        return $true
    }
    catch {
        if (Test-Path $tmpPath) {
            Remove-Item -Path $tmpPath -Force -ErrorAction SilentlyContinue
        }
        throw "Failed to write encrypted vault: $_"
    }
}

function Unprotect-DFCAVault {
    <#
    .SYNOPSIS
        Decrypts and parses data/secrets.yaml.enc using Windows DPAPI (CurrentUser).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$DataPath
    )

    $vaultPath = Join-Path $DataPath 'secrets.yaml.enc'
    if (-not (Test-Path $vaultPath)) {
        return @()
    }

    if (-not (Test-DFCAVaultSupported)) {
        Write-Warning "[DFCA] secrets.yaml.enc found, but DPAPI vault decryption is only available on Windows."
        return @()
    }

    try {
        $b64 = (Get-Content -Path $vaultPath -Raw -ErrorAction Stop).Trim()
        if ([string]::IsNullOrWhiteSpace($b64)) {
            return @()
        }

        $cipherBytes = [Convert]::FromBase64String($b64)
        $plainBytes = [System.Security.Cryptography.ProtectedData]::Unprotect(
            $cipherBytes,
            $script:VaultEntropy,
            [System.Security.Cryptography.DataProtectionScope]::CurrentUser
        )
        $yamlText = [System.Text.Encoding]::UTF8.GetString($plainBytes)
        if ([string]::IsNullOrWhiteSpace($yamlText)) {
            return @()
        }

        $parsed = ConvertFrom-Yaml -Yaml $yamlText -ErrorAction Stop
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
    catch {
        Write-Warning "[DFCA] Failed to decrypt secrets.yaml.enc: $_"
        return @()
    }
}

# ── Clipboard Auto-Clear Timer ────────────────────────────────

function Start-DFCAClipboardClearTimer {
    <#
    .SYNOPSIS
        Starts a detached background process to clear the clipboard after DelaySeconds
        if its SHA-256 hash still matches ExpectedValue (secret is never passed on CLI).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$ExpectedValue,

        [int]$DelaySeconds = 30
    )

    if ($DelaySeconds -le 0) { return }

    try {
        $sha = [System.Security.Cryptography.SHA256]::Create()
        $hashBytes = $sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($ExpectedValue))
        $expectedHash = [BitConverter]::ToString($hashBytes).Replace('-', '')
        $sha.Dispose()

        $clearScript = @"
Start-Sleep -Seconds $DelaySeconds
try {
    `$cur = Get-Clipboard -Raw -ErrorAction SilentlyContinue
    if (`$null -ne `$cur) {
        `$sha = [System.Security.Cryptography.SHA256]::Create()
        `$h = [BitConverter]::ToString(`$sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes(`$cur))).Replace('-', '')
        `$sha.Dispose()
        if (`$h -eq '$expectedHash') {
            Set-Clipboard -Value '' -ErrorAction SilentlyContinue
        }
    }
} catch {}
"@

        $encoded = [Convert]::ToBase64String([System.Text.Encoding]::Unicode.GetBytes($clearScript))
        $pwshExe = (Get-Process -Id $PID).Path
        if (-not $pwshExe) { $pwshExe = 'pwsh' }

        $startParams = @{
            FilePath     = $pwshExe
            ArgumentList = @('-NoProfile', '-NonInteractive', '-EncodedCommand', $encoded)
            PassThru     = $false
        }
        if ($IsWindows -or ($PSVersionTable.PSEdition -eq 'Desktop')) {
            $startParams['WindowStyle'] = 'Hidden'
        }

        Start-Process @startParams
    }
    catch {
        Write-Verbose "[DFCA] Could not start clipboard auto-clear timer: $_"
    }
}

Export-ModuleMember -Function @(
    'Test-DFCAContainsSecret'
    'Set-DFCADataPermissions'
    'Write-DFCAYamlAtomic'
    'Test-DFCAVaultSupported'
    'Protect-DFCAVault'
    'Unprotect-DFCAVault'
    'Start-DFCAClipboardClearTimer'
)

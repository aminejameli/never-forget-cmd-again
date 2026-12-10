<#
.SYNOPSIS
    Automated Pester test suite for DFCA v2.0.0 (compatible with Pester 3.4+).
#>

$script:ProjectRoot = Split-Path -Parent $PSScriptRoot
$script:ModulesPath = Join-Path $script:ProjectRoot 'modules'

Import-Module powershell-yaml -ErrorAction Stop
Import-Module (Join-Path $script:ModulesPath 'DFCA.Security.psm1') -Force
Import-Module (Join-Path $script:ModulesPath 'DFCA.Utils.psm1')    -Force
Import-Module (Join-Path $script:ModulesPath 'DFCA.State.psm1')    -Force
Import-Module (Join-Path $script:ModulesPath 'DFCA.UI.psm1')       -Force
Import-Module (Join-Path $script:ModulesPath 'DFCA.Snippets.psm1') -Force

Describe 'DFCA v2 Security Layer' {
    It 'detects hardcoded AWS keys, GitHub tokens, Bearer tokens, and inline URI passwords' {
        $aws   = @(Test-DFCAContainsSecret -Text 'aws configure set aws_access_key_id AKIAIOSFODNN7EXAMPLE')
        $gh    = @(Test-DFCAContainsSecret -Text 'curl -u user:ghp_1234567890abcdef1234567890abcdef https://api.github.com')
        $uri   = @(Test-DFCAContainsSecret -Text 'psql postgres://admin:Sup3rS3cret@db.internal:5432/prod')
        $bear  = @(Test-DFCAContainsSecret -Text 'curl -H "Authorization: Bearer eyJhbGciOiJIUzI1NiJ9.abcdef123456"')

        $aws.Count  | Should BeGreaterThan 0
        $gh.Count   | Should BeGreaterThan 0
        $uri.Count  | Should BeGreaterThan 0
        $bear.Count | Should BeGreaterThan 0
    }

    It 'does not flag commands using {{placeholders}}' {
        $clean1 = @(Test-DFCAContainsSecret -Text 'curl -H "Authorization: Bearer {{secret:api_token}}" https://api.example.com')
        $clean2 = @(Test-DFCAContainsSecret -Text 'psql postgres://admin:{{secret:db_pass}}@localhost/app')
        $clean3 = @(Test-DFCAContainsSecret -Text 'docker exec -it {{container}} /bin/bash')

        $clean1.Count | Should Be 0
        $clean2.Count | Should Be 0
        $clean3.Count | Should Be 0
    }

    It 'renders malicious metacharacters safely in DFCA.Preview.ps1 without executing them' {
        $tmpDir = Join-Path ([System.IO.Path]::GetTempPath()) "dfca-test-$([guid]::NewGuid().ToString('N'))"
        New-Item -Path $tmpDir -ItemType Directory -Force | Out-Null
        try {
            $markerFile = Join-Path $tmpDir 'pwned.txt'
            $evilCmd    = "echo ok & New-Item -Path '$markerFile' -ItemType File | findstr %PATH% `$(whoami)"
            $snapPath   = Join-Path $tmpDir 'snap.json'

            $snips = @(
                [PSCustomObject]@{
                    Category    = 'security'
                    Name        = 'Injection Test'
                    Command     = $evilCmd
                    Description = 'Verify preview never executes command text'
                    Tags        = 'test, security'
                    Source      = 'snippets.yaml'
                    IsSecret    = $false
                }
            )
            ConvertTo-Json -InputObject @($snips) -Depth 4 | Set-Content -Path $snapPath -Encoding utf8

            $previewScript = Join-Path $script:ModulesPath 'DFCA.Preview.ps1'
            $output = (& $previewScript -Index 0 -SnapshotPath $snapPath) -join "`n"

            Test-Path $markerFile | Should Be $false
            $output | Should Match 'Injection Test'
            $output | Should Match 'Verify preview never executes command text'
            $output | Should Match 'test, security'
        }
        finally {
            Remove-Item -Path $tmpDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    It 'round-trips snippets through Windows DPAPI encrypted vault' {
        if (-not (Test-DFCAVaultSupported)) {
            return
        }

        $tmpDir = Join-Path ([System.IO.Path]::GetTempPath()) "dfca-vault-$([guid]::NewGuid().ToString('N'))"
        New-Item -Path $tmpDir -ItemType Directory -Force | Out-Null
        try {
            $saved = Save-DFCASnippet -DataPath $tmpDir -Name 'Prod SSH' -Command 'ssh admin@10.0.0.5 -i C:\keys\prod.pem' -Category 'ssh' -Tags 'prod,ssh' -Description 'Production bastion' -Vault
            $saved | Should Be $true

            $vaultFile = Join-Path $tmpDir 'secrets.yaml.enc'
            Test-Path $vaultFile | Should Be $true

            # Verify plaintext command is NOT readable in raw vault file
            $rawCipher = Get-Content -Path $vaultFile -Raw
            $rawCipher | Should Not Match '10\.0\.0\.5'

            # Verify decryption via Get-DFCASnippets
            $loaded = @(Get-DFCASnippets -DataPath $tmpDir -IncludeVault $true)
            $loaded.Count       | Should Be 1
            $loaded[0].Name     | Should Be 'Prod SSH'
            $loaded[0].IsSecret | Should Be $true
            $loaded[0].Command  | Should Be 'ssh admin@10.0.0.5 -i C:\keys\prod.pem'

            # Verify removal from vault
            $removed = Remove-DFCASnippet -DataPath $tmpDir -Name 'Prod SSH' -Vault
            $removed | Should Be $true
            $after = @(Get-DFCASnippets -DataPath $tmpDir -IncludeVault $true)
            $after.Count | Should Be 0
        }
        finally {
            Remove-Item -Path $tmpDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

Describe 'DFCA v2 Atomic YAML CRUD & Multi-File Support' {
    It 'round-trips Windows backslashes, quotes, colons, and $ without corruption and creates .bak' {
        $tmpDir = Join-Path ([System.IO.Path]::GetTempPath()) "dfca-yaml-$([guid]::NewGuid().ToString('N'))"
        New-Item -Path $tmpDir -ItemType Directory -Force | Out-Null
        try {
            $trickyCmd = 'Get-ChildItem "C:\Users\Test\My Folder" | Where-Object { $_.Name -match "^foo:bar$" }'
            $ok1 = Save-DFCASnippet -DataPath $tmpDir -Name 'First: Tricky' -Command $trickyCmd -Category 'files' -Tags 'ps, regex' -Description 'Has "quotes" and C:\paths' -Force
            $ok1 | Should Be $true

            $ok2 = Save-DFCASnippet -DataPath $tmpDir -Name 'Second Snippet' -Command 'echo hello' -Category 'general' -Force
            $ok2 | Should Be $true

            # Duplicate check must catch the FIRST snippet (was broken in v1!)
            $dup = Save-DFCASnippet -DataPath $tmpDir -Name 'First: Tricky' -Command 'echo dup' -Force
            $dup | Should Be $false

            # Backup file should exist after second atomic write
            Test-Path (Join-Path $tmpDir 'snippets.yaml.bak') | Should Be $true

            $loaded = @(Get-DFCASnippets -DataPath $tmpDir -IncludeVault $false)
            $loaded.Count | Should Be 2
            $first = $loaded | Where-Object { $_.Name -eq 'First: Tricky' }
            $first.Command     | Should Be $trickyCmd
            $first.Description | Should Be 'Has "quotes" and C:\paths'

            # Remove from a secondary pack file
            $okPack = Save-DFCASnippet -DataPath $tmpDir -Name 'Docker Clean' -Command 'docker system prune -af' -Category 'docker' -SourceFile 'docker.yaml' -Force
            $okPack | Should Be $true
            $rmPack = Remove-DFCASnippet -DataPath $tmpDir -Name 'Docker Clean' -SourceFile 'docker.yaml'
            $rmPack | Should Be $true
        }
        finally {
            Remove-Item -Path $tmpDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

Describe 'DFCA v2 Smart & Secret Placeholders' {
    It 'parses standard, default, choice, and secret placeholder tokens' {
        $t1 = ConvertFrom-DFCAPlaceholderToken -Inner 'container'
        $t1.Name     | Should Be 'container'
        $t1.IsSecret | Should Be $false

        $t2 = ConvertFrom-DFCAPlaceholderToken -Inner 'port:8080'
        $t2.Name    | Should Be 'port'
        $t2.Default | Should Be '8080'

        $t3 = ConvertFrom-DFCAPlaceholderToken -Inner 'env|dev,staging,prod'
        $t3.Name          | Should Be 'env'
        $t3.Choices.Count | Should Be 3
        $t3.Choices[1]    | Should Be 'staging'

        $t4 = ConvertFrom-DFCAPlaceholderToken -Inner 'secret:my_val'
        $t4.Name     | Should Be 'my_val'
        $t4.IsSecret | Should Be $true

        $t5 = ConvertFrom-DFCAPlaceholderToken -Inner 'db_password'
        $t5.IsSecret | Should Be $true
    }

    It 'preserves literal $ characters in values and masks secret tokens' {
        $cmd = 'curl -H "Authorization: Bearer {{secret:api_token}}" http://localhost:{{port:8080}}/{{path}}'
        $res = Resolve-DFCAPlaceholders -Command $cmd -Values @{
            api_token = 'p@$$1$HOME'
            port      = '3000'
            path      = '$1/test'
        } -Quiet

        $res.HasSecrets    | Should Be $true
        $res.Command       | Should Be 'curl -H "Authorization: Bearer p@$$1$HOME" http://localhost:3000/$1/test'
        $res.MaskedCommand | Should Be 'curl -H "Authorization: Bearer ********" http://localhost:3000/$1/test'
    }
}

Describe 'DFCA v2 Frecency State' {
    It 'ranks frequently and recently used snippets first' {
        $tmpDir = Join-Path ([System.IO.Path]::GetTempPath()) "dfca-state-$([guid]::NewGuid().ToString('N'))"
        New-Item -Path $tmpDir -ItemType Directory -Force | Out-Null
        try {
            $s1 = [PSCustomObject]@{ Name = 'Alpha'; Source = 'snippets.yaml'; Category = 'a'; Command = 'a' }
            $s2 = [PSCustomObject]@{ Name = 'Beta';  Source = 'snippets.yaml'; Category = 'b'; Command = 'b' }
            $s3 = [PSCustomObject]@{ Name = 'Gamma'; Source = 'snippets.yaml'; Category = 'c'; Command = 'c' }

            $k3 = Get-DFCASnippetKey -Snippet $s3
            $k2 = Get-DFCASnippetKey -Snippet $s2
            Update-DFCASnippetUsage -DataPath $tmpDir -SnippetKey $k3
            Update-DFCASnippetUsage -DataPath $tmpDir -SnippetKey $k3
            Update-DFCASnippetUsage -DataPath $tmpDir -SnippetKey $k2

            $sorted = @(Get-DFCAFrecencySortedSnippets -Snippets @($s1, $s2, $s3) -DataPath $tmpDir)
            $sorted[0].Name | Should Be 'Gamma'
            $sorted[1].Name | Should Be 'Beta'
            $sorted[2].Name | Should Be 'Alpha'
        }
        finally {
            Remove-Item -Path $tmpDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

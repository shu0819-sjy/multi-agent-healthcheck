#Requires -Version 5.1

BeforeAll {
    $script:RepoRoot = Split-Path -Parent $PSScriptRoot
    $script:HealthcheckPath = Join-Path $script:RepoRoot 'healthcheck.ps1'
    $script:FakeShimDir = Join-Path $TestDrive 'shared-shims'
    New-Item -ItemType Directory -Path $script:FakeShimDir -Force | Out-Null
    Set-Content -LiteralPath (Join-Path $script:FakeShimDir 'okcli.cmd') -Value "@echo off`r`necho okcli 1.0.0" -Encoding ASCII
}

Describe 'multi-agent-healthcheck' {
    Context 'Config validation' {
        It 'exits with code 2 when config file does not exist' {
            $missing = Join-Path $TestDrive 'does-not-exist.json'
            $proc = Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe') `
                -ArgumentList "-NoProfile -NonInteractive -ExecutionPolicy Bypass -File `"$script:HealthcheckPath`" -ConfigPath `"$missing`"" `
                -Wait -PassThru -NoNewWindow
            $proc.ExitCode | Should -Be 2
        }

        It 'exits with code 2 when config is not valid JSON' {
            $cfg = Join-Path $TestDrive 'invalid.json'
            Set-Content -LiteralPath $cfg -Value '{ invalid json' -Encoding UTF8
            $proc = Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe') `
                -ArgumentList "-NoProfile -NonInteractive -ExecutionPolicy Bypass -File `"$script:HealthcheckPath`" -ConfigPath `"$cfg`"" `
                -Wait -PassThru -NoNewWindow
            $proc.ExitCode | Should -Be 2
        }

        It 'reports NOT_INSTALLED and ABNORMAL for a missing command' {
            $cfg = Join-Path $TestDrive 'missing-cmd.json'
            @(@{ Name = 'ghost'; Command = 'definitely-not-a-real-cli-xyz987'; SyncPairs = @() }) |
                ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $cfg -Encoding UTF8

            $result = @(& $script:HealthcheckPath -ConfigPath $cfg -PassThru)
            $result.Count | Should -Be 1
            $result[0].Version | Should -Be 'NOT_INSTALLED'
            $result[0].ConfigSync | Should -Be 'N/A'
            $result[0].Status | Should -Be 'ABNORMAL'
        }
    }

    Context 'ConfigSync SHA-256 checks' {
        It 'reports OK when primary and sync files match' {
            $primary = Join-Path $TestDrive 'primary.yaml'
            $sync = Join-Path $TestDrive 'sync.yaml'
            Set-Content -LiteralPath $primary -Value "model: demo`n" -Encoding UTF8
            Set-Content -LiteralPath $sync -Value "model: demo`n" -Encoding UTF8

            $oldPath = $env:PATH
            try {
                $env:PATH = "$script:FakeShimDir;$oldPath"
                $cfg = Join-Path $TestDrive 'sync-ok.json'
                @(@{
                    Name = 'okcli'
                    Command = 'okcli.cmd'
                    SyncPairs = @(@{ Label = 'config.yaml'; Primary = $primary; Sync = $sync })
                }) | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $cfg -Encoding UTF8

                $result = @(& $script:HealthcheckPath -ConfigPath $cfg -PassThru)
                $result[0].Version | Should -Be '1.0.0'
                $result[0].ConfigSync | Should -Be 'OK (config.yaml)'
                $result[0].Status | Should -Be 'OK'
            } finally {
                $env:PATH = $oldPath
            }
        }

        It 'reports hash_mismatch and ABNORMAL when files differ' {
            $primary = Join-Path $TestDrive 'primary-a.yaml'
            $sync = Join-Path $TestDrive 'sync-b.yaml'
            Set-Content -LiteralPath $primary -Value "model: new`n" -Encoding UTF8
            Set-Content -LiteralPath $sync -Value "model: old`n" -Encoding UTF8

            $cfg = Join-Path $TestDrive 'sync-mismatch.json'
            @(@{
                Name = 'powershell'
                Command = 'powershell.exe'
                SyncPairs = @(@{ Label = 'config.yaml'; Primary = $primary; Sync = $sync })
            }) | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $cfg -Encoding UTF8

            $result = & $script:HealthcheckPath -ConfigPath $cfg -PassThru
            $result[0].ConfigSync | Should -Match 'hash_mismatch'
            $result[0].Status | Should -Be 'ABNORMAL'
        }

        It 'reports primary_missing and sync_missing accurately' {
            $onlyPrimary = Join-Path $TestDrive 'only-primary.yaml'
            $missingFile = Join-Path $TestDrive 'missing.yaml'
            Set-Content -LiteralPath $onlyPrimary -Value "x: 1`n" -Encoding UTF8

            $cfg = Join-Path $TestDrive 'sync-missing.json'
            @(@{
                Name = 'powershell'
                Command = 'powershell.exe'
                SyncPairs = @(
                    @{ Label = 'p'; Primary = $missingFile; Sync = $onlyPrimary },
                    @{ Label = 's'; Primary = $onlyPrimary; Sync = $missingFile }
                )
            }) | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $cfg -Encoding UTF8

            $result = & $script:HealthcheckPath -ConfigPath $cfg -PassThru
            $result[0].ConfigSync | Should -Match 'p:primary_missing'
            $result[0].ConfigSync | Should -Match 's:sync_missing'
            $result[0].Status | Should -Be 'ABNORMAL'
        }
    }

    Context 'Version probing' {
        It 'probes a sibling .cmd wrapper instead of a .ps1 shim' {
            $shimDir = Join-Path $TestDrive 'shims'
            New-Item -ItemType Directory -Path $shimDir -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $shimDir 'fakecli.ps1') -Value 'throw "should not run ps1"' -Encoding UTF8
            Set-Content -LiteralPath (Join-Path $shimDir 'fakecli.cmd') -Value "@echo off`r`necho fakecli 2.3.4" -Encoding ASCII

            $oldPath = $env:PATH
            try {
                $env:PATH = "$shimDir;$oldPath"
                $cfg = Join-Path $TestDrive 'shim.json'
                @(@{ Name = 'fakecli'; Command = 'fakecli.ps1'; SyncPairs = @() }) |
                    ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $cfg -Encoding UTF8

                $result = @(& $script:HealthcheckPath -ConfigPath $cfg -PassThru)
                $result[0].Version | Should -Be '2.3.4'
                $result[0].Status | Should -Be 'OK'
            } finally {
                $env:PATH = $oldPath
            }
        }

        It 'drains both output streams and handles UTF-8 config under paths with spaces' {
            $shimDir = Join-Path $TestDrive 'tools with spaces'
            New-Item -ItemType Directory -Path $shimDir -Force | Out-Null
            @(
                '@echo off'
                'for /L %%i in (1,1,6000) do @echo fakecli 4.5.6'
                'for /L %%i in (1,1,6000) do @echo diagnostic 1>&2'
            ) | Set-Content -LiteralPath (Join-Path $shimDir 'fakecli.cmd') -Encoding ASCII

            $oldPath = $env:PATH
            try {
                $env:PATH = "$shimDir;$oldPath"
                $cfg = Join-Path $TestDrive '配置 with spaces.json'
                @(@{ Name = '测试引擎'; Command = 'fakecli.cmd'; SyncPairs = @() }) |
                    ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $cfg -Encoding UTF8

                $result = @(& $script:HealthcheckPath -ConfigPath $cfg -ProbeTimeoutMs 5000 -PassThru)
                $result.Count | Should -Be 1
                $result[0].Engine | Should -Be '测试引擎'
                $result[0].Version | Should -Be '4.5.6'
                $result[0].Status | Should -Be 'OK'
            } finally {
                $env:PATH = $oldPath
            }
        }

        It 'returns TIMEOUT and stops the process tree when a version command stalls' {
            $shimDir = Join-Path $TestDrive 'slow shim'
            New-Item -ItemType Directory -Path $shimDir -Force | Out-Null
            @(
                '@echo off'
                '%SystemRoot%\System32\ping.exe -n 20 127.0.0.1 >nul'
            ) | Set-Content -LiteralPath (Join-Path $shimDir 'slowcli.cmd') -Encoding ASCII

            $oldPath = $env:PATH
            try {
                $env:PATH = "$shimDir;$oldPath"
                $cfg = Join-Path $TestDrive 'timeout.json'
                @(@{ Name = 'slowcli'; Command = 'slowcli.cmd'; SyncPairs = @() }) |
                    ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $cfg -Encoding UTF8

                $result = @(& $script:HealthcheckPath -ConfigPath $cfg -ProbeTimeoutMs 300 -PassThru)
                $result[0].Version | Should -Be 'TIMEOUT'
                $result[0].Status | Should -Be 'ABNORMAL'
            } finally {
                $env:PATH = $oldPath
            }
        }
    }
}

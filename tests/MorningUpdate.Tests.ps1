#requires -Version 5.1

BeforeAll {
    $script:RepoRoot = Split-Path -Path $PSScriptRoot -Parent
    $script:ModuleManifest = Join-Path $script:RepoRoot 'src\MorningUpdate\MorningUpdate.psd1'
    Import-Module -Name $script:ModuleManifest -Force
}

Describe 'Get-MorningUpdateConfig' {
    It 'loads default config.json and expands environment variables' {
        $cfgPath = Join-Path $script:RepoRoot 'config.json'
        $cfg = Get-MorningUpdateConfig -Path $cfgPath

        $cfg.Winget.Enabled | Should -BeTrue
        $cfg.Winget.SkipIfRunning['Microsoft.Teams'] | Should -Be 'ms-teams'
        $cfg.Retry.MaxRetries | Should -Be 2
        $cfg.Logging.RetentionDays | Should -Be 30
        $cfg.Tools.Count | Should -BeGreaterOrEqual 2
        $cfg.Tools[0].File | Should -Not -Match '%ProgramFiles%'
    }

    It 'throws on invalid JSON' {
        $badPath = Join-Path $TestDrive 'bad.json'
        Set-Content -LiteralPath $badPath -Value '{ invalid json' -Encoding UTF8
        { Get-MorningUpdateConfig -Path $badPath } | Should -Throw
    }

    It 'throws when config file does not exist' {
        $missing = Join-Path $TestDrive 'missing.json'
        { Get-MorningUpdateConfig -Path $missing } | Should -Throw
    }
}

Describe 'Get-WingetUpgradeIds' {
    It 'extracts unique winget package IDs and ignores headers/footers' {
        $sampleLines = @(
            'Name                     Id                          Version   Available Source',
            '-------------------------------------------------------------------------------',
            'Git                      Git.Git                     2.45.0    2.47.1    winget',
            'Microsoft Teams          Microsoft.Teams             24.1.0    24.2.0    winget',
            'Git Duplicate            Git.Git                     2.45.0    2.47.1    winget',
            'Zoom Workplace           Zoom.Zoom.EXE               < 6.0.0   6.2.1     winget',
            '3 upgrades available.'
        )

        $ids = @(Get-WingetUpgradeIds -Lines $sampleLines)
        $ids.Count | Should -Be 3
        $ids | Should -Contain 'Git.Git'
        $ids | Should -Contain 'Microsoft.Teams'
        $ids | Should -Contain 'Zoom.Zoom.EXE'
    }

    It 'returns empty array when no upgrades exist' {
        $ids = @(Get-WingetUpgradeIds -Lines @('No installed package found matching input criteria.'))
        $ids.Count | Should -Be 0
    }
}

Describe 'Invoke-CommandWithRetry' {
    It 'succeeds on first attempt without retrying' {
        InModuleScope MorningUpdate {
            Mock Invoke-ExternalCommand {
                [pscustomobject]@{ Code = 0; Lines = @('ok'); DurationMs = 15 }
            }

            $res = Invoke-CommandWithRetry -FilePath 'winget.exe' -Arguments '--version' -MaxRetries 2 -BaseDelaySeconds 0
            $res.Code | Should -Be 0
            $res.Attempts | Should -Be 1
            Should -Invoke Invoke-ExternalCommand -Times 1 -Exactly
        }
    }

    It 'retries transient failures and succeeds on second attempt' {
        InModuleScope MorningUpdate {
            $script:CallCount = 0
            Mock Invoke-ExternalCommand {
                $script:CallCount++
                if ($script:CallCount -eq 1) {
                    return [pscustomobject]@{ Code = 1; Lines = @('transient network error'); DurationMs = 20 }
                }
                return [pscustomobject]@{ Code = 0; Lines = @('upgraded'); DurationMs = 30 }
            }

            $res = Invoke-CommandWithRetry -FilePath 'winget.exe' -Arguments 'upgrade' -MaxRetries 2 -BaseDelaySeconds 0
            $res.Code | Should -Be 0
            $res.Attempts | Should -Be 2
            Should -Invoke Invoke-ExternalCommand -Times 2 -Exactly
        }
    }

    It 'stops after MaxRetries and returns last failure' {
        InModuleScope MorningUpdate {
            Mock Invoke-ExternalCommand {
                [pscustomobject]@{ Code = 'timeout'; Lines = @('timed out'); DurationMs = 500 }
            }

            $res = Invoke-CommandWithRetry -FilePath 'winget.exe' -Arguments 'upgrade' -MaxRetries 2 -BaseDelaySeconds 0
            $res.Code | Should -Be 'timeout'
            $res.Attempts | Should -Be 3
            Should -Invoke Invoke-ExternalCommand -Times 3 -Exactly
        }
    }
}

Describe 'Write-StructuredLog & Remove-ExpiredLogs' {
    It 'writes valid JSONL records and plain text log lines' {
        $textLog = Join-Path $TestDrive 'update-test.log'
        $jsonlLog = Join-Path $TestDrive 'update-test.jsonl'

        Write-StructuredLog -Message '테스트 메시지' -Level 'INFO' -Event 'unit_test' `
            -Data @{ id = 'Git.Git'; attempts = 1 } `
            -TextLogPath $textLog -JsonlLogPath $jsonlLog -Quiet

        Test-Path -LiteralPath $textLog | Should -BeTrue
        Test-Path -LiteralPath $jsonlLog | Should -BeTrue

        $parsed = (Get-Content -LiteralPath $jsonlLog -Raw -Encoding UTF8).Trim() | ConvertFrom-Json
        $parsed.level | Should -Be 'INFO'
        $parsed.event | Should -Be 'unit_test'
        $parsed.data.id | Should -Be 'Git.Git'
    }

    It 'removes expired update logs while preserving recent logs and unrelated files' {
        $logDir = Join-Path $TestDrive 'retention_logs'
        New-Item -ItemType Directory -Force -Path $logDir | Out-Null

        $oldLog = Join-Path $logDir 'update-2025-01-01_070000.log'
        $oldJsonl = Join-Path $logDir 'update-2025-01-01_070000.jsonl'
        $freshJsonl = Join-Path $logDir 'update-2026-12-30_070000.jsonl'
        $unrelated = Join-Path $logDir 'notes.txt'

        Set-Content -LiteralPath $oldLog -Value 'old'
        Set-Content -LiteralPath $oldJsonl -Value '{}'
        Set-Content -LiteralPath $freshJsonl -Value '{}'
        Set-Content -LiteralPath $unrelated -Value 'keep'

        $oldDate = (Get-Date).AddDays(-45)
        (Get-Item -LiteralPath $oldLog).LastWriteTime = $oldDate
        (Get-Item -LiteralPath $oldJsonl).LastWriteTime = $oldDate
        (Get-Item -LiteralPath $unrelated).LastWriteTime = $oldDate

        $removed = Remove-ExpiredLogs -LogDirectory $logDir -RetentionDays 30
        $removed | Should -Be 2
        Test-Path -LiteralPath $oldLog | Should -BeFalse
        Test-Path -LiteralPath $oldJsonl | Should -BeFalse
        Test-Path -LiteralPath $freshJsonl | Should -BeTrue
        Test-Path -LiteralPath $unrelated | Should -BeTrue
    }
}

Describe 'Invoke-MorningUpdate workflow' {
    It 'skips excluded and running apps, upgrades eligible packages, and writes JSONL logs' {
        InModuleScope MorningUpdate {
            $workDir = Join-Path $TestDrive 'run_workflow'
            New-Item -ItemType Directory -Force -Path $workDir | Out-Null

            $config = [pscustomobject]@{
                Winget  = [pscustomobject]@{
                    Enabled               = $true
                    ListTimeoutMinutes    = 5
                    UpgradeTimeoutMinutes = 10
                    Exclude               = @('Excluded.App')
                    SkipIfRunning         = @{ 'Microsoft.Teams' = 'ms-teams' }
                }
                Tools   = @()
                Retry   = [pscustomobject]@{ MaxRetries = 1; BaseDelaySeconds = 0 }
                Logging = [pscustomobject]@{
                    Directory     = 'logs'
                    RetentionDays = 30
                    WriteTextLog  = $true
                    WriteJsonlLog = $true
                }
            }

            Mock Invoke-CommandWithRetry {
                param($Arguments)
                if ($Arguments -like 'upgrade --source winget*') {
                    return [pscustomobject]@{
                        Code       = 0
                        Lines      = @(
                            'Git               Git.Git         2.45.0  2.47.1  winget',
                            'Teams             Microsoft.Teams 24.1.0  24.2.0  winget',
                            'Excluded App      Excluded.App    1.0.0   2.0.0   winget'
                        )
                        DurationMs = 50
                        Attempts   = 1
                    }
                }
                return [pscustomobject]@{ Code = 0; Lines = @('Successfully installed'); DurationMs = 100; Attempts = 1 }
            }

            Mock Test-TargetProcessRunning {
                param($ProcessName)
                return ($ProcessName -eq 'ms-teams')
            }

            $summary = Invoke-MorningUpdate -Config $config -BaseDirectory $workDir -Quiet
            $summary.ExitCode | Should -Be 0
            $summary.FailedCount | Should -Be 0
            $summary.Upgraded | Should -Contain 'Git.Git'
            $summary.Skipped | Should -Contain 'Excluded.App'
            $summary.Skipped | Should -Contain 'Microsoft.Teams'
            Test-Path -LiteralPath $summary.JsonlLogPath | Should -BeTrue
        }
    }
}

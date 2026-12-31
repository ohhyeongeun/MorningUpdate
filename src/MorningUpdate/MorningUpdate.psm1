Set-StrictMode -Version Latest

function ConvertTo-HashtableCompat {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        $InputObject
    )

    $result = @{}
    if ($null -eq $InputObject) {
        return $result
    }
    if ($InputObject -is [System.Collections.IDictionary]) {
        foreach ($key in $InputObject.Keys) {
            $result[$key] = $InputObject[$key]
        }
        return $result
    }
    foreach ($prop in $InputObject.PSObject.Properties) {
        $result[$prop.Name] = $prop.Value
    }
    return $result
}

function Get-MorningUpdateConfig {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Path
    )

    if (-not (Test-Path -LiteralPath $Path)) {
        throw "Configuration file not found: $Path"
    }

    $rawText = Get-Content -LiteralPath $Path -Raw -Encoding UTF8
    try {
        $parsed = $rawText | ConvertFrom-Json
    } catch {
        throw "Invalid JSON in configuration file '$Path': $($_.Exception.Message)"
    }

    $wingetRaw = if ($parsed.PSObject.Properties['winget']) { $parsed.winget } else { $null }
    $retryRaw = if ($parsed.PSObject.Properties['retry']) { $parsed.retry } else { $null }
    $loggingRaw = if ($parsed.PSObject.Properties['logging']) { $parsed.logging } else { $null }

    $skipMap = @{}
    if ($null -ne $wingetRaw -and $wingetRaw.PSObject.Properties['skipIfRunning'] -and $null -ne $wingetRaw.skipIfRunning) {
        $skipMap = ConvertTo-HashtableCompat -InputObject $wingetRaw.skipIfRunning
    }

    $excludeList = @()
    if ($null -ne $wingetRaw -and $wingetRaw.PSObject.Properties['exclude'] -and $null -ne $wingetRaw.exclude) {
        $excludeList = @($wingetRaw.exclude | ForEach-Object { [string]$_ })
    }

    $tools = @()
    if ($parsed.PSObject.Properties['tools'] -and $null -ne $parsed.tools) {
        foreach ($tool in $parsed.tools) {
            $expandedFile = [System.Environment]::ExpandEnvironmentVariables([string]$tool.file)
            $enabled = if ($tool.PSObject.Properties['enabled']) { [bool]$tool.enabled } else { $true }
            $timeout = if ($tool.PSObject.Properties['timeoutMinutes']) { [int]$tool.timeoutMinutes } else { 10 }
            $tools += [pscustomobject]@{
                Name           = [string]$tool.name
                File           = $expandedFile
                RunArgs        = [string]$tool.runArgs
                DryRunArgs     = [string]$tool.dryRunArgs
                TimeoutMinutes = $timeout
                Enabled        = $enabled
            }
        }
    }

    return [pscustomobject]@{
        Winget  = [pscustomobject]@{
            Enabled               = if ($null -ne $wingetRaw -and $wingetRaw.PSObject.Properties['enabled']) { [bool]$wingetRaw.enabled } else { $true }
            ListTimeoutMinutes    = if ($null -ne $wingetRaw -and $wingetRaw.PSObject.Properties['listTimeoutMinutes']) { [int]$wingetRaw.listTimeoutMinutes } else { 5 }
            UpgradeTimeoutMinutes = if ($null -ne $wingetRaw -and $wingetRaw.PSObject.Properties['upgradeTimeoutMinutes']) { [int]$wingetRaw.upgradeTimeoutMinutes } else { 20 }
            Exclude               = $excludeList
            SkipIfRunning         = $skipMap
        }
        Tools   = $tools
        Retry   = [pscustomobject]@{
            MaxRetries       = if ($null -ne $retryRaw -and $retryRaw.PSObject.Properties['maxRetries']) { [int]$retryRaw.maxRetries } else { 2 }
            BaseDelaySeconds = if ($null -ne $retryRaw -and $retryRaw.PSObject.Properties['baseDelaySeconds']) { [int]$retryRaw.baseDelaySeconds } else { 3 }
        }
        Logging = [pscustomobject]@{
            Directory     = if ($null -ne $loggingRaw -and $loggingRaw.PSObject.Properties['directory']) { [string]$loggingRaw.directory } else { 'logs' }
            RetentionDays = if ($null -ne $loggingRaw -and $loggingRaw.PSObject.Properties['retentionDays']) { [int]$loggingRaw.retentionDays } else { 30 }
            WriteTextLog  = if ($null -ne $loggingRaw -and $loggingRaw.PSObject.Properties['writeTextLog']) { [bool]$loggingRaw.writeTextLog } else { $true }
            WriteJsonlLog = if ($null -ne $loggingRaw -and $loggingRaw.PSObject.Properties['writeJsonlLog']) { [bool]$loggingRaw.writeJsonlLog } else { $true }
        }
    }
}

function Write-StructuredLog {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidAssignmentToAutomaticVariable', 'Event', Justification = 'Preserves public -Event parameter name for callers.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Message,

        [ValidateSet('INFO', 'WARN', 'ERROR')]
        [string]$Level = 'INFO',

        [string]$Event = 'log',

        [hashtable]$Data = @{},

        [string]$TextLogPath,

        [string]$JsonlLogPath,

        [switch]$Quiet
    )

    $now = Get-Date
    $textLine = '{0:HH:mm:ss} [{1}] {2}' -f $now, $Level, $Message

    if ($TextLogPath) {
        Add-Content -LiteralPath $TextLogPath -Value $textLine -Encoding UTF8
    }

    if ($JsonlLogPath) {
        $record = [ordered]@{
            timestamp = $now.ToString('o')
            level     = $Level
            event     = $Event
            message   = $Message
            data      = $Data
        }
        $jsonLine = $record | ConvertTo-Json -Compress -Depth 6
        Add-Content -LiteralPath $JsonlLogPath -Value $jsonLine -Encoding UTF8
    }

    if (-not $Quiet) {
        Write-Output $textLine
    }
}

function Get-WingetUpgradeIds {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Preserves exported module function name.')]
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()]
        [string[]]$Lines = @()
    )

    $pattern = '\s([A-Za-z][\w+-]*(?:\.[\w+-]+)+)\s+(?:[<>]\s*)?v?\d.*\s\S+(?:\s+winget)?\s*$'
    $ids = New-Object System.Collections.Generic.List[string]
    $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)

    foreach ($line in $Lines) {
        if ($line -and ($line -match $pattern)) {
            $candidate = $Matches[1]
            if ($seen.Add($candidate)) {
                $ids.Add($candidate)
            }
        }
    }

    return $ids.ToArray()
}

function Test-TargetProcessRunning {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$ProcessName
    )

    return [bool](Get-Process -Name $ProcessName -ErrorAction SilentlyContinue)
}

function Invoke-ExternalCommand {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$FilePath,

        [string]$Arguments = '',

        [int]$TimeoutMinutes = 10
    )

    $stdoutFile = [System.IO.Path]::GetTempFileName()
    $stderrFile = [System.IO.Path]::GetTempFileName()
    $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()

    try {
        $proc = Start-Process -FilePath $FilePath `
            -ArgumentList $Arguments `
            -PassThru `
            -WindowStyle Hidden `
            -RedirectStandardOutput $stdoutFile `
            -RedirectStandardError $stderrFile

        $null = $proc.Handle
        if ($proc.WaitForExit($TimeoutMinutes * 60000)) {
            $proc.WaitForExit()
            $code = $proc.ExitCode
        } else {
            & taskkill.exe /PID $proc.Id /T /F 2>&1 | Out-Null
            $code = 'timeout'
        }

        $outLines = if (Test-Path -LiteralPath $stdoutFile) { @(Get-Content -LiteralPath $stdoutFile -Encoding UTF8) } else { @() }
        $errLines = if (Test-Path -LiteralPath $stderrFile) { @(Get-Content -LiteralPath $stderrFile -Encoding UTF8) } else { @() }
        $combined = @($outLines + $errLines | Where-Object { $_ -and $_.Trim() })

        $stopwatch.Stop()
        return [pscustomobject]@{
            Code       = $code
            Lines      = $combined
            DurationMs = [int]$stopwatch.ElapsedMilliseconds
        }
    } catch {
        $stopwatch.Stop()
        return [pscustomobject]@{
            Code       = 'error'
            Lines      = @($_.Exception.Message)
            DurationMs = [int]$stopwatch.ElapsedMilliseconds
        }
    } finally {
        Remove-Item -LiteralPath $stdoutFile, $stderrFile -ErrorAction SilentlyContinue
    }
}

function Invoke-CommandWithRetry {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$FilePath,

        [string]$Arguments = '',

        [int]$TimeoutMinutes = 10,

        [int]$MaxRetries = 2,

        [int]$BaseDelaySeconds = 3
    )

    $attempt = 0
    $lastResult = $null

    while ($attempt -le $MaxRetries) {
        $attempt++
        $lastResult = Invoke-ExternalCommand -FilePath $FilePath -Arguments $Arguments -TimeoutMinutes $TimeoutMinutes
        if ($lastResult.Code -eq 0) {
            break
        }
        if ($attempt -le $MaxRetries -and $BaseDelaySeconds -gt 0) {
            $delay = [int]($BaseDelaySeconds * [Math]::Pow(2, $attempt - 1))
            Start-Sleep -Seconds $delay
        }
    }

    return [pscustomobject]@{
        Code       = $lastResult.Code
        Lines      = @($lastResult.Lines)
        DurationMs = $lastResult.DurationMs
        Attempts   = $attempt
    }
}

function Remove-ExpiredLogs {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Preserves exported module function name.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$LogDirectory,

        [int]$RetentionDays = 30
    )

    if (-not (Test-Path -LiteralPath $LogDirectory)) {
        return 0
    }

    $cutoff = (Get-Date).AddDays(-$RetentionDays)
    $patterns = @('update-*.log', 'update-*.jsonl')
    $removed = 0

    foreach ($pattern in $patterns) {
        $expired = Get-ChildItem -LiteralPath $LogDirectory -Filter $pattern -File -ErrorAction SilentlyContinue |
            Where-Object { $_.LastWriteTime -lt $cutoff }
        foreach ($file in $expired) {
            Remove-Item -LiteralPath $file.FullName -Force -ErrorAction SilentlyContinue
            $removed++
        }
    }

    return $removed
}

function Invoke-MorningUpdate {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [psobject]$Config,

        [Parameter(Mandatory)]
        [string]$BaseDirectory,

        [switch]$DryRun,

        [switch]$Quiet
    )

    $logDir = if ([System.IO.Path]::IsPathRooted($Config.Logging.Directory)) {
        $Config.Logging.Directory
    } else {
        Join-Path $BaseDirectory $Config.Logging.Directory
    }
    New-Item -ItemType Directory -Force -Path $logDir | Out-Null

    $stamp = '{0:yyyy-MM-dd_HHmmss}' -f (Get-Date)
    $textLogPath = if ($Config.Logging.WriteTextLog) { Join-Path $logDir "update-$stamp.log" } else { $null }
    $jsonlLogPath = if ($Config.Logging.WriteJsonlLog) { Join-Path $logDir "update-$stamp.jsonl" } else { $null }

    $logParams = @{
        TextLogPath  = $textLogPath
        JsonlLogPath = $jsonlLogPath
        Quiet        = [bool]$Quiet
    }

    $failed = 0
    $upgraded = New-Object System.Collections.Generic.List[string]
    $skipped = New-Object System.Collections.Generic.List[string]
    $failedTargets = New-Object System.Collections.Generic.List[string]

    Write-StructuredLog @logParams -Event 'run_start' -Message "시작 (DryRun=$DryRun)" -Data @{ dryRun = [bool]$DryRun }

    # 1. winget packages
    if ($Config.Winget.Enabled) {
        $listResult = Invoke-CommandWithRetry `
            -FilePath 'winget.exe' `
            -Arguments 'upgrade --source winget --accept-source-agreements --disable-interactivity' `
            -TimeoutMinutes $Config.Winget.ListTimeoutMinutes `
            -MaxRetries $Config.Retry.MaxRetries `
            -BaseDelaySeconds $Config.Retry.BaseDelaySeconds

        $ids = @(Get-WingetUpgradeIds -Lines $listResult.Lines)
        Write-StructuredLog @logParams -Event 'winget_list' `
            -Message "winget 목록 종료 코드 $($listResult.Code), 대상 $($ids.Count)개: $($ids -join ', ')" `
            -Data @{ exitCode = $listResult.Code; attempts = $listResult.Attempts; count = $ids.Count; ids = $ids }

        if ($listResult.Code -in @('timeout', 'error')) {
            $failed++
            $failedTargets.Add('winget:list')
        }

        foreach ($id in $ids) {
            if ($id -in $Config.Winget.Exclude) {
                $skipped.Add($id)
                Write-StructuredLog @logParams -Event 'winget_excluded' -Message "제외: $id" -Data @{ id = $id; reason = 'exclude' }
                continue
            }

            $procName = $Config.Winget.SkipIfRunning[$id]
            if ($procName -and (Test-TargetProcessRunning -ProcessName $procName)) {
                $skipped.Add($id)
                Write-StructuredLog @logParams -Event 'winget_skipped_running' -Level 'WARN' `
                    -Message "실행 중이라 건너뜀: $id ($procName)" `
                    -Data @{ id = $id; process = $procName }
                continue
            }

            if ($DryRun) {
                Write-StructuredLog @logParams -Event 'winget_dryrun' -Message "[모의] 업데이트 예정: $id" -Data @{ id = $id }
                continue
            }

            $upgradeArgs = "upgrade --id $id --exact --source winget --silent --accept-package-agreements --accept-source-agreements --disable-interactivity"
            $res = Invoke-CommandWithRetry `
                -FilePath 'winget.exe' `
                -Arguments $upgradeArgs `
                -TimeoutMinutes $Config.Winget.UpgradeTimeoutMinutes `
                -MaxRetries $Config.Retry.MaxRetries `
                -BaseDelaySeconds $Config.Retry.BaseDelaySeconds

            if ($res.Code -eq 0) {
                $upgraded.Add($id)
                Write-StructuredLog @logParams -Event 'winget_upgraded' `
                    -Message "완료: $id (시도 $($res.Attempts)회)" `
                    -Data @{ id = $id; attempts = $res.Attempts; durationMs = $res.DurationMs }
            } else {
                $failed++
                $failedTargets.Add($id)
                $tail = @($res.Lines | Select-Object -Last 5)
                Write-StructuredLog @logParams -Event 'winget_failed' -Level 'ERROR' `
                    -Message "실패($($res.Code)): $id (시도 $($res.Attempts)회)" `
                    -Data @{ id = $id; exitCode = $res.Code; attempts = $res.Attempts; tail = $tail }
            }
        }
    }

    # 2. Additional CLI tools (npm, Claude Code, etc.)
    foreach ($tool in $Config.Tools) {
        if (-not $tool.Enabled) {
            continue
        }
        if (-not (Test-Path -LiteralPath $tool.File)) {
            $skipped.Add($tool.Name)
            Write-StructuredLog @logParams -Event 'tool_missing' -Level 'WARN' `
                -Message "없음: $($tool.Name) ($($tool.File))" `
                -Data @{ tool = $tool.Name; file = $tool.File }
            continue
        }

        $toolArgs = if ($DryRun) { $tool.DryRunArgs } else { $tool.RunArgs }
        $res = Invoke-CommandWithRetry `
            -FilePath $tool.File `
            -Arguments $toolArgs `
            -TimeoutMinutes $tool.TimeoutMinutes `
            -MaxRetries $(if ($DryRun) { 0 } else { $Config.Retry.MaxRetries }) `
            -BaseDelaySeconds $Config.Retry.BaseDelaySeconds

        $tail = @($res.Lines | Select-Object -Last 5)
        $isFailure = (-not $DryRun) -and ($res.Code -ne 0)
        if ($isFailure) {
            $failed++
            $failedTargets.Add($tool.Name)
        } elseif (-not $DryRun) {
            $upgraded.Add($tool.Name)
        }

        Write-StructuredLog @logParams `
            -Event 'tool_complete' `
            -Level $(if ($isFailure) { 'ERROR' } else { 'INFO' }) `
            -Message "$($tool.Name): 종료 코드 $($res.Code) (시도 $($res.Attempts)회)" `
            -Data @{ tool = $tool.Name; exitCode = $res.Code; attempts = $res.Attempts; durationMs = $res.DurationMs; tail = $tail }
    }

    $cleanedCount = Remove-ExpiredLogs -LogDirectory $logDir -RetentionDays $Config.Logging.RetentionDays
    Write-StructuredLog @logParams -Event 'run_finish' `
        -Level $(if ($failed -gt 0) { 'WARN' } else { 'INFO' }) `
        -Message "끝 (실패 ${failed}건, 만료 로그 정리 ${cleanedCount}건)" `
        -Data @{
            failedCount  = $failed
            upgraded     = @($upgraded)
            skipped      = @($skipped)
            failedTarget = @($failedTargets)
            cleanedLogs  = $cleanedCount
        }

    return [pscustomobject]@{
        ExitCode      = if ($failed -gt 0) { 1 } else { 0 }
        FailedCount   = $failed
        Upgraded      = @($upgraded)
        Skipped       = @($skipped)
        FailedTargets = @($failedTargets)
        CleanedLogs   = $cleanedCount
        TextLogPath   = $textLogPath
        JsonlLogPath  = $jsonlLogPath
    }
}

Export-ModuleMember -Function @(
    'Get-MorningUpdateConfig'
    'Write-StructuredLog'
    'Get-WingetUpgradeIds'
    'Test-TargetProcessRunning'
    'Invoke-ExternalCommand'
    'Invoke-CommandWithRetry'
    'Remove-ExpiredLogs'
    'Invoke-MorningUpdate'
)

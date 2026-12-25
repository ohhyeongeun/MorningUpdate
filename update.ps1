# 매일 아침 프로그램 업데이트 (작업 스케줄러: MorningUpdate)
# 모의 실행: powershell -ExecutionPolicy Bypass -File update.ps1 -DryRun
param([switch]$DryRun)

# 업데이트하지 않을 winget ID
$Exclude = @()
# 사용 중이면 강제 종료될 수 있으므로 건너뛸 프로그램 (winget ID = 프로세스 이름)
$SkipIfRunning = @{
    'Google.Antigravity'        = 'Antigravity'
    'Microsoft.Teams'           = 'ms-teams'
    'Microsoft.WindowsTerminal' = 'WindowsTerminal'
    'Zoom.Zoom.EXE'             = 'Zoom'
}

$logDir = Join-Path $PSScriptRoot 'logs'
New-Item -ItemType Directory -Force $logDir | Out-Null
$log = Join-Path $logDir ('update-{0:yyyy-MM-dd_HHmmss}.log' -f (Get-Date))
function Write-Log($m) {
    $line = '{0:HH:mm:ss} {1}' -f (Get-Date), $m
    Add-Content -LiteralPath $log -Value $line -Encoding UTF8
    Write-Output $line
}
function Invoke-Tool($file, $arguments, $minutes) {
    $o = [IO.Path]::GetTempFileName(); $e = [IO.Path]::GetTempFileName()
    try {
        $p = Start-Process $file -ArgumentList $arguments -PassThru -WindowStyle Hidden -RedirectStandardOutput $o -RedirectStandardError $e
        $null = $p.Handle
        if ($p.WaitForExit($minutes * 60000)) { $p.WaitForExit(); $code = $p.ExitCode }
        else { & taskkill.exe /PID $p.Id /T /F | Out-Null; $code = 'timeout' }
        $lines = @(Get-Content -LiteralPath $o -Encoding UTF8) + @(Get-Content -LiteralPath $e -Encoding UTF8)
        [pscustomobject]@{ Code = $code; Lines = @($lines | Where-Object { $_ -and $_.Trim() }) }
    } catch { [pscustomobject]@{ Code = 'error'; Lines = @("$_") } }
    finally { Remove-Item -LiteralPath $o, $e -ErrorAction SilentlyContinue }
}

$failed = 0
Write-Log "시작 (DryRun=$DryRun)"

# 1. winget 프로그램
$r = Invoke-Tool 'winget.exe' 'upgrade --source winget --accept-source-agreements --disable-interactivity' 5
$ids = @(foreach ($l in $r.Lines) {
    if ($l -match '\s([A-Za-z][\w+-]*(?:\.[\w+-]+)+)\s+(?:[<>]\s*)?v?\d.*\s\S+(?:\s+winget)?\s*$') { $Matches[1] }
}) | Select-Object -Unique
Write-Log "winget 목록 종료 코드 $($r.Code), 대상 $(@($ids).Count)개: $($ids -join ', ')"
if (-not $ids) { $r.Lines | ForEach-Object { Write-Log "  $_" } }
if ($r.Code -in 'timeout', 'error') { $failed++ }
foreach ($id in $ids) {
    if ($id -in $Exclude) { Write-Log "제외: $id"; continue }
    $proc = $SkipIfRunning[$id]
    if ($proc -and (Get-Process $proc -ErrorAction SilentlyContinue)) { Write-Log "실행 중이라 건너뜀: $id"; continue }
    if ($DryRun) { Write-Log "[모의] 업데이트 예정: $id"; continue }
    $r = Invoke-Tool 'winget.exe' "upgrade --id $id --exact --source winget --silent --accept-package-agreements --accept-source-agreements --disable-interactivity" 20
    if ($r.Code -eq 0) { Write-Log "완료: $id" }
    else { $failed++; Write-Log "실패($($r.Code)): $id"; $r.Lines | Select-Object -Last 5 | ForEach-Object { Write-Log "  $_" } }
}

# 2. npm 전역 패키지, 3. Claude Code
$tools = @(
    @{ Name = 'npm 전역 패키지'; File = "$env:ProgramFiles\nodejs\npm.cmd"; Run = 'update -g'; Dry = 'outdated -g' },
    @{ Name = 'Claude Code'; File = "$env:USERPROFILE\.local\bin\claude.exe"; Run = 'update'; Dry = '--version' }
)
foreach ($t in $tools) {
    if (-not (Test-Path -LiteralPath $t.File)) { Write-Log "없음: $($t.Name)"; continue }
    $r = Invoke-Tool $t.File $(if ($DryRun) { $t.Dry } else { $t.Run }) 10
    Write-Log "$($t.Name): 종료 코드 $($r.Code)"
    $r.Lines | Select-Object -Last 5 | ForEach-Object { Write-Log "  $_" }
    if (-not $DryRun -and $r.Code -ne 0) { $failed++ }
}

# 30일 지난 이 스크립트의 로그만 정리
Get-ChildItem -LiteralPath $logDir -Filter 'update-*.log' | Where-Object LastWriteTime -lt (Get-Date).AddDays(-30) | Remove-Item
Write-Log "끝 (실패 ${failed}건)"
exit $(if ($failed) { 1 } else { 0 })
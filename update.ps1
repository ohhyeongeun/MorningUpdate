# 매일 아침 프로그램 업데이트 CLI 진입점 (작업 스케줄러: MorningUpdate)
# 모의 실행: powershell -ExecutionPolicy Bypass -File update.ps1 -DryRun
[CmdletBinding()]
param(
    [switch]$DryRun,
    [string]$ConfigPath = (Join-Path $PSScriptRoot 'config.json'),
    [switch]$Quiet
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$modulePath = Join-Path $PSScriptRoot 'src\MorningUpdate\MorningUpdate.psd1'
Import-Module -Name $modulePath -Force

$config = Get-MorningUpdateConfig -Path $ConfigPath
$summary = Invoke-MorningUpdate -Config $config -BaseDirectory $PSScriptRoot -DryRun:$DryRun -Quiet:$Quiet
exit $summary.ExitCode

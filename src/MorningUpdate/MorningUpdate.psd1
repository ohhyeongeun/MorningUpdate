@{
    RootModule        = 'MorningUpdate.psm1'
    ModuleVersion     = '1.0.0'
    GUID              = '7b8f6e1c-4a5d-4c9a-9f2e-8a1d3c5e7f90'
    Author            = 'Hyeon-Geun Oh (ohhyeongeun)'
    Description       = 'Scheduled Windows morning updater for winget, npm, and CLI tools with retry, structured JSONL logging, and running-process protection.'
    PowerShellVersion = '5.1'
    FunctionsToExport = @(
        'Get-MorningUpdateConfig'
        'Write-StructuredLog'
        'Get-WingetUpgradeIds'
        'Test-TargetProcessRunning'
        'Invoke-ExternalCommand'
        'Invoke-CommandWithRetry'
        'Remove-ExpiredLogs'
        'Invoke-MorningUpdate'
    )
    CmdletsToExport   = @()
    VariablesToExport = @()
    AliasesToExport   = @()
}

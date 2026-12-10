# AskKey uninstaller - run it with Uninstall.cmd (or Start menu > AskKey - Uninstall).
# Claude Code itself is left installed.
$ErrorActionPreference = 'Continue'
$Dest = Join-Path $env:LOCALAPPDATA 'Programs\AskKey'
$Work = Join-Path $env:LOCALAPPDATA 'AskKey'

Write-Host 'Removing AskKey...'
foreach ($p in @(Get-CimInstance Win32_Process | Where-Object { $_.CommandLine -match 'AskKey\.ahk' })) {
    Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue
}
Start-Sleep -Seconds 4   # let its helper and Claude Code process exit

$startup  = [Environment]::GetFolderPath('Startup')
$programs = [Environment]::GetFolderPath('Programs')
foreach ($l in (Join-Path $startup 'AskKey.lnk'), (Join-Path $programs 'AskKey.lnk'),
               (Join-Path ([Environment]::GetFolderPath('Desktop')) 'AskKey.lnk'),
               (Join-Path $programs 'AskKey - Sign in to Claude Code.lnk'), (Join-Path $programs 'AskKey - Uninstall.lnk')) {
    Remove-Item $l -Force -ErrorAction SilentlyContinue
}
Remove-Item $Work -Recurse -Force -ErrorAction SilentlyContinue
Remove-Item $Dest -Recurse -Force -ErrorAction SilentlyContinue

if (Test-Path $Dest) { Write-Host "Couldn't remove everything in $Dest - delete it by hand." -ForegroundColor Yellow }
else { Write-Host 'AskKey has been removed. (Claude Code is still installed.)' -ForegroundColor Green }

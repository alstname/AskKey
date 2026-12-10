# AskKey installer - run it with Install.cmd.
# Installs for the current Windows user only; no admin rights needed.
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$Src  = $PSScriptRoot
$Dest = Join-Path $env:LOCALAPPDATA 'Programs\AskKey'
$Work = Join-Path $env:LOCALAPPDATA 'AskKey'
$AhkExe = Join-Path $Dest 'AutoHotkey\AutoHotkey64.exe'

function Write-Step([string]$m) { Write-Host ''; Write-Host "== $m" -ForegroundColor Cyan }

function Find-Claude {
    $p = Join-Path $env:USERPROFILE '.local\bin\claude.exe'
    if (Test-Path $p) { return $p }
    $c = Get-Command claude.exe, claude.cmd -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($c) { return $c.Source }
    return $null
}

Write-Host 'AskKey installer' -ForegroundColor Green
Write-Host "Installs to $Dest (just for you - no admin needed)."

Write-Step 'Stopping AskKey if it is running'
$running = @(Get-CimInstance Win32_Process | Where-Object { $_.CommandLine -match 'AskKey\.ahk' })
foreach ($p in $running) { Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue }
if ($running.Count) { Start-Sleep -Seconds 4 }   # its helper notices and exits

Write-Step 'Copying files'
New-Item -ItemType Directory -Force $Dest | Out-Null
foreach ($f in 'AskKey.ahk', 'Start AskKey.ahk', 'bridge.ps1', 'Sign in to Claude Code.cmd', 'Uninstall.cmd', 'uninstall.ps1', 'README.md', 'LICENSE') {
    Copy-Item (Join-Path $Src $f) $Dest -Force
}
$iniDest = Join-Path $Dest 'settings.ini'
if (Test-Path $iniDest) {
    Write-Host 'Keeping your existing settings.ini.'
    # Add settings that are new in this version, with their explanations.
    $have = @{}
    foreach ($l in [IO.File]::ReadAllLines($iniDest)) { if ($l -match '^\s*([A-Za-z]+)\s*=') { $have[$Matches[1]] = 1 } }
    $add = New-Object System.Collections.Generic.List[string]
    $comments = New-Object System.Collections.Generic.List[string]
    foreach ($l in [IO.File]::ReadAllLines((Join-Path $Src 'settings.ini'))) {
        if ($l -match '^\s*;') { $comments.Add($l); continue }
        if ($l -match '^\s*([A-Za-z]+)\s*=' -and -not $have.ContainsKey($Matches[1])) {
            $add.Add(''); foreach ($c in $comments) { $add.Add($c) }; $add.Add($l)
            Write-Host "Added new setting: $($Matches[1])"
        }
        $comments.Clear()
    }
    if ($add.Count) { [IO.File]::AppendAllText($iniDest, (($add -join "`r`n") + "`r`n")) }
} else {
    Copy-Item (Join-Path $Src 'settings.ini') $Dest
}
Get-ChildItem $Dest -File | Unblock-File

if (-not (Test-Path $AhkExe)) {
    Write-Step 'Downloading AutoHotkey v2 (portable, from autohotkey.com)'
    $zip = Join-Path $env:TEMP 'askkey-ahk-v2.zip'
    Invoke-WebRequest 'https://www.autohotkey.com/download/ahk-v2.zip' -OutFile $zip -UseBasicParsing
    Expand-Archive $zip -DestinationPath (Join-Path $Dest 'AutoHotkey') -Force
    Remove-Item $zip -Force
}

$claude = Find-Claude
if (-not $claude) {
    Write-Step 'Claude Code is not installed'
    Write-Host "AskKey needs Claude Code, Anthropic's official command-line tool."
    $a = Read-Host "Install it now with Anthropic's official installer (https://claude.ai/install.ps1)? [Y/n]"
    if ($a -notmatch '^[nN]') {
        & ([scriptblock]::Create((Invoke-RestMethod 'https://claude.ai/install.ps1')))
        $claude = Find-Claude
    }
    if (-not $claude) {
        Write-Host 'Skipped. Install Claude Code later (https://claude.com/claude-code), then run Install.cmd again.' -ForegroundColor Yellow
    }
}

Write-Step 'Creating shortcuts (desktop, Start menu, and start with Windows)'
$ws = New-Object -ComObject WScript.Shell
function New-Shortcut([string]$path, [string]$target, [string]$arguments, [string]$desc) {
    $l = $ws.CreateShortcut($path)
    $l.TargetPath = $target
    $l.Arguments = $arguments
    $l.WorkingDirectory = $Dest
    $l.Description = $desc
    $l.Save()
}
$startup  = [Environment]::GetFolderPath('Startup')
$programs = [Environment]::GetFolderPath('Programs')
New-Shortcut (Join-Path $startup  'AskKey.lnk') $AhkExe "`"$Dest\AskKey.ahk`"" 'Press the Copilot key to ask Claude'
$desktopLnk = Join-Path ([Environment]::GetFolderPath('Desktop')) 'AskKey.lnk'
New-Shortcut $desktopLnk $AhkExe "`"$Dest\Start AskKey.ahk`"" 'Start AskKey (or check that it is running)'
New-Shortcut (Join-Path $programs 'AskKey.lnk') $AhkExe "`"$Dest\Start AskKey.ahk`"" 'Start AskKey (or check that it is running)'
New-Shortcut (Join-Path $programs 'AskKey - Sign in to Claude Code.lnk') (Join-Path $Dest 'Sign in to Claude Code.cmd') '' 'Sign Claude Code in to your Claude account'
New-Shortcut (Join-Path $programs 'AskKey - Uninstall.lnk') (Join-Path $Dest 'Uninstall.cmd') '' 'Remove AskKey'

Write-Step 'Starting AskKey'
# Started through Windows Explorer, so AskKey keeps running after whatever ran
# this installer closes (a terminal, or an app that closes its child programs).
Start-Process explorer.exe -ArgumentList "`"$desktopLnk`""

if ($claude) {
    $loggedIn = $false
    try { $loggedIn = [bool]((& $claude auth status 2>$null | Out-String | ConvertFrom-Json).loggedIn) } catch {}
    if (-not $loggedIn) {
        Write-Step 'Sign in'
        Write-Host 'Claude Code is not signed in yet. AskKey uses your Claude account (Pro or Max subscription).'
        $a = Read-Host 'Sign in now? A browser window will open. [Y/n]'
        if ($a -notmatch '^[nN]') {
            & $claude auth login --claudeai
            New-Item -ItemType Directory -Force $Work | Out-Null
            New-Item -ItemType File -Force (Join-Path $Work 'recycle.req') | Out-Null
        } else {
            Write-Host "Later: Start menu > 'AskKey - Sign in to Claude Code'."
        }
    }
}

Write-Host ''
Write-Host 'Done!' -ForegroundColor Green
Write-Host 'Select some text, press the Copilot key (or Ctrl+Alt+Space), and type what you want.'
Write-Host 'AskKey now starts automatically when you log in. Look for the green "H" icon by the clock.'

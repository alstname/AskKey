@echo off
title AskKey uninstaller
rem Run from a copy in TEMP, because the uninstaller deletes this folder.
copy /y "%~dp0uninstall.ps1" "%TEMP%\askkey-uninstall.ps1" >nul
cd /d "%TEMP%"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%TEMP%\askkey-uninstall.ps1" & pause & exit /b

@echo off
title AskKey - sign in to Claude Code
echo This signs Claude Code in to your Claude account, so AskKey can use your
echo Claude subscription. A browser window will open: sign in there, then come
echo back to this window.
echo.
set "CLAUDE=%USERPROFILE%\.local\bin\claude.exe"
if not exist "%CLAUDE%" set "CLAUDE=claude"
"%CLAUDE%" auth login --claudeai
echo.
"%CLAUDE%" auth status
if not exist "%LOCALAPPDATA%\AskKey" mkdir "%LOCALAPPDATA%\AskKey"
type nul > "%LOCALAPPDATA%\AskKey\recycle.req"
echo.
echo Done. Press any key to close this window, then try the Copilot key.
pause >nul

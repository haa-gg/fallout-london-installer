@echo off
setlocal
title Fallout: London Standalone Installer
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0Install_Fallout_London.ps1"
echo.
pause


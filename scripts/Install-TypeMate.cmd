@echo off
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0install-release.ps1"
if errorlevel 1 (
    pause
    exit /b 1
)

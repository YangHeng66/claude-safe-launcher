@echo off
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Launch-Claude.ps1" -Target Menu
if errorlevel 1 pause

@echo off
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Launch-Claude.ps1" -Target Remote
if errorlevel 1 pause

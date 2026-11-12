@echo off
cd /d "%~dp0"
if not exist "%~dp0KittyCleaner.ps1" goto missing
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -STA -ExecutionPolicy Bypass -File "%~dp0Launch.ps1"
if errorlevel 1 (
 echo Startup failed. See startup-error.txt.
 pause
)
exit /b
:missing
echo Extract the entire ZIP first, then run Start.cmd.
pause

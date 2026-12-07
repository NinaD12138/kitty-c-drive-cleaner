@echo off
setlocal
cd /d "%~dp0"
set "kitty_launcher=%~dp0src\Launch.ps1"
set "kitty_powershell=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if not exist "%kitty_launcher%" goto missing
if not "%~1"=="" goto console
start "" "%kitty_powershell%" -NoProfile -STA -WindowStyle Hidden -ExecutionPolicy Bypass -File "%kitty_launcher%"
exit /b %errorlevel%
:console
"%kitty_powershell%" -NoProfile -STA -ExecutionPolicy Bypass -File "%kitty_launcher%" %*
exit /b %errorlevel%
:missing
echo Extract the entire ZIP first, then run Start.cmd.
pause
exit /b 1

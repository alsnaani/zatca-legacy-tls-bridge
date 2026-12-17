@echo off
setlocal
set "ZATCA_PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if exist "%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe" set "ZATCA_PS=%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe"
"%ZATCA_PS%" -NoProfile -ExecutionPolicy Bypass -File "%~dp0Prepare-Payload.ps1"
set "ZATCA_CODE=%ERRORLEVEL%"
pause
exit /b %ZATCA_CODE%

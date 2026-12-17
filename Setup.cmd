@echo off
setlocal
set "ZATCA_SCRIPT=%~dp0Relay.ps1"
set "ZATCA_PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if exist "%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe" set "ZATCA_PS=%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe"
if not exist "%ZATCA_SCRIPT%" (echo Extract ALL files from the ZIP first.& pause & exit /b 1)
REM Prepare on a modern computer first if the legacy server cannot download.
if exist "%ProgramFiles%\ZATCA-TLS-Relay-Auto\state.json" goto run
if defined ProgramW6432 if exist "%ProgramW6432%\ZATCA-TLS-Relay-Auto\state.json" goto run
if exist "%~dp0payload\nginx.exe" if exist "%~dp0payload\OpenSSL-x64-hybridCRT-4.1.1.msi" if exist "%~dp0licenses\LICENSE" goto run
echo Preparing pinned dependencies from their official download URLs...
"%ZATCA_PS%" -NoProfile -ExecutionPolicy Bypass -File "%~dp0Prepare-Payload.ps1"
if errorlevel 1 (echo Preparation failed. See README for offline preparation.& pause & exit /b 1)
:run
"%ZATCA_PS%" -NoProfile -ExecutionPolicy Bypass -Command "$p=New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent()); if($p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){ & $env:ZATCA_SCRIPT; exit $LASTEXITCODE } else { $arg='-NoProfile -ExecutionPolicy Bypass -File '+[char]34+$env:ZATCA_SCRIPT+[char]34; $x=Start-Process -FilePath (Join-Path $PSHOME 'powershell.exe') -Verb RunAs -ArgumentList $arg -Wait -PassThru; exit $x.ExitCode }"
echo.
if errorlevel 1 (echo Setup ended with an error. Read the elevated window output.) else (echo Operation finished.)
pause

@echo off
setlocal
set "PSModulePath=%SystemRoot%\System32\WindowsPowerShell\v1.0\Modules"
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0launcher.ps1" SETUP
set "rc=%ERRORLEVEL%"
if not defined MEDAI_BATCH pause
exit /b %rc%

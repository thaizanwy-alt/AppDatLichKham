@echo off
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0START_LAN.ps1" %*
if errorlevel 1 pause

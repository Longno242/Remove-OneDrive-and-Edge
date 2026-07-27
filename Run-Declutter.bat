@echo off
:: Windows Declutter — launch GUI as Administrator
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -Command ^
  "Start-Process powershell.exe -Verb RunAs -ArgumentList '-STA -NoProfile -ExecutionPolicy Bypass -File \"%~dp0WindowsDeclutter.ps1\"'"

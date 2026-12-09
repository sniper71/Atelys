@echo off
rem Lanceur de Atelys : double-cliquez dessus (les droits administrateur seront demandés).
rem Les paramètres sont transmis tels quels, ex. :  Atelys.cmd -Mode Rapide -Auto
cd /d "%~dp0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "Get-ChildItem -LiteralPath '%~dp0' -Recurse -File | Unblock-File -ErrorAction SilentlyContinue"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Atelys.ps1" %*

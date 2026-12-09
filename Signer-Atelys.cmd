@echo off
rem Signe les scripts d'Atelys avec un certificat local (PC où une stratégie impose des scripts signés).
rem À lancer en administrateur, une fois, puis après chaque mise à jour d'Atelys.
cd /d "%~dp0"
set "ATELYS_ROOT=%~dp0"
powershell.exe -NoProfile -Command "Invoke-Expression ([IO.File]::ReadAllText('%~dp0outils\signer.ps1', [Text.Encoding]::UTF8))"
pause

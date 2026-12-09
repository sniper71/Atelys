@echo off
rem Prépare la clé USB pour travailler sans Internet (télécharge KVRT, AdwCleaner...).
cd /d "%~dp0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Atelys.ps1" -PreparerCle
pause

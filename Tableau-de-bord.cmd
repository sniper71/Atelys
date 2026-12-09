@echo off
rem Ouvre le tableau de bord de toutes les révisions enregistrées dans le dossier rapports.
cd /d "%~dp0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Atelys.ps1" -TableauDeBord

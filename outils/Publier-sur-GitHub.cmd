@echo off
rem Publie Atelys dans un dépôt GitHub privé : vérification automatique sur Windows à chaque modification.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0publier-github.ps1"
pause

@echo off
rem Lanceur d'Atelys : double-cliquez dessus (les droits administrateur seront demandés).
rem Les paramètres sont transmis tels quels, ex. :  Atelys.cmd -Mode Rapide -Auto
cd /d "%~dp0"
rem Retire la marque « téléchargé depuis Internet » des fichiers (sinon Windows peut les bloquer)
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "Get-ChildItem -LiteralPath '%~dp0' -Recurse -File | Unblock-File -ErrorAction SilentlyContinue"
rem Vérifie qu'aucune stratégie de groupe n'impose des scripts signés
powershell.exe -NoProfile -Command "$p = Get-ExecutionPolicy -List | Where-Object { $_.Scope -in 'MachinePolicy','UserPolicy' -and $_.ExecutionPolicy -eq 'AllSigned' } | Select-Object -First 1; if (-not $p) { exit 0 }; $s = Get-AuthenticodeSignature '%~dp0Atelys.ps1'; if ($s.Status -eq 'Valid') { exit 0 }; Write-Host ''; Write-Host ('  Ce PC impose des scripts signes (strategie de groupe : ' + $p.ExecutionPolicy + ', ' + $p.Scope + ').') -ForegroundColor Yellow; Write-Host '  Lancez une fois Signer-Atelys.cmd (en administrateur), puis relancez Atelys.' -ForegroundColor Yellow; Write-Host '  Sur un PC d''entreprise, demandez d''abord l''accord du service informatique.'; exit 3"
if errorlevel 3 ( pause & exit /b 3 )
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Atelys.ps1" %*

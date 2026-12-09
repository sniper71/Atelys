@echo off
cd /d "%~dp0"
powershell.exe -NoProfile -Command "$p = Get-ExecutionPolicy -List | Where-Object { $_.Scope -in 'MachinePolicy','UserPolicy' -and $_.ExecutionPolicy -eq 'AllSigned' } | Select-Object -First 1; if (-not $p) { exit 0 }; $s = Get-AuthenticodeSignature '%~dp0Atelys.ps1'; if ($s.Status -eq 'Valid') { exit 0 }; Write-Host ''; Write-Host ('  Ce PC impose des scripts signes (strategie de groupe : ' + $p.ExecutionPolicy + ', ' + $p.Scope + ').') -ForegroundColor Yellow; Write-Host '  Lancez une fois Signer-Atelys.cmd (en administrateur), puis relancez Atelys.' -ForegroundColor Yellow; Write-Host '  Sur un PC d''entreprise, demandez d''abord l''accord du service informatique.'; exit 3"
if errorlevel 3 ( pause & exit /b 3 )
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Atelys.ps1" -PreparerCle
pause

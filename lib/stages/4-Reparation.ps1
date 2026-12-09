# Étape 4 — Réparation : image Windows, fichiers système, disque, WMI, services

Register-Task -Id 'repair.dism' -Stage 4 -Presets 'Complet' -Name 'Réparation de l''image Windows (DISM)' `
    -Description 'Vérifie et répare le magasin de composants depuis Windows Update. 10 à 30 minutes.' -Action {
    $r = Invoke-Change 'DISM /RestoreHealth — patientez' {
        Invoke-External -FilePath 'dism.exe' -Arguments '/Online /Cleanup-Image /RestoreHealth /NoRestart' -TimeoutMinutes 90
    }
    if (-not $r) { return }
    switch ($r.ExitCode) {
        0 { 'Image Windows saine ou réparée' }
        3010 { $script:Ctx.RebootPending = $true; 'Image réparée, redémarrage nécessaire' }
        default {
            Add-Finding -Severity Attention -Title "DISM n'a pas pu réparer l'image (code $($r.ExitCode))." `
                -Advice 'Vérifier la connexion Internet ou réparer avec une ISO de Windows (/Source).'
            "Échec (code $($r.ExitCode))"
        }
    }
}

Register-Task -Id 'repair.sfc' -Stage 4 -Name 'Vérification des fichiers système (SFC)' `
    -Description 'Contrôle et restaure les fichiers protégés de Windows.' -Action {
    $r = Invoke-Change 'sfc /scannow — patientez' {
        Invoke-External -FilePath 'sfc.exe' -Arguments '/scannow' -TimeoutMinutes 60 -OutputEncoding Unicode
    }
    if (-not $r) { return }
    $o = $r.Output
    if ($o -match '(?i)(did not find any integrity violations|n.a trouv. aucune violation)') { return 'Aucune anomalie' }
    if ($o -match '(?i)(successfully repaired|les a r.par.s)') {
        Add-Finding -Severity Info -Title 'SFC a trouvé et réparé des fichiers système.'
        return 'Fichiers réparés'
    }
    if ($o -match '(?i)(unable to fix|n.a pas pu r.parer|impossible de r.parer)') {
        Add-Finding -Severity Attention -Title 'SFC n''a pas pu réparer certains fichiers.' `
            -Advice 'Lancer d''abord la réparation DISM (mode Complet), puis relancer SFC. Détails dans C:\Windows\Logs\CBS\CBS.log.'
        return 'Réparation incomplète'
    }
    Write-Log "Résultat SFC non reconnu (code $($r.ExitCode)). Voir CBS.log." -Level Warn
}

Register-Task -Id 'repair.disque' -Stage 4 -Name 'Vérification du système de fichiers' `
    -Description 'Analyse en ligne des volumes NTFS ; planifie une correction au redémarrage si besoin.' -Action {
    $msgs = @()
    foreach ($v in Get-Volume | Where-Object { $_.DriveType -eq 'Fixed' -and $_.DriveLetter -and $_.FileSystemType -eq 'NTFS' }) {
        try {
            $res = Repair-Volume -DriveLetter $v.DriveLetter -Scan -ErrorAction Stop
            if ("$res" -eq 'NoErrorsFound') { $msgs += "$($v.DriveLetter): sain"; continue }
            Add-Finding -Severity Attention -Title "Erreurs sur le disque $($v.DriveLetter):" -Detail "$res"
            Invoke-Change "Correction planifiée de $($v.DriveLetter): (spotfix)" {
                Repair-Volume -DriveLetter $v.DriveLetter -SpotFix -ErrorAction Stop | Out-Null
            } | Out-Null
            $script:Ctx.RebootPending = $true
            $msgs += "$($v.DriveLetter): corrigé ou planifié"
        }
        catch { Write-Log "$($v.DriveLetter): $($_.Exception.Message)" -Level Warn }
    }
    $msgs -join ', '
}

Register-Task -Id 'repair.wmi' -Stage 4 -Name 'Référentiel WMI' `
    -Description 'Vérifie le référentiel WMI (utilisé par de nombreux outils) et le récupère s''il est incohérent.' -Action {
    $out = (& winmgmt.exe /verifyrepository) -join ' '
    if ($LASTEXITCODE -eq 0 -and $out -notmatch '(?i)(inconsistent|incoh)') { return 'Référentiel cohérent' }
    Add-Finding -Severity Attention -Title 'Référentiel WMI incohérent.'
    Invoke-Change 'Récupération du référentiel WMI' { & winmgmt.exe /salvagerepository | Out-Null } | Out-Null
    'Référentiel récupéré'
}

Register-Task -Id 'repair.windowsupdate' -Stage 4 -Presets 'Complet' -Name 'Réinitialisation de Windows Update' `
    -Description 'Arrête les services, renomme SoftwareDistribution et catroot2, puis relance. Corrige la plupart des mises à jour bloquées.' -Action {
    $services = 'wuauserv', 'bits', 'cryptsvc', 'msiserver'
    Invoke-Change 'Réinitialisation des composants Windows Update' {
        Stop-Service $services -Force -ErrorAction SilentlyContinue
        $stamp = Get-Date -Format 'yyyyMMddHHmm'
        foreach ($d in (Join-Path $env:SystemRoot 'SoftwareDistribution'), (Join-Path $env:SystemRoot 'System32\catroot2')) {
            if (Test-Path $d) { Rename-Item $d "$(Split-Path $d -Leaf).old$stamp" -ErrorAction SilentlyContinue }
        }
        Start-Service $services -ErrorAction SilentlyContinue
    } | Out-Null
    'Composants réinitialisés'
}

Register-Task -Id 'repair.reseau' -Stage 4 -Name 'Réseau et heure' `
    -Description 'Vide le cache DNS et resynchronise l''horloge (une heure fausse bloque HTTPS et les mises à jour).' -Action {
    Invoke-Change 'Vidage du cache DNS' { & ipconfig.exe /flushdns | Out-Null } | Out-Null
    Invoke-Change 'Resynchronisation de l''horloge' {
        Set-Service w32time -StartupType Manual -ErrorAction SilentlyContinue
        Start-Service w32time -ErrorAction SilentlyContinue
        & w32tm.exe /resync /force | Out-Null
    } | Out-Null
    'DNS vidé, heure synchronisée'
}

Register-Task -Id 'repair.reseau.complet' -Stage 4 -Presets @() -Name 'Réinitialisation de la pile réseau (optionnel)' `
    -Description 'Winsock et TCP/IP remis à zéro. Efface les réglages réseau manuels : à réserver aux connexions cassées.' -Action {
    Invoke-Change 'netsh winsock reset' { & netsh.exe winsock reset | Out-Null } | Out-Null
    Invoke-Change 'netsh int ip reset' { & netsh.exe int ip reset | Out-Null } | Out-Null
    $script:Ctx.RebootPending = $true
    'Pile réseau réinitialisée (redémarrage nécessaire)'
}

Register-Task -Id 'repair.impression' -Stage 4 -Presets 'Complet' -Name 'File d''impression' `
    -Description 'Vide les impressions bloquées et relance le spouleur.' -Action {
    $spool = Join-Path $env:SystemRoot 'System32\spool\PRINTERS'
    if (-not (Get-ChildItem $spool -ErrorAction SilentlyContinue)) { return 'Aucune impression bloquée' }
    Invoke-Change 'Vidage de la file d''impression' {
        Stop-Service spooler -Force
        Get-ChildItem $spool -File | Remove-Item -Force -ErrorAction SilentlyContinue
        Start-Service spooler
    } | Out-Null
    'File d''impression vidée'
}

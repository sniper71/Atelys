# Étape 1 — Nettoyage : fichiers temporaires, caches, journaux

Register-Task -Id 'clean.temp' -Stage 1 -Name 'Fichiers temporaires' `
    -Description 'Dossiers Temp de Windows et de tous les comptes (fichiers de plus d''un jour).' -Action {
    $age = [int]$script:Ctx.Config.Nettoyage.TempAgeJours
    $total = [int64]0
    $total += Clear-Folder -Path (Join-Path $env:SystemRoot 'Temp') -OlderThanDays $age -Label 'Temp de Windows'
    foreach ($p in Get-UserProfiles) {
        $total += Clear-Folder -Path (Join-Path $p 'AppData\Local\Temp') -OlderThanDays $age -Label "Temp de $(Split-Path $p -Leaf)"
    }
    Add-Freed $total
    "$(Format-Size $total) libérés"
}

Register-Task -Id 'clean.navigateurs' -Stage 1 -Name 'Caches des navigateurs' `
    -Description 'Cache de Chrome, Edge, Brave et Firefox pour tous les comptes. Historique, mots de passe et cookies conservés.' -Action {
    $running = Get-Process -Name chrome, msedge, brave, firefox -ErrorAction SilentlyContinue
    if ($running) {
        $names = ($running | Select-Object -ExpandProperty ProcessName -Unique) -join ', '
        Write-Log "Navigateur ouvert ($names) : ses caches sont ignorés. Fermez-le pour un nettoyage complet." -Level Warn
    }
    $chromium = @(
        'AppData\Local\Google\Chrome\User Data',
        'AppData\Local\Microsoft\Edge\User Data',
        'AppData\Local\BraveSoftware\Brave-Browser\User Data'
    )
    $sub = 'Cache\Cache_Data', 'Code Cache', 'GPUCache', 'Service Worker\CacheStorage'
    $total = [int64]0
    foreach ($p in Get-UserProfiles) {
        foreach ($base in $chromium) {
            $root = Join-Path $p $base
            if (-not (Test-Path $root)) { continue }
            foreach ($prof in Get-ChildItem $root -Directory -ErrorAction SilentlyContinue |
                    Where-Object { $_.Name -eq 'Default' -or $_.Name -like 'Profile *' }) {
                foreach ($s in $sub) { $total += Clear-Folder -Path (Join-Path $prof.FullName $s) }
            }
        }
        $ff = Join-Path $p 'AppData\Local\Mozilla\Firefox\Profiles'
        if (Test-Path $ff) {
            foreach ($prof in Get-ChildItem $ff -Directory -ErrorAction SilentlyContinue) {
                $total += Clear-Folder -Path (Join-Path $prof.FullName 'cache2')
            }
        }
    }
    Add-Freed $total
    "$(Format-Size $total) libérés"
}

Register-Task -Id 'clean.windowsupdate' -Stage 1 -Name 'Cache de Windows Update' `
    -Description 'Fichiers d''installation déjà utilisés et cache d''optimisation de la distribution.' -Action {
    $dl = Join-Path $env:SystemRoot 'SoftwareDistribution\Download'
    $size = Get-FolderSize $dl
    $freed = [int64]0
    if ($size -gt 0) {
        if ($script:Ctx.DryRun) { $freed = Clear-Folder -Path $dl -Label 'Téléchargements de Windows Update' }
        else {
            Stop-Service wuauserv, bits -Force -ErrorAction SilentlyContinue
            try { $freed = Clear-Folder -Path $dl -Label 'Téléchargements de Windows Update' }
            finally { Start-Service bits, wuauserv -ErrorAction SilentlyContinue }
        }
    }
    if (Get-Command Delete-DeliveryOptimizationCache -ErrorAction SilentlyContinue) {
        Invoke-Change 'Vidage du cache d''optimisation de la distribution' {
            Delete-DeliveryOptimizationCache -Force -ErrorAction SilentlyContinue
        } | Out-Null
    }
    Add-Freed $freed
    "$(Format-Size $freed) libérés"
}

Register-Task -Id 'clean.journaux' -Stage 1 -Name 'Rapports d''erreurs et journaux' `
    -Description 'Rapports d''erreurs Windows, journaux d''installation anciens, vidages mémoire.' -Action {
    $total = [int64]0
    $total += Clear-Folder -Path (Join-Path $env:ProgramData 'Microsoft\Windows\WER\ReportArchive') -Label 'Rapports d''erreurs archivés'
    $total += Clear-Folder -Path (Join-Path $env:ProgramData 'Microsoft\Windows\WER\ReportQueue') -Label 'Rapports d''erreurs en attente'
    $total += Clear-Folder -Path (Join-Path $env:SystemRoot 'Logs\CBS') -OlderThanDays 30 -Label 'Journaux CBS'
    $total += Clear-Folder -Path (Join-Path $env:SystemRoot 'Panther') -OlderThanDays 30 -Label 'Journaux d''installation'
    if ($script:Ctx.Config.Nettoyage.SupprimerVidagesMemoire) {
        $total += Clear-Folder -Path (Join-Path $env:SystemRoot 'Minidump') -Label 'Mini-vidages mémoire'
        $dump = Join-Path $env:SystemRoot 'MEMORY.DMP'
        if (Test-Path $dump) {
            $sz = (Get-Item $dump).Length
            Invoke-Change "Suppression de MEMORY.DMP ($(Format-Size $sz))" { Remove-Item $dump -Force } | Out-Null
            $total += $sz
        }
    }
    Add-Freed $total
    "$(Format-Size $total) libérés"
}

Register-Task -Id 'clean.composants' -Stage 1 -Presets 'Complet' -Name 'Nettoyage des composants Windows' `
    -Description 'Supprime les anciennes versions des composants remplacés par les mises à jour (DISM). Peut prendre 10 à 30 minutes.' -Action {
    $before = (Get-PSDrive ($env:SystemDrive.TrimEnd(':'))).Free
    $r = Invoke-Change 'DISM /StartComponentCleanup' {
        Invoke-External -FilePath 'dism.exe' -Arguments '/Online /Cleanup-Image /StartComponentCleanup /NoRestart' -TimeoutMinutes 60
    }
    if ($r -and $r.ExitCode -ne 0) { Write-Log "DISM a renvoyé le code $($r.ExitCode)." -Level Warn }
    $freed = [int64][Math]::Max(0, (Get-PSDrive ($env:SystemDrive.TrimEnd(':'))).Free - $before)
    Add-Freed $freed
    "$(Format-Size $freed) libérés"
}

Register-Task -Id 'clean.windows' -Stage 1 -Presets 'Complet' -Name 'Nettoyage de disque Windows' `
    -Description 'Lance le nettoyage de disque intégré, sans fenêtre : anciennes mises à jour, journaux d''installation, cache de miniatures. Windows.old n''est supprimé que s''il a plus de 10 jours.' -Action {
    $root = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches'
    $items = 'Update Cleanup', 'Windows Upgrade Log Files', 'Temporary Setup Files', 'Setup Log Files',
             'Delivery Optimization Files', 'Windows Error Reporting Files', 'Downloaded Program Files',
             'Thumbnail Cache', 'Device Driver Packages', 'Temporary Files', 'D3D Shader Cache'
    $old = Join-Path $env:SystemDrive 'Windows.old'
    if ((Test-Path $old) -and (Get-Item $old).CreationTime -lt (Get-Date).AddDays(-10)) {
        $items += 'Previous Installations'
        Write-Log 'Windows.old a plus de 10 jours : il sera supprimé (plus de retour arrière possible vers l''ancienne version).' -Level Detail
    }
    foreach ($i in $items) {
        if (Test-Path "$root\$i") { Set-RegValue -Path "$root\$i" -Name 'StateFlags0777' -Value 2 }
    }
    $before = (Get-PSDrive ($env:SystemDrive.TrimEnd(':'))).Free
    Invoke-Change 'cleanmgr /sagerun — patientez' {
        $p = Start-Process -FilePath 'cleanmgr.exe' -ArgumentList '/sagerun:777' -PassThru -WindowStyle Hidden
        if (-not $p.WaitForExit(60 * 60000)) { try { $p.Kill() } catch { }; throw 'Délai dépassé' }
    } | Out-Null
    $freed = [int64][Math]::Max(0, (Get-PSDrive ($env:SystemDrive.TrimEnd(':'))).Free - $before)
    Add-Freed $freed
    "$(Format-Size $freed) libérés"
}
Register-Task -Id 'clean.corbeille' -Stage 1 -Presets @() -Name 'Vider la Corbeille' `
    -Description 'Désactivé par défaut : la Corbeille appartient au client.' -Action {
    Invoke-Change 'Vidage de la Corbeille de tous les comptes' { Clear-RecycleBin -Force -ErrorAction SilentlyContinue } | Out-Null
    'Corbeille vidée'
}

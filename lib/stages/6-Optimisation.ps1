# Étape 6 — Optimisation : disques, alimentation, démarrage

Register-Task -Id 'opt.disques' -Stage 6 -Name 'Optimisation des disques' `
    -Description 'TRIM pour les SSD, défragmentation pour les disques durs (choix automatique de Windows).' -Action {
    $done = @()
    foreach ($v in Get-Volume | Where-Object { $_.DriveType -eq 'Fixed' -and $_.DriveLetter -and $_.FileSystemType -eq 'NTFS' }) {
        try {
            Invoke-Change "Optimisation de $($v.DriveLetter):" { Optimize-Volume -DriveLetter $v.DriveLetter -ErrorAction Stop } | Out-Null
            $done += "$($v.DriveLetter):"
        }
        catch { Write-Log "$($v.DriveLetter): $($_.Exception.Message)" -Level Warn }
    }
    "Volumes optimisés : $($done -join ' ')"
}

Register-Task -Id 'opt.alimentation' -Stage 6 -ReadOnly -Name 'Mode d''alimentation' `
    -Description 'Signale un mode « Économie d''énergie » oublié qui bride le PC.' -Action {
    $active = (& powercfg.exe /getactivescheme) -join ' '
    if ($active -match 'a1841308-3541-4fab-bc81-f71556f20b4a') {
        Add-Finding -Severity Attention -Title 'Le PC est en mode « Économie d''énergie ».' `
            -Advice 'Repasser en mode « Utilisation normale » si le client trouve le PC lent.'
    }
    $hiber = Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power' -ErrorAction SilentlyContinue
    if ($hiber -and $hiber.PSObject.Properties['HiberbootEnabled'] -and $hiber.HiberbootEnabled -eq 1) {
        Add-Finding -Severity Info -Title 'Démarrage rapide activé.' `
            -Advice 'Un « Arrêter » ne remet pas Windows à zéro : préférez « Redémarrer » après une intervention.'
    }
    ($active -replace '^.*\(', '(').Trim()
}

Register-Task -Id 'opt.demarrage' -Stage 6 -ReadOnly -Name 'Temps de démarrage' `
    -Description 'Mesure les derniers démarrages et désigne les programmes qui les ralentissent.' -Action {
    $events = Get-WinEvent -FilterHashtable @{ LogName = 'Microsoft-Windows-Diagnostics-Performance/Operational'; Id = 100 } -MaxEvents 5 -ErrorAction SilentlyContinue
    if (-not $events) { Skip-Task 'Pas de mesure de démarrage disponible.' }
    $ms = @($events | ForEach-Object { [int](([xml]$_.ToXml()).Event.EventData.Data | Where-Object Name -eq 'BootTime').'#text' })
    $avg = [Math]::Round(($ms | Measure-Object -Average).Average / 1000)
    $script:Ctx.Inventory['Démarrage moyen'] = "$avg s"
    Set-Snapshot 'Démarrage (s)' $avg
    $slow = Get-WinEvent -FilterHashtable @{ LogName = 'Microsoft-Windows-Diagnostics-Performance/Operational'; Id = 101 } -MaxEvents 30 -ErrorAction SilentlyContinue |
        ForEach-Object { (([xml]$_.ToXml()).Event.EventData.Data | Where-Object Name -eq 'FriendlyName').'#text' } |
        Group-Object | Sort-Object Count -Descending | Select-Object -First 5 -ExpandProperty Name
    if ($avg -gt 60) {
        Add-Finding -Severity Attention -Title "Démarrage lent : $avg secondes en moyenne." -PourClient 'Votre ordinateur met longtemps à démarrer.' -Detail ("Programmes en cause : " + ($slow -join ', ')) `
            -Advice 'Désactiver les programmes inutiles au démarrage (Gestionnaire des tâches > Démarrage).'
    }
    "$avg s en moyenne"
}

Register-Task -Id 'opt.stockage' -Stage 6 -Presets 'Complet' -Name 'Assistant Stockage' `
    -Description 'Active le nettoyage automatique de Windows (fichiers temporaires, Corbeille > 30 jours) pour tous les comptes, pour que le PC reste propre.' -Action {
    $hives = Get-UserHives
    foreach ($h in $hives) {
        $k = "$h\Software\Microsoft\Windows\CurrentVersion\StorageSense\Parameters\StoragePolicy"
        Set-RegValue -Path $k -Name '01' -Value 1          # activé
        Set-RegValue -Path $k -Name '2048' -Value 30       # tous les mois
        Set-RegValue -Path $k -Name '04' -Value 1          # fichiers temporaires des applications
        Set-RegValue -Path $k -Name '08' -Value 1          # Corbeille…
        Set-RegValue -Path $k -Name '256' -Value 30        # …après 30 jours
    }
    "Assistant Stockage activé pour $(@($hives).Count) compte(s)"
}
Register-Task -Id 'diag.vitesse' -Stage 6 -ReadOnly -Presets 'Complet' -Name 'Vitesse du disque système' `
    -Description 'Mesure les lectures séquentielles et aléatoires (WinSAT) et dit si un SSD changerait la vie du client.' -Action {
    $drive = $env:SystemDrive.TrimEnd(':')
    $seq = Invoke-External -FilePath 'winsat.exe' -Arguments "disk -seq -read -drive $drive" -TimeoutMinutes 10
    $ran = Invoke-External -FilePath 'winsat.exe' -Arguments "disk -ran -read -drive $drive" -TimeoutMinutes 10
    $num = {
        param($text)
        $m = [regex]::Matches($text, '([\d]+[.,]?\d*)\s*MB/s')
        if ($m.Count) { [double]($m[$m.Count - 1].Groups[1].Value -replace ',', '.') } else { $null }
    }
    $s = & $num $seq.Output
    $r = & $num $ran.Output
    if ($null -eq $s) { Skip-Task 'WinSAT n''a pas renvoyé de mesure.' }
    $s = [Math]::Round($s)
    Set-Snapshot 'Vitesse disque (Mo/s)' $s
    $script:Ctx.Inventory['Vitesse du disque système'] = "$s Mo/s en séquentiel" + $(if ($null -ne $r) { ", $([Math]::Round($r)) Mo/s en aléatoire" } else { '' })
    if ($s -lt 200 -or ($null -ne $r -and $r -lt 5)) {
        Add-Finding -Severity Attention -Title "Disque lent : $s Mo/s." -PourClient 'Votre disque est lent : un disque SSD rendrait l''ordinateur bien plus rapide.' `
            -Advice 'Un SSD rendrait le PC plusieurs fois plus rapide au démarrage et à l''ouverture des logiciels.'
    }
    "$s Mo/s"
}

function Invoke-Benchmark {
    <# Évaluation WinSAT complète (2 à 5 min) ; renvoie les notes (sur 9,9). #>
    $r = Invoke-External -FilePath 'winsat.exe' -Arguments 'formal -restart clean' -TimeoutMinutes 20
    $w = Get-CimInstance Win32_WinSAT -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $w -or $w.WinSATAssessmentState -ne 1) { throw "WinSAT n'a pas pu terminer (code $($r.ExitCode))." }
    return [ordered]@{ 'Score processeur' = $w.CPUScore; 'Score mémoire' = $w.MemoryScore; 'Score disque' = $w.DiskScore; 'Score graphique' = $w.GraphicsScore }
}

Register-Task -Id 'diag.banc' -Stage 6 -Presets 'Complet' -Name 'Banc d''essai (avant / après)' `
    -Description 'Notes WinSAT du processeur, de la mémoire, du disque et du graphisme (2 à 5 min) : l''historique montre le gain après un SSD ou de la mémoire.' -Action {
    if ($script:Ctx.DryRun) { Write-Log '[Simulation] Banc d''essai WinSAT' -Level Sim; return }
    $s = Invoke-Benchmark
    foreach ($k in $s.Keys) { Set-Snapshot $k $s[$k]; Set-Metric $k 'Après' $s[$k] }
    try { Save-Benchmark -Scores $s -Label 'Révision' } catch { }
    $script:Ctx.Inventory['Banc d''essai'] = ($s.Keys | ForEach-Object { "$($_ -replace 'Score ', '') $($s[$_])" }) -join ' · '
    $low = $s.Keys | Where-Object { $s[$_] -lt 5 }
    if ($s['Score disque'] -lt 6) {
        Add-Finding -Severity Attention -Title "Disque lent : note $($s['Score disque']) / 9,9." -PourClient 'Votre disque est lent : un disque SSD rendrait l''ordinateur bien plus rapide.' -Advice 'Un SSD apporterait le gain le plus visible.'
    }
    ($s.Keys | ForEach-Object { "$_ $($s[$_])" }) -join ', '
}

Register-Task -Id 'opt.mesures' -Stage 6 -ReadOnly -Name 'Mesures après intervention' `
    -Description 'Relève l''espace libre et les programmes au démarrage pour le comparatif du rapport.' -Action {
    Measure-PcState 'Après'
    $sys = Get-PSDrive -Name ($env:SystemDrive.TrimEnd(':'))
    Set-Snapshot 'Espace libre (Go)' ([Math]::Round($sys.Free / 1GB))
    "$(Format-Size $sys.Free) libres"
}

Register-Task -Id 'diag.banc.avant' -Stage 0 -Presets @() -ReadOnly -Name 'Banc d''essai à l''arrivée' `
    -Description 'Notes WinSAT au début de l''intervention (2 à 5 min). Avec le banc d''essai de fin, le compte rendu montre le gain, par exemple après un passage au SSD. Pour une pièce changée PC éteint : lancez l''outil « Banc d''essai » avant, puis la révision après.' -Action {
    if ($script:Ctx.DryRun) { Write-Log '[Simulation] Banc d''essai WinSAT' -Level Sim; return }
    $s = Invoke-Benchmark
    foreach ($k in $s.Keys) { Set-Metric $k 'Avant' $s[$k] }
    try { Save-Benchmark -Scores $s -Label 'à l''arrivée' } catch { }
    ($s.Keys | ForEach-Object { "$_ $($s[$_])" }) -join ', '
}

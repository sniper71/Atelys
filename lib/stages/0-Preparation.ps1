# Étape 0 — Préparation : filet de sécurité et état des lieux

Register-Task -Id 'prep.inventaire' -Stage 0 -ReadOnly -Name 'Inventaire du PC' `
    -Description 'Modèle, Windows, processeur, mémoire, disques, licence, dernier démarrage.' -Action {
    $os = Get-CimInstance Win32_OperatingSystem
    $cs = Get-CimInstance Win32_ComputerSystem
    $bios = Get-CimInstance Win32_BIOS
    $cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
    $cv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
    $display = if ($cv.PSObject.Properties['DisplayVersion']) { $cv.DisplayVersion } else { $cv.ReleaseId }
    $lic = Get-CimInstance SoftwareLicensingProduct -Filter "PartialProductKey IS NOT NULL AND Name LIKE 'Windows%'" -ErrorAction SilentlyContinue |
        Select-Object -First 1
    $licText = if ($lic -and $lic.LicenseStatus -eq 1) { 'Activé' } else { 'Non activé' }
    $inv = $script:Ctx.Inventory
    $inv['Ordinateur'] = $env:COMPUTERNAME
    $inv['Modèle'] = "$($cs.Manufacturer) $($cs.Model)".Trim()
    $inv['Numéro de série'] = $bios.SerialNumber
    $inv['Windows'] = "$($os.Caption) $display (build $($cv.CurrentBuild).$($cv.UBR))"
    $inv['Licence Windows'] = $licText
    $inv['Processeur'] = $cpu.Name.Trim()
    $inv['Mémoire'] = Format-Size $cs.TotalPhysicalMemory
    $inv['Démarré depuis'] = '{0:N1} jours' -f ((Get-Date) - $os.LastBootUpTime).TotalDays
    $inv['BIOS'] = "$($bios.Manufacturer) $($bios.SMBIOSBIOSVersion)"
    if ($licText -ne 'Activé') { Add-Finding -Severity Attention -Title 'Windows n''est pas activé.' -PourClient 'Windows n''est pas activé : la licence est à régulariser.' }
    if ($cs.TotalPhysicalMemory -lt 6GB) {
        Add-Finding -Severity Attention -Title "Peu de mémoire vive ($(Format-Size $cs.TotalPhysicalMemory))." -PourClient 'Votre ordinateur manque de mémoire vive : en ajouter le rendrait plus fluide.' `
            -Advice 'Windows 11 est à l''aise à partir de 8 Go.'
    }
    Measure-PcState 'Avant'
    "$($inv['Modèle']) — $($inv['Windows'])"
}

Register-Task -Id 'prep.disques' -Stage 0 -ReadOnly -Name 'Santé des disques' `
    -Description 'État SMART, erreurs de lecture, usure des SSD, espace libre.' -Action {
    $bad = 0
    $maxWear = $null
    foreach ($d in Get-PhysicalDisk) {
        $r = $d | Get-StorageReliabilityCounter -ErrorAction SilentlyContinue
        $txt = "$($d.FriendlyName) ($($d.MediaType), $(Format-Size $d.Size)) : $($d.HealthStatus)"
        if ($r) {
            if ($null -ne $r.Wear) {
                $txt += ", usure $($r.Wear) %"
                if ($null -eq $maxWear -or $r.Wear -gt $maxWear) { $maxWear = [int]$r.Wear }
            }
            if ($null -ne $r.Temperature -and $r.Temperature -gt 0) { $txt += ", $($r.Temperature) °C" }
        }
        Write-Log $txt -Level Detail
        if ($d.HealthStatus -ne 'Healthy' -or ($r -and $r.ReadErrorsUncorrected -gt 0)) {
            $bad++
            Add-Finding -Severity Critique -Title "Disque en mauvaise santé : $($d.FriendlyName)." -PourClient 'Le disque de votre ordinateur montre des signes de faiblesse : sauvegardez vos documents et prévoyez son remplacement.' `
                -Detail $txt -Advice 'Sauvegardez les données du client avant toute intervention lourde et prévoyez le remplacement.'
        }
        elseif ($r -and $r.Wear -ge 80) {
            Add-Finding -Severity Attention -Title "SSD usé à $($r.Wear) % : $($d.FriendlyName)." -PourClient 'Le disque de votre ordinateur arrive en fin de vie : son remplacement est à prévoir.' -Advice 'Prévoir son remplacement.'
        }
    }
    foreach ($v in Get-Volume | Where-Object { $_.DriveType -eq 'Fixed' -and $_.DriveLetter -and $_.Size -gt 0 }) {
        $pct = [Math]::Round(100 * $v.SizeRemaining / $v.Size)
        if ($pct -lt 10) {
            Add-Finding -Severity Attention -Title "Disque $($v.DriveLetter): presque plein ($pct % libres)." -PourClient 'Votre disque est presque plein : pensez à trier ou à archiver vos photos et vidéos.'
        }
    }
    if ($null -ne $maxWear) { Set-Snapshot 'Usure SSD (%)' $maxWear }
    $main = Get-PhysicalDisk | Sort-Object Size -Descending | Select-Object -First 1
    if ($main) {
        $kind = if ($main.MediaType -eq 'SSD') { 'SSD' } elseif ($main.MediaType -eq 'HDD') { 'Disque dur' } else { 'Disque' }
        $script:Ctx.Inventory['Stockage'] = "$kind $(Format-Size $main.Size)"
    }
    if ($bad -gt 0) { Write-Log 'Un disque est défaillant : les étapes lourdes peuvent aggraver la situation.' -Level Warn }
    "$(@(Get-PhysicalDisk).Count) disque(s) vérifié(s)"
}

Register-Task -Id 'prep.batterie' -Stage 0 -ReadOnly -Name 'Batterie et alimentation' `
    -Description 'Capacité restante de la batterie ; avertit si le portable n''est pas branché.' -Action {
    $batt = Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue
    if (-not $batt) { Skip-Task 'Pas de batterie (ordinateur de bureau).' }
    $full = Get-CimInstance -Namespace root\wmi -ClassName BatteryFullChargedCapacity -ErrorAction SilentlyContinue | Select-Object -First 1
    $design = Get-CimInstance -Namespace root\wmi -ClassName BatteryStaticData -ErrorAction SilentlyContinue | Select-Object -First 1
    $msg = 'Batterie présente'
    if ($full -and $design -and $design.DesignedCapacity -gt 0) {
        $health = [Math]::Round(100 * $full.FullChargedCapacity / $design.DesignedCapacity)
        $msg = "Batterie à $health % de sa capacité d'origine"
        Set-Snapshot 'Santé batterie (%)' $health
        $script:Ctx.Inventory['Batterie'] = "$health % de la capacité d'origine"
        if ($health -lt 60) { Add-Finding -Severity Attention -Title "$msg." -PourClient 'La batterie a perdu une bonne partie de sa capacité : la remplacer redonnerait de l''autonomie.' -Advice 'Proposer un remplacement de batterie.' }
    }
    if ($batt.BatteryStatus -eq 1) {
        Write-Log 'Le portable fonctionne sur batterie : branchez-le avant de continuer.' -Level Warn
    }
    $out = Join-Path $script:Ctx.ReportDir 'batterie.html'
    & powercfg.exe /batteryreport /output "$out" 2>&1 | Out-Null
    $msg
}

Register-Task -Id 'prep.evenements' -Stage 0 -ReadOnly -Name 'Journaux d''événements (30 jours)' `
    -Description 'Écrans bleus, arrêts brutaux, erreurs de disque, erreurs matérielles (WHEA) et plantages d''applications.' -Action {
    $since = (Get-Date).AddDays(-30)
    $count = {
        param([string]$Log, [int[]]$Ids, [string]$Provider)
        $f = @{ LogName = $Log; Id = $Ids; StartTime = $since }
        if ($Provider) { $f['ProviderName'] = $Provider }
        @(Get-WinEvent -FilterHashtable $f -ErrorAction SilentlyContinue)
    }
    $bsod = & $count 'System' @(1001) 'Microsoft-Windows-WER-SystemErrorReporting'
    $power = & $count 'System' @(41) 'Microsoft-Windows-Kernel-Power'
    $disk = & $count 'System' @(7, 51, 153) 'disk'
    $ntfs = & $count 'System' @(55, 98) 'Ntfs'
    $whea = & $count 'System' @(17, 18, 19, 47) 'Microsoft-Windows-WHEA-Logger'
    $apps = & $count 'Application' @(1000) ''
    $script:Ctx.Inventory['Écrans bleus (30 j)'] = $bsod.Count
    $script:Ctx.Inventory['Arrêts brutaux (30 j)'] = $power.Count
    Set-Snapshot 'Écrans bleus (30 j)' $bsod.Count
    Set-Snapshot 'Arrêts brutaux (30 j)' $power.Count
    Set-Snapshot 'Erreurs disque (30 j)' ($disk.Count + $ntfs.Count)
    if ($bsod.Count) {
        $codes = $bsod | ForEach-Object { if ($_.Message -match '0x[0-9a-fA-F]{8}') { $Matches[0] } } | Group-Object |
            Sort-Object Count -Descending | Select-Object -First 3 |
            ForEach-Object {
                $why = ''
                if (Get-Command Get-ErrorExplanation -ErrorAction SilentlyContinue) { $why = ' — ' + (Get-ErrorExplanation $_.Name) }
                "$($_.Name) ×$($_.Count)$why"
            }
        Add-Finding -Severity Critique -Title "$($bsod.Count) écran(s) bleu(s) en 30 jours." -PourClient 'Votre ordinateur a planté plusieurs fois (écran bleu) : la cause a été recherchée.' -Detail ($codes -join "`n") `
            -Advice 'Vérifier pilotes, mémoire (mdsched) et température. Les fichiers de vidage sont dans C:\Windows\Minidump.'
    }
    if ($power.Count -ge 3) {
        Add-Finding -Severity Attention -Title "$($power.Count) arrêts brutaux en 30 jours." -Advice 'Alimentation, batterie, surchauffe ou extinctions forcées par l''utilisateur.'
    }
    if ($disk.Count + $ntfs.Count) {
        Add-Finding -Severity Critique -Title "$($disk.Count + $ntfs.Count) erreur(s) de disque dans le journal." -PourClient 'Le disque a signalé des erreurs de lecture : sauvegardez vos documents sans attendre.' `
            -Advice 'Signe fréquent d''un disque ou d''un câble défaillant : sauvegarder sans attendre.'
    }
    if ($whea.Count) {
        Add-Finding -Severity Critique -Title "$($whea.Count) erreur(s) matérielle(s) WHEA." -PourClient 'Des erreurs matérielles ont été relevées : un diagnostic approfondi est conseillé.' -Advice 'Processeur, mémoire ou bus PCIe : tester la RAM, vérifier les températures et le BIOS.'
    }
    if ($apps.Count -ge 5) {
        $top = $apps | ForEach-Object { $_.Properties[0].Value } | Group-Object | Sort-Object Count -Descending |
            Select-Object -First 5 | ForEach-Object { "$($_.Name) ×$($_.Count)" }
        Add-Finding -Severity Info -Title "$($apps.Count) plantage(s) d'applications en 30 jours." -Detail ($top -join ', ')
    }
    "$($bsod.Count) écran(s) bleu(s), $($power.Count) arrêt(s) brutal(aux), $($disk.Count + $ntfs.Count) erreur(s) disque"
}

Register-Task -Id 'prep.reseau' -Stage 0 -ReadOnly -Name 'Connexion Internet' `
    -Description 'Accès Internet, latence, temps de résolution DNS et qualité du signal Wi-Fi.' -Action {
    $ping = @(Test-Connection -ComputerName 1.1.1.1 -Count 4 -ErrorAction SilentlyContinue)
    if (-not $ping.Count) {
        Add-Finding -Severity Critique -Title 'Pas d''accès à Internet.' -Advice 'Les mises à jour et l''analyse KVRT ne pourront pas se faire.'
        return 'Hors ligne'
    }
    $lat = [Math]::Round(($ping | Measure-Object -Property ResponseTime -Average).Average)
    $dns = $null
    try { $dns = [Math]::Round((Measure-Command { Resolve-DnsName 'www.microsoft.com' -DnsOnly -ErrorAction Stop | Out-Null }).TotalMilliseconds) }
    catch { Add-Finding -Severity Attention -Title 'La résolution DNS échoue.' -Advice 'Vérifier les serveurs DNS de la carte réseau ou de la box.' }
    $msg = "Latence $lat ms"
    if ($null -ne $dns) { $msg += ", DNS $dns ms" }
    if ($lat -gt 100) { Add-Finding -Severity Attention -Title "Latence élevée : $lat ms." }
    if ($null -ne $dns -and $dns -gt 300) { Add-Finding -Severity Attention -Title "DNS lent : $dns ms." -Advice 'Essayer d''autres serveurs DNS.' }
    $wlan = (& netsh.exe wlan show interfaces 2>$null) -join "`n"
    if ($wlan -match 'Signal\s*:\s*(\d+)\s*%') {
        $sig = [int]$Matches[1]
        $msg += ", Wi-Fi $sig %"
        if ($sig -lt 50) { Add-Finding -Severity Attention -Title "Signal Wi-Fi faible : $sig %." -PourClient 'Le signal Wi-Fi est faible à l''endroit de l''ordinateur : un répéteur améliorerait votre connexion.' -Advice 'Rapprocher le PC de la box ou ajouter un répéteur.' }
    }
    $script:Ctx.Inventory['Réseau'] = $msg
    $msg
}

Register-Task -Id 'prep.sauvegarde' -Stage 0 -Presets @() -Name 'Sauvegarde des documents des clients' `
    -Description 'Copie Bureau, Documents, Images, Vidéos, Musique et Téléchargements de chaque compte vers le dossier indiqué par -Sauvegarde (ou dans le profil).' -Action {
    $dest = $script:Ctx.BackupTo
    if (-not $dest) { $dest = [string]$script:Ctx.Config.Sauvegarde.Destination }
    if (-not $dest) { Skip-Task 'Aucune destination : utilisez -Sauvegarde D:\Sauvegardes ou le profil.' }
    $root = Join-Path $dest "$env:COMPUTERNAME $(Get-Date -Format 'yyyy-MM-dd')"
    $folders = 'Desktop', 'Documents', 'Pictures', 'Videos', 'Music', 'Downloads'
    $copied = 0
    foreach ($p in Get-UserProfiles) {
        $user = Split-Path $p -Leaf
        foreach ($f in $folders) {
            $src = Join-Path $p $f
            if (-not (Test-Path $src)) { continue }
            Invoke-Change "Sauvegarde de $user\$f" {
                $r = Invoke-External -FilePath 'robocopy.exe' -TimeoutMinutes 240 -Arguments `
                    "`"$src`" `"$(Join-Path $root "$user\$f")`" /E /COPY:DAT /DCOPY:T /R:1 /W:1 /XJ /MT:16 /NP /NFL /NDL /XF desktop.ini thumbs.db"
                if ($r.ExitCode -ge 8) { Write-Log "Copie incomplète de $user\$f (code robocopy $($r.ExitCode))." -Level Warn }
            } | Out-Null
            $copied++
        }
    }
    $script:Ctx.Inventory['Sauvegarde'] = $root
    "$copied dossier(s) sauvegardé(s) dans $root"
}

Register-Task -Id 'prep.pilotes' -Stage 0 -Presets 'Complet' -Name 'Sauvegarde des pilotes' `
    -Description 'Exporte les pilotes tiers installés : pratique pour une réinstallation de Windows.' -Action {
    $dir = Join-Path $script:Ctx.ReportDir 'pilotes'
    $n = Invoke-Change "Export des pilotes vers $dir" {
        New-Item -ItemType Directory -Force -Path $dir | Out-Null
        @(Export-WindowsDriver -Online -Destination $dir -ErrorAction Stop).Count
    }
    if ($null -eq $n) { return }
    "$n pilote(s) exporté(s)"
}

Register-Task -Id 'diag.memoire' -Stage 0 -Presets @() -Name 'Test de la mémoire vive' `
    -Description 'Programme le diagnostic mémoire de Windows au redémarrage (environ 15 min), puis lit son résultat à la reprise.' -Action {
    $since = $script:Ctx.Counters['TestMemoireDepuis']
    if ($since) {
        $ev = Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-MemoryDiagnostics-Results'; StartTime = [datetime]$since } `
            -MaxEvents 1 -ErrorAction SilentlyContinue
        if (-not $ev) { return 'Test programmé : résultat disponible après le prochain redémarrage' }
        if ($ev.Id -eq 1102) {
            Add-Finding -Severity Critique -Title 'Le test de mémoire a détecté des erreurs.' -PourClient 'La mémoire vive de votre ordinateur est défectueuse : elle doit être remplacée.' -Advice 'Remplacer la barrette défectueuse (tester les barrettes une par une).'
            Set-Snapshot 'Erreurs mémoire' 1
            return 'Erreurs mémoire détectées'
        }
        Set-Snapshot 'Erreurs mémoire' 0
        return 'Aucune erreur mémoire'
    }
    Invoke-Change 'Programmation du diagnostic mémoire au prochain démarrage' {
        $r = & bcdedit.exe /bootsequence '{memdiag}' 2>&1
        if ($LASTEXITCODE -ne 0) { throw "bcdedit : $r" }
    } | Out-Null
    if ($script:Ctx.DryRun) { return }
    $script:Ctx.Counters['TestMemoireDepuis'] = (Get-Date).ToString('o')
    $script:Ctx.RebootNow = $true
    [void]$script:Ctx.Requeue.Add($script:Ctx.CurrentTask)
    'Test programmé'
}

Register-Task -Id 'diag.peripheriques' -Stage 0 -ReadOnly -Name 'Périphériques en erreur' `
    -Description 'Pilotes manquants ou en échec (point d''exclamation dans le Gestionnaire de périphériques).' -Action {
    $bad = @(Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue | Where-Object { $_.Status -in 'Error', 'Degraded' })
    if (-not $bad.Count) { return 'Aucun' }
    Add-Finding -Severity Attention -Title "$($bad.Count) périphérique(s) en erreur ou sans pilote." `
        -Detail (($bad | ForEach-Object { "$($_.FriendlyName) [$($_.Class)]" }) -join "`n") `
        -Advice 'Boîte à outils > Système > Périphériques en erreur pour les identifiants matériels.'
    "$($bad.Count) en erreur"
}

Register-Task -Id 'prep.restauration' -Stage 0 -Name 'Point de restauration' `
    -Description 'Active la protection du système si besoin et crée un point de restauration.' -Action {
    Invoke-Change 'Activation de la protection du système sur le disque système' {
        Enable-ComputerRestore -Drive "$env:SystemDrive\" -ErrorAction Stop
    } | Out-Null
    # Windows refuse plus d'un point toutes les 24 h par défaut
    Set-RegValue -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore' `
        -Name 'SystemRestorePointCreationFrequency' -Value 0
    Invoke-Change 'Création du point de restauration « Avant Atelys »' {
        Checkpoint-Computer -Description "Avant Atelys $(Get-Date -Format 'yyyy-MM-dd HH:mm')" -RestorePointType MODIFY_SETTINGS -ErrorAction Stop
    } | Out-Null
    'Point de restauration créé'
}

Register-Task -Id 'prep.registre' -Stage 0 -Name 'Sauvegarde du registre' `
    -Description 'Exporte les principales branches du registre dans le dossier du rapport.' -Action {
    $dir = Join-Path $script:Ctx.ReportDir 'registre'
    $branches = [ordered]@{
        'HKLM-SOFTWARE.reg' = 'HKLM\SOFTWARE'
        'HKLM-Services.reg' = 'HKLM\SYSTEM\CurrentControlSet\Services'
        'HKCU.reg'          = 'HKCU'
    }
    Invoke-Change "Export du registre vers $dir" {
        New-Item -ItemType Directory -Force -Path $dir | Out-Null
        foreach ($k in $branches.Keys) { & reg.exe export $branches[$k] (Join-Path $dir $k) /y 2>&1 | Out-Null }
    } | Out-Null
    "$($branches.Count) branches exportées"
}

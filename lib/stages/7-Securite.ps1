# Étape 7 — Sécurité : audit (aucune modification, sauf tâches optionnelles)

Register-Task -Id 'sec.windows' -Stage 7 -ReadOnly -Name 'Version de Windows' `
    -Description 'Signale les versions de Windows qui ne reçoivent plus de correctifs de sécurité.' -Action {
    $cv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
    if ([string]$cv.ProductName -match 'Server') { Skip-Task "Windows Server ($($cv.ProductName)) : hors du périmètre de cette vérification." }
    $build = [int]$cv.CurrentBuild
    $ver = if ($cv.PSObject.Properties['DisplayVersion']) { $cv.DisplayVersion } else { $cv.ReleaseId }
    if ($build -lt 22000) {
        Add-Finding -Severity Critique -Title "Windows 10 ($ver) : plus de correctifs gratuits depuis le 14 octobre 2025." -PourClient 'Votre ordinateur est sous Windows 10, qui ne reçoit plus de correctifs de sécurité gratuits.' `
            -Advice 'Passer à Windows 11 si le PC est compatible, sinon souscrire aux mises à jour étendues (ESU).'
        return "Windows 10 $ver"
    }
    # Fin de support des versions de Windows 11 éditions Famille/Pro (à tenir à jour)
    $eol = @{ '21H2' = '2023-10-10'; '22H2' = '2024-10-08'; '23H2' = '2025-11-11'; '24H2' = '2026-10-13'; '25H2' = '2027-10-12' }
    if ($eol.ContainsKey($ver) -and (Get-Date) -gt [datetime]$eol[$ver]) {
        Add-Finding -Severity Attention -Title "Windows 11 $ver n'est plus pris en charge." -PourClient 'Votre version de Windows doit être mise à jour pour rester protégée.' -Advice 'Installer la dernière version via Windows Update.'
    }
    "Windows 11 $ver"
}

Register-Task -Id 'sec.protection' -Stage 7 -ReadOnly -Name 'Antivirus, pare-feu, SmartScreen, UAC' `
    -Description 'Vérifie que les protections de base sont actives.' -Action {
    $ko = 0
    $mp = Get-DefenderState
    $av = @(Get-CimInstance -Namespace root\SecurityCenter2 -ClassName AntiVirusProduct -ErrorAction SilentlyContinue)
    $script:Ctx.Inventory['Antivirus'] = (@($av | Select-Object -ExpandProperty displayName) -join ', ')
    if ($mp -and $mp.AntivirusEnabled) {
        if (-not $mp.RealTimeProtectionEnabled) { $ko++; Add-Finding -Severity Critique -Title 'La protection en temps réel de Defender est désactivée.' -PourClient 'La protection antivirus de votre ordinateur était désactivée.' }
        if ($mp.PSObject.Properties['IsTamperProtected'] -and -not $mp.IsTamperProtected) {
            Add-Finding -Severity Attention -Title 'La protection contre les falsifications est désactivée.' -Advice 'Sécurité Windows > Protection contre les virus > Gérer les paramètres.'
        }
        if ($mp.AntivirusSignatureAge -gt 3) { Add-Finding -Severity Attention -Title "Signatures antivirus vieilles de $($mp.AntivirusSignatureAge) jours." }
    }
    elseif (-not $av) { $ko++; Add-Finding -Severity Critique -Title 'Aucun antivirus actif.' -PourClient 'Aucun antivirus n''était actif sur votre ordinateur.' }

    foreach ($p in Get-NetFirewallProfile -ErrorAction SilentlyContinue) {
        if (-not $p.Enabled) { $ko++; Add-Finding -Severity Critique -Title "Pare-feu désactivé (profil $($p.Name))." -PourClient 'Le pare-feu de Windows était désactivé.' }
    }
    $uac = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' -ErrorAction SilentlyContinue
    if ($uac -and $uac.EnableLUA -eq 0) { $ko++; Add-Finding -Severity Critique -Title 'Le contrôle de compte d''utilisateur (UAC) est désactivé.' }
    elseif ($uac -and $uac.ConsentPromptBehaviorAdmin -eq 0) { Add-Finding -Severity Attention -Title 'UAC réglé sur « Ne jamais m''avertir ».' }
    $ss = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer' -ErrorAction SilentlyContinue
    if ($ss -and $ss.PSObject.Properties['SmartScreenEnabled'] -and $ss.SmartScreenEnabled -eq 'Off') {
        Add-Finding -Severity Attention -Title 'SmartScreen est désactivé.'
    }
    if ($ko -eq 0) { 'Protections actives' } else { "$ko problème(s) critique(s)" }
}

Register-Task -Id 'sec.chiffrement' -Stage 7 -ReadOnly -Name 'BitLocker, TPM et Secure Boot' `
    -Description 'État du chiffrement du disque système, de la puce TPM et du démarrage sécurisé.' -Action {
    $parts = @()
    try {
        $sb = Confirm-SecureBootUEFI -ErrorAction Stop
        $txt = if ($sb) { 'Secure Boot actif' } else { 'Secure Boot inactif' }
        $parts += $txt
        if (-not $sb) { Add-Finding -Severity Attention -Title 'Secure Boot est désactivé.' }
    } catch { $parts += 'BIOS ancien (pas de Secure Boot)' }
    $tpm = Get-Tpm -ErrorAction SilentlyContinue
    if ($tpm) {
        $txt = if ($tpm.TpmPresent -and $tpm.TpmReady) { 'TPM prêt' } else { 'TPM absent ou non prêt' }
        $parts += $txt
    }
    $bl = Get-BitLockerVolume -MountPoint $env:SystemDrive -ErrorAction SilentlyContinue
    if ($bl) {
        $parts += "BitLocker : $($bl.ProtectionStatus)"
        if ($bl.ProtectionStatus -eq 'On' -or $bl.VolumeStatus -ne 'FullyDecrypted') {
            $hasKey = @($bl.KeyProtector | Where-Object { $_.KeyProtectorType -eq 'RecoveryPassword' }).Count -gt 0
            Add-Finding -Severity Attention -Title 'Le disque système est chiffré par BitLocker.' `
                -Detail $(if ($hasKey) { 'Une clé de récupération existe.' } else { 'Aucune clé de récupération numérique !' }) `
                -Advice 'Vérifiez avec le client que sa clé est sauvegardée (aka.ms/myrecoverykey) AVANT toute intervention sur le BIOS ou le disque.'
        }
    }
    $script:Ctx.Inventory['Sécurité matérielle'] = $parts -join ', '
    $parts -join ', '
}

Register-Task -Id 'sec.comptes' -Stage 7 -ReadOnly -Name 'Comptes et accès à distance' `
    -Description 'Administrateurs, comptes sans mot de passe, Bureau à distance, SMBv1.' -Action {
    $admins = @(Get-LocalGroupMember -SID 'S-1-5-32-544' -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Name)
    $script:Ctx.Inventory['Administrateurs'] = $admins -join ', '
    foreach ($u in Get-LocalUser -ErrorAction SilentlyContinue | Where-Object { $_.Enabled }) {
        if (-not $u.PasswordRequired -and $u.PrincipalSource -eq 'Local') {
            Add-Finding -Severity Attention -Title "Compte sans mot de passe obligatoire : $($u.Name)."
        }
    }
    if ($admins.Count -gt 2) { Add-Finding -Severity Info -Title "$($admins.Count) comptes administrateurs." -Detail ($admins -join ', ') }
    $rdp = Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server' -ErrorAction SilentlyContinue
    if ($rdp -and $rdp.fDenyTSConnections -eq 0) {
        Add-Finding -Severity Attention -Title 'Le Bureau à distance est activé.' -Advice 'À désactiver si le client ne l''utilise pas.'
    }
    $smb1 = Get-WindowsOptionalFeature -Online -FeatureName SMB1Protocol -ErrorAction SilentlyContinue
    if ($smb1 -and $smb1.State -eq 'Enabled') {
        Add-Finding -Severity Critique -Title 'SMBv1 est activé (protocole obsolète, exploité par WannaCry).' -Advice 'Tâche optionnelle « Désactiver SMBv1 ».'
    }
    "$($admins.Count) administrateur(s)"
}

Register-Task -Id 'sec.compat11' -Stage 7 -ReadOnly -Name 'Compatibilité Windows 11' `
    -Description 'Sur un PC sous Windows 10 : vérifie TPM 2.0, UEFI/Secure Boot, processeur, mémoire et disque, avec la raison exacte d''un refus.' -Action {
    $cv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
    if ([int]$cv.CurrentBuild -ge 22000) { Skip-Task 'Déjà sous Windows 11.' }
    $ko = @()
    $warn = @()
    $tpm = Get-CimInstance -Namespace root\cimv2\security\microsofttpm -ClassName Win32_Tpm -ErrorAction SilentlyContinue
    if (-not $tpm) { $ko += 'pas de puce TPM active (à activer dans le BIOS : fTPM / PTT ?)' }
    elseif ([double](($tpm.SpecVersion -split ',')[0]) -lt 2.0) { $ko += "TPM $((($tpm.SpecVersion -split ',')[0])) (2.0 requis)" }
    $uefi = $false
    try { Confirm-SecureBootUEFI -ErrorAction Stop | Out-Null; $uefi = $true } catch { }
    if (-not $uefi) { $ko += 'démarrage en BIOS ancien (UEFI requis : conversion possible avec mbr2gpt)' }
    $ram = (Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory
    if ($ram -lt 3.8GB) { $ko += "mémoire $(Format-Size $ram) (4 Go requis)" }
    $sysDisk = Get-Volume -DriveLetter ($env:SystemDrive.TrimEnd(':')) -ErrorAction SilentlyContinue
    if ($sysDisk -and $sysDisk.Size -lt 60GB) { $ko += 'disque système de moins de 64 Go' }
    $cpu = (Get-CimInstance Win32_Processor | Select-Object -First 1).Name
    $cpuOk = $null
    if ($cpu -match 'Core\(TM\) i[3579]-(\d{4,5})') {
        $n = $Matches[1]
        $gen = if ($n.Length -eq 5) { [int]$n.Substring(0, 2) } else { [int]$n.Substring(0, 1) }
        $cpuOk = $gen -ge 8
    }
    elseif ($cpu -match 'Core\(TM\) Ultra|Core\(TM\) [3579] ') { $cpuOk = $true }
    elseif ($cpu -match 'Ryzen \d+ (PRO )?(\d)(\d)\d\d') {
        $series = [int]$Matches[2]
        $cpuOk = $series -ge 3 -or ($series -eq 2 -and $cpu -notmatch '2[24]00G')
    }
    elseif ($cpu -match 'Pentium|Celeron|Atom|Athlon|FX-|A\d+-\d|Core\(TM\)2|Phenom') { $cpuOk = $false }
    if ($cpuOk -eq $false) { $ko += "processeur non pris en charge ($cpu)" }
    elseif ($null -eq $cpuOk) { $warn += "processeur à vérifier dans la liste de Microsoft ($cpu)" }
    if ($ko.Count) {
        Add-Finding -Severity Attention -Title 'Ce PC ne peut pas passer à Windows 11 en l''état.' -PourClient 'Votre ordinateur ne peut pas passer à Windows 11 en l''état.' -Detail ($ko -join "`n") `
            -Advice 'Selon la raison : réglage du BIOS, mise à niveau matérielle, abonnement ESU ou remplacement du PC.'
        $script:Ctx.Inventory['Compatible Windows 11'] = 'Non : ' + ($ko -join ' ; ')
        return 'Non compatible'
    }
    $script:Ctx.Inventory['Compatible Windows 11'] = if ($warn.Count) { 'Probablement (' + ($warn -join ' ; ') + ')' } else { 'Oui' }
    Add-Finding -Severity Info -Title 'Ce PC peut passer à Windows 11.' -PourClient 'Votre ordinateur peut passer gratuitement à Windows 11.' -Detail ($warn -join "`n") -Advice 'Proposer la mise à niveau au client (gratuite).'
    'Compatible'
}

Register-Task -Id 'sec.logiciels' -Stage 7 -ReadOnly -Name 'Logiciels obsolètes' `
    -Description 'Compte les logiciels qui ont une mise à jour en attente (souvent des failles connues).' -Action {
    $wg = Find-Winget
    if (-not $wg) { Skip-Task 'winget introuvable' }
    $n = Get-WingetUpgradeCount $wg
    if ($n -gt 0) {
        Add-Finding -Severity Attention -Title "$n logiciel(s) ne sont pas à jour." -Advice 'Lancer l''étape Mises à jour.'
    }
    if ($n -lt 0) { return 'Résultat de winget non reconnu' }
    "$n en attente"
}

Register-Task -Id 'sec.corriger' -Stage 7 -Name 'Réactiver les protections désactivées' `
    -Description 'Rallume le pare-feu, la protection en temps réel de Defender, SmartScreen et l''UAC s''ils ont été coupés (sauf si un autre produit de sécurité les remplace).' -Action {
    $fixed = @()
    $thirdFw = @(Get-CimInstance -Namespace root\SecurityCenter2 -ClassName FirewallProduct -ErrorAction SilentlyContinue)
    if (-not $thirdFw.Count) {
        foreach ($p in Get-NetFirewallProfile -ErrorAction SilentlyContinue | Where-Object { -not $_.Enabled }) {
            Invoke-Change "Réactivation du pare-feu ($($p.Name))" { Set-NetFirewallProfile -Name $p.Name -Enabled True -ErrorAction Stop } | Out-Null
            $fixed += "pare-feu $($p.Name)"
        }
    }
    $mp = Get-DefenderState
    if ($mp -and $mp.AntivirusEnabled -and -not $mp.RealTimeProtectionEnabled) {
        try {
            Invoke-Change 'Réactivation de la protection en temps réel' { Set-MpPreference -DisableRealtimeMonitoring $false -ErrorAction Stop } | Out-Null
            $fixed += 'temps réel Defender'
        }
        catch { Write-Log 'Impossible de réactiver le temps réel (stratégie de groupe ou protection contre les falsifications).' -Level Warn }
    }
    $ss = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer' -ErrorAction SilentlyContinue
    if ($ss -and $ss.PSObject.Properties['SmartScreenEnabled'] -and $ss.SmartScreenEnabled -eq 'Off') {
        Set-RegValue 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer' 'SmartScreenEnabled' 'Warn' -Type String
        $fixed += 'SmartScreen'
    }
    $uac = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' -ErrorAction SilentlyContinue
    if ($uac -and $uac.PSObject.Properties['EnableLUA'] -and $uac.EnableLUA -eq 0) {
        Set-RegValue 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' 'EnableLUA' 1
        $script:Ctx.RebootPending = $true
        $fixed += 'UAC (après redémarrage)'
    }
    if (-not $fixed) { return 'Rien à corriger' }
    'Réactivé : ' + ($fixed -join ', ')
}

Register-Task -Id 'sec.clebitlocker' -Stage 7 -Presets @() -Name 'Relever la clé de récupération BitLocker (optionnel)' `
    -Description 'Enregistre la clé de récupération du disque système dans le dossier du rapport, à remettre au client. Fichier SENSIBLE : ne pas le laisser sur le PC.' -Action {
    $bl = Get-BitLockerVolume -MountPoint $env:SystemDrive -ErrorAction SilentlyContinue
    if (-not $bl -or $bl.VolumeStatus -eq 'FullyDecrypted') { Skip-Task 'Le disque système n''est pas chiffré.' }
    $keys = @($bl.KeyProtector | Where-Object { $_.KeyProtectorType -eq 'RecoveryPassword' })
    if (-not $keys.Count) {
        Add-Finding -Severity Critique -Title 'Disque chiffré SANS clé de récupération numérique.' -Advice 'Ajouter une clé : manage-bde -protectors -add C: -RecoveryPassword'
        return 'Aucune clé'
    }
    $file = Join-Path $script:Ctx.ReportDir 'CLE-BITLOCKER-SENSIBLE.txt'
    Invoke-Change "Enregistrement de la clé dans $file" {
        $lines = @("Clé de récupération BitLocker — $env:COMPUTERNAME — $(Get-Date -Format 'dd/MM/yyyy')", '')
        foreach ($k in $keys) { $lines += "Identifiant : $($k.KeyProtectorId)"; $lines += "Clé : $($k.RecoveryPassword)"; $lines += '' }
        $lines += 'À conserver en lieu sûr, HORS de cet ordinateur.'
        Set-Content -Path $file -Value $lines -Encoding UTF8
    } | Out-Null
    Add-Finding -Severity Attention -Title 'La clé BitLocker a été relevée dans le dossier du rapport.' -Advice 'Remettez-la au client puis supprimez le fichier de votre clé USB.'
    "$($keys.Count) clé(s) relevée(s)"
}
function Find-RemoteAccessTools {
    <# Logiciels de prise en main à distance installés, en cours ou en service (souvent utilisés par les faux supports). #>
    $names = [ordered]@{
        'AnyDesk' = 'anydesk'; 'TeamViewer' = 'teamviewer'; 'UltraViewer' = 'ultraviewer'; 'RustDesk' = 'rustdesk'
        'Supremo' = 'supremo'; 'AeroAdmin' = 'aeroadmin'; 'ScreenConnect / ConnectWise' = 'screenconnect'
        'LogMeIn' = 'logmein'; 'Splashtop' = 'splashtop'; 'RemotePC' = 'remotepc'; 'Atera' = 'atera'
        'Ammyy Admin' = 'ammyy'; 'Remote Utilities' = 'rutserv'; 'NetSupport' = 'client32'; 'Quick Assist' = 'quickassist'
        'Chrome Remote Desktop' = 'remoting_host'; 'VNC' = 'vnc'; 'GoTo Resolve' = 'gotoresolve'; 'ISL Online' = 'isllight'
    }
    $found = New-Object System.Collections.ArrayList
    $procs = @(Get-Process -ErrorAction SilentlyContinue | ForEach-Object { $_.ProcessName.ToLower() })
    $svcs = @(Get-Service -ErrorAction SilentlyContinue | Where-Object Status -eq 'Running' | ForEach-Object { "$($_.Name) $($_.DisplayName)".ToLower() })
    $keys = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
            'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*'
    $installed = @(Get-ItemProperty $keys -ErrorAction SilentlyContinue | Where-Object { $_.PSObject.Properties['DisplayName'] -and $_.DisplayName } |
        ForEach-Object { $_.DisplayName })
    $portable = @()
    foreach ($prof in Get-UserProfiles) {
        $portable += @(Get-ChildItem (Join-Path $prof 'Downloads'), (Join-Path $prof 'Desktop') -Filter '*.exe' -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName })
    }
    $allowed = @()
    if ($script:Ctx.Config.PSObject.Properties['Securite'] -and $script:Ctx.Config.Securite.PSObject.Properties['AccesDistanceAutorises']) {
        $allowed = @($script:Ctx.Config.Securite.AccesDistanceAutorises)
    }
    foreach ($n in $names.Keys) {
        if ($allowed | Where-Object { $n -like "*$_*" }) { continue }   # outil de l'atelier, autorisé
        $k = $names[$n]
        $state = @()
        if ($procs | Where-Object { $_ -like "*$k*" }) { $state += 'EN COURS' }
        if ($svcs | Where-Object { $_ -like "*$k*" }) { $state += 'service actif' }
        $inst = $installed | Where-Object { $_ -like "*$k*" } | Select-Object -First 1
        if ($inst) { $state += 'installé' }
        $port = $portable | Where-Object { (Split-Path $_ -Leaf) -like "*$k*" } | Select-Object -First 1
        if ($port) { $state += 'exécutable téléchargé' }
        if ($state) {
            $detail = @($inst, $port) | Where-Object { $_ }
            [void]$found.Add([pscustomobject]@{ Nom = $n; Etat = ($state -join ', '); Detail = ($detail -join ' ; ') })
        }
    }
    return , $found
}

Register-Task -Id 'sec.accesdistance' -Stage 7 -ReadOnly -Name 'Logiciels de prise en main à distance' `
    -Description 'Repère AnyDesk, TeamViewer, UltraViewer… installés, en cours ou simplement téléchargés : signe fréquent d''une arnaque au faux support.' -Action {
    $found = Find-RemoteAccessTools
    if (-not $found.Count) { return 'Aucun' }
    $active = @($found | Where-Object { $_.Etat -match 'EN COURS|service' })
    $sev = if ($active.Count) { 'Critique' } else { 'Attention' }
    Add-Finding -Severity $sev -Title "$($found.Count) logiciel(s) de prise en main à distance présent(s)." -PourClient 'Un logiciel permettant de prendre le contrôle de votre ordinateur à distance est installé. Si vous ne l''avez pas installé vous-même, par exemple à la demande d''un inconnu au téléphone, parlez-en à votre technicien.' `
        -Detail (($found | ForEach-Object { "$($_.Nom) : $($_.Etat)" }) -join "`n") `
        -Advice 'Demandez au client s''il les a installés lui-même. Sinon : désinstaller, changer ses mots de passe depuis un autre appareil, prévenir sa banque.'
    "$($found.Count) détecté(s), $($active.Count) actif(s)"
}
Register-Task -Id 'sec.sauvegarde' -Stage 7 -ReadOnly -Name 'Sauvegarde des données du client' `
    -Description 'Vérifie que la sauvegarde automatique configurée par l''atelier tourne bien (date de la dernière réussite).' -Action {
    $f = Join-Path $env:ProgramData 'Atelys\sauvegarde-etat.json'
    if (-not (Test-Path $f)) {
        Add-Finding -Severity Attention -Title 'Aucune sauvegarde automatique des documents.' -PourClient 'Vos documents et photos ne sont sauvegardés nulle part : une sauvegarde automatique vous protégerait en cas de panne ou de vol.' `
            -Advice 'Proposer au client une sauvegarde automatique (Boîte à outils > Chez le client > Sauvegarde automatique).'
        return 'Non configurée'
    }
    $s = Get-Content $f -Raw -Encoding UTF8 | ConvertFrom-Json
    $last = if ($s.DerniereReussite) { [datetime]$s.DerniereReussite } else { $null }
    $days = if ($last) { [int]((Get-Date) - $last).TotalDays } else { 9999 }
    Set-Snapshot 'Jours depuis la dernière sauvegarde' $days
    if ($days -gt [int]$s.AlerteApresJours) {
        $when = if ($last) { "le $($last.ToString('dd/MM/yyyy'))" } else { 'jamais' }
        Add-Finding -Severity Critique -Title "La sauvegarde ne tourne plus : dernière réussite $when." -PourClient 'Votre sauvegarde automatique ne fonctionne plus : rebranchez votre disque de sauvegarde ou contactez-nous.' -Detail "Destination : $($s.Destination) — dernier message : $($s.Message)" `
            -Advice 'Disque externe débranché ou plein ? NAS inaccessible ? Vérifiez avec le client.'
        return "En retard ($days jours)"
    }
    "Dernière sauvegarde il y a $days jour(s)"
}
Register-Task -Id 'sec.smb1' -Stage 7 -Presets @() -Name 'Désactiver SMBv1 (optionnel)' `
    -Description 'Supprime le vieux protocole de partage SMBv1. Peut couper l''accès à de très vieux NAS ou imprimantes.' -Action {
    $smb1 = Get-WindowsOptionalFeature -Online -FeatureName SMB1Protocol -ErrorAction SilentlyContinue
    if (-not $smb1 -or $smb1.State -ne 'Enabled') { return 'SMBv1 déjà désactivé' }
    Invoke-Change 'Désactivation de SMBv1' {
        Disable-WindowsOptionalFeature -Online -FeatureName SMB1Protocol -NoRestart -ErrorAction Stop | Out-Null
    } | Out-Null
    $script:Ctx.RebootPending = $true
    'SMBv1 désactivé (redémarrage nécessaire)'
}

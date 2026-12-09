# Étape 9 — Mise en service d'un PC neuf (ou fraîchement réinstallé), prêt à livrer

Register-Task -Id 'mes.nom' -Stage 9 -Presets 'MiseEnService' -Name 'Nom de l''ordinateur' `
    -Description 'Renomme le PC (paramètre -NomPC ou question au lancement), effectif au redémarrage.' -Action {
    $n = [string]$script:Ctx.NewPcName
    if (-not $n) { Skip-Task 'Aucun nouveau nom demandé.' }
    if ($n -notmatch '^[A-Za-z0-9-]{1,15}$') { throw "Nom invalide : $n (15 caractères max., lettres, chiffres et tirets)" }
    if ($n -eq $env:COMPUTERNAME) { return 'Nom déjà correct' }
    Invoke-Change "Renommage du PC en $n" { Rename-Computer -NewName $n -Force -ErrorAction Stop } | Out-Null
    $script:Ctx.RebootPending = $true
    "Renommé en $n (au redémarrage)"
}

Register-Task -Id 'mes.compte' -Stage 9 -Presets 'MiseEnService' -Name 'Compte du client' `
    -Description 'Crée le compte local du client, en utilisateur standard (plus sûr au quotidien) ; le compte administrateur reste celui de l''installation.' -Action {
    $name = [string]$script:Ctx.ClientAccount
    if (-not $name) { Skip-Task 'Aucun compte client demandé.' }
    if (Get-LocalUser -Name $name -ErrorAction SilentlyContinue) { return "Le compte $name existe déjà" }
    $secret = [string]$script:Ctx.ClientPassword
    Invoke-Change "Création du compte local $name" {
        if ($secret) {
            New-LocalUser -Name $name -Password (ConvertTo-SecureString $secret -AsPlainText -Force) -PasswordNeverExpires -ErrorAction Stop | Out-Null
        }
        else { New-LocalUser -Name $name -NoPassword -ErrorAction Stop | Out-Null }
        $users = (Get-LocalGroup -SID 'S-1-5-32-545').Name
        Add-LocalGroupMember -Group $users -Member $name -ErrorAction SilentlyContinue
    } | Out-Null
    if (-not $secret) {
        Add-Finding -Severity Attention -Title "Le compte $name n'a pas de mot de passe." -Advice 'Conseillez au client d''en définir un (ou un code PIN) dès la livraison.'
    }
    "Compte $name créé (utilisateur standard)"
}

Register-Task -Id 'mes.confidentialite' -Stage 9 -Presets 'MiseEnService' -Name 'Confidentialité' `
    -Description 'Expériences personnalisées, reconnaissance vocale en ligne, collecte de la frappe et de l''écriture manuscrite, historique d''activité : coupés pour tous les comptes, y compris ceux à venir.' -Action {
    Set-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System' 'PublishUserActivities' 0
    Set-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System' 'UploadUserActivities' 0
    $apply = {
        param($h)
        Set-RegValue "$h\Software\Microsoft\Windows\CurrentVersion\Privacy" 'TailoredExperiencesWithDiagnosticDataEnabled' 0
        Set-RegValue "$h\Software\Microsoft\Speech_OneCore\Settings\OnlineSpeechPrivacy" 'HasAccepted' 0
        Set-RegValue "$h\Software\Microsoft\InputPersonalization" 'RestrictImplicitInkCollection' 1
        Set-RegValue "$h\Software\Microsoft\InputPersonalization" 'RestrictImplicitTextCollection' 1
        Set-RegValue "$h\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo" 'Enabled' 0
    }
    foreach ($h in Get-UserHives) { & $apply $h }
    if (-not $script:Ctx.DryRun) { Invoke-OnDefaultProfile $apply }
    'Réglages de confidentialité appliqués'
}

Register-Task -Id 'mes.confort' -Stage 9 -Presets 'MiseEnService' -Name 'Réglages de confort' `
    -Description 'Extensions de fichiers visibles, Explorateur ouvert sur « Ce PC », pas de résultats Bing dans la recherche du menu Démarrer.' -Action {
    $apply = {
        param($h)
        Set-RegValue "$h\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" 'HideFileExt' 0
        Set-RegValue "$h\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" 'LaunchTo' 1
        Set-RegValue "$h\Software\Policies\Microsoft\Windows\Explorer" 'DisableSearchBoxSuggestions' 1
    }
    foreach ($h in Get-UserHives) { & $apply $h }
    if (-not $script:Ctx.DryRun) { Invoke-OnDefaultProfile $apply }
    'Réglages appliqués (visibles à la prochaine ouverture de session)'
}

Register-Task -Id 'mes.alimentation' -Stage 9 -Presets 'MiseEnService' -Name 'Alimentation et veille' `
    -Description 'Mode équilibré ; écran éteint après 15 min (5 sur batterie), veille après 30 min (15 sur batterie).' -Action {
    Invoke-Change 'Réglage de l''alimentation' {
        & powercfg.exe /setactive SCHEME_BALANCED
        & powercfg.exe /change monitor-timeout-ac 15
        & powercfg.exe /change monitor-timeout-dc 5
        & powercfg.exe /change standby-timeout-ac 30
        & powercfg.exe /change standby-timeout-dc 15
    } | Out-Null
    'Alimentation réglée'
}

Register-Task -Id 'mes.protection' -Stage 9 -Presets 'MiseEnService' -Name 'Protection du système' `
    -Description 'Active les points de restauration (5 % du disque) pour pouvoir revenir en arrière après un problème.' -Action {
    Invoke-Change 'Activation de la protection du système (5 %)' {
        Enable-ComputerRestore -Drive "$env:SystemDrive\" -ErrorAction Stop
        & vssadmin.exe resize shadowstorage /for=$env:SystemDrive /on=$env:SystemDrive /maxsize=5% | Out-Null
    } | Out-Null
    'Protection du système activée'
}

Register-Task -Id 'mes.verifications' -Stage 9 -Presets 'MiseEnService' -ReadOnly -Name 'Contrôle avant livraison' `
    -Description 'Activation de Windows, chiffrement de l''appareil et sa clé, partition de récupération : ce qui doit être réglé avant de rendre le PC.' -Action {
    $ok = @()
    $lic = Get-CimInstance SoftwareLicensingProduct -Filter "PartialProductKey IS NOT NULL AND Name LIKE 'Windows%'" -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($lic -and $lic.LicenseStatus -eq 1) { $ok += 'Windows activé' }
    else { Add-Finding -Severity Critique -Title 'Windows n''est pas activé.' -PourClient 'Windows n''est pas activé : la licence est à régulariser.' -Advice 'Connectez le PC à Internet ou saisissez la clé avant la livraison.' }
    $bl = Get-BitLockerVolume -MountPoint $env:SystemDrive -ErrorAction SilentlyContinue
    if ($bl -and $bl.VolumeStatus -ne 'FullyDecrypted') {
        $msa = @(Get-ChildItem 'Registry::HKEY_USERS\*\Software\Microsoft\IdentityCRL\StoredIdentities' -ErrorAction SilentlyContinue).Count
        $sev = if ($msa) { 'Attention' } else { 'Critique' }
        Add-Finding -Severity $sev -Title 'Le chiffrement de l''appareil est actif.' `
            -Detail $(if ($msa) { 'La clé est probablement sauvegardée dans le compte Microsoft.' } else { 'Aucun compte Microsoft : la clé n''est sauvegardée NULLE PART.' }) `
            -Advice 'Relevez la clé (tâche « Relever la clé de récupération BitLocker ») et remettez-la au client, ou désactivez le chiffrement.'
    }
    else { $ok += 'pas de chiffrement' }
    $re = (& reagentc.exe /info) -join ' '
    if ($re -match '(?i)(Enabled|Activé)') { $ok += 'récupération Windows prête' }
    else { Add-Finding -Severity Attention -Title 'L''environnement de récupération de Windows (WinRE) est désactivé.' -Advice 'reagentc /enable' }
    $ok -join ', '
}

# Tâches existantes utiles à une mise en service
Add-TaskPreset -Preset 'MiseEnService' -Ids @(
    'prep.inventaire', 'prep.disques', 'prep.batterie', 'diag.peripheriques',
    'debloat.applis', 'debloat.programmes', 'debloat.publicites', 'debloat.widgets', 'debloat.telemetrie',
    'av.pua', 'update.windows', 'update.logiciels', 'update.store', 'update.office',
    'opt.stockage', 'opt.mesures', 'sec.windows', 'sec.protection', 'sec.chiffrement', 'sec.corriger')

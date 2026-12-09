# Boîte à outils — réparations Windows, comptes et licences, sécurité

# ---------------------------------------------------------------- réparations Windows
Register-Tool -Id 'win.store' -Category 'Réparations Windows' -Name 'Réparer le Microsoft Store et les applications' `
    -Description 'Vide le cache du Store et réenregistre les applications intégrées (menu Démarrer, Paramètres, Calculatrice qui ne s''ouvrent plus).' -Action {
    param($p)
    Start-Process wsreset.exe -ArgumentList '-i' -WindowStyle Hidden -Wait -ErrorAction SilentlyContinue
    'Cache du Store vidé.'
    $n = 0
    foreach ($a in Get-AppxPackage -AllUsers -ErrorAction SilentlyContinue | Where-Object { $_.InstallLocation -and -not $_.IsFramework }) {
        $m = Join-Path $a.InstallLocation 'AppxManifest.xml'
        if (Test-Path $m) {
            try { Add-AppxPackage -DisableDevelopmentMode -Register $m -ErrorAction Stop; $n++ } catch { }
        }
    }
    "$n application(s) réenregistrée(s). Fermez la session et rouvrez-la."
}

Register-Tool -Id 'win.recherche' -Category 'Réparations Windows' -Name 'Réparer la recherche Windows' `
    -Description 'Reconstruit l''index de recherche (la recherche ne trouve plus rien ou consomme beaucoup).' -Action {
    param($p)
    Stop-Service WSearch -Force -ErrorAction SilentlyContinue
    Set-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows Search' -Name 'SetupCompletedSuccessfully' -Value 0 -ErrorAction SilentlyContinue
    Remove-Item (Join-Path $env:ProgramData 'Microsoft\Search\Data\Applications\Windows\*') -Recurse -Force -ErrorAction SilentlyContinue
    Start-Service WSearch -ErrorAction SilentlyContinue
    'Index supprimé : Windows le reconstruit en arrière-plan (quelques heures).'
}

Register-Tool -Id 'win.icones' -Category 'Réparations Windows' -Name 'Reconstruire le cache des icônes et miniatures' `
    -Description 'Icônes blanches, mauvaises miniatures, bureau lent à s''afficher.' -Action {
    param($p)
    Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 1
    foreach ($prof in Get-UserProfiles) {
        Get-ChildItem (Join-Path $prof 'AppData\Local\Microsoft\Windows\Explorer') -Filter '*cache*.db' -ErrorAction SilentlyContinue |
            Remove-Item -Force -ErrorAction SilentlyContinue
        Remove-Item (Join-Path $prof 'AppData\Local\IconCache.db') -Force -ErrorAction SilentlyContinue
    }
    Start-Process explorer.exe
    'Caches supprimés, Explorateur relancé.'
}

Register-Tool -Id 'win.windowsupdate' -Category 'Réparations Windows' -Name 'Débloquer Windows Update' -Confirm 'Réinitialiser complètement Windows Update (l''historique affiché sera vidé) ?' `
    -Description 'Réinitialise services, caches et composants de Windows Update, puis relance une recherche.' -Action {
    param($p)
    $svc = 'wuauserv', 'bits', 'cryptsvc', 'msiserver', 'usosvc'
    Stop-Service $svc -Force -ErrorAction SilentlyContinue
    $stamp = Get-Date -Format 'yyyyMMddHHmm'
    foreach ($d in (Join-Path $env:SystemRoot 'SoftwareDistribution'), (Join-Path $env:SystemRoot 'System32\catroot2')) {
        if (Test-Path $d) { Rename-Item $d "$(Split-Path $d -Leaf).old$stamp" -ErrorAction SilentlyContinue }
    }
    & netsh.exe winhttp reset proxy | Out-Null
    Start-Service $svc -ErrorAction SilentlyContinue
    & UsoClient.exe StartScan 2>$null
    'Windows Update réinitialisé, recherche relancée (Paramètres > Windows Update).'
}

Register-Tool -Id 'win.majrecentes' -Category 'Réparations Windows' -Name 'Désinstaller une mise à jour récente' `
    -Inputs @(@{ Name = 'KB'; Prompt = 'Numéro KB à désinstaller (laisser vide pour seulement lister)'; Default = '' }) `
    -Description 'Liste les mises à jour des 30 derniers jours et désinstalle celle qui pose problème.' -Action {
    param($p)
    Get-HotFix | Where-Object { $_.InstalledOn -gt (Get-Date).AddDays(-30) } | Sort-Object InstalledOn -Descending |
        ForEach-Object { "$($_.HotFixID)  $($_.Description)  installée le $($_.InstalledOn.ToString('dd/MM/yyyy'))" }
    $kb = ([string]$p.KB).ToUpper().Replace('KB', '')
    if ($kb) {
        Start-Process wusa.exe -ArgumentList "/uninstall /kb:$kb /quiet /norestart" -Wait
        "Désinstallation de KB$kb demandée (redémarrage nécessaire). Si elle échoue, passez par les options de récupération."
    }
}

Register-Tool -Id 'win.reparation' -Category 'Réparations Windows' -Name 'SFC + DISM maintenant' `
    -Description 'Répare l''image Windows puis les fichiers système (20 à 40 minutes).' -Action {
    param($p)
    $r = Invoke-External -FilePath 'dism.exe' -Arguments '/Online /Cleanup-Image /RestoreHealth /NoRestart' -TimeoutMinutes 90
    "DISM : code $($r.ExitCode)"
    $s = Invoke-External -FilePath 'sfc.exe' -Arguments '/scannow' -TimeoutMinutes 60 -OutputEncoding Unicode
    ($s.Output -split "`r?`n" | Where-Object { $_.Trim() } | Select-Object -Last 3)
}

Register-Tool -Id 'win.restauration' -Category 'Réparations Windows' -Name 'Créer un point de restauration' `
    -Inputs @(@{ Name = 'Nom'; Prompt = 'Description'; Default = 'Avant intervention' }) `
    -Description 'Avant une manipulation risquée (pilote, registre, logiciel douteux).' -Action {
    param($p)
    Enable-ComputerRestore -Drive "$env:SystemDrive\" -ErrorAction SilentlyContinue
    Set-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore' -Name 'SystemRestorePointCreationFrequency' -Value 0 -Type DWord -ErrorAction SilentlyContinue
    Checkpoint-Computer -Description ([string]$p.Nom) -RestorePointType MODIFY_SETTINGS
    "Point « $($p.Nom) » créé."
}

Register-Tool -Id 'win.pilotes' -Category 'Réparations Windows' -Name 'Sauvegarder les pilotes' `
    -Inputs @(@{ Name = 'Destination'; Prompt = 'Dossier de destination'; Default = "$env:PUBLIC\Documents\Pilotes-$env:COMPUTERNAME" }) `
    -Description 'Exporte tous les pilotes tiers (pour une réinstallation de Windows ou un pilote introuvable).' -Action {
    param($p)
    New-Item -ItemType Directory -Force -Path $p.Destination | Out-Null
    $n = @(Export-WindowsDriver -Online -Destination $p.Destination).Count
    "$n pilote(s) exporté(s) dans $($p.Destination). Réinstallation : pnputil /add-driver `"$($p.Destination)\*.inf`" /subdirs /install"
}

# ---------------------------------------------------------------- comptes et licences
Register-Tool -Id 'acc.liste' -Category 'Comptes et licences' -Name 'Comptes du PC' `
    -Description 'Comptes locaux, type (local / Microsoft), administrateur ou non, dernière connexion, mot de passe obligatoire.' -Action {
    param($p)
    $admins = @(Get-LocalGroupMember -SID 'S-1-5-32-544' -ErrorAction SilentlyContinue | ForEach-Object { ($_.Name -split '\\')[-1] })
    Get-LocalUser | ForEach-Object {
        [pscustomobject]@{
            Compte = $_.Name; Actif = $_.Enabled; Type = $_.PrincipalSource
            Admin = ($admins -contains $_.Name); 'Dernière connexion' = $_.LastLogon; 'Mot de passe requis' = $_.PasswordRequired
        }
    } | Format-TextTable -Property Compte, Actif, Type, Admin, 'Dernière connexion', 'Mot de passe requis'
}

Register-Tool -Id 'acc.motdepasse' -Category 'Comptes et licences' -Name 'Définir le mot de passe d''un compte local' `
    -Inputs @(@{ Name = 'Compte'; Prompt = 'Nom du compte local'; Default = '' }, @{ Name = 'MotDePasse'; Prompt = 'Nouveau mot de passe (vide = aucun mot de passe)'; Default = '' }) `
    -Confirm 'Changer le mot de passe de ce compte ? (Le client doit être d''accord. Les mots de passe enregistrés dans les navigateurs de ce compte peuvent devenir illisibles.)' `
    -Description 'Client qui a oublié son mot de passe de session (compte local uniquement ; un compte Microsoft se réinitialise en ligne).' -Action {
    param($p)
    Stop-IfCancelled $p.Compte 'Compte manquant.'
    $u = Get-LocalUser -Name $p.Compte -ErrorAction Stop
    if ($u.PrincipalSource -ne 'Local') { throw 'Compte Microsoft : réinitialiser sur account.live.com/password/reset.' }
    if ($p.MotDePasse) { $u | Set-LocalUser -Password (ConvertTo-SecureString ([string]$p.MotDePasse) -AsPlainText -Force) }
    else { & net.exe user $p.Compte '""' | Out-Null }
    $u | Enable-LocalUser
    "Mot de passe de « $($p.Compte) » modifié."
}

Register-Tool -Id 'acc.admin' -Category 'Comptes et licences' -Name 'Créer un compte administrateur de dépannage' `
    -Inputs @(@{ Name = 'Compte'; Prompt = 'Nom du compte'; Default = 'Depannage' }, @{ Name = 'MotDePasse'; Prompt = 'Mot de passe'; Default = '' }) `
    -Confirm 'Créer un compte administrateur supplémentaire ? Pensez à le supprimer en fin d''intervention.' `
    -Description 'Compte local temporaire pour travailler sans toucher au profil du client.' -Action {
    param($p)
    Stop-IfCancelled $p.MotDePasse 'Un mot de passe est obligatoire.'
    New-LocalUser -Name $p.Compte -Password (ConvertTo-SecureString ([string]$p.MotDePasse) -AsPlainText -Force) -PasswordNeverExpires -Description 'Compte de dépannage (Atelys)' | Out-Null
    $admGroup = (Get-LocalGroup -SID 'S-1-5-32-544').Name
    Add-LocalGroupMember -Group $admGroup -Member $p.Compte
    "Compte administrateur « $($p.Compte) » créé. Suppression : Remove-LocalUser $($p.Compte)"
}

Register-Tool -Id 'acc.licence' -Category 'Comptes et licences' -Name 'Licence Windows et Office' `
    -Description 'Édition, état d''activation, clé d''origine du BIOS, canal de licence, licences Office détectées.' -Action {
    param($p)
    $key = (Get-CimInstance SoftwareLicensingService).OA3xOriginalProductKey
    "Clé d'origine dans le BIOS : $(if ($key) { $key } else { 'aucune' })"
    Get-CimInstance SoftwareLicensingProduct -Filter "PartialProductKey IS NOT NULL" | ForEach-Object {
        $state = @{ 0 = 'Sans licence'; 1 = 'Activé'; 2 = 'Période de grâce'; 3 = 'Grâce supplémentaire'; 4 = 'Non authentique'; 5 = 'Notification'; 6 = 'Grâce étendue' }[[int]$_.LicenseStatus]
        "$($_.Name) — $state — clé …$($_.PartialProductKey) — $($_.ProductKeyChannel)"
    }
}

# ---------------------------------------------------------------- sécurité
Register-Tool -Id 'secu.horsligne' -Category 'Sécurité' -Name 'Analyse Defender hors ligne (rootkits)' -Confirm 'Le PC va redémarrer pour une analyse d''environ 15 minutes hors de Windows. Continuer ?' `
    -Description 'Analyse avant le démarrage de Windows : détecte ce qui se cache pendant que Windows tourne.' -Action {
    param($p)
    Start-MpWDOScan
    'Redémarrage pour l''analyse hors ligne…'
}

Register-Tool -Id 'secu.distance' -Category 'Sécurité' -Name 'Arnaque au faux support : logiciels de prise en main' `
    -Description 'Recherche les logiciels de prise en main à distance installés ou en cours (AnyDesk, TeamViewer, UltraViewer…) et les connexions actives. Pour les victimes d''un faux support technique.' -Action {
    param($p)
    $found = Find-RemoteAccessTools
    if (-not $found.Count) { return 'Aucun logiciel de prise en main à distance détecté.' }
    foreach ($f in $found) { "$($f.Nom) — $($f.Etat) — $($f.Detail)" }
    'Si le client n''a pas installé ces logiciels lui-même : désinstallez-les, changez ses mots de passe (banque en priorité) depuis un autre appareil et prévenez sa banque.'
}

Register-Tool -Id 'secu.navigateurs' -Category 'Sécurité' -Name 'Notifications de navigateur abusives' `
    -Description 'Liste les sites autorisés à envoyer des notifications (fausses alertes virus) dans Chrome et Edge.' -Action {
    param($p)
    foreach ($prof in Get-UserProfiles) {
        foreach ($b in @(@('Chrome', 'AppData\Local\Google\Chrome\User Data'), @('Edge', 'AppData\Local\Microsoft\Edge\User Data'))) {
            foreach ($pref in Get-ChildItem (Join-Path $prof $b[1]) -Filter 'Preferences' -Recurse -Depth 1 -ErrorAction SilentlyContinue) {
                try {
                    $j = Get-Content $pref.FullName -Raw -Encoding UTF8 | ConvertFrom-Json
                    $n = $j.profile.content_settings.exceptions.notifications
                    if (-not $n) { continue }
                    foreach ($site in $n.PSObject.Properties) {
                        if ($site.Value.setting -eq 1) { "$(Split-Path $prof -Leaf) / $($b[0]) : $($site.Name -replace ',\*$', '')" }
                    }
                } catch { }
            }
        }
    }
    'Pour retirer : Paramètres du navigateur > Confidentialité > Paramètres des sites > Notifications.'
}

Register-Tool -Id 'secu.hosts' -Category 'Sécurité' -Name 'Remettre le fichier hosts d''origine' -Confirm 'Remplacer le fichier hosts par celui d''origine (une copie de l''actuel est conservée) ?' `
    -Description 'Supprime les redirections ajoutées par un logiciel malveillant ou un bloqueur.' -Action {
    param($p)
    $h = Join-Path $env:SystemRoot 'System32\drivers\etc\hosts'
    Copy-Item $h "$h.atelys-$(Get-Date -Format 'yyyyMMddHHmm').bak" -Force
    Set-Content -Path $h -Encoding ASCII -Value @('# Fichier hosts d''origine (rétabli par Atelys)', '#', '# 127.0.0.1       localhost', '# ::1             localhost')
    & ipconfig.exe /flushdns | Out-Null
    'Fichier hosts rétabli (copie de l''ancien à côté).'
}

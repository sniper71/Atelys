# Boîte à outils — chez le client : maintenance préventive, assistance à distance, sauvegarde automatique

$script:AgentRoot = Join-Path $env:ProgramData 'Atelys'

# ---------------------------------------------------------------- maintenance préventive
Register-Tool -Id 'cli.maintenance' -Category 'Chez le client' -Name 'Installer la maintenance préventive' `
    -Inputs @(@{ Name = 'Client'; Prompt = 'Nom du client (repris dans les alertes)'; Default = '' },
              @{ Name = 'Frequence'; Prompt = 'Fréquence de l''audit'; Default = 'mensuelle'; Choices = @('mensuelle', 'hebdomadaire') }) `
    -Confirm 'Installer sur ce PC un audit automatique (lecture seule) qui préviendra l''atelier en cas de problème ? À faire avec l''accord du client.' `
    -Description 'Copie Atelys sur le PC et planifie un audit en lecture seule. L''atelier est prévenu (webhook, et e-mail si configuré) dès qu''un disque faiblit, que la sauvegarde s''arrête, qu''un antivirus est coupé…' -Action {
    param($p)
    $cfg = $script:Ctx.Config
    if (-not $cfg.Notification.Webhook -and -not ($cfg.Maintenance.EnvoyerParEmail -and $cfg.Maintenance.EmailAtelier)) {
        throw 'Renseignez d''abord un webhook (Notification) ou l''envoi par e-mail (Maintenance) dans profil.json : sinon personne ne serait prévenu.'
    }
    $dest = Join-Path $script:AgentRoot 'programme'
    New-Item -ItemType Directory -Force -Path $dest | Out-Null
    foreach ($item in 'Atelys.ps1', 'VERSION', 'lib', 'config', 'lang') {
        if (-not (Test-Path (Join-Path $script:Ctx.Root $item))) { continue }
        Copy-Item (Join-Path $script:Ctx.Root $item) $dest -Recurse -Force
    }
    # Réglages réduits : jamais de mot de passe SMTP chez le client, sauf choix explicite
    $agentCfg = [ordered]@{
        Langue = $cfg.Langue; Atelier = $cfg.Atelier; Notification = $cfg.Notification; Maintenance = $cfg.Maintenance; Securite = $cfg.Securite
        Devis = @{ Actif = $false }; MiseAJour = $cfg.MiseAJour
    }
    if ($cfg.Maintenance.EnvoyerParEmail) { $agentCfg['Email'] = $cfg.Email }
    $agentCfg | ConvertTo-Json -Depth 6 | Set-Content (Join-Path $dest 'config\profil.json') -Encoding UTF8
    Remove-Item (Join-Path $dest 'config\profils') -Recurse -Force -ErrorAction SilentlyContinue
    $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $args2 = "-NoProfile -ExecutionPolicy Bypass -File `"$dest\Atelys.ps1`" -Mode Audit -Auto -Maintenance -SansMiseAJour " +
             "-DossierRapports `"$script:AgentRoot\rapports`" -Client `"$($p.Client)`" -Technicien Maintenance"
    $action = New-ScheduledTaskAction -Execute $ps -Argument $args2
    $at = [datetime]::Today.Add([timespan]$cfg.Maintenance.Heure)
    $trigger = if ($p.Frequence -eq 'hebdomadaire') { New-ScheduledTaskTrigger -Weekly -DaysOfWeek Tuesday -At $at }
               else { New-ScheduledTaskTrigger -Weekly -WeeksInterval 4 -DaysOfWeek Tuesday -At $at }
    $settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -ExecutionTimeLimit (New-TimeSpan -Hours 2) -AllowStartIfOnBatteries
    $principal = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -RunLevel Highest -LogonType ServiceAccount
    Register-ScheduledTask -TaskName 'Atelys-Maintenance' -Action $action -Trigger $trigger -Settings $settings -Principal $principal -Force | Out-Null
    # Registre des contrats, côté atelier (dossier des rapports, sur la clé en usage portable)
    try {
        $reg = Join-Path (Get-ReportRoot) 'contrats.csv'
        if (-not (Test-Path $reg)) { Set-Content $reg 'Client;Ordinateur;Cle;Debut;Frequence;Retire' -Encoding UTF8 }
        Add-Content $reg ('{0};{1};{2};{3};{4};' -f ([string]$p.Client -replace ';', ','), $env:COMPUTERNAME, (Get-MachineKey), (Get-Date -Format 'yyyy-MM-dd'), $p.Frequence) -Encoding UTF8
    } catch { "Contrat non enregistré dans le registre : $($_.Exception.Message)" }
    "Maintenance préventive installée ($($p.Frequence), le mardi à $($cfg.Maintenance.Heure)) dans $dest."
    'Test immédiat : Start-ScheduledTask Atelys-Maintenance'
}

Register-Tool -Id 'cli.maintenance.retirer' -Category 'Chez le client' -Name 'Retirer la maintenance préventive' `
    -Confirm 'Supprimer l''audit automatique et le programme Atelys de ce PC ?' `
    -Description 'Supprime la tâche planifiée et la copie d''Atelys (les rapports déjà produits sont conservés).' -Action {
    param($p)
    Unregister-ScheduledTask -TaskName 'Atelys-Maintenance' -Confirm:$false -ErrorAction SilentlyContinue
    Remove-Item (Join-Path $script:AgentRoot 'programme') -Recurse -Force -ErrorAction SilentlyContinue
    $reg = Join-Path (Get-ReportRoot) 'contrats.csv'
    if (Test-Path $reg) {
        $key = Get-MachineKey
        $rows = @(Import-Csv $reg -Delimiter ';' -Encoding UTF8)
        foreach ($r in $rows) { if ($r.Cle -eq $key -and -not $r.Retire) { $r.Retire = (Get-Date -Format 'yyyy-MM-dd') } }
        $rows | Export-Csv $reg -Delimiter ';' -Encoding UTF8 -NoTypeInformation
    }
    'Maintenance préventive retirée.'
}

# ---------------------------------------------------------------- assistance à distance
Register-Tool -Id 'cli.assistance' -Category 'Chez le client' -Name 'Installer l''assistance à distance (RustDesk)' `
    -Confirm 'Installer RustDesk et une icône « Appeler mon technicien » sur le bureau ? À faire avec l''accord du client.' `
    -Description 'Installe RustDesk (libre), le relie à votre serveur si configuré, crée un raccourci au nom de l''atelier et note l''identifiant du PC dans ses notes.' -Action {
    param($p)
    $exe = Join-Path $env:ProgramFiles 'RustDesk\rustdesk.exe'
    if (-not (Test-Path $exe)) {
        $wg = Find-Winget
        if (-not $wg) { throw 'winget introuvable' }
        $r = Invoke-External -FilePath $wg -TimeoutMinutes 15 -OutputEncoding UTF8 -Arguments 'install --id RustDesk.RustDesk -e --silent --accept-package-agreements --accept-source-agreements --disable-interactivity'
        if (-not (Test-Path $exe)) { throw "Installation de RustDesk échouée (code $($r.ExitCode))." }
        'RustDesk installé.'
        Start-Sleep -Seconds 5
    }
    $a = $script:Ctx.Config.Assistance
    if ($a.ConfigServeur) { & $exe --config ([string]$a.ConfigServeur) | Out-Null; 'Relié au serveur de l''atelier.' }
    if ($a.MotDePasse) { & $exe --password ([string]$a.MotDePasse) | Out-Null; 'Mot de passe permanent défini (accès sans surveillance).' }
    $id = (& $exe --get-id | Out-String).Trim()
    $label = if ($a.NomRaccourci) { [string]$a.NomRaccourci } elseif ($script:Ctx.Config.Atelier.Nom) { "Assistance $($script:Ctx.Config.Atelier.Nom)" } else { 'Appeler mon technicien' }
    $lnk = Join-Path ([Environment]::GetFolderPath('CommonDesktopDirectory')) "$label.lnk"
    $sh = New-Object -ComObject WScript.Shell
    $s = $sh.CreateShortcut($lnk)
    $s.TargetPath = $exe
    $s.Save()
    "Raccourci « $label » créé sur le bureau."
    if ($id) {
        $f = Get-NotesPath
        New-Item -ItemType Directory -Force -Path (Split-Path $f) | Out-Null
        Add-Content -Path $f -Encoding UTF8 -Value "$(Get-Date -Format 'dd/MM/yyyy HH:mm') — Atelys — Identifiant RustDesk : $id"
        "Identifiant RustDesk de ce PC : $id (enregistré dans les notes du PC)"
    }
    'Pensez à ajouter « RustDesk » dans Securite.AccesDistanceAutorises de profil.json pour qu''Atelys ne le signale pas.'
}

# ---------------------------------------------------------------- sauvegarde automatique
Register-Tool -Id 'cli.sauvegarde' -Category 'Chez le client' -Name 'Sauvegarde automatique des documents' `
    -Inputs @(@{ Name = 'Destination'; Prompt = 'Destination (disque externe ex. E:\  ou partage réseau ex. \\NAS\Sauvegardes)'; Default = '' },
              @{ Name = 'Frequence'; Prompt = 'Fréquence'; Default = 'quotidienne'; Choices = @('quotidienne', 'hebdomadaire') }) `
    -Description 'Programme une copie des documents de tous les comptes (Bureau, Documents, Images, Vidéos, Musique) vers un disque externe ou un NAS. La maintenance préventive et la révision vérifient qu''elle tourne.' -Action {
    param($p)
    Stop-IfCancelled $p.Destination 'Destination manquante.'
    $destRoot = ([string]$p.Destination).TrimEnd('\')
    New-Item -ItemType Directory -Force -Path $script:AgentRoot | Out-Null
    $scriptPath = Join-Path $script:AgentRoot 'sauvegarde.ps1'
    $state = Join-Path $script:AgentRoot 'sauvegarde-etat.json'
    $alert = if ($p.Frequence -eq 'hebdomadaire') { 10 } else { 3 }
    $body = @"
# Sauvegarde automatique installée par Atelys le $(Get-Date -Format 'dd/MM/yyyy')
`$dest = '$destRoot'
`$state = '$state'
`$etat = [ordered]@{ Destination = `$dest; AlerteApresJours = $alert; DerniereTentative = (Get-Date).ToString('o'); DerniereReussite = `$null; Message = '' }
if (Test-Path `$state) { try { `$old = Get-Content `$state -Raw | ConvertFrom-Json; `$etat.DerniereReussite = `$old.DerniereReussite } catch { } }
if (-not (Test-Path `$dest)) {
    `$etat.Message = 'Destination absente (disque débranché ou NAS injoignable)'
}
else {
    `$worst = 0
    `$profiles = Get-CimInstance Win32_UserProfile | Where-Object { -not `$_.Special -and `$_.LocalPath -and (Test-Path `$_.LocalPath) }
    foreach (`$pr in `$profiles) {
        `$user = Split-Path `$pr.LocalPath -Leaf
        foreach (`$f in 'Desktop', 'Documents', 'Pictures', 'Videos', 'Music') {
            `$src = Join-Path `$pr.LocalPath `$f
            if (-not (Test-Path `$src)) { continue }
            & robocopy.exe `$src (Join-Path `$dest "`$env:COMPUTERNAME\`$user\`$f") /E /COPY:DAT /R:1 /W:1 /XJ /MT:8 /NP /NFL /NDL /XF desktop.ini thumbs.db | Out-Null
            if (`$LASTEXITCODE -gt `$worst) { `$worst = `$LASTEXITCODE }
        }
    }
    if (`$worst -lt 8) { `$etat.DerniereReussite = (Get-Date).ToString('o'); `$etat.Message = 'OK' }
    else { `$etat.Message = "Copie incomplète (code robocopy `$worst)" }
}
`$etat | ConvertTo-Json | Set-Content -Path `$state -Encoding UTF8
"@
    Set-Content -Path $scriptPath -Value $body -Encoding UTF8
    $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $action = New-ScheduledTaskAction -Execute $ps -Argument "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$scriptPath`""
    $trigger = if ($p.Frequence -eq 'hebdomadaire') { New-ScheduledTaskTrigger -Weekly -DaysOfWeek Friday -At '12:30' } else { New-ScheduledTaskTrigger -Daily -At '12:30' }
    $settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -ExecutionTimeLimit (New-TimeSpan -Hours 6)
    if ($destRoot.StartsWith('\\')) {
        # Un partage réseau demande les identifiants de l'utilisateur : la tâche tourne avec sa session
        $user = (Get-CimInstance Win32_ComputerSystem).UserName
        $principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Highest
        $note = "La sauvegarde vers le NAS tourne quand $user a ouvert sa session ; enregistrez ses identifiants du NAS dans Windows (Gestionnaire d'identification)."
    }
    else {
        $principal = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -RunLevel Highest -LogonType ServiceAccount
        $note = 'Branchez le disque externe au moins une fois par semaine : la sauvegarde se lance dès qu''il est présent.'
    }
    Register-ScheduledTask -TaskName 'Atelys-Sauvegarde' -Action $action -Trigger $trigger -Settings $settings -Principal $principal -Force | Out-Null
    Start-ScheduledTask -TaskName 'Atelys-Sauvegarde'
    "Sauvegarde $($p.Frequence) programmée vers $destRoot ; une première copie démarre maintenant."
    $note
}

Register-Tool -Id 'cli.sauvegarde.etat' -Category 'Chez le client' -Name 'État de la sauvegarde automatique' `
    -Description 'Destination, dernière tentative, dernière réussite, message.' -Action {
    param($p)
    $f = Join-Path $script:AgentRoot 'sauvegarde-etat.json'
    if (-not (Test-Path $f)) { return 'Aucune sauvegarde automatique configurée sur ce PC (ou pas encore lancée).' }
    $s = Get-Content $f -Raw -Encoding UTF8 | ConvertFrom-Json
    "Destination : $($s.Destination)"
    "Dernière tentative : $(if ($s.DerniereTentative) { ([datetime]$s.DerniereTentative).ToString('dd/MM/yyyy HH:mm') })"
    "Dernière réussite : $(if ($s.DerniereReussite) { ([datetime]$s.DerniereReussite).ToString('dd/MM/yyyy HH:mm') } else { 'jamais' })"
    "Message : $($s.Message)"
}

# Boîte à outils — consoles Windows et système

# ---------------------------------------------------------------- raccourcis vers les consoles
$consoles = @(
    @('con.peripheriques', 'Gestionnaire de périphériques', 'devmgmt.msc', ''),
    @('con.disques', 'Gestion des disques', 'diskmgmt.msc', ''),
    @('con.ordinateur', 'Gestion de l''ordinateur', 'compmgmt.msc', ''),
    @('con.services', 'Services', 'services.msc', ''),
    @('con.evenements', 'Observateur d''événements', 'eventvwr.msc', ''),
    @('con.taches', 'Planificateur de tâches', 'taskschd.msc', ''),
    @('con.fiabilite', 'Moniteur de fiabilité', 'perfmon.exe', '/rel'),
    @('con.ressources', 'Moniteur de ressources', 'resmon.exe', ''),
    @('con.programmes', 'Programmes et fonctionnalités', 'appwiz.cpl', ''),
    @('con.reseau', 'Connexions réseau', 'ncpa.cpl', ''),
    @('con.alimentation', 'Options d''alimentation', 'powercfg.cpl', ''),
    @('con.parefeu', 'Pare-feu (avancé)', 'wf.msc', ''),
    @('con.registre', 'Éditeur du registre', 'regedit.exe', ''),
    @('con.msconfig', 'Configuration du système', 'msconfig.exe', ''),
    @('con.infos', 'Informations système', 'msinfo32.exe', ''),
    @('con.demarrage', 'Programmes au démarrage', 'taskmgr.exe', '/0 /startup'),
    @('con.restauration', 'Restauration du système', 'rstrui.exe', ''),
    @('con.utilisateurs', 'Comptes d''utilisateurs (avancé)', 'netplwiz.exe', ''),
    @('con.imprimantes', 'Imprimantes', 'control.exe', 'printers'),
    @('con.variables', 'Variables d''environnement', 'rundll32.exe', 'sysdm.cpl,EditEnvironmentVariables')
)
foreach ($c in $consoles) {
    $exe = $c[2]; $arg = $c[3]
    Register-Tool -Id $c[0] -Category 'Consoles Windows' -Name $c[1] -Kind Lancer -Description "Ouvre : $exe $arg" -Action ([scriptblock]::Create(
        "param(`$p) if ('$arg') { Start-Process -FilePath '$exe' -ArgumentList '$arg' } else { Start-Process -FilePath '$exe' }"))
}

# ---------------------------------------------------------------- système
Register-Tool -Id 'sys.fiche' -Category 'Système' -Name 'Fiche express du PC (copiée)' `
    -Description 'Modèle, n° de série, clé Windows d''origine, processeur, mémoire, disques, Windows, dernier démarrage. Copiée dans le presse-papiers.' -Action {
    param($p)
    $cs = Get-CimInstance Win32_ComputerSystem
    $bios = Get-CimInstance Win32_BIOS
    $os = Get-CimInstance Win32_OperatingSystem
    $cv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
    $key = (Get-CimInstance SoftwareLicensingService).OA3xOriginalProductKey
    $lines = @(
        "PC : $env:COMPUTERNAME — $($cs.Manufacturer) $($cs.Model)",
        "N° de série : $($bios.SerialNumber)",
        "Windows : $($os.Caption) $(if ($cv.PSObject.Properties['DisplayVersion']) { $cv.DisplayVersion }) (build $($cv.CurrentBuild).$($cv.UBR))",
        "Clé Windows d'origine (BIOS) : $(if ($key) { $key } else { 'aucune' })",
        "Processeur : $((Get-CimInstance Win32_Processor | Select-Object -First 1).Name.Trim())",
        "Mémoire : $(Format-Size $cs.TotalPhysicalMemory)",
        "Disques : $((Get-PhysicalDisk | ForEach-Object { "$($_.FriendlyName) $(Format-Size $_.Size) $($_.MediaType) [$($_.HealthStatus)]" }) -join ' ; ')",
        "Démarré le : $($os.LastBootUpTime.ToString('dd/MM/yyyy HH:mm'))",
        "Utilisateur : $($cs.UserName)"
    )
    try { Set-Clipboard -Value ($lines -join "`r`n") } catch { }
    $lines
    '(copié dans le presse-papiers)'
}

Register-Tool -Id 'sys.rapports' -Category 'Système' -Name 'Rapports Windows (batterie, énergie, fiabilité)' `
    -Description 'Génère les rapports intégrés de Windows dans un dossier et les ouvre. Le rapport d''énergie prend 60 secondes.' -Action {
    param($p)
    $dir = Join-Path $env:PUBLIC "Documents\Atelys-rapports-$(Get-Date -Format 'yyyyMMdd-HHmm')"
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    if (Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue) {
        & powercfg.exe /batteryreport /output (Join-Path $dir 'batterie.html') | Out-Null
        'Rapport de batterie : batterie.html'
    }
    & powercfg.exe /energy /output (Join-Path $dir 'energie.html') /duration 60 | Out-Null
    'Rapport d''énergie : energie.html'
    & powercfg.exe /sleepstudy /output (Join-Path $dir 'veille.html') 2>$null | Out-Null
    Start-Process explorer.exe $dir
    "Dossier : $dir"
}

Register-Tool -Id 'sys.bios' -Category 'Système' -Name 'Redémarrer dans le BIOS / UEFI' -Confirm 'Le PC va redémarrer immédiatement dans le BIOS. Continuer ?' `
    -Description 'Redémarre directement dans les réglages du micrologiciel (PC UEFI uniquement).' -Action {
    param($p)
    & shutdown.exe /r /fw /t 3
    if ($LASTEXITCODE -ne 0) { 'Ce PC ne permet pas le redémarrage direct dans le BIOS (BIOS ancien) : utilisez la touche au démarrage (F2, Suppr…).' }
}

Register-Tool -Id 'sys.sansechec' -Category 'Système' -Name 'Redémarrer en mode sans échec' `
    -Inputs @(@{ Name = 'Type'; Prompt = 'Mode sans échec'; Default = 'minimal'; Choices = @('minimal', 'reseau') }) `
    -Confirm 'Le PC va redémarrer en mode sans échec (pensez à l''outil « Quitter le mode sans échec » ensuite). Continuer ?' `
    -Description 'Programme le mode sans échec (avec ou sans réseau) puis redémarre.' -Action {
    param($p)
    $mode = if ($p.Type -eq 'reseau') { 'network' } else { 'minimal' }
    & bcdedit.exe /set '{current}' safeboot $mode | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'bcdedit a échoué' }
    & shutdown.exe /r /t 5
    'Redémarrage en mode sans échec dans 5 secondes.'
}

Register-Tool -Id 'sys.sortirsansechec' -Category 'Système' -Name 'Quitter le mode sans échec' `
    -Description 'Annule le démarrage en mode sans échec programmé (à lancer depuis le mode sans échec).' -Action {
    param($p)
    & bcdedit.exe /deletevalue '{current}' safeboot 2>$null | Out-Null
    'Le prochain démarrage sera normal. Redémarrez quand vous voulez.'
}

Register-Tool -Id 'sys.winre' -Category 'Système' -Name 'Redémarrer dans les options de récupération' -Confirm 'Le PC va redémarrer dans l''environnement de récupération (WinRE). Continuer ?' `
    -Description 'Pour réparer le démarrage, désinstaller une mise à jour, invite de commandes hors Windows…' -Action {
    param($p)
    & reagentc.exe /boottore | Out-Null
    & shutdown.exe /r /t 3
    'Redémarrage vers WinRE.'
}

Register-Tool -Id 'sys.explorateur' -Category 'Système' -Name 'Redémarrer l''Explorateur' `
    -Description 'Relance la barre des tâches et le bureau quand ils sont figés.' -Action {
    param($p)
    Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 2
    if (-not (Get-Process explorer -ErrorAction SilentlyContinue)) { Start-Process explorer.exe }
    'Explorateur relancé.'
}

Register-Tool -Id 'sys.hibernation' -Category 'Système' -Name 'Veille prolongée et démarrage rapide' `
    -Inputs @(@{ Name = 'Etat'; Prompt = 'Activer ou désactiver'; Default = 'desactiver'; Choices = @('activer', 'desactiver') }) `
    -Description 'Désactiver règle beaucoup de problèmes de démarrage, de pilotes et de double démarrage, et libère hiberfil.sys.' -Action {
    param($p)
    if ($p.Etat -eq 'activer') { & powercfg.exe /hibernate on; 'Veille prolongée et démarrage rapide activés.' }
    else { & powercfg.exe /hibernate off; 'Veille prolongée et démarrage rapide désactivés (hiberfil.sys supprimé).' }
}

Register-Tool -Id 'sys.peripheriques' -Category 'Système' -Name 'Périphériques en erreur' `
    -Description 'Liste les périphériques avec un pilote manquant ou en échec, avec le code d''erreur et l''identifiant matériel pour chercher le pilote.' -Action {
    param($p)
    $bad = @(Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue | Where-Object { $_.Status -in 'Error', 'Degraded', 'Unknown' })
    if (-not $bad.Count) { return 'Aucun périphérique en erreur.' }
    foreach ($d in $bad) {
        $hw = (Get-PnpDeviceProperty -InstanceId $d.InstanceId -KeyName 'DEVPKEY_Device_HardwareIds' -ErrorAction SilentlyContinue).Data | Select-Object -First 1
        $code = (Get-PnpDeviceProperty -InstanceId $d.InstanceId -KeyName 'DEVPKEY_Device_ProblemCode' -ErrorAction SilentlyContinue).Data
        "$($d.FriendlyName) [$($d.Class)] — code $code — $hw"
    }
}

Register-Tool -Id 'sys.processus' -Category 'Système' -Name 'Ce qui ralentit le PC maintenant' `
    -Description 'Les 10 processus les plus gourmands en processeur et en mémoire, et l''occupation du disque.' -Action {
    param($p)
    $cpuCount = [Environment]::ProcessorCount
    $s1 = Get-Process | Select-Object Id, ProcessName, CPU
    Start-Sleep -Seconds 3
    $s2 = Get-Process | Select-Object Id, ProcessName, CPU, WorkingSet64
    $rows = foreach ($x in $s2) {
        $a = $s1 | Where-Object Id -eq $x.Id | Select-Object -First 1
        $d = if ($a -and $x.CPU) { ($x.CPU - $a.CPU) / 3 / $cpuCount * 100 } else { 0 }
        [pscustomobject]@{ Processus = $x.ProcessName; 'CPU %' = [Math]::Round($d, 1); 'Mémoire' = Format-Size $x.WorkingSet64; Octets = $x.WorkingSet64 }
    }
    '--- Processeur ---'
    $rows | Sort-Object 'CPU %' -Descending | Select-Object -First 10 | Format-TextTable -Property Processus, 'CPU %', 'Mémoire'
    '--- Mémoire ---'
    $rows | Sort-Object Octets -Descending | Select-Object -First 10 | Format-TextTable -Property Processus, 'Mémoire'
    $os = Get-CimInstance Win32_OperatingSystem
    "Mémoire utilisée : $([Math]::Round(100 - 100 * $os.FreePhysicalMemory / $os.TotalVisibleMemorySize)) %"
    $disk = (Get-Counter '\PhysicalDisk(_Total)\% Idle Time' -ErrorAction SilentlyContinue).CounterSamples.CookedValue
    if ($null -ne $disk) { "Disque occupé : $([Math]::Round(100 - $disk)) %" }
}

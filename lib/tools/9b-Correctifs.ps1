# Boîte à outils — scripts de correction (utilisés par les corrections proposées du rapport, ou à la demande)

$script:FixBackupDir = Join-Path $env:ProgramData 'Atelys\corrections'

Register-Tool -Id 'fix.signatures' -Category 'Réparations Windows' -Name 'Mettre à jour les signatures de Defender' `
    -Description 'Télécharge les dernières définitions de virus de Microsoft Defender.' -Action {
    param($p)
    try { Update-MpSignature -ErrorAction Stop }
    catch {
        $mp = Join-Path $env:ProgramFiles 'Windows Defender\MpCmdRun.exe'
        if (-not (Test-Path $mp)) { throw "Mise à jour impossible : $($_.Exception.Message)" }
        [void](Invoke-External -FilePath $mp -Arguments '-SignatureUpdate' -TimeoutMinutes 15)
    }
    $s = Get-MpComputerStatus -ErrorAction SilentlyContinue
    if ($s) { "Signatures du $($s.AntivirusSignatureLastUpdated.ToString('dd/MM/yyyy HH:mm')) (version $($s.AntivirusSignatureVersion))." }
}

Register-Tool -Id 'fix.securitewindows' -Category 'Réparations Windows' -Name 'Ouvrir les réglages de Sécurité Windows' -Kind Lancer `
    -Description 'Page « Paramètres de protection contre les virus » : protection contre les falsifications, protection en temps réel, protection cloud.' -Action {
    param($p)
    Start-Process 'windowsdefender://threatsettings'
}

Register-Tool -Id 'fix.proxy' -Category 'Réparations Windows' -Name 'Supprimer les proxys imposés' `
    -Description 'Remet la connexion en direct : proxy système (WinHTTP), proxy et script de configuration de chaque compte. Les anciennes valeurs sont notées dans le journal.' -Action {
    param($p)
    $r = Invoke-External -FilePath 'netsh.exe' -Arguments 'winhttp reset proxy' -TimeoutMinutes 1
    'Proxy système (WinHTTP) : remis en connexion directe.'
    $n = 0
    foreach ($h in Get-UserHives) {
        $k = "$h\Software\Microsoft\Windows\CurrentVersion\Internet Settings"
        $v = Get-ItemProperty $k -ErrorAction SilentlyContinue
        if (-not $v) { continue }
        if ($v.PSObject.Properties['ProxyEnable'] -and $v.ProxyEnable -eq 1) {
            Write-Log "Ancien proxy ($($h -replace '^.*\\', '')) : $($v.ProxyServer)" -Level Detail
            Set-ItemProperty $k -Name ProxyEnable -Value 0
            Remove-ItemProperty $k -Name ProxyServer -ErrorAction SilentlyContinue
            $n++
        }
        if ($v.PSObject.Properties['AutoConfigURL'] -and $v.AutoConfigURL) {
            Write-Log "Ancien script de proxy : $($v.AutoConfigURL)" -Level Detail
            Remove-ItemProperty $k -Name AutoConfigURL -ErrorAction SilentlyContinue
            $n++
        }
    }
    foreach ($pol in 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\CurrentVersion\Internet Settings') {
        if (Test-Path $pol) { Write-Log "Une stratégie impose les réglages de proxy : $pol (à vérifier)" -Level Warn }
    }
    "$n réglage(s) de proxy supprimé(s) dans les comptes. Fermez et rouvrez les navigateurs."
}

Register-Tool -Id 'fix.demarrage' -Category 'Réparations Windows' -Name 'Désactiver les programmes suspects au démarrage' `
    -Confirm 'Désactiver les entrées de démarrage jugées suspectes ? Elles sont sauvegardées et peuvent être remises avec « Remettre les programmes de démarrage désactivés ».' `
    -Description 'Désactive (sans supprimer le programme) les entrées de démarrage suspectes : dossier temporaire, PowerShell dissimulé, script en arrière-plan, exécutable non signé dans AppData.' -Action {
    param($p)
    $items = @(Get-StartupItems | Where-Object { @($_.Pourquoi).Count })
    if (-not $items.Count) { return 'Aucune entrée de démarrage suspecte.' }
    New-Item -ItemType Directory -Force -Path $script:FixBackupDir | Out-Null
    $bk = Join-Path $script:FixBackupDir 'demarrage-desactive.json'
    $saved = @()
    if (Test-Path $bk) { $saved = @(Get-Content $bk -Raw -Encoding UTF8 | ConvertFrom-Json) }
    $done = 0
    foreach ($i in $items) {
        $entry = [ordered]@{ Date = (Get-Date).ToString('s'); Nom = $i.Nom; Commande = $i.Commande; Origine = $i.Origine; Type = ''; Chemin = ''; Valeur = '' }
        try {
            if ($i.Origine -eq 'Tâche planifiée') {
                Disable-ScheduledTask -TaskPath $i.User -TaskName $i.Nom -ErrorAction Stop | Out-Null
                $entry.Type = 'Tache'; $entry.Chemin = $i.User
            }
            elseif ($i.Origine -match '(?i)startup|démarrage') {
                $dirs = @([Environment]::GetFolderPath('CommonStartup')) + @(Get-UserProfiles | ForEach-Object { Join-Path $_ 'AppData\Roaming\Microsoft\Windows\Start Menu\Programs\Startup' })
                $f = $dirs | Where-Object { Test-Path $_ } | ForEach-Object { Get-ChildItem $_ -File -ErrorAction SilentlyContinue } |
                    Where-Object { $_.BaseName -eq $i.Nom -or $_.Name -eq $i.Nom } | Select-Object -First 1
                if (-not $f) { throw 'raccourci introuvable' }
                $q = Join-Path $script:FixBackupDir 'quarantaine-demarrage'
                New-Item -ItemType Directory -Force -Path $q | Out-Null
                $dest = Join-Path $q ("{0}_{1}" -f (Get-Date -Format 'yyyyMMddHHmmss'), $f.Name)
                Move-Item $f.FullName $dest -Force
                $entry.Type = 'Fichier'; $entry.Chemin = $f.FullName; $entry.Valeur = $dest
            }
            else {
                $key = [string]$i.Origine -replace '^HKLM\\', 'Registry::HKEY_LOCAL_MACHINE\' -replace '^HKU\\', 'Registry::HKEY_USERS\' -replace '^HKCU\\', 'Registry::HKEY_CURRENT_USER\'
                $val = (Get-ItemProperty -Path $key -Name $i.Nom -ErrorAction Stop).($i.Nom)
                Remove-ItemProperty -Path $key -Name $i.Nom -ErrorAction Stop
                $entry.Type = 'Registre'; $entry.Chemin = $key; $entry.Valeur = [string]$val
            }
            $saved += [pscustomobject]$entry
            $done++
            "Désactivé : $($i.Nom) ($($i.Pourquoi -join ', '))"
        }
        catch { Write-Log "Non désactivé : $($i.Nom) — $($_.Exception.Message)" -Level Warn }
    }
    [System.IO.File]::WriteAllText($bk, (ConvertTo-Json @($saved) -Depth 3), (New-Object System.Text.UTF8Encoding $false))
    "$done entrée(s) désactivée(s). Sauvegarde : $bk"
}

Register-Tool -Id 'fix.demarrage.remettre' -Category 'Réparations Windows' -Name 'Remettre les programmes de démarrage désactivés' `
    -Inputs @(@{ Name = 'Nom'; Prompt = 'Nom de l''entrée à remettre (vide = toutes)'; Default = '' }) `
    -Description 'Annule « Désactiver les programmes suspects au démarrage » pour une entrée ou toutes.' -Action {
    param($p)
    $bk = Join-Path $script:FixBackupDir 'demarrage-desactive.json'
    if (-not (Test-Path $bk)) { return 'Rien à remettre.' }
    $all = @(Get-Content $bk -Raw -Encoding UTF8 | ConvertFrom-Json)
    $keep = @()
    foreach ($e in $all) {
        if ($p.Nom -and $e.Nom -ne $p.Nom) { $keep += $e; continue }
        try {
            switch ($e.Type) {
                'Tache' { Enable-ScheduledTask -TaskPath $e.Chemin -TaskName $e.Nom -ErrorAction Stop | Out-Null }
                'Fichier' { Move-Item $e.Valeur $e.Chemin -Force -ErrorAction Stop }
                'Registre' { New-ItemProperty -Path $e.Chemin -Name $e.Nom -Value $e.Valeur -PropertyType String -Force -ErrorAction Stop | Out-Null }
            }
            "Remis : $($e.Nom)"
        }
        catch { $keep += $e; Write-Log "Impossible de remettre $($e.Nom) : $($_.Exception.Message)" -Level Warn }
    }
    [System.IO.File]::WriteAllText($bk, (ConvertTo-Json @($keep) -Depth 3), (New-Object System.Text.UTF8Encoding $false))
}

Register-Tool -Id 'fix.alimentation' -Category 'Réparations Windows' -Name 'Repasser en mode d''alimentation normal' `
    -Description 'Active le mode « Utilisation normale » (Équilibré) à la place de « Économie d''énergie ».' -Action {
    param($p)
    $r = Invoke-External -FilePath 'powercfg.exe' -Arguments '/setactive 381b4222-f694-41f0-9685-ff5bb260df2e' -TimeoutMinutes 1
    if ($r.ExitCode -ne 0) { throw "powercfg a renvoyé le code $($r.ExitCode)" }
    ((& powercfg.exe /getactivescheme) -join ' ') -replace '^.*\(', 'Mode actif : ('
}

Register-Tool -Id 'fix.pilotes' -Category 'Réparations Windows' -Name 'Redétecter les périphériques en erreur' `
    -Description 'Relance la détection du matériel (pnputil) et réinstalle les périphériques en erreur, puis liste ceux qui demandent encore un pilote.' -Action {
    param($p)
    $before = @(Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue | Where-Object { $_.Status -in 'Error', 'Unknown' -or $_.ConfigManagerErrorCode -ne 0 })
    foreach ($d in $before) {
        if ($d.ConfigManagerErrorCode -in 22) { continue }      # 22 = désactivé volontairement
        try { & pnputil.exe /remove-device "$($d.InstanceId)" 2>&1 | Out-Null } catch { }
    }
    [void](Invoke-External -FilePath 'pnputil.exe' -Arguments '/scan-devices' -TimeoutMinutes 5)
    Start-Sleep -Seconds 5
    $after = @(Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue | Where-Object { $_.ConfigManagerErrorCode -ne 0 -and $_.ConfigManagerErrorCode -ne 22 })
    "$($before.Count) périphérique(s) en erreur avant, $($after.Count) après."
    foreach ($d in $after) {
        $hw = @((Get-PnpDeviceProperty -InstanceId $d.InstanceId -KeyName 'DEVPKEY_Device_HardwareIds' -ErrorAction SilentlyContinue).Data)[0]
        "Encore en erreur : $($d.FriendlyName) (code $($d.ConfigManagerErrorCode)) — $hw"
    }
    if ($after.Count) { 'Pour ceux-là : pilote du fabricant (site du constructeur du PC, avec le modèle exact), ou Windows Update › Options avancées › Mises à jour facultatives.' }
}

Register-Tool -Id 'fix.winre' -Category 'Réparations Windows' -Name 'Réactiver l''environnement de récupération (WinRE)' `
    -Description 'Indispensable pour les options de dépannage au démarrage et la réinitialisation du PC.' -Action {
    param($p)
    $r = Invoke-External -FilePath 'reagentc.exe' -Arguments '/enable' -TimeoutMinutes 5
    ((& reagentc.exe /info) | Where-Object { $_ -match 'Windows RE|Emplacement|location|État|status' }) -join "`n"
    if ($r.ExitCode -ne 0) { "reagentc a renvoyé le code $($r.ExitCode) : l'image WinRE est peut-être absente (à recopier depuis un ISO de Windows)." }
}

Register-Tool -Id 'fix.rdp' -Category 'Réparations Windows' -Name 'Désactiver le Bureau à distance' `
    -Confirm 'Désactiver le Bureau à distance ? (À ne pas faire si le client s''en sert, par exemple en télétravail.)' `
    -Description 'Ferme l''accès Bureau à distance (RDP) et ses règles de pare-feu.' -Action {
    param($p)
    Set-ItemProperty 'HKLM:\System\CurrentControlSet\Control\Terminal Server' -Name fDenyTSConnections -Value 1
    try { Disable-NetFirewallRule -Group '@FirewallAPI.dll,-28752' -ErrorAction Stop } catch { }
    'Bureau à distance désactivé.'
}

Register-Tool -Id 'fix.activation' -Category 'Comptes et licences' -Name 'Activer Windows avec la clé du BIOS' `
    -Confirm 'Installer la clé de Windows enregistrée dans le BIOS et activer ? (La clé actuelle sera remplacée.)' `
    -Description 'Pour un PC vendu avec Windows : récupère la clé intégrée au BIOS (OA3) et active Windows en ligne.' -Action {
    param($p)
    $key = (Get-CimInstance SoftwareLicensingService).OA3xOriginalProductKey
    if (-not $key) { throw 'Aucune clé dans le BIOS : ce PC n''a pas été vendu avec Windows. Une licence est à acheter.' }
    $slmgr = Join-Path $env:SystemRoot 'System32\slmgr.vbs'
    $r1 = Invoke-External -FilePath 'cscript.exe' -Arguments "//nologo `"$slmgr`" /ipk $key" -TimeoutMinutes 3
    $r1.Output.Trim()
    $r2 = Invoke-External -FilePath 'cscript.exe' -Arguments "//nologo `"$slmgr`" /ato" -TimeoutMinutes 3
    $r2.Output.Trim()
    $lic = Get-CimInstance SoftwareLicensingProduct -Filter "PartialProductKey IS NOT NULL AND Name LIKE 'Windows%'" | Select-Object -First 1
    if ($lic -and $lic.LicenseStatus -eq 1) { 'Windows est activé.' } else { Write-Log 'Activation non confirmée : la clé du BIOS correspond peut-être à une autre édition (Famille / Professionnel).' -Level Warn }
}

Register-Tool -Id 'fix.win11' -Category 'Réparations Windows' -Name 'Mettre à niveau vers la dernière version de Windows 11' `
    -Confirm 'Télécharger et lancer l''Assistant d''installation de Windows 11 ? (1 à 2 h ; fichiers et logiciels conservés ; sauvegarde conseillée avant.)' `
    -Description 'Télécharge l''Assistant d''installation officiel de Microsoft et le lance : passage de Windows 10 à 11, ou d''une version de 11 non prise en charge à la dernière.' -Action {
    param($p)
    $dest = Join-Path $env:TEMP 'Windows11InstallationAssistant.exe'
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    Invoke-WebRequest -Uri 'https://go.microsoft.com/fwlink/?linkid=2171764' -OutFile $dest -UseBasicParsing
    $sig = Get-AuthenticodeSignature $dest
    if ($sig.Status -ne 'Valid' -or $sig.SignerCertificate.Subject -notmatch 'Microsoft') { throw 'Le fichier téléchargé n''est pas signé par Microsoft : abandon.' }
    Start-Process $dest
    'Assistant lancé : suivez les écrans. S''il refuse (processeur ou TPM non pris en charge), le PC reste en Windows 10 : voir le devis.'
}

Register-Tool -Id 'fix.winget' -Category 'Réparations Windows' -Name 'Installer ou réparer winget' `
    -Description 'Réenregistre le Programme d''installation d''application (winget) ; à défaut, le télécharge chez Microsoft.' -Action {
    param($p)
    try { Add-AppxPackage -RegisterByFamilyName -MainPackage 'Microsoft.DesktopAppInstaller_8wekyb3d8bbwe' -ErrorAction Stop } catch { }
    if (Find-Winget) { return "winget disponible : $(Find-Winget)" }
    $dest = Join-Path $env:TEMP 'AppInstaller.msixbundle'
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    Invoke-WebRequest -Uri 'https://aka.ms/getwinget' -OutFile $dest -UseBasicParsing
    Add-AppxPackage -Path $dest -ErrorAction Stop
    if (Find-Winget) { "winget installé : $(Find-Winget)" } else { throw 'winget toujours introuvable : mettez à jour « Programme d''installation d''application » depuis le Microsoft Store.' }
}

# ---------------------------------------------------------------- corrections proposées par le dernier rapport
Register-Tool -Id 'ate.corrections' -Category 'Atelier' -Name 'Corrections proposées (dernier rapport)' `
    -Inputs @(@{ Name = 'Appliquer'; Prompt = 'Appliquer : « sûres », des numéros (ex. 1,3), ou vide pour seulement lister'; Default = '' },
              @{ Name = 'Dossier'; Prompt = 'Dossier du rapport (vide = dernier rapport de ce PC)'; Default = '' }) `
    -Description 'Liste les corrections que le dernier rapport propose (sûres, à valider, conseils) et peut les lancer dans une session de corrections.' -Action {
    param($p)
    $dir = if ($p.Dossier) { Join-Path (Get-ReportRoot) $p.Dossier } else {
        Get-ChildItem (Get-ReportRoot) -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -like "$env:COMPUTERNAME*" -and (Test-Path (Join-Path $_.FullName 'corrections.json')) } |
            Sort-Object LastWriteTime -Descending | Select-Object -First 1 -ExpandProperty FullName }
    if (-not $dir) { return 'Aucun rapport de ce PC ne propose de correction.' }
    $all = @(Read-FixProposals $dir)
    $act = @($all | Where-Object { $_.Genre -ne 'Conseil' })
    "Rapport : $(Split-Path $dir -Leaf)"
    for ($i = 0; $i -lt $act.Count; $i++) {
        $tag = @{ Sur = 'sûre'; AValider = 'à valider'; Manuel = 'saisie requise' }[[string]$act[$i].Genre]
        "[$($i + 1)] $($act[$i].Nom) ($tag) — $(@($act[$i].Constats) -join ' ; ')"
    }
    foreach ($c in @($all | Where-Object Genre -eq 'Conseil')) { "  ·  $($c.Nom) : $($c.Explication)" }
    $ask = ([string]$p.Appliquer).Trim().ToLower()
    if (-not $ask) { return }
    $ids = @()
    if ($ask -match '^s[uû]res?$|^tout') { $ids = @($act | Where-Object Genre -eq 'Sur' | ForEach-Object { $_.Id }) }
    else { foreach ($n in $ask -split '[,; ]+') { $x = 0; if ([int]::TryParse($n, [ref]$x) -and $x -ge 1 -and $x -le $act.Count) { $ids += $act[$x - 1].Id } } }
    if (-not $ids.Count) { return 'Aucune correction choisie.' }
    Start-FixSession -Ids $ids | Out-Null
    "Session de corrections lancée dans une nouvelle fenêtre : $($ids -join ', ')"
}

# Boîte à outils — migration d'un ancien PC vers un nouveau

$script:MigFolders = @('Desktop', 'Documents', 'Pictures', 'Videos', 'Music', 'Downloads', 'Favorites', 'Contacts')

function Get-BrowserProfileDirs {
    <# Dossiers de profils Chrome / Edge / Brave d'un compte (Default, Profile 1…). #>
    param([string]$UserDir)
    $roots = @{ Chrome = 'AppData\Local\Google\Chrome\User Data'; Edge = 'AppData\Local\Microsoft\Edge\User Data'
                Brave = 'AppData\Local\BraveSoftware\Brave-Browser\User Data' }
    foreach ($b in $roots.Keys) {
        $r = Join-Path $UserDir $roots[$b]
        if (-not (Test-Path $r)) { continue }
        Get-ChildItem $r -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -eq 'Default' -or $_.Name -like 'Profile *' } |
            ForEach-Object { [pscustomobject]@{ Browser = $b; Profile = $_.Name; Path = $_.FullName; Rel = Join-Path $roots[$b] $_.Name } }
    }
}

Register-Tool -Id 'mig.exporter' -Category 'Disques et données' -Name 'Migration : préparer l''ancien PC' `
    -Inputs @(@{ Name = 'Compte'; Prompt = 'Compte Windows à migrer (nom du dossier dans C:\Users)'; Default = $env:USERNAME },
              @{ Name = 'Destination'; Prompt = 'Dossier de destination (disque externe, ex. : E:\Migration)'; Default = '' },
              @{ Name = 'Fichiers'; Prompt = 'Copier aussi les documents, photos, bureau… ?'; Default = 'oui'; Choices = @('oui', 'non') }) `
    -Confirm 'Le dossier de migration contiendra les mots de passe Wi-Fi en clair et les documents du client : gardez-le sur un support sûr et effacez-le après. Continuer ?' `
    -Description 'Rassemble tout ce qu''il faut pour le nouveau PC : documents, favoris et profils des navigateurs, Wi-Fi, liste des logiciels (réinstallables d''un clic), imprimantes, lecteurs réseau, fond d''écran, clés de licence, fichiers Outlook.' -Action {
    param($p)
    Stop-IfCancelled $p.Destination 'Destination manquante.'
    $user = Join-Path (Split-Path $env:PUBLIC) $p.Compte
    if (-not (Test-Path $user)) { throw "Compte introuvable : $user" }
    $dest = Join-Path $p.Destination "$env:COMPUTERNAME-$($p.Compte)-$(Get-Date -Format 'yyyyMMdd')"
    New-Item -ItemType Directory -Force -Path $dest | Out-Null
    $manifest = [ordered]@{ Ordinateur = $env:COMPUTERNAME; Compte = $p.Compte; Date = (Get-Date).ToString('s'); Elements = @() }

    if ($p.Fichiers -eq 'oui') {
        foreach ($d in $script:MigFolders) {
            $src = Join-Path $user $d
            if (-not (Test-Path $src)) { continue }
            $r = Invoke-External -FilePath 'robocopy.exe' -TimeoutMinutes 600 -Arguments "`"$src`" `"$dest\Fichiers\$d`" /E /COPY:DAT /R:1 /W:1 /XJ /MT:16 /NP /NFL /NDL"
            "Fichiers › $d : $(if ($r.ExitCode -lt 8) { 'copié' } else { "incomplet (code $($r.ExitCode))" })"
        }
        $manifest.Elements += 'Fichiers'
    }

    # Navigateurs : favoris (et profil Firefox complet, mots de passe compris)
    foreach ($b in Get-BrowserProfileDirs $user) {
        $bm = Join-Path $b.Path 'Bookmarks'
        if (Test-Path $bm) {
            $to = Join-Path $dest "Navigateurs\$($b.Browser)\$($b.Profile)"
            New-Item -ItemType Directory -Force -Path $to | Out-Null
            Copy-Item $bm $to -Force
            "Favoris $($b.Browser) ($($b.Profile)) : copiés"
        }
    }
    $ff = Join-Path $user 'AppData\Roaming\Mozilla\Firefox'
    if (Test-Path $ff) {
        if (Get-Process firefox -ErrorAction SilentlyContinue) { 'Firefox est ouvert : fermez-le pour une copie fiable de son profil.' }
        [void](Invoke-External -FilePath 'robocopy.exe' -TimeoutMinutes 60 -Arguments "`"$ff`" `"$dest\Navigateurs\Firefox`" /E /R:1 /W:1 /XJ /XD cache2 /NP /NFL /NDL")
        'Firefox : profil complet copié (favoris, mots de passe, extensions).'
    }
    $manifest.Elements += 'Navigateurs'

    # Wi-Fi (mots de passe en clair, d'où la confirmation)
    $wifi = Join-Path $dest 'Wi-Fi'
    New-Item -ItemType Directory -Force -Path $wifi | Out-Null
    [void](Invoke-External -FilePath 'netsh.exe' -Arguments "wlan export profile key=clear folder=`"$wifi`"" -TimeoutMinutes 2)
    "Wi-Fi : $(@(Get-ChildItem $wifi -Filter *.xml -ErrorAction SilentlyContinue).Count) réseau(x) exporté(s)"
    $manifest.Elements += 'Wi-Fi'

    # Logiciels : liste winget (réinstallable) + liste complète lisible
    $wg = Find-Winget
    if ($wg) {
        $r = Invoke-External -FilePath $wg -TimeoutMinutes 10 -OutputEncoding UTF8 -Arguments "export -o `"$dest\logiciels-winget.json`" --accept-source-agreements --disable-interactivity"
        if (Test-Path "$dest\logiciels-winget.json") {
            $n = @((Get-Content "$dest\logiciels-winget.json" -Raw | ConvertFrom-Json).Sources | ForEach-Object { $_.Packages }).Count
            "Logiciels réinstallables automatiquement : $n"
        }
    }
    $keys = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
    Get-ItemProperty $keys -ErrorAction SilentlyContinue | Where-Object { $_.PSObject.Properties['DisplayName'] -and $_.DisplayName -and
        -not ($_.PSObject.Properties['SystemComponent'] -and $_.SystemComponent -eq 1) } |
        Select-Object @{ n = 'Nom'; e = { $_.DisplayName } }, @{ n = 'Version'; e = { $_.DisplayVersion } }, @{ n = 'Editeur'; e = { $_.Publisher } } |
        Sort-Object Nom -Unique | Export-Csv "$dest\logiciels-tous.csv" -Delimiter ';' -Encoding UTF8 -NoTypeInformation
    $manifest.Elements += 'Logiciels'

    # Imprimantes et lecteurs réseau
    Get-Printer -ErrorAction SilentlyContinue | Where-Object { $_.Name -notmatch 'PDF|XPS|OneNote|Fax' } |
        Select-Object Name, DriverName, PortName, Shared, @{ n = 'Adresse'; e = { (Get-PrinterPort -Name $_.PortName -ErrorAction SilentlyContinue).PrinterHostAddress } } |
        Export-Csv "$dest\imprimantes.csv" -Delimiter ';' -Encoding UTF8 -NoTypeInformation
    $sid = (Get-CimInstance Win32_UserProfile | Where-Object { $_.LocalPath -eq $user }).SID
    if ($sid -and (Test-Path "Registry::HKEY_USERS\$sid\Network")) {
        Get-ChildItem "Registry::HKEY_USERS\$sid\Network" | ForEach-Object {
            [pscustomobject]@{ Lettre = $_.PSChildName; Chemin = (Get-ItemProperty $_.PSPath).RemotePath }
        } | Export-Csv "$dest\lecteurs-reseau.csv" -Delimiter ';' -Encoding UTF8 -NoTypeInformation
        'Lecteurs réseau : relevés'
    }
    # Fond d'écran
    $wp = Join-Path $user 'AppData\Roaming\Microsoft\Windows\Themes\TranscodedWallpaper'
    if (Test-Path $wp) { Copy-Item $wp "$dest\fond-ecran.jpg" -Force; 'Fond d''écran : copié' }
    # Fichiers Outlook hors Documents
    $pst = @(Get-ChildItem (Join-Path $user 'AppData\Local\Microsoft\Outlook') -Filter *.pst -ErrorAction SilentlyContinue)
    if ($pst.Count) {
        New-Item -ItemType Directory -Force -Path "$dest\Outlook" | Out-Null
        foreach ($f in $pst) { Copy-Item $f.FullName "$dest\Outlook" -Force }
        "Outlook : $($pst.Count) fichier(s) PST copié(s) (Outlook doit être fermé)"
    }
    # Licences
    $lic = @("Licences relevées sur $env:COMPUTERNAME le $(Get-Date -Format 'dd/MM/yyyy')", '')
    $oa3 = (Get-CimInstance SoftwareLicensingService).OA3xOriginalProductKey
    if ($oa3) { $lic += "Windows (clé du BIOS) : $oa3" }
    Get-CimInstance SoftwareLicensingProduct -Filter 'PartialProductKey IS NOT NULL' -ErrorAction SilentlyContinue | ForEach-Object {
        $lic += "$($_.Name) : …-$($_.PartialProductKey) ($($_.Description))"
    }
    $lic += '', 'Les clés complètes d''Office récent et des logiciels par abonnement sont liées au compte Microsoft ou à l''éditeur : reconnectez-vous sur le nouveau PC.'
    Set-Content "$dest\licences.txt" $lic -Encoding UTF8
    $manifest.Elements += 'Licences'

    $manifest | ConvertTo-Json | Set-Content "$dest\migration.json" -Encoding UTF8
    "Dossier de migration prêt : $dest ($(Format-Size (Get-FolderSize $dest)))."
    'Mots de passe Chrome/Edge : ils ne se copient pas (chiffrés pour ce PC). Activez la synchronisation du navigateur ou exportez-les depuis ses paramètres.'
}

Register-Tool -Id 'mig.importer' -Category 'Disques et données' -Name 'Migration : installer sur le nouveau PC' `
    -Inputs @(@{ Name = 'Source'; Prompt = 'Dossier de migration (créé par « préparer l''ancien PC »)'; Default = '' },
              @{ Name = 'Compte'; Prompt = 'Compte Windows de destination sur ce PC'; Default = $env:USERNAME },
              @{ Name = 'Logiciels'; Prompt = 'Réinstaller les logiciels disponibles dans winget ?'; Default = 'oui'; Choices = @('oui', 'non') }) `
    -Confirm 'Copier les fichiers, réseaux Wi-Fi, favoris et logiciels dans le compte indiqué ? Les fichiers existants du même nom sont conservés s''ils sont plus récents.' `
    -Description 'Remet en place sur le nouveau PC : documents, Wi-Fi, favoris, profil Firefox, logiciels (winget), fond d''écran ; affiche imprimantes, lecteurs réseau et licences à refaire.' -Action {
    param($p)
    Stop-IfCancelled $p.Source 'Dossier manquant.'
    $src = [string]$p.Source
    if (-not (Test-Path (Join-Path $src 'migration.json'))) {
        $sub = Get-ChildItem $src -Directory -ErrorAction SilentlyContinue | Where-Object { Test-Path (Join-Path $_.FullName 'migration.json') } | Select-Object -First 1
        if ($sub) { $src = $sub.FullName } else { throw "Ce dossier n'est pas un dossier de migration Atelys : $src" }
    }
    $user = Join-Path (Split-Path $env:PUBLIC) $p.Compte
    if (-not (Test-Path $user)) { throw "Le compte $($p.Compte) n'a pas encore de dossier : ouvrez-y une session une première fois." }
    $m = Get-Content (Join-Path $src 'migration.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    "Migration de $($m.Ordinateur) ($($m.Compte)) du $(([datetime]$m.Date).ToString('dd/MM/yyyy'))"

    if (Test-Path "$src\Fichiers") {
        foreach ($d in Get-ChildItem "$src\Fichiers" -Directory) {
            $r = Invoke-External -FilePath 'robocopy.exe' -TimeoutMinutes 600 -Arguments "`"$($d.FullName)`" `"$user\$($d.Name)`" /E /XO /COPY:DAT /R:1 /W:1 /XJ /MT:16 /NP /NFL /NDL"
            "Fichiers › $($d.Name) : $(if ($r.ExitCode -lt 8) { 'restauré' } else { "incomplet (code $($r.ExitCode))" })"
        }
        # Le copieur n'hérite pas toujours des droits : le compte doit rester propriétaire de ses fichiers
        [void](Invoke-External -FilePath 'icacls.exe' -Arguments "`"$user`" /setowner `"$($p.Compte)`" /T /C /Q" -TimeoutMinutes 30)
    }
    $n = 0
    foreach ($x in Get-ChildItem "$src\Wi-Fi" -Filter *.xml -ErrorAction SilentlyContinue) {
        $r = Invoke-External -FilePath 'netsh.exe' -Arguments "wlan add profile filename=`"$($x.FullName)`" user=all" -TimeoutMinutes 1
        if ($r.ExitCode -eq 0) { $n++ }
    }
    if ($n) { "Wi-Fi : $n réseau(x) ajouté(s)" }

    $roots = @{ Chrome = 'AppData\Local\Google\Chrome\User Data'; Edge = 'AppData\Local\Microsoft\Edge\User Data'; Brave = 'AppData\Local\BraveSoftware\Brave-Browser\User Data' }
    foreach ($b in Get-ChildItem "$src\Navigateurs" -Directory -ErrorAction SilentlyContinue | Where-Object Name -ne 'Firefox') {
        $proc = @{ Chrome = 'chrome'; Edge = 'msedge'; Brave = 'brave' }[$b.Name]
        if (Get-Process $proc -ErrorAction SilentlyContinue) { "$($b.Name) est ouvert : fermez-le puis relancez l'import pour ses favoris."; continue }
        foreach ($pr in Get-ChildItem $b.FullName -Directory) {
            $to = Join-Path $user (Join-Path $roots[$b.Name] $pr.Name)
            $target = Join-Path $to 'Bookmarks'
            if (Test-Path $target) { Copy-Item $target "$target.avant-migration" -Force }
            New-Item -ItemType Directory -Force -Path $to | Out-Null
            Copy-Item (Join-Path $pr.FullName 'Bookmarks') $target -Force
            "Favoris $($b.Name) ($($pr.Name)) : restaurés$(if (-not (Test-Path (Join-Path $user $roots[$b.Name]))) { ' (le navigateur les trouvera à sa première ouverture)' })"
        }
    }
    if (Test-Path "$src\Navigateurs\Firefox") {
        $ffDest = Join-Path $user 'AppData\Roaming\Mozilla\Firefox'
        if (Test-Path (Join-Path $ffDest 'profiles.ini')) {
            "Firefox a déjà un profil sur ce PC : profil d'origine copié dans $user\Firefox-ancien-PC (à ouvrir via about:profiles › Créer un profil › Choisir un dossier)."
            [void](Invoke-External -FilePath 'robocopy.exe' -TimeoutMinutes 60 -Arguments "`"$src\Navigateurs\Firefox`" `"$user\Firefox-ancien-PC`" /E /R:1 /W:1 /NP /NFL /NDL")
        }
        else {
            [void](Invoke-External -FilePath 'robocopy.exe' -TimeoutMinutes 60 -Arguments "`"$src\Navigateurs\Firefox`" `"$ffDest`" /E /R:1 /W:1 /NP /NFL /NDL")
            'Firefox : profil restauré (favoris, mots de passe, extensions) — installez Firefox s''il ne l''est pas.'
        }
    }
    if (Test-Path "$src\fond-ecran.jpg") {
        $pics = Join-Path $user 'Pictures'
        New-Item -ItemType Directory -Force -Path $pics | Out-Null
        Copy-Item "$src\fond-ecran.jpg" "$pics\Fond d'écran de l'ancien PC.jpg" -Force
        'Fond d''écran : copié dans Images (clic droit › Choisir comme arrière-plan).'
    }
    if ($p.Logiciels -eq 'oui' -and (Test-Path "$src\logiciels-winget.json")) {
        $wg = Find-Winget
        if (-not $wg) { 'winget introuvable : logiciels non réinstallés.' }
        else {
            Write-Log 'Réinstallation des logiciels (peut prendre longtemps)…' -Level Step
            $r = Invoke-External -FilePath $wg -TimeoutMinutes 180 -OutputEncoding UTF8 -Arguments "import -i `"$src\logiciels-winget.json`" --ignore-unavailable --ignore-versions --accept-package-agreements --accept-source-agreements --disable-interactivity"
            "Logiciels : réinstallation terminée (code $($r.ExitCode)). Les logiciels absents du catalogue sont dans logiciels-tous.csv."
        }
    }
    if (Test-Path "$src\imprimantes.csv") {
        '--- Imprimantes de l''ancien PC (à réinstaller avec le pilote du fabricant) ---'
        Import-Csv "$src\imprimantes.csv" -Delimiter ';' -Encoding UTF8 | Format-TextTable -Property Name, DriverName, Adresse
    }
    if (Test-Path "$src\lecteurs-reseau.csv") {
        '--- Lecteurs réseau ---'
        Import-Csv "$src\lecteurs-reseau.csv" -Delimiter ';' -Encoding UTF8 | ForEach-Object { "$($_.Lettre): → $($_.Chemin)   (net use $($_.Lettre): `"$($_.Chemin)`" /persistent:yes)" }
    }
    if (Test-Path "$src\licences.txt") { '--- Licences ---'; Get-Content "$src\licences.txt" -Encoding UTF8 }
    if (Test-Path "$src\Outlook") { "Fichiers Outlook (PST) : dans $src\Outlook — Outlook › Fichier › Ouvrir et exporter › Ouvrir un fichier de données." }
    'Migration terminée. Pensez à effacer le dossier de migration (il contient les mots de passe Wi-Fi).'
}

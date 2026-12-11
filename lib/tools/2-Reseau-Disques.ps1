# Boîte à outils — réseau, disques et données

# ---------------------------------------------------------------- réseau
Register-Tool -Id 'net.diagnostic' -Category 'Réseau' -Name 'Diagnostic de connexion complet' `
    -Description 'Carte active, IP, passerelle, DNS, puis tests pas à pas : box, Internet, DNS, HTTPS. Dit où ça coince.' -Action {
    param($p)
    $a = Get-ActiveAdapter
    if (-not $a) { return 'Aucune carte réseau connectée (câble débranché ? Wi-Fi coupé ? mode avion ?).' }
    $cfg = Get-NetIPConfiguration -InterfaceIndex $a.ifIndex
    $ip = ($cfg.IPv4Address | Select-Object -First 1).IPAddress
    $gw = ($cfg.IPv4DefaultGateway | Select-Object -First 1).NextHop
    $dns = @($cfg.DNSServer | Where-Object AddressFamily -eq 2 | ForEach-Object { $_.ServerAddresses }) -join ', '
    "Carte : $($a.Name) ($($a.InterfaceDescription)), $($a.LinkSpeed)"
    "Adresse IP : $ip · Passerelle : $gw · DNS : $dns"
    if ($ip -like '169.254.*') { return 'Adresse automatique 169.254 : la box ne distribue pas d''adresse (DHCP). Redémarrer la box ou vérifier le câble.' }
    $test = {
        param($label, $ok)
        if ($ok) { "[ OK ]  $label" } else { "[ÉCHEC] $label" }
    }
    $box = $gw -and (Test-Connection $gw -Count 2 -Quiet -ErrorAction SilentlyContinue)
    & $test "Box / routeur ($gw)" $box
    $net = Test-Connection 1.1.1.1 -Count 2 -Quiet -ErrorAction SilentlyContinue
    & $test 'Internet (1.1.1.1)' $net
    $res = $false
    try { Resolve-DnsName 'www.google.com' -DnsOnly -ErrorAction Stop | Out-Null; $res = $true } catch { }
    & $test 'Résolution DNS' $res
    $https = $false
    try { $https = (Invoke-WebRequest 'https://www.msftconnecttest.com/connecttest.txt' -UseBasicParsing -TimeoutSec 8).StatusCode -eq 200 } catch { }
    & $test 'Accès HTTPS' $https
    if (-not $box) { 'Conclusion : le PC n''atteint pas la box (câble, Wi-Fi, pilote réseau).' }
    elseif (-not $net) { 'Conclusion : la box est joignable mais pas Internet (panne de la box ou du fournisseur).' }
    elseif (-not $res) { 'Conclusion : Internet fonctionne mais pas le DNS : utilisez l''outil « Changer les DNS ».' }
    elseif (-not $https) { 'Conclusion : le web sécurisé échoue : heure du PC, proxy ou antivirus qui filtre HTTPS.' }
    else { 'Conclusion : la connexion fonctionne.' }
}

Register-Tool -Id 'net.reparer' -Category 'Réseau' -Name 'Réparer la connexion' -Confirm 'Les réglages réseau manuels (IP fixe, proxy) seront effacés et un redémarrage sera conseillé. Continuer ?' `
    -Description 'Vide le DNS, renouvelle l''adresse IP, remet à zéro Winsock et TCP/IP.' -Action {
    param($p)
    & ipconfig.exe /flushdns | Out-Null
    & ipconfig.exe /release | Out-Null
    & ipconfig.exe /renew | Out-Null
    & netsh.exe winsock reset | Out-Null
    & netsh.exe int ip reset | Out-Null
    & netsh.exe winhttp reset proxy | Out-Null
    'DNS vidé, IP renouvelée, Winsock et TCP/IP réinitialisés. Redémarrez le PC.'
}

Register-Tool -Id 'net.dns' -Category 'Réseau' -Name 'Changer les DNS' `
    -Inputs @(@{ Name = 'Choix'; Prompt = 'Serveurs DNS'; Default = 'cloudflare'; Choices = @('cloudflare', 'google', 'quad9', 'automatique') }) `
    -Description 'Remplace les DNS de la carte active (utile quand le DNS du fournisseur est lent ou en panne).' -Action {
    param($p)
    $a = Get-ActiveAdapter
    if (-not $a) { throw 'Aucune carte active.' }
    $map = @{ cloudflare = @('1.1.1.1', '1.0.0.1'); google = @('8.8.8.8', '8.8.4.4'); quad9 = @('9.9.9.9', '149.112.112.112') }
    if ($p.Choix -eq 'automatique') {
        Set-DnsClientServerAddress -InterfaceIndex $a.ifIndex -ResetServerAddresses
        "DNS de « $($a.Name) » remis en automatique."
    }
    else {
        $srv = $map[[string]$p.Choix]
        if (-not $srv) { throw "Choix inconnu : $($p.Choix)" }
        Set-DnsClientServerAddress -InterfaceIndex $a.ifIndex -ServerAddresses $srv
        "DNS de « $($a.Name) » : $($srv -join ', ')"
    }
    & ipconfig.exe /flushdns | Out-Null
}

Register-Tool -Id 'net.wifi' -Category 'Réseau' -Name 'Mots de passe Wi-Fi enregistrés' -Confirm 'Afficher les mots de passe Wi-Fi enregistrés sur ce PC (à faire uniquement avec l''accord du client) ?' `
    -Description 'Retrouve la clé des réseaux Wi-Fi mémorisés : pratique quand le client a perdu celle de sa box.' -Action {
    param($p)
    $profiles = (& netsh.exe wlan show profiles) | ForEach-Object { if ($_ -match ':\s*(.+)$' -and $_ -match '(?i)(profil|profile)') { $Matches[1].Trim() } } | Where-Object { $_ }
    if (-not $profiles) { return 'Aucun réseau Wi-Fi enregistré.' }
    foreach ($name in $profiles) {
        $detail = (& netsh.exe wlan show profile name="$name" key=clear) -join "`n"
        $key = if ($detail -match '(?im)(Contenu de la cl.|Key Content)\s*:\s*(.+)$') { $Matches[2].Trim() } else { '(aucune / entreprise)' }
        "$name : $key"
    }
}

Register-Tool -Id 'net.connexions' -Category 'Réseau' -Name 'Programmes connectés à Internet' `
    -Description 'Liste les connexions établies et le programme responsable : repère une prise en main à distance ou un logiciel espion actif.' -Action {
    param($p)
    $procs = @{}
    Get-Process | ForEach-Object { $procs[$_.Id] = $_.ProcessName }
    Get-NetTCPConnection -State Established -ErrorAction SilentlyContinue |
        Where-Object { $_.RemoteAddress -notmatch '^(127\.|::1|0\.0\.0\.0)' } |
        ForEach-Object { [pscustomobject]@{ Programme = $procs[[int]$_.OwningProcess]; Distant = "$($_.RemoteAddress):$($_.RemotePort)" } } |
        Group-Object Programme | Sort-Object Count -Descending |
        ForEach-Object { "$($_.Name) : $($_.Count) connexion(s) — $((@($_.Group | Select-Object -First 3 -ExpandProperty Distant)) -join ', ')" }
}

Register-Tool -Id 'net.ports' -Category 'Réseau' -Name 'Tester un serveur ou un port' `
    -Inputs @(@{ Name = 'Hote'; Prompt = 'Adresse (ex. : imprimante, NAS, site)'; Default = 'www.google.com' }, @{ Name = 'Port'; Prompt = 'Port'; Default = '443' }) `
    -Description 'Ping, résolution et ouverture d''un port TCP vers un appareil ou un site, avec le trajet réseau.' -Action {
    param($p)
    $r = Test-NetConnection -ComputerName $p.Hote -Port ([int]$p.Port) -InformationLevel Detailed -WarningAction SilentlyContinue
    "Adresse : $($r.RemoteAddress)"
    "Ping : $(if ($r.PingSucceeded) { "oui ($($r.PingReplyDetails.RoundtripTime) ms)" } else { 'non' })"
    "Port $($p.Port) : $(if ($r.TcpTestSucceeded) { 'ouvert' } else { 'fermé ou filtré' })"
    $t = Test-NetConnection -ComputerName $p.Hote -TraceRoute -Hops 15 -WarningAction SilentlyContinue
    "Trajet : $(@($t.TraceRoute) -join ' → ')"
}

Register-Tool -Id 'net.impression' -Category 'Réseau' -Name 'Débloquer l''impression' `
    -Description 'Vide la file d''attente bloquée, relance le spouleur et liste les imprimantes.' -Action {
    param($p)
    Stop-Service spooler -Force
    Get-ChildItem (Join-Path $env:SystemRoot 'System32\spool\PRINTERS') -File -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
    Start-Service spooler
    'File vidée, spouleur relancé.'
    Get-Printer -ErrorAction SilentlyContinue | Format-TextTable -Property Name, PrinterStatus, PortName, DriverName
}

# ---------------------------------------------------------------- disques et données
Register-Tool -Id 'disk.espace' -Category 'Disques et données' -Name 'Qu''est-ce qui remplit le disque ?' `
    -Inputs @(@{ Name = 'Dossier'; Prompt = 'Dossier à analyser'; Default = "$env:SystemDrive\" }) `
    -Description 'Les 20 dossiers et les 20 fichiers les plus lourds (analyse rapide, sans suivre les jonctions).' -Action {
    param($p)
    $root = [string]$p.Dossier
    $files = @(Get-FilesFast -Path $root)
    $byDir = @{}
    foreach ($f in $files) {
        $rel = $f.DirectoryName.Substring([Math]::Min($root.Length, $f.DirectoryName.Length)).TrimStart('\')
        $parts = $rel -split '\\'
        $key = Join-Path $root (($parts | Select-Object -First 3) -join '\')
        $byDir[$key] = [int64]$byDir[$key] + $f.Length
    }
    "Analysé : $($files.Count) fichiers, $(Format-Size (($files | Measure-Object Length -Sum).Sum))"
    '--- Dossiers les plus lourds (3 niveaux) ---'
    $byDir.GetEnumerator() | Sort-Object Value -Descending | Select-Object -First 20 | ForEach-Object { '{0,10}  {1}' -f (Format-Size $_.Value), $_.Key }
    '--- Fichiers les plus lourds ---'
    $files | Sort-Object Length -Descending | Select-Object -First 20 | ForEach-Object { '{0,10}  {1}' -f (Format-Size $_.Length), $_.FullName }
}

Register-Tool -Id 'disk.smart' -Category 'Disques et données' -Name 'Santé détaillée des disques' `
    -Description 'Tous les compteurs de fiabilité : erreurs, usure, température, heures de fonctionnement, démarrages.' -Action {
    param($p)
    foreach ($d in Get-PhysicalDisk) {
        $r = $d | Get-StorageReliabilityCounter -ErrorAction SilentlyContinue
        "== $($d.FriendlyName) — $($d.MediaType) $(Format-Size $d.Size) — $($d.BusType) — état : $($d.HealthStatus) / $($d.OperationalStatus)"
        if ($r) {
            "   Usure : $($r.Wear) % · Température : $($r.Temperature) °C (max $($r.TemperatureMax))"
            "   Heures : $($r.PowerOnHours) · Démarrages : $($r.StartStopCycleCount)"
            "   Erreurs lecture corrigées/non corrigées : $($r.ReadErrorsCorrected)/$($r.ReadErrorsUncorrected) · écriture : $($r.WriteErrorsCorrected)/$($r.WriteErrorsUncorrected)"
        }
    }
}

Register-Tool -Id 'disk.chkdsk' -Category 'Disques et données' -Name 'CHKDSK complet au redémarrage' `
    -Inputs @(@{ Name = 'Lecteur'; Prompt = 'Lecteur'; Default = 'C' }) -Confirm 'Programmer une vérification complète (/f /r) au prochain redémarrage ? Elle peut durer plusieurs heures sur un gros disque.' `
    -Description 'Programme chkdsk /f /r : répare le système de fichiers et recherche les secteurs défectueux.' -Action {
    param($p)
    $l = ([string]$p.Lecteur).TrimEnd(':').ToUpper()
    & cmd.exe /c "echo O| chkdsk $($l): /f /r" | Out-Null
    & cmd.exe /c "echo Y| chkdsk $($l): /f /r" | Out-Null
    & fsutil.exe dirty set "$($l):" | Out-Null
    "Vérification de $($l): programmée au prochain redémarrage."
}

Register-Tool -Id 'disk.transfert' -Category 'Disques et données' -Name 'Transférer les données d''un compte' `
    -Inputs @(@{ Name = 'Source'; Prompt = 'Dossier du compte (ex. : C:\Users\Marie ou D:\Users\Marie sur un ancien disque)'; Default = '' },
              @{ Name = 'Destination'; Prompt = 'Destination (ex. : E:\Transfert\Marie)'; Default = '' }) `
    -Description 'Copie Bureau, Documents, Images, Vidéos, Musique, Téléchargements, Favoris et données des navigateurs. Idéal pour passer à un nouveau PC.' -Action {
    param($p)
    Stop-IfCancelled $p.Source 'Source manquante.'
    Stop-IfCancelled $p.Destination 'Destination manquante.'
    if (-not (Test-Path $p.Source)) { throw "Introuvable : $($p.Source)" }
    $dirs = 'Desktop', 'Documents', 'Pictures', 'Videos', 'Music', 'Downloads', 'Favorites', 'Contacts',
            'AppData\Local\Google\Chrome\User Data\Default\Bookmarks', 'AppData\Local\Microsoft\Edge\User Data\Default\Bookmarks',
            'AppData\Roaming\Mozilla\Firefox\Profiles', 'AppData\Roaming\Thunderbird', 'AppData\Local\Microsoft\Outlook'
    foreach ($d in $dirs) {
        $src = Join-Path $p.Source $d
        if (-not (Test-Path $src)) { continue }
        $dst = Join-Path $p.Destination $d
        if ((Get-Item $src).PSIsContainer) {
            $r = Invoke-External -FilePath 'robocopy.exe' -TimeoutMinutes 600 -Arguments "`"$src`" `"$dst`" /E /COPY:DAT /R:1 /W:1 /XJ /MT:16 /NP /NFL /NDL"
            "$d : $(if ($r.ExitCode -lt 8) { 'copié' } else { "incomplet (code $($r.ExitCode))" })"
        }
        else {
            New-Item -ItemType Directory -Force -Path (Split-Path $dst) | Out-Null
            Copy-Item $src $dst -Force
            "$d : copié"
        }
    }
    "Transfert terminé vers $($p.Destination)"
}

Register-Tool -Id 'disk.corbeille' -Category 'Disques et données' -Name 'Fichiers supprimés récemment (Corbeille)' `
    -Description 'Liste le contenu de la Corbeille de tous les comptes avec le chemin d''origine et la date, sans rien restaurer.' -Action {
    param($p)
    $sh = New-Object -ComObject Shell.Application
    $bin = $sh.Namespace(10)
    $items = @($bin.Items())
    if (-not $items.Count) { return 'Corbeille vide (pour le compte en cours).' }
    foreach ($i in $items | Select-Object -First 200) {
        "$($bin.GetDetailsOf($i, 2))  $($bin.GetDetailsOf($i, 1))\$($i.Name)  ($($bin.GetDetailsOf($i, 3)))"
    }
    "$($items.Count) élément(s). Pour restaurer : clic droit > Restaurer dans la Corbeille."
}

Register-Tool -Id 'disk.agrandir' -Category 'Disques et données' -Name 'Agrandir C: après un clonage' `
    -Confirm 'Agrandir C: avec l''espace libre du disque ? Si la partition de récupération de Windows est placée juste après C:, elle sera déplacée à la fin du disque (méthode Microsoft : WinRE désactivé, partition recréée, WinRE réactivé). Faites-le sur un PC sauvegardé.' `
    -Description 'Après un clonage vers un disque plus grand : ajoute l''espace libre à C:, en déplaçant si besoin la partition de récupération qui bloque.' -Action {
    param($p)
    $c = Get-Partition -DriveLetter C
    $disk = Get-Disk -Number $c.DiskNumber
    $sup = Get-PartitionSupportedSize -DriveLetter C
    if ($sup.SizeMax - $c.Size -gt 1GB) {
        Resize-Partition -DriveLetter C -Size $sup.SizeMax
        return "C: agrandi de $(Format-Size ($sup.SizeMax - $c.Size))."
    }
    if ($disk.LargestFreeExtent -lt 2GB) { return 'Aucun espace libre à ajouter : C: occupe déjà tout le disque.' }
    $after = Get-Partition -DiskNumber $c.DiskNumber | Where-Object { $_.Offset -gt $c.Offset } | Sort-Object Offset | Select-Object -First 1
    $recGpt = '{de94bba4-06d1-4d40-a16a-bfd50179d6ac}'
    $isRec = $after -and ($after.Type -eq 'Recovery' -or $after.GptType -eq $recGpt -or $after.MbrType -eq 39)
    if (-not $isRec) { throw "La partition placée après C: n'est pas une partition de récupération ($($after.Type)) : agrandissement à faire à la main (Gestion des disques)." }
    $recSize = [Math]::Max([int64]$after.Size, 1GB)
    Write-Log 'Désactivation de WinRE (copie de son image sur C:)…' -Level Step
    [void](Invoke-External -FilePath 'reagentc.exe' -Arguments '/disable' -TimeoutMinutes 5)
    if (-not (Test-Path "$env:SystemRoot\System32\Recovery\Winre.wim")) {
        [void](Invoke-External -FilePath 'reagentc.exe' -Arguments '/enable' -TimeoutMinutes 5)
        throw 'L''image de récupération (Winre.wim) n''a pas été recopiée sur C: : abandon, rien n''a été supprimé.'
    }
    Remove-Partition -DiskNumber $c.DiskNumber -PartitionNumber $after.PartitionNumber -Confirm:$false
    $sup = Get-PartitionSupportedSize -DriveLetter C
    Resize-Partition -DriveLetter C -Size ($sup.SizeMax - $recSize)
    $gpt = $disk.PartitionStyle -eq 'GPT'
    $new = if ($gpt) { New-Partition -DiskNumber $c.DiskNumber -UseMaximumSize -GptType $recGpt } else { New-Partition -DiskNumber $c.DiskNumber -UseMaximumSize -MbrType 39 }
    Format-Volume -Partition $new -FileSystem NTFS -NewFileSystemLabel 'Recovery' -Confirm:$false | Out-Null
    if ($gpt) {
        $dp = Join-Path $env:TEMP 'atelys-recovery.txt'
        Set-Content $dp "select disk $($c.DiskNumber)`r`nselect partition $($new.PartitionNumber)`r`ngpt attributes=0x8000000000000001" -Encoding ASCII
        [void](Invoke-External -FilePath 'diskpart.exe' -Arguments "/s `"$dp`"" -TimeoutMinutes 2)
        Remove-Item $dp -Force -ErrorAction SilentlyContinue
    }
    $r = Invoke-External -FilePath 'reagentc.exe' -Arguments '/enable' -TimeoutMinutes 5
    $c2 = Get-Partition -DriveLetter C
    "C: : $(Format-Size $c.Size) → $(Format-Size $c2.Size). Partition de récupération recréée à la fin du disque."
    if ($r.ExitCode -ne 0) { Write-Log 'WinRE ne s''est pas réactivé : lancez « Réactiver l''environnement de récupération ».' -Level Warn }
}

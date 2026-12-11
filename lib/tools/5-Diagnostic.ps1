# Boîte à outils — diagnostic avancé

Register-Tool -Id 'diag.code' -Category 'Système' -Name 'Expliquer un code d''erreur' `
    -Inputs @(@{ Name = 'Code'; Prompt = 'Code (écran bleu 0x…, Windows Update 0x8…, ou n° du Gestionnaire de périphériques)'; Default = '' }) `
    -Description 'Traduit en clair un code d''écran bleu, de Windows Update ou du Gestionnaire de périphériques, avec la piste de solution.' -Action {
    param($p)
    Stop-IfCancelled $p.Code 'Code manquant.'
    Get-ErrorExplanation ([string]$p.Code)
}

Register-Tool -Id 'diag.ecransbleus' -Category 'Système' -Name 'Écrans bleus expliqués' `
    -Description 'Les écrans bleus des 90 derniers jours avec leur date, leur code expliqué et le fichier de vidage.' -Action {
    param($p)
    $ev = @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; Id = 1001; ProviderName = 'Microsoft-Windows-WER-SystemErrorReporting'; StartTime = (Get-Date).AddDays(-90) } -ErrorAction SilentlyContinue)
    if (-not $ev.Count) { return 'Aucun écran bleu en 90 jours.' }
    foreach ($e in $ev) {
        $code = if ($e.Message -match '0x[0-9a-fA-F]{8}') { $Matches[0] } else { '?' }
        "$($e.TimeCreated.ToString('dd/MM/yyyy HH:mm')) — $(Get-ErrorExplanation $code)"
    }
    $dumps = @(Get-ChildItem (Join-Path $env:SystemRoot 'Minidump') -Filter '*.dmp' -ErrorAction SilentlyContinue)
    "$($dumps.Count) fichier(s) de vidage dans C:\Windows\Minidump (à analyser avec WinDbg ou BlueScreenView)."
}

Register-Tool -Id 'diag.banc' -Category 'Système' -Name 'Banc d''essai' `
    -Inputs @(@{ Name = 'Moment'; Prompt = 'Mesure prise'; Default = 'avant réparation'; Choices = @('avant réparation', 'après réparation', 'contrôle') }) `
    -Description 'Notes WinSAT du processeur, de la mémoire, du disque et du graphisme (2 à 5 min), gardées dans l''historique du PC. Lancez-le AVANT de changer une pièce : la révision suivante (30 jours max) affichera le gain dans le compte rendu client.' -Action {
    param($p)
    $s = Invoke-Benchmark
    foreach ($k in $s.Keys) { "$k : $($s[$k]) / 9,9" }
    $label = if ($p.Moment) { [string]$p.Moment } else { 'contrôle' }
    try { Save-Benchmark -Scores $s -Label $label; "Mesure « $label » enregistrée dans l'historique du PC." } catch { "Mesure non enregistrée : $($_.Exception.Message)" }
    $f = Get-BenchPath
    if (Test-Path $f) {
        $all = @(Get-Content $f -Raw -Encoding UTF8 | ConvertFrom-Json)
        if ($all.Count -ge 2) {
            $a = $all[-2]; $b = $all[-1]
            "Par rapport au $(([datetime]$a.Date).ToString('dd/MM/yyyy HH:mm')) ($($a.Etiquette)) :"
            foreach ($k in $b.Scores.PSObject.Properties.Name) {
                $o = [double]$a.Scores.$k; $n = [double]$b.Scores.$k
                if ($o -gt 0) { '  {0} : {1} → {2} ({3:+0;-0;0} %)' -f $k, $o, $n, (100 * ($n - $o) / $o) }
            }
        }
    }
}

Register-Tool -Id 'secu.fuite' -Category 'Sécurité' -Name 'L''adresse e-mail du client a-t-elle fuité ?' `
    -Inputs @(@{ Name = 'Email'; Prompt = 'Adresse e-mail du client (avec son accord)'; Default = '' }) `
    -Description 'Recherche l''adresse dans les fuites de données connues (Have I Been Pwned). Sans clé d''API dans le profil, ouvre le site.' -Action {
    param($p)
    Stop-IfCancelled $p.Email 'Adresse manquante.'
    $key = [string]$script:Ctx.Config.Securite.HibpCle
    $mail = [uri]::EscapeDataString(([string]$p.Email).Trim())
    if (-not $key) {
        Start-Process "https://haveibeenpwned.com/account/$mail"
        return 'Résultat ouvert dans le navigateur (ajoutez une clé d''API HIBP dans profil.json pour l''avoir ici).'
    }
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    try {
        $r = Invoke-RestMethod -Uri "https://haveibeenpwned.com/api/v3/breachedaccount/$($mail)?truncateResponse=false" `
            -Headers @{ 'hibp-api-key' = $key; 'User-Agent' = 'Atelys' } -TimeoutSec 20
    }
    catch {
        if ($_.Exception.Response -and [int]$_.Exception.Response.StatusCode -eq 404) { return 'Bonne nouvelle : cette adresse n''apparaît dans aucune fuite connue.' }
        throw
    }
    foreach ($b in $r | Sort-Object BreachDate -Descending) { "$($b.BreachDate) — $($b.Title) : $(@($b.DataClasses) -join ', ')" }
    "Adresse présente dans $(@($r).Count) fuite(s) : changer les mots de passe concernés, en commençant par l''e-mail lui-même, et activer la double authentification."
}

Register-Tool -Id 'secu.motdepassefuite' -Category 'Sécurité' -Name 'Ce mot de passe a-t-il fuité ?' `
    -Inputs @(@{ Name = 'MotDePasse'; Prompt = 'Mot de passe à vérifier (tapé par le client ; il n''est jamais envoyé ni enregistré)'; Default = '' }) `
    -Description 'Vérifie anonymement si un mot de passe figure dans les fuites connues (seuls 5 caractères de son empreinte SHA-1 sont envoyés).' -Action {
    param($p)
    Stop-IfCancelled $p.MotDePasse 'Mot de passe manquant.'
    $sha = [System.Security.Cryptography.SHA1]::Create()
    $hash = -join ($sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes([string]$p.MotDePasse)) | ForEach-Object { $_.ToString('X2') })
    $prefix = $hash.Substring(0, 5); $suffix = $hash.Substring(5)
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $list = (Invoke-WebRequest "https://api.pwnedpasswords.com/range/$prefix" -UseBasicParsing -TimeoutSec 20).Content -split "`r?`n"
    $hit = $list | Where-Object { $_ -like "$($suffix):*" } | Select-Object -First 1
    if ($hit) { "Ce mot de passe apparaît $(($hit -split ':')[1]) fois dans des fuites : il faut le changer partout où il est utilisé." }
    else { 'Ce mot de passe n''apparaît dans aucune fuite connue.' }
}

# ---------------------------------------------------------------- tests matériels interactifs
Register-Tool -Id 'diag.materiel' -Category 'Système' -Name 'Tests matériels (écran, clavier, son, micro, webcam)' -Kind Lancer `
    -Description 'Page de tests guidés : pixels morts, chaque touche du clavier, haut-parleurs gauche/droite, micro, webcam, pavé tactile et écran tactile. Bilan à copier dans la fiche.' -Action {
    param($p)
    $page = Join-Path $script:Ctx.Root 'lib\assets\tests-materiel.html'
    $uri = ([uri]$page).AbsoluteUri
    $edge = @("${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe") |
        Where-Object { Test-Path $_ } | Select-Object -First 1
    # Edge en mode application : pas de barre d'adresse, plein écran plus propre pour le test d'écran
    if ($edge) { Start-Process $edge -ArgumentList "--app=$uri", '--start-maximized' } else { Start-Process $page }
}

Register-Tool -Id 'diag.usb' -Category 'Système' -Name 'Tester les ports USB' `
    -Inputs @(@{ Name = 'Duree'; Prompt = 'Durée d''écoute en secondes'; Default = '90' }) `
    -Description 'Branchez puis débranchez une clé USB sur chaque port : chaque branchement s''affiche avec la vitesse du port. Un port qui ne réagit pas est défectueux.' -Action {
    param($p)
    $secs = [int]$p.Duree
    if ($secs -lt 10) { $secs = 90 }
    $snap = {
        $h = @{}
        Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue | Where-Object { $_.InstanceId -like 'USB\*' -or $_.InstanceId -like 'USBSTOR\*' } |
            ForEach-Object { $h[$_.InstanceId] = $_ }
        $h
    }
    $before = & $snap
    Write-Log "Écoute pendant $secs s : branchez une clé USB sur chaque port, l'un après l'autre." -Level Step
    $seen = 0
    $end = (Get-Date).AddSeconds($secs)
    while ((Get-Date) -lt $end) {
        Start-Sleep -Milliseconds 800
        $now = & $snap
        foreach ($id in $now.Keys) {
            if ($before.ContainsKey($id) -or $id -notlike 'USB\VID_*') { continue }
            $d = $now[$id]
            $loc = (Get-PnpDeviceProperty -InstanceId $id -KeyName 'DEVPKEY_Device_LocationInfo' -ErrorAction SilentlyContinue).Data
            $speed = ''
            $bus = (Get-PnpDeviceProperty -InstanceId $id -KeyName 'DEVPKEY_Device_BusReportedDeviceDesc' -ErrorAction SilentlyContinue).Data
            $parent = (Get-PnpDeviceProperty -InstanceId $id -KeyName 'DEVPKEY_Device_Parent' -ErrorAction SilentlyContinue).Data
            if ($parent) {
                $pn = (Get-PnpDevice -InstanceId $parent -ErrorAction SilentlyContinue).FriendlyName
                if ($pn -match '3\.\d|xHCI|SuperSpeed') { $speed = 'port USB 3' } elseif ($pn) { $speed = "via $pn" }
            }
            $seen++
            Write-Log "Branché : $($d.FriendlyName) $(if ($bus) { "($bus)" }) — $loc $speed" -Level OK
        }
        foreach ($id in $before.Keys) {
            if (-not $now.ContainsKey($id) -and $id -like 'USB\VID_*') { Write-Log "Débranché : $($before[$id].FriendlyName)" -Level Detail }
        }
        $before = $now
    }
    $bad = @(Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue | Where-Object { $_.InstanceId -like 'USB\*' -and $_.Status -eq 'Error' })
    foreach ($b in $bad) { Write-Log "Périphérique USB en erreur : $($b.FriendlyName) ($($b.InstanceId))" -Level Warn }
    "$seen branchement(s) détecté(s)."
}

Register-Tool -Id 'sys.constructeur' -Category 'Système' -Name 'Garantie et pilotes du constructeur' -Kind Lancer `
    -Description 'Ouvre la page de support du fabricant pour CE PC (garantie, pilotes, notices) et copie le numéro de série dans le presse-papiers.' -Action {
    param($p)
    $cs = Get-CimInstance Win32_ComputerSystem
    $sn = ([string](Get-CimInstance Win32_BIOS).SerialNumber).Trim()
    $mk = [string]$cs.Manufacturer
    $model = [string]$cs.Model
    try { Set-Clipboard -Value $sn } catch { }
    $q = [uri]::EscapeDataString($sn)
    $url = switch -Regex ($mk) {
        'Dell' { "https://www.dell.com/support/home/fr-fr/product-support/servicetag/$q/overview" }
        'Lenovo' { "https://pcsupport.lenovo.com/fr/fr/products/$q" }
        'HP|Hewlett' { 'https://support.hp.com/fr-fr/check-warranty' }
        'ASUS' { 'https://www.asus.com/fr/support/warranty-status-inquiry/' }
        'Acer' { "https://www.acer.com/fr-fr/support/product-support/$q" }
        'MSI|Micro-Star' { 'https://fr.msi.com/support' }
        'Microsoft' { 'https://mybusinessservice.surface.com/' }
        'Samsung' { 'https://www.samsung.com/fr/support/' }
        'Toshiba|Dynabook' { 'https://support.dynabook.com/' }
        'Fujitsu' { 'https://support.ts.fujitsu.com/IndexWarranty.asp' }
        'Medion' { 'https://www.medion.com/fr/service/start/' }
        default { "https://www.bing.com/search?q=$([uri]::EscapeDataString("$mk $model support pilotes"))" }
    }
    Start-Process $url
    # Outil de mise à jour des pilotes du fabricant, s'il existe
    $tool = switch -Regex ($mk) { 'Dell' { 'Dell Command | Update (winget : Dell.CommandUpdate)' } 'Lenovo' { 'Lenovo System Update (winget : Lenovo.SystemUpdate)' } 'HP|Hewlett' { 'HP Support Assistant / HP Image Assistant' } default { '' } }
    Write-Log "$mk $model — n° de série $sn (copié). Page ouverte : $url" -Level OK
    if ($tool) { Write-Log "Pilotes du fabricant en une fois : $tool" -Level Detail }
}

# ---------------------------------------------------------------- avis d'une IA
function ConvertTo-AnonymousText {
    <# Retire du texte ce qui identifie le client ou le PC avant un envoi à l'IA. #>
    param([string]$Text)
    $t = $Text
    $c = $script:Ctx
    $secrets = @($c.Client, $env:COMPUTERNAME, $env:USERNAME, (Get-MachineKey)) + @(Get-UserProfiles | ForEach-Object { Split-Path $_ -Leaf })
    foreach ($s in $secrets | Where-Object { $_ -and $_.Length -ge 3 } | Sort-Object Length -Descending) { $t = $t -replace [regex]::Escape($s), '[masqué]' }
    $t = $t -replace '[\w.+-]+@[\w-]+\.[\w.-]+', '[e-mail]'
    $t = $t -replace '(?i)\b[A-Z0-9]{5}(-[A-Z0-9]{5}){4}\b', '[clé]'
    $t = $t -replace '\b\d{6}(-\d{6}){7}\b', '[clé BitLocker]'
    return $t
}

Register-Tool -Id 'diag.ia' -Category 'Système' -Name 'Demander l''avis de l''IA (cas difficile)' `
    -Inputs @(@{ Name = 'Question'; Prompt = 'Décrivez le problème (symptômes, ce qui a déjà été essayé)'; Default = '' },
              @{ Name = 'Dossier'; Prompt = 'Dossier du rapport à joindre (vide = dernier rapport de ce PC)'; Default = '' }) `
    -Confirm 'Le rapport technique, anonymisé (nom du client, du PC, de l''utilisateur, n° de série, e-mails et clés retirés), sera envoyé à l''IA d''Anthropic. Le client est-il d''accord ?' `
    -Description 'Envoie votre question et le rapport technique anonymisé à Claude (clé d''API dans Réglages › Général) et affiche les pistes : hypothèses classées, vérifications, corrections.' -Action {
    param($p)
    $ia = $script:Ctx.Config.Ia
    if (-not $ia -or -not $ia.Cle) { throw 'Aucune clé d''API : Réglages › Général › Clé d''API Anthropic (console.anthropic.com).' }
    Stop-IfCancelled $p.Question 'Question manquante.'
    $dir = if ($p.Dossier) { Join-Path (Get-ReportRoot) $p.Dossier } else {
        Get-ChildItem (Get-ReportRoot) -Directory -ErrorAction SilentlyContinue | Where-Object { Test-Path (Join-Path $_.FullName 'rapport.json') } |
            Sort-Object { $_.Name -like "*$env:COMPUTERNAME*" }, LastWriteTime -Descending | Select-Object -First 1 -ExpandProperty FullName }
    $ctxText = ''
    if ($dir -and (Test-Path (Join-Path $dir 'rapport.json'))) {
        $r = Get-Content (Join-Path $dir 'rapport.json') -Raw -Encoding UTF8 | ConvertFrom-Json
        $lines = @("Mode : $($r.mode)")
        foreach ($k in $r.inventaire.PSObject.Properties) { if ($k.Name -notmatch 'série|Nom|Utilisateur') { $lines += "$($k.Name) : $($k.Value)" } }
        $lines += '--- Points relevés ---'
        foreach ($f in @($r.constats)) { $lines += "[$($f.Severity)] $($f.Title) $($f.Detail)" }
        $lines += '--- Tâches en erreur ou en avertissement ---'
        foreach ($t in @($r.taches) | Where-Object { $_.Status -in 'Erreur', 'Avertissement' }) { $lines += "$($t.Name) : $($t.Summary)" }
        $journal = Join-Path $dir 'journal.txt'
        if (Test-Path $journal) { $lines += '--- Fin du journal ---'; $lines += @(Get-Content $journal -Tail 60 -Encoding UTF8) }
        $ctxText = ConvertTo-AnonymousText ($lines -join "`n")
    }
    $system = 'Tu assistes un technicien informatique professionnel qui dépanne des PC Windows de particuliers et de petites entreprises. ' +
        'Réponds en français, de façon concrète et concise : 1) hypothèses classées de la plus probable à la moins probable, avec ce qui les appuie dans le rapport ; ' +
        '2) vérifications à faire pour trancher (commandes ou emplacements exacts) ; 3) corrections, de la moins risquée à la plus lourde, en signalant les risques pour les données. ' +
        'N''invente pas de faits absents du rapport ; dis-le quand une information manque.'
    $user = "Question du technicien : $(ConvertTo-AnonymousText ([string]$p.Question))`n`nRapport technique anonymisé :`n$ctxText"
    $body = @{ model = $(if ($ia.Modele) { [string]$ia.Modele } else { 'claude-sonnet-5-5' }); max_tokens = 2000; system = $system
               messages = @(@{ role = 'user'; content = $user }) } | ConvertTo-Json -Depth 5
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    Write-Log 'Question envoyée, réponse en cours (jusqu''à une minute)…' -Level Step
    $resp = Invoke-RestMethod -Uri 'https://api.anthropic.com/v1/messages' -Method Post -TimeoutSec 120 -ContentType 'application/json; charset=utf-8' `
        -Headers @{ 'x-api-key' = [string]$ia.Cle; 'anthropic-version' = '2023-06-01' } -Body ([System.Text.Encoding]::UTF8.GetBytes($body))
    $answer = (@($resp.content) | Where-Object { $_.type -eq 'text' } | ForEach-Object { $_.text }) -join "`n"
    if ($dir) {
        $out = Join-Path $dir ("avis-ia-{0}.md" -f (Get-Date -Format 'yyyyMMdd-HHmm'))
        [System.IO.File]::WriteAllText($out, "# Question`n$($p.Question)`n`n# Réponse`n$answer", (New-Object System.Text.UTF8Encoding $false))
    }
    $answer -split "`n"
    if ($dir) { "(Réponse gardée dans $out — à vérifier : l'IA peut se tromper.)" }
}

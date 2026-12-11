# Atelys — gestion de l'atelier : dossiers clients, chronomètre, SMS, QR codes, mesures avant/après

# ======================================================================== dossiers
# Un dossier = un appareil déposé à l'atelier (fiche de prise en charge). Il relie l'étiquette,
# le chronomètre, l'avis « c'est prêt » et la facture.
function Get-DossierRoot {
    $d = Join-Path (Get-ReportRoot) 'dossiers'
    New-Item -ItemType Directory -Force -Path $d | Out-Null
    return $d
}

function New-DossierNumber { 'PEC-' + (Get-Date -Format 'yyyyMMdd-HHmmss') }

function Save-Dossier {
    param([Parameter(Mandatory)] $Dossier)
    $f = Join-Path (Get-DossierRoot) "$($Dossier.Numero).json"
    [System.IO.File]::WriteAllText($f, ($Dossier | ConvertTo-Json -Depth 6), (New-Object System.Text.UTF8Encoding $false))
    return $f
}

function Get-Dossier {
    <# Numéro exact, fin de numéro, nom du client… ; vide = le dossier modifié le plus récemment. #>
    param([string]$Numero)
    $files = @(Get-ChildItem (Get-DossierRoot) -Filter 'PEC-*.json' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending)
    if (-not $files.Count) { return $null }
    $pick = $null
    if (-not $Numero) { $pick = $files[0] }
    else {
        $pick = $files | Where-Object { $_.BaseName -eq $Numero -or $_.BaseName -like "*$Numero" } | Select-Object -First 1
        if (-not $pick) {
            foreach ($f in $files) {
                $j = Get-Content $f.FullName -Raw -Encoding UTF8 | ConvertFrom-Json
                if ([string]$j.Client -like "*$Numero*") { $pick = $f; break }
            }
        }
    }
    if (-not $pick) { return $null }
    $d = Get-Content $pick.FullName -Raw -Encoding UTF8 | ConvertFrom-Json
    if (-not $d.PSObject.Properties['Chrono']) { $d | Add-Member Chrono @() }
    if (-not $d.PSObject.Properties['Historique']) { $d | Add-Member Historique @() }
    return $d
}

function Get-Dossiers {
    Get-ChildItem (Get-DossierRoot) -Filter 'PEC-*.json' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending |
        ForEach-Object { Get-Content $_.FullName -Raw -Encoding UTF8 | ConvertFrom-Json }
}

function Set-DossierStatus {
    param([Parameter(Mandatory)] $Dossier, [Parameter(Mandatory)] [string]$Statut)
    $Dossier.Statut = $Statut
    $Dossier.Historique = @($Dossier.Historique) + [pscustomobject]@{ Date = (Get-Date).ToString('s'); Statut = $Statut }
    [void](Save-Dossier $Dossier)
}

# ======================================================================== chronomètre
function Get-DossierMinutes {
    param([Parameter(Mandatory)] $Dossier)
    $total = 0.0
    foreach ($s in @($Dossier.Chrono)) {
        $end = if ($s.Fin) { [datetime]$s.Fin } else { Get-Date }
        $total += ($end - [datetime]$s.Debut).TotalMinutes
    }
    return [Math]::Round($total)
}

function Test-DossierChronoRunning {
    param([Parameter(Mandatory)] $Dossier)
    return [bool](@($Dossier.Chrono) | Where-Object { -not $_.Fin })
}

function Start-DossierChrono {
    param([Parameter(Mandatory)] $Dossier)
    if (Test-DossierChronoRunning $Dossier) { return $false }
    $Dossier.Chrono = @($Dossier.Chrono) + [pscustomobject]@{ Debut = (Get-Date).ToString('s'); Fin = $null; Technicien = $env:USERNAME }
    [void](Save-Dossier $Dossier)
    return $true
}

function Stop-DossierChrono {
    param([Parameter(Mandatory)] $Dossier)
    $open = @($Dossier.Chrono) | Where-Object { -not $_.Fin }
    if (-not $open) { return $false }
    foreach ($s in $open) { $s.Fin = (Get-Date).ToString('s') }
    [void](Save-Dossier $Dossier)
    return $true
}

function Format-Minutes {
    param([double]$Minutes)
    $h = [Math]::Floor($Minutes / 60); $m = [Math]::Round($Minutes % 60)
    if ($h -gt 0) { return ('{0} h {1:D2}' -f $h, [int]$m) }
    return "$m min"
}

# ======================================================================== SMS
function ConvertTo-InternationalNumber {
    <# 06 12 34 56 78 → 33612345678 (indicatif par défaut : config Sms.Indicatif, 33). #>
    param([string]$Number)
    $n = ($Number -replace '[^\d+]', '')
    $cc = [string]$script:Ctx.Config.Sms.Indicatif
    if (-not $cc) { $cc = '33' }
    if ($n.StartsWith('+')) { return $n.Substring(1) }
    if ($n.StartsWith('00')) { return $n.Substring(2) }
    if ($n.StartsWith('0')) { return $cc + $n.Substring(1) }
    return $n
}

function Send-Sms {
    <# Envoi par l'API HTTP de votre fournisseur de SMS (modèle d'appel dans la section Sms de la configuration). #>
    param([Parameter(Mandatory)] [string]$To, [Parameter(Mandatory)] [string]$Message)
    $s = $script:Ctx.Config.Sms
    if (-not $s -or -not $s.Url) { throw 'Aucun fournisseur de SMS configuré (section Sms de profil.json).' }
    $num = ConvertTo-InternationalNumber $To
    $jsonEsc = { param($t) (ConvertTo-Json ([string]$t) -Compress).Trim('"') }
    $fill = {
        param($tpl, $enc)
        $r = [string]$tpl
        $vals = @{ '{numero}' = $num; '{numero_plus}' = "+$num"; '{message}' = $Message; '{expediteur}' = [string]$s.Expediteur }
        foreach ($k in $vals.Keys) {
            $v = $vals[$k]
            if ($enc -eq 'url') { $v = [uri]::EscapeDataString($v) } elseif ($enc -eq 'json') { $v = & $jsonEsc $v }
            $r = $r.Replace($k, $v)
        }
        return $r
    }
    $url = & $fill $s.Url 'url'
    $headers = @{}
    if ($s.Entetes) { foreach ($p in $s.Entetes.PSObject.Properties) { $headers[$p.Name] = [string]$p.Value } }
    $method = if ($s.Methode) { [string]$s.Methode } else { 'POST' }
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $prm = @{ Uri = $url; Method = $method; Headers = $headers; UseBasicParsing = $true; TimeoutSec = 30 }
    if ($method -ne 'GET' -and $s.Corps) {
        $body = & $fill $s.Corps $(if ([string]$s.Corps -match '^\s*[\{\[]') { 'json' } else { 'url' })
        $prm['Body'] = [System.Text.Encoding]::UTF8.GetBytes($body)
        $prm['ContentType'] = if ($s.TypeContenu) { [string]$s.TypeContenu } elseif ([string]$s.Corps -match '^\s*[\{\[]') { 'application/json; charset=utf-8' } else { 'application/x-www-form-urlencoded' }
    }
    $r = Invoke-WebRequest @prm
    return "SMS envoyé au +$num (réponse $($r.StatusCode))."
}

function Expand-MessageTemplate {
    param([string]$Template, $Dossier, [string]$Montant = '')
    $a = $script:Ctx.Config.Atelier
    $r = [string]$Template
    $vals = @{
        '{client}' = [string]$Dossier.Client; '{materiel}' = [string]$Dossier.Materiel; '{dossier}' = [string]$Dossier.Numero
        '{atelier}' = [string]$a.Nom; '{telephone}' = [string]$a.Telephone; '{horaires}' = [string]$a.Horaires; '{montant}' = $Montant
        '{lienavis}' = $(if ($a.PSObject.Properties['LienAvis']) { [string]$a.LienAvis } else { '' })
    }
    foreach ($k in $vals.Keys) { $r = $r.Replace($k, $vals[$k]) }
    return ($r -replace '\s{2,}', ' ').Trim()
}

# ======================================================================== QR codes (générés dans la page)
function Get-QrScriptTag {
    $p = Join-Path $script:Ctx.Root 'lib\assets\qr.js'
    if (-not (Test-Path $p)) { return '' }
    return "<script>$([System.IO.File]::ReadAllText($p))</script>"
}

function Get-QrElement {
    param([Parameter(Mandatory)] [string]$Text, [int]$Size = 110)
    return "<div class=`"qr`" data-qr=`"$(ConvertTo-HtmlText $Text)`" data-size=`"$Size`"></div>"
}

# ======================================================================== mesures avant / après
function Get-StartupCount {
    <# Programmes réellement lancés à l'ouverture de session (ceux désactivés dans le Gestionnaire des tâches ne comptent pas). #>
    $n = 0
    $sets = @(
        @{ Run = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run'; Ok = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run' },
        @{ Run = 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'; Ok = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run32' },
        @{ Run = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'; Ok = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run' }
    )
    foreach ($s in $sets) {
        $run = Get-Item $s.Run -ErrorAction SilentlyContinue
        if (-not $run) { continue }
        $ok = Get-Item $s.Ok -ErrorAction SilentlyContinue
        foreach ($name in $run.GetValueNames()) {
            if (-not $name) { continue }
            $flag = if ($ok) { $ok.GetValue($name) } else { $null }
            if ($flag -is [byte[]] -and $flag.Length -gt 0 -and ($flag[0] -band 1)) { continue }
            $n++
        }
    }
    foreach ($dir in @([Environment]::GetFolderPath('Startup'), [Environment]::GetFolderPath('CommonStartup'))) {
        if (-not $dir -or -not (Test-Path $dir)) { continue }
        $ok = Get-Item 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder' -ErrorAction SilentlyContinue
        foreach ($f in Get-ChildItem $dir -File -ErrorAction SilentlyContinue | Where-Object Name -ne 'desktop.ini') {
            $flag = if ($ok) { $ok.GetValue($f.Name) } else { $null }
            if ($flag -is [byte[]] -and $flag.Length -gt 0 -and ($flag[0] -band 1)) { continue }
            $n++
        }
    }
    return $n
}

function Measure-PcState {
    <# Mesures comparées dans le compte rendu client (« avant / après »). #>
    param([ValidateSet('Avant', 'Après')] [string]$Phase)
    try {
        $os = Get-CimInstance Win32_OperatingSystem
        $sys = Get-PSDrive -Name ($env:SystemDrive.TrimEnd(':')) -ErrorAction Stop
        Set-Metric 'Espace libre sur le disque système' $Phase $sys.Free
        Set-Metric 'Programmes au démarrage' $Phase (Get-StartupCount)
        Set-Metric 'Processus actifs' $Phase (@(Get-Process).Count)
        Set-Metric 'Mémoire utilisée (%)' $Phase ([Math]::Round(100 * (1 - $os.FreePhysicalMemory / $os.TotalVisibleMemorySize)))
    }
    catch { Write-Log "Mesure « $Phase » incomplète : $($_.Exception.Message)" -Level Detail }
    # Test de ressenti (environ 30 s ; désactivable : Mesures › Ressenti = false)
    $m = $script:Ctx.Config.PSObject.Properties['Mesures']
    if ($m -and $m.Value.PSObject.Properties['Ressenti'] -and -not $m.Value.Ressenti) { return }
    try {
        Write-Log "Test de ressenti ($Phase)…" -Level Detail
        $r = Measure-Responsiveness
        foreach ($k in $r.Keys) { Set-Metric $k $Phase $r[$k] }
    }
    catch { Write-Log "Mesure « $Phase » incomplète : $($_.Exception.Message)" -Level Detail }
}

# ======================================================================== dépannage par symptôme
$script:SymptomsCache = $null
function Get-Symptoms {
    if ($null -eq $script:SymptomsCache) {
        $f = Join-Path $script:Ctx.Root 'config\symptomes.json'
        $script:SymptomsCache = if (Test-Path $f) { @((Get-Content $f -Raw -Encoding UTF8 | ConvertFrom-Json).Symptomes) } else { @() }
    }
    return $script:SymptomsCache
}

function Get-Symptom {
    param([string]$Name)
    if (-not $Name) { return $null }
    $all = Get-Symptoms
    $hit = $all | Where-Object { $_.Nom -eq $Name } | Select-Object -First 1
    if (-not $hit) { $hit = $all | Where-Object { $_.Nom -like "*$Name*" } | Select-Object -First 1 }
    return $hit
}

function Get-SymptomLabel { param([string]$Name) "Dépannage : $Name" }

function Add-SymptomFindings {
    <# Fin d'un dépannage par symptôme : pistes et outils utiles dans le rapport du technicien. #>
    if ($script:Ctx.Mode -notlike 'Dépannage : *') { return }
    $s = Get-Symptom ($script:Ctx.Mode -replace '^Dépannage : ', '')
    if (-not $s) { return }
    foreach ($p in @($s.Pistes)) { Add-Finding -Severity Info -Title "Piste ($($s.Nom)) : $p" }
    $names = @(@($s.Outils) | ForEach-Object { $t = Get-Tools -Id $_ | Select-Object -First 1; if ($t) { $t.Name } })
    if ($names.Count) { Add-Finding -Severity Info -Title "Outils utiles ensuite (Boîte à outils) : $($names -join ' · ')" }
}

# ======================================================================== banc d'essai : historique par PC
# Rangé avec l'historique du PC (par numéro de série) : il survit à un changement de disque,
# ce qui permet un vrai « avant / après » d'une réparation matérielle.
function Get-BenchPath { Join-Path (Get-ReportRoot) "historique\$(Get-MachineKey)-bancs.json" }

function Save-Benchmark {
    param([Parameter(Mandatory)] $Scores, [string]$Label = 'Révision')
    $f = Get-BenchPath
    New-Item -ItemType Directory -Force -Path (Split-Path $f) | Out-Null
    $all = @()
    if (Test-Path $f) { $all = @(Get-Content $f -Raw -Encoding UTF8 | ConvertFrom-Json) }
    $sc = [ordered]@{}
    foreach ($k in $Scores.Keys) { $sc[$k] = [double]$Scores[$k] }
    $all += [pscustomobject]@{ Date = (Get-Date).ToString('s'); Etiquette = $Label; Scores = [pscustomobject]$sc }
    [System.IO.File]::WriteAllText($f, (ConvertTo-Json @($all | Select-Object -Last 30) -Depth 4), (New-Object System.Text.UTF8Encoding $false))
}

function Get-BenchmarkReference {
    <# Mesure à comparer à celle de cette intervention : un banc « avant » récent (30 jours), sinon la visite précédente. #>
    # Mesure « avant » de cette même intervention (tâche diag.banc.avant)
    if ($script:Ctx.Metrics.ContainsKey('Score disque') -and $script:Ctx.Metrics['Score disque'].ContainsKey('Avant')) {
        $sc = [ordered]@{}
        foreach ($k in 'Score processeur', 'Score mémoire', 'Score disque', 'Score graphique') {
            if ($script:Ctx.Metrics.ContainsKey($k)) { $sc[$k] = $script:Ctx.Metrics[$k]['Avant'] }
        }
        return [pscustomobject]@{ Date = $script:Ctx.StartTime; Etiquette = 'à l''arrivée'; Scores = [pscustomobject]$sc }
    }
    $f = Get-BenchPath
    if (Test-Path $f) {
        $start = $script:Ctx.StartTime
        $prev = @(Get-Content $f -Raw -Encoding UTF8 | ConvertFrom-Json) |
            Where-Object { ([datetime]$_.Date) -lt $start.AddMinutes(-1) -and ([datetime]$_.Date) -gt $start.AddDays(-30) } |
            Sort-Object { [datetime]$_.Date } | Select-Object -Last 1
        if ($prev) { return [pscustomobject]@{ Date = [datetime]$prev.Date; Etiquette = [string]$prev.Etiquette; Scores = $prev.Scores } }
    }
    $p = $null
    try { $p = Get-PreviousSnapshot } catch { }
    if ($p -and $p.Snapshot.PSObject.Properties['Score disque']) {
        return [pscustomobject]@{ Date = [datetime]$p.Date; Etiquette = 'visite précédente'; Scores = $p.Snapshot }
    }
    return $null
}

# ======================================================================== test de ressenti
function Measure-Responsiveness {
    <# Temps ressentis par le client, en secondes (médiane de 3 essais après un essai de chauffe) :
       ouverture du navigateur (Edge sans fenêtre), lancement d'un programme, accès à 300 petits fichiers. #>
    $res = [ordered]@{}
    $median = { param($a) $s = @($a | Sort-Object); if ($s.Count) { $s[[int][Math]::Floor($s.Count / 2)] } else { $null } }
    # Lancement d'un programme : PowerShell, présent partout (sensible au disque, au processeur et à l'antivirus)
    $ps = Join-Path $PSHOME 'powershell.exe'
    $t = @()
    for ($i = 0; $i -lt 4; $i++) {
        $sw = [Diagnostics.Stopwatch]::StartNew()
        try { Start-Process $ps -ArgumentList '-NoProfile -NonInteractive -Command exit' -WindowStyle Hidden -Wait } catch { }
        $sw.Stop()
        if ($i) { $t += $sw.Elapsed.TotalSeconds }
    }
    $v = & $median $t
    if ($null -ne $v) { $res['Lancement d''un programme (s)'] = [Math]::Round($v, 2) }
    # Ouverture du navigateur
    $edge = @("${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe") |
        Where-Object { Test-Path $_ } | Select-Object -First 1
    if ($edge) {
        $dir = Join-Path $env:TEMP ('atelys-edge-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
        $t = @()
        for ($i = 0; $i -lt 4; $i++) {
            $sw = [Diagnostics.Stopwatch]::StartNew()
            try {
                $p = Start-Process $edge -ArgumentList "--headless=new --disable-gpu --no-first-run --no-default-browser-check --user-data-dir=`"$dir`" --dump-dom about:blank" -WindowStyle Hidden -PassThru
                if (-not $p.WaitForExit(60000)) { try { $p.Kill() } catch { }; break }
            } catch { break }
            $sw.Stop()
            if ($i) { $t += $sw.Elapsed.TotalSeconds }
        }
        Start-Sleep -Milliseconds 500
        Remove-Item $dir -Recurse -Force -ErrorAction SilentlyContinue
        $v = & $median $t
        if ($null -ne $v) { $res['Ouverture du navigateur (s)'] = [Math]::Round($v, 2) }
    }
    # Accès aux fichiers : écrire, relire et supprimer 300 fichiers de 8 Ko (disque + antivirus)
    $t = @()
    $buf = New-Object byte[] 8192
    (New-Object Random 42).NextBytes($buf)
    for ($i = 0; $i -lt 4; $i++) {
        $d = Join-Path $env:TEMP ('atelys-io-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
        New-Item -ItemType Directory -Path $d -Force | Out-Null
        $sw = [Diagnostics.Stopwatch]::StartNew()
        try {
            for ($j = 0; $j -lt 300; $j++) { [System.IO.File]::WriteAllBytes((Join-Path $d "f$j.dat"), $buf) }
            for ($j = 0; $j -lt 300; $j++) { [void][System.IO.File]::ReadAllBytes((Join-Path $d "f$j.dat")) }
        } catch { }
        Remove-Item $d -Recurse -Force -ErrorAction SilentlyContinue
        $sw.Stop()
        if ($i) { $t += $sw.Elapsed.TotalSeconds }
    }
    $v = & $median $t
    if ($null -ne $v) { $res['Accès aux fichiers (s)'] = [Math]::Round($v, 2) }
    return $res
}

# ======================================================================== le dossier suit le PC
function Get-OpenDossiers {
    @(Get-Dossiers | Where-Object { $_.Statut -ne 'Rendu' -and $_.Statut -ne 'Prêt' })
}

function Find-DossierForPc {
    <# Dossier ouvert déjà rattaché à ce PC (numéro de série), sinon $null. #>
    $key = Get-MachineKey
    $hit = Get-OpenDossiers | Where-Object { $_.PSObject.Properties['Ordinateur'] -and $_.Ordinateur -eq $key } | Select-Object -First 1
    if ($hit) { return (Get-Dossier $hit.Numero) }
    return $null
}

function Connect-DossierToPc {
    <# Rattache le dossier à ce PC et à ce rapport, et le passe « En cours ». #>
    param([Parameter(Mandatory)] $Dossier)
    $Dossier | Add-Member -NotePropertyName Ordinateur -NotePropertyValue (Get-MachineKey) -Force
    if (-not $Dossier.PSObject.Properties['Rapports']) { $Dossier | Add-Member Rapports @() }
    $leaf = Split-Path $script:Ctx.ReportDir -Leaf
    if (@($Dossier.Rapports) -notcontains $leaf) { $Dossier.Rapports = @($Dossier.Rapports) + $leaf }
    if ($script:Ctx.Inventory.Contains('Modèle') -and -not $Dossier.Materiel) { $Dossier.Materiel = [string]$script:Ctx.Inventory['Modèle'] }
    if ($Dossier.Statut -in 'Reçu', 'En attente de pièce', 'En attente d''accord') { Set-DossierStatus $Dossier 'En cours' } else { [void](Save-Dossier $Dossier) }
    $cfg = $script:Ctx.Config.Atelier
    if ($cfg.PSObject.Properties['ChronoAuto'] -and $cfg.ChronoAuto -and -not $script:Ctx.DryRun) { [void](Start-DossierChrono $Dossier) }
    Write-Log "Dossier $($Dossier.Numero) ($($Dossier.Client)) rattaché à cette intervention." -Level Detail
}

# ======================================================================== atelier en direct
# Chaque PC en cours de révision publie son avancement dans Atelier › DossierPartage (\\NAS\Atelys…) ;
# la page « Atelier en direct » de l'interface lit ces fichiers.
$script:LiveState = $null
$script:LiveLast = [datetime]::MinValue
function Get-LiveFolder {
    $a = $script:Ctx.Config.Atelier
    if ($a -and $a.PSObject.Properties['DossierPartage'] -and $a.DossierPartage) { return [string]$a.DossierPartage }
    return ''
}

function Publish-LiveStatus {
    param([hashtable]$Data)
    $dir = Get-LiveFolder
    if (-not $dir -or $script:Ctx.MaintenanceRun) { return }
    try {
        if (-not $script:LiveState) {
            $script:LiveState = [ordered]@{
                Ordinateur = $env:COMPUTERNAME; Cle = (Get-MachineKey); Client = $script:Ctx.Client; Dossier = $script:Ctx.Dossier
                Mode = $script:Ctx.Mode; Technicien = $script:Ctx.Technician; Debut = $script:Ctx.StartTime.ToString('s')
                Etat = 'En cours'; Tache = ''; Etape = ''; Index = 0; Total = 0; Critiques = 0; Attention = 0; Rapport = ''; MisAJour = ''
            }
        }
        $s = $script:LiveState
        $force = $false
        switch ($Data.t) {
            'task' { $s.Tache = [string]$Data.name; $s.Etape = [string]$Data.stage; $s.Index = [int]$Data.index; $s.Total = [int]$Data.total }
            'finding' { if ($Data.sev -eq 'Critique') { $s.Critiques++ } elseif ($Data.sev -eq 'Attention') { $s.Attention++ }; $force = ($Data.sev -eq 'Critique') }
            'reboot' { $s.Etat = 'Redémarrage'; $force = $true }
            'done' { $s.Etat = 'Terminé'; $s.Tache = ''; $s.Index = $s.Total; $s.Rapport = [string]$Data.report; $force = $true }
            default { }
        }
        if (-not $force -and ((Get-Date) - $script:LiveLast).TotalSeconds -lt 4) { return }
        $script:LiveLast = Get-Date
        $s.Client = $script:Ctx.Client; $s.Dossier = $script:Ctx.Dossier
        $s.MisAJour = (Get-Date).ToString('s')
        if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Force -Path $dir -ErrorAction Stop | Out-Null }
        $f = Join-Path $dir ("$($s.Cle).json" -replace '[^\w.\-]', '_')
        [System.IO.File]::WriteAllText($f, (ConvertTo-Json ([pscustomobject]$s)), (New-Object System.Text.UTF8Encoding $false))
    }
    catch { }   # le réseau ne doit jamais gêner la révision
}

function Get-LiveStatuses {
    $dir = Get-LiveFolder
    if (-not $dir -or -not (Test-Path $dir)) { return @() }
    @(Get-ChildItem $dir -Filter '*.json' -ErrorAction SilentlyContinue | ForEach-Object {
        try { Get-Content $_.FullName -Raw -Encoding UTF8 | ConvertFrom-Json } catch { }
    } | Where-Object { $_ -and ([datetime]$_.MisAJour) -gt (Get-Date).AddDays(-2) } | Sort-Object { $_.Etat -eq 'Terminé' }, MisAJour)
}

# ======================================================================== PDF
function Find-EdgePath {
    @("${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe") |
        Where-Object { Test-Path $_ } | Select-Object -First 1
}

function ConvertTo-Pdf {
    <# Convertit une page HTML d'Atelys en PDF avec Edge (sans fenêtre). Renvoie le chemin du PDF, ou $null. #>
    param([Parameter(Mandatory)] [string]$Html, [string]$Pdf)
    if (-not (Test-Path $Html)) { return $null }
    if (-not $Pdf) { $Pdf = [System.IO.Path]::ChangeExtension($Html, '.pdf') }
    $edge = Find-EdgePath
    if (-not $edge) { return $null }
    $dir = Join-Path $env:TEMP ('atelys-pdf-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
    try {
        $uri = ([uri](Resolve-Path $Html).ProviderPath).AbsoluteUri
        $a = "--headless=new --disable-gpu --no-first-run --user-data-dir=`"$dir`" --no-pdf-header-footer --print-to-pdf-no-header " +
             "--virtual-time-budget=4000 --print-to-pdf=`"$Pdf`" `"$uri`""
        $p = Start-Process $edge -ArgumentList $a -WindowStyle Hidden -PassThru
        if (-not $p.WaitForExit(90000)) { try { $p.Kill() } catch { } }
    }
    catch { Write-Log "PDF non créé : $($_.Exception.Message)" -Level Detail }
    finally { Start-Sleep -Milliseconds 300; Remove-Item $dir -Recurse -Force -ErrorAction SilentlyContinue }
    if (Test-Path $Pdf) { return $Pdf }
    return $null
}

# ======================================================================== relances
function Get-DossierReturnDate {
    param($Dossier)
    $r = @($Dossier.Historique) | Where-Object { $_.Statut -eq 'Rendu' } | Select-Object -Last 1
    if ($r) { return [datetime]$r.Date }
    return $null
}

function Get-FollowUps {
    <# Relances à faire : avis (3 jours après la restitution), révision annuelle (12 mois), contrats à renouveler (30 jours). #>
    $out = New-Object System.Collections.ArrayList
    $cfg = $script:Ctx.Config
    $link = if ($cfg.Atelier.PSObject.Properties['LienAvis']) { [string]$cfg.Atelier.LienAvis } else { '' }
    $now = Get-Date
    foreach ($d in Get-Dossiers) {
        if ($d.Statut -ne 'Rendu') { continue }
        $back = Get-DossierReturnDate $d
        if (-not $back) { continue }
        $done = if ($d.PSObject.Properties['Relances']) { $d.Relances } else { $null }
        $age = ($now - $back).TotalDays
        if ($link -and $age -ge 3 -and $age -le 30 -and -not ($done -and $done.PSObject.Properties['Avis'])) {
            [void]$out.Add([pscustomobject]@{ Type = 'Avis'; Dossier = $d.Numero; Client = $d.Client; Telephone = $d.Telephone; Email = $d.Email; Quand = $back.AddDays(3) })
        }
        if ($age -ge 335 -and $age -le 425 -and -not ($done -and $done.PSObject.Properties['Revision'])) {
            [void]$out.Add([pscustomobject]@{ Type = 'Revision'; Dossier = $d.Numero; Client = $d.Client; Telephone = $d.Telephone; Email = $d.Email; Quand = $back.AddDays(365) })
        }
    }
    $reg = Join-Path (Get-ReportRoot) 'contrats.csv'
    if (Test-Path $reg) {
        foreach ($c in Import-Csv $reg -Delimiter ';' -Encoding UTF8) {
            if ($c.Retire) { continue }
            $next = [datetime]$c.Debut
            while ($next -le $now.Date) { $next = $next.AddYears(1) }
            if (($next - $now).TotalDays -le 30) {
                [void]$out.Add([pscustomobject]@{ Type = 'Contrat'; Dossier = ''; Client = $c.Client; Telephone = ''; Email = ''; Quand = $next; Ordinateur = $c.Ordinateur })
            }
        }
    }
    return $out
}

function Send-FollowUp {
    <# Envoie une relance client (SMS si possible, sinon e-mail) et la note dans le dossier. #>
    param([Parameter(Mandatory)] $Item)
    if ($Item.Type -eq 'Contrat') { return "Contrat de $($Item.Client) ($($Item.Ordinateur)) à renouveler le $($Item.Quand.ToString('dd/MM/yyyy')) : à faire par vous." }
    $d = Get-Dossier $Item.Dossier
    $cfg = $script:Ctx.Config
    $tpl = if ($Item.Type -eq 'Avis') { [string]$cfg.Sms.MessageAvis } else { [string]$cfg.Sms.MessageRevision }
    $msg = Expand-MessageTemplate $tpl $d ''
    $sent = ''
    if ($d.Telephone -and $cfg.Sms.Url) { try { [void](Send-Sms -To $d.Telephone -Message $msg); $sent = 'SMS' } catch { Write-Log "SMS non envoyé à $($d.Client) : $($_.Exception.Message)" -Level Warn } }
    if (-not $sent -and $d.Email) {
        $subj = if ($Item.Type -eq 'Avis') { "Merci $($d.Client) !" } else { "Votre révision annuelle — $([string]$cfg.Atelier.Nom)" }
        if (Send-Mail -To $d.Email -Subject $subj -Body $msg) { $sent = 'e-mail' }
    }
    if (-not $sent) { return "$($d.Client) : aucun moyen d'envoi (pas de téléphone/SMS ni d'e-mail/SMTP)." }
    if (-not $d.PSObject.Properties['Relances']) { $d | Add-Member Relances ([pscustomobject]@{}) }
    $key = if ($Item.Type -eq 'Avis') { 'Avis' } else { 'Revision' }
    $d.Relances | Add-Member -NotePropertyName $key -NotePropertyValue (Get-Date).ToString('s') -Force
    [void](Save-Dossier $d)
    return "$($d.Client) : relance « $key » envoyée par $sent."
}

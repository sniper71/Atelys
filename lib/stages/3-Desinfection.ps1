# Étape 3 — Désinfection : antivirus, persistance suspecte, navigateurs, réseau

function Get-DefenderState {
    try { return Get-MpComputerStatus -ErrorAction Stop } catch { return $null }
}

Register-Task -Id 'av.defender' -Stage 3 -Name 'Analyse Microsoft Defender' `
    -Description 'Met à jour les signatures puis lance une analyse rapide (complète en mode Complet).' -Action {
    $st = Get-DefenderState
    if (-not $st -or -not $st.AntivirusEnabled) {
        $other = Get-CimInstance -Namespace root\SecurityCenter2 -ClassName AntiVirusProduct -ErrorAction SilentlyContinue |
            Select-Object -ExpandProperty displayName
        Skip-Task "Defender n'est pas l'antivirus actif ($(@($other) -join ', '))."
    }
    Invoke-Change 'Mise à jour des signatures Defender' { Update-MpSignature -ErrorAction Stop } | Out-Null
    $type = if ($script:Ctx.Mode -eq 'Complet') { 'FullScan' } else { 'QuickScan' }
    $since = Get-Date
    Invoke-Change "Analyse Defender ($type) — patientez" { Start-MpScan -ScanType $type -ErrorAction Stop } | Out-Null
    $threats = @(Get-MpThreatDetection -ErrorAction SilentlyContinue | Where-Object { $_.InitialDetectionTime -ge $since.AddMinutes(-1) })
    $script:Ctx.Counters['Menaces'] = $threats.Count
    Set-Snapshot 'Menaces détectées' $threats.Count
    foreach ($t in $threats) {
        $name = (Get-MpThreat -ThreatID $t.ThreatID -ErrorAction SilentlyContinue).ThreatName
        Add-Finding -Severity Critique -Title "Menace détectée : $name" -PourClient 'Un logiciel malveillant a été trouvé et neutralisé par l''antivirus.' -Detail ($t.Resources -join '; ') `
            -Advice 'Defender l''a mise en quarantaine ; vérifiez l''historique de protection.'
    }
    if ($threats.Count -eq 0) { return 'Aucune menace détectée' }
    "$($threats.Count) menace(s) détectée(s)"
}

Register-Task -Id 'av.pua' -Stage 3 -Name 'Blocage des logiciels indésirables (PUA)' `
    -Description 'Active dans Defender le blocage des applications potentiellement indésirables (barres d''outils, « optimiseurs », mineurs de cryptomonnaie).' -Action {
    $st = Get-DefenderState
    if (-not $st -or -not $st.AntivirusEnabled) { Skip-Task 'Defender n''est pas l''antivirus actif.' }
    if ((Get-MpPreference).PUAProtection -eq 1) { return 'Déjà activé' }
    Invoke-Change 'Activation de la protection PUA' { Set-MpPreference -PUAProtection Enabled -ErrorAction Stop } | Out-Null
    'Protection PUA activée'
}
Register-Task -Id 'av.kvrt' -Stage 3 -Presets 'Complet' -Name 'Seconde opinion : Kaspersky Virus Removal Tool' `
    -Description 'Télécharge KVRT (gratuit), vérifie sa signature et analyse le système en mode silencieux.' -Action {
    if ($script:Ctx.DryRun) { Write-Log '[Simulation] Téléchargement et analyse KVRT' -Level Sim; return }
    $exe = Get-Tool 'KVRT'
    $out = Join-Path $script:Ctx.ReportDir 'KVRT'
    New-Item -ItemType Directory -Force -Path $out | Out-Null
    $r = Invoke-External -FilePath $exe -Arguments "-accepteula -silent -adinsilent -processlevel 2 -dontcryptsupportinfo -d `"$out`"" -TimeoutMinutes 120
    Write-Log "KVRT terminé (code $($r.ExitCode)). Rapport : $out" -Level Detail
    "Analyse KVRT terminée"
}

Register-Task -Id 'av.adwcleaner' -Stage 3 -Presets 'Complet' -Name 'Logiciels publicitaires : Malwarebytes AdwCleaner' `
    -Description 'Télécharge AdwCleaner (gratuit), vérifie sa signature et supprime adwares, barres d''outils et pirates de navigateur.' -Action {
    if ($script:Ctx.DryRun) { Write-Log '[Simulation] Téléchargement et nettoyage AdwCleaner' -Level Sim; return }
    $exe = Get-Tool 'AdwCleaner'
    $out = Join-Path $script:Ctx.ReportDir 'AdwCleaner'
    New-Item -ItemType Directory -Force -Path $out | Out-Null
    $r = Invoke-External -FilePath $exe -Arguments "/eula /clean /noreboot /path `"$out`"" -TimeoutMinutes 60
    $log = Get-ChildItem $out -Recurse -Filter '*.txt' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime | Select-Object -Last 1
    $n = 0
    if ($log) { $n = @(Select-String -Path $log.FullName -Pattern '^(Deleted|Supprimé)' -ErrorAction SilentlyContinue).Count }
    if ($n -gt 0) {
        Add-Finding -Severity Attention -Title "AdwCleaner a supprimé $n élément(s) indésirable(s)." -PourClient 'Des logiciels publicitaires indésirables ont été supprimés.' -Detail $log.FullName
        $script:Ctx.RebootPending = $true
    }
    "AdwCleaner terminé (code $($r.ExitCode)), $n élément(s) supprimé(s)"
}
function Get-StartupItems {
    <# Programmes lancés automatiquement (clés Run, dossiers Démarrage, tâches planifiées hors Microsoft), avec la raison s'ils sont suspects. #>
    $items = New-Object System.Collections.ArrayList
    foreach ($s in Get-CimInstance Win32_StartupCommand -ErrorAction SilentlyContinue) {
        [void]$items.Add([pscustomobject]@{ Nom = $s.Name; Commande = $s.Command; Origine = $s.Location; User = $s.User; Pourquoi = @() })
    }
    foreach ($t in Get-ScheduledTask -ErrorAction SilentlyContinue | Where-Object { $_.TaskPath -notlike '\Microsoft\*' -and $_.State -ne 'Disabled' }) {
        foreach ($a in @($t.Actions)) {
            if ($a.PSObject.Properties['Execute'] -and $a.Execute) {
                [void]$items.Add([pscustomobject]@{ Nom = $t.TaskName; Commande = "$($a.Execute) $($a.Arguments)"; Origine = 'Tâche planifiée'
                                                    User = $t.TaskPath; Pourquoi = @() })
            }
        }
    }
    foreach ($i in $items) {
        $cmd = [Environment]::ExpandEnvironmentVariables([string]$i.Commande)
        $path = $null
        if ($cmd -match '^\s*"([^"]+)"') { $path = $Matches[1] } elseif ($cmd -match '^\s*(\S+\.(exe|dll|bat|cmd|vbs|js|ps1))') { $path = $Matches[1] }
        $why = @()
        if ($cmd -match '\\(Temp|AppData\\Local\\Temp)\\') { $why += 'lancé depuis un dossier temporaire' }
        if ($cmd -match '(?i)powershell.*(-enc|-e |frombase64|downloadstring|iex)') { $why += 'commande PowerShell dissimulée' }
        if ($cmd -match '(?i)\b(wscript|cscript|mshta)\b.*\.(vbs|js|hta)') { $why += 'script lancé en arrière-plan' }
        if ($path -and (Test-Path -LiteralPath $path) -and $path -match '(?i)\\AppData\\') {
            $sig = Get-AuthenticodeSignature -LiteralPath $path -ErrorAction SilentlyContinue
            if ($sig -and $sig.Status -ne 'Valid') { $why += 'exécutable non signé dans AppData' }
        }
        $i.Pourquoi = $why
    }
    return $items
}

Register-Task -Id 'av.demarrage' -Stage 3 -ReadOnly -Name 'Programmes lancés au démarrage' `
    -Description 'Liste les programmes lancés automatiquement et signale ceux qui sont suspects (non signés, dans Temp ou AppData).' -Action {
    $items = @(Get-StartupItems)
    $suspects = 0
    foreach ($i in $items) {
        if (@($i.Pourquoi).Count) {
            $suspects++
            Add-Finding -Severity Attention -Title "Démarrage suspect : $($i.Nom)" -Detail "$($i.Origine) — $($i.Commande) ($($i.Pourquoi -join ', '))" `
                -Advice 'Vérifiez ce programme avant de le supprimer.'
        }
    }
    $script:Ctx.Inventory['Programmes au démarrage'] = $items.Count
    "$($items.Count) élément(s) au démarrage, $suspects suspect(s)"
}

Register-Task -Id 'av.extensions' -Stage 3 -ReadOnly -Name 'Extensions des navigateurs' `
    -Description 'Inventaire des extensions Chrome, Edge et Firefox de tous les comptes (à vérifier par le technicien).' -Action {
    $list = New-Object System.Collections.ArrayList
    foreach ($p in Get-UserProfiles) {
        $user = Split-Path $p -Leaf
        foreach ($b in @(@{ N = 'Chrome'; P = 'AppData\Local\Google\Chrome\User Data' }, @{ N = 'Edge'; P = 'AppData\Local\Microsoft\Edge\User Data' })) {
            $root = Join-Path $p $b.P
            if (-not (Test-Path $root)) { continue }
            foreach ($m in Get-ChildItem $root -Recurse -Depth 4 -Filter manifest.json -ErrorAction SilentlyContinue |
                    Where-Object { $_.FullName -match '\\Extensions\\[a-p]{32}\\' }) {
                try {
                    $j = Get-Content $m.FullName -Raw -Encoding UTF8 | ConvertFrom-Json
                    $n = $j.name
                    if ($n -like '__MSG_*') { $n = Split-Path (Split-Path (Split-Path $m.FullName)) -Leaf }
                    [void]$list.Add("$user / $($b.N) : $n")
                } catch { }
            }
        }
        $ffRoot = Join-Path $p 'AppData\Roaming\Mozilla\Firefox\Profiles'
        foreach ($ext in Get-ChildItem $ffRoot -Filter extensions.json -Recurse -Depth 1 -ErrorAction SilentlyContinue) {
            try {
                $j = Get-Content $ext.FullName -Raw -Encoding UTF8 | ConvertFrom-Json
                foreach ($a in $j.addons | Where-Object { $_.type -eq 'extension' -and $_.location -eq 'app-profile' }) {
                    [void]$list.Add("$user / Firefox : $($a.defaultLocale.name)")
                }
            } catch { }
        }
    }
    $uniq = @($list | Sort-Object -Unique)
    if ($uniq.Count) {
        Add-Finding -Severity Info -Title "$($uniq.Count) extension(s) de navigateur installée(s)" -Detail ($uniq -join "`n") `
            -Advice 'Supprimez celles que le client ne reconnaît pas.'
    }
    "$($uniq.Count) extension(s)"
}

Register-Task -Id 'av.reseau' -Stage 3 -ReadOnly -Name 'Fichier hosts et proxy' `
    -Description 'Détecte les redirections du fichier hosts et les proxys imposés par des logiciels malveillants.' -Action {
    $hosts = Join-Path $env:SystemRoot 'System32\drivers\etc\hosts'
    $entries = @(Get-Content $hosts -ErrorAction SilentlyContinue | Where-Object { $_ -match '^\s*[^#\s]' })
    if ($entries.Count) {
        Add-Finding -Severity Attention -Title "Le fichier hosts contient $($entries.Count) redirection(s)." `
            -Detail (($entries | Select-Object -First 15) -join "`n") -Advice 'Vérifiez qu''elles sont voulues (bloqueur de publicité, logiciel métier…).'
    }
    foreach ($h in Get-UserHives) {
        $k = "$h\Software\Microsoft\Windows\CurrentVersion\Internet Settings"
        $ie = Get-ItemProperty $k -ErrorAction SilentlyContinue
        if ($ie -and $ie.PSObject.Properties['ProxyEnable'] -and $ie.ProxyEnable -eq 1) {
            Add-Finding -Severity Attention -Title 'Un proxy est configuré pour un compte.' -Detail "$($ie.ProxyServer)" `
                -Advice 'Normal en entreprise ; suspect sur un PC personnel.'
        }
        if ($ie -and $ie.PSObject.Properties['AutoConfigURL'] -and $ie.AutoConfigURL) {
            Add-Finding -Severity Attention -Title 'Un script de configuration du proxy est défini.' -Detail $ie.AutoConfigURL
        }
    }
    $winhttp = (& netsh.exe winhttp show proxy) -join ' '
    if ($winhttp -notmatch '(?i)(direct|directe|aucun serveur proxy)') {
        Add-Finding -Severity Attention -Title 'Un proxy système (WinHTTP) est configuré.' -Detail $winhttp.Trim()
    }
    'Réseau vérifié'
}

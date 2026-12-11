# Atelys — tableau de bord de l'atelier, préparation de la clé USB, mise à jour automatique

# ============================================================ tableau de bord
function New-Dashboard {
    <# Rassemble tous les rapport.json d'un dossier de rapports dans une page de synthèse. #>
    param([string]$ReportRoot)
    if (-not $ReportRoot) { $ReportRoot = Join-Path $script:Ctx.Root 'rapports' }
    $e = { param($t) ConvertTo-HtmlText $t }
    $items = New-Object System.Collections.ArrayList
    foreach ($f in Get-ChildItem $ReportRoot -Recurse -Filter 'rapport.json' -ErrorAction SilentlyContinue) {
        try {
            $j = Get-Content $f.FullName -Raw -Encoding UTF8 | ConvertFrom-Json
            $j | Add-Member -NotePropertyName Dossier -NotePropertyValue $f.Directory.Name -Force
            [void]$items.Add($j)
        } catch { }
    }
    $rows = @($items | Sort-Object { [datetime]$_.date } -Descending)
    $real = @($rows | Where-Object { -not $_.simulation })
    $month = @($real | Where-Object { [datetime]$_.date -gt (Get-Date).AddDays(-30) })
    $freed = [int64]0
    foreach ($r in $real) { $freed += [int64]$r.espaceLibere }
    $threats = 0
    foreach ($r in $real) { if ($r.compteurs -and $r.compteurs.PSObject.Properties['Menaces']) { $threats += [int]$r.compteurs.Menaces } }
    $durations = @($real | Where-Object { $_.PSObject.Properties['dureeMinutes'] } | ForEach-Object { [int]$_.dureeMinutes })
    $avg = if ($durations.Count) { [Math]::Round(($durations | Measure-Object -Average).Average) } else { 0 }
    # Constats les plus fréquents (les nombres sont neutralisés pour regrouper)
    $top = @($real | ForEach-Object { @($_.constats) } | Where-Object { $_ -and $_.Severity -ne 'Info' } |
        ForEach-Object { ($_.Title -replace '\d+([.,]\d+)?', '#') } | Group-Object | Sort-Object Count -Descending | Select-Object -First 10)

    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append(@"
<!DOCTYPE html><html lang="fr"><head><meta charset="utf-8"><title>Tableau de bord — Atelys</title><style>
body{font-family:"Segoe UI",system-ui,sans-serif;color:#1d2433;background:#f7f8fa;margin:0}main{max-width:1150px;margin:0 auto;padding:28px 24px}
.tiles{display:grid;grid-template-columns:repeat(auto-fit,minmax(170px,1fr));gap:12px;margin:18px 0}
.tile{background:#fff;border:1px solid #e4e7ec;border-radius:10px;padding:14px 16px}.tile b{display:block;font-size:26px}.tile span{color:#667085;font-size:13px}
table{width:100%;border-collapse:collapse;background:#fff;border:1px solid #e4e7ec;font-size:14px}th,td{padding:8px 10px;border-bottom:1px solid #e4e7ec;text-align:left}
th{background:#f2f4f7}.c{color:#b42318;font-weight:600}h2{margin-top:30px}input{padding:8px 10px;width:320px;border:1px solid #d0d5dd;border-radius:6px}
</style></head><body><main><h1>Tableau de bord de l'atelier</h1><div style="color:#667085">Mis à jour le $(Get-Date -Format 'dd/MM/yyyy HH:mm') · $(& $e $ReportRoot)</div>
<section class="tiles">
<div class="tile"><b>$($real.Count)</b><span>révisions au total</span></div>
<div class="tile"><b>$($month.Count)</b><span>ces 30 derniers jours</span></div>
<div class="tile"><b>$(Format-Size $freed)</b><span>d'espace libéré</span></div>
<div class="tile"><b>$threats</b><span>menaces neutralisées</span></div>
<div class="tile"><b>$avg min</b><span>durée moyenne</span></div>
</section>
"@)
    if ($top.Count) {
        [void]$sb.Append('<h2>Problèmes les plus fréquents</h2><table><tr><th>Constat</th><th>Nombre de PC</th></tr>')
        foreach ($t in $top) { [void]$sb.Append("<tr><td>$(& $e $t.Name)</td><td>$($t.Count)</td></tr>") }
        [void]$sb.Append('</table>')
    }
    # ---- parc : dernière révision connue de chaque PC, et échéances à proposer aux clients
    $machines = @($real | Group-Object { if ($_.PSObject.Properties['cle'] -and $_.cle) { $_.cle } else { $_.ordinateur } } |
        ForEach-Object { $_.Group | Sort-Object { [datetime]$_.date } -Descending | Select-Object -First 1 })
    $due = New-Object System.Collections.ArrayList
    foreach ($m in $machines) {
        $snap = if ($m.PSObject.Properties['instantane']) { $m.instantane } else { $null }
        $get = { param($k) if ($snap -and $snap.PSObject.Properties[$k]) { $snap.$k } else { $null } }
        $cli = if ($m.PSObject.Properties['client']) { [string]$m.client } else { '' }
        $add = { param($why) [void]$due.Add([pscustomobject]@{ Client = $cli; PC = $m.ordinateur; Raison = $why; Derniere = ([datetime]$m.date) }) }
        $b = & $get 'Santé batterie (%)'
        if ($null -ne $b -and [double]$b -lt 70) { & $add "Batterie à $b % : remplacement à proposer" }
        $w = & $get 'Usure SSD (%)'
        if ($null -ne $w -and [double]$w -ge 70) { & $add "SSD usé à $w %" }
        $s = & $get 'Jours depuis la dernière sauvegarde'
        if ($null -ne $s -and [double]$s -gt 14) { & $add "Sauvegarde arrêtée depuis $s jours" }
        if (@(@($m.constats) | Where-Object { $_ -and $_.Title -like 'Windows 10 (*' }).Count) { & $add 'Encore sous Windows 10 : passage à Windows 11 ou ESU' }
        if (([datetime]$m.date) -lt (Get-Date).AddMonths(-12)) { & $add 'Plus d''un an sans révision : révision annuelle à proposer' }
    }
    if ($due.Count) {
        [void]$sb.Append('<h2>Échéances à proposer aux clients</h2><table><tr><th>Client</th><th>PC</th><th>À proposer</th><th>Dernière visite</th></tr>')
        foreach ($d in $due | Sort-Object Client, PC) {
            [void]$sb.Append("<tr><td>$(& $e $d.Client)</td><td>$(& $e $d.PC)</td><td>$(& $e $d.Raison)</td><td>$($d.Derniere.ToString('dd/MM/yyyy'))</td></tr>")
        }
        [void]$sb.Append('</table>')
    }
    $clients = @($real | Where-Object { $_.PSObject.Properties['client'] -and $_.client } | Group-Object client | Sort-Object Name)
    if ($clients.Count) {
        [void]$sb.Append('<h2>Clients et parc</h2><table><tr><th>Client</th><th>Ordinateurs</th><th>Interventions</th><th>Dernière</th></tr>')
        foreach ($c in $clients) {
            $pcs = @($c.Group | ForEach-Object { $_.ordinateur } | Sort-Object -Unique) -join ', '
            $last = ($c.Group | ForEach-Object { [datetime]$_.date } | Sort-Object -Descending | Select-Object -First 1).ToString('dd/MM/yyyy')
            [void]$sb.Append("<tr><td>$(& $e $c.Name)</td><td>$(& $e $pcs)</td><td>$($c.Count)</td><td>$last</td></tr>")
        }
        [void]$sb.Append('</table>')
    }

    [void]$sb.Append(@'
<h2>Interventions</h2><p><input id="q" placeholder="Filtrer (client, PC, technicien…)" oninput="f()"></p>
<table id="t"><tr><th>Date</th><th>Client</th><th>PC</th><th>Mode</th><th>Technicien</th><th>Espace libéré</th><th>Critiques</th><th>Rapport</th></tr>
'@)
    foreach ($r in $rows) {
        $crit = @(@($r.constats) | Where-Object { $_ -and $_.Severity -eq 'Critique' }).Count
        $mode = [string]$r.mode
        if ($r.simulation) { $mode += ' (simulation)' }
        $tech = if ($r.PSObject.Properties['technicien']) { $r.technicien } else { '' }
        $cli = if ($r.PSObject.Properties['client']) { $r.client } else { '' }
        $link = "$($r.Dossier)/rapport.html"
        [void]$sb.Append("<tr><td>$(([datetime]$r.date).ToString('dd/MM/yyyy HH:mm'))</td><td>$(& $e $cli)</td><td>$(& $e $r.ordinateur)</td><td>$(& $e $mode)</td><td>$(& $e $tech)</td><td>$(Format-Size ([int64]$r.espaceLibere))</td><td class=`"$(if ($crit) { 'c' })`">$crit</td><td><a href=`"$(& $e $link)`">ouvrir</a></td></tr>")
    }
    [void]$sb.Append(@'
</table><script>function f(){var q=document.getElementById('q').value.toLowerCase();var r=document.querySelectorAll('#t tr');for(var i=1;i<r.length;i++){r[i].style.display=r[i].textContent.toLowerCase().indexOf(q)>-1?'':'none';}}</script>
</main></body></html>
'@)
    New-Item -ItemType Directory -Force -Path $ReportRoot | Out-Null
    $path = Join-Path $ReportRoot 'tableau-de-bord.html'
    [System.IO.File]::WriteAllText($path, $sb.ToString(), (New-Object System.Text.UTF8Encoding $true))
    return $path
}

# ============================================================ clé USB autonome
function Initialize-OfflineKit {
    <# Télécharge à l'avance les outils tiers (KVRT, AdwCleaner…) pour travailler sans Internet. #>
    $script:Ctx.ConsoleOutput = $true
    foreach ($name in $script:Ctx.Config.Outils.PSObject.Properties.Name) {
        $file = Join-Path $script:Ctx.Root "tools\$($script:Ctx.Config.Outils.$name.Fichier)"
        Remove-Item $file -Force -ErrorAction SilentlyContinue      # force une version fraîche
        try {
            if ($script:Ctx.Config.Outils.$name.PSObject.Properties['Archive'] -and $script:Ctx.Config.Outils.$name.Archive) {
                Remove-Item (Join-Path $script:Ctx.Root "tools\$name") -Recurse -Force -ErrorAction SilentlyContinue
                Write-Log "$name prêt : $(Get-ToolArchive $name)" -Level OK
                continue
            }
            $p = Get-Tool $name
            Write-Log "$name prêt : $p ($(Format-Size (Get-Item $p).Length))" -Level OK
        }
        catch { Write-Log "$name : $($_.Exception.Message)" -Level Error }
    }
    Write-Log 'Clé prête. Pensez à relancer cette préparation chaque semaine : les antivirus vieillissent vite.' -Level Info
}

# ============================================================ mise à jour automatique de Atelys
function Get-LocalVersion {
    $f = Join-Path $script:Ctx.Root 'VERSION'
    if (Test-Path $f) { return [version]((Get-Content $f -Raw).Trim()) }
    return [version]'0.0.0'
}

function Invoke-SelfUpdate {
    <# Compare VERSION avec celle du dépôt GitHub de l'atelier et remplace les fichiers si besoin.
       config\profil.json, config\profils, rapports et tools ne sont jamais écrasés. Renvoie $true si mis à jour. #>
    param([switch]$Interactive)
    $cfg = $script:Ctx.Config.MiseAJour
    if (-not $cfg -or -not $cfg.Depot) { return $false }
    $headers = @{ 'User-Agent' = 'Atelys' }
    if ($cfg.Jeton) { $headers['Authorization'] = "token $($cfg.Jeton)" }
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    try {
        $api = "https://api.github.com/repos/$($cfg.Depot)/contents/VERSION?ref=$($cfg.Branche)"
        $h2 = $headers.Clone()
        $h2['Accept'] = 'application/vnd.github.raw'
        $resp = Invoke-WebRequest -Uri $api -Headers $h2 -UseBasicParsing -TimeoutSec 10
        $txt = if ($resp.Content -is [byte[]]) { [System.Text.Encoding]::UTF8.GetString($resp.Content) } else { [string]$resp.Content }
        $remote = [version]($txt.Trim())
    }
    catch { return $false }    # hors ligne ou dépôt inaccessible : on continue avec la version locale
    $local = Get-LocalVersion
    if ($remote -le $local) { return $false }
    if ($Interactive) {
        $k = (Read-Host "   Nouvelle version de Atelys disponible ($local → $remote). Mettre à jour ? (O/N)").Trim().ToUpper()
        if ($k -ne 'O') { return $false }
    }
    $tmp = Join-Path $env:TEMP "atelys-maj-$([guid]::NewGuid().ToString('N'))"
    New-Item -ItemType Directory -Force -Path $tmp | Out-Null
    try {
        $zip = Join-Path $tmp 'maj.zip'
        Invoke-WebRequest -Uri "https://api.github.com/repos/$($cfg.Depot)/zipball/$($cfg.Branche)" -Headers $headers -OutFile $zip -UseBasicParsing -TimeoutSec 120
        Expand-Archive -Path $zip -DestinationPath (Join-Path $tmp 'x') -Force
        $src = Get-ChildItem (Join-Path $tmp 'x') -Directory | Select-Object -First 1
        if (-not $src -or -not (Test-Path (Join-Path $src.FullName 'Atelys.ps1'))) { throw 'Archive inattendue' }
        $keep = @('config\profil.json')
        foreach ($f in Get-ChildItem $src.FullName -Recurse -File) {
            $rel = $f.FullName.Substring($src.FullName.Length + 1)
            if ($rel -like 'rapports\*' -or $rel -like 'tools\*') { continue }
            $dest = Join-Path $script:Ctx.Root $rel
            if ($keep -contains $rel -and (Test-Path $dest)) { continue }
            if ($rel -like 'config\profils\*' -and (Test-Path $dest)) { continue }
            New-Item -ItemType Directory -Force -Path (Split-Path $dest) | Out-Null
            Copy-Item $f.FullName $dest -Force
        }
        Write-Host "   Atelys mise à jour en version $remote." -ForegroundColor Green
        return $true
    }
    catch {
        Write-Host "   Mise à jour impossible : $($_.Exception.Message)" -ForegroundColor Yellow
        return $false
    }
    finally { Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue }
}

# ============================================================ statistiques de l'atelier
function New-WorkshopStats {
    $root = Get-ReportRoot
    $fr = [Globalization.CultureInfo]::GetCultureInfo('fr-FR')
    $e = { param($t) ConvertTo-HtmlText $t }
    $money = { param($v) ('{0:N0} €' -f [double]$v).Replace([char]0x202F, ' ') }
    $parse = { param($t) $n = 0.0; [void][double]::TryParse(([string]$t).Replace(' ', ''), [Globalization.NumberStyles]::Any, $fr, [ref]$n); $n }
    $bars = {
        param($rows, [string]$unit = '')
        if (-not @($rows).Count) { return '<p class="m">Pas encore de données.</p>' }
        $max = [Math]::Max(1, (@($rows) | Measure-Object -Property V -Maximum).Maximum)
        $h = ''
        foreach ($r in $rows) {
            $w = [Math]::Round(100 * $r.V / $max)
            $h += "<div class=`"br`"><span class=`"bl`">$(& $e $r.L)</span><div class=`"bt`"><b style=`"width:$w%`"></b></div><span class=`"bv`">$(& $e $r.T)</span></div>"
        }
        return $h
    }
    # Factures
    $sales = @()
    $j = Join-Path $root 'factures\journal-ventes.csv'
    if (Test-Path $j) { $sales = @(Import-Csv $j -Delimiter ';' -Encoding UTF8 | Where-Object Numero) }
    foreach ($s in $sales) { $s | Add-Member D ([datetime]::ParseExact($s.Date, 'dd/MM/yyyy', $fr)) -Force; $s | Add-Member HTn (& $parse $s.HT) -Force }
    $months = @()
    for ($i = 11; $i -ge 0; $i--) {
        $m = (Get-Date -Day 1).Date.AddMonths(-$i)
        $sum = (@($sales | Where-Object { $_.D.Year -eq $m.Year -and $_.D.Month -eq $m.Month }) | Measure-Object HTn -Sum).Sum
        $months += [pscustomobject]@{ L = $m.ToString('MMM yy', $fr); V = [double]$sum; T = (& $money $sum) }
    }
    $year = @($sales | Where-Object { $_.D -gt (Get-Date).AddYears(-1) })
    $caYear = [double](($year | Measure-Object HTn -Sum).Sum)
    $avg = if ($year.Count) { $caYear / $year.Count } else { 0 }
    # Dossiers : délais, temps passé, CA par heure
    $dos = @(Get-Dossiers)
    $delays = @(); $mins = @(); $perHour = @()
    foreach ($d in $dos) {
        if (-not $d.PSObject.Properties['Chrono']) { $d | Add-Member Chrono @() }
        $ready = @($d.Historique) | Where-Object { $_.Statut -eq 'Prêt' } | Select-Object -First 1
        if ($ready) { $delays += (([datetime]$ready.Date) - [datetime]$d.Date).TotalDays }
        $m = Get-DossierMinutes $d
        if ($m -gt 0) {
            $mins += $m
            if ($d.PSObject.Properties['Facture'] -and $d.Facture) {
                $inv = $sales | Where-Object Numero -eq $d.Facture | Select-Object -First 1
                if ($inv) { $perHour += $inv.HTn / ($m / 60) }
            }
        }
    }
    $avgDelay = if ($delays.Count) { ($delays | Measure-Object -Average).Average } else { $null }
    $avgMin = if ($mins.Count) { ($mins | Measure-Object -Average).Average } else { $null }
    $avgRate = if ($perHour.Count) { ($perHour | Measure-Object -Average).Average } else { $null }
    $open = @($dos | Where-Object { $_.Statut -ne 'Rendu' }).Count
    # Pannes les plus fréquentes (titres sans les chiffres) et modes
    $titles = @{}; $modes = @{}; $nRep = 0
    foreach ($f in Get-ChildItem $root -Recurse -Filter 'rapport.json' -ErrorAction SilentlyContinue) {
        try { $r = Get-Content $f.FullName -Raw -Encoding UTF8 | ConvertFrom-Json } catch { continue }
        if ($r.simulation) { continue }
        $nRep++
        $modes[[string]$r.mode] = 1 + [int]$modes[[string]$r.mode]
        foreach ($c in @($r.constats)) {
            if ($c.Severity -eq 'Info') { continue }
            $k = ([string]$c.Title -replace '\d+([,.]\d+)?', 'N' -replace ' ?:.*$', '').Trim()
            $titles[$k] = 1 + [int]$titles[$k]
        }
    }
    $topIssues = @($titles.GetEnumerator() | Sort-Object Value -Descending | Select-Object -First 10 | ForEach-Object { [pscustomobject]@{ L = $_.Key; V = $_.Value; T = "$($_.Value)" } })
    $modeRows = @($modes.GetEnumerator() | Sort-Object Value -Descending | ForEach-Object { [pscustomobject]@{ L = $_.Key; V = $_.Value; T = "$($_.Value)" } })
    # Efficacité des corrections (mémoire de l'atelier)
    $fixRows = @()
    if (Get-Command Get-FixMemory -ErrorAction SilentlyContinue) {
        $mem = Get-FixMemory
        foreach ($p in $mem.PSObject.Properties) {
            $fx = Get-FixCatalogue | Where-Object Id -eq $p.Name | Select-Object -First 1
            $n = [int]$p.Value.Essais
            if ($n) { $fixRows += [pscustomobject]@{ L = $(if ($fx) { $fx.Nom } else { $p.Name }); V = 100 * [int]$p.Value.Reussites / $n; T = "$($p.Value.Reussites)/$n" } }
        }
        $fixRows = @($fixRows | Sort-Object V -Descending)
    }
    $kpi = {
        param($v, $l)
        "<div class=`"k`"><b>$(& $e $v)</b><span>$(& $e $l)</span></div>"
    }
    $html = @"
<!DOCTYPE html><html lang="fr"><head><meta charset="utf-8"><title>Statistiques de l'atelier</title><style>
body{font-family:"Segoe UI",system-ui,sans-serif;background:#F5F7FA;color:#1D2433;margin:0}.w{max-width:1100px;margin:0 auto;padding:28px}
h1{margin:0 0 4px;font-size:26px}.m{color:#667085}h2{font-size:17px;margin:0 0 12px}
.ks{display:grid;grid-template-columns:repeat(auto-fit,minmax(170px,1fr));gap:12px;margin:20px 0}
.k{background:#fff;border-radius:14px;padding:14px 16px;box-shadow:0 1px 6px rgba(16,24,40,.06)}.k b{display:block;font-size:24px;color:#0C447C}.k span{font-size:13px;color:#667085}
.g{display:grid;grid-template-columns:1fr 1fr;gap:16px}.c{background:#fff;border-radius:14px;padding:18px 20px;box-shadow:0 1px 6px rgba(16,24,40,.06)}
.br{display:flex;align-items:center;gap:10px;margin:7px 0;font-size:13px}.bl{width:42%;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
.bt{flex:1;height:10px;background:#EEF1F5;border-radius:5px;overflow:hidden}.bt b{display:block;height:100%;background:#1D9E75;border-radius:5px}.bv{width:80px;text-align:right;font-weight:600}
@media (max-width:800px){.g{grid-template-columns:1fr}}
</style></head><body><div class="w">
<h1>Statistiques de l'atelier</h1><div class="m">$(& $e ([string]$script:Ctx.Config.Atelier.Nom)) · au $((Get-Date).ToString('d MMMM yyyy', $fr))</div>
<div class="ks">
$(& $kpi (& $money $caYear) 'chiffre d''affaires HT sur 12 mois')
$(& $kpi "$($year.Count)" 'factures sur 12 mois')
$(& $kpi (& $money $avg) 'panier moyen HT')
$(& $kpi $(if ($null -ne $avgRate) { (& $money $avgRate) + ' / h' } else { '—' }) 'chiffre d''affaires par heure travaillée')
$(& $kpi $(if ($null -ne $avgDelay) { '{0:N1} j' -f $avgDelay } else { '—' }) 'délai moyen dépôt → prêt')
$(& $kpi $(if ($null -ne $avgMin) { Format-Minutes $avgMin } else { '—' }) 'temps passé moyen par dossier')
$(& $kpi "$open" 'appareils à l''atelier')
$(& $kpi "$nRep" 'révisions enregistrées')
</div>
<div class="g">
<div class="c"><h2>Chiffre d'affaires HT par mois</h2>$(& $bars $months)</div>
<div class="c"><h2>Problèmes les plus fréquents</h2>$(& $bars $topIssues)</div>
<div class="c"><h2>Corrections : réglé du premier coup</h2>$(& $bars $fixRows)</div>
<div class="c"><h2>Types d'intervention</h2>$(& $bars $modeRows)</div>
</div>
<p class="m" style="margin-top:18px">Le chiffre d'affaires par heure travaillée rapproche les factures du temps chronométré sur les dossiers ; il ne compte que les dossiers chronométrés et facturés.</p>
</div></body></html>
"@
    $out = Join-Path $root 'statistiques.html'
    [System.IO.File]::WriteAllText($out, $html, (New-Object System.Text.UTF8Encoding $true))
    return $out
}

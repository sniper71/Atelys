# Atelys — rapport HTML (à remettre au client ou à archiver) et export JSON

function ConvertTo-HtmlText {
    param($Text)
    if ($null -eq $Text) { return '' }
    return ([System.Net.WebUtility]::HtmlEncode([string]$Text) -replace "`r?`n", '<br>')
}

function New-AtelysReport {
    param([string]$Technician = $env:USERNAME, [string]$Mode = '')
    $c = $script:Ctx
    $e = { param($t) ConvertTo-HtmlText $t }
    $duration = (Get-Date) - $c.StartTime
    $crit = @($c.Findings | Where-Object Severity -eq 'Critique')
    $warn = @($c.Findings | Where-Object Severity -eq 'Attention')
    $info = @($c.Findings | Where-Object Severity -eq 'Info')
    $errors = @($c.Results | Where-Object Status -eq 'Erreur')
    Set-Snapshot 'Points critiques' $crit.Count

    $tiles = [ordered]@{
        'Espace libéré'          = Format-Size $c.BytesFreed
        'Menaces détectées'      = [int]$c.Counters['Menaces']
        'Mises à jour Windows'   = [int]$c.Counters['Mises à jour Windows']
        'Logiciels mis à jour'   = [int]$c.Counters['Logiciels mis à jour']
        'Points critiques'       = $crit.Count
        'Points d''attention'    = $warn.Count
    }
    $shop = $script:Ctx.Config.Atelier
    $logo = ''
    if ($shop -and $shop.Logo) {
        $lp = if ([System.IO.Path]::IsPathRooted($shop.Logo)) { $shop.Logo } else { Join-Path $c.Root $shop.Logo }
        if (Test-Path $lp) {
            $mime = @{ '.png' = 'image/png'; '.jpg' = 'image/jpeg'; '.jpeg' = 'image/jpeg'; '.svg' = 'image/svg+xml'; '.gif' = 'image/gif' }[[System.IO.Path]::GetExtension($lp).ToLower()]
            if ($mime) { $logo = "<img src=`"data:$mime;base64,$([Convert]::ToBase64String([System.IO.File]::ReadAllBytes($lp)))`" alt=`"`" style=`"max-height:56px;max-width:220px;margin-bottom:8px`">" }
        }
    }
    $shopName = if ($shop -and $shop.Nom) { [string]$shop.Nom } else { '' }
    $contact = @()
    if ($shop) { foreach ($k in 'Telephone', 'Email', 'Site') { if ($shop.$k) { $contact += [string]$shop.$k } } }
    $sb = New-Object System.Text.StringBuilder
    $add = { param($s) [void]$sb.Append($s) }

    & $add @"
<!DOCTYPE html>
<html lang="fr"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Atelys — $(& $e $env:COMPUTERNAME)</title>
<style>
:root{--ink:#1d2433;--muted:#667085;--line:#e4e7ec;--bg:#f7f8fa;--ok:#1a7f4b;--warn:#b54708;--crit:#b42318;--accent:#2f5bea}
*{box-sizing:border-box}body{font-family:"Segoe UI",system-ui,sans-serif;color:var(--ink);background:var(--bg);margin:0;line-height:1.45}
main{max-width:1050px;margin:0 auto;padding:32px 24px 64px}
header{display:flex;justify-content:space-between;align-items:flex-end;border-bottom:3px solid var(--ink);padding-bottom:14px;margin-bottom:24px}
h1{font-size:28px;margin:0}h2{font-size:18px;margin:36px 0 12px}.muted{color:var(--muted)}
.badge{display:inline-block;padding:2px 10px;border-radius:999px;font-size:12px;font-weight:600;background:#eef2ff;color:var(--accent)}
.badge.sim{background:#fdf2fa;color:#c11574}
.tiles{display:grid;grid-template-columns:repeat(auto-fit,minmax(150px,1fr));gap:12px}
.tile{background:#fff;border:1px solid var(--line);border-radius:10px;padding:14px 16px}
.tile b{display:block;font-size:26px;font-variant-numeric:tabular-nums}.tile span{font-size:13px;color:var(--muted)}
.tile.crit b{color:var(--crit)}.tile.warn b{color:var(--warn)}
table{width:100%;border-collapse:collapse;background:#fff;border:1px solid var(--line);border-radius:10px;overflow:hidden;font-size:14px}
th,td{text-align:left;padding:9px 12px;border-bottom:1px solid var(--line);vertical-align:top}th{background:#f2f4f7;font-weight:600}
td.num{text-align:right;font-variant-numeric:tabular-nums;white-space:nowrap}
.finding{background:#fff;border:1px solid var(--line);border-left:5px solid var(--muted);border-radius:8px;padding:10px 14px;margin-bottom:8px}
.finding.Critique{border-left-color:var(--crit)}.finding.Attention{border-left-color:var(--warn)}
.finding .t{font-weight:600}.finding .d{font-size:13px;color:var(--muted);margin-top:4px;white-space:normal}.finding .a{font-size:13px;margin-top:4px}
.st{font-weight:600;white-space:nowrap}.st.OK{color:var(--ok)}.st.Erreur{color:var(--crit)}.st.Avertissement{color:var(--warn)}.st.Ignoré,.st.Simulé{color:var(--muted)}
footer{margin-top:40px;font-size:12px;color:var(--muted)}
@media print{body{background:#fff}main{padding:0}.tile,.finding,table{break-inside:avoid}}
</style></head><body><main>
<header><div>$logo<h1>Rapport de révision</h1>
<div class="muted">$(if ($c.Client) { "Client : $(& $e $c.Client) · " })$(& $e $c.Inventory['Modèle']) · $(& $e $env:COMPUTERNAME)</div></div>
<div style="text-align:right"><div>$(Get-Date -Format 'dd/MM/yyyy HH:mm')</div>
<div class="muted">Durée : $([int]$duration.TotalMinutes) min · Technicien : $(& $e $Technician)</div>
<div><span class="badge">$(& $e (Get-ModeLabel $Mode))</span>$(if ($c.DryRun) { ' <span class="badge sim">Simulation — rien n''a été modifié</span>' })</div></div></header>
"@
    if ($c.RebootPending) {
        & $add '<div class="finding Attention"><div class="t">Un redémarrage est nécessaire pour terminer l''intervention.</div></div>'
    }
    & $add '<section class="tiles">'
    foreach ($k in $tiles.Keys) {
        $cls = if ($k -eq 'Points critiques' -and $tiles[$k] -gt 0) { 'crit' } elseif ($k -eq 'Points d''attention' -and $tiles[$k] -gt 0) { 'warn' } else { '' }
        & $add "<div class=`"tile $cls`"><b>$(& $e $tiles[$k])</b><span>$(& $e $k)</span></div>"
    }
    & $add '</section>'

    $links = @()
    foreach ($l in @(@('rapport-client.html', 'Compte rendu pour le client'), @('devis.html', 'Proposition de devis'),
                     @('fiche-revente.html', 'Fiche pour l''acheteur'), @('attestation-preparation.html', 'Attestation de préparation'))) {
        if (Test-Path (Join-Path $c.ReportDir $l[0])) { $links += "<a href=`"$($l[0])`">$(& $e $l[1])</a>" }
    }
    if ($links.Count) { & $add "<p style=`"margin-top:16px`">Documents : $($links -join ' · ')</p>" }

    $prev = Get-PreviousSnapshot
    if ($prev) {
        $better = @('Santé batterie (%)', 'Espace libre (Go)', 'Vitesse disque (Mo/s)', 'Score processeur', 'Score mémoire', 'Score disque', 'Score graphique')
        $rows = @()
        foreach ($k in @($c.Snapshot.Keys)) {
            if (-not $prev.Snapshot.PSObject.Properties[$k]) { continue }
            $old = $prev.Snapshot.$k
            $new = $c.Snapshot[$k]
            if ($null -eq $old -or $null -eq $new) { continue }
            $arrow = '='
            $col = 'var(--muted)'
            if ([double]$new -ne [double]$old) {
                $up = [double]$new -gt [double]$old
                $good = -not $up
                if ($better -contains $k) { $good = $up }
                $arrow = '▼'
                if ($up) { $arrow = '▲' }
                $col = 'var(--crit)'
                if ($good) { $col = 'var(--ok)' }
            }
            $rows += "<tr><td>$(& $e $k)</td><td class=`"num`">$(& $e $old)</td><td class=`"num`">$(& $e $new)</td><td style=`"color:$col;font-weight:700`">$arrow</td></tr>"
        }
        if ($rows.Count) {
            $when = ([datetime]$prev.Date).ToString('dd/MM/yyyy')
            & $add "<h2>Évolution depuis la révision du $when</h2><table><tr><th>Mesure</th><th>Précédente</th><th>Aujourd'hui</th><th></th></tr>"
            & $add ($rows -join '')
            & $add '</table>'
        }
    }

    if ($c.Metrics.Count) {
        & $add '<h2>Avant / après</h2><table><tr><th>Mesure</th><th>Avant</th><th>Après</th></tr>'
        foreach ($m in $c.Metrics.Keys | Sort-Object) {
            $fmt = { param($v) if ($null -eq $v) { '—' } elseif ($m -like 'Espace*') { Format-Size $v } else { $v } }
            & $add "<tr><td>$(& $e $m)</td><td class=`"num`">$(& $e (& $fmt $c.Metrics[$m]['Avant']))</td><td class=`"num`">$(& $e (& $fmt $c.Metrics[$m]['Après']))</td></tr>"
        }
        & $add '</table>'
    }

    & $add '<h2>Points à signaler</h2>'
    if (-not ($crit.Count + $warn.Count + $info.Count)) { & $add '<p class="muted">Rien à signaler.</p>' }
    foreach ($f in @($crit) + @($warn) + @($info)) {
        & $add "<div class=`"finding $($f.Severity)`"><div class=`"t`">$(& $e $f.Title) <span class=`"muted`" style=`"font-weight:400`">· $(& $e $f.Category)</span></div>"
        if ($f.Detail) { & $add "<div class=`"d`">$(& $e $f.Detail)</div>" }
        if ($f.Advice) { & $add "<div class=`"a`">→ $(& $e $f.Advice)</div>" }
        & $add '</div>'
    }

    & $add '<h2>Détail de l''intervention</h2><table><tr><th>Étape</th><th>Tâche</th><th>Résultat</th><th>Détail</th><th>Durée</th></tr>'
    foreach ($r in $c.Results) {
        & $add "<tr><td>$(& $e $r.Stage)</td><td>$(& $e $r.Name)</td><td class=`"st $($r.Status)`">$(& $e $r.Status)</td><td>$(& $e $r.Summary)</td><td class=`"num`">$([int]$r.Seconds) s</td></tr>"
    }
    & $add '</table>'

    $notes = Get-NotesPath
    if (Test-Path $notes) {
        & $add '<h2>Notes du technicien sur ce PC</h2><div class="finding">'
        & $add ((Get-Content $notes -Encoding UTF8 | ForEach-Object { & $e $_ }) -join '<br>')
        & $add '</div>'
    }

    if ($c.Inventory.Count) {
        & $add '<h2>Fiche du PC</h2><table>'
        foreach ($k in $c.Inventory.Keys) { & $add "<tr><th style=`"width:28%`">$(& $e $k)</th><td>$(& $e $c.Inventory[$k])</td></tr>" }
        & $add '</table>'
    }
    if ($shop -and $shop.MessageClient) { & $add "<p style=`"margin-top:32px`">$(& $e $shop.MessageClient)</p>" }
    $sig = if ($shopName) { "$(& $e $shopName)$(if ($contact) { ' · ' + (& $e ($contact -join ' · ')) })" } else { 'Généré par Atelys' }
    & $add "<footer>$sig<br>$($errors.Count) tâche(s) en erreur — détails dans journal.txt.</footer></main></body></html>"

    $html = Join-Path $c.ReportDir 'rapport.html'
    [System.IO.File]::WriteAllText($html, $sb.ToString(), (New-Object System.Text.UTF8Encoding $true))
    $json = [ordered]@{
        ordinateur = $env:COMPUTERNAME; cle = (Get-MachineKey); technicien = $Technician; profil = $c.ProfileName
        dureeMinutes = [int]$duration.TotalMinutes; temperatureMax = $c.Temperature; instantane = $c.Snapshot
        client = $c.Client; date = (Get-Date).ToString('o'); mode = $Mode; simulation = $c.DryRun
        espaceLibere = $c.BytesFreed; redemarrageNecessaire = $c.RebootPending; compteurs = $c.Counters
        inventaire = $c.Inventory; mesures = $c.Metrics; constats = @($c.Findings); taches = @($c.Results)
    }
    $json | ConvertTo-Json -Depth 6 | Set-Content -Path (Join-Path $c.ReportDir 'rapport.json') -Encoding UTF8
    return $html
}

function Send-AtelysNotification {
    <# Envoie un résumé vers un webhook (Teams, Slack, Discord…) si le profil en définit un. #>
    param([string]$ReportPath)
    $url = [string]$script:Ctx.Config.Notification.Webhook
    if (-not $url) { return }
    $c = $script:Ctx
    $crit = @($c.Findings | Where-Object Severity -eq 'Critique').Count
    $err = @($c.Results | Where-Object Status -eq 'Erreur').Count
    $who = if ($c.Client) { " ($($c.Client))" } else { '' }
    $text = "Atelys : révision terminée sur $env:COMPUTERNAME$who — mode $(Get-ModeLabel $c.Mode)" +
        "`nEspace libéré : $(Format-Size $c.BytesFreed) · menaces : $([int]$c.Counters['Menaces']) · points critiques : $crit · tâches en erreur : $err" +
        $(if ($c.RebootPending) { "`nRedémarrage nécessaire." } else { '' }) + "`nRapport : $ReportPath"
    $body = @{ text = $text; content = $text } | ConvertTo-Json -Compress
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        Invoke-RestMethod -Uri $url -Method Post -Body ([System.Text.Encoding]::UTF8.GetBytes($body)) -ContentType 'application/json; charset=utf-8' | Out-Null
        Write-Log 'Notification envoyée.' -Level Detail
    }
    catch { Write-Log "Notification impossible : $($_.Exception.Message)" -Level Warn }
}

# ============================================================ historique par PC
function Get-HistoryPath {
    return (Join-Path (Get-ReportRoot) "historique\$(Get-MachineKey).json")
}

function Get-NotesPath {
    return (Join-Path (Get-ReportRoot) "historique\$(Get-MachineKey)-notes.txt")
}

function Get-PreviousSnapshot {
    $p = Get-HistoryPath
    if (-not (Test-Path $p)) { return $null }
    try { $h = @(Get-Content $p -Raw -Encoding UTF8 | ConvertFrom-Json) } catch { return $null }
    $mine = $script:Ctx.SessionId
    return ($h | Where-Object { $_.Session -ne $mine } | Select-Object -Last 1)
}

function Save-History {
    if ($script:Ctx.DryRun) { return }
    $p = Get-HistoryPath
    New-Item -ItemType Directory -Force -Path (Split-Path $p) | Out-Null
    $h = @()
    if (Test-Path $p) { try { $h = @(Get-Content $p -Raw -Encoding UTF8 | ConvertFrom-Json) } catch { } }
    $h = @($h | Where-Object { $_.Session -ne $script:Ctx.SessionId })
    $h += [pscustomobject]@{
        Session = $script:Ctx.SessionId; Date = (Get-Date).ToString('o'); Mode = $script:Ctx.Mode
        Technicien = $script:Ctx.Technician; Client = $script:Ctx.Client; Ordinateur = $env:COMPUTERNAME
        Snapshot = $script:Ctx.Snapshot
    }
    $h = @($h | Select-Object -Last 50)
    ConvertTo-Json -InputObject $h -Depth 5 | Set-Content -Path $p -Encoding UTF8
}

# ============================================================ compte rendu pour le client
function New-ClientReport {
    $c = $script:Ctx
    $e = { param($t) ConvertTo-HtmlText $t }
    $crit = @($c.Findings | Where-Object Severity -eq 'Critique')
    $warn = @($c.Findings | Where-Object Severity -eq 'Attention')
    $state = @('#1a7f4b', 'Votre ordinateur est en bonne santé')
    if ($crit.Count) { $state = @('#b42318', 'Votre ordinateur a besoin d''une intervention') }
    elseif ($warn.Count) { $state = @('#b54708', 'Votre ordinateur fonctionne, avec quelques points à surveiller') }
    $done = @()
    if ($c.BytesFreed -gt 50MB) { $done += "Nettoyage : $(Format-Size $c.BytesFreed) d'espace récupéré." }
    $ok = { param($id) @($c.Results | Where-Object { $_.Id -eq $id -and ($_.Status -eq 'OK' -or $_.Status -eq 'Avertissement') }).Count -gt 0 }
    if (& $ok 'av.defender') {
        $n = [int]$c.Counters['Menaces']
        if ($n) { $done += "Sécurité : $n menace(s) trouvée(s) et neutralisée(s)." } else { $done += 'Sécurité : analyse antivirus, aucune menace.' }
    }
    $wu = [int]$c.Counters['Mises à jour Windows']
    $sw = [int]$c.Counters['Logiciels mis à jour']
    if ($wu -or $sw) { $done += "Mises à jour : $wu pour Windows, $sw pour vos logiciels." }
    if ((& $ok 'debloat.applis') -or (& $ok 'debloat.publicites')) { $done += 'Publicités et logiciels inutiles retirés.' }
    if ((& $ok 'repair.sfc') -or (& $ok 'repair.dism')) { $done += 'Fichiers de Windows vérifiés et réparés si nécessaire.' }
    if (& $ok 'prep.restauration') { $done += 'Point de restauration créé avant l''intervention.' }
    $inst = [int]$c.Counters['Logiciels installés']
    if ($inst) { $done += "$inst logiciel(s) installé(s)." }
    if (-not $done) { $done += 'Vérification complète de l''ordinateur.' }
    # Seuls les constats rédigés pour le client apparaissent : jamais les conseils destinés au technicien
    $hasClient = { param($f) $f.PSObject.Properties['PourClient'] -and $f.PourClient }
    $order = @{ Critique = 0; Attention = 1; Info = 2 }
    $points = @($c.Findings | Where-Object { & $hasClient $_ } | Sort-Object { $order[[string]$_.Severity] } |
        Group-Object PourClient | ForEach-Object { $_.Group[0] } | Select-Object -First 4)
    $others = @(@($crit) + @($warn) | Where-Object { -not (& $hasClient $_) }).Count
    $shop = $c.Config.Atelier
    $tips = @(@($shop.Conseils) | Where-Object { $_ } | Select-Object -First 3)
    $who = ''
    if ($c.Client) { $who = "<div>Pour $(& $e $c.Client)</div>" }
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append(@"
<!DOCTYPE html><html lang="fr"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>Compte rendu d'intervention</title><style>
body{font-family:"Segoe UI",system-ui,sans-serif;color:#1d2433;max-width:720px;margin:0 auto;padding:32px 20px;font-size:17px;line-height:1.55}
.state{border-radius:14px;padding:22px 24px;color:#fff;font-size:22px;font-weight:700;margin:20px 0}
h2{font-size:19px;margin-top:30px}li{margin:6px 0}.muted{color:#667085;font-size:14px}
</style></head><body>
<div class="muted">$(& $e ([string]$shop.Nom)) · $(Get-Date -Format 'dd/MM/yyyy')</div>
<h1 style="margin:6px 0 0">Compte rendu d'intervention</h1>
$who
<div class="state" style="background:$($state[0])">$(& $e $state[1])</div>
<h2>Ce que nous avons fait</h2><ul>
"@)
    foreach ($d in $done) { [void]$sb.Append("<li>$(& $e $d)</li>") }
    [void]$sb.Append('</ul>')
    if ($points.Count) {
        [void]$sb.Append('<h2>À savoir</h2><ul>')
        foreach ($p in $points) { [void]$sb.Append("<li>$(& $e $p.PourClient)</li>") }
        [void]$sb.Append('</ul>')
    }
    if ($others -gt 0) {
        [void]$sb.Append("<p>Votre technicien vous expliquera $others autre(s) point(s) technique(s) relevé(s) pendant l'intervention.</p>")
    }
    if ($c.RebootPending) { [void]$sb.Append('<p><b>Pensez à redémarrer votre ordinateur pour terminer les mises à jour.</b></p>') }
    if ($tips.Count) {
        [void]$sb.Append('<h2>Nos conseils</h2><ul>')
        foreach ($t in $tips) { [void]$sb.Append("<li>$(& $e $t)</li>") }
        [void]$sb.Append('</ul>')
    }
    $contact = @(@('Telephone', 'Email', 'Site') | ForEach-Object { [string]$shop.$_ } | Where-Object { $_ })
    [void]$sb.Append("<p class=`"muted`" style=`"margin-top:36px`">$(& $e ([string]$shop.Nom)) $(& $e ($contact -join ' · '))</p></body></html>")
    $path = Join-Path $c.ReportDir 'rapport-client.html'
    [System.IO.File]::WriteAllText($path, $sb.ToString(), (New-Object System.Text.UTF8Encoding $true))
    return $path
}

# ============================================================ devis
function New-Quote {
    $c = $script:Ctx
    $cfg = $c.Config.Devis
    if (-not $cfg -or -not $cfg.Actif) { return $null }
    $e = { param($t) ConvertTo-HtmlText $t }
    $lines = New-Object System.Collections.ArrayList
    $base = $cfg.Prestations.PSObject.Properties[$c.Mode]
    if ($base -and [double]$base.Value -gt 0) {
        [void]$lines.Add([pscustomobject]@{ Libelle = "$(if ($c.Mode -eq 'MiseEnService') { 'Mise en service de l''ordinateur' } else { "Révision de l'ordinateur (formule $($c.Mode))" })"; Prix = [double]$base.Value; Raison = 'Intervention réalisée' })
    }
    $titles = @($c.Findings | Where-Object { $_.Severity -ne 'Info' } | ForEach-Object { $_.Title })
    foreach ($r in @($cfg.Regles)) {
        $hit = $titles | Where-Object { $_ -match $r.Motif } | Select-Object -First 1
        if ($hit) { [void]$lines.Add([pscustomobject]@{ Libelle = $r.Ligne; Prix = [double]$r.Prix; Raison = $hit }) }
    }
    if ($lines.Count -eq 0) { return $null }
    $cur = [string]$cfg.Devise
    $ht = ($lines | Measure-Object -Property Prix -Sum).Sum
    $tva = [Math]::Round($ht * [double]$cfg.TVA / 100, 2)
    $fmt = { param($v) ('{0:N2} {1}' -f $v, $cur) }
    $rows = ($lines | ForEach-Object { "<tr><td>$(& $e $_.Libelle)<div class=`"r`">$(& $e $_.Raison)</div></td><td class=`"n`">$(& $fmt $_.Prix)</td></tr>" }) -join "`n"
    $shop = $c.Config.Atelier
    $who = ''
    if ($c.Client) { $who = "Client : $(& $e $c.Client) · " }
    $html = @"
<!DOCTYPE html><html lang="fr"><head><meta charset="utf-8"><title>Proposition de devis</title><style>
body{font-family:"Segoe UI",system-ui,sans-serif;color:#1d2433;max-width:760px;margin:40px auto;padding:0 20px}
table{width:100%;border-collapse:collapse;margin-top:20px}td,th{padding:10px;border-bottom:1px solid #e4e7ec;text-align:left;vertical-align:top}
.n{text-align:right;white-space:nowrap;font-variant-numeric:tabular-nums}.r{font-size:12px;color:#667085;margin-top:2px}
tfoot td{font-weight:700;border:none}.muted{color:#667085;font-size:13px}</style></head><body>
<div class="muted">$(& $e ([string]$shop.Nom)) · $(& $e ([string]$shop.Telephone)) · $(Get-Date -Format 'dd/MM/yyyy')</div>
<h1>Proposition de devis</h1>
<div>$who Ordinateur : $(& $e $c.Inventory['Modèle']) ($(& $e $env:COMPUTERNAME))</div>
<table><tr><th>Prestation</th><th class="n">Prix HT</th></tr>
$rows
<tfoot><tr><td class="n">Total HT</td><td class="n">$(& $fmt $ht)</td></tr>
<tr><td class="n">TVA $($cfg.TVA) %</td><td class="n">$(& $fmt $tva)</td></tr>
<tr><td class="n">Total TTC</td><td class="n">$(& $fmt ($ht + $tva))</td></tr></tfoot></table>
<p class="muted">Proposition établie automatiquement à partir du diagnostic : à valider avec votre technicien. Prix indicatifs, pièces selon disponibilité.</p>
</body></html>
"@
    $path = Join-Path $c.ReportDir 'devis.html'
    [System.IO.File]::WriteAllText($path, $html, (New-Object System.Text.UTF8Encoding $true))
    [ordered]@{
        Date = (Get-Date).ToString('o'); Client = $c.Client; Ordinateur = $env:COMPUTERNAME; Modele = $c.Inventory['Modèle']
        Lignes = @($lines | ForEach-Object { [ordered]@{ Libelle = $_.Libelle; Prix = $_.Prix } }); TVA = [double]$cfg.TVA
    } | ConvertTo-Json -Depth 4 | Set-Content -Path (Join-Path $c.ReportDir 'devis.json') -Encoding UTF8
    return $path
}

# ============================================================ envoi au client
function Send-ClientEmail {
    param([string[]]$Attachments)
    $c = $script:Ctx
    $to = $c.EmailClient
    $cfg = $c.Config.Email
    if (-not $to -or -not $cfg -or -not $cfg.Serveur -or $c.DryRun) { return }
    try {
        $msg = New-Object System.Net.Mail.MailMessage
        $msg.From = New-Object System.Net.Mail.MailAddress ([string]$cfg.Expediteur), ([string]$c.Config.Atelier.Nom)
        $msg.To.Add($to)
        $msg.Subject = [string]$cfg.Objet
        $msg.BodyEncoding = [System.Text.Encoding]::UTF8
        $msg.SubjectEncoding = [System.Text.Encoding]::UTF8
        $greet = 'Bonjour,'
        if ($c.Client) { $greet = "Bonjour $($c.Client)," }
        $msg.Body = "$greet`r`n`r`nVous trouverez ci-joint le compte rendu de l'intervention réalisée sur votre ordinateur le $(Get-Date -Format 'dd/MM/yyyy').`r`n`r`nCordialement,`r`n$($c.Config.Atelier.Nom)`r`n$($c.Config.Atelier.Telephone)"
        foreach ($a in $Attachments) { if ($a -and (Test-Path $a)) { $msg.Attachments.Add((New-Object System.Net.Mail.Attachment $a)) } }
        $smtp = New-Object System.Net.Mail.SmtpClient ([string]$cfg.Serveur), ([int]$cfg.Port)
        $smtp.EnableSsl = [bool]$cfg.Ssl
        if ($cfg.Utilisateur) { $smtp.Credentials = New-Object System.Net.NetworkCredential ([string]$cfg.Utilisateur), ([string]$cfg.MotDePasse) }
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $smtp.Send($msg)
        $msg.Dispose()
        Write-Log "Compte rendu envoyé à $to." -Level OK
    }
    catch { Write-Log "Envoi de l'e-mail impossible : $($_.Exception.Message)" -Level Warn }
}

function Send-Mail {
    <# Envoi SMTP générique avec les réglages Email du profil. #>
    param([string]$To, [string]$Subject, [string]$Body, [string[]]$Attachments)
    $cfg = $script:Ctx.Config.Email
    if (-not $To -or -not $cfg -or -not $cfg.Serveur) { return $false }
    $msg = New-Object System.Net.Mail.MailMessage
    $msg.From = New-Object System.Net.Mail.MailAddress ([string]$cfg.Expediteur), ([string]$script:Ctx.Config.Atelier.Nom)
    $msg.To.Add($To)
    $msg.Subject = $Subject
    $msg.Body = $Body
    $msg.BodyEncoding = [System.Text.Encoding]::UTF8
    $msg.SubjectEncoding = [System.Text.Encoding]::UTF8
    foreach ($a in $Attachments) { if ($a -and (Test-Path $a)) { $msg.Attachments.Add((New-Object System.Net.Mail.Attachment $a)) } }
    $smtp = New-Object System.Net.Mail.SmtpClient ([string]$cfg.Serveur), ([int]$cfg.Port)
    $smtp.EnableSsl = [bool]$cfg.Ssl
    if ($cfg.Utilisateur) { $smtp.Credentials = New-Object System.Net.NetworkCredential ([string]$cfg.Utilisateur), ([string]$cfg.MotDePasse) }
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    try { $smtp.Send($msg); return $true }
    finally { $msg.Dispose() }
}

function Send-MaintenanceAlert {
    <# Fin d'un audit de maintenance préventive : prévient l'atelier s'il y a quelque chose à signaler. #>
    param([string]$ReportPath)
    $c = $script:Ctx
    $m = $c.Config.Maintenance
    $issues = @($c.Findings | Where-Object { $_.Severity -ne 'Info' })
    if ($m.SeulementSiProbleme -and -not $issues.Count) { Write-Log 'Maintenance : rien à signaler, pas d''alerte envoyée.' -Level Detail; return }
    Send-AtelysNotification -ReportPath $ReportPath
    if ($m.EnvoyerParEmail -and $m.EmailAtelier) {
        $who = if ($c.Client) { $c.Client } else { $env:COMPUTERNAME }
        $lines = $issues | Select-Object -First 15 | ForEach-Object { "- [$($_.Severity)] $($_.Title)" }
        $body = "Audit de maintenance de $env:COMPUTERNAME ($who) du $(Get-Date -Format 'dd/MM/yyyy') :`r`n`r`n" + ($lines -join "`r`n") + "`r`n`r`nRapport complet en pièce jointe."
        try {
            [void](Send-Mail -To ([string]$m.EmailAtelier) -Subject "Maintenance $who : $($issues.Count) point(s) à voir" -Body $body -Attachments @($ReportPath))
            Write-Log 'Alerte de maintenance envoyée à l''atelier.' -Level OK
        }
        catch { Write-Log "Envoi de l'alerte impossible : $($_.Exception.Message)" -Level Warn }
    }
}

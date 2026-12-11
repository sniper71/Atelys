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
    if (Get-Command Get-FixProposals -ErrorAction SilentlyContinue) { & $add (Get-FixReportHtml @(Get-FixProposals)) }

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
$script:ReportIcons = @{
    check    = '<path d="M5 12.5l4.5 4.5L19 7.5"/>'
    alert    = '<path d="M12 7v6"/><path d="M12 17h.01"/>'
    info     = '<path d="M12 11v6"/><path d="M12 7h.01"/>'
    tool     = '<path d="M14.7 6.3a1 1 0 0 0 0 1.4l1.6 1.6a1 1 0 0 0 1.4 0l3.77-3.77a6 6 0 0 1-7.94 7.94l-6.91 6.91a2.12 2.12 0 0 1-3-3l6.91-6.91a6 6 0 0 1 7.94-7.94l-3.76 3.76z"/>'
    shield   = '<path d="M12 22s8-4 8-10V5l-8-3-8 3v7c0 6 8 10 8 10z"/>'
    disk     = '<path d="M22 12H2"/><path d="M5.45 5.11L2 12v6a2 2 0 0 0 2 2h16a2 2 0 0 0 2-2v-6l-3.45-6.89A2 2 0 0 0 16.76 4H7.24a2 2 0 0 0-1.79 1.11z"/><path d="M6 16h.01"/><path d="M10 16h.01"/>'
    battery  = '<rect x="1" y="6" width="18" height="12" rx="2"/><path d="M23 13v-2"/>'
    monitor  = '<rect x="2" y="3" width="20" height="14" rx="2"/><path d="M8 21h8"/><path d="M12 17v4"/>'
    activity = '<polyline points="22 12 18 12 15 21 9 3 6 12 2 12"/>'
    clock    = '<circle cx="12" cy="12" r="10"/><polyline points="12 6 12 12 16 14"/>'
    save     = '<path d="M19 21H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h11l5 5v11a2 2 0 0 1-2 2z"/><polyline points="17 21 17 13 7 13 7 21"/><polyline points="7 3 7 8 15 8"/>'
    pie      = '<path d="M21.21 15.89A10 10 0 1 1 8 2.83"/><path d="M22 12A10 10 0 0 0 12 2v10z"/>'
}

function Get-ReportSvg {
    param([string]$Name, [string]$Color = '#fff', [int]$Size = 16, [double]$Stroke = 2.2)
    $sw = $Stroke.ToString([Globalization.CultureInfo]::InvariantCulture)
    return "<svg width=`"$Size`" height=`"$Size`" viewBox=`"0 0 24 24`" fill=`"none`" stroke=`"$Color`" stroke-width=`"$sw`" stroke-linecap=`"round`" stroke-linejoin=`"round`">$($script:ReportIcons[$Name])</svg>"
}

# Ce que le client lit pour chaque tâche réalisée : groupe et phrase simple
$script:ClientPhrases = [ordered]@{
    'prep.inventaire' = @('Diagnostic', 'Inventaire complet de votre ordinateur')
    'prep.disques' = @('Diagnostic', 'Contrôle de l''état de santé des disques')
    'prep.batterie' = @('Diagnostic', 'Mesure de l''usure de la batterie')
    'prep.evenements' = @('Diagnostic', 'Analyse des pannes et erreurs des 30 derniers jours')
    'prep.reseau' = @('Diagnostic', 'Test de la connexion Internet')
    'diag.peripheriques' = @('Diagnostic', 'Vérification des pilotes de vos périphériques')
    'diag.memoire' = @('Diagnostic', 'Test de la mémoire vive')
    'diag.vitesse' = @('Diagnostic', 'Mesure des performances du disque')
    'diag.banc' = @('Diagnostic', 'Mesure des performances de l''ordinateur')
    'prep.sauvegarde' = @('Sécurité', 'Copie de sécurité de vos documents avant l''intervention')
    'prep.restauration' = @('Sécurité', 'Point de restauration créé avant l''intervention')
    'clean.temp' = @('Nettoyage', 'Fichiers temporaires et caches inutiles supprimés')
    'clean.navigateurs' = @('Nettoyage', 'Fichiers temporaires et caches inutiles supprimés')
    'clean.windowsupdate' = @('Nettoyage', 'Fichiers temporaires et caches inutiles supprimés')
    'clean.journaux' = @('Nettoyage', 'Fichiers temporaires et caches inutiles supprimés')
    'clean.composants' = @('Nettoyage', 'Anciens fichiers de mises à jour supprimés')
    'clean.windows' = @('Nettoyage', 'Anciens fichiers de mises à jour supprimés')
    'debloat.applis' = @('Nettoyage', 'Applications publicitaires et logiciels d''essai retirés')
    'debloat.programmes' = @('Nettoyage', 'Applications publicitaires et logiciels d''essai retirés')
    'debloat.publicites' = @('Nettoyage', 'Publicités et suggestions de Windows désactivées')
    'av.defender' = @('Sécurité', 'Analyse antivirus')
    'av.pua' = @('Sécurité', 'Blocage des logiciels indésirables activé')
    'av.adwcleaner' = @('Sécurité', 'Recherche et suppression des logiciels publicitaires')
    'av.kvrt' = @('Sécurité', 'Seconde analyse antivirus (Kaspersky)')
    'av.demarrage' = @('Sécurité', 'Contrôle des programmes lancés au démarrage')
    'sec.protection' = @('Sécurité', 'Contrôle de l''antivirus, du pare-feu et des comptes')
    'sec.corriger' = @('Sécurité', 'Protections de Windows vérifiées et réactivées si besoin')
    'sec.accesdistance' = @('Sécurité', 'Recherche de logiciels de prise de contrôle à distance')
    'sec.sauvegarde' = @('Sécurité', 'Contrôle de votre sauvegarde')
    'repair.dism' = @('Réparation', 'Fichiers de Windows vérifiés et réparés si nécessaire')
    'repair.sfc' = @('Réparation', 'Fichiers de Windows vérifiés et réparés si nécessaire')
    'repair.disque' = @('Réparation', 'Vérification du système de fichiers du disque')
    'repair.windowsupdate' = @('Réparation', 'Windows Update réparé')
    'repair.reseau' = @('Réparation', 'Connexion et horloge de l''ordinateur vérifiées')
    'update.windows' = @('Mises à jour', 'Windows mis à jour')
    'update.logiciels' = @('Mises à jour', 'Vos logiciels mis à jour')
    'update.store' = @('Mises à jour', 'Applications du Microsoft Store mises à jour')
    'update.office' = @('Mises à jour', 'Microsoft Office mis à jour')
    'install.pack' = @('Mises à jour', 'Logiciels installés')
    'opt.disques' = @('Optimisation', 'Disque optimisé')
    'opt.stockage' = @('Optimisation', 'Nettoyage automatique de Windows activé')
    'mes.compte' = @('Mise en service', 'Votre compte utilisateur créé')
    'mes.confidentialite' = @('Mise en service', 'Réglages de confidentialité appliqués')
    'mes.confort' = @('Mise en service', 'Réglages de confort appliqués')
    'mes.protection' = @('Mise en service', 'Points de restauration activés')
    'revente.fiche' = @('Revente', 'Fiche technique pour l''acheteur établie')
    'revente.reinitialisation' = @('Revente', 'Réinitialisation avec effacement des données lancée')
}

function New-ClientReport {
    $c = $script:Ctx
    $e = { param($t) ConvertTo-HtmlText (L ([string]$t)) }     # tout texte affiché passe par la traduction
    $fr = Get-LanguageCulture
    $shop = $c.Config.Atelier
    $ent = $c.Config.Entreprise
    $snap = $c.Snapshot
    $sv = { param($k) if ($snap -and $snap.Contains($k)) { $snap[$k] } else { $null } }
    $titles = @($c.Findings | ForEach-Object { [string]$_.Title })
    $has = { param($rx) @($titles | Where-Object { $_ -match $rx }).Count -gt 0 }
    $okIds = @($c.Results | Where-Object { $_.Status -eq 'OK' -or $_.Status -eq 'Avertissement' } | ForEach-Object { $_.Id })
    $ran = { param($id) $okIds -contains $id }
    $cnt = { param($k) [int]$c.Counters[$k] }

    # ---- recommandations visibles par le client
    $order = @{ Critique = 0; Attention = 1; Info = 2 }
    $clientF = @($c.Findings | Where-Object { $_.PSObject.Properties['PourClient'] -and $_.PourClient } |
        Sort-Object { $order[[string]$_.Severity] } | Group-Object PourClient | ForEach-Object { $_.Group[0] })
    $recos = @($clientF | Select-Object -First 5)
    $others = @($c.Findings | Where-Object { $_.Severity -ne 'Info' -and -not ($_.PSObject.Properties['PourClient'] -and $_.PourClient) }).Count
    $nAttention = @($recos | Where-Object { $_.Severity -ne 'Info' }).Count

    # ---- état général
    $crit = @($c.Findings | Where-Object Severity -eq 'Critique').Count
    $warn = @($c.Findings | Where-Object Severity -eq 'Attention').Count
    $state = 'ok'
    if ($crit) { $state = 'bad' } elseif ($warn) { $state = 'warn' }
    $headline = @{ ok = 'Votre ordinateur est en bonne santé'; warn = 'Votre ordinateur fonctionne, avec quelques points à surveiller'
                   bad = 'Votre ordinateur a besoin d''une attention particulière' }[$state]
    $verbs = @()
    if ((& $ran 'clean.temp') -or (& $ran 'debloat.applis')) { $verbs += (L 'nettoyé') }
    if ((& $ran 'av.defender') -or (& $ran 'sec.corriger')) { $verbs += (L 'sécurisé') }
    if ((& $ran 'update.windows') -or (& $ran 'update.logiciels')) { $verbs += (L 'mis à jour') }
    if ((& $ran 'repair.sfc') -or (& $ran 'repair.dism')) { $verbs += (L 'réparé') }
    $sub = if ($verbs.Count) {
        $v = if ($verbs.Count -gt 1) { ($verbs[0..($verbs.Count - 2)] -join ', ') + (L ' et ') + $verbs[-1] } else { $verbs[0] }
        (L 'Nous l''avons {0}.') -f $v
    } else { L 'Nous avons réalisé un bilan complet de votre ordinateur.' }
    if ($nAttention -eq 1) { $sub += ' ' + (L 'Un point mérite votre attention.') }
    elseif ($nAttention -gt 1) { $sub += ' ' + ((L '{0} points méritent votre attention.') -f $nAttention) }
    else { $sub += ' ' + (L 'Aucun problème important n''a été relevé.') }

    # ---- tuiles de santé
    $tiles = New-Object System.Collections.ArrayList
    $tile = { param($icon, $label, $value, $status, $kind) [void]$tiles.Add(@{ I = $icon; L = $label; V = $value; S = $status; K = $kind }) }
    if ($c.Inventory.Contains('Stockage') -or (& $ran 'prep.disques')) {
        $wear = & $sv 'Usure SSD (%)'
        $val = if ($c.Inventory.Contains('Stockage')) { [string]$c.Inventory['Stockage'] } else { 'Disque' }
        if (& $has 'Disque en mauvaise santé|erreur\(s\) de disque') { & $tile 'disk' 'Disque' $val 'Signes de faiblesse' 'bad' }
        elseif ($null -ne $wear -and [int]$wear -ge 70) { & $tile 'disk' 'Disque' $val "Usé à $wear %" 'warn' }
        else { & $tile 'disk' 'Disque' $val $(if ($null -ne $wear) { "Bon état · usé à $wear %" } else { 'Bon état' }) 'ok' }
    }
    $bat = & $sv 'Santé batterie (%)'
    if ($null -ne $bat) {
        $b = [int]$bat
        if ($b -ge 80) { & $tile 'battery' 'Batterie' "$b %" 'Bonne autonomie' 'ok' }
        elseif ($b -ge 60) { & $tile 'battery' 'Batterie' "$b %" 'Autonomie réduite' 'warn' }
        else { & $tile 'battery' 'Batterie' "$b %" 'À remplacer' 'bad' }
    }
    if ((& $ran 'sec.protection') -or (& $ran 'av.defender')) {
        $thr = & $cnt 'Menaces'
        if (& $has 'Aucun antivirus actif|protection en temps réel de Defender est désactivée|Pare-feu désactivé') {
            if ((& $ran 'sec.corriger') -and -not $c.DryRun) { & $tile 'shield' 'Sécurité' 'Protégé' 'Protections réactivées' 'warn' }
            else { & $tile 'shield' 'Sécurité' 'Incomplète' 'Protection à rétablir' 'bad' }
        }
        elseif ($thr -gt 0) { & $tile 'shield' 'Sécurité' 'Protégé' "$thr menace(s) neutralisée(s)" 'warn' }
        else { & $tile 'shield' 'Sécurité' 'Protégé' 'Antivirus et pare-feu actifs' 'ok' }
    }
    if ($c.Inventory.Contains('Windows')) {
        $w = [string]$c.Inventory['Windows']
        $short = 'Windows'
        if ($w -match 'Windows (10|11)') { $short = "Windows $($Matches[1])" }
        if ($w -match '(\d\dH\d)') { $short += " $($Matches[1])" }
        if (& $has '^Windows 10 \(') { & $tile 'monitor' 'Windows' $short 'Plus de correctifs gratuits' 'bad' }
        elseif (& $has 'n.est plus pris en charge') { & $tile 'monitor' 'Windows' $short 'Version à mettre à jour' 'warn' }
        else { & $tile 'monitor' 'Windows' $short $(if (& $ran 'update.windows') { 'À jour' } else { 'Pris en charge' }) 'ok' }
    }
    $free = & $sv 'Espace libre (Go)'
    if ($null -eq $free -and $c.Metrics.ContainsKey('Espace libre sur le disque système')) {
        $m = $c.Metrics['Espace libre sur le disque système']
        $raw = if ($m.ContainsKey('Après')) { $m['Après'] } else { $m['Avant'] }
        if ($raw) { $free = [Math]::Round([double]$raw / 1GB) }
    }
    if ($null -ne $free) {
        if (& $has 'presque plein') { & $tile 'pie' 'Espace libre' "$free Go" 'Disque presque plein' 'warn' }
        else { & $tile 'pie' 'Espace libre' "$free Go" 'Suffisant' 'ok' }
    }
    $bs = & $sv 'Écrans bleus (30 j)'
    if ($null -ne $bs) {
        if ([int]$bs -eq 0) { & $tile 'activity' 'Stabilité' 'Stable' 'Aucun plantage en 30 jours' 'ok' }
        else { & $tile 'activity' 'Stabilité' "$bs plantage(s)" 'Sur les 30 derniers jours' 'bad' }
    }
    $boot = & $sv 'Démarrage (s)'
    if ($null -ne $boot) {
        $bt = [int]$boot
        if ($bt -le 40) { & $tile 'clock' 'Démarrage' "$bt s" 'Rapide' 'ok' }
        elseif ($bt -le 60) { & $tile 'clock' 'Démarrage' "$bt s" 'Correct' 'ok' }
        else { & $tile 'clock' 'Démarrage' "$bt s" 'Lent' 'warn' }
    }
    $bk = & $sv 'Jours depuis la dernière sauvegarde'
    if ($null -ne $bk) {
        if ([int]$bk -le 8) { & $tile 'save' 'Sauvegarde' 'Active' "Dernière il y a $bk jour(s)" 'ok' }
        else { & $tile 'save' 'Sauvegarde' 'Arrêtée' "Depuis $bk jours" 'bad' }
    }
    elseif (& $has 'Aucune sauvegarde automatique') { & $tile 'save' 'Sauvegarde' 'Aucune' 'Vos fichiers ne sont pas protégés' 'warn' }

    # ---- ce que nous avons fait
    $groups = [ordered]@{}
    foreach ($id in $okIds) {
        if ($c.DryRun) { break }
        $ph = $script:ClientPhrases[$id]
        if (-not $ph) { continue }
        $g = $ph[0]; $txt = $ph[1]
        $extra = ''
        switch ($id) {
            'clean.temp' { if ($c.BytesFreed -gt 0) { $extra = Format-Size $c.BytesFreed } }
            'av.defender' { $n = & $cnt 'Menaces'; $extra = if ($n) { "$n menace(s) neutralisée(s)" } else { 'aucune menace' } }
            'update.windows' { $n = & $cnt 'Mises à jour Windows'; if ($n) { $extra = "$n mise(s) à jour" } }
            'update.logiciels' { $n = & $cnt 'Logiciels mis à jour'; if ($n) { $extra = "$n logiciel(s)" } }
            'install.pack' { $n = & $cnt 'Logiciels installés'; if ($n) { $extra = "$n logiciel(s)" } }
        }
        if (-not $groups.Contains($g)) { $groups[$g] = [ordered]@{} }
        if (-not $groups[$g].Contains($txt)) { $groups[$g][$txt] = $extra }
        elseif ($extra -and -not $groups[$g][$txt]) { $groups[$g][$txt] = $extra }
    }

    # ---- chiffres clés
    $figs = @()
    if ($c.BytesFreed -gt 50MB) { $figs += , @((Format-Size $c.BytesFreed), 'd''espace récupéré') }
    $upd = (& $cnt 'Mises à jour Windows') + (& $cnt 'Logiciels mis à jour')
    if ($upd) { $figs += , @("$upd", 'mises à jour installées') }
    if (& $cnt 'Logiciels retirés') { $figs += , @("$(& $cnt 'Logiciels retirés')", 'logiciels inutiles retirés') }
    if (& $ran 'av.defender') { $figs += , @("$(& $cnt 'Menaces')", 'menace(s) détectée(s)') }
    if (-not $figs.Count) { $figs += , @("$($okIds.Count)", 'contrôles effectués') }

    # ---- devis joint
    $quote = $null
    $qj = Join-Path $c.ReportDir 'devis.json'
    if (Test-Path $qj) {
        try {
            $q = Get-Content $qj -Raw -Encoding UTF8 | ConvertFrom-Json
            $ht = [double](@($q.Lignes) | Measure-Object -Property Prix -Sum).Sum
            $rate = if ($ent -and $ent.FranchiseTVA) { 0 } else { [double]$q.TVA }
            $quote = @{ Lines = @($q.Lignes | ForEach-Object { $_.Libelle }); Total = $ht * (1 + $rate / 100); Ttc = ($rate -gt 0) }
        } catch { }
    }

    # ---- évolution depuis la dernière visite
    $prev = $null
    try { $prev = Get-PreviousSnapshot } catch { }
    $evo = @()
    if ($prev) {
        $labels = [ordered]@{ 'Santé batterie (%)' = @('Batterie', ' %', 1); 'Espace libre (Go)' = @('Espace libre', ' Go', 1)
            'Écrans bleus (30 j)' = @('Plantages sur 30 jours', '', -1); 'Usure SSD (%)' = @('Usure du disque', ' %', -1)
            'Démarrage (s)' = @('Temps de démarrage', ' s', -1) }
        foreach ($k in $labels.Keys) {
            if (-not $prev.Snapshot.PSObject.Properties[$k]) { continue }
            $now = & $sv $k
            if ($null -eq $now) { continue }
            $old = $prev.Snapshot.$k
            $l = $labels[$k]
            $cls = ''
            if ([double]$now -ne [double]$old) {
                $better = ([double]$now -gt [double]$old) -eq ($l[2] -gt 0)
                $cls = if ($better) { 'up' } else { 'down' }
            }
            $evo += "<div>$(& $e $l[0])<br><b class=`"$cls`">$(& $e "$old$($l[1])") → $(& $e "$now$($l[1])")</b></div>"
        }
    }

    # ---- avant / après notre passage
    $ba = @()
    if (-not $c.DryRun) {
        $defs = @(
            @{ K = 'Espace libre sur le disque système'; L = 'Espace libre'; Fmt = 'size'; Better = 1 },
            @{ K = 'Programmes au démarrage'; L = 'Programmes lancés au démarrage'; Fmt = 'n'; Better = -1 },
            @{ K = 'Processus actifs'; L = 'Programmes en arrière-plan'; Fmt = 'n'; Better = -1 },
            @{ K = 'Mémoire utilisée (%)'; L = 'Mémoire occupée'; Fmt = 'pct'; Better = -1 },
            @{ K = 'Ouverture du navigateur (s)'; L = 'Ouverture du navigateur'; Fmt = 'sec'; Better = -1 },
            @{ K = 'Lancement d''un programme (s)'; L = 'Lancement d''un programme'; Fmt = 'sec'; Better = -1 },
            @{ K = 'Accès aux fichiers (s)'; L = 'Accès aux fichiers'; Fmt = 'sec'; Better = -1 }
        )
        foreach ($d in $defs) {
            if (-not $c.Metrics.ContainsKey($d.K)) { continue }
            $m = $c.Metrics[$d.K]
            if (-not ($m.ContainsKey('Avant') -and $m.ContainsKey('Après'))) { continue }
            $o = [double]$m['Avant']; $n = [double]$m['Après']
            if ($o -eq $n) { continue }
            $improved = (($n - $o) * $d.Better) -gt 0
            if (-not $improved) { continue }       # on ne montre que les progrès réels
            if ($d.Fmt -eq 'sec' -and ($o - $n) / $o -lt 0.1) { continue }   # écart de temps trop faible pour être ressenti
            $show = { param($v) switch ($d.Fmt) { 'size' { Format-Size $v } 'pct' { "$v %" } 'sec' { if ($v -lt 1) { '{0:N2} s' -f $v } else { '{0:N1} s' -f $v } } default { "$v" } } }
            $gain = switch ($d.Fmt) {
                'size' { (L '+{0} libérés') -f (Format-Size ($n - $o)) }
                'pct' { (L '{0} points de moins') -f ($o - $n) }
                'sec' { if ($o / $n -ge 1.5) { (L '{0} fois plus rapide') -f ([Math]::Round($o / $n, 1)).ToString($fr) } else { (L '{0} % plus rapide') -f [Math]::Round(100 * ($o - $n) / $o) } }
                default { if ($o -gt 0) { (L '{0} % de moins') -f [Math]::Round(100 * ($o - $n) / $o) } else { '' } }
            }
            $ba += "<div class=`"it`"><div class=`"lbl`">$(& $e (L $d.L))</div><div class=`"row`"><span class=`"old`">$(& $e (& $show $o))</span><span class=`"new`">$(& $e (& $show $n))</span></div><span class=`"gain`">$(& $e $gain)</span></div>"
        }
    }

    # ---- performances (banc d'essai) : notes sur 9,9, gain par rapport à une mesure précédente
    $perf = ''
    $pk = [ordered]@{ 'Score processeur' = 'Processeur'; 'Score mémoire' = 'Mémoire'; 'Score disque' = 'Disque'; 'Score graphique' = 'Graphisme' }
    if (-not $c.DryRun -and $null -ne (& $sv 'Score disque')) {
        $ref = $null
        try { $ref = Get-BenchmarkReference } catch { }
        $rows = ''; $best = $null; $bestGain = 0.0; $weak = $null; $weakVal = 10.0
        foreach ($k in $pk.Keys) {
            $now = & $sv $k
            if ($null -eq $now) { continue }
            $n = [double]$now
            if ($n -lt $weakVal) { $weakVal = $n; $weak = $pk[$k] }
            $old = $null
            if ($ref -and $ref.Scores.PSObject.Properties[$k]) { $old = [double]$ref.Scores.$k }
            $ghost = ''; $badge = '<span class="pg"></span>'
            if ($null -ne $old -and $old -gt 0) {
                $ghost = "<i style=`"width:$([Math]::Round(100 * $old / 9.9))%`"></i>"
                $g = 100 * ($n - $old) / $old
                if ([Math]::Abs($g) -ge 5) {
                    $cls = if ($g -gt 0) { 'up' } else { 'down' }
                    $badge = "<span class=`"pg $cls`">$('{0:+0;-0} %' -f $g)</span>"
                }
                if ($g -gt $bestGain) { $bestGain = $g; $best = $pk[$k] }
            }
            $lvl = if ($n -ge 7) { 'ok' } elseif ($n -ge 5.5) { 'warn' } else { 'bad' }
            $rows += "<div class=`"pr`"><span class=`"pl`">$(& $e $pk[$k])</span><div class=`"pt`">$ghost<b class=`"$lvl`" style=`"width:$([Math]::Round(100 * $n / 9.9))%`"></b></div><span class=`"pv`">$($n.ToString('0.0', $fr))</span>$badge</div>"
        }
        $lead = ''
        if ($best -and $bestGain -ge 10) {
            $when = if ($ref.Etiquette -match 'arrivée|avant') { L 'qu''à l''arrivée' } else { (L 'que le {0}') -f $ref.Date.ToString('d MMMM yyyy', $fr) }
            $lead = (L '{0} : {1} % plus rapide {2}.') -f (L $best), [Math]::Round($bestGain), $when
        }
        elseif ($weak -and $weakVal -lt 6) { $lead = (L 'Point faible : {0} ({1} / 9,9), c''est lui qui freine l''ordinateur.') -f (L $weak).ToLower(), $weakVal.ToString('0.0', $fr) }
        else { $lead = L 'Des performances équilibrées pour cet ordinateur.' }
        $perf = "<h3>$(& $e 'Performances de votre ordinateur')</h3><div class=`"perf`"><p class=`"lead`">$(& $e $lead)</p>$rows<p class=`"note`">$(& $e 'Notes mesurées par Windows, sur 9,9.')$(if ($ref) { ' ' + (& $e 'En gris clair : la mesure précédente.') })</p></div>"
    }

    # ---- assemblage
    $cssPath = Join-Path $c.Root 'lib\assets\rapport-client.css'
    $css = if (Test-Path $cssPath) { [System.IO.File]::ReadAllText($cssPath) } else { 'body{font-family:Segoe UI,sans-serif}' }
    $shopName = if ($shop -and $shop.Nom) { [string]$shop.Nom } else { '' }
    $logo = ''
    if ($shop -and $shop.Logo) {
        $lp = if ([System.IO.Path]::IsPathRooted($shop.Logo)) { $shop.Logo } else { Join-Path $c.Root $shop.Logo }
        if (Test-Path $lp) {
            $mime = @{ '.png' = 'image/png'; '.jpg' = 'image/jpeg'; '.jpeg' = 'image/jpeg'; '.svg' = 'image/svg+xml' }[[System.IO.Path]::GetExtension($lp).ToLower()]
            if ($mime) { $logo = "<img src=`"data:$mime;base64,$([Convert]::ToBase64String([System.IO.File]::ReadAllBytes($lp)))`" alt=`"`">" }
        }
    }
    if (-not $logo) { $logo = "<div class=`"mark`">$(Get-ReportSvg 'tool' -Size 24)</div>" }
    $col = @{ ok = '#0F6E56'; warn = '#B26A00'; bad = '#C2362F'; na = '#667085' }
    $sb = New-Object System.Text.StringBuilder
    $w = { param($s) [void]$sb.Append($s) }
    & $w "<!DOCTYPE html><html lang=`"$(Get-LanguageCode)`"><head><meta charset=`"utf-8`"><meta name=`"viewport`" content=`"width=device-width, initial-scale=1`"><title>$(& $e 'Compte rendu d''intervention')</title><style>$css</style></head><body><div class=`"page`">"
    & $w "<div class=`"top`"><div class=`"brand`">$logo<div>"
    if ($shopName) { & $w "<div class=`"shop`">$(& $e $shopName)</div>" }
    & $w "<h1>$(& $e 'Compte rendu d''intervention')</h1></div></div><div class=`"meta`">"
    if ($c.Client) { & $w "<b>$(& $e $c.Client)</b><br>" }
    & $w "$(& $e ([string]$c.Inventory['Modèle'])) · $(& $e $env:COMPUTERNAME)<br>$((Get-Date).ToString('d MMMM yyyy', $fr))</div></div><div class=`"content`">"
    $bigIcon = if ($state -eq 'ok') { 'check' } else { 'alert' }
    & $w "<div class=`"state $state`"><div class=`"big`">$(Get-ReportSvg $bigIcon -Size 28 -Stroke 3)</div><div><h2>$(& $e $headline)</h2><p>$(& $e $sub)</p></div></div>"
    if ($c.DryRun) { & $w "<div class=`"sim`">$(& $e 'Document de démonstration : intervention simulée, rien n''a été modifié sur l''ordinateur.')</div>" }
    & $w '<div class="figures">'
    foreach ($f in $figs) { & $w "<div class=`"fig`"><b>$(& $e $f[0])</b><span>$(& $e $f[1])</span></div>" }
    & $w '</div>'
    if ($tiles.Count) {
        & $w "<h3>$(& $e 'L''état de santé de votre ordinateur')</h3><div class=`"tiles`">"
        foreach ($t in $tiles) {
            & $w "<div class=`"tile $($t.K)`"><div class=`"ic`">$(Get-ReportSvg $t.I -Color $col[$t.K] -Size 18 -Stroke 2)</div><div class=`"lbl`">$(& $e $t.L)</div><div class=`"val`">$(& $e $t.V)</div><div class=`"st`">$(& $e $t.S)</div></div>"
        }
        & $w '</div>'
    }
    if ($perf) { & $w $perf }
    if ($groups.Count) {
        & $w "<h3>$(& $e 'Ce que nous avons fait')</h3><div class=`"done`">"
        foreach ($g in $groups.Keys) {
            & $w "<div class=`"grp`"><h4>$(& $e $g)</h4>"
            foreach ($txt in $groups[$g].Keys) {
                $x = $groups[$g][$txt]
                $more = if ($x) { " <em>($(& $e $x))</em>" } else { '' }
                & $w "<div class=`"chk`"><span class=`"dot`">$(Get-ReportSvg 'check' -Size 12 -Stroke 3.2)</span><span>$(& $e $txt)$more</span></div>"
            }
            & $w '</div>'
        }
        & $w '</div>'
    }
    if ($recos.Count -or $others) {
        & $w "<h3>$(& $e 'Nos recommandations')</h3>"
        foreach ($r in $recos) {
            $k = @{ Critique = 'bad'; Attention = 'warn'; Info = 'info' }[[string]$r.Severity]
            $ic = if ($k -eq 'info') { 'info' } else { 'alert' }
            & $w "<div class=`"reco $k`"><span class=`"ri`">$(Get-ReportSvg $ic -Size 15 -Stroke 3)</span><span>$(& $e $r.PourClient)</span></div>"
        }
        if ($others) { & $w "<div class=`"more`">$(& $e ((L 'Votre technicien vous expliquera {0} autre(s) point(s) technique(s) relevé(s) pendant l''intervention.') -f $others))</div>" }
    }
    if ($quote) {
        $tot = ('{0:N2} €' -f $quote.Total) + $(if ($quote.Ttc) { ' ' + (L 'TTC') } else { '' })
        & $w "<div class=`"quote`"><div><h4>$(& $e 'Une proposition de devis vous est jointe')</h4><p>$(& $e ($quote.Lines -join ' · '))</p></div><div class=`"tot`">$(& $e $tot)</div></div>"
    }
    if ($ba.Count) { & $w "<h3>$(& $e (L 'Avant et après notre passage'))</h3><div class=`"ba`">$($ba -join '')</div>" }
    if ($evo.Count) {
        & $w "<h3>$(& $e ((L 'Depuis votre dernière visite ({0})') -f ([datetime]$prev.Date).ToString('d MMMM yyyy', $fr)))</h3><div class=`"evo`">$($evo -join '')</div>"
    }
    $tips = @(@($shop.Conseils) | Where-Object { $_ } | Select-Object -First 3)
    if ($tips.Count) {
        & $w "<h3>$(& $e 'Nos conseils')</h3><div class=`"tips`">"
        for ($i = 0; $i -lt $tips.Count; $i++) { & $w "<div class=`"tip`"><div class=`"n`">$($i + 1)</div>$(& $e $tips[$i])</div>" }
        & $w '</div>'
    }
    if ($shop -and $shop.PSObject.Properties['LienAvis'] -and $shop.LienAvis) {
        & $w "<div class=`"review`">$(Get-QrElement -Text ([string]$shop.LienAvis) -Size 96)<div><h4>$(& $e (L 'Vous êtes satisfait ?'))</h4><p>$(& $e (L 'Scannez ce code avec votre téléphone pour laisser un avis : cela nous aide beaucoup.'))</p><p><a href=`"$(& $e $shop.LienAvis)`">$(& $e (L 'Laisser un avis'))</a></p></div></div>"
    }
    if ($c.RebootPending -and -not $c.DryRun) { & $w "<div class=`"reboot`">$(& $e 'Pensez à redémarrer votre ordinateur pour terminer les mises à jour.')</div>" }
    & $w '</div><div class="foot"><div>'
    if ($shopName) { & $w "<b>$(& $e $shopName)</b><br>" }
    if ($ent -and $ent.Adresse) { & $w (& $e $ent.Adresse) }
    $contact = @(@('Telephone', 'Email', 'Site') | ForEach-Object { [string]$shop.$_ } | Where-Object { $_ })
    & $w "</div><div style=`"text-align:right`">$(& $e ($contact -join ' · '))</div></div>"
    if (-not (Test-AtelysLicensed)) { & $w "<div class=`"eval`">$(& $e (L 'Document produit avec une version d''évaluation d''Atelys.'))</div>" }
    & $w "</div>$(Get-QrScriptTag)</body></html>"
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

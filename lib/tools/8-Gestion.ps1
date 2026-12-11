# Boîte à outils — gestion de l'atelier : factures, journal des ventes, check-list de fin d'intervention

function Get-LatestReportDir {
    $root = Get-ReportRoot
    Get-ChildItem $root -Directory -ErrorAction SilentlyContinue |
        Where-Object { Test-Path (Join-Path $_.FullName 'rapport.html') } |
        Sort-Object LastWriteTime -Descending | Select-Object -First 1 -ExpandProperty FullName
}

function Get-NextInvoiceNumber {
    $dir = Join-Path (Get-ReportRoot) 'factures'
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    $year = (Get-Date).Year
    $counter = Join-Path $dir "compteur-$year.txt"
    $n = 0
    if (Test-Path $counter) { $n = [int](Get-Content $counter -Raw).Trim() }
    $n++
    Set-Content -Path $counter -Value $n -Encoding ASCII
    $prefix = [string]$script:Ctx.Config.Entreprise.PrefixeFacture
    if (-not $prefix) { $prefix = 'F' }
    return ('{0}-{1}-{2:D4}' -f $prefix, $year, $n)
}

Register-Tool -Id 'ges.facture' -Category 'Atelier' -Name 'Établir la facture' `
    -Inputs @(@{ Name = 'Dossier'; Prompt = 'Dossier du rapport (vide = dernière intervention)'; Default = '' },
              @{ Name = 'Paiement'; Prompt = 'Mode de paiement'; Default = 'carte'; Choices = @('carte', 'espèces', 'chèque', 'virement') },
              @{ Name = 'Libelle'; Prompt = 'Sans devis : libellé de la prestation (sinon laisser vide)'; Default = '' },
              @{ Name = 'Prix'; Prompt = 'Sans devis : prix HT'; Default = '' },
              @{ Name = 'PriseEnCharge'; Prompt = 'N° de prise en charge ou nom du client (temps passé et coordonnées ; vide = aucun)'; Default = '' }) `
    -Confirm 'Créer une facture numérotée ? (Une facture émise ne se supprime pas : en cas d''erreur, on fait un avoir.)' `
    -Description 'Transforme le devis de l''intervention (devis.json, modifiable avant) en facture numérotée, avec vos mentions légales, et l''ajoute au journal des ventes.' -Action {
    param($p)
    $ent = $script:Ctx.Config.Entreprise
    if (-not $ent.RaisonSociale -or -not $ent.SIRET) { throw 'Renseignez la section Entreprise (raison sociale, SIRET…) dans profil.json.' }
    $dir = if ($p.Dossier) { Join-Path (Get-ReportRoot) $p.Dossier } else { Get-LatestReportDir }
    $lines = @(); $client = ''; $pc = ''; $tvaRate = [double]$script:Ctx.Config.Devis.TVA
    $dj = if ($dir) { Join-Path $dir 'devis.json' } else { '' }
    if ($p.Libelle -and $p.Prix) {
        $lines = @([pscustomobject]@{ Libelle = [string]$p.Libelle; Prix = [double]([string]$p.Prix -replace ',', '.') })
        if ($dj -and (Test-Path $dj)) { $j = Get-Content $dj -Raw -Encoding UTF8 | ConvertFrom-Json; $client = $j.Client; $pc = "$($j.Modele) ($($j.Ordinateur))" }
    }
    elseif ($dj -and (Test-Path $dj)) {
        $j = Get-Content $dj -Raw -Encoding UTF8 | ConvertFrom-Json
        $lines = @($j.Lignes); $client = $j.Client; $pc = "$($j.Modele) ($($j.Ordinateur))"; $tvaRate = [double]$j.TVA
    }
    elseif (-not $p.PriseEnCharge) { throw 'Aucun devis trouvé : indiquez un libellé et un prix.' }
    # Dossier de prise en charge : client, matériel et main d'œuvre au temps passé
    $dos = $null
    if ($p.PriseEnCharge) {
        $dos = Get-Dossier ([string]$p.PriseEnCharge)
        if (-not $dos) { throw "Dossier introuvable : $($p.PriseEnCharge)" }
        if (-not $client) { $client = "$($dos.Client)$(if ($dos.Telephone) { " — $($dos.Telephone)" })" }
        if (-not $pc) { $pc = [string]$dos.Materiel }
        $rate = [double]$script:Ctx.Config.Devis.TauxHoraire
        $min = Get-DossierMinutes $dos
        if ($rate -gt 0 -and $min -gt 0) {
            $q = [double]$script:Ctx.Config.Devis.ArrondiMinutes
            if ($q -le 0) { $q = 15 }
            $billed = [Math]::Ceiling($min / $q) * $q
            $lines = @($lines) + [pscustomobject]@{ Libelle = "Main d'œuvre : $(Format-Minutes $billed) à $rate $([string]$script:Ctx.Config.Devis.Devise) HT de l'heure"; Prix = [Math]::Round($billed / 60 * $rate, 2) }
        }
        if (-not @($lines).Count) { throw 'Rien à facturer : pas de devis, pas de libellé et pas de temps passé (ou taux horaire non réglé).' }
    }
    if ($ent.FranchiseTVA) { $tvaRate = 0 }
    $num = Get-NextInvoiceNumber
    $cur = [string]$script:Ctx.Config.Devis.Devise
    $ht = [double](($lines | Measure-Object -Property Prix -Sum).Sum)
    $tva = [Math]::Round($ht * $tvaRate / 100, 2)
    $e = { param($t) ConvertTo-HtmlText $t }
    $f = { param($v) ('{0:N2} {1}' -f $v, $cur) }
    $rows = ($lines | ForEach-Object { "<tr><td>$(& $e $_.Libelle)</td><td class=`"n`">$(& $f ([double]$_.Prix))</td></tr>" }) -join ''
    $tvaRows = if ($ent.FranchiseTVA) { "<tr><td class=`"n`" colspan=`"2`">TVA non applicable, art. 293 B du CGI</td></tr>" }
               else { "<tr><td class=`"n`">TVA $tvaRate %</td><td class=`"n`">$(& $f $tva)</td></tr>" }
    $html = @"
<!DOCTYPE html><html lang="fr"><head><meta charset="utf-8"><title>Facture $num</title><style>
body{font-family:"Segoe UI",system-ui,sans-serif;color:#1d2433;max-width:780px;margin:40px auto;padding:0 20px;font-size:14px}
.h{display:flex;justify-content:space-between;gap:20px}table{width:100%;border-collapse:collapse;margin-top:24px}
td,th{padding:9px;border-bottom:1px solid #e4e7ec;text-align:left}.n{text-align:right;white-space:nowrap}tfoot td{font-weight:700;border:none}
.m{font-size:11px;color:#667085;margin-top:28px}</style></head><body>
<div class="h"><div><b>$(& $e $ent.RaisonSociale)</b><br>$(& $e $ent.Adresse)<br>SIRET $(& $e $ent.SIRET)$(if ($ent.TVAIntracom) { "<br>TVA $(& $e $ent.TVAIntracom)" })</div>
<div style="text-align:right"><h1 style="margin:0">Facture</h1>N° $num<br>Date : $(Get-Date -Format 'dd/MM/yyyy')</div></div>
<p><b>Client :</b> $(& $e $client)<br><b>Matériel :</b> $(& $e $pc)</p>
<table><tr><th>Désignation</th><th class="n">Montant HT</th></tr>$rows
<tfoot><tr><td class="n">Total HT</td><td class="n">$(& $f $ht)</td></tr>$tvaRows
<tr><td class="n">Total TTC</td><td class="n">$(& $f ($ht + $tva))</td></tr></tfoot></table>
$(if (-not (Test-AtelysLicensed)) { '<p style="color:#B26A00">Document produit avec une version d''évaluation d''Atelys.</p>' })
<p>Réglée le $(Get-Date -Format 'dd/MM/yyyy') par $(& $e $p.Paiement).</p>
<div class="m">$(& $e $ent.Mentions)$(if ($ent.IBAN) { "<br>IBAN : $(& $e $ent.IBAN)" })</div>
</body></html>
"@
    $fdir = Join-Path (Get-ReportRoot) 'factures'
    $file = Join-Path $fdir "$num.html"
    [System.IO.File]::WriteAllText($file, $html, (New-Object System.Text.UTF8Encoding $true))
    $journal = Join-Path $fdir 'journal-ventes.csv'
    if (-not (Test-Path $journal)) { Set-Content -Path $journal -Encoding UTF8 -Value 'Numero;Date;Client;HT;TVA;TTC;Paiement' }
    Add-Content -Path $journal -Encoding UTF8 -Value ('{0};{1};{2};{3};{4};{5};{6}' -f $num, (Get-Date -Format 'dd/MM/yyyy'), ($client -replace ';', ','),
        $ht.ToString('0.00', [Globalization.CultureInfo]::GetCultureInfo('fr-FR')), $tva.ToString('0.00', [Globalization.CultureInfo]::GetCultureInfo('fr-FR')),
        ($ht + $tva).ToString('0.00', [Globalization.CultureInfo]::GetCultureInfo('fr-FR')), $p.Paiement)
    if ($dos) { $dos | Add-Member -NotePropertyName Facture -NotePropertyValue $num -Force; [void](Save-Dossier $dos) }
    $pdf = ConvertTo-Pdf -Html $file
    if ($pdf) { "PDF : $pdf" }
    Start-Process $file
    "Facture $num : $(& $f ($ht + $tva)) TTC — $file"
}

Register-Tool -Id 'ges.ventes' -Category 'Atelier' -Name 'Journal des ventes (export comptable)' -Kind Lancer `
    -Description 'Ouvre le journal des ventes (CSV séparé par des points-virgules, lisible par Excel et les logiciels comptables).' -Action {
    param($p)
    $j = Join-Path (Get-ReportRoot) 'factures\journal-ventes.csv'
    if (Test-Path $j) { Start-Process $j } else { throw 'Aucune facture émise pour l''instant.' }
}

function Save-Checklist {
    param([string[]]$Done, [string[]]$NotDone, [string]$Comment)
    $dir = Get-LatestReportDir
    if (-not $dir) { throw 'Aucun rapport d''intervention trouvé.' }
    $e = { param($t) ConvertTo-HtmlText $t }
    $items = (@($Done | ForEach-Object { "<li>☑ $(& $e $_)</li>" }) + @($NotDone | ForEach-Object { "<li style=`"color:#b42318`">☐ $(& $e $_)</li>" })) -join ''
    $section = "<h2>Check-list de fin d'intervention</h2><ul style=`"list-style:none;padding-left:0`">$items</ul>"
    if ($Comment) { $section += "<p>$(& $e $Comment)</p>" }
    $section += "<p class=`"muted`">Validée le $(Get-Date -Format 'dd/MM/yyyy HH:mm') par $(& $e $env:USERNAME).</p>"
    $rep = Join-Path $dir 'rapport.html'
    $html = [System.IO.File]::ReadAllText($rep)
    $html = [regex]::Replace($html, '(?s)<h2>Check-list de fin d''intervention</h2>.*?(?=<footer>)', '')
    $html = $html.Replace('<footer>', "$section<footer>")
    [System.IO.File]::WriteAllText($rep, $html, (New-Object System.Text.UTF8Encoding $true))
    return $rep
}

Register-Tool -Id 'ges.checklist' -Category 'Atelier' -Name 'Check-list de fin d''intervention' -Kind Lancer `
    -Description 'Points à vérifier avant de rendre le PC (liste réglable dans le profil). Le résultat est ajouté au dernier rapport.' -Action {
    param($p)
    $items = @($script:Ctx.Config.Checklist)
    if (Get-Variable -Name Gui -Scope Script -ErrorAction SilentlyContinue) {
        # Interface graphique : petite fenêtre à cases à cocher
        $w = New-Object System.Windows.Window
        $w.Title = 'Check-list de fin d''intervention'; $w.Width = 520; $w.SizeToContent = 'Height'; $w.WindowStartupLocation = 'CenterScreen'
        $sp = New-Object System.Windows.Controls.StackPanel; $sp.Margin = '16'
        $boxes = @()
        foreach ($i in $items) { $cb = New-Object System.Windows.Controls.CheckBox; $cb.Content = $i; $cb.Margin = '0,4'; [void]$sp.Children.Add($cb); $boxes += $cb }
        $tb = New-Object System.Windows.Controls.TextBox; $tb.Margin = '0,10,0,0'; $tb.Height = 60; $tb.TextWrapping = 'Wrap'; $tb.AcceptsReturn = $true
        $lbl = New-Object System.Windows.Controls.TextBlock; $lbl.Text = 'Commentaire (facultatif) :'; $lbl.Margin = '0,10,0,0'
        [void]$sp.Children.Add($lbl); [void]$sp.Children.Add($tb)
        $ok = New-Object System.Windows.Controls.Button; $ok.Content = 'Valider et ajouter au rapport'; $ok.Margin = '0,12,0,0'; $ok.Padding = '10,6'
        $ok.Add_Click({ $w.DialogResult = $true }.GetNewClosure())
        [void]$sp.Children.Add($ok)
        $w.Content = $sp
        if (-not $w.ShowDialog()) { return }
        $done = @($boxes | Where-Object { $_.IsChecked } | ForEach-Object { [string]$_.Content })
        $not = @($boxes | Where-Object { -not $_.IsChecked } | ForEach-Object { [string]$_.Content })
        $rep = Save-Checklist -Done $done -NotDone $not -Comment $tb.Text
        Add-GuiLog "Check-list ajoutée au rapport : $rep"
    }
    else {
        $done = @(); $not = @()
        foreach ($i in $items) {
            $a = (Read-Host "   $i ? (O/N)").Trim().ToUpper()
            if ($a -eq 'O') { $done += $i } else { $not += $i }
        }
        $comment = Read-Host '   Commentaire (facultatif)'
        $rep = Save-Checklist -Done $done -NotDone $not -Comment $comment
        "Check-list ajoutée au rapport : $rep"
        if ($not.Count) { "$($not.Count) point(s) non validé(s)." }
    }
}

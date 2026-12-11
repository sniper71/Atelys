# Boîte à outils — dossiers clients : prise en charge signée, étiquette, chronomètre, avis « c'est prêt », contrats, licence

$script:DossierStatuts = @('Reçu', 'En cours', 'En attente de pièce', 'En attente d''accord', 'Prêt', 'Rendu')

function Get-DossierOrThrow {
    param([string]$Numero)
    $d = Get-Dossier $Numero
    if (-not $d) { throw 'Aucun dossier trouvé. Créez d''abord une fiche de prise en charge.' }
    return $d
}

function Get-DossierQrText {
    param($Dossier)
    return "$($Dossier.Numero) | $($Dossier.Client) | $($Dossier.Telephone) | $($Dossier.Materiel) | reçu le $(([datetime]$Dossier.Date).ToString('dd/MM/yyyy'))"
}

function Get-LabelHtml {
    param([Parameter(Mandatory)] $Dossier)
    $e = { param($t) ConvertTo-HtmlText $t }
    $fmt = [string]$script:Ctx.Config.Atelier.FormatEtiquette
    if ($fmt -notmatch '^(\d+)x(\d+)$') { $fmt = '62x29' }
    $wmm = [int]($fmt -split 'x')[0]; $hmm = [int]($fmt -split 'x')[1]
    $qrpx = [int]([Math]::Min($hmm, $wmm) * 3.4)
    return @"
<!DOCTYPE html><html lang="fr"><head><meta charset="utf-8"><title>Étiquette $($Dossier.Numero)</title><style>
@page{size:${wmm}mm ${hmm}mm;margin:0}*{box-sizing:border-box}
body{margin:0;font-family:"Segoe UI",Arial,sans-serif;color:#000}
.l{width:${wmm}mm;height:${hmm}mm;display:flex;align-items:center;gap:2mm;padding:1.5mm 2mm;overflow:hidden}
.qr svg{display:block;width:$($hmm - 3)mm;height:$($hmm - 3)mm}
.t{line-height:1.15;font-size:2.6mm;min-width:0}.t b{font-size:3.4mm;display:block;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.n{font-weight:700;font-size:3mm}.m{white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
@media screen{body{background:#eee;padding:20px}.l{background:#fff;box-shadow:0 1px 6px rgba(0,0,0,.2);margin-bottom:12px}.h{font:13px Segoe UI;color:#555}}
@media print{.h{display:none}}
</style></head><body>
<div class="h">Imprimez avec Ctrl+P sur l'imprimante d'étiquettes (format ${wmm} × ${hmm} mm, marges : aucune).</div>
<div class="l">$(Get-QrElement -Text (Get-DossierQrText $Dossier) -Size $qrpx)<div class="t"><b>$(& $e $Dossier.Client)</b>
<div class="n">$(& $e $Dossier.Numero)</div><div class="m">$(& $e $Dossier.Telephone)</div><div class="m">$(& $e $Dossier.Materiel)</div>
<div class="m">Reçu le $(([datetime]$Dossier.Date).ToString('dd/MM/yyyy'))</div></div></div>
$(Get-QrScriptTag)</body></html>
"@
}

Register-Tool -Id 'ate.priseencharge' -Category 'Atelier' -Name 'Fiche de prise en charge' `
    -Inputs @(
        @{ Name = 'Client'; Prompt = 'Nom du client'; Default = '' },
        @{ Name = 'Telephone'; Prompt = 'Téléphone (pour le SMS « c''est prêt »)'; Default = '' },
        @{ Name = 'Email'; Prompt = 'E-mail du client (facultatif)'; Default = '' },
        @{ Name = 'Materiel'; Prompt = 'Matériel déposé (marque, modèle)'; Default = '' },
        @{ Name = 'Probleme'; Prompt = 'Problème décrit par le client'; Default = '' },
        @{ Name = 'Accessoires'; Prompt = 'Accessoires laissés (chargeur, sacoche…)'; Default = '' },
        @{ Name = 'Etat'; Prompt = 'État extérieur (rayures, écran…)'; Default = '' },
        @{ Name = 'Plafond'; Prompt = 'Montant maximum accepté sans nouvel accord (€)'; Default = '' },
        @{ Name = 'Chrono'; Prompt = 'Démarrer le chronomètre maintenant ?'; Default = 'non'; Choices = @('oui', 'non') }
    ) -Description 'Ouvre un dossier numéroté, imprime le bon de dépôt en deux exemplaires avec signature du client à l''écran (souris, stylet ou doigt), et prépare l''étiquette à coller sur l''appareil.' -Action {
    param($p)
    Stop-IfCancelled $p.Client 'Nom du client manquant.'
    $d = [pscustomobject]@{
        Numero = New-DossierNumber; Date = (Get-Date).ToString('s'); Client = [string]$p.Client; Telephone = [string]$p.Telephone
        Email = [string]$p.Email; Materiel = [string]$p.Materiel; Probleme = [string]$p.Probleme; Accessoires = [string]$p.Accessoires
        Etat = [string]$p.Etat; Plafond = [string]$p.Plafond; Statut = 'Reçu'; Technicien = $env:USERNAME
        Chrono = @(); Historique = @([pscustomobject]@{ Date = (Get-Date).ToString('s'); Statut = 'Reçu' })
    }
    [void](Save-Dossier $d)
    if ($p.Chrono -eq 'oui') { [void](Start-DossierChrono $d) }
    $num = $d.Numero
    $e = { param($t) ConvertTo-HtmlText $t }
    $shop = $script:Ctx.Config.Atelier
    $rows = ''
    foreach ($k in @(@('Client', 'Client'), @('Téléphone', 'Telephone'), @('E-mail', 'Email'), @('Matériel', 'Materiel'), @('Problème décrit', 'Probleme'),
                     @('Accessoires', 'Accessoires'), @('État à la réception', 'Etat'), @('Plafond accepté', 'Plafond'))) {
        $v = [string]$d.($k[1])
        if ($k[1] -eq 'Plafond' -and $v) { $v += ' € TTC' }
        if (-not $v) { continue }
        $rows += "<tr><th>$(& $e $k[0])</th><td>$(& $e $v)</td></tr>"
    }
    $cond = if ($shop.PSObject.Properties['ConditionsDepot'] -and $shop.ConditionsDepot) { [string]$shop.ConditionsDepot } else {
        'Le client déclare avoir sauvegardé ses données ou accepte le risque de leur perte lors de l''intervention. Aucun travail dépassant le plafond indiqué ne sera réalisé sans son accord. Le matériel non retiré 3 mois après l''avis de fin de travaux pourra être considéré comme abandonné.' }
    $one = {
        param($copy, $withQr)
        $qr = if ($withQr) { Get-QrElement -Text (Get-DossierQrText $d) -Size 84 } else { '' }
        @"
<section><div class="h"><div><b>$(& $e ([string]$shop.Nom))</b><br>$(& $e ([string]$shop.Telephone)) $(& $e ([string]$shop.Email))</div>
<div class="r">$qr<div><b>Bon de prise en charge</b><br>N° $num<br>$(Get-Date -Format 'dd/MM/yyyy HH:mm')<br><i>$copy</i></div></div></div>
<table>$rows</table>
<p class="s">$(& $e $cond)</p>
<div class="sig"><div><span>Signature du client</span><canvas class="pad" width="520" height="130"></canvas><button class="clr" type="button">Effacer</button></div>
<div><span>Signature de l'atelier</span><canvas class="pad2" width="520" height="130"></canvas></div></div></section>
"@
    }
    $html = @"
<!DOCTYPE html><html lang="fr"><head><meta charset="utf-8"><title>$num</title><style>
body{font-family:"Segoe UI",system-ui,sans-serif;color:#1d2433;margin:0;font-size:13px}section{padding:16px 28px;min-height:48vh;box-sizing:border-box}
section+section{border-top:2px dashed #98a2b3}.h{display:flex;justify-content:space-between;margin-bottom:10px}.r{display:flex;gap:12px;text-align:right}
table{width:100%;border-collapse:collapse}th,td{text-align:left;padding:5px 8px;border-bottom:1px solid #e4e7ec;vertical-align:top}th{width:26%;color:#667085}
.s{font-size:11px;color:#667085}.sig{display:flex;gap:30px;margin-top:14px}.sig>div{flex:1;position:relative}.sig span{font-size:12px;color:#667085}
canvas{display:block;width:100%;height:90px;border:1px solid #cfd4dc;border-radius:8px;touch-action:none;background:#fff}
.clr{position:absolute;right:6px;top:22px;font-size:11px;border:1px solid #cfd4dc;background:#fff;border-radius:6px;padding:2px 8px;cursor:pointer}
.bar{position:sticky;top:0;background:#0C447C;color:#fff;padding:10px 28px;display:flex;gap:12px;align-items:center;font-size:13.5px;z-index:2}
.bar button{background:#1D9E75;color:#fff;border:0;border-radius:8px;padding:7px 14px;font-weight:600;cursor:pointer}
@media print{.bar,.clr{display:none}section{min-height:50vh}canvas{border-color:#fff;border-bottom:1px solid #1d2433;border-radius:0}}
</style></head><body>
<div class="bar"><span>Faites signer le client dans le cadre « Signature du client » (souris, stylet ou doigt), puis imprimez.</span>
<button onclick="window.print()">Imprimer</button><button onclick="window.open('etiquette-$num.html')">Étiquette</button></div>
$(& $one 'Exemplaire atelier' $true)$(& $one 'Exemplaire client' $false)
<script>
(function(){
  var pads=document.querySelectorAll('canvas.pad'), mirror=function(src){pads.forEach(function(c){if(c!==src){var x=c.getContext('2d');x.clearRect(0,0,c.width,c.height);x.drawImage(src,0,0);}});};
  document.querySelectorAll('canvas').forEach(function(c){
    var ctx=c.getContext('2d'),down=false;ctx.lineWidth=2.4;ctx.lineCap='round';ctx.strokeStyle='#0b1f3a';
    var pos=function(ev){var r=c.getBoundingClientRect();return{x:(ev.clientX-r.left)*c.width/r.width,y:(ev.clientY-r.top)*c.height/r.height};};
    c.addEventListener('pointerdown',function(ev){down=true;c.setPointerCapture(ev.pointerId);var p=pos(ev);ctx.beginPath();ctx.moveTo(p.x,p.y);});
    c.addEventListener('pointermove',function(ev){if(!down)return;var p=pos(ev);ctx.lineTo(p.x,p.y);ctx.stroke();});
    c.addEventListener('pointerup',function(){down=false;if(c.classList.contains('pad'))mirror(c);});
  });
  document.querySelectorAll('.clr').forEach(function(b){b.onclick=function(){pads.forEach(function(c){c.getContext('2d').clearRect(0,0,c.width,c.height);});};});
})();
</script>$(Get-QrScriptTag)</body></html>
"@
    $dir = Join-Path (Get-ReportRoot) 'prises-en-charge'
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    $file = Join-Path $dir "$num.html"
    [System.IO.File]::WriteAllText($file, $html, (New-Object System.Text.UTF8Encoding $true))
    [System.IO.File]::WriteAllText((Join-Path $dir "etiquette-$num.html"), (Get-LabelHtml $d), (New-Object System.Text.UTF8Encoding $true))
    Start-Process $file
    "Dossier $num ouvert pour $($d.Client)."
    'Faites signer le client à l''écran, puis Imprimer (ou « Microsoft Print to PDF » pour l''archiver).'
    if ($p.Chrono -eq 'oui') { 'Chronomètre démarré.' }
}

Register-Tool -Id 'ate.etiquette' -Category 'Atelier' -Name 'Imprimer l''étiquette d''un dossier' `
    -Inputs @(@{ Name = 'Dossier'; Prompt = 'N° de dossier ou nom du client (vide = le dernier)'; Default = '' }) `
    -Description 'Étiquette à coller sur l''appareil : client, téléphone, n° de dossier et QR code. Format réglable (Atelier › FormatEtiquette, 62x29 par défaut).' -Action {
    param($p)
    $d = Get-DossierOrThrow $p.Dossier
    $dir = Join-Path (Get-ReportRoot) 'prises-en-charge'
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    $f = Join-Path $dir "etiquette-$($d.Numero).html"
    [System.IO.File]::WriteAllText($f, (Get-LabelHtml $d), (New-Object System.Text.UTF8Encoding $true))
    Start-Process $f
    "Étiquette de $($d.Client) ($($d.Numero)) ouverte : Ctrl+P sur l'imprimante d'étiquettes."
}

Register-Tool -Id 'ate.chrono' -Category 'Atelier' -Name 'Chronomètre du dossier' `
    -Inputs @(@{ Name = 'Dossier'; Prompt = 'N° de dossier ou nom du client (vide = le dernier)'; Default = '' },
              @{ Name = 'Action'; Prompt = 'Action'; Default = 'basculer'; Choices = @('basculer', 'démarrer', 'arrêter', 'état') }) `
    -Description 'Temps passé sur un dossier (plusieurs séances possibles). Repris automatiquement en main d''œuvre sur la facture si un taux horaire est réglé (Devis › TauxHoraire).' -Action {
    param($p)
    $d = Get-DossierOrThrow $p.Dossier
    $running = Test-DossierChronoRunning $d
    $act = [string]$p.Action
    if ($act -eq 'basculer') { $act = if ($running) { 'arrêter' } else { 'démarrer' } }
    switch ($act) {
        'démarrer' { if (Start-DossierChrono $d) { "Chronomètre démarré pour $($d.Client)." } else { 'Le chronomètre tourne déjà.' } }
        'arrêter' { if (Stop-DossierChrono $d) { "Chronomètre arrêté pour $($d.Client)." } else { 'Le chronomètre n''était pas lancé.' } }
    }
    $etat = if (Test-DossierChronoRunning $d) { 'en marche' } else { 'arrêté' }
    "$($d.Numero) — $($d.Client) : $(Format-Minutes (Get-DossierMinutes $d)) au total ($etat), $(@($d.Chrono).Count) séance(s)."
}

Register-Tool -Id 'ate.statut' -Category 'Atelier' -Name 'Changer l''état d''un dossier' `
    -Inputs @(@{ Name = 'Dossier'; Prompt = 'N° de dossier ou nom du client (vide = le dernier)'; Default = '' },
              @{ Name = 'Statut'; Prompt = 'Nouvel état'; Default = 'En cours'; Choices = $script:DossierStatuts }) `
    -Description 'Reçu, en cours, en attente de pièce ou d''accord, prêt, rendu. Visible dans « Suivi des dossiers ».' -Action {
    param($p)
    $d = Get-DossierOrThrow $p.Dossier
    Set-DossierStatus $d ([string]$p.Statut)
    if ($p.Statut -eq 'Rendu') { [void](Stop-DossierChrono $d) }
    "$($d.Numero) — $($d.Client) : $($p.Statut)."
}

Register-Tool -Id 'ate.pret' -Category 'Atelier' -Name 'Prévenir le client que c''est prêt' `
    -Inputs @(@{ Name = 'Dossier'; Prompt = 'N° de dossier ou nom du client (vide = le dernier)'; Default = '' },
              @{ Name = 'Montant'; Prompt = 'Montant à régler, repris dans le message (facultatif)'; Default = '' },
              @{ Name = 'Canal'; Prompt = 'Envoyer par'; Default = 'SMS et e-mail'; Choices = @('SMS et e-mail', 'SMS', 'e-mail') }) `
    -Description 'Envoie un SMS (votre fournisseur, section Sms) et/ou un e-mail au client, arrête le chronomètre et passe le dossier à « Prêt ».' -Action {
    param($p)
    $d = Get-DossierOrThrow $p.Dossier
    $cfg = $script:Ctx.Config
    $amount = ''
    if ($p.Montant) { $amount = "$($p.Montant) $([string]$cfg.Devis.Devise)" }
    $tplS = if ($cfg.Sms -and $cfg.Sms.MessagePret) { [string]$cfg.Sms.MessagePret } else { 'Bonjour, votre ordinateur est prêt. {atelier} {telephone}' }
    $sent = 0
    if ($p.Canal -ne 'e-mail') {
        if (-not $d.Telephone) { 'Pas de téléphone dans le dossier : SMS non envoyé.' }
        else {
            $msg = Expand-MessageTemplate $tplS $d $(if ($amount) { (L 'Montant : {0}.') -f $amount } else { '' })
            try { Send-Sms -To $d.Telephone -Message $msg; $sent++ } catch { "SMS non envoyé : $($_.Exception.Message)" }
        }
    }
    if ($p.Canal -ne 'SMS') {
        if (-not $d.Email) { 'Pas d''e-mail dans le dossier : e-mail non envoyé.' }
        else {
            $tplE = if ($cfg.Sms -and $cfg.Sms.EmailPret) { [string]$cfg.Sms.EmailPret } else { $tplS }
            $body = Expand-MessageTemplate $tplE $d $(if ($amount) { (L 'Montant : {0}.') -f $amount } else { '' })
            $subject = Expand-MessageTemplate $(if ($cfg.Sms -and $cfg.Sms.ObjetPret) { [string]$cfg.Sms.ObjetPret } else { 'Votre ordinateur est prêt' }) $d ''
            if (Send-Mail -To $d.Email -Subject $subject -Body $body) { "E-mail envoyé à $($d.Email)."; $sent++ }
            else { 'E-mail non envoyé : réglages SMTP absents (section Email).' }
        }
    }
    [void](Stop-DossierChrono $d)
    Set-DossierStatus $d 'Prêt'
    "$($d.Numero) — $($d.Client) : prêt ($sent message(s) envoyé(s)), $(Format-Minutes (Get-DossierMinutes $d)) passées."
}

Register-Tool -Id 'ate.dossiers' -Category 'Atelier' -Name 'Suivi des dossiers' `
    -Inputs @(@{ Name = 'Filtre'; Prompt = 'Afficher'; Default = 'en cours'; Choices = @('en cours', 'tous') }) `
    -Description 'Appareils présents à l''atelier : état, ancienneté, temps passé. Les dossiers rendus sont masqués par défaut.' -Action {
    param($p)
    $all = @(Get-Dossiers)
    if (-not $all.Count) { return 'Aucun dossier. Créez-en un avec « Fiche de prise en charge ».' }
    $rows = foreach ($d in $all) {
        if ($p.Filtre -ne 'tous' -and $d.Statut -eq 'Rendu') { continue }
        if (-not $d.PSObject.Properties['Chrono']) { $d | Add-Member Chrono @() }
        [pscustomobject]@{
            Dossier = $d.Numero; Client = $d.Client; Materiel = $d.Materiel; Etat = $d.Statut
            Jours = [int]((Get-Date) - [datetime]$d.Date).TotalDays; Temps = Format-Minutes (Get-DossierMinutes $d)
        }
    }
    $rows | Format-TextTable -Property Dossier, Client, Materiel, Etat, Jours, Temps
    $old = @($rows | Where-Object { $_.Etat -eq 'Prêt' -and $_.Jours -gt 14 })
    if ($old.Count) { "$($old.Count) appareil(s) prêt(s) depuis plus de 2 semaines : pensez à relancer." }
}

Register-Tool -Id 'ate.contrats' -Category 'Atelier' -Name 'Contrats de maintenance' `
    -Description 'Liste des PC où la maintenance préventive est installée, avec la date d''anniversaire du contrat (à renouveler ou facturer).' -Action {
    param($p)
    $f = Join-Path (Get-ReportRoot) 'contrats.csv'
    if (-not (Test-Path $f)) { return 'Aucun contrat enregistré : ils s''ajoutent en installant la maintenance préventive chez un client.' }
    $rows = Import-Csv $f -Delimiter ';' -Encoding UTF8 | ForEach-Object {
        $start = [datetime]$_.Debut
        $next = $start
        while ($next -le (Get-Date).Date) { $next = $next.AddYears(1) }
        [pscustomobject]@{ Client = $_.Client; PC = $_.Ordinateur; Debut = $start.ToString('dd/MM/yyyy'); Echeance = $next.ToString('dd/MM/yyyy')
                           Jours = [int]($next - (Get-Date).Date).TotalDays; Frequence = $_.Frequence; Retire = $_.Retire }
    }
    $rows | Sort-Object Jours | Format-TextTable -Property Client, PC, Debut, Echeance, Jours, Frequence, Retire
    $soon = @($rows | Where-Object { -not $_.Retire -and $_.Jours -le 30 })
    if ($soon.Count) { "$($soon.Count) contrat(s) arrivent à échéance dans les 30 jours." }
}

Register-Tool -Id 'ate.licence' -Category 'Atelier' -Name 'Licence d''Atelys' `
    -Inputs @(@{ Name = 'Cle'; Prompt = 'Clé de licence à activer (vide = afficher l''état)'; Default = '' }) `
    -Description 'Affiche l''état de la licence ou active une nouvelle clé.' -Action {
    param($p)
    if ($p.Cle) {
        $i = Install-AtelysLicence ([string]$p.Cle)
        "Licence activée pour $($i.Atelier)$(if ($i.Expire) { " jusqu'au $(([datetime]$i.Expire).ToString('dd/MM/yyyy'))" })."
    }
    (Get-AtelysLicence).Texte
}

Register-Tool -Id 'ate.relances' -Category 'Atelier' -Name 'Relances clients' `
    -Inputs @(@{ Name = 'Action'; Prompt = 'Action'; Default = 'aperçu'; Choices = @('aperçu', 'envoyer') }) `
    -Description 'Demande d''avis 3 jours après la restitution, rappel de révision 12 mois après, contrats de maintenance à renouveler dans les 30 jours. « aperçu » liste sans rien envoyer.' -Action {
    param($p)
    $items = @(Get-FollowUps)
    if (-not $items.Count) { return 'Aucune relance à faire aujourd''hui.' }
    $label = @{ Avis = 'Demande d''avis'; Revision = 'Révision annuelle'; Contrat = 'Contrat à renouveler' }
    foreach ($i in $items) {
        if ($p.Action -eq 'envoyer') { Send-FollowUp $i }
        else { "$($label[$i.Type]) : $($i.Client)$(if ($i.Dossier) { " ($($i.Dossier))" }) — $($i.Quand.ToString('dd/MM/yyyy'))" }
    }
    if ($p.Action -ne 'envoyer') { "$($items.Count) relance(s). Relancez l'outil avec « envoyer » pour les envoyer." }
}

Register-Tool -Id 'ate.stats' -Category 'Atelier' -Name 'Statistiques de l''atelier' `
    -Description 'Chiffre d''affaires par mois, panier moyen, temps passé et chiffre d''affaires par heure travaillée, délai de réparation, pannes les plus fréquentes, efficacité des corrections.' -Action {
    param($p)
    $f = New-WorkshopStats
    Start-Process $f
    "Statistiques : $f"
}

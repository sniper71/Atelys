# Boîte à outils — atelier : prise en charge, notes, historique, logiciels

Register-Tool -Id 'ate.priseencharge' -Category 'Atelier' -Name 'Fiche de prise en charge' `
    -Inputs @(
        @{ Name = 'Client'; Prompt = 'Nom du client'; Default = '' },
        @{ Name = 'Telephone'; Prompt = 'Téléphone'; Default = '' },
        @{ Name = 'Materiel'; Prompt = 'Matériel déposé'; Default = '' },
        @{ Name = 'Probleme'; Prompt = 'Problème décrit par le client'; Default = '' },
        @{ Name = 'Accessoires'; Prompt = 'Accessoires laissés (chargeur, sacoche…)'; Default = '' },
        @{ Name = 'Etat'; Prompt = 'État extérieur (rayures, écran…)'; Default = '' },
        @{ Name = 'Plafond'; Prompt = 'Montant maximum accepté sans nouvel accord (€)'; Default = '' }
    ) -Description 'Bon de dépôt imprimable en deux exemplaires (atelier et client), avec numéro, date et signatures.' -Action {
    param($p)
    $dir = Join-Path (Get-ReportRoot) 'prises-en-charge'
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    $num = 'PEC-' + (Get-Date -Format 'yyyyMMdd-HHmm')
    $e = { param($t) ConvertTo-HtmlText $t }
    $shop = $script:Ctx.Config.Atelier
    $rows = ''
    foreach ($k in @(@('Client', 'Client'), @('Téléphone', 'Telephone'), @('Matériel', 'Materiel'), @('Problème décrit', 'Probleme'),
                     @('Accessoires', 'Accessoires'), @('État à la réception', 'Etat'), @('Plafond accepté', 'Plafond'))) {
        $v = [string]$p[$k[1]]
        if ($k[1] -eq 'Plafond' -and $v) { $v += ' € TTC' }
        $rows += "<tr><th>$(& $e $k[0])</th><td>$(& $e $v)</td></tr>"
    }
    $one = @"
<section><div class="h"><div><b>$(& $e ([string]$shop.Nom))</b><br>$(& $e ([string]$shop.Telephone)) $(& $e ([string]$shop.Email))</div>
<div style="text-align:right"><b>Bon de prise en charge</b><br>N° $num<br>$(Get-Date -Format 'dd/MM/yyyy HH:mm')</div></div>
<table>$rows</table>
<p class="s">Le client déclare avoir sauvegardé ses données ou accepte le risque de leur perte lors de l'intervention. Aucun travail dépassant le plafond indiqué ne sera réalisé sans son accord. Le matériel non retiré 3 mois après l'avis de fin de travaux pourra être considéré comme abandonné.</p>
<div class="sig"><div>Signature du client</div><div>Signature de l'atelier</div></div></section>
"@
    $html = @"
<!DOCTYPE html><html lang="fr"><head><meta charset="utf-8"><title>$num</title><style>
body{font-family:"Segoe UI",system-ui,sans-serif;color:#1d2433;margin:0;font-size:13px}section{padding:18px 28px;height:48vh;box-sizing:border-box}
section+section{border-top:2px dashed #98a2b3}.h{display:flex;justify-content:space-between;margin-bottom:10px}
table{width:100%;border-collapse:collapse}th,td{text-align:left;padding:5px 8px;border-bottom:1px solid #e4e7ec;vertical-align:top}th{width:26%;color:#667085}
.s{font-size:11px;color:#667085}.sig{display:flex;gap:40px;margin-top:22px}.sig div{flex:1;border-top:1px solid #1d2433;padding-top:4px}
@media print{section{height:50vh}}</style></head><body>$one$one</body></html>
"@
    $file = Join-Path $dir "$num.html"
    [System.IO.File]::WriteAllText($file, $html, (New-Object System.Text.UTF8Encoding $true))
    Start-Process $file
    "Fiche $num créée : $file (Ctrl+P pour imprimer)"
}

Register-Tool -Id 'ate.note' -Category 'Atelier' -Name 'Ajouter une note sur ce PC' `
    -Inputs @(@{ Name = 'Note'; Prompt = 'Note (elle apparaîtra dans les prochains rapports de ce PC)'; Default = '' }) `
    -Description 'Mémo technique attaché au PC (par son numéro de série) : mot de passe BIOS, pièce commandée, particularité…' -Action {
    param($p)
    Stop-IfCancelled $p.Note 'Note vide.'
    $f = Get-NotesPath
    New-Item -ItemType Directory -Force -Path (Split-Path $f) | Out-Null
    Add-Content -Path $f -Encoding UTF8 -Value "$(Get-Date -Format 'dd/MM/yyyy HH:mm') — $env:USERNAME — $($p.Note)"
    Get-Content $f -Encoding UTF8
}

Register-Tool -Id 'ate.historique' -Category 'Atelier' -Name 'Historique de ce PC' `
    -Description 'Révisions précédentes de ce PC (date, mode, technicien, mesures) et notes.' -Action {
    param($p)
    $h = Get-HistoryPath
    if (Test-Path $h) {
        foreach ($x in @(Get-Content $h -Raw -Encoding UTF8 | ConvertFrom-Json)) {
            $m = @($x.Snapshot.PSObject.Properties | ForEach-Object { "$($_.Name) $($_.Value)" }) -join ' · '
            "$(([datetime]$x.Date).ToString('dd/MM/yyyy')) — $($x.Mode) — $($x.Technicien) — $($x.Client)"
            "    $m"
        }
    }
    else { 'Aucune révision enregistrée pour ce PC.' }
    $n = Get-NotesPath
    if (Test-Path $n) { '--- Notes ---'; Get-Content $n -Encoding UTF8 }
}

Register-Tool -Id 'ate.logiciels' -Category 'Atelier' -Name 'Liste des logiciels installés' `
    -Description 'Nom, version, éditeur, date d''installation ; enregistrée en CSV (pour comparer avant/après ou réinstaller sur un nouveau PC).' -Action {
    param($p)
    $keys = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
            'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*'
    $apps = Get-ItemProperty $keys -ErrorAction SilentlyContinue |
        Where-Object { $_.PSObject.Properties['DisplayName'] -and $_.DisplayName -and -not ($_.PSObject.Properties['SystemComponent'] -and $_.SystemComponent -eq 1) } |
        ForEach-Object {
            [pscustomobject]@{
                Nom = $_.DisplayName
                Version = if ($_.PSObject.Properties['DisplayVersion']) { $_.DisplayVersion } else { '' }
                Editeur = if ($_.PSObject.Properties['Publisher']) { $_.Publisher } else { '' }
                Installe = if ($_.PSObject.Properties['InstallDate']) { $_.InstallDate } else { '' }
            }
        } | Sort-Object Nom -Unique
    $csv = Join-Path $env:PUBLIC "Documents\Logiciels-$env:COMPUTERNAME-$(Get-Date -Format 'yyyyMMdd').csv"
    $apps | Export-Csv -Path $csv -NoTypeInformation -Encoding UTF8 -Delimiter ';'
    $apps | Format-TextTable -Property Nom, Version, Editeur
    "$(@($apps).Count) logiciels — liste enregistrée : $csv"
}

Register-Tool -Id 'ate.chercher' -Category 'Atelier' -Name 'Chercher un logiciel à installer' `
    -Inputs @(@{ Name = 'Nom'; Prompt = 'Nom du logiciel'; Default = '' }) `
    -Description 'Recherche dans le catalogue winget et donne l''identifiant à utiliser avec « Installer un logiciel ».' -Action {
    param($p)
    Stop-IfCancelled $p.Nom 'Nom manquant.'
    $wg = Find-Winget
    if (-not $wg) { throw 'winget introuvable' }
    (Invoke-External -FilePath $wg -Arguments "search `"$($p.Nom)`" --accept-source-agreements --disable-interactivity" -TimeoutMinutes 3 -OutputEncoding UTF8).Output -split "`r?`n" |
        Where-Object { $_.Trim() -and $_ -notmatch '^[\s\-\\|/]+$' } | Select-Object -First 25
}

Register-Tool -Id 'ate.installer' -Category 'Atelier' -Name 'Installer un logiciel' `
    -Inputs @(@{ Name = 'Id'; Prompt = 'Identifiant winget (ex. : VideoLAN.VLC) ou nom d''un pack'; Default = '' }) `
    -Description 'Installe un logiciel du catalogue winget, ou tout un pack du profil (Essentiel, Senior…), silencieusement.' -Action {
    param($p)
    Stop-IfCancelled $p.Id 'Identifiant manquant.'
    $wg = Find-Winget
    if (-not $wg) { throw 'winget introuvable' }
    $ids = @([string]$p.Id)
    $packProp = $script:Ctx.Config.Packs.PSObject.Properties[[string]$p.Id]
    if ($packProp) { $ids = @($packProp.Value); "Pack $($p.Id) : $($ids -join ', ')" }
    foreach ($id in $ids) {
        $r = Invoke-External -FilePath $wg -TimeoutMinutes 30 -OutputEncoding UTF8 -Arguments `
            "install --id $id -e --silent --accept-package-agreements --accept-source-agreements --disable-interactivity"
        "$id : $(if ($r.ExitCode -eq 0) { 'installé' } else { "échec ou déjà installé (code $($r.ExitCode))" })"
    }
}

Register-Tool -Id 'ate.tableau' -Category 'Atelier' -Name 'Tableau de bord de l''atelier' -Kind Lancer `
    -Description 'Toutes les révisions enregistrées, avec les problèmes les plus fréquents.' -Action {
    param($p)
    Start-Process (New-Dashboard)
}

Register-Tool -Id 'ate.cle' -Category 'Atelier' -Name 'Préparer la clé pour travailler hors ligne' `
    -Description 'Télécharge KVRT et AdwCleaner dans le dossier tools (à refaire chaque semaine).' -Action {
    param($p)
    Initialize-OfflineKit
}

Register-Tool -Id 'ate.rapports' -Category 'Atelier' -Name 'Ouvrir le dossier des rapports' -Kind Lancer `
    -Description 'Rapports, historiques, fiches de prise en charge.' -Action {
    param($p)
    $d = Get-ReportRoot
    New-Item -ItemType Directory -Force -Path $d | Out-Null
    Start-Process explorer.exe $d
}

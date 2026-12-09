# Étape 8 — Revente : fiche pour l'acheteur, attestation, réinitialisation avec effacement

function Get-ResaleFacts {
    $cs = Get-CimInstance Win32_ComputerSystem
    $os = Get-CimInstance Win32_OperatingSystem
    $cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
    $gpu = @(Get-CimInstance Win32_VideoController | Where-Object { $_.Name -notmatch 'Basic|Remote|Virtual' } | Select-Object -ExpandProperty Name)
    $screen = Get-CimInstance Win32_VideoController | Where-Object { $_.CurrentHorizontalResolution } | Select-Object -First 1
    $disks = @(Get-PhysicalDisk | ForEach-Object {
        $r = $_ | Get-StorageReliabilityCounter -ErrorAction SilentlyContinue
        $w = if ($r -and $null -ne $r.Wear) { ", usure $($r.Wear) %" } else { '' }
        "$($_.MediaType) $(Format-Size $_.Size) — $($_.HealthStatus)$w"
    })
    $f = [ordered]@{
        'Modèle'           = "$($cs.Manufacturer) $($cs.Model)".Trim()
        'Processeur'       = $cpu.Name.Trim()
        'Mémoire vive'     = Format-Size $cs.TotalPhysicalMemory
        'Stockage'         = $disks -join ' ; '
        'Carte graphique'  = $gpu -join ' ; '
        'Écran (résolution actuelle)' = if ($screen) { "$($screen.CurrentHorizontalResolution) × $($screen.CurrentVerticalResolution)" } else { '' }
        'Système'          = "$($os.Caption)"
    }
    foreach ($k in 'Licence Windows', 'Batterie', 'Compatible Windows 11', 'Vitesse du disque système', 'Écrans bleus (30 j)', 'Sécurité matérielle') {
        if ($script:Ctx.Inventory.Contains($k)) { $f[$k] = $script:Ctx.Inventory[$k] }
    }
    return $f
}

Register-Task -Id 'revente.fiche' -Stage 8 -Presets 'Revente' -ReadOnly -Name 'Fiche technique pour l''acheteur' `
    -Description 'Crée une fiche claire (configuration, état du disque et de la batterie, licence, compatibilité Windows 11) à joindre à l''annonce.' -Action {
    $facts = Get-ResaleFacts
    $e = { param($t) ConvertTo-HtmlText $t }
    $rows = ($facts.Keys | ForEach-Object { "<tr><th>$(& $e $_)</th><td>$(& $e $facts[$_])</td></tr>" }) -join "`n"
    $shop = [string]$script:Ctx.Config.Atelier.Nom
    $html = @"
<!DOCTYPE html><html lang="fr"><head><meta charset="utf-8"><title>Fiche technique — $(& $e $facts['Modèle'])</title>
<style>body{font-family:"Segoe UI",system-ui,sans-serif;max-width:760px;margin:40px auto;color:#1d2433}
h1{margin:0 0 4px}table{width:100%;border-collapse:collapse;margin-top:20px}th,td{text-align:left;padding:10px;border-bottom:1px solid #e4e7ec;vertical-align:top}
th{width:36%;color:#667085;font-weight:600}.muted{color:#667085;font-size:13px}</style></head><body>
<h1>$(& $e $facts['Modèle'])</h1><div class="muted">Fiche établie le $(Get-Date -Format 'dd/MM/yyyy')$(if ($shop) { " par $(& $e $shop)" }) à partir des mesures de l'ordinateur.</div>
<table>$rows</table>
<p class="muted">L'état du disque et de la batterie est celui mesuré ce jour par l'ordinateur lui-même.</p>
</body></html>
"@
    $path = Join-Path $script:Ctx.ReportDir 'fiche-revente.html'
    [System.IO.File]::WriteAllText($path, $html, (New-Object System.Text.UTF8Encoding $true))
    'Fiche créée : fiche-revente.html'
}

Register-Task -Id 'revente.verifications' -Stage 8 -Presets 'Revente' -ReadOnly -Name 'Vérifications avant effacement' `
    -Description 'Comptes Microsoft liés, Localiser mon appareil, BitLocker, fichiers encore présents : la liste de ce que le vendeur doit faire avant l''effacement.' -Action {
    $todo = @()
    $msa = @(Get-ChildItem 'HKCU:\Software\Microsoft\IdentityCRL\StoredIdentities' -ErrorAction SilentlyContinue | ForEach-Object { $_.PSChildName })
    if ($msa.Count) { $todo += "Retirer l'appareil du compte Microsoft ($($msa -join ', ')) sur account.microsoft.com/devices" }
    $fmd = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\MdmCommon\SettingValues' -ErrorAction SilentlyContinue
    if ($fmd -and $fmd.PSObject.Properties['LocationSyncEnabled'] -and $fmd.LocationSyncEnabled -eq 1) { $todo += 'Désactiver « Localiser mon appareil »' }
    $bl = Get-BitLockerVolume -MountPoint $env:SystemDrive -ErrorAction SilentlyContinue
    if ($bl -and $bl.ProtectionStatus -eq 'On') { $todo += 'BitLocker actif : la réinitialisation avec nettoyage du lecteur efface tout, aucune action requise' }
    $big = 0
    foreach ($p in Get-UserProfiles) {
        foreach ($f in 'Documents', 'Pictures', 'Desktop', 'Videos') { $big += Get-FolderSize (Join-Path $p $f) }
    }
    if ($big -gt 50MB) { $todo += "Il reste $(Format-Size $big) de documents personnels : vérifier que le vendeur les a récupérés" }
    $todo += 'Se déconnecter des comptes (navigateurs, Office, Steam…) et retirer les licences transférables'
    foreach ($t in $todo) { Add-Finding -Severity Attention -Title "Avant revente : $t" }
    "$($todo.Count) point(s) à vérifier"
}

Register-Task -Id 'revente.reinitialisation' -Stage 8 -Presets 'Revente' -Name 'Réinitialisation avec effacement des données' `
    -Description 'Crée l''attestation de préparation puis ouvre la réinitialisation de Windows. Choisir « Supprimer tout » puis « Nettoyer le lecteur » : Windows demande lui-même confirmation.' -Action {
    $tech = [string]$script:Ctx.Technician
    $att = Join-Path $script:Ctx.ReportDir 'attestation-preparation.html'
    $e = { param($t) ConvertTo-HtmlText $t }
    $facts = Get-ResaleFacts
    $shop = [string]$script:Ctx.Config.Atelier.Nom
    $html = @"
<!DOCTYPE html><html lang="fr"><head><meta charset="utf-8"><title>Attestation de préparation</title>
<style>body{font-family:"Segoe UI",system-ui,sans-serif;max-width:760px;margin:40px auto;color:#1d2433;line-height:1.5}
.box{border:1px solid #e4e7ec;border-radius:8px;padding:16px 20px;margin:20px 0}.sign{display:flex;gap:40px;margin-top:48px}.sign div{flex:1;border-top:1px solid #1d2433;padding-top:6px}</style></head><body>
<h1>Attestation de préparation à la revente</h1>
<div class="box"><b>Ordinateur :</b> $(& $e $facts['Modèle']) — n° de série $(& $e $script:Ctx.Inventory['Numéro de série'])<br>
<b>Stockage :</b> $(& $e $facts['Stockage'])</div>
<p>Le $(Get-Date -Format 'dd/MM/yyyy à HH:mm'), $(if ($shop) { & $e $shop } else { 'le technicien soussigné' }) a lancé sur cet ordinateur
la réinitialisation de Windows avec l'option « Supprimer tout » et le nettoyage du lecteur, qui réécrit l'espace de stockage
afin que les données précédentes ne puissent plus être récupérées par des moyens courants.</p>
<p>Le technicien certifie avoir vérifié la fin de l'opération : ☐ oui</p>
<div class="sign"><div>Le technicien $(& $e $tech)</div><div>Le client</div></div>
</body></html>
"@
    Invoke-Change 'Création de l''attestation et ouverture de la réinitialisation de Windows' {
        [System.IO.File]::WriteAllText($att, $html, (New-Object System.Text.UTF8Encoding $true))
        Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\systemreset.exe') -ArgumentList '-factoryreset'
    } | Out-Null
    Add-Finding -Severity Info -Title 'Réinitialisation ouverte : choisir « Supprimer tout » puis « Modifier les paramètres » > « Nettoyer le lecteur : Oui ».' `
        -Advice 'Copiez le dossier du rapport sur votre clé AVANT de confirmer : il sera effacé avec le reste.'
    'Attestation créée, réinitialisation ouverte'
}

# Diagnostics utiles à la fiche de revente
Add-TaskPreset -Preset 'Revente' -Ids @('prep.inventaire', 'prep.disques', 'prep.batterie', 'prep.evenements', 'diag.vitesse', 'sec.windows', 'sec.chiffrement', 'sec.compat11')

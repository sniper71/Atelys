# Boîte à outils — atelier : prise en charge, notes, historique, logiciels

# La fiche de prise en charge (dossiers, étiquette, chronomètre) est dans 9-Dossiers.ps1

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

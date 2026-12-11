# Atelys — mode console (menus, confirmation, fin d'intervention)

function Show-Banner {
    Clear-Host
    Write-Host ''
    Write-Host '  ===============================================================' -ForegroundColor DarkCyan
    Write-Host '   ATELYS  —  la suite d''intervention des techniciens Windows' -ForegroundColor Cyan
    Write-Host "   $env:COMPUTERNAME  ·  $(Get-Date -Format 'dd/MM/yyyy HH:mm')" -ForegroundColor DarkGray
    Write-Host '  ===============================================================' -ForegroundColor DarkCyan
    Write-Host ''
}

function Show-StartChoice {
    Show-Banner
    Write-Host '   Comment voulez-vous travailler ?'
    Write-Host ''
    Write-Host '     [G]  Interface graphique   (cases à cocher, suivi en direct)'
    Write-Host '     [C]  Console               (menus au clavier, idéal à distance)'
    Write-Host '     [B]  Boîte à outils        (dépannages manuels, directement)'
    Write-Host '     [Q]  Quitter'
    Write-Host ''
    while ($true) {
        $k = (Read-Host '   Votre choix').Trim().ToUpper()
        if ($k -in 'G', 'C', 'B', 'Q', '1', '2') {
            if ($k -eq '1') { return 'G' }
            if ($k -eq '2') { return 'C' }
            return $k
        }
    }
}

function Select-TasksInteractive {
    param([object[]]$Initial)
    $all = Get-AtelysTasks
    $on = @{}
    foreach ($t in $Initial) { $on[$t.Id] = $true }
    while ($true) {
        Show-Banner
        Write-Host '   Tapez les numéros à cocher/décocher (ex. : 3 7 12), puis Entrée. [V] valider, [A] annuler.' -ForegroundColor Gray
        $i = 0
        $stage = -1
        foreach ($t in $all) {
            $i++
            if ($t.Stage -ne $stage) { $stage = $t.Stage; Write-Host "`n   $($t.StageName)" -ForegroundColor Cyan }
            $mark = if ($on[$t.Id]) { '[x]' } else { '[ ]' }
            $ro = if ($t.ReadOnly) { ' (audit)' } else { '' }
            Write-Host ('    {0,3}. {1} {2}{3}' -f $i, $mark, $t.Name, $ro)
        }
        Write-Host ''
        $in = (Read-Host '   ').Trim().ToUpper()
        if ($in -eq 'V') { return @($all | Where-Object { $on[$_.Id] }) }
        if ($in -eq 'A') { return $null }
        foreach ($n in ($in -split '[\s,;]+')) {
            $num = 0
            if ([int]::TryParse($n, [ref]$num) -and $num -ge 1 -and $num -le $all.Count) {
                $id = $all[$num - 1].Id
                $on[$id] = -not $on[$id]
            }
        }
    }
}

function Show-ConsoleMenu {
    param([string]$Profile)
    $dry = $false
    $noReboot = $false
    $profiles = @('Standard') + @(Get-ClientProfiles)
    $prof = if ($Profile -and $profiles -contains $Profile) { $Profile } else { 'Standard' }
    $packs = @('Aucun') + @($script:Ctx.Config.Packs.PSObject.Properties.Name)
    $pack = 'Aucun'
    $pick = {
        param($preset)
        $list = Edit-TaskListForProfile -TaskList (Get-AtelysTasks -Preset $preset) -Profile $prof
        $pk = if ($pack -eq 'Aucun') { '' } else { $pack }
        return @{ Label = $preset; Tasks = $list; DryRun = $dry; NoReboot = $noReboot; Profile = $prof; Pack = $pk }
    }
    while ($true) {
        Show-Banner
        $count = @{}
        foreach ($p in $script:Presets) { $count[$p] = @(Edit-TaskListForProfile -TaskList (Get-AtelysTasks -Preset $p) -Profile $prof).Count }
        Write-Host '   Que faut-il faire sur ce PC ?'
        Write-Host ''
        Write-Host "     [1]  Rapide        $($count['Rapide']) tâches  · environ 30 à 60 min"
        Write-Host '                        nettoyage, débloat, Defender rapide, SFC, mises à jour'
        Write-Host "     [2]  Complet       $($count['Complet']) tâches  · 2 à 4 h"
        Write-Host '                        tout, dont DISM, analyse complète, KVRT, AdwCleaner, vitesse du disque'
        Write-Host "     [3]  Audit         $($count['Audit']) tâches  · 5 min, aucune modification"
        Write-Host "     [4]  Revente       $($count['Revente']) tâches  · fiche acheteur, vérifications, effacement"
        Write-Host '     [5]  Personnalisé  choisir les tâches une par une'
        Write-Host "     [6]  Mise en service $($count['MiseEnService']) tâches  · PC neuf prêt à livrer (compte, réglages, logiciels)"
        Write-Host '     [D]  Dépannage par symptôme  (« PC lent », « pas d''Internet », « écran bleu »…)'
        Write-Host ''
        $s1 = if ($dry) { 'OUI' } else { 'non' }
        $s2 = if ($noReboot) { 'non' } else { 'oui' }
        Write-Host "     [P]  Type de client : $prof" -ForegroundColor Magenta
        Write-Host "     [K]  Pack de logiciels à installer : $pack" -ForegroundColor Magenta
        Write-Host "     [S]  Simulation (montrer sans rien modifier) : $s1" -ForegroundColor Magenta
        Write-Host "     [R]  Redémarrer et reprendre seul si nécessaire : $s2" -ForegroundColor Magenta
        Write-Host '     [B]  BOÎTE À OUTILS  (dépannages manuels : réseau, comptes, réparations, atelier…)' -ForegroundColor Cyan
        Write-Host '     [T]  Tableau de bord    [U]  Préparer la clé hors ligne    [L]  Lister    [Q]  Quitter'
        Write-Host ''
        $k = (Read-Host '   Votre choix').Trim().ToUpper()
        switch ($k) {
            '1' { return (& $pick 'Rapide') }
            '2' { return (& $pick 'Complet') }
            '3' { return (& $pick 'Audit') }
            '4' { return (& $pick 'Revente') }
            '6' { return (& $pick 'MiseEnService') }
            '5' {
                $sel = Select-TasksInteractive -Initial (Edit-TaskListForProfile -TaskList (Get-AtelysTasks -Preset Rapide) -Profile $prof)
                if ($sel) {
                    $pk = if ($pack -eq 'Aucun') { '' } else { $pack }
                    return @{ Label = 'Personnalisé'; Tasks = $sel; DryRun = $dry; NoReboot = $noReboot; Profile = $prof; Pack = $pk }
                }
            }
            'P' {
                $prof = $profiles[([array]::IndexOf($profiles, $prof) + 1) % $profiles.Count]
                $def = (Get-ProfileTaskEdits $prof).Pack
                if ($def -and $packs -contains $def) { $pack = $def }
            }
            'K' { $pack = $packs[([array]::IndexOf($packs, $pack) + 1) % $packs.Count] }
            'D' {
                $syms = @(Get-Symptoms)
                Write-Host ''
                for ($i = 0; $i -lt $syms.Count; $i++) { Write-Host ("     [{0,2}]  {1}" -f ($i + 1), $syms[$i].Nom) }
                $c = (Read-Host '   Quel symptôme ? (Entrée = retour)').Trim()
                $n = 0
                if ([int]::TryParse($c, [ref]$n) -and $n -ge 1 -and $n -le $syms.Count) {
                    $s = $syms[$n - 1]
                    Write-Host ''
                    Write-Host '   Pistes à garder en tête :' -ForegroundColor Cyan
                    foreach ($pi in @($s.Pistes)) { Write-Host "     - $pi" -ForegroundColor Gray }
                    $pk = if ($pack -eq 'Aucun') { '' } else { $pack }
                    $list = Edit-TaskListForProfile -TaskList (Get-AtelysTasks -Ids @($s.Taches)) -Profile $prof
                    return @{ Label = (Get-SymptomLabel $s.Nom); Tasks = $list; DryRun = $dry; NoReboot = $noReboot; Profile = $prof; Pack = $pk }
                }
            }
            'S' { $dry = -not $dry }
            'R' { $noReboot = -not $noReboot }
            'T' { Start-Process (New-Dashboard) }
            'B' { Show-ToolboxConsole }
            'U' { Initialize-OfflineKit; Read-Host '   Entrée pour revenir' | Out-Null }
            'L' {
                Get-AtelysTasks | Format-Table @{ n = 'Identifiant'; e = { $_.Id } }, @{ n = 'Tâche'; e = { $_.Name } },
                    @{ n = 'Modes'; e = { $_.Presets -join ', ' } } -AutoSize | Out-String -Width 160 | Write-Host
                Read-Host '   Entrée pour revenir' | Out-Null
            }
            'Q' { return $null }
        }
    }
}

function Show-ToolboxConsole {
    while ($true) {
        Show-Banner
        Write-Host '   BOÎTE À OUTILS' -ForegroundColor Cyan
        Write-Host ''
        $cats = @($script:ToolCategories | Where-Object { (Get-Tools -Category $_).Count })
        for ($i = 0; $i -lt $cats.Count; $i++) { Write-Host ("     [{0}]  {1}  ({2} outils)" -f ($i + 1), $cats[$i], (Get-Tools -Category $cats[$i]).Count) }
        Write-Host '     [R]  Retour'
        Write-Host ''
        $k = (Read-Host '   Catégorie').Trim().ToUpper()
        if ($k -eq 'R' -or -not $k) { return }
        $n = 0
        if (-not [int]::TryParse($k, [ref]$n) -or $n -lt 1 -or $n -gt $cats.Count) { continue }
        $cat = $cats[$n - 1]
        while ($true) {
            Show-Banner
            Write-Host "   BOÎTE À OUTILS › $cat" -ForegroundColor Cyan
            Write-Host ''
            $tools = @(Get-Tools -Category $cat)
            for ($i = 0; $i -lt $tools.Count; $i++) {
                Write-Host ("     [{0,2}]  {1}" -f ($i + 1), $tools[$i].Name)
                Write-Host ("            {0}" -f $tools[$i].Description) -ForegroundColor DarkGray
            }
            Write-Host '     [R]   Retour'
            Write-Host ''
            $t = (Read-Host '   Outil').Trim().ToUpper()
            if ($t -eq 'R' -or -not $t) { break }
            $m = 0
            if (-not [int]::TryParse($t, [ref]$m) -or $m -lt 1 -or $m -gt $tools.Count) { continue }
            $tool = $tools[$m - 1]
            if ($tool.Confirm) {
                $ok = (Read-Host "   $($tool.Confirm) (O/N)").Trim().ToUpper()
                if ($ok -ne 'O') { continue }
            }
            $params = Read-ToolInputsConsole $tool
            Write-Host ''
            Invoke-Tool -Id $tool.Id -Params $params
            Write-Host ''
            Read-Host '   Entrée pour continuer' | Out-Null
        }
    }
}

function Confirm-Run {
    param([object[]]$Tasks, [string]$Label)
    Write-Host ''
    Write-Host "   Mode $Label : $($Tasks.Count) tâche(s)." -ForegroundColor Cyan
    if ($script:Ctx.DryRun) { Write-Host '   SIMULATION : rien ne sera modifié.' -ForegroundColor Magenta }
    if (-not $script:Ctx.NoReboot -and -not $script:Ctx.DryRun) {
        Write-Host '   Le PC pourra redémarrer seul ; Atelys reprendra après la reconnexion.' -ForegroundColor DarkGray
    }
    Write-Host '   Pensez à brancher le portable sur secteur et à fermer les navigateurs.' -ForegroundColor DarkGray
    Write-Host ''
    if (-not $script:Ctx.Client) { $script:Ctx.Client = (Read-Host '   Nom du client (Entrée pour passer)').Trim() }
    if ($Label -eq 'MiseEnService') {
        if (-not $script:Ctx.NewPcName) { $script:Ctx.NewPcName = (Read-Host '   Nouveau nom du PC (Entrée pour garder le nom actuel)').Trim() }
        if (-not $script:Ctx.ClientAccount) {
            $script:Ctx.ClientAccount = (Read-Host '   Compte à créer pour le client (Entrée pour aucun)').Trim()
            if ($script:Ctx.ClientAccount) {
                $sec = Read-Host '   Mot de passe de ce compte (Entrée pour aucun)' -AsSecureString
                $script:Ctx.ClientPassword = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec))
            }
        }
    }
    if (-not $script:Ctx.EmailClient -and $script:Ctx.Config.Email.Serveur) {
        $script:Ctx.EmailClient = (Read-Host '   E-mail du client pour lui envoyer le compte rendu (Entrée pour passer)').Trim()
    }
    $k = (Read-Host '   Lancer ? (O/N)').Trim().ToUpper()
    return ($k -eq 'O' -or $k -eq 'Y')
}

function Complete-Atelys {
    param([string]$Technician, [switch]$Interactive)
    $script:Ctx.Technician = $Technician
    Add-SymptomFindings
    Save-FixOutcomes
    # Mesures « après » si la tâche dédiée n'a pas tourné (pour le comparatif du compte rendu)
    if (-not $script:Ctx.DryRun -and $script:Ctx.Metrics.ContainsKey('Programmes au démarrage') -and
        -not $script:Ctx.Metrics['Programmes au démarrage'].ContainsKey('Après')) { Measure-PcState 'Après' }
    $quote = New-Quote
    $fixes = @(Save-FixProposals)
    $clientReport = New-ClientReport
    $html = New-AtelysReport -Technician $Technician -Mode $script:Ctx.Mode
    Save-History
    # PDF des documents remis au client (plus propre en pièce jointe et à l'archivage)
    $clientPdf = $null; $quotePdf = $null
    if (-not $script:Ctx.MaintenanceRun) {
        $clientPdf = ConvertTo-Pdf -Html $clientReport
        if ($quote) { $quotePdf = ConvertTo-Pdf -Html $quote }
    }
    $attach = @($(if ($clientPdf) { $clientPdf } else { $clientReport }))
    if ($quote -and $script:Ctx.Config.Email.JoindreDevis) { $attach += $(if ($quotePdf) { $quotePdf } else { $quote }) }
    if (-not $script:Ctx.MaintenanceRun) { Send-ClientEmail -Attachments $attach }   # avant le rapatriement : pièces jointes encore en place
    if ($script:Ctx.Portable) {
        # Reprise depuis la copie locale : on rapatrie les rapports sur la clé, puis le lien pointe vers la clé
        Sync-PortableReports
        $onKey = Find-PortableReportRoot $script:Ctx.Portable
        if ($onKey -and (Test-Path (Join-Path $onKey "$($script:Ctx.SessionId)\rapport.html"))) {
            $html = Join-Path $onKey "$($script:Ctx.SessionId)\rapport.html"
        }
    }
    if ($script:Ctx.MaintenanceRun) { Send-MaintenanceAlert -ReportPath $html }
    else { Send-AtelysNotification -ReportPath $html }
    Clear-Resume
    Write-ProgressEvent @{ t = 'done'; report = $html; reboot = $script:Ctx.RebootPending }
    $res = $script:Ctx.Results
    $n = { param($s) @($res | Where-Object Status -eq $s).Count }
    Write-Host ''
    Write-Host '  ===============================================================' -ForegroundColor DarkCyan
    Write-Host "   Terminé : $(& $n 'OK') OK, $(& $n 'Avertissement') avertissement(s), $(& $n 'Erreur') erreur(s), $(& $n 'Ignoré') ignorée(s)"
    Write-Host "   Espace libéré : $(Format-Size $script:Ctx.BytesFreed)"
    Write-Host "   Rapport : $html" -ForegroundColor Green
    Write-Host '  ===============================================================' -ForegroundColor DarkCyan
    if (-not $Interactive) { return }
    Start-Process $html
    if ($fixes.Count) { Show-FixesConsole -Proposals $fixes }
    if ($script:Ctx.Dossier -and -not $script:Ctx.DryRun) {
        if ((Read-Host "   Prévenir le client que c'est prêt (dossier $($script:Ctx.Dossier), SMS et/ou e-mail) ? (O/N)").Trim().ToUpper() -eq 'O') {
            $t = Get-Tools -Id 'ate.pret' | Select-Object -First 1
            $amount = Read-Host '   Montant à régler (Entrée = ne pas l''indiquer)'
            try { & $t.Action @{ Dossier = $script:Ctx.Dossier; Montant = $amount; Canal = 'SMS et e-mail' } | ForEach-Object { Write-Host "   $_" } }
            catch { Write-Host "   $($_.Exception.Message)" -ForegroundColor Yellow }
        }
    }
    if ($script:Ctx.RebootPending -and -not $script:Ctx.DryRun) {
        $k = (Read-Host '   Un redémarrage est nécessaire. Redémarrer maintenant ? (O/N)').Trim().ToUpper()
        if ($k -eq 'O') { Restart-Computer -Force }
    }
}

function Show-FixesConsole {
    <# Après une révision : propose d'appliquer tout de suite les corrections trouvées. #>
    param([object[]]$Proposals)
    $act = @($Proposals | Where-Object { $_.Genre -ne 'Conseil' })
    Write-Host ''
    Write-Host "   CORRECTIONS PROPOSÉES ($($Proposals.Count))" -ForegroundColor Cyan
    for ($i = 0; $i -lt $act.Count; $i++) {
        $p = $act[$i]
        $tag = @{ Sur = 'sûre'; AValider = 'à valider'; Manuel = 'saisie requise' }[[string]$p.Genre]
        $col = @{ Sur = 'Green'; AValider = 'Yellow'; Manuel = 'Gray' }[[string]$p.Genre]
        $memo = if ($p.PSObject.Properties['Memoire'] -and $p.Memoire) { " · $($p.Memoire)" } else { '' }
        Write-Host ("     [{0,2}]  {1}  ({2}{3})" -f ($i + 1), $p.Nom, $tag, $memo) -ForegroundColor $col
        Write-Host "           pour : $(@($p.Constats)[0])$(if (@($p.Constats).Count -gt 1) { " (+$(@($p.Constats).Count - 1))" })" -ForegroundColor DarkGray
    }
    foreach ($p in @($Proposals | Where-Object Genre -eq 'Conseil')) { Write-Host "     ·    $($p.Nom) — $($p.Explication)" -ForegroundColor DarkGray }
    if (-not $act.Count) { return }
    Write-Host ''
    $k = (Read-Host '   Appliquer ? [T] toutes les sûres, numéros séparés par des virgules, Entrée = rien').Trim().ToUpper()
    if (-not $k) { return }
    $ids = @()
    if ($k -eq 'T') { $ids = @($act | Where-Object Genre -eq 'Sur' | ForEach-Object { $_.Id }) }
    else {
        foreach ($n in $k -split '[,; ]+') {
            $x = 0
            if ([int]::TryParse($n, [ref]$x) -and $x -ge 1 -and $x -le $act.Count) { $ids += $act[$x - 1].Id }
        }
    }
    if (-not $ids.Count) { return }
    Start-FixSession -Ids $ids
}

function Start-FixSession {
    <# Lance une session de corrections dans une nouvelle fenêtre (nouveau rapport « Corrections »). #>
    param([string[]]$Ids, [string]$ProgressFile)
    $exe = Join-Path $PSHOME 'powershell.exe'
    $a = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$(Join-Path $script:Ctx.Root 'Atelys.ps1')`"", '-Corriger', ($Ids -join ','),
           '-SansMiseAJour', '-Technicien', "`"$($script:Ctx.Technician)`"")
    if ($script:Ctx.Client) { $a += @('-Client', "`"$($script:Ctx.Client)`"") }
    if ($ProgressFile) { $a += @('-Auto', '-FichierProgression', "`"$ProgressFile`"") }
    if ($ProgressFile) { return (Start-Process -FilePath $exe -ArgumentList $a -WindowStyle Hidden -PassThru) }
    Start-Process -FilePath $exe -ArgumentList $a
}

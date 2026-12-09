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
    $clientReport = New-ClientReport
    $quote = New-Quote
    $html = New-AtelysReport -Technician $Technician -Mode $script:Ctx.Mode
    Save-History
    $attach = @($clientReport)
    if ($quote -and $script:Ctx.Config.Email.JoindreDevis) { $attach += $quote }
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
    if ($script:Ctx.RebootPending -and -not $script:Ctx.DryRun) {
        $k = (Read-Host '   Un redémarrage est nécessaire. Redémarrer maintenant ? (O/N)').Trim().ToUpper()
        if ($k -eq 'O') { Restart-Computer -Force }
    }
}

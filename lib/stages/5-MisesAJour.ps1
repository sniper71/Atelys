# Étape 5 — Mises à jour : Windows, logiciels (winget), applications du Store

function Find-Winget {
    $cmd = Get-Command winget.exe -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    # En session administrateur, l'alias winget n'est pas toujours dans le PATH
    $hit = Get-ChildItem "$env:ProgramFiles\WindowsApps\Microsoft.DesktopAppInstaller_*_x64__8wekyb3d8bbwe\winget.exe" -ErrorAction SilentlyContinue |
        Sort-Object FullName -Descending | Select-Object -First 1
    if ($hit) { return $hit.FullName }
    return $null
}

function Get-WingetUpgradeCount {
    param([string]$Winget)
    $r = Invoke-External -FilePath $Winget -Arguments 'upgrade --accept-source-agreements --disable-interactivity' -TimeoutMinutes 5 -OutputEncoding UTF8
    if ($r.Output -match '(\d+)\s+(upgrades? available|mises? à niveau disponibles?|mise à niveau disponible)') { return [int]$Matches[1] }
    if ($r.Output -match '(?i)(no installed package|aucun package install|aucune mise à niveau)') { return 0 }
    return -1
}

Register-Task -Id 'update.windows' -Stage 5 -Name 'Windows Update' `
    -Description 'Recherche et installe les mises à jour Windows (hors mises à jour de version et préversions). Redémarre et reprend si nécessaire.' -Action {
    $cfg = $script:Ctx.Config.MisesAJour
    $crit = "IsInstalled=0 and IsHidden=0 and Type='Software'"
    if ($cfg.InclurePilotes) { $crit = 'IsInstalled=0 and IsHidden=0' }
    Write-Log 'Recherche des mises à jour…' -Level Detail
    $session = New-Object -ComObject Microsoft.Update.Session
    $session.ClientApplicationID = 'Atelys'
    $found = $session.CreateUpdateSearcher().Search($crit).Updates
    $coll = New-Object -ComObject Microsoft.Update.UpdateColl
    foreach ($u in $found) {
        $cats = @($u.Categories | ForEach-Object { $_.Name })
        if ($cats -contains 'Upgrades' -or $u.Title -match '(?i)(preview|aperçu|préversion)') { continue }
        if ($u.InstallationBehavior.CanRequestUserInput) { continue }
        Write-Log $u.Title -Level Detail
        if (-not $u.EulaAccepted) { $u.AcceptEula() }
        [void]$coll.Add($u)
    }
    if ($coll.Count -eq 0) { return 'Windows est à jour' }
    if ($script:Ctx.DryRun) { Write-Log "[Simulation] Installation de $($coll.Count) mise(s) à jour" -Level Sim; return }

    Write-Log "Téléchargement de $($coll.Count) mise(s) à jour…" -Level Detail
    $dl = $session.CreateUpdateDownloader()
    $dl.Updates = $coll
    [void]$dl.Download()
    Write-Log 'Installation…' -Level Detail
    $inst = $session.CreateUpdateInstaller()
    $inst.Updates = $coll
    $res = $inst.Install()
    $ok = 0
    for ($i = 0; $i -lt $coll.Count; $i++) {
        $code = $res.GetUpdateResult($i).ResultCode
        if ($code -eq 2 -or $code -eq 3) { $ok++ }
        else { Add-Finding -Severity Attention -Title "Mise à jour non installée : $($coll.Item($i).Title)" -Detail "Code $code" }
    }
    $script:Ctx.Counters['Mises à jour Windows'] = [int]$script:Ctx.Counters['Mises à jour Windows'] + $ok
    if ($res.RebootRequired) {
        $cycle = [int]$script:Ctx.Counters['CyclesWU'] + 1
        $script:Ctx.Counters['CyclesWU'] = $cycle
        if ($cycle -lt [int]$cfg.CyclesMax) {
            # On redémarre puis on relance la recherche : certaines mises à jour en appellent d'autres
            $script:Ctx.RebootNow = $true
            [void]$script:Ctx.Requeue.Add($script:Ctx.CurrentTask)
        }
        else { $script:Ctx.RebootPending = $true }
    }
    "$ok mise(s) à jour installée(s)"
}

Register-Task -Id 'update.logiciels' -Stage 5 -Name 'Logiciels (winget)' `
    -Description 'Met à jour tous les logiciels connus de winget (navigateurs, 7-Zip, lecteurs PDF, VLC…). Exclusions dans le profil.' -Action {
    $wg = Find-Winget
    if (-not $wg) {
        Add-Finding -Severity Attention -Title 'winget est absent.' -Advice 'Installez « Programme d''installation d''application » depuis le Microsoft Store.'
        Skip-Task 'winget introuvable'
    }
    $before = Get-WingetUpgradeCount $wg
    if ($before -eq 0) { return 'Tous les logiciels sont à jour' }
    foreach ($id in @($script:Ctx.Config.MisesAJour.WingetExclusions)) {
        if ($id) { Invoke-Change "Exclusion de $id des mises à jour" { & $wg pin add --id $id --blocking --accept-source-agreements | Out-Null } | Out-Null }
    }
    $r = Invoke-Change "Mise à jour de $before logiciel(s) — patientez" {
        Invoke-External -FilePath $wg -TimeoutMinutes 90 -OutputEncoding UTF8 -Arguments `
            'upgrade --all --silent --accept-package-agreements --accept-source-agreements --disable-interactivity'
    }
    if (-not $r) { return }
    $after = Get-WingetUpgradeCount $wg
    $done = if ($before -ge 0 -and $after -ge 0) { $before - $after } else { -1 }
    $script:Ctx.Counters['Logiciels mis à jour'] = [Math]::Max(0, $done)
    if ($after -gt 0) {
        Add-Finding -Severity Info -Title "$after logiciel(s) n'ont pas pu être mis à jour automatiquement." `
            -Advice 'Ils demandent souvent d''être fermés ou une mise à jour manuelle : voir « winget upgrade ».'
    }
    if ($done -ge 0) { "$done logiciel(s) mis à jour" } else { 'Mises à jour lancées' }
}

Register-Task -Id 'update.store' -Stage 5 -Name 'Applications du Microsoft Store' `
    -Description 'Demande au Store de vérifier et d''installer les mises à jour de ses applications.' -Action {
    Invoke-Change 'Recherche des mises à jour du Store' {
        try {
            Get-CimInstance -Namespace 'root\cimv2\mdm\dmmap' -ClassName 'MDM_EnterpriseModernAppManagement_AppManagement01' -ErrorAction Stop |
                Invoke-CimMethod -MethodName UpdateScanMethod -ErrorAction Stop | Out-Null
        }
        catch {
            $wg = Find-Winget
            if (-not $wg) { throw 'Store et winget indisponibles' }
            Invoke-External -FilePath $wg -TimeoutMinutes 30 -OutputEncoding UTF8 -Arguments `
                'upgrade --all --source msstore --silent --accept-package-agreements --accept-source-agreements --disable-interactivity' | Out-Null
        }
    } | Out-Null
    'Mises à jour du Store demandées (elles continuent en arrière-plan)'
}

Register-Task -Id 'update.office' -Stage 5 -Name 'Microsoft Office / 365' `
    -Description 'Lance la mise à jour de Microsoft 365 et d''Office 2016-2024 (installations « Démarrer en un clic »).' -Action {
    $c2r = Join-Path $env:CommonProgramFiles 'microsoft shared\ClickToRun\OfficeC2RClient.exe'
    if (-not (Test-Path $c2r)) { Skip-Task 'Office (Démarrer en un clic) n''est pas installé.' }
    Invoke-Change 'Mise à jour d''Office (continue en arrière-plan, sans fermer les documents ouverts)' {
        Start-Process -FilePath $c2r -ArgumentList '/update user displaylevel=false forceappshutdown=false' -WindowStyle Hidden
    } | Out-Null
    'Mise à jour d''Office lancée'
}

Register-Task -Id 'install.pack' -Stage 5 -Presets @() -Name 'Installation d''un pack de logiciels' `
    -Description 'Installe les logiciels du pack choisi (-Pack ou liste de l''interface) via winget. Ceux déjà présents sont ignorés.' -Action {
    $name = $script:Ctx.Pack
    if (-not $name) { Skip-Task 'Aucun pack choisi.' }
    $prop = $script:Ctx.Config.Packs.PSObject.Properties[$name]
    if (-not $prop) { throw "Pack inconnu : $name (voir la section Packs du profil)" }
    $wg = Find-Winget
    if (-not $wg) { throw 'winget introuvable' }
    $installed = @(); $present = @(); $failed = @()
    foreach ($id in @($prop.Value)) {
        $chk = Invoke-External -FilePath $wg -Arguments "list --id $id -e --accept-source-agreements --disable-interactivity" -TimeoutMinutes 3 -OutputEncoding UTF8
        if ($chk.ExitCode -eq 0 -and $chk.Output -match [regex]::Escape($id)) { $present += $id; continue }
        try {
            Invoke-Change "Installation de $id" {
                $r = Invoke-External -FilePath $wg -TimeoutMinutes 30 -OutputEncoding UTF8 -Arguments `
                    "install --id $id -e --silent --accept-package-agreements --accept-source-agreements --disable-interactivity"
                if ($r.ExitCode -ne 0) { throw "code $($r.ExitCode)" }
            } | Out-Null
            $installed += $id
        }
        catch { $failed += $id; Write-Log "$id : $($_.Exception.Message)" -Level Warn }
    }
    if ($failed.Count) { Add-Finding -Severity Info -Title "Pack $name : $($failed.Count) logiciel(s) non installé(s)." -Detail ($failed -join ', ') }
    $script:Ctx.Counters['Logiciels installés'] = $installed.Count
    "Pack $name : $($installed.Count) installé(s), $($present.Count) déjà présent(s), $($failed.Count) échec(s)"
}

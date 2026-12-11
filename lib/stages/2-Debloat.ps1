# Étape 2 — Débloat : applications sponsorisées, logiciels d'essai, publicités

function Test-AtelysMatch {
    param([string]$Name, [object[]]$Patterns)
    foreach ($p in $Patterns) { if ($Name -like $p) { return $true } }
    return $false
}

Register-Task -Id 'debloat.applis' -Stage 2 -Name 'Applications sponsorisées' `
    -Description 'Retire les applications du Store listées dans le profil, pour tous les comptes et les futurs comptes.' -Action {
    $cfg = $script:Ctx.Config.Debloat
    $removed = 0
    foreach ($pkg in Get-AppxPackage -AllUsers -ErrorAction SilentlyContinue) {
        if ($pkg.NonRemovable -or $pkg.IsFramework) { continue }
        if (-not (Test-AtelysMatch $pkg.Name $cfg.Appx) -or (Test-AtelysMatch $pkg.Name $cfg.AppxProteges)) { continue }
        try {
            Invoke-Change "Suppression de l'application $($pkg.Name)" {
                Remove-AppxPackage -Package $pkg.PackageFullName -AllUsers -ErrorAction Stop
            } | Out-Null
            $removed++
        }
        catch { Write-Log "$($pkg.Name) : $($_.Exception.Message)" -Level Warn }
    }
    foreach ($prov in Get-AppxProvisionedPackage -Online -ErrorAction SilentlyContinue) {
        if (-not (Test-AtelysMatch $prov.DisplayName $cfg.Appx) -or (Test-AtelysMatch $prov.DisplayName $cfg.AppxProteges)) { continue }
        try {
            Invoke-Change "Retrait de $($prov.DisplayName) pour les futurs comptes" {
                Remove-AppxProvisionedPackage -Online -PackageName $prov.PackageName -ErrorAction Stop | Out-Null
            } | Out-Null
        }
        catch { Write-Log "$($prov.DisplayName) : $($_.Exception.Message)" -Level Warn }
    }
    $script:Ctx.Counters['Logiciels retirés'] = [int]$script:Ctx.Counters['Logiciels retirés'] + $removed
    "$removed application(s) retirée(s)"
}

Register-Task -Id 'debloat.programmes' -Stage 2 -Name 'Logiciels d''essai du fabricant' `
    -Description 'Désinstalle silencieusement les logiciels classiques listés dans le profil (antivirus d''essai, jeux, offres).' -Action {
    $patterns = $script:Ctx.Config.Debloat.Programmes
    $keys = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
            'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
    $apps = Get-ItemProperty $keys -ErrorAction SilentlyContinue |
        Where-Object { $_.PSObject.Properties['DisplayName'] -and $_.DisplayName -and (Test-AtelysMatch $_.DisplayName $patterns) }
    $done = 0
    foreach ($a in $apps) {
        $cmd = $null
        if ($a.PSObject.Properties['QuietUninstallString'] -and $a.QuietUninstallString) { $cmd = $a.QuietUninstallString }
        elseif ($a.PSChildName -match '^\{[0-9A-Fa-f-]{36}\}$') { $cmd = "msiexec.exe /x $($a.PSChildName) /qn /norestart" }
        if (-not $cmd) {
            Add-Finding -Severity Info -Title "À désinstaller à la main : $($a.DisplayName)" -Advice 'Pas de désinstallation silencieuse disponible.'
            continue
        }
        try {
            Invoke-Change "Désinstallation de $($a.DisplayName)" {
                $r = Invoke-External -FilePath 'cmd.exe' -Arguments "/c `"$cmd`"" -TimeoutMinutes 20
                if ($r.ExitCode -notin 0, 1605, 1641, 3010) { throw "code $($r.ExitCode)" }
                if ($r.ExitCode -in 1641, 3010) { $script:Ctx.RebootPending = $true }
            } | Out-Null
            $done++
        }
        catch { Add-Finding -Severity Attention -Title "Échec de la désinstallation : $($a.DisplayName)" -Detail $_.Exception.Message }
    }
    if (-not $apps) { return 'Aucun logiciel indésirable trouvé' }
    $script:Ctx.Counters['Logiciels retirés'] = [int]$script:Ctx.Counters['Logiciels retirés'] + $done
    "$done logiciel(s) désinstallé(s)"
}

Register-Task -Id 'debloat.publicites' -Stage 2 -Name 'Publicités et suggestions de Windows' `
    -Description 'Coupe les applications installées en douce, les suggestions du menu Démarrer, les astuces et l''identifiant publicitaire.' -Action {
    Set-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent' 'DisableWindowsConsumerFeatures' 1
    $userValues = [ordered]@{
        'Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' = @{
            SilentInstalledAppsEnabled = 0; SystemPaneSuggestionsEnabled = 0; SoftLandingEnabled = 0
            'SubscribedContent-338388Enabled' = 0; 'SubscribedContent-338389Enabled' = 0
            'SubscribedContent-353694Enabled' = 0; 'SubscribedContent-353696Enabled' = 0
            'SubscribedContent-310093Enabled' = 0; RotatingLockScreenOverlayEnabled = 0
        }
        'Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' = @{
            Start_IrisRecommendations = 0; ShowSyncProviderNotifications = 0
        }
        'Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo' = @{ Enabled = 0 }
        'Software\Microsoft\Windows\CurrentVersion\UserProfileEngagement' = @{ ScoobeSystemSettingEnabled = 0 }
    }
    $apply = {
        param($hive)
        foreach ($k in $userValues.Keys) {
            foreach ($n in $userValues[$k].Keys) { Set-RegValue -Path "$hive\$k" -Name $n -Value $userValues[$k][$n] }
        }
    }
    $hives = Get-UserHives
    foreach ($h in $hives) { & $apply $h }
    if (-not $script:Ctx.DryRun) { Invoke-OnDefaultProfile $apply }
    "Réglages appliqués à $(@($hives).Count) compte(s) et aux futurs comptes"
}

Register-Task -Id 'debloat.widgets' -Stage 2 -Presets 'Complet' -Name 'Widgets et actualités' `
    -Description 'Désactive le panneau Widgets / Actualités de la barre des tâches.' -Action {
    Set-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Dsh' 'AllowNewsAndInterests' 0
    Set-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Feeds' 'EnableFeeds' 0
    'Widgets désactivés'
}

Register-Task -Id 'debloat.telemetrie' -Stage 2 -Presets 'Complet' -Name 'Télémétrie au minimum' `
    -Description 'Données de diagnostic réduites au strict nécessaire et expériences personnalisées coupées.' -Action {
    Set-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection' 'AllowTelemetry' 1
    Set-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection' 'DoNotShowFeedbackNotifications' 1
    Set-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent' 'DisableTailoredExperiencesWithDiagnosticData' 1
    'Télémétrie réduite'
}

Register-Task -Id 'debloat.copilot' -Stage 2 -Presets @() -Name 'Copilot (optionnel)' `
    -Description 'Retire l''application Copilot et désactive son raccourci. Décoché par défaut.' -Action {
    foreach ($pkg in Get-AppxPackage -AllUsers -Name 'Microsoft.Copilot*' -ErrorAction SilentlyContinue) {
        Invoke-Change "Suppression de $($pkg.Name)" { Remove-AppxPackage -Package $pkg.PackageFullName -AllUsers -ErrorAction SilentlyContinue } | Out-Null
    }
    foreach ($h in Get-UserHives) {
        Set-RegValue "$h\Software\Policies\Microsoft\Windows\WindowsCopilot" 'TurnOffWindowsCopilot' 1
        Set-RegValue "$h\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" 'ShowCopilotButton' 0
    }
    'Copilot désactivé'
}

Register-Task -Id 'debloat.recall' -Stage 2 -Presets @() -Name 'Recall (optionnel)' `
    -Description 'Désactive Recall et les captures d''écran automatiques sur les PC Copilot+. Décoché par défaut.' -Action {
    Set-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsAI' 'DisableAIDataAnalysis' 1
    $feat = Get-WindowsOptionalFeature -Online -FeatureName 'Recall' -ErrorAction SilentlyContinue
    if ($feat -and $feat.State -eq 'Enabled') {
        Invoke-Change 'Désactivation de la fonctionnalité Recall' {
            Disable-WindowsOptionalFeature -Online -FeatureName 'Recall' -NoRestart -ErrorAction Stop | Out-Null
        } | Out-Null
        $script:Ctx.RebootPending = $true
    }
    'Recall désactivé'
}

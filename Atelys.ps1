<#
.SYNOPSIS
    Atelys — remise en forme complète d'un PC Windows 10/11, pour les techniciens.

.DESCRIPTION
    Huit étapes : préparation, nettoyage, débloat, désinfection, réparation, mises à jour,
    optimisation, sécurité. Rapport HTML avant/après à la fin.
    Sans paramètre, Atelys propose de choisir entre l'interface graphique et la console.

.EXAMPLE
    .\Atelys.ps1                                  # choix interface graphique / console
    .\Atelys.ps1 -Graphique
    .\Atelys.ps1 -Mode Rapide -Auto               # sans aucune question (déploiement, RMM)
    .\Atelys.ps1 -Mode Complet -Exclure av.kvrt -SansRedemarrage
    .\Atelys.ps1 -Mode Audit                      # état des lieux, aucune modification
    .\Atelys.ps1 -Taches clean.temp,repair.sfc -Simulation
    .\Atelys.ps1 -Mode Rapide -Client 'Mme Martin' -Sauvegarde E:\Sauvegardes
    .\Atelys.ps1 -Mode Rapide -Profil Senior -Pack Senior -EmailClient client@exemple.fr
    .\Atelys.ps1 -Mode Revente                    # fiche acheteur, vérifications, effacement
    .\Atelys.ps1 -Mode MiseEnService -NomPC PC-MARTIN -CompteClient Marie -Pack Essentiel
    .\Atelys.ps1 -TableauDeBord                   # synthèse de toutes les révisions
    .\Atelys.ps1 -PreparerCle                     # télécharge les outils pour travailler hors ligne
    .\Atelys.ps1 -Outil net.diagnostic             # un outil de la boîte à outils
    .\Atelys.ps1 -ListerOutils                    # tous les outils
    .\Atelys.ps1 -Lister                          # liste des tâches et de leurs identifiants
#>
[CmdletBinding()]
param(
    [ValidateSet('Rapide', 'Complet', 'Audit', 'Revente', 'MiseEnService')] [string]$Mode,
    [string[]]$Taches,
    [string[]]$Exclure,
    [switch]$Simulation,
    [switch]$SansRedemarrage,
    [switch]$Auto,
    [switch]$Console,
    [switch]$Graphique,
    [switch]$Lister,
    [switch]$Reprise,
    [string]$Profil,
    [string]$DossierRapports,
    [string]$Technicien = $env:USERNAME,
    [string]$Client,
    [string]$Sauvegarde,
    [string]$Pack,
    [string]$EmailClient,
    [switch]$TableauDeBord,
    [switch]$PreparerCle,
    [switch]$SansMiseAJour,
    [string]$Outil,
    [string]$Parametres,
    [switch]$ListerOutils,
    [string]$NomPC,
    [switch]$Maintenance,
    [string]$CompteClient,
    [string]$MotDePasseClient,
    [string]$FichierProgression
)

$ErrorActionPreference = 'Stop'
$Root = $PSScriptRoot
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch { }

# -------------------------------------------------------------- droits administrateur
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    if ($Lister) { } else {
        $argsList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"")
        foreach ($kv in $PSBoundParameters.GetEnumerator()) {
            if ($kv.Value -is [switch]) { if ($kv.Value) { $argsList += "-$($kv.Key)" } }
            elseif ($kv.Value -is [array]) { $argsList += "-$($kv.Key)"; $argsList += "`"$($kv.Value -join ',')`"" }
            else { $argsList += "-$($kv.Key)"; $argsList += "`"$($kv.Value)`"" }
        }
        Start-Process -FilePath (Get-Process -Id $PID).Path -ArgumentList $argsList -Verb RunAs
        exit
    }
}

# -------------------------------------------------------------- chargement
. (Join-Path $Root 'lib\Core.ps1')
. (Join-Path $Root 'lib\Report.ps1')
. (Join-Path $Root 'lib\Console.ps1')
. (Join-Path $Root 'lib\Extras.ps1')
. (Join-Path $Root 'lib\Toolbox.ps1')
. (Join-Path $Root 'lib\Portable.ps1')
Initialize-Atelys -Root $Root -ProfilePath $Profil
foreach ($stageFile in Get-StageFiles) { . $stageFile }
foreach ($toolFile in Get-ToolFiles) { . $toolFile }
if ($DossierRapports) { $script:Ctx.ReportRoot = $DossierRapports }
if (-not ($Reprise -or $Outil -or $Lister -or $ListerOutils -or $FichierProgression)) { Import-PendingReports }

# -------------------------------------------------------------- boîte à outils en ligne de commande
if ($ListerOutils) {
    Get-Tools | Format-Table @{ n = 'Identifiant'; e = { $_.Id } }, @{ n = 'Catégorie'; e = { $_.Category } }, @{ n = 'Outil'; e = { $_.Name } } -AutoSize |
        Out-String -Width 200 | Write-Host
    return
}
if ($Outil) {
    $script:Ctx.ProgressFile = $FichierProgression
    $tool = Get-Tools -Id $Outil | Select-Object -First 1
    if (-not $tool) { Write-Host "Outil inconnu : $Outil (voir -ListerOutils)" -ForegroundColor Yellow; return }
    $params = ConvertFrom-ToolArgument $Parametres
    if (-not $Parametres -and -not $FichierProgression -and $tool.Inputs.Count) { $params = Read-ToolInputsConsole $tool }
    Invoke-Tool -Id $Outil -Params $params
    Write-ProgressEvent @{ t = 'tooldone'; id = $Outil }
    return
}

# -------------------------------------------------------------- mise à jour de Atelys (dépôt de l'atelier)
if (-not ($SansMiseAJour -or $Reprise -or $Lister -or $FichierProgression -or $Outil -or $ListerOutils)) {
    if (Invoke-SelfUpdate -Interactive:(-not $Auto)) {
        $argsList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"", '-SansMiseAJour')
        foreach ($kv in $PSBoundParameters.GetEnumerator()) {
            if ($kv.Value -is [switch]) { if ($kv.Value) { $argsList += "-$($kv.Key)" } }
            elseif ($kv.Value -is [array]) { $argsList += "-$($kv.Key)"; $argsList += "`"$($kv.Value -join ',')`"" }
            else { $argsList += "-$($kv.Key)"; $argsList += "`"$($kv.Value)`"" }
        }
        Start-Process -FilePath (Get-Process -Id $PID).Path -ArgumentList $argsList
        return
    }
}

if ($TableauDeBord) {
    $dash = New-Dashboard -ReportRoot $DossierRapports
    Write-Host "Tableau de bord : $dash"
    Start-Process $dash
    return
}
if ($PreparerCle) { Initialize-OfflineKit; return }

# Les listes passées par -File arrivent en une seule chaîne « a,b,c »
$Taches = @($Taches | Where-Object { $_ } | ForEach-Object { $_ -split '\s*,\s*' } | Where-Object { $_ })
$Exclure = @($Exclure | Where-Object { $_ } | ForEach-Object { $_ -split '\s*,\s*' } | Where-Object { $_ })

if ($Lister) {
    Get-AtelysTasks | Select-Object Id, @{ n = 'Étape'; e = { $_.StageName } }, Name,
        @{ n = 'Modes'; e = { $_.Presets -join ', ' } } | Format-Table -AutoSize | Out-String -Width 200 | Write-Host
    return
}

# -------------------------------------------------------------- reprise après redémarrage
if ($Reprise) {
    $state = Read-ResumeState
    if (-not $state) { Write-Host 'Aucune intervention à reprendre.'; Clear-Resume; return }
    Restore-Session $state
    $o = $state.Options
    if ($o.PSObject.Properties['Profil'] -and $o.Profil) { Initialize-Atelys -Root $Root -ProfilePath ([string]$o.Profil) }
    if ($o.PSObject.Properties['Pack']) { $script:Ctx.Pack = [string]$o.Pack }
    if ($o.PSObject.Properties['EmailClient']) { $script:Ctx.EmailClient = [string]$o.EmailClient }
    if ($o.PSObject.Properties['NomPC']) { $script:Ctx.NewPcName = [string]$o.NomPC }
    if ($o.PSObject.Properties['CompteClient']) { $script:Ctx.ClientAccount = [string]$o.CompteClient }
    if ($o.PSObject.Properties['MotDePasseClient'] -and $o.MotDePasseClient) {
        # chiffré avec DPAPI pour la reprise : lisible seulement par ce compte sur ce PC
        try {
            $ss = ConvertTo-SecureString ([string]$o.MotDePasseClient) -ErrorAction Stop
            $script:Ctx.ClientPassword = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($ss))
        } catch { }
    }
    $script:Ctx.DryRun = [bool]$o.DryRun
    $script:Ctx.NoReboot = [bool]$o.NoReboot
    $script:Ctx.Unattended = [bool]$o.Auto
    $script:Ctx.Mode = [string]$o.Mode
    $script:Ctx.Client = [string]$o.Client
    $script:Ctx.BackupTo = [string]$o.BackupTo
    $Technicien = [string]$o.Technicien
    Unregister-ScheduledTask -TaskName 'Atelys-Reprise' -Confirm:$false -ErrorAction SilentlyContinue
    Show-Banner
    Write-Log 'Reprise de l''intervention après redémarrage.' -Level Step
    $list = Get-AtelysTasks -Ids @($state.Remaining)
    $script:Ctx.Technician = $Technicien
    $options = @{ DryRun = $script:Ctx.DryRun; NoReboot = $script:Ctx.NoReboot; Auto = $script:Ctx.Unattended; Mode = $script:Ctx.Mode
                  Technicien = $Technicien; Client = $script:Ctx.Client; BackupTo = $script:Ctx.BackupTo
                  Profil = $script:Ctx.ProfileName; Pack = $script:Ctx.Pack; EmailClient = $script:Ctx.EmailClient
                  NomPC = $script:Ctx.NewPcName; CompteClient = $script:Ctx.ClientAccount; MotDePasseClient = (Protect-Text $script:Ctx.ClientPassword) }
    $outcome = Invoke-AtelysTasks -TaskList $list -Options $options
    if ($outcome -ne 'reboot') { Complete-Atelys -Technician $Technicien -Interactive:(-not $script:Ctx.Unattended) }
    return
}

# -------------------------------------------------------------- choix de l'interface
$direct = $Console -or $Mode -or $Taches.Count -or $Auto
if (-not $Graphique -and -not $direct) {
    $choice = Show-StartChoice
    if ($choice -eq 'Q') { return }
    if ($choice -eq 'G') { $Graphique = $true }
    if ($choice -eq 'B') { Show-ToolboxConsole; return }
}

if ($Graphique) {
    if ([Threading.Thread]::CurrentThread.ApartmentState -ne 'STA') {
        Start-Process -FilePath (Get-Process -Id $PID).Path -ArgumentList @('-STA', '-NoProfile', '-ExecutionPolicy', 'Bypass',
            '-File', "`"$PSCommandPath`"", '-Graphique')
        return
    }
    . (Join-Path $Root 'lib\Gui.ps1')
    Show-AtelysGui -Root $Root -Technician $Technicien
    return
}

# -------------------------------------------------------------- console
Show-Banner
$label = $Mode
if ($Taches.Count) {
    $list = Get-AtelysTasks -Ids $Taches
    if (-not $label) { $label = 'Personnalisé' }
}
elseif ($Mode) {
    $list = Edit-TaskListForProfile -TaskList (Get-AtelysTasks -Preset $Mode) -Profile $Profil
}
else {
    $menu = Show-ConsoleMenu -Profile $Profil
    if (-not $menu) { return }
    $label = $menu.Label
    $list = $menu.Tasks
    $Simulation = [switch]$menu.DryRun
    $SansRedemarrage = [switch]$menu.NoReboot
    if ($menu.Profile -ne $script:Ctx.ProfileName) {
        Initialize-Atelys -Root $Root -ProfilePath $menu.Profile
    }
    if ($menu.Pack) { $Pack = $menu.Pack }
}
if ($Pack) {
    if (-not $script:Ctx.Config.Packs.PSObject.Properties[$Pack]) {
        Write-Host "Pack inconnu : $Pack. Packs disponibles : $($script:Ctx.Config.Packs.PSObject.Properties.Name -join ', ')" -ForegroundColor Yellow
        return
    }
    if (@($list | Where-Object Id -eq 'install.pack').Count -eq 0) { $list = @($list) + @(Get-AtelysTasks -Ids 'install.pack') }
    $list = @(Get-AtelysTasks -Ids @($list | ForEach-Object { $_.Id }))     # remet dans l'ordre des étapes
}
if ($Sauvegarde) {
    # -Sauvegarde ajoute la sauvegarde des documents en toute première tâche
    $list = @(Get-AtelysTasks -Ids 'prep.sauvegarde') + @($list | Where-Object { $_.Id -ne 'prep.sauvegarde' })
}
if ($Exclure.Count) { $list = @($list | Where-Object { $Exclure -notcontains $_.Id }) }
if ($label -eq 'Audit') { $list = @($list | Where-Object { $_.ReadOnly }) }
if (-not $list.Count) { Write-Host 'Aucune tâche sélectionnée.' -ForegroundColor Yellow; return }

$script:Ctx.DryRun = [bool]$Simulation
$script:Ctx.NoReboot = [bool]$SansRedemarrage
$script:Ctx.Unattended = [bool]$Auto
$script:Ctx.Mode = $label
$script:Ctx.Client = [string]$Client
$script:Ctx.BackupTo = [string]$Sauvegarde
$script:Ctx.Pack = [string]$Pack
$script:Ctx.EmailClient = [string]$EmailClient
$script:Ctx.Technician = $Technicien
$script:Ctx.NewPcName = [string]$NomPC
$script:Ctx.MaintenanceRun = [bool]$Maintenance
$script:Ctx.ClientAccount = [string]$CompteClient
$script:Ctx.ClientPassword = [string]$MotDePasseClient
Start-Session -ReportRoot $DossierRapports
$script:Ctx.ProgressFile = $FichierProgression

if (-not $Auto) {
    if (-not (Confirm-Run -Tasks $list -Label $label)) { return }
}
Write-Log "Atelys — mode $label$(if ($script:Ctx.DryRun) { ' (simulation)' }) — $($list.Count) tâche(s)" -Level Step
$options = @{ DryRun = $script:Ctx.DryRun; NoReboot = $script:Ctx.NoReboot; Auto = [bool]$Auto; Mode = $label
              Technicien = $Technicien; Client = $script:Ctx.Client; BackupTo = $script:Ctx.BackupTo
              Profil = $script:Ctx.ProfileName; Pack = $script:Ctx.Pack; EmailClient = $script:Ctx.EmailClient
              NomPC = $script:Ctx.NewPcName; CompteClient = $script:Ctx.ClientAccount; MotDePasseClient = (Protect-Text $script:Ctx.ClientPassword) }
$outcome = Invoke-AtelysTasks -TaskList $list -Options $options
if ($outcome -ne 'reboot') { Complete-Atelys -Technician $Technicien -Interactive:(-not $Auto) }

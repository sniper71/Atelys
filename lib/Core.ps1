# Atelys — moteur commun (journal, simulation, outils, reprise après redémarrage)
# Compatible Windows PowerShell 5.1 et PowerShell 7.

$script:Tasks = New-Object System.Collections.ArrayList
$script:Stages = [ordered]@{
    0 = 'Préparation'
    1 = 'Nettoyage'
    2 = 'Débloat'
    3 = 'Désinfection'
    4 = 'Réparation'
    5 = 'Mises à jour'
    6 = 'Optimisation'
    7 = 'Sécurité'
    8 = 'Revente'
    9 = 'Mise en service'
}
$script:Presets = @('Rapide', 'Complet', 'Audit', 'Revente', 'MiseEnService')

function Get-ModeLabel {
    param([string]$Mode)
    if ($Mode -eq 'MiseEnService') { return 'Mise en service' }
    return $Mode
}

$script:Ctx = [pscustomobject]@{
    Root          = ''
    Config        = $null
    DryRun        = $false
    Mode          = 'Personnalisé'
    Client        = ''
    BackupTo      = ''
    ProfileName   = 'Standard'
    Technician    = ''
    NewPcName     = ''
    MaintenanceRun = $false
    Portable      = $null
    ClientAccount = ''
    ClientPassword = ''
    Pack          = ''
    EmailClient   = ''
    Dossier       = ''
    FixIds        = @()
    Snapshot      = [ordered]@{}
    Temperature   = $null
    Unattended    = $false
    NoReboot      = $false
    ConsoleOutput = $true
    LogFile       = ''
    ProgressFile  = ''
    ReportDir     = ''
    ReportRoot    = ''
    SessionId     = ''
    StartTime     = Get-Date
    Results       = New-Object System.Collections.ArrayList
    Findings      = New-Object System.Collections.ArrayList
    Metrics       = @{}
    Inventory     = [ordered]@{}
    RebootPending = $false
    RebootNow     = $false
    Requeue       = New-Object System.Collections.ArrayList
    Counters      = @{}
    CurrentTask   = $null
    TaskWarned    = $false
    BytesFreed    = [int64]0
}

# --------------------------------------------------------------------- tâches
function Register-Task {
    param(
        [Parameter(Mandatory)] [string]$Id,
        [Parameter(Mandatory)] [int]$Stage,
        [Parameter(Mandatory)] [string]$Name,
        [string]$Description = '',
        [string[]]$Presets = @('Rapide', 'Complet'),
        [switch]$ReadOnly,
        [Parameter(Mandatory)] [scriptblock]$Action
    )
    if ($ReadOnly -and ($Presets -notcontains 'Audit')) { $Presets = @($Presets) + 'Audit' }
    [void]$script:Tasks.Add([pscustomobject]@{
        Id = $Id; Stage = $Stage; StageName = $script:Stages[$Stage]; Name = $Name
        Description = $Description; Presets = $Presets; ReadOnly = [bool]$ReadOnly; Action = $Action
    })
}

function Add-TaskPreset {
    param([string[]]$Ids, [string]$Preset)
    foreach ($t in $script:Tasks) {
        if ($Ids -contains $t.Id -and $t.Presets -notcontains $Preset) { $t.Presets = @($t.Presets) + $Preset }
    }
}

function Get-AtelysTasks {
    param([string]$Preset, [string[]]$Ids)
    $all = $script:Tasks | Sort-Object Stage, @{ Expression = { $script:Tasks.IndexOf($_) } }
    if ($Ids) { return @($all | Where-Object { $Ids -contains $_.Id }) }
    if ($Preset) { return @($all | Where-Object { $_.Presets -contains $Preset }) }
    return @($all)
}

function Skip-Task {
    param([string]$Reason)
    throw (New-Object System.OperationCanceledException $Reason)
}

# --------------------------------------------------------------------- journal
function Write-ProgressEvent {
    param([hashtable]$Data)
    if (Get-Command Publish-LiveStatus -ErrorAction SilentlyContinue) { Publish-LiveStatus $Data }
    if (-not $script:Ctx.ProgressFile) { return }
    $Data['time'] = (Get-Date).ToString('HH:mm:ss')
    $line = ($Data | ConvertTo-Json -Compress -Depth 4)
    try { [System.IO.File]::AppendAllText($script:Ctx.ProgressFile, $line + "`r`n", [System.Text.Encoding]::UTF8) } catch { }
}

function Write-Log {
    param(
        [Parameter(Mandatory, Position = 0)] [string]$Message,
        [ValidateSet('Info', 'OK', 'Warn', 'Error', 'Step', 'Sim', 'Detail')] [string]$Level = 'Info'
    )
    $stamp = (Get-Date).ToString('HH:mm:ss')
    $prefix = @{ Info = '     '; OK = ' OK  '; Warn = ' !!  '; Error = ' ERR '; Step = ' >>  '; Sim = ' SIM '; Detail = '     ' }[$Level]
    $line = "[$stamp]$prefix$Message"
    if ($script:Ctx.LogFile) {
        try { [System.IO.File]::AppendAllText($script:Ctx.LogFile, $line + "`r`n", [System.Text.Encoding]::UTF8) } catch { }
    }
    if ($Level -eq 'Warn') { $script:Ctx.TaskWarned = $true }
    if ($script:Ctx.ConsoleOutput) {
        $color = @{ Info = 'Gray'; OK = 'Green'; Warn = 'Yellow'; Error = 'Red'; Step = 'Cyan'; Sim = 'Magenta'; Detail = 'DarkGray' }[$Level]
        Write-Host $line -ForegroundColor $color
    }
    Write-ProgressEvent @{ t = 'log'; level = $Level; msg = $Message }
}

function Add-Finding {
    param(
        [ValidateSet('Info', 'Attention', 'Critique')] [string]$Severity = 'Info',
        [Parameter(Mandatory)] [string]$Title,
        [string]$Detail = '',
        [string]$Advice = '',
        [string]$PourClient = ''       # formulation simple pour le compte rendu remis au client
    )
    $cat = if ($script:Ctx.CurrentTask) { $script:Ctx.CurrentTask.StageName } else { 'Général' }
    [void]$script:Ctx.Findings.Add([pscustomobject]@{
        Severity = $Severity; Category = $cat; Title = $Title; Detail = $Detail; Advice = $Advice; PourClient = $PourClient })
    $sub = if ($Advice) { $Advice } elseif ($Detail) { ($Detail -split "`r?`n")[0] } else { '' }
    Write-ProgressEvent @{ t = 'finding'; sev = $Severity; title = $Title; sub = $sub }
    $lvl = @{ Info = 'Info'; Attention = 'Warn'; Critique = 'Error' }[$Severity]
    if ($Severity -eq 'Info') { Write-Log $Title -Level Detail } else { Write-Log "$Title $Detail" -Level $lvl }
}

function Set-Metric {
    param([string]$Name, [ValidateSet('Avant', 'Après')] [string]$Phase, $Value)
    if (-not $script:Ctx.Metrics.ContainsKey($Name)) { $script:Ctx.Metrics[$Name] = @{} }
    $script:Ctx.Metrics[$Name][$Phase] = $Value
}

function Format-Size {
    param([double]$Bytes)
    $units = 'o', 'Ko', 'Mo', 'Go', 'To'
    if ((Get-Command Get-LanguageCode -ErrorAction SilentlyContinue) -and (Get-LanguageCode) -eq 'en') { $units = 'B', 'KB', 'MB', 'GB', 'TB' }
    $i = 0
    while ($Bytes -ge 1024 -and $i -lt 4) { $Bytes /= 1024; $i++ }
    if ($i -eq 0) { return "{0:N0} {1}" -f $Bytes, $units[$i] }
    return "{0:N1} {1}" -f $Bytes, $units[$i]
}

# --------------------------------------------------------------------- actions (simulation)
function Invoke-Change {
    <# Toute modification du système passe par ici : en simulation, rien n'est exécuté. #>
    param([Parameter(Mandatory)] [string]$Description, [Parameter(Mandatory)] [scriptblock]$Script)
    if ($script:Ctx.DryRun) {
        Write-Log "[Simulation] $Description" -Level Sim
        return $null
    }
    Write-Log $Description -Level Detail
    return (& $Script)
}

function Set-RegValue {
    param(
        [Parameter(Mandatory)] [string]$Path, [Parameter(Mandatory)] [string]$Name, $Value,
        [ValidateSet('DWord', 'String', 'QWord', 'ExpandString', 'MultiString')] [string]$Type = 'DWord'
    )
    $current = $null
    try { $current = (Get-ItemProperty -Path $Path -Name $Name -ErrorAction Stop).$Name } catch { }
    if ($null -ne $current -and "$current" -eq "$Value") { return }
    Invoke-Change "Registre : $Path\$Name = $Value" {
        if (-not (Test-Path $Path)) { New-Item -Path $Path -Force | Out-Null }
        New-ItemProperty -Path $Path -Name $Name -Value $Value -PropertyType $Type -Force | Out-Null
    } | Out-Null
}

function Get-FilesFast {
    <# Énumération rapide (.NET) : ignore les dossiers inaccessibles et ne suit pas les jonctions. #>
    param([Parameter(Mandatory)] [string]$Path, [int]$OlderThanDays = 0)
    if (-not [System.IO.Directory]::Exists($Path)) { return }
    $limit = (Get-Date).AddDays(-$OlderThanDays)
    $stack = New-Object System.Collections.Stack
    $stack.Push((New-Object System.IO.DirectoryInfo $Path))
    while ($stack.Count -gt 0) {
        $dir = $stack.Pop()
        try {
            foreach ($f in $dir.EnumerateFiles()) {
                if ($OlderThanDays -eq 0 -or $f.LastWriteTime -lt $limit) { $f }
            }
            foreach ($d in $dir.EnumerateDirectories()) {
                if (-not ($d.Attributes -band [System.IO.FileAttributes]::ReparsePoint)) { $stack.Push($d) }
            }
        }
        catch { }
    }
}

function Get-FolderSize {
    param([string]$Path, [int]$OlderThanDays = 0)
    $sum = [int64]0
    foreach ($f in Get-FilesFast -Path $Path -OlderThanDays $OlderThanDays) { $sum += $f.Length }
    return $sum
}

function Clear-Folder {
    <# Vide un dossier (sans le supprimer) en une seule passe. Renvoie l'espace réellement libéré. #>
    param([Parameter(Mandatory)] [string]$Path, [int]$OlderThanDays = 0, [string]$Label = '')
    $files = @(Get-FilesFast -Path $Path -OlderThanDays $OlderThanDays)
    if ($files.Count -eq 0) { return [int64]0 }
    $total = [int64]0
    foreach ($f in $files) { $total += $f.Length }
    $name = if ($Label) { $Label } else { $Path }
    if ($script:Ctx.DryRun) {
        Write-Log "[Simulation] Vider $name ($(Format-Size $total), $($files.Count) fichiers)" -Level Sim
        return $total
    }
    $freed = [int64]0
    foreach ($f in $files) {
        try {
            $len = $f.Length
            if ($f.IsReadOnly) { $f.IsReadOnly = $false }
            $f.Delete()
            $freed += $len
        }
        catch { }   # fichier ouvert par un programme : on passe
    }
    # Dossiers devenus vides, du plus profond au moins profond, sans jamais traverser une jonction
    $dirs = New-Object System.Collections.ArrayList
    $stack = New-Object System.Collections.Stack
    $stack.Push((New-Object System.IO.DirectoryInfo $Path))
    while ($stack.Count -gt 0) {
        $cur = $stack.Pop()
        try {
            foreach ($d in $cur.EnumerateDirectories()) {
                if ($d.Attributes -band [System.IO.FileAttributes]::ReparsePoint) { continue }
                [void]$dirs.Add($d)
                $stack.Push($d)
            }
        }
        catch { }
    }
    foreach ($d in ($dirs | Sort-Object { $_.FullName.Length } -Descending)) {
        try { if (-not $d.EnumerateFileSystemInfos().GetEnumerator().MoveNext()) { $d.Delete() } } catch { }
    }
    if ($freed -gt 0) { Write-Log "$name : $(Format-Size $freed) libérés" -Level Detail }
    return $freed
}

function Add-Freed {
    param([int64]$Bytes)
    $script:Ctx.BytesFreed += $Bytes
}

# --------------------------------------------------------------------- programmes externes
function Invoke-External {
    <# Lance un programme, attend au plus TimeoutMinutes, renvoie code de sortie et sortie texte. #>
    param(
        [Parameter(Mandatory)] [string]$FilePath,
        [string]$Arguments = '',
        [int]$TimeoutMinutes = 60,
        [ValidateSet('Default', 'Unicode', 'OEM', 'UTF8')] [string]$OutputEncoding = 'OEM'
    )
    $out = [System.IO.Path]::GetTempFileName()
    $err = [System.IO.Path]::GetTempFileName()
    try {
        $sp = @{ FilePath = $FilePath; NoNewWindow = $true; PassThru = $true
                 RedirectStandardOutput = $out; RedirectStandardError = $err }
        if ($Arguments) { $sp['ArgumentList'] = $Arguments }
        $p = Start-Process @sp
        $handle = $p.Handle   # nécessaire pour obtenir ExitCode ensuite
        if (-not $p.WaitForExit($TimeoutMinutes * 60000)) {
            try { $p.Kill() } catch { }
            throw "Délai dépassé ($TimeoutMinutes min) : $FilePath $Arguments"
        }
        $enc = [System.Text.Encoding]::Default
        if ($OutputEncoding -eq 'Unicode') { $enc = [System.Text.Encoding]::Unicode }
        elseif ($OutputEncoding -eq 'UTF8') { $enc = New-Object System.Text.UTF8Encoding $false }
        elseif ($OutputEncoding -eq 'OEM') {
            try { $enc = [System.Text.Encoding]::GetEncoding([System.Globalization.CultureInfo]::CurrentCulture.TextInfo.OEMCodePage) } catch { }
        }
        $text = [System.IO.File]::ReadAllText($out, $enc) + [System.IO.File]::ReadAllText($err, $enc)
        return [pscustomobject]@{ ExitCode = $p.ExitCode; Output = ($text -replace "`0", '') }
    }
    finally {
        Remove-Item $out, $err -Force -ErrorAction SilentlyContinue
    }
}

# --------------------------------------------------------------------- outils tiers
function Get-ToolArchive {
    <# Outil livré en archive ZIP non signée (PhotoRec/TestDisk) : empreinte SHA-256 vérifiée si elle est renseignée. #>
    param([Parameter(Mandatory)] [string]$Name)
    $def = $script:Ctx.Config.Outils.$Name
    if (-not $def) { throw "Outil inconnu : $Name" }
    $dir = Join-Path $script:Ctx.Root "tools\$Name"
    if (Test-Path $dir) {
        $exe = Get-ChildItem $dir -Recurse -Filter '*.exe' -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($exe) { return $dir }
    }
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    $zip = Join-Path $script:Ctx.Root "tools\$($def.Fichier)"
    Write-Log "Téléchargement de $Name…" -Level Detail
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    Invoke-WebRequest -Uri $def.Url -OutFile $zip -UseBasicParsing -TimeoutSec 600
    if ($def.Sha256) {
        $h = (Get-FileHash $zip -Algorithm SHA256).Hash
        if ($h -ne ([string]$def.Sha256).ToUpper()) { Remove-Item $zip -Force; throw "Empreinte SHA-256 incorrecte pour $Name : archive supprimée." }
    }
    else { Write-Log "$Name n'est pas signé et aucune empreinte n'est configurée : archive utilisée telle que fournie par le site officiel (HTTPS)." -Level Warn }
    Expand-Archive -Path $zip -DestinationPath $dir -Force
    Remove-Item $zip -Force -ErrorAction SilentlyContinue
    return $dir
}

function Get-Tool {
    <# Télécharge un outil déclaré dans profil.json et vérifie sa signature numérique avant usage. #>
    param([Parameter(Mandatory)] [string]$Name)
    $def = $script:Ctx.Config.Outils.$Name
    if (-not $def) { throw "Outil inconnu : $Name" }
    $dir = Join-Path $script:Ctx.Root 'tools'
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir | Out-Null }
    $file = Join-Path $dir $def.Fichier
    $fresh = (Test-Path $file) -and ((Get-Item $file).LastWriteTime -gt (Get-Date).AddDays(-[int]$def.ValiditeJours))
    if (-not $fresh) {
        Write-Log "Téléchargement de $Name…" -Level Detail
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $tmp = "$file.part"
        try {
            Invoke-WebRequest -Uri $def.Url -OutFile $tmp -UseBasicParsing -TimeoutSec 600
            Move-Item $tmp $file -Force
        }
        catch {
            Remove-Item $tmp -Force -ErrorAction SilentlyContinue
            if (-not (Test-Path $file)) { throw "Téléchargement de $Name impossible et aucune copie locale : $($_.Exception.Message)" }
            Write-Log "Pas d'accès Internet : utilisation de la copie de $Name déjà présente sur la clé (signatures peut-être anciennes)." -Level Warn
        }
    }
    $sig = Get-AuthenticodeSignature -FilePath $file
    if ($sig.Status -ne 'Valid' -or $sig.SignerCertificate.Subject -notlike "*$($def.Signataire)*") {
        Remove-Item $file -Force -ErrorAction SilentlyContinue
        throw "Signature numérique invalide pour $Name : outil supprimé par sécurité."
    }
    return $file
}

# --------------------------------------------------------------------- utilisateurs
function Get-UserHives {
    <# Ruches HKU des utilisateurs connectés (+ profil par défaut pour les futurs comptes). #>
    $list = New-Object System.Collections.ArrayList
    Get-ChildItem 'Registry::HKEY_USERS' -ErrorAction SilentlyContinue |
        Where-Object { $_.PSChildName -match '^S-1-5-21-[\d-]+$' } |
        ForEach-Object { [void]$list.Add("Registry::HKEY_USERS\$($_.PSChildName)") }
    return $list
}

function Invoke-OnDefaultProfile {
    param([Parameter(Mandatory)] [scriptblock]$Script)
    $hive = Join-Path $env:SystemDrive 'Users\Default\NTUSER.DAT'
    if (-not (Test-Path $hive)) { return }
    & reg.exe load 'HKU\AtelysDefault' $hive 2>&1 | Out-Null
    try { & $Script 'Registry::HKEY_USERS\AtelysDefault' }
    finally {
        [gc]::Collect()
        Start-Sleep -Milliseconds 300
        & reg.exe unload 'HKU\AtelysDefault' 2>&1 | Out-Null
    }
}

$script:ProfilesCache = $null
function Get-UserProfiles {
    if ($null -eq $script:ProfilesCache) {
        $script:ProfilesCache = @(Get-CimInstance Win32_UserProfile -ErrorAction SilentlyContinue |
            Where-Object { -not $_.Special -and $_.LocalPath -and (Test-Path $_.LocalPath) } |
            Select-Object -ExpandProperty LocalPath)
    }
    return $script:ProfilesCache
}

# --------------------------------------------------------------------- veille et reprise
function Set-KeepAwake {
    param([bool]$On)
    if (-not ('Atelys.Power' -as [type])) {
        Add-Type -Namespace Atelys -Name Power -MemberDefinition @'
[System.Runtime.InteropServices.DllImport("kernel32.dll")]
public static extern uint SetThreadExecutionState(uint esFlags);
'@
    }
    # ES_CONTINUOUS | ES_SYSTEM_REQUIRED (+ ES_DISPLAY_REQUIRED)
    $flags = if ($On) { [uint32]2147483651 } else { [uint32]2147483648 }
    [void][Atelys.Power]::SetThreadExecutionState($flags)
}

function Get-StatePath { Join-Path $env:ProgramData 'Atelys\reprise.json' }

function Save-ResumeState {
    param([string[]]$RemainingIds, [hashtable]$Options)
    $path = Get-StatePath
    New-Item -ItemType Directory -Force -Path (Split-Path $path) | Out-Null
    $state = @{
        Remaining = $RemainingIds; Options = $Options; SessionId = $script:Ctx.SessionId
        Results = @($script:Ctx.Results); Findings = @($script:Ctx.Findings); Metrics = $script:Ctx.Metrics
        Inventory = $script:Ctx.Inventory; Snapshot = $script:Ctx.Snapshot; Temperature = $script:Ctx.Temperature; BytesFreed = $script:Ctx.BytesFreed; Counters = $script:Ctx.Counters
        StartTime = $script:Ctx.StartTime.ToString('o'); ReportDir = $script:Ctx.ReportDir; LogFile = $script:Ctx.LogFile
        ReportRoot = $script:Ctx.ReportRoot; Portable = $script:Ctx.Portable
    }
    $state | ConvertTo-Json -Depth 8 | Set-Content -Path $path -Encoding UTF8
}

function Read-ResumeState {
    $path = Get-StatePath
    if (-not (Test-Path $path)) { return $null }
    return (Get-Content $path -Raw -Encoding UTF8 | ConvertFrom-Json)
}

function Register-Resume {
    $ps = Join-Path $PSHOME 'powershell.exe'
    if (-not (Test-Path $ps)) { $ps = (Get-Process -Id $PID).Path }
    $entry = Join-Path $script:Ctx.Root 'Atelys.ps1'
    $action = New-ScheduledTaskAction -Execute $ps -Argument "-NoProfile -ExecutionPolicy Bypass -File `"$entry`" -Reprise"
    $trigger = New-ScheduledTaskTrigger -AtLogOn
    $principal = New-ScheduledTaskPrincipal -UserId "$env:USERDOMAIN\$env:USERNAME" -RunLevel Highest -LogonType Interactive
    Register-ScheduledTask -TaskName 'Atelys-Reprise' -Action $action -Trigger $trigger -Principal $principal -Force | Out-Null
}

function Clear-Resume {
    Unregister-ScheduledTask -TaskName 'Atelys-Reprise' -Confirm:$false -ErrorAction SilentlyContinue
    Remove-Item (Get-StatePath) -Force -ErrorAction SilentlyContinue
}

function Set-Snapshot {
    <# Valeur mémorisée dans l'historique du PC pour comparer d'une révision à l'autre. #>
    param([string]$Name, $Value)
    $script:Ctx.Snapshot[$Name] = $Value
}

function Get-ReportRoot {
    if ($script:Ctx.ReportRoot) { return $script:Ctx.ReportRoot }
    if ($script:Ctx.ReportDir) { return (Split-Path $script:Ctx.ReportDir -Parent) }
    return (Join-Path $script:Ctx.Root 'rapports')
}

function Get-MachineKey {
    $sn = ''
    try { $sn = [string](Get-CimInstance Win32_BIOS -ErrorAction Stop).SerialNumber } catch { }
    $sn = ($sn -replace '[^\w-]', '').Trim()
    if (-not $sn -or $sn.Length -lt 4 -or $sn -match '(?i)(default|filled|none|^0+$|123456789)') { $sn = $env:COMPUTERNAME }
    return $sn
}

function Get-ThermalReading {
    <# Température maximale des zones thermiques ACPI, en °C (indicative : toutes les cartes mères ne l'exposent pas). #>
    try {
        $z = Get-CimInstance -Namespace root\wmi -ClassName MSAcpi_ThermalZoneTemperature -ErrorAction Stop
        $max = ($z | ForEach-Object { ($_.CurrentTemperature / 10) - 273.15 } | Measure-Object -Maximum).Maximum
        if ($max -gt 5 -and $max -lt 130) { return [Math]::Round($max) }
    } catch { }
    return $null
}

function Start-ThermalMonitor {
    $sync = [hashtable]::Synchronized(@{ Run = $true; Max = $null; Task = ''; At = ''; Samples = 0 })
    $ps = [powershell]::Create()
    [void]$ps.AddScript({
        param($sync)
        while ($sync.Run) {
            try {
                $z = Get-CimInstance -Namespace root\wmi -ClassName MSAcpi_ThermalZoneTemperature -ErrorAction Stop
                $t = ($z | ForEach-Object { ($_.CurrentTemperature / 10) - 273.15 } | Measure-Object -Maximum).Maximum
                if ($t -gt 5 -and $t -lt 130) {
                    $sync.Samples++
                    if ($null -eq $sync.Max -or $t -gt $sync.Max) { $sync.Max = [Math]::Round($t); $sync.At = $sync.Task }
                }
            } catch { $sync.Run = $false }
            for ($i = 0; $i -lt 15 -and $sync.Run; $i++) { Start-Sleep -Seconds 1 }
        }
    }).AddArgument($sync)
    $handle = $ps.BeginInvoke()
    return @{ Sync = $sync; PS = $ps; Handle = $handle }
}

function Stop-ThermalMonitor {
    param($Monitor)
    if (-not $Monitor) { return }
    $Monitor.Sync.Run = $false
    try { [void]$Monitor.PS.EndInvoke($Monitor.Handle) } catch { }
    $Monitor.PS.Dispose()
    $m = $Monitor.Sync
    if ($null -ne $m.Max) {
        if ($null -eq $script:Ctx.Temperature -or $m.Max -gt $script:Ctx.Temperature) { $script:Ctx.Temperature = $m.Max }
        $script:Ctx.Inventory['Température maximale relevée'] = "$($m.Max) °C (pendant : $($m.At))"
        Set-Snapshot 'Température max (°C)' $m.Max
        if ($m.Max -ge 90) {
            Add-Finding -Severity Attention -Title "Température élevée : $($m.Max) °C pendant « $($m.At) »." -PourClient 'Votre ordinateur chauffe beaucoup : un nettoyage intérieur prolongerait sa durée de vie.' `
                -Advice 'Ventilateur encrassé ou pâte thermique sèche : un nettoyage intérieur s''impose.'
        }
    }
}

function Test-PendingReboot {
    $keys = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending',
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired'
    )
    foreach ($k in $keys) { if (Test-Path $k) { return $true } }
    return $false
}

# --------------------------------------------------------------------- exécution
function Invoke-AtelysTasks {
    param([Parameter(Mandatory)] [object[]]$TaskList, [hashtable]$Options = @{})
    # Comme Tron : une erreur non bloquante ne doit pas faire échouer toute une tâche.
    # Les tâches utilisent -ErrorAction Stop là où une erreur doit être signalée.
    $ErrorActionPreference = 'Continue'
    $queue = New-Object System.Collections.ArrayList
    foreach ($t in $TaskList) { [void]$queue.Add($t) }
    $total = $queue.Count
    $index = 0
    Set-KeepAwake $true
    $thermal = $null
    try { $thermal = Start-ThermalMonitor } catch { }
    try {
        while ($queue.Count -gt 0) {
            $task = $queue[0]
            $queue.RemoveAt(0)
            $index++
            $script:Ctx.CurrentTask = $task
            $script:Ctx.TaskWarned = $false
            if ($thermal) { $thermal.Sync.Task = $task.Name }
            Write-Log "[$($task.StageName)] $($task.Name)" -Level Step
            Write-ProgressEvent @{ t = 'task'; id = $task.Id; name = $task.Name; stage = $task.StageName; index = $index; total = $total }
            $sw = [System.Diagnostics.Stopwatch]::StartNew()
            $status = 'OK'
            $summary = ''
            try {
                if ($script:Ctx.DryRun -and -not $task.ReadOnly) { Write-Log 'Mode simulation : aucune modification ne sera faite.' -Level Sim }
                $res = & $task.Action
                if ($res -is [string]) { $summary = $res }
                elseif ($res) { $summary = ($res | Select-Object -Last 1) -as [string] }
                if ($script:Ctx.TaskWarned) { $status = 'Avertissement' }
                if ($script:Ctx.DryRun -and -not $task.ReadOnly) { $status = 'Simulé' }
            }
            catch [System.OperationCanceledException] {
                $status = 'Ignoré'
                $summary = $_.Exception.Message
                Write-Log "Ignoré : $summary" -Level Detail
            }
            catch {
                $status = 'Erreur'
                $summary = $_.Exception.Message
                Write-Log "Erreur : $summary" -Level Error
            }
            $sw.Stop()
            [void]$script:Ctx.Results.Add([pscustomobject]@{
                Id = $task.Id; Stage = $task.StageName; Name = $task.Name; Status = $status
                Summary = $summary; Seconds = [Math]::Round($sw.Elapsed.TotalSeconds)
            })
            Write-ProgressEvent @{ t = 'result'; id = $task.Id; status = $status; summary = $summary }
            $tmax = $null
            if ($thermal -and $null -ne $thermal.Sync.Max) { $tmax = $thermal.Sync.Max }
            Write-ProgressEvent @{
                t = 'stat'; freed = [int64]$script:Ctx.BytesFreed; threats = [int]$script:Ctx.Counters['Menaces']
                updates = [int]$script:Ctx.Counters['Mises à jour Windows'] + [int]$script:Ctx.Counters['Logiciels mis à jour'] + [int]$script:Ctx.Counters['Logiciels installés']
                temp = $tmax
            }

            foreach ($again in @($script:Ctx.Requeue)) { [void]$queue.Insert(0, $again); $total++ }
            $script:Ctx.Requeue.Clear()

            if ($script:Ctx.RebootNow -and $queue.Count -gt 0) {
                if ($script:Ctx.NoReboot -or $script:Ctx.DryRun) {
                    Write-Log 'Un redémarrage est nécessaire pour continuer ; il sera à faire à la fin.' -Level Warn
                    $script:Ctx.RebootNow = $false
                    $script:Ctx.RebootPending = $true
                }
                else {
                    Write-Log 'Redémarrage nécessaire : Atelys reprendra automatiquement après l''ouverture de session.' -Level Warn
                    Stop-ThermalMonitor $thermal
                    $thermal = $null
                    if ((Get-Command Test-PortableRoot -ErrorAction SilentlyContinue) -and -not $script:Ctx.Portable -and (Test-PortableRoot $script:Ctx.Root)) {
                        try { Move-SessionToLocal }
                        catch { Write-Log "$($_.Exception.Message) La reprise se fera depuis la clé : laissez-la branchée." -Level Warn }
                    }
                    Save-ResumeState -RemainingIds @($queue | ForEach-Object { $_.Id }) -Options $Options
                    Register-Resume
                    Write-ProgressEvent @{ t = 'reboot' }
                    Start-Sleep -Seconds 10
                    Restart-Computer -Force
                    return 'reboot'
                }
            }
        }
    }
    finally {
        Stop-ThermalMonitor $thermal
        Set-KeepAwake $false
        $script:Ctx.CurrentTask = $null
    }
    if (Test-PendingReboot) { $script:Ctx.RebootPending = $true }
    return 'done'
}

function Merge-Config {
    <# Recopie récursivement les réglages de $Over dans $Base (les tableaux sont remplacés). #>
    param($Base, $Over)
    foreach ($p in $Over.PSObject.Properties) {
        $b = $Base.PSObject.Properties[$p.Name]
        if ($b -and $b.Value -is [System.Management.Automation.PSCustomObject] -and $p.Value -is [System.Management.Automation.PSCustomObject]) {
            Merge-Config $b.Value $p.Value
        }
        elseif ($b) { $b.Value = $p.Value }
        else { $Base | Add-Member -NotePropertyName $p.Name -NotePropertyValue $p.Value }
    }
}

function Read-JsonFile {
    param([string]$Path)
    return (Get-Content $Path -Raw -Encoding UTF8 | ConvertFrom-Json)
}

function Get-ClientProfiles {
    $dir = Join-Path $script:Ctx.Root 'config\profils'
    @(Get-ChildItem $dir -Filter '*.json' -ErrorAction SilentlyContinue | ForEach-Object { $_.BaseName })
}

function Resolve-ProfilePath {
    param([string]$Profile)
    if (-not $Profile -or $Profile -eq 'Standard') { return $null }
    if (Test-Path $Profile) { return (Resolve-Path $Profile).Path }
    $p = Join-Path $script:Ctx.Root "config\profils\$Profile.json"
    if (Test-Path $p) { return $p }
    throw "Profil introuvable : $Profile"
}

function Initialize-Atelys {
    <# Réglages en couches : defaut.json (livré) < profil.json (atelier) < profil du type de client. #>
    param([string]$Root, [string]$ProfilePath)
    $script:Ctx.Root = $Root
    $cfg = Read-JsonFile (Join-Path $Root 'config\defaut.json')
    $local = Join-Path $Root 'config\profil.json'
    if (Test-Path $local) { Merge-Config $cfg (Read-JsonFile $local) }
    $typed = Resolve-ProfilePath $ProfilePath
    if ($typed) {
        Merge-Config $cfg (Read-JsonFile $typed)
        $script:Ctx.ProfileName = [System.IO.Path]::GetFileNameWithoutExtension($typed)
    }
    $script:Ctx.Config = $cfg
}

function Get-ProfileTaskEdits {
    param([string]$Profile)
    $res = @{ Ajouter = @(); Retirer = @(); Pack = '' }
    $path = $null
    try { $path = Resolve-ProfilePath $Profile } catch { }
    if (-not $path) { return $res }
    $j = Read-JsonFile $path
    if ($j.PSObject.Properties['Taches']) {
        if ($j.Taches.PSObject.Properties['Ajouter']) { $res.Ajouter = @($j.Taches.Ajouter) }
        if ($j.Taches.PSObject.Properties['Retirer']) { $res.Retirer = @($j.Taches.Retirer) }
    }
    if ($j.PSObject.Properties['PackParDefaut']) { $res.Pack = [string]$j.PackParDefaut }
    return $res
}

function Edit-TaskListForProfile {
    <# Applique les ajouts/retraits de tâches du profil de client à une liste issue d'un mode. #>
    param([object[]]$TaskList, [string]$Profile)
    $edits = Get-ProfileTaskEdits $Profile
    $ids = @($TaskList | ForEach-Object { $_.Id } | Where-Object { $edits.Retirer -notcontains $_ })
    $ids += @($edits.Ajouter | Where-Object { $ids -notcontains $_ })
    if (-not $ids.Count) { return @() }
    return (Get-AtelysTasks -Ids $ids)
}

function Get-StageFiles {
    <# À dot-sourcer depuis le script principal (portée script) : foreach ($f in Get-StageFiles) { . $f } #>
    Get-ChildItem (Join-Path $script:Ctx.Root 'lib\stages') -Filter '*.ps1' | Sort-Object Name |
        ForEach-Object { $_.FullName }
}

function Start-Session {
    param([string]$ReportRoot)
    if (-not $ReportRoot) { $ReportRoot = Join-Path $script:Ctx.Root 'rapports' }
    $script:Ctx.ReportRoot = $ReportRoot
    $script:Ctx.SessionId = '{0}_{1}' -f $env:COMPUTERNAME, (Get-Date -Format 'yyyy-MM-dd_HH\hmm')
    $script:Ctx.ReportDir = Join-Path $ReportRoot $script:Ctx.SessionId
    New-Item -ItemType Directory -Force -Path $script:Ctx.ReportDir | Out-Null
    $script:Ctx.LogFile = Join-Path $script:Ctx.ReportDir 'journal.txt'
    $script:Ctx.StartTime = Get-Date
}

function ConvertTo-Hashtable {
    <# Les objets relus depuis JSON (PS 5.1) deviennent des PSCustomObject : on les remet en tables. #>
    param($InputObject, [switch]$Ordered)
    $h = if ($Ordered) { [ordered]@{} } else { @{} }
    if ($null -eq $InputObject) { return $h }
    foreach ($p in $InputObject.PSObject.Properties) {
        $v = $p.Value
        if ($v -is [System.Management.Automation.PSCustomObject]) { $v = ConvertTo-Hashtable $v }
        $h[$p.Name] = $v
    }
    return $h
}

function Restore-Session {
    param([Parameter(Mandatory)] $State)
    $script:Ctx.SessionId = $State.SessionId
    $script:Ctx.ReportDir = $State.ReportDir
    $script:Ctx.LogFile = $State.LogFile
    $script:Ctx.StartTime = [datetime]$State.StartTime
    $script:Ctx.BytesFreed = [int64]$State.BytesFreed
    $script:Ctx.Metrics = ConvertTo-Hashtable $State.Metrics
    $script:Ctx.Inventory = ConvertTo-Hashtable $State.Inventory -Ordered
    $script:Ctx.Counters = ConvertTo-Hashtable $State.Counters
    if ($State.PSObject.Properties['Snapshot']) { $script:Ctx.Snapshot = ConvertTo-Hashtable $State.Snapshot -Ordered }
    if ($State.PSObject.Properties['Temperature']) { $script:Ctx.Temperature = $State.Temperature }
    if ($State.PSObject.Properties['ReportRoot'] -and $State.ReportRoot) { $script:Ctx.ReportRoot = $State.ReportRoot }
    if ($State.PSObject.Properties['Portable'] -and $State.Portable) { $script:Ctx.Portable = ConvertTo-Hashtable $State.Portable }
    foreach ($r in @($State.Results)) { if ($r) { [void]$script:Ctx.Results.Add($r) } }
    foreach ($f in @($State.Findings)) { if ($f) { [void]$script:Ctx.Findings.Add($f) } }
}

function Protect-Text {
    <# Chiffre un texte avec DPAPI (compte courant) pour ne jamais l'écrire en clair sur le disque. #>
    param([string]$Text)
    if (-not $Text) { return '' }
    return (ConvertTo-SecureString $Text -AsPlainText -Force | ConvertFrom-SecureString)
}

function Test-IsAdmin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    return (New-Object Security.Principal.WindowsPrincipal $id).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

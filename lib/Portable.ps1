# Atelys — fonctionnement depuis une clé USB
#
# Problème : après un redémarrage, la clé peut avoir changé de lettre ou avoir été retirée,
# et la reprise (qui pointait vers la clé) échouerait.
# Solution : juste avant de redémarrer, Atelys se copie sur le PC (ProgramData\Atelys\reprise)
# avec les rapports de la séance, et reprend depuis cette copie. À la fin, les rapports sont
# rapatriés sur la clé (retrouvée par son identifiant de volume, quelle que soit sa lettre),
# puis la copie locale est effacée. Si la clé n'est pas là, les rapports restent sur le PC et
# seront importés automatiquement la prochaine fois qu'Atelys sera lancé depuis la clé.

$script:LocalResumeRoot = Join-Path $env:ProgramData 'Atelys\reprise'

function Test-PortableRoot {
    <# Vrai si le chemin est sur une clé USB, un disque USB ou un partage réseau. #>
    param([string]$Path)
    if (-not $Path) { return $false }
    if ($Path.StartsWith('\\')) { return $true }
    $q = Split-Path -Qualifier $Path -ErrorAction SilentlyContinue
    if (-not $q) { return $false }
    $l = $q.TrimEnd(':')
    if ("$($l):" -eq $env:SystemDrive) { return $false }
    try {
        $v = Get-Volume -DriveLetter $l -ErrorAction Stop
        if ($v.DriveType -eq 'Removable') { return $true }
        $disk = Get-Partition -DriveLetter $l -ErrorAction Stop | Get-Disk -ErrorAction Stop
        return ($disk.BusType -eq 'USB')
    }
    catch { return $false }
}

function Get-RelativeToDrive {
    param([string]$Path)
    $q = Split-Path -Qualifier $Path -ErrorAction SilentlyContinue
    if ($q) { return $Path.Substring($q.Length) }
    return $Path
}

function Invoke-Robocopy {
    param([string]$From, [string]$To)
    if (-not (Test-Path $From)) { return 0 }
    & robocopy.exe $From $To /E /COPY:DAT /R:1 /W:1 /NP /NFL /NDL /NJH /NJS /XD 'rapports' '.git' '.github' 'tests' 'secours' | Out-Null
    return $LASTEXITCODE
}

function Move-SessionToLocal {
    <# Avant un redémarrage depuis une clé : copie le programme et la séance en cours sur le PC. #>
    $origRoot = $script:Ctx.Root
    $origReportRoot = Get-ReportRoot
    $volId = $null
    $q = Split-Path -Qualifier $origRoot -ErrorAction SilentlyContinue
    if ($q) { try { $volId = (Get-Volume -DriveLetter $q.TrimEnd(':') -ErrorAction Stop).UniqueId } catch { } }
    $prog = Join-Path $script:LocalResumeRoot 'programme'
    $reps = Join-Path $script:LocalResumeRoot 'rapports'
    Write-Log 'Atelys tourne depuis une clé : copie temporaire sur le PC pour reprendre sans elle après le redémarrage.' -Level Detail
    $rc = Invoke-Robocopy $origRoot $prog
    if ($rc -ge 8 -or -not (Test-Path (Join-Path $prog 'Atelys.ps1'))) { throw "Copie locale d'Atelys impossible (code $rc)." }
    $localSession = Join-Path $reps $script:Ctx.SessionId
    [void](Invoke-Robocopy $script:Ctx.ReportDir $localSession)
    [void](Invoke-Robocopy (Join-Path $origReportRoot 'historique') (Join-Path $reps 'historique'))
    $script:Ctx.Portable = @{
        OrigRoot = $origRoot; OrigReportRoot = $origReportRoot; VolumeId = $volId
        RelRoot = (Get-RelativeToDrive $origRoot); RelReportRoot = (Get-RelativeToDrive $origReportRoot)
        LocalProgram = $prog; LocalReports = $reps
    }
    $script:Ctx.Root = $prog
    $script:Ctx.ReportRoot = $reps
    $script:Ctx.ReportDir = $localSession
    $script:Ctx.LogFile = Join-Path $localSession 'journal.txt'
}

function Find-PortableReportRoot {
    <# Retrouve le dossier des rapports sur la clé, même si elle a changé de lettre. #>
    param($Portable)
    if (-not $Portable) { return $null }
    if ($Portable.OrigReportRoot -and ([string]$Portable.OrigReportRoot).StartsWith('\\') -and (Test-Path $Portable.OrigReportRoot)) {
        return $Portable.OrigReportRoot
    }
    $letters = @()
    if ($Portable.VolumeId) {
        $letters += @(Get-Volume -ErrorAction SilentlyContinue | Where-Object { $_.UniqueId -eq $Portable.VolumeId -and $_.DriveLetter } |
            ForEach-Object { [string]$_.DriveLetter })
    }
    $letters += @(Get-PSDrive -PSProvider FileSystem | ForEach-Object { $_.Name } | Where-Object { $_.Length -eq 1 })
    foreach ($l in $letters | Select-Object -Unique) {
        if ((Test-Path "$($l):$($Portable.RelRoot)\Atelys.ps1") -and "$($l):" -ne $env:SystemDrive) {
            return "$($l):$($Portable.RelReportRoot)"
        }
    }
    return $null
}

function Merge-HistoryFolder {
    <# Fusionne les historiques et les notes (sans doublon) d'un dossier vers un autre. #>
    param([string]$From, [string]$To)
    if (-not (Test-Path $From)) { return }
    New-Item -ItemType Directory -Force -Path $To | Out-Null
    foreach ($f in Get-ChildItem $From -File) {
        $dest = Join-Path $To $f.Name
        if (-not (Test-Path $dest)) { Copy-Item $f.FullName $dest; continue }
        if ($f.Extension -eq '.json') {
            $a = @(); $b = @()
            try { $a = @(Get-Content $dest -Raw -Encoding UTF8 | ConvertFrom-Json) } catch { }
            try { $b = @(Get-Content $f.FullName -Raw -Encoding UTF8 | ConvertFrom-Json) } catch { }
            $seen = @{}
            $all = New-Object System.Collections.ArrayList
            foreach ($e in @(@($a) + @($b))) {
                if (-not $e) { continue }
                $k = [string]$e.Session
                if ($seen.ContainsKey($k)) { continue }
                $seen[$k] = $true
                [void]$all.Add($e)
            }
            $all = @($all | Sort-Object { [datetime]$_.Date } | Select-Object -Last 50)
            ConvertTo-Json -InputObject $all -Depth 5 | Set-Content -Path $dest -Encoding UTF8
        }
        else {
            $lines = @(Get-Content $dest -Encoding UTF8) + @(Get-Content $f.FullName -Encoding UTF8 | Where-Object { $_ })
            $lines | Select-Object -Unique | Set-Content -Path $dest -Encoding UTF8
        }
    }
}

function Copy-LocalReportsTo {
    param([string]$LocalReports, [string]$Target)
    foreach ($d in Get-ChildItem $LocalReports -Directory -ErrorAction SilentlyContinue | Where-Object Name -ne 'historique') {
        [void](Invoke-Robocopy $d.FullName (Join-Path $Target $d.Name))
    }
    Merge-HistoryFolder (Join-Path $LocalReports 'historique') (Join-Path $Target 'historique')
}

function Remove-LocalResumeCopy {
    <# Efface la copie locale du programme quelques secondes après la fin (elle est en cours d'utilisation). #>
    $prog = Join-Path $script:LocalResumeRoot 'programme'
    if (-not (Test-Path $prog)) { return }
    $cmd = "/c timeout /t 15 /nobreak >nul & rmdir /s /q `"$prog`""
    Start-Process -FilePath 'cmd.exe' -ArgumentList $cmd -WindowStyle Hidden
}

function Sync-PortableReports {
    <# Fin d'une intervention reprise depuis la copie locale : rapatrie les rapports sur la clé.
       Si la clé est absente, on l'attend quelques minutes (sans bloquer : aucune touche à presser). #>
    param([int]$WaitMinutes = 10)
    $p = $script:Ctx.Portable
    if (-not $p) { return }
    $target = Find-PortableReportRoot $p
    if (-not $target -and $WaitMinutes -gt 0) {
        Write-Host "   Rebranchez la clé Atelys : les rapports y seront copiés automatiquement (attente $WaitMinutes min)." -ForegroundColor Cyan
        Write-ProgressEvent @{ t = 'log'; level = 'Warn'; msg = 'Rebranchez la clé Atelys pour y copier les rapports.' }
        $deadline = (Get-Date).AddMinutes($WaitMinutes)
        while (-not $target -and (Get-Date) -lt $deadline) {
            Start-Sleep -Seconds 5
            $target = Find-PortableReportRoot $p
        }
    }
    if ($target) {
        Copy-LocalReportsTo -LocalReports $p.LocalReports -Target $target
        Remove-Item $p.LocalReports -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item (Join-Path $script:LocalResumeRoot 'a-rapatrier.json') -Force -ErrorAction SilentlyContinue
        Write-Host "   Rapports copiés sur la clé : $target" -ForegroundColor Green
    }
    else {
        @{ LocalReports = $p.LocalReports; Date = (Get-Date).ToString('o') } | ConvertTo-Json |
            Set-Content -Path (Join-Path $script:LocalResumeRoot 'a-rapatrier.json') -Encoding UTF8
        Write-Host "   Clé absente : rapports conservés sur ce PC ($($p.LocalReports)). Ils seront copiés sur la clé au prochain lancement d'Atelys depuis celle-ci." -ForegroundColor Yellow
    }
    Remove-LocalResumeCopy
}

function Import-PendingReports {
    <# Au lancement depuis la clé : récupère les rapports laissés sur le PC par une reprise sans clé. #>
    $flag = Join-Path $script:LocalResumeRoot 'a-rapatrier.json'
    if (-not (Test-Path $flag)) { return }
    if (-not (Test-PortableRoot $script:Ctx.Root)) { return }
    try {
        $j = Get-Content $flag -Raw -Encoding UTF8 | ConvertFrom-Json
        if (Test-Path $j.LocalReports) {
            Copy-LocalReportsTo -LocalReports $j.LocalReports -Target (Get-ReportRoot)
            Remove-Item $j.LocalReports -Recurse -Force -ErrorAction SilentlyContinue
            Write-Host "   Rapports d'une intervention précédente récupérés sur la clé." -ForegroundColor Green
        }
        Remove-Item $flag -Force -ErrorAction SilentlyContinue
    }
    catch { Write-Host "   Rapports en attente non récupérés : $($_.Exception.Message)" -ForegroundColor Yellow }
}

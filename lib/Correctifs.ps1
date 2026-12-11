# Atelys — corrections proposées à partir des points du rapport
#
# config\correctifs.json associe chaque type de problème (expression régulière sur le titre du point)
# à des actions : tâches du moteur (« tache:id ») ou outils de la boîte à outils (« outil:id?Param=valeur »).
# « Sur » = la correction est sans risque : elle fait partie de « Tout corriger ».
# Les propositions sont enregistrées dans corrections.json (dossier du rapport) et appliquées avec -Corriger.

$script:FixCatalogue = $null
function Get-FixCatalogue {
    if ($null -eq $script:FixCatalogue) {
        $f = Join-Path $script:Ctx.Root 'config\correctifs.json'
        $script:FixCatalogue = if (Test-Path $f) { @((Get-Content $f -Raw -Encoding UTF8 | ConvertFrom-Json).Correctifs) } else { @() }
    }
    return $script:FixCatalogue
}

function ConvertFrom-FixAction {
    <# « outil:net.dns?Choix=cloudflare » → Type, Id, Params #>
    param([string]$Action)
    $type, $rest = $Action -split ':', 2
    $id, $query = $rest -split '\?', 2
    $params = @{}
    if ($query) {
        foreach ($pair in $query -split '&') {
            $k, $v = $pair -split '=', 2
            if ($k) { $params[[uri]::UnescapeDataString($k)] = [uri]::UnescapeDataString([string]$v) }
        }
    }
    return [pscustomobject]@{ Type = $type; Id = $id; Params = $params }
}

function Test-FixActionManual {
    <# Vrai si l'action demande une saisie que le catalogue ne fournit pas (elle se lance alors depuis la boîte à outils). #>
    param($Action)
    if ($Action.Type -ne 'outil') { return $false }
    $tool = Get-Tools -Id $Action.Id | Select-Object -First 1
    if (-not $tool) { return $true }
    foreach ($i in $tool.Inputs) {
        $hasDefault = $i.ContainsKey('Default') -and [string]$i.Default -ne ''
        if (-not $hasDefault -and -not $Action.Params.ContainsKey($i.Name)) { return $true }
    }
    return $false
}

function Get-FixProposals {
    <# Corrections qui répondent aux points du rapport, dans l'ordre du catalogue. #>
    param([object[]]$Findings = @($script:Ctx.Findings))
    $res = New-Object System.Collections.ArrayList
    $titles = @($Findings | Where-Object { $_.Severity -ne 'Info' -or $_.Title -match 'peut passer à Windows 11|Démarrage rapide' } | ForEach-Object { [string]$_.Title })
    foreach ($fx in Get-FixCatalogue) {
        $hits = @($titles | Where-Object { $_ -match $fx.Motif })
        if (-not $hits.Count) { continue }
        $actions = @(@($fx.Actions) | ForEach-Object { ConvertFrom-FixAction $_ } | Where-Object {
            ($_.Type -eq 'tache' -and @(Get-AtelysTasks -Ids $_.Id).Count) -or ($_.Type -eq 'outil' -and @(Get-Tools -Id $_.Id).Count) })
        $manual = @($actions | Where-Object { Test-FixActionManual $_ }).Count -gt 0
        $kind = if (-not $actions.Count) { 'Conseil' } elseif ($manual) { 'Manuel' } elseif ($fx.Sur) { 'Sur' } else { 'AValider' }
        [void]$res.Add([pscustomobject]@{
            Id = $fx.Id; Nom = $fx.Nom; Explication = $fx.Explication; Genre = $kind; Memoire = (Get-FixMemoryText $fx.Id)
            Actions = @($fx.Actions); Constats = @($hits | Select-Object -Unique)
            Libelles = @($actions | ForEach-Object {
                if ($_.Type -eq 'tache') { (Get-AtelysTasks -Ids $_.Id | Select-Object -First 1).Name } else { (Get-Tools -Id $_.Id | Select-Object -First 1).Name } })
        })
    }
    return $res
}

function Save-FixProposals {
    <# Écrit corrections.json dans le dossier du rapport (lu par l'interface, la console et la boîte à outils). #>
    $p = @(Get-FixProposals)
    $file = Join-Path $script:Ctx.ReportDir 'corrections.json'
    if (-not $p.Count) { if (Test-Path $file) { Remove-Item $file -Force }; return @() }
    [System.IO.File]::WriteAllText($file, (ConvertTo-Json @($p) -Depth 5), (New-Object System.Text.UTF8Encoding $false))
    return $p
}

function Read-FixProposals {
    param([string]$ReportDir)
    $f = Join-Path $ReportDir 'corrections.json'
    if (-not (Test-Path $f)) { return @() }
    return @(Get-Content $f -Raw -Encoding UTF8 | ConvertFrom-Json)
}

function Get-FixPlan {
    <# Identifiants de corrections → tâches du moteur (dans l'ordre des étapes) et outils, sans doublon. #>
    param([string[]]$Ids)
    $cat = Get-FixCatalogue
    $taskIds = New-Object System.Collections.ArrayList
    $ctlIds = New-Object System.Collections.ArrayList
    $tools = New-Object System.Collections.ArrayList
    $names = @()
    foreach ($id in $Ids) {
        $fx = $cat | Where-Object Id -eq $id | Select-Object -First 1
        if (-not $fx) { Write-Log "Correction inconnue : $id" -Level Warn; continue }
        $names += $fx.Nom
        foreach ($c in @($fx.Controle)) { if ($c -and -not $ctlIds.Contains($c)) { [void]$ctlIds.Add($c) } }
        foreach ($a in @($fx.Actions) | ForEach-Object { ConvertFrom-FixAction $_ }) {
            if ($a.Type -eq 'tache') { if (-not $taskIds.Contains($a.Id)) { [void]$taskIds.Add($a.Id) } }
            elseif ($a.Type -eq 'outil' -and -not @($tools | Where-Object Id -eq $a.Id).Count) { [void]$tools.Add($a) }
        }
    }
    # Contrôles : relancés APRÈS les corrections, seulement s'ils ne font pas déjà partie des corrections
    $ctl = @(Get-AtelysTasks -Ids @($ctlIds | Where-Object { -not $taskIds.Contains($_) }) | Where-Object ReadOnly)
    return [pscustomobject]@{ Tasks = @(Get-AtelysTasks -Ids @($taskIds)); Tools = @($tools); Controls = $ctl; Names = $names }
}

function Invoke-FixTools {
    <# Outils d'une session de corrections : exécutés avec les paramètres du catalogue, résultat ajouté au rapport. #>
    param([object[]]$Tools)
    $n = 0
    foreach ($a in $Tools) {
        $n++
        $tool = Get-Tools -Id $a.Id | Select-Object -First 1
        if (-not $tool) { continue }
        Write-Log "[Corrections] $($tool.Name)" -Level Step
        Write-ProgressEvent @{ t = 'task'; id = "outil:$($a.Id)"; name = $tool.Name; stage = 'Corrections'; index = $n; total = @($Tools).Count }
        $status = 'OK'; $summary = ''
        if (Test-FixActionManual $a) {
            $status = 'Ignoré'; $summary = 'Demande une saisie : à lancer depuis la boîte à outils.'
            Write-Log $summary -Level Warn
        }
        elseif ($script:Ctx.DryRun) { $status = 'Simulé'; Write-Log "[Simulation] $($tool.Name)" -Level Sim }
        else {
            $params = @{}
            foreach ($k in $a.Params.Keys) { $params[$k] = $a.Params[$k] }
            foreach ($i in $tool.Inputs) { if (-not $params.ContainsKey($i.Name) -and $i.ContainsKey('Default')) { $params[$i.Name] = $i.Default } }
            $script:Ctx.TaskWarned = $false
            try {
                $out = @(& $tool.Action $params)
                foreach ($o in $out) { if ($null -ne $o -and "$o" -ne '') { Write-Log "$o" } }
                $summary = [string]($out | Where-Object { $_ } | Select-Object -Last 1)
                if ($script:Ctx.TaskWarned) { $status = 'Avertissement' }
            }
            catch [System.OperationCanceledException] { $status = 'Ignoré'; $summary = $_.Exception.Message }
            catch { $status = 'Erreur'; $summary = $_.Exception.Message; Write-Log "Erreur : $summary" -Level Error }
        }
        [void]$script:Ctx.Results.Add([pscustomobject]@{ Id = "outil:$($a.Id)"; Stage = 'Corrections'; Name = $tool.Name; Status = $status; Summary = $summary; Seconds = 0 })
        Write-ProgressEvent @{ t = 'result'; id = "outil:$($a.Id)"; status = $status; summary = $summary }
    }
}

function Get-FixReportHtml {
    <# Section « Corrections proposées » du rapport du technicien. #>
    param([object[]]$Proposals)
    if (-not @($Proposals).Count) { return '' }
    $e = { param($t) ConvertTo-HtmlText $t }
    $badge = @{ Sur = @('#E1F5EE', '#0F6E56', 'sûre : comprise dans « Tout corriger »'); AValider = @('#FEF3E2', '#9A5B07', 'à valider avec le client')
                Manuel = @('#E6F1FB', '#0C447C', 'demande une saisie : boîte à outils'); Conseil = @('#F2F4F7', '#475467', 'conseil / matériel') }
    $rows = foreach ($p in $Proposals) {
        $b = $badge[[string]$p.Genre]
        $acts = if (@($p.Libelles).Count) { '<div class="fx-a">' + (& $e (@($p.Libelles) -join ' › ')) + '</div>' } else { '' }
        $why = (@($p.Constats) | ForEach-Object { "<li>$(& $e $_)</li>" }) -join ''
        @"
<div class="fx"><div class="fx-h"><b>$(& $e $p.Nom)</b><span style="background:$($b[0]);color:$($b[1])">$(& $e $b[2])</span></div>
$acts$(if ($p.PSObject.Properties['Memoire'] -and $p.Memoire) { "<div class=`"fx-a`">Mémoire de l'atelier : $(& $e $p.Memoire)</div>" })<ul>$why</ul>$(if ($p.Explication) { "<div class=`"fx-x`">$(& $e $p.Explication)</div>" })
$(if ($p.Genre -ne 'Conseil') { "<code>.\Atelys.ps1 -Corriger $($p.Id)</code>" })</div>
"@
    }
    $safe = @($Proposals | Where-Object Genre -eq 'Sur' | ForEach-Object { $_.Id })
    $all = if ($safe.Count) { "<p>Toutes les corrections sûres en une fois : <code>.\Atelys.ps1 -Corriger $($safe -join ',')</code> (ou bouton « Tout corriger » dans l'interface).</p>" } else { '' }
    return @"
<style>.fx{border:1px solid #E4E7EC;border-radius:10px;padding:10px 14px;margin:8px 0}.fx-h{display:flex;justify-content:space-between;gap:10px;align-items:center}
.fx-h span{font-size:12px;border-radius:12px;padding:2px 10px;white-space:nowrap}.fx-a{color:#475467;font-size:13px;margin-top:2px}.fx ul{margin:6px 0;padding-left:18px;font-size:13px}
.fx-x{font-size:12.5px;color:#667085}.fx code{display:inline-block;margin-top:6px;font-size:12px;background:#F2F4F7;padding:2px 8px;border-radius:6px}</style>
<h2>Corrections proposées ($(@($Proposals).Count))</h2>$all
$($rows -join "`n")
"@
}

# ======================================================================== mémoire de l'atelier
function Get-FixMemoryPath { Join-Path (Get-ReportRoot) 'memoire-corrections.json' }

function Get-FixMemory {
    $f = Get-FixMemoryPath
    if (Test-Path $f) { try { return (Get-Content $f -Raw -Encoding UTF8 | ConvertFrom-Json) } catch { } }
    return [pscustomobject]@{}
}

function Get-FixMemoryText {
    param([string]$Id)
    $m = Get-FixMemory
    if (-not $m.PSObject.Properties[$Id]) { return '' }
    $n = [int]$m.$Id.Essais
    if (-not $n) { return '' }
    return "réglé $([int]$m.$Id.Reussites) fois sur $n à l'atelier"
}

function Save-FixOutcomes {
    <# Fin d'une session de corrections : le problème a-t-il disparu ? Résultat dans le rapport et dans la mémoire de l'atelier. #>
    if (-not @($script:Ctx.FixIds).Count -or $script:Ctx.DryRun) { return }
    $mem = Get-FixMemory
    $titles = @($script:Ctx.Findings | Where-Object Severity -ne 'Info' | ForEach-Object { [string]$_.Title })
    foreach ($id in $script:Ctx.FixIds) {
        $fx = Get-FixCatalogue | Where-Object Id -eq $id | Select-Object -First 1
        if (-not $fx) { continue }
        $actions = @(@($fx.Actions) | ForEach-Object { ConvertFrom-FixAction $_ })
        $verifiable = @($fx.Controle).Count -gt 0 -or @($actions | Where-Object Type -eq 'tache').Count -gt 0
        if (-not $verifiable) { continue }
        $still = @($titles | Where-Object { $_ -match $fx.Motif })
        $ok = -not $still.Count
        if (-not $mem.PSObject.Properties[$id]) { $mem | Add-Member -NotePropertyName $id -NotePropertyValue ([pscustomobject]@{ Essais = 0; Reussites = 0; Derniere = '' }) }
        $mem.$id.Essais = [int]$mem.$id.Essais + 1
        if ($ok) { $mem.$id.Reussites = [int]$mem.$id.Reussites + 1 }
        $mem.$id.Derniere = (Get-Date).ToString('s')
        if ($ok) { Add-Finding -Severity Info -Title "Correction réussie : $($fx.Nom) (le problème a disparu)." }
        else { Add-Finding -Severity Attention -Title "Correction sans effet : $($fx.Nom)" -Detail ($still -join ' ; ') -Advice $(if ($fx.Explication) { $fx.Explication } else { 'Le problème persiste : à traiter à la main.' }) }
    }
    try { [System.IO.File]::WriteAllText((Get-FixMemoryPath), (ConvertTo-Json $mem -Depth 4), (New-Object System.Text.UTF8Encoding $false)) } catch { }
}

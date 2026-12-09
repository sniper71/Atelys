# Atelys — boîte à outils : actions manuelles de dépannage, à la demande
#
# Un outil « Lancer » ouvre une console Windows (instantané, dans le processus courant).
# Un outil « Executer » tourne dans un processus séparé dont la sortie s'affiche dans le journal :
# l'interface ne gèle pas. Les paramètres sont demandés AVANT le lancement.

$script:Tools = New-Object System.Collections.ArrayList
$script:ToolCategories = @('Consoles Windows', 'Système', 'Réseau', 'Disques et données', 'Réparations Windows', 'Comptes et licences', 'Sécurité', 'Chez le client', 'Atelier')

function Register-Tool {
    param(
        [Parameter(Mandatory)] [string]$Id,
        [Parameter(Mandatory)] [string]$Category,
        [Parameter(Mandatory)] [string]$Name,
        [string]$Description = '',
        [ValidateSet('Lancer', 'Executer')] [string]$Kind = 'Executer',
        [object[]]$Inputs = @(),          # @{ Name='X'; Prompt='Question'; Default=''; Choices=@('a','b') }
        [string]$Confirm = '',            # question de confirmation avant exécution (action sensible)
        [Parameter(Mandatory)] [scriptblock]$Action
    )
    [void]$script:Tools.Add([pscustomobject]@{
        Id = $Id; Category = $Category; Name = $Name; Description = $Description; Kind = $Kind
        Inputs = @($Inputs); Confirm = $Confirm; Action = $Action
    })
}

function Get-Tools {
    param([string]$Category, [string]$Id)
    $all = @($script:Tools)
    if ($Id) { return @($all | Where-Object Id -eq $Id) }
    if ($Category) { return @($all | Where-Object Category -eq $Category) }
    return $all
}

function Get-ToolFiles {
    Get-ChildItem (Join-Path $script:Ctx.Root 'lib\tools') -Filter '*.ps1' | Sort-Object Name | ForEach-Object { $_.FullName }
}

function Invoke-Tool {
    param([Parameter(Mandatory)] [string]$Id, [hashtable]$Params = @{})
    $tool = Get-Tools -Id $Id | Select-Object -First 1
    if (-not $tool) { throw "Outil inconnu : $Id" }
    foreach ($i in $tool.Inputs) {
        if (-not $Params.ContainsKey($i.Name) -and $i.ContainsKey('Default')) { $Params[$i.Name] = $i.Default }
    }
    Write-Log "$($tool.Category) › $($tool.Name)" -Level Step
    $ErrorActionPreference = 'Continue'
    try {
        $out = & $tool.Action $Params
        foreach ($o in @($out)) { if ($null -ne $o -and "$o" -ne '') { Write-Log "$o" } }
        Write-Log 'Terminé.' -Level OK
    }
    catch [System.OperationCanceledException] { Write-Log $_.Exception.Message -Level Warn }
    catch { Write-Log "Erreur : $($_.Exception.Message)" -Level Error }
}

function ConvertTo-ToolArgument {
    param([hashtable]$Params)
    $json = $Params | ConvertTo-Json -Compress
    return [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($json))
}

function ConvertFrom-ToolArgument {
    param([string]$Encoded)
    if (-not $Encoded) { return @{} }
    $json = [System.Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($Encoded))
    return (ConvertTo-Hashtable ($json | ConvertFrom-Json))
}

function Read-ToolInputsConsole {
    param($Tool)
    $p = @{}
    foreach ($i in $Tool.Inputs) {
        $def = if ($i.ContainsKey('Default')) { [string]$i.Default } else { '' }
        $q = "   $($i.Prompt)"
        if ($i.ContainsKey('Choices') -and $i.Choices) { $q += " ($($i.Choices -join ' / '))" }
        if ($def) { $q += " [$def]" }
        $v = (Read-Host $q).Trim()
        if (-not $v) { $v = $def }
        $p[$i.Name] = $v
    }
    return $p
}

# --------------------------------------------------------------------- petits utilitaires pour les outils
function Format-TextTable {
    <# Transforme des objets en lignes de texte lisibles dans le journal. #>
    param([Parameter(ValueFromPipeline)] $InputObject, [string[]]$Property)
    begin { $items = @() }
    process { $items += $InputObject }
    end {
        if (-not $items) { return }
        ($items | Format-Table -Property $Property -AutoSize | Out-String -Width 220).TrimEnd() -split "`r?`n"
    }
}

function Get-ActiveAdapter {
    Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object Status -eq 'Up' |
        Sort-Object { if ($_.MediaType -match '802.3') { 0 } else { 1 } } | Select-Object -First 1
}

function Stop-IfCancelled {
    param([string]$Answer, [string]$Message = 'Annulé.')
    if (-not $Answer) { throw (New-Object System.OperationCanceledException $Message) }
}

# --------------------------------------------------------------------- codes d'erreur
$script:ErrorCodes = $null
function Get-ErrorExplanation {
    <# Explique un code d'écran bleu, de Windows Update ou du Gestionnaire de périphériques. #>
    param([Parameter(Mandatory)] [string]$Code)
    if ($null -eq $script:ErrorCodes) {
        $script:ErrorCodes = Get-Content (Join-Path $script:Ctx.Root 'config\codes-erreur.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    }
    $c = $Code.Trim()
    if ($c -match '^\d{1,2}$') {
        $p = $script:ErrorCodes.Peripherique.PSObject.Properties[$c]
        if ($p) { return "Code $c (Gestionnaire de périphériques) : $($p.Value)" }
    }
    $hex = $c -replace '^(0x)?', ''
    $val = [uint64]0
    if ([uint64]::TryParse($hex, [System.Globalization.NumberStyles]::HexNumber, $null, [ref]$val)) {
        $k8 = '0x{0:X8}' -f $val
        foreach ($k in $script:ErrorCodes.EcranBleu.PSObject.Properties) {
            if ($k.Name -eq $k8) { return "Écran bleu $k8 $($k.Value.Nom) : $($k.Value.Sens) Piste : $($k.Value.Piste)" }
        }
        foreach ($k in $script:ErrorCodes.WindowsUpdate.PSObject.Properties) {
            if ($k.Name -eq $k8) { return "Code $k8 : $($k.Value.Sens) Piste : $($k.Value.Piste)" }
        }
        # Sinon : message officiel de Windows pour ce code
        $txt = (& certutil.exe -error $k8 2>$null | Select-Object -Skip 1 | Where-Object { $_.Trim() -and $_ -notmatch '(?i)certutil' }) -join ' '
        if ($txt) { return "Code $k8 : $($txt.Trim())" }
    }
    return "Code $c : inconnu de la base d'Atelys et de Windows."
}

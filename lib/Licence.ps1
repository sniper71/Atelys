# Atelys — licence par atelier (vérifiée hors ligne)
#
# L'éditeur (vous) crée une paire de clés avec outils\licence.ps1 -Initialiser : la clé publique va dans
# lib\assets\licence-cle-publique.xml (distribuée), la clé privée reste chez vous.
# Une licence = des informations (atelier, e-mail, date de fin) signées avec la clé privée.
# Sans clé publique dans la distribution, aucune licence n'est demandée (usage personnel).
# Sans licence valide, tout fonctionne, mais les documents remis au client portent la mention « évaluation ».

function Get-LicencePublicKeyPath { Join-Path $script:Ctx.Root 'lib\assets\licence-cle-publique.xml' }

function Get-LicenceFilePath {
    $p = Join-Path $script:Ctx.Root 'config\licence.txt'
    if (Test-Path $p) { return $p }
    $alt = Join-Path $env:ProgramData 'Atelys\licence.txt'
    if (Test-Path $alt) { return $alt }
    return $p
}

function Test-LicenceKey {
    <# Vérifie une clé « données.signature » ; renvoie les informations de la licence, ou $null. #>
    param([Parameter(Mandatory)] [string]$Key)
    $pub = Get-LicencePublicKeyPath
    if (-not (Test-Path $pub)) { return $null }
    $k = ($Key -replace '\s', '')
    $parts = $k.Split('.')
    if ($parts.Count -ne 2) { return $null }
    try {
        $data = [Convert]::FromBase64String($parts[0])
        $sig = [Convert]::FromBase64String($parts[1])
        $rsa = New-Object System.Security.Cryptography.RSACryptoServiceProvider
        $rsa.FromXmlString([System.IO.File]::ReadAllText($pub))
        $ok = $rsa.VerifyData($data, 'SHA256', $sig)
        $rsa.Dispose()
        if (-not $ok) { return $null }
        $info = [System.Text.Encoding]::UTF8.GetString($data) | ConvertFrom-Json
        $expired = $false
        if ($info.Expire) { $expired = ([datetime]$info.Expire) -lt (Get-Date).Date }
        $info | Add-Member -NotePropertyName Expiree -NotePropertyValue $expired -Force
        return $info
    }
    catch { return $null }
}

$script:LicenceCache = $null
function Get-AtelysLicence {
    <# État de la licence : Mode = Libre (pas de licence demandée), Valide, Expirée ou Évaluation. #>
    if ($script:LicenceCache) { return $script:LicenceCache }
    $state = [pscustomobject]@{ Mode = 'Libre'; Atelier = ''; Expire = ''; Texte = 'Usage libre' }
    if (Test-Path (Get-LicencePublicKeyPath)) {
        $state.Mode = 'Évaluation'; $state.Texte = 'Version d''évaluation'
        $f = Get-LicenceFilePath
        if (Test-Path $f) {
            $info = Test-LicenceKey ((Get-Content $f -Raw).Trim())
            if ($info) {
                $state.Atelier = [string]$info.Atelier
                $state.Expire = [string]$info.Expire
                if ($info.Expiree) { $state.Mode = 'Expirée'; $state.Texte = "Licence expirée le $(([datetime]$info.Expire).ToString('dd/MM/yyyy'))" }
                else {
                    $state.Mode = 'Valide'
                    $state.Texte = "Licence : $($info.Atelier)" + $(if ($info.Expire) { " (jusqu'au $(([datetime]$info.Expire).ToString('dd/MM/yyyy')))" } else { '' })
                }
            }
        }
    }
    $script:LicenceCache = $state
    return $state
}

function Test-AtelysLicensed {
    $m = (Get-AtelysLicence).Mode
    return ($m -eq 'Libre' -or $m -eq 'Valide')
}

function Install-AtelysLicence {
    param([Parameter(Mandatory)] [string]$Key)
    $info = Test-LicenceKey $Key
    if (-not $info) { throw 'Clé de licence invalide (vérifiez qu''elle a été copiée en entier).' }
    $f = Join-Path $script:Ctx.Root 'config\licence.txt'
    try { Set-Content -Path $f -Value ($Key -replace '\s', '') -Encoding ASCII -ErrorAction Stop }
    catch {
        # Clé USB en lecture seule ou dossier protégé : on enregistre sur le PC
        $f = Join-Path $env:ProgramData 'Atelys\licence.txt'
        New-Item -ItemType Directory -Force -Path (Split-Path $f) | Out-Null
        Set-Content -Path $f -Value ($Key -replace '\s', '') -Encoding ASCII
    }
    $script:LicenceCache = $null
    return $info
}

# Atelys — outil de l'éditeur : création des licences à vendre aux ateliers.
#
#   1. Une seule fois :  powershell -ExecutionPolicy Bypass -File outils\licence.ps1 -Initialiser
#      → clé privée dans %APPDATA%\Atelys-Editeur (À SAUVEGARDER, NE JAMAIS DIFFUSER)
#      → clé publique dans lib\assets\licence-cle-publique.xml (diffusée avec Atelys)
#   2. Pour chaque client :
#      powershell -ExecutionPolicy Bypass -File outils\licence.ps1 -Atelier "Info Dépannage 44" -Email contact@id44.fr -Expire 2027-12-31
#      → affiche la clé à envoyer à l'atelier (et la garde dans le registre des licences).
#   Sans -Expire, la licence n'expire pas.
#
# Ce fichier ne contient aucun secret : il peut être diffusé, il ne sert à rien sans la clé privée.
param(
    [switch]$Initialiser,
    [string]$Atelier,
    [string]$Email = '',
    [string]$Expire = '',
    [ValidateSet('Atelier', 'Entreprise')] [string]$Edition = 'Atelier',
    [string]$ClePrivee = (Join-Path $env:APPDATA 'Atelys-Editeur\licence-cle-privee.xml')
)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
$pubPath = Join-Path $root 'lib\assets\licence-cle-publique.xml'

if ($Initialiser) {
    if (Test-Path $ClePrivee) { throw "Une clé privée existe déjà ($ClePrivee). La remplacer invaliderait toutes les licences vendues." }
    $rsa = New-Object System.Security.Cryptography.RSACryptoServiceProvider 3072
    New-Item -ItemType Directory -Force -Path (Split-Path $ClePrivee) | Out-Null
    [System.IO.File]::WriteAllText($ClePrivee, $rsa.ToXmlString($true))
    [System.IO.File]::WriteAllText($pubPath, $rsa.ToXmlString($false))
    $rsa.Dispose()
    Write-Host "Clé privée : $ClePrivee" -ForegroundColor Yellow
    Write-Host '   → sauvegardez-la (coffre-fort, clé USB chiffrée). Perdue = plus de nouvelles licences possibles.' -ForegroundColor Yellow
    Write-Host "Clé publique : $pubPath (à diffuser avec Atelys)" -ForegroundColor Green
    Write-Host 'À partir de maintenant, les copies d''Atelys sans licence sont en mode évaluation. Créez aussi la vôtre.'
    return
}

if (-not $Atelier) { throw 'Indiquez -Atelier "Nom de l''atelier" (ou -Initialiser la première fois).' }
if (-not (Test-Path $ClePrivee)) { throw "Clé privée introuvable : $ClePrivee (lancez d'abord -Initialiser)." }
if ($Expire) { $Expire = ([datetime]$Expire).ToString('yyyy-MM-dd') }
$payload = [ordered]@{ Atelier = $Atelier; Email = $Email; Edition = $Edition; Emis = (Get-Date).ToString('yyyy-MM-dd'); Expire = $Expire;
                       Id = [guid]::NewGuid().ToString('N').Substring(0, 12) } | ConvertTo-Json -Compress
$data = [System.Text.Encoding]::UTF8.GetBytes($payload)
$rsa = New-Object System.Security.Cryptography.RSACryptoServiceProvider
$rsa.FromXmlString([System.IO.File]::ReadAllText($ClePrivee))
$sig = $rsa.SignData($data, 'SHA256')
$rsa.Dispose()
$key = [Convert]::ToBase64String($data) + '.' + [Convert]::ToBase64String($sig)
$journal = Join-Path (Split-Path $ClePrivee) 'licences-emises.csv'
if (-not (Test-Path $journal)) { Set-Content $journal 'Date;Atelier;Email;Expire;Edition;Cle' -Encoding UTF8 }
Add-Content $journal ('{0};{1};{2};{3};{4};{5}' -f (Get-Date -Format 'yyyy-MM-dd'), ($Atelier -replace ';', ','), $Email, $Expire, $Edition, $key) -Encoding UTF8
Write-Host ''
Write-Host "Licence pour $Atelier :" -ForegroundColor Green
Write-Host $key
Write-Host ''
Write-Host "L'atelier la colle dans Boîte à outils › Atelier › Activer la licence. Registre : $journal"
try { Set-Clipboard $key; Write-Host '(copiée dans le presse-papiers)' } catch { }

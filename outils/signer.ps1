# Signe tous les scripts d'Atelys avec un certificat local, pour les PC où une stratégie
# de groupe impose des scripts signés (AllSigned). Lancé par Signer-Atelys.cmd.
# Pour une diffusion à d'autres techniciens, préférez un vrai certificat de signature de code.
$ErrorActionPreference = 'Stop'
$root = $env:ATELYS_ROOT
if (-not $root -or -not (Test-Path (Join-Path $root 'Atelys.ps1'))) { throw "Dossier d'Atelys introuvable : $root" }
$admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
$scope = if ($admin) { 'LocalMachine' } else { 'CurrentUser' }
$subject = 'CN=Atelys (signature locale)'

$cert = Get-ChildItem Cert:\CurrentUser\My -CodeSigningCert | Where-Object { $_.Subject -eq $subject -and $_.NotAfter -gt (Get-Date) } | Select-Object -First 1
if (-not $cert) {
    Write-Host '  Création du certificat de signature local…'
    $cert = New-SelfSignedCertificate -Type CodeSigningCert -Subject $subject -CertStoreLocation Cert:\CurrentUser\My `
        -KeyAlgorithm RSA -KeyLength 3072 -HashAlgorithm SHA256 -NotAfter (Get-Date).AddYears(5)
}
foreach ($storeName in 'Root', 'TrustedPublisher') {
    $store = New-Object System.Security.Cryptography.X509Certificates.X509Store $storeName, $scope
    $store.Open('ReadWrite')
    if (-not ($store.Certificates | Where-Object Thumbprint -eq $cert.Thumbprint)) {
        Write-Host "  Ajout du certificat aux éditeurs approuvés ($storeName, $scope)…"
        $store.Add($cert)
    }
    $store.Close()
}
$ok = 0; $ko = 0
foreach ($f in Get-ChildItem $root -Recurse -Filter '*.ps1' | Where-Object { $_.FullName -notmatch '\\secours\\' }) {
    $r = Set-AuthenticodeSignature -FilePath $f.FullName -Certificate $cert -HashAlgorithm SHA256
    if ($r.Status -eq 'Valid') { $ok++ } else { $ko++; Write-Host "  Échec : $($f.Name) ($($r.StatusMessage))" -ForegroundColor Yellow }
}
Write-Host ''
Write-Host "  $ok script(s) signé(s), $ko échec(s)." -ForegroundColor Green
Write-Host '  À refaire après chaque mise à jour d''Atelys (une mise à jour remplace les scripts).'

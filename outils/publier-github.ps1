# Atelys — publier le projet dans un dépôt GitHub PRIVÉ pour qu'il soit vérifié sur Windows à chaque modification.
#
#   powershell -ExecutionPolicy Bypass -File outils\publier-github.ps1
#
# Il faut : Git (winget install Git.Git) et GitHub CLI (winget install GitHub.cli), puis un compte GitHub gratuit.
# Le script ne publie jamais vos réglages (profil.json : mots de passe SMTP, clés d'API) ni vos rapports.
param([string]$Nom = 'atelys')
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
Set-Location $root
foreach ($c in 'git', 'gh') {
    if (-not (Get-Command $c -ErrorAction SilentlyContinue)) {
        $id = @{ git = 'Git.Git'; gh = 'GitHub.cli' }[$c]
        Write-Host "$c est introuvable. Installez-le : winget install $id, puis rouvrez cette fenêtre." -ForegroundColor Yellow
        return
    }
}
$ignore = @(
    '# Données et secrets : jamais publiés', 'config/profil.json', 'config/profil.json.bak', 'config/licence.txt',
    'rapports/', 'kit/', '*.map', '__pycache__/', 'lib/assets/licence-cle-privee.xml'
)
Set-Content -Path (Join-Path $root '.gitignore') -Value $ignore -Encoding UTF8
& gh auth status 2>$null
if ($LASTEXITCODE -ne 0) { Write-Host 'Connexion à GitHub (une seule fois)…' -ForegroundColor Cyan; & gh auth login --web }
if (-not (Test-Path (Join-Path $root '.git'))) {
    & git init -b main | Out-Null
    & git add -A
    & git commit -m 'Atelys : première version' | Out-Null
    & gh repo create $Nom --private --source . --push
}
else {
    & git add -A
    & git commit -m "Atelys : mise à jour $(Get-Date -Format 'yyyy-MM-dd HH:mm')" | Out-Null
    & git push
}
$url = (& gh repo view --json url -q .url)
Write-Host ''
Write-Host "Publié : $url" -ForegroundColor Green
Write-Host "Vérification en cours sur Windows : $url/actions (10 à 20 min). Le résumé et les rapports sont sur la page de l'exécution."
Start-Process "$url/actions"

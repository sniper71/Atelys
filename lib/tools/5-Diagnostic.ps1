# Boîte à outils — diagnostic avancé

Register-Tool -Id 'diag.code' -Category 'Système' -Name 'Expliquer un code d''erreur' `
    -Inputs @(@{ Name = 'Code'; Prompt = 'Code (écran bleu 0x…, Windows Update 0x8…, ou n° du Gestionnaire de périphériques)'; Default = '' }) `
    -Description 'Traduit en clair un code d''écran bleu, de Windows Update ou du Gestionnaire de périphériques, avec la piste de solution.' -Action {
    param($p)
    Stop-IfCancelled $p.Code 'Code manquant.'
    Get-ErrorExplanation ([string]$p.Code)
}

Register-Tool -Id 'diag.ecransbleus' -Category 'Système' -Name 'Écrans bleus expliqués' `
    -Description 'Les écrans bleus des 90 derniers jours avec leur date, leur code expliqué et le fichier de vidage.' -Action {
    param($p)
    $ev = @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; Id = 1001; ProviderName = 'Microsoft-Windows-WER-SystemErrorReporting'; StartTime = (Get-Date).AddDays(-90) } -ErrorAction SilentlyContinue)
    if (-not $ev.Count) { return 'Aucun écran bleu en 90 jours.' }
    foreach ($e in $ev) {
        $code = if ($e.Message -match '0x[0-9a-fA-F]{8}') { $Matches[0] } else { '?' }
        "$($e.TimeCreated.ToString('dd/MM/yyyy HH:mm')) — $(Get-ErrorExplanation $code)"
    }
    $dumps = @(Get-ChildItem (Join-Path $env:SystemRoot 'Minidump') -Filter '*.dmp' -ErrorAction SilentlyContinue)
    "$($dumps.Count) fichier(s) de vidage dans C:\Windows\Minidump (à analyser avec WinDbg ou BlueScreenView)."
}

Register-Tool -Id 'diag.banc' -Category 'Système' -Name 'Banc d''essai' `
    -Description 'Notes WinSAT du processeur, de la mémoire, du disque et du graphisme (2 à 5 min). À lancer avant et après une mise à niveau.' -Action {
    param($p)
    $s = Invoke-Benchmark
    foreach ($k in $s.Keys) { "$k : $($s[$k]) / 9,9" }
}

Register-Tool -Id 'secu.fuite' -Category 'Sécurité' -Name 'L''adresse e-mail du client a-t-elle fuité ?' `
    -Inputs @(@{ Name = 'Email'; Prompt = 'Adresse e-mail du client (avec son accord)'; Default = '' }) `
    -Description 'Recherche l''adresse dans les fuites de données connues (Have I Been Pwned). Sans clé d''API dans le profil, ouvre le site.' -Action {
    param($p)
    Stop-IfCancelled $p.Email 'Adresse manquante.'
    $key = [string]$script:Ctx.Config.Securite.HibpCle
    $mail = [uri]::EscapeDataString(([string]$p.Email).Trim())
    if (-not $key) {
        Start-Process "https://haveibeenpwned.com/account/$mail"
        return 'Résultat ouvert dans le navigateur (ajoutez une clé d''API HIBP dans profil.json pour l''avoir ici).'
    }
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    try {
        $r = Invoke-RestMethod -Uri "https://haveibeenpwned.com/api/v3/breachedaccount/$($mail)?truncateResponse=false" `
            -Headers @{ 'hibp-api-key' = $key; 'User-Agent' = 'Atelys' } -TimeoutSec 20
    }
    catch {
        if ($_.Exception.Response -and [int]$_.Exception.Response.StatusCode -eq 404) { return 'Bonne nouvelle : cette adresse n''apparaît dans aucune fuite connue.' }
        throw
    }
    foreach ($b in $r | Sort-Object BreachDate -Descending) { "$($b.BreachDate) — $($b.Title) : $(@($b.DataClasses) -join ', ')" }
    "Adresse présente dans $(@($r).Count) fuite(s) : changer les mots de passe concernés, en commençant par l''e-mail lui-même, et activer la double authentification."
}

Register-Tool -Id 'secu.motdepassefuite' -Category 'Sécurité' -Name 'Ce mot de passe a-t-il fuité ?' `
    -Inputs @(@{ Name = 'MotDePasse'; Prompt = 'Mot de passe à vérifier (tapé par le client ; il n''est jamais envoyé ni enregistré)'; Default = '' }) `
    -Description 'Vérifie anonymement si un mot de passe figure dans les fuites connues (seuls 5 caractères de son empreinte SHA-1 sont envoyés).' -Action {
    param($p)
    Stop-IfCancelled $p.MotDePasse 'Mot de passe manquant.'
    $sha = [System.Security.Cryptography.SHA1]::Create()
    $hash = -join ($sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes([string]$p.MotDePasse)) | ForEach-Object { $_.ToString('X2') })
    $prefix = $hash.Substring(0, 5); $suffix = $hash.Substring(5)
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $list = (Invoke-WebRequest "https://api.pwnedpasswords.com/range/$prefix" -UseBasicParsing -TimeoutSec 20).Content -split "`r?`n"
    $hit = $list | Where-Object { $_ -like "$($suffix):*" } | Select-Object -First 1
    if ($hit) { "Ce mot de passe apparaît $(($hit -split ':')[1]) fois dans des fuites : il faut le changer partout où il est utilisé." }
    else { 'Ce mot de passe n''apparaît dans aucune fuite connue.' }
}

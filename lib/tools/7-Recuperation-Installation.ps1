# Boîte à outils — récupération de fichiers et clé d'installation de Windows

Register-Tool -Id 'disk.photorec' -Category 'Disques et données' -Name 'Récupérer des fichiers supprimés (PhotoRec)' `
    -Confirm 'IMPORTANT : n''enregistrez JAMAIS les fichiers récupérés sur le disque qu''on récupère (utilisez un disque externe). Ouvrir PhotoRec ?' `
    -Description 'Ouvre PhotoRec (CGSecurity, libre) : retrouve photos, documents et vidéos supprimés ou sur un disque formaté. Pour un PC qui ne démarre plus : clé Atelys Secours.' -Action {
    param($p)
    $dir = Get-ToolArchive 'TestDisk'
    $exe = Get-ChildItem $dir -Recurse -Filter 'qphotorec_win.exe' | Select-Object -First 1
    if (-not $exe) { $exe = Get-ChildItem $dir -Recurse -Filter 'photorec_win.exe' | Select-Object -First 1 }
    if (-not $exe) { throw 'PhotoRec introuvable dans l''archive.' }
    Start-Process -FilePath $exe.FullName -WorkingDirectory $exe.DirectoryName
    'PhotoRec ouvert. 1) Choisir le disque  2) « Libre » pour les fichiers supprimés, « Entier » après formatage'
    '3) Choisir un dossier de destination sur un AUTRE disque  4) Rechercher.'
}

Register-Tool -Id 'disk.testdisk' -Category 'Disques et données' -Name 'Réparer une partition perdue (TestDisk)' `
    -Confirm 'TestDisk peut réécrire la table des partitions : à réserver aux techniciens à l''aise. Ouvrir TestDisk ?' `
    -Description 'Retrouve une partition effacée ou un disque devenu « RAW », et copie ses fichiers avec leurs noms d''origine.' -Action {
    param($p)
    $dir = Get-ToolArchive 'TestDisk'
    $exe = Get-ChildItem $dir -Recurse -Filter 'testdisk_win.exe' | Select-Object -First 1
    if (-not $exe) { throw 'TestDisk introuvable dans l''archive.' }
    Start-Process -FilePath $exe.FullName -WorkingDirectory $exe.DirectoryName
    'TestDisk ouvert. Créer > disque > Analyse > Recherche rapide. Touche P pour lister et copier les fichiers SANS rien écrire.'
}

function New-UnattendXml {
    param([string]$Account = 'Utilisateur', [bool]$PreventEncryption = $true)
    $acc = [System.Security.SecurityElement]::Escape($Account)
    $comp = 'processorArchitecture="amd64" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS" xmlns:wcm="http://schemas.microsoft.com/WMIConfig/2002/State"'
    $intl = @"
      <component name="Microsoft-Windows-International-Core" $comp>
        <InputLocale>040c:0000040c</InputLocale>
        <SystemLocale>fr-FR</SystemLocale>
        <UILanguage>fr-FR</UILanguage>
        <UserLocale>fr-FR</UserLocale>
      </component>
"@
    $specialize = ''
    if ($PreventEncryption) {
        $specialize = @"
  <settings pass="specialize">
    <component name="Microsoft-Windows-Deployment" $comp>
      <RunSynchronous>
        <RunSynchronousCommand wcm:action="add">
          <Order>1</Order>
          <Path>reg.exe add "HKLM\SYSTEM\CurrentControlSet\Control\BitLocker" /v PreventDeviceEncryption /t REG_DWORD /d 1 /f</Path>
        </RunSynchronousCommand>
      </RunSynchronous>
    </component>
  </settings>
"@
    }
    return @"
<?xml version="1.0" encoding="utf-8"?>
<!-- Généré par Atelys : langue française, compte local, pas de compte Microsoft obligatoire. Le choix du disque reste manuel. -->
<unattend xmlns="urn:schemas-microsoft-com:unattend">
  <settings pass="windowsPE">
    <component name="Microsoft-Windows-International-Core-WinPE" $comp>
      <SetupUILanguage><UILanguage>fr-FR</UILanguage></SetupUILanguage>
      <InputLocale>040c:0000040c</InputLocale>
      <SystemLocale>fr-FR</SystemLocale>
      <UILanguage>fr-FR</UILanguage>
      <UserLocale>fr-FR</UserLocale>
    </component>
  </settings>
$specialize
  <settings pass="oobeSystem">
$intl
    <component name="Microsoft-Windows-Shell-Setup" $comp>
      <TimeZone>Romance Standard Time</TimeZone>
      <OOBE>
        <HideEULAPage>true</HideEULAPage>
        <HideOEMRegistrationScreen>true</HideOEMRegistrationScreen>
        <HideOnlineAccountScreens>true</HideOnlineAccountScreens>
        <ProtectYourPC>3</ProtectYourPC>
      </OOBE>
      <UserAccounts>
        <LocalAccounts>
          <LocalAccount wcm:action="add">
            <Name>$acc</Name>
            <Group>Administrators</Group>
            <Password><Value></Value><PlainText>true</PlainText></Password>
          </LocalAccount>
        </LocalAccounts>
      </UserAccounts>
    </component>
  </settings>
</unattend>
"@
}

Register-Tool -Id 'win.cleinstallation' -Category 'Réparations Windows' -Name 'Préparer une clé d''installation de Windows' `
    -Inputs @(@{ Name = 'Lecteur'; Prompt = 'Lettre de la clé d''installation Windows déjà créée (outil Microsoft ou Rufus)'; Default = '' },
              @{ Name = 'Compte'; Prompt = 'Compte administrateur local créé à l''installation'; Default = 'Atelier' },
              @{ Name = 'Pilotes'; Prompt = 'Ajouter les pilotes de CE PC (pour le réinstaller) ?'; Default = 'oui'; Choices = @('oui', 'non') },
              @{ Name = 'Chiffrement'; Prompt = 'Empêcher le chiffrement automatique de l''appareil ?'; Default = 'oui'; Choices = @('oui', 'non') }) `
    -Description 'Ajoute à une clé d''installation Windows un fichier de réponse : français, compte local sans compte Microsoft, écrans de confidentialité passés, chiffrement automatique évité ; et les pilotes de ce PC.' -Action {
    param($p)
    Stop-IfCancelled $p.Lecteur 'Lecteur manquant.'
    $root = (([string]$p.Lecteur).TrimEnd(':', '\')) + ':\'
    if (-not (Test-Path (Join-Path $root 'setup.exe')) -or -not (Test-Path (Join-Path $root 'sources'))) {
        throw "$root n'est pas une clé d'installation de Windows (setup.exe et sources\ absents)."
    }
    $xml = New-UnattendXml -Account ([string]$p.Compte) -PreventEncryption ($p.Chiffrement -ne 'non')
    [System.IO.File]::WriteAllText((Join-Path $root 'autounattend.xml'), $xml, (New-Object System.Text.UTF8Encoding $false))
    "Fichier de réponse écrit : $($root)autounattend.xml"
    if ($p.Pilotes -eq 'oui') {
        $drv = Join-Path $root '$WinPEDriver$'
        New-Item -ItemType Directory -Force -Path $drv | Out-Null
        $n = @(Export-WindowsDriver -Online -Destination $drv).Count
        "$n pilote(s) de ce PC copiés dans `$WinPEDriver`$ : ils seront installés automatiquement."
    }
    'Attention : cette clé s''applique à tout PC démarré dessus. Le choix du disque reste manuel (rien n''est effacé sans votre confirmation).'
}

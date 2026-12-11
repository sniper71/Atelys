; Installeur Windows d'Atelys (Inno Setup 6) — compilé par .github/workflows/construire.yml
#define Version Trim(FileRead(FileOpen(AddBackslash(SourcePath) + "..\VERSION")))

[Setup]
AppName=Atelys
AppVersion={#Version}
AppPublisher=À compléter
AppPublisherURL=https://exemple.fr
DefaultDirName={autopf}\Atelys
DefaultGroupName=Atelys
OutputDir=..\dist
OutputBaseFilename=Atelys-Installation-{#Version}
Compression=lzma2
SolidCompression=yes
PrivilegesRequired=admin
ArchitecturesInstallIn64BitMode=x64compatible
WizardStyle=modern
UninstallDisplayName=Atelys {#Version}

[Languages]
Name: "fr"; MessagesFile: "compiler:Languages\French.isl"

[Files]
Source: "..\Atelys.ps1"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\*.cmd"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\VERSION"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\README.md"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\lib\*"; DestDir: "{app}\lib"; Flags: recursesubdirs ignoreversion
Source: "..\config\defaut.json"; DestDir: "{app}\config"; Flags: ignoreversion
Source: "..\config\codes-erreur.json"; DestDir: "{app}\config"; Flags: ignoreversion
Source: "..\config\symptomes.json"; DestDir: "{app}\config"; Flags: ignoreversion
Source: "..\config\correctifs.json"; DestDir: "{app}\config"; Flags: ignoreversion
Source: "..\lang\*"; DestDir: "{app}\lang"; Flags: ignoreversion
Source: "..\config\profils\*"; DestDir: "{app}\config\profils"; Flags: onlyifdoesntexist recursesubdirs
; Les réglages de l'atelier ne sont jamais écrasés par une mise à jour
Source: "..\config\profil.json"; DestDir: "{app}\config"; Flags: onlyifdoesntexist uninsneveruninstall

[Dirs]
Name: "{app}\rapports"; Flags: uninsneveruninstall
Name: "{app}\tools"

[Icons]
Name: "{group}\Atelys"; Filename: "{app}\Atelys.cmd"; WorkingDir: "{app}"
Name: "{group}\Tableau de bord de l'atelier"; Filename: "{app}\Tableau-de-bord.cmd"; WorkingDir: "{app}"
Name: "{group}\Préparer la clé hors ligne"; Filename: "{app}\Preparer-Cle.cmd"; WorkingDir: "{app}"
Name: "{autodesktop}\Atelys"; Filename: "{app}\Atelys.cmd"; WorkingDir: "{app}"

[Run]
Filename: "{app}\Atelys.cmd"; Description: "Lancer Atelys"; Flags: postinstall shellexec skipifsilent

# Tests Pester 5 — à lancer sur Windows :  Invoke-Pester .\tests -Output Detailed
# Les tests « Integration » exécutent une vraie révision en SIMULATION (rien n'est modifié).

BeforeAll {
    $Root = Split-Path $PSScriptRoot -Parent
    . (Join-Path $Root 'lib\Core.ps1')
    . (Join-Path $Root 'lib\Report.ps1')
    . (Join-Path $Root 'lib\Console.ps1')
    . (Join-Path $Root 'lib\Extras.ps1')
    . (Join-Path $Root 'lib\Toolbox.ps1')
    . (Join-Path $Root 'lib\Portable.ps1')
    . (Join-Path $Root 'lib\Atelier.ps1')
    . (Join-Path $Root 'lib\Langue.ps1')
    . (Join-Path $Root 'lib\Licence.ps1')
    . (Join-Path $Root 'lib\Correctifs.ps1')
    Initialize-Atelys -Root $Root
    foreach ($f in Get-StageFiles) { . $f }
    foreach ($f in Get-ToolFiles) { . $f }
    $script:Ctx.ConsoleOutput = $false
}

Describe 'Syntaxe' {
    It '<_> se lit sans erreur' -ForEach @(
        Get-ChildItem (Split-Path $PSScriptRoot -Parent) -Recurse -Filter *.ps1 | ForEach-Object FullName
    ) {
        $tokens = $null; $errors = $null
        [System.Management.Automation.Language.Parser]::ParseFile($_, [ref]$tokens, [ref]$errors) | Out-Null
        $errors | Should -BeNullOrEmpty
    }
}

Describe 'Catalogue des tâches' {
    It 'a des identifiants uniques' {
        $ids = Get-AtelysTasks | ForEach-Object Id
        ($ids | Sort-Object -Unique).Count | Should -Be $ids.Count
    }
    It 'décrit chaque tâche' {
        Get-AtelysTasks | Where-Object { -not $_.Description } | Should -BeNullOrEmpty
    }
    It 'ne met que des tâches en lecture seule dans l''Audit' {
        Get-AtelysTasks -Preset Audit | Where-Object { -not $_.ReadOnly } | Should -BeNullOrEmpty
    }
    It 'propose les trois modes' {
        foreach ($p in 'Rapide', 'Complet', 'Audit', 'Revente', 'MiseEnService') { (Get-AtelysTasks -Preset $p).Count | Should -BeGreaterThan 3 }
    }
    It 'garde l''ordre des étapes' {
        $stages = Get-AtelysTasks -Preset Complet | ForEach-Object Stage
        ($stages -join ',') | Should -Be (($stages | Sort-Object) -join ',')
    }
}

Describe 'Outils du moteur' {
    BeforeEach {
        $script:Ctx.DryRun = $false
        $script:Ctx.Results.Clear(); $script:Ctx.Findings.Clear(); $script:Ctx.Requeue.Clear()
        $script:Ctx.RebootNow = $false; $script:Ctx.RebootPending = $false; $script:Ctx.NoReboot = $true
        $script:Ctx.LogFile = ''; $script:Ctx.ProgressFile = ''
    }
    It 'formate les tailles' {
        Format-Size 0 | Should -Be '0 o'
        Format-Size 1536 | Should -Match '^1[,.]5 Ko$'
    }
    It 'ne supprime rien en simulation' {
        $d = Join-Path $TestDrive 'sim'; New-Item -ItemType Directory $d | Out-Null
        Set-Content (Join-Path $d 'a.tmp') ('x' * 100)
        $script:Ctx.DryRun = $true
        (Clear-Folder -Path $d) | Should -BeGreaterThan 0
        Test-Path (Join-Path $d 'a.tmp') | Should -BeTrue
    }
    It 'respecte l''âge minimum des fichiers' {
        $d = Join-Path $TestDrive 'age'; New-Item -ItemType Directory $d | Out-Null
        $old = Join-Path $d 'vieux.tmp'; $new = Join-Path $d 'recent.tmp'
        Set-Content $old 'x'; Set-Content $new 'y'
        (Get-Item $old).LastWriteTime = (Get-Date).AddDays(-5)
        Clear-Folder -Path $d -OlderThanDays 1 | Out-Null
        Test-Path $old | Should -BeFalse
        Test-Path $new | Should -BeTrue
    }
    It 'ne suit pas les jonctions pendant le nettoyage' {
        $d = Join-Path $TestDrive 'jonction'; $target = Join-Path $TestDrive 'precieux'
        New-Item -ItemType Directory $d, $target | Out-Null
        Set-Content (Join-Path $target 'important.docx') 'ne pas supprimer'
        cmd.exe /c mklink /J "$d\lien" "$target" | Out-Null
        Clear-Folder -Path $d | Out-Null
        Test-Path (Join-Path $target 'important.docx') | Should -BeTrue
    }
    It 'n''écrit pas dans le registre en simulation' {
        $script:Ctx.DryRun = $true
        Set-RegValue -Path 'HKCU:\Software\AtelysTestPester' -Name 'X' -Value 1
        Test-Path 'HKCU:\Software\AtelysTestPester' | Should -BeFalse
    }
    It 'classe les résultats des tâches' {
        $tasks = @(
            [pscustomobject]@{ Id = 't.ok'; Stage = 0; StageName = 'Test'; Name = 'ok'; ReadOnly = $true; Action = { 'fini' } }
            [pscustomobject]@{ Id = 't.err'; Stage = 0; StageName = 'Test'; Name = 'err'; ReadOnly = $true; Action = { throw 'boum' } }
            [pscustomobject]@{ Id = 't.skip'; Stage = 0; StageName = 'Test'; Name = 'skip'; ReadOnly = $true; Action = { Skip-Task 'pas ici' } }
            [pscustomobject]@{ Id = 't.warn'; Stage = 0; StageName = 'Test'; Name = 'warn'; ReadOnly = $true; Action = { Write-Log 'attention' -Level Warn } }
        )
        Invoke-AtelysTasks -TaskList $tasks | Should -Be 'done'
        ($script:Ctx.Results | ForEach-Object Status) -join ',' | Should -Be 'OK,Erreur,Ignoré,Avertissement'
        $script:Ctx.Results[0].Summary | Should -Be 'fini'
    }
    It 'reporte le redémarrage quand il est interdit' {
        $t = [pscustomobject]@{ Id = 't.rb'; Stage = 0; StageName = 'Test'; Name = 'rb'; ReadOnly = $true; Action = { $script:Ctx.RebootNow = $true } }
        $u = [pscustomobject]@{ Id = 't.after'; Stage = 0; StageName = 'Test'; Name = 'après'; ReadOnly = $true; Action = { 'ok' } }
        Invoke-AtelysTasks -TaskList @($t, $u) | Should -Be 'done'
        $script:Ctx.RebootPending | Should -BeTrue
        $script:Ctx.Results.Count | Should -Be 2
    }
    It 'produit un rapport HTML et JSON' {
        $script:Ctx.ReportDir = Join-Path $TestDrive 'rapport'; New-Item -ItemType Directory $script:Ctx.ReportDir | Out-Null
        Add-Finding -Severity Critique -Title 'Test <critique>' -Detail 'détail' -Advice 'conseil'
        Set-Metric 'Espace libre sur le disque système' 'Avant' 1GB
        $script:Ctx.Client = 'Mme Test'
        $html = New-AtelysReport -Technician 'Pester' -Mode 'Test'
        $txt = Get-Content $html -Raw -Encoding UTF8
        $txt | Should -Match 'Test &lt;critique&gt;'
        $txt | Should -Match 'Client : Mme Test'
        { Get-Content (Join-Path $script:Ctx.ReportDir 'rapport.json') -Raw | ConvertFrom-Json } | Should -Not -Throw
    }
}

Describe 'Réglages et profils de client' {
    AfterAll { Initialize-Atelys -Root (Split-Path $PSScriptRoot -Parent) }
    It 'fusionne les réglages en couches' {
        $base = '{"A":{"x":1,"y":2},"L":[1,2]}' | ConvertFrom-Json
        Merge-Config $base ('{"A":{"y":3},"B":4,"L":[9]}' | ConvertFrom-Json)
        $base.A.x | Should -Be 1
        $base.A.y | Should -Be 3
        $base.B | Should -Be 4
        @($base.L) -join ',' | Should -Be '9'
    }
    It 'charge chaque profil livré' -ForEach @(Get-ChildItem (Join-Path (Split-Path $PSScriptRoot -Parent) 'config\profils') -Filter *.json | ForEach-Object BaseName) {
        Initialize-Atelys -Root (Split-Path $PSScriptRoot -Parent) -ProfilePath $_
        $script:Ctx.ProfileName | Should -Be $_
        $edits = Get-ProfileTaskEdits $_
        foreach ($id in @($edits.Ajouter) + @($edits.Retirer)) { @(Get-AtelysTasks -Ids $id).Count | Should -Be 1 -Because "$id doit exister" }
        if ($edits.Pack) { $script:Ctx.Config.Packs.PSObject.Properties[$edits.Pack] | Should -Not -BeNullOrEmpty }
    }
    It 'applique les ajouts et retraits du profil Senior' {
        $ids = Edit-TaskListForProfile -TaskList (Get-AtelysTasks -Preset Complet) -Profile 'Senior' | ForEach-Object Id
        $ids | Should -Contain 'opt.stockage'
        $ids | Should -Not -Contain 'debloat.widgets'
    }
}

Describe 'Documents produits' {
    BeforeEach {
        $script:Ctx.DryRun = $false
        $script:Ctx.Findings.Clear(); $script:Ctx.Results.Clear()
        $script:Ctx.ReportDir = Join-Path $TestDrive ('r' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $script:Ctx.ReportDir | Out-Null
        $script:Ctx.Mode = 'Rapide'; $script:Ctx.Client = 'M. Dupont'
    }
    It 'propose un devis à partir des constats' {
        Add-Finding -Severity Attention -Title 'Batterie à 48 % de sa capacité d''origine.'
        $q = New-Quote
        Get-Content $q -Raw -Encoding UTF8 | Should -Match 'Remplacement de la batterie'
    }
    It 'rédige un compte rendu simple pour le client' {
        Add-Finding -Severity Critique -Title 'Disque en mauvaise santé : TEST.'
        $p = New-ClientReport
        $t = Get-Content $p -Raw -Encoding UTF8
        $t | Should -Match 'besoin d.une attention'
        $t | Should -Match 'M\. Dupont'
    }
    It 'ne montre jamais au client les conseils destinés au technicien' {
        Add-Finding -Severity Attention -Title 'AnyDesk présent' -Advice 'Demandez au client s''il l''a installé' -PourClient 'Un logiciel de contrôle à distance est installé.'
        Add-Finding -Severity Attention -Title 'Référentiel WMI incohérent.' -Advice 'winmgmt /salvagerepository'
        $t = Get-Content (New-ClientReport) -Raw -Encoding UTF8
        $t | Should -Match 'logiciel de contrôle à distance'
        $t | Should -Not -Match 'Demandez au client'
        $t | Should -Not -Match 'WMI'
        $t | Should -Match '1 autre\(s\) point'
    }
    It 'affiche l''état de santé et ce qui a été fait' {
        $script:Ctx.Snapshot = [ordered]@{ 'Santé batterie (%)' = 55; 'Écrans bleus (30 j)' = 0 }
        $script:Ctx.Inventory['Windows'] = 'Microsoft Windows 11 Famille 24H2 (build 26100.1)'
        [void]$script:Ctx.Results.Add([pscustomobject]@{ Id = 'clean.temp'; Status = 'OK' })
        $script:Ctx.BytesFreed = 3GB
        $t = Get-Content (New-ClientReport) -Raw -Encoding UTF8
        $t | Should -Match 'Batterie'
        $t | Should -Match 'À remplacer'
        $t | Should -Match 'Windows 11 24H2'
        $t | Should -Match 'Fichiers temporaires et caches inutiles supprimés'
        $t | Should -Match 'Aucun plantage'
    }
    It 'compare avec la révision précédente du même PC' {
        $script:Ctx.SessionId = 'S1'; $script:Ctx.Snapshot = [ordered]@{ 'Santé batterie (%)' = 80 }
        Save-History
        $script:Ctx.SessionId = 'S2'; $script:Ctx.Snapshot = [ordered]@{ 'Santé batterie (%)' = 70 }
        (Get-PreviousSnapshot).Session | Should -Be 'S1'
        $html = New-AtelysReport -Technician 'Pester' -Mode 'Rapide'
        Get-Content $html -Raw -Encoding UTF8 | Should -Match 'Évolution depuis'
    }
    It 'construit le tableau de bord de l''atelier' {
        New-AtelysReport -Technician 'Pester' -Mode 'Rapide' | Out-Null
        $d = New-Dashboard -ReportRoot (Split-Path $script:Ctx.ReportDir -Parent)
        Get-Content $d -Raw -Encoding UTF8 | Should -Match 'M\. Dupont'
    }
}

Describe 'Boîte à outils' {
    It 'a des identifiants uniques et des catégories connues' {
        $ids = Get-Tools | ForEach-Object Id
        ($ids | Sort-Object -Unique).Count | Should -Be $ids.Count
        Get-Tools | Where-Object { $script:ToolCategories -notcontains $_.Category } | Should -BeNullOrEmpty
        Get-Tools | Where-Object { -not $_.Description } | Should -BeNullOrEmpty
    }
    It 'transmet les paramètres sans les abîmer' {
        $p = @{ Nom = 'Café « test » & co'; Port = '443' }
        $back = ConvertFrom-ToolArgument (ConvertTo-ToolArgument $p)
        $back.Nom | Should -Be $p.Nom
        $back.Port | Should -Be '443'
    }
    It 'exécute sans erreur l''outil en lecture seule <_>' -ForEach @('sys.fiche', 'sys.peripheriques', 'net.connexions', 'disk.smart', 'acc.liste', 'acc.licence', 'secu.distance', 'ate.historique') {
        $tool = Get-Tools -Id $_ | Select-Object -First 1
        { & $tool.Action @{} | Out-Null } | Should -Not -Throw
    }
}

Describe 'Diagnostic et gestion' {
    BeforeEach {
        $script:Ctx.DryRun = $false
        $script:Ctx.Findings.Clear(); $script:Ctx.Results.Clear()
        $script:Ctx.ReportRoot = Join-Path $TestDrive ('root' + [guid]::NewGuid().ToString('N'))
        $script:Ctx.SessionId = 'PC_test'
        $script:Ctx.ReportDir = Join-Path $script:Ctx.ReportRoot 'PC_test'
        New-Item -ItemType Directory -Force -Path $script:Ctx.ReportDir | Out-Null
        $script:Ctx.Mode = 'Rapide'; $script:Ctx.Client = 'Mme Test'
    }
    It 'explique les codes d''erreur' {
        Get-ErrorExplanation '0x7B' | Should -Match 'INACCESSIBLE_BOOT_DEVICE'
        Get-ErrorExplanation '0x80070005' | Should -Match 'Accès refusé'
        Get-ErrorExplanation '43' | Should -Match 'Gestionnaire de périphériques'
    }
    It 'produit un fichier de réponse Windows valide' {
        { [xml](New-UnattendXml -Account 'Atelier & Co') } | Should -Not -Throw
        ([xml](New-UnattendXml -Account 'Atelier')).unattend.settings.Count | Should -BeGreaterThan 1
    }
    It 'numérote les factures sans trou à partir du devis' {
        $script:Ctx.Config.Entreprise.RaisonSociale = 'Atelier Test'
        $script:Ctx.Config.Entreprise.SIRET = '12345678900011'
        Add-Finding -Severity Attention -Title 'Batterie à 50 % de sa capacité d''origine.'
        New-Quote | Out-Null
        New-AtelysReport -Technician 'Pester' -Mode 'Rapide' | Out-Null
        $tool = Get-Tools -Id 'ges.facture'
        Mock Start-Process { }
        & $tool[0].Action @{ Dossier = 'PC_test'; Paiement = 'carte'; Libelle = ''; Prix = '' } | Out-Null
        & $tool[0].Action @{ Dossier = 'PC_test'; Paiement = 'carte'; Libelle = ''; Prix = '' } | Out-Null
        $year = (Get-Date).Year
        Test-Path (Join-Path $script:Ctx.ReportRoot "factures\F-$year-0001.html") | Should -BeTrue
        Test-Path (Join-Path $script:Ctx.ReportRoot "factures\F-$year-0002.html") | Should -BeTrue
        @(Get-Content (Join-Path $script:Ctx.ReportRoot 'factures\journal-ventes.csv')).Count | Should -Be 3
    }
    It 'ajoute la check-list au dernier rapport' {
        New-AtelysReport -Technician 'Pester' -Mode 'Rapide' | Out-Null
        $rep = Save-Checklist -Done @('Données vérifiées') -NotDone @('Imprimante testée') -Comment 'RAS'
        Get-Content $rep -Raw -Encoding UTF8 | Should -Match 'Check-list de fin d''intervention'
    }
    It 'signale les échéances dans le tableau de bord' {
        $script:Ctx.Snapshot = [ordered]@{ 'Santé batterie (%)' = 60 }
        New-AtelysReport -Technician 'Pester' -Mode 'Rapide' | Out-Null
        $d = New-Dashboard -ReportRoot $script:Ctx.ReportRoot
        Get-Content $d -Raw -Encoding UTF8 | Should -Match 'Batterie à 60'
    }
}

Describe 'Dossiers, symptômes, langue et licence' {
    BeforeEach {
        $script:Ctx.ReportRoot = Join-Path $TestDrive ('root' + [guid]::NewGuid().ToString('N'))
        $script:Ctx.ReportDir = Join-Path $script:Ctx.ReportRoot 'PC_test'
        New-Item -ItemType Directory -Force -Path $script:Ctx.ReportDir | Out-Null
        $script:Ctx.Findings.Clear(); $script:Ctx.Results.Clear()
        $script:Ctx.Config.Langue = 'fr'
        Mock Start-Process { }
    }
    It 'ouvre un dossier de prise en charge et son étiquette' {
        $t = Get-Tools -Id 'ate.priseencharge'
        & $t[0].Action @{ Client = 'Mme Martin'; Telephone = '06 12 34 56 78'; Materiel = 'HP 15'; Chrono = 'oui' } | Out-Null
        $d = Get-Dossier 'Martin'
        $d.Client | Should -Be 'Mme Martin'
        Test-DossierChronoRunning $d | Should -BeTrue
        $html = Get-ChildItem (Join-Path $script:Ctx.ReportRoot 'prises-en-charge') -Filter 'etiquette-*.html'
        Get-Content $html.FullName -Raw -Encoding UTF8 | Should -Match 'data-qr='
    }
    It 'compte le temps passé et le facture au taux horaire' {
        $d = [pscustomobject]@{ Numero = 'PEC-20260101-120000'; Date = '2026-01-01T12:00:00'; Client = 'M. Temps'; Telephone = ''; Email = ''
            Materiel = 'PC'; Statut = 'Reçu'; Chrono = @([pscustomobject]@{ Debut = '2026-01-01T12:00:00'; Fin = '2026-01-01T12:50:00' }); Historique = @() }
        [void](Save-Dossier $d)
        Get-DossierMinutes (Get-Dossier 'PEC-20260101-120000') | Should -Be 50
        $script:Ctx.Config.Devis.TauxHoraire = 60
        $script:Ctx.Config.Entreprise.RaisonSociale = 'Atelier Test'; $script:Ctx.Config.Entreprise.SIRET = '1'
        $t = Get-Tools -Id 'ges.facture'
        & $t[0].Action @{ Dossier = 'aucun'; Paiement = 'carte'; Libelle = ''; Prix = ''; PriseEnCharge = 'M. Temps' } | Out-Null
        $f = Get-ChildItem (Join-Path $script:Ctx.ReportRoot 'factures') -Filter 'F-*.html' | Select-Object -First 1
        Get-Content $f.FullName -Raw -Encoding UTF8 | Should -Match '1 h 00'
    }
    It 'met les numéros au format international' {
        ConvertTo-InternationalNumber '06 12 34 56 78' | Should -Be '33612345678'
        ConvertTo-InternationalNumber '+32 470 12 34 56' | Should -Be '32470123456'
    }
    It 'n''utilise que des tâches et outils existants dans les symptômes' {
        foreach ($s in Get-Symptoms) {
            foreach ($id in $s.Taches) { (Get-AtelysTasks -Ids $id).Count | Should -Be 1 -Because "$($s.Nom) : $id" }
            foreach ($id in $s.Outils) { (Get-Tools -Id $id).Count | Should -Be 1 -Because "$($s.Nom) : $id" }
        }
    }
    It 'traduit en anglais, y compris les phrases avec des chiffres' {
        $script:Ctx.Config.Langue = 'en'
        L 'Usé à 72 %' | Should -Be '72 % worn'
        L 'Votre ordinateur est en bonne santé' | Should -Be 'Your computer is in good health'
        L 'Texte absent du dictionnaire' | Should -Be 'Texte absent du dictionnaire'
        $script:Ctx.Config.Langue = 'fr'
        L 'Usé à 72 %' | Should -Be 'Usé à 72 %'
    }
    It 'produit un compte rendu client en anglais avec le QR d''avis' {
        $script:Ctx.Config.Langue = 'en'
        $script:Ctx.Config.Atelier | Add-Member LienAvis 'https://g.page/r/test/review' -Force
        $t = Get-Content (New-ClientReport) -Raw -Encoding UTF8
        $t | Should -Match 'Service report'
        $t | Should -Match 'data-qr="https://g.page/r/test/review"'
        $t | Should -Match 'AtelysQR'
        $script:Ctx.Config.Langue = 'fr'
    }
    It 'traduit le XAML sans le casser' {
        . (Join-Path (Split-Path $PSScriptRoot -Parent) 'lib\Gui.ps1')
        $script:Ctx.Config.Langue = 'en'
        $x = Convert-XamlLanguage $script:GuiXaml
        { [xml]$x } | Should -Not -Throw
        $x | Should -Match 'Customer report'
        $script:Ctx.Config.Langue = 'fr'
    }
    It 'reste en usage libre sans clé publique, et refuse une clé fausse' {
        (Get-AtelysLicence).Mode | Should -BeIn @('Libre', 'Évaluation', 'Valide', 'Expirée')
        Test-LicenceKey 'abc.def' | Should -BeNullOrEmpty
    }
}

Describe 'Corrections proposées' {
    BeforeEach {
        $script:Ctx.Findings.Clear(); $script:Ctx.Results.Clear()
        $script:Ctx.ReportRoot = Join-Path $TestDrive ('root' + [guid]::NewGuid().ToString('N'))
        $script:Ctx.ReportDir = Join-Path $script:Ctx.ReportRoot 'PC_test'
        New-Item -ItemType Directory -Force -Path $script:Ctx.ReportDir | Out-Null
    }
    It 'n''utilise que des tâches et outils existants' {
        foreach ($fx in Get-FixCatalogue) {
            foreach ($a in @($fx.Actions) | ForEach-Object { ConvertFrom-FixAction $_ }) {
                if ($a.Type -eq 'tache') { @(Get-AtelysTasks -Ids $a.Id).Count | Should -Be 1 -Because "$($fx.Id) : $($a.Id)" }
                else { @(Get-Tools -Id $a.Id).Count | Should -Be 1 -Because "$($fx.Id) : $($a.Id)" }
            }
        }
    }
    It 'lit les paramètres d''une action' {
        $a = ConvertFrom-FixAction 'outil:net.dns?Choix=cloudflare'
        $a.Type | Should -Be 'outil'; $a.Id | Should -Be 'net.dns'; $a.Params['Choix'] | Should -Be 'cloudflare'
    }
    It 'propose les bonnes corrections et les classe' {
        Add-Finding -Severity Attention -Title 'Pare-feu désactivé (profil Public).'
        Add-Finding -Severity Attention -Title 'Un proxy système (WinHTTP) est configuré.'
        Add-Finding -Severity Attention -Title 'Batterie à 55 % de sa capacité d''origine.'
        Add-Finding -Severity Attention -Title 'Aucune sauvegarde automatique des documents.'
        $p = @(Get-FixProposals)
        ($p | Where-Object Id -eq 'fix.protections').Genre | Should -Be 'Sur'
        ($p | Where-Object Id -eq 'fix.proxy').Genre | Should -Be 'Sur'
        ($p | Where-Object Id -eq 'conseil.batterie').Genre | Should -Be 'Conseil'
        ($p | Where-Object Id -eq 'fix.sauvegarde').Genre | Should -Be 'Manuel'
    }
    It 'enregistre les propositions et les met dans le rapport' {
        Add-Finding -Severity Attention -Title 'Le PC est en mode « Économie d''énergie ».'
        @(Save-FixProposals).Count | Should -Be 1
        @(Read-FixProposals $script:Ctx.ReportDir)[0].Id | Should -Be 'fix.alimentation'
        Get-Content (New-AtelysReport -Technician 'Pester' -Mode 'Rapide') -Raw -Encoding UTF8 | Should -Match '-Corriger fix.alimentation'
    }
    It 'prépare un plan sans doublon' {
        $plan = Get-FixPlan -Ids @('fix.sfc', 'fix.windowsupdate', 'fix.proxy', 'fix.proxy')
        @($plan.Tasks | ForEach-Object Id) | Should -Contain 'repair.sfc'
        @($plan.Tools).Count | Should -Be 1
    }
}

Describe 'Performances' {
    BeforeEach {
        $script:Ctx.Findings.Clear(); $script:Ctx.Results.Clear(); $script:Ctx.Metrics.Clear()
        $script:Ctx.ReportRoot = Join-Path $TestDrive ('root' + [guid]::NewGuid().ToString('N'))
        $script:Ctx.ReportDir = Join-Path $script:Ctx.ReportRoot 'PC_test'
        New-Item -ItemType Directory -Force -Path $script:Ctx.ReportDir | Out-Null
        $script:Ctx.Config.Langue = 'fr'; $script:Ctx.DryRun = $false
    }
    It 'garde les bancs d''essai dans l''historique du PC' {
        Save-Benchmark -Scores ([ordered]@{ 'Score disque' = 5.9 }) -Label 'avant réparation'
        @(Get-Content (Get-BenchPath) -Raw | ConvertFrom-Json)[0].Scores.'Score disque' | Should -Be 5.9
    }
    It 'montre le gain dans le compte rendu client' {
        foreach ($k in 'Score processeur', 'Score mémoire', 'Score disque', 'Score graphique') { Set-Metric $k 'Avant' 5.8 }
        $script:Ctx.Snapshot = [ordered]@{ 'Score processeur' = 7.2; 'Score mémoire' = 7.4; 'Score disque' = 8.2; 'Score graphique' = 5.9 }
        $t = Get-Content (New-ClientReport) -Raw -Encoding UTF8
        $t | Should -Match 'Performances de votre ordinateur'
        $t | Should -Match 'Disque : 41 % plus rapide'
    }
    It 'montre les temps ressentis quand ils s''améliorent nettement' {
        Set-Metric 'Ouverture du navigateur (s)' 'Avant' 4.2; Set-Metric 'Ouverture du navigateur (s)' 'Après' 1.8
        Set-Metric 'Accès aux fichiers (s)' 'Avant' 1.0; Set-Metric 'Accès aux fichiers (s)' 'Après' 0.97
        $t = Get-Content (New-ClientReport) -Raw -Encoding UTF8
        $t | Should -Match '2,3 fois plus rapide'
        $t | Should -Not -Match 'Accès aux fichiers'
    }
    It 'mesure le ressenti sans erreur' -Tag 'Integration' {
        $r = Measure-Responsiveness
        $r['Lancement d''un programme (s)'] | Should -BeGreaterThan 0
        $r['Accès aux fichiers (s)'] | Should -BeGreaterThan 0
    }
}

Describe 'Atelier 2.6' {
    BeforeEach {
        $script:Ctx.Findings.Clear(); $script:Ctx.Results.Clear(); $script:Ctx.Metrics.Clear()
        $script:Ctx.ReportRoot = Join-Path $TestDrive ('root' + [guid]::NewGuid().ToString('N'))
        $script:Ctx.ReportDir = Join-Path $script:Ctx.ReportRoot 'PC_test'
        New-Item -ItemType Directory -Force -Path $script:Ctx.ReportDir | Out-Null
        $script:Ctx.DryRun = $false; $script:Ctx.FixIds = @(); $script:Ctx.Config.Langue = 'fr'
    }
    It 'retrouve le dossier rattaché à ce PC et le passe en cours' {
        $d = [pscustomobject]@{ Numero = 'PEC-20260301-100000'; Date = '2026-03-01T10:00:00'; Client = 'M. Lien'; Telephone = ''; Email = ''
            Materiel = ''; Statut = 'Reçu'; Chrono = @(); Historique = @() }
        [void](Save-Dossier $d)
        Find-DossierForPc | Should -BeNullOrEmpty
        Connect-DossierToPc (Get-Dossier 'M. Lien')
        $f = Find-DossierForPc
        $f.Client | Should -Be 'M. Lien'
        $f.Statut | Should -Be 'En cours'
        @($f.Rapports) | Should -Contain 'PC_test'
    }
    It 'vérifie les corrections et tient la mémoire de l''atelier' {
        $script:Ctx.FixIds = @('fix.proxy', 'fix.alimentation')
        Add-Finding -Severity Attention -Title 'Un proxy système (WinHTTP) est configuré.'
        Save-FixOutcomes
        $m = Get-FixMemory
        $m.'fix.proxy'.Reussites | Should -Be 0
        $m.'fix.alimentation'.Reussites | Should -Be 1
        Get-FixMemoryText 'fix.alimentation' | Should -Match '1 fois sur 1'
        @($script:Ctx.Findings | Where-Object Title -like 'Correction sans effet*').Count | Should -Be 1
    }
    It 'relance les contrôles après les corrections' {
        $plan = Get-FixPlan -Ids @('fix.espace')
        @($plan.Controls | ForEach-Object Id) | Should -Contain 'prep.disques'
        @($plan.Tasks | ForEach-Object Id) | Should -Not -Contain 'prep.disques'
    }
    It 'prépare les relances d''avis et de révision' {
        $script:Ctx.Config.Atelier | Add-Member LienAvis 'https://exemple/avis' -Force
        $back = (Get-Date).AddDays(-5).ToString('s'); $old = (Get-Date).AddDays(-370).ToString('s')
        foreach ($x in @(@('PEC-1', 'Avis A', $back), @('PEC-2', 'Revision B', $old))) {
            [void](Save-Dossier ([pscustomobject]@{ Numero = $x[0]; Date = $x[2]; Client = $x[1]; Telephone = '0601020304'; Email = ''; Materiel = 'PC'
                Statut = 'Rendu'; Chrono = @(); Historique = @([pscustomobject]@{ Date = $x[2]; Statut = 'Rendu' }) }))
        }
        $f = @(Get-FollowUps)
        ($f | Where-Object Type -eq 'Avis').Client | Should -Be 'Avis A'
        ($f | Where-Object Type -eq 'Revision').Client | Should -Be 'Revision B'
    }
    It 'produit la page de statistiques' {
        $f = New-WorkshopStats
        Get-Content $f -Raw -Encoding UTF8 | Should -Match 'Statistiques de l.atelier'
    }
    It 'publie l''avancement pour la vue de l''atelier' {
        $dir = Join-Path $TestDrive 'partage'
        $script:Ctx.Config.Atelier | Add-Member DossierPartage $dir -Force
        $script:LiveState = $null
        Publish-LiveStatus @{ t = 'task'; name = 'Inventaire du PC'; stage = 'Préparation'; index = 1; total = 10 }
        Publish-LiveStatus @{ t = 'done'; report = 'x' }
        (@(Get-LiveStatuses)[0]).Etat | Should -Be 'Terminé'
        $script:Ctx.Config.Atelier.DossierPartage = ''
    }
    It 'anonymise le rapport avant l''envoi à l''IA' {
        $script:Ctx.Client = 'Martine Dupuis'
        $t = ConvertTo-AnonymousText "Client Martine Dupuis, PC $env:COMPUTERNAME, mail m.d@orange.fr"
        $t | Should -Not -Match 'Dupuis'
        $t | Should -Not -Match 'orange\.fr'
        $script:Ctx.Client = ''
    }
}

Describe 'Interface graphique' {
    It 'se charge sans erreur WPF (styles, ressources, contrôles)' {
        . (Join-Path (Split-Path $PSScriptRoot -Parent) 'lib\Gui.ps1')
        $reader = New-Object System.Xml.XmlNodeReader ([xml]$script:GuiXaml)
        $win = [Windows.Markup.XamlReader]::Load($reader)
        foreach ($n in 'Start', 'ModeRapide', 'RingArc', 'StepsPanel', 'FindPanel', 'ToolPanel', 'ToolSearch', 'TaskPanel') {
            $win.FindName($n) | Should -Not -BeNullOrEmpty -Because "le contrôle $n doit exister"
        }
        $win.Close()
    }
}

Describe 'Fonctionnement depuis une clé USB' {
    It 'considère le disque système comme non amovible' {
        Test-PortableRoot "$env:SystemDrive\Atelys" | Should -BeFalse
        Test-PortableRoot '\\serveur\partage\Atelys' | Should -BeTrue
    }
    It 'calcule le chemin relatif au lecteur' {
        Get-RelativeToDrive 'E:\Outils\Atelys' | Should -Be '\Outils\Atelys'
    }
    It 'fusionne les historiques sans doublon' {
        $a = Join-Path $TestDrive 'h-cle'; $b = Join-Path $TestDrive 'h-local'
        New-Item -ItemType Directory $a, $b | Out-Null
        ConvertTo-Json -InputObject @([pscustomobject]@{ Session = 'S1'; Date = '2026-01-01T10:00:00' }) | Set-Content (Join-Path $a 'PC1.json')
        ConvertTo-Json -InputObject @([pscustomobject]@{ Session = 'S1'; Date = '2026-01-01T10:00:00' }, [pscustomobject]@{ Session = 'S2'; Date = '2026-02-01T10:00:00' }) |
            Set-Content (Join-Path $b 'PC1.json')
        Set-Content (Join-Path $a 'PC1-notes.txt') 'note 1'
        Set-Content (Join-Path $b 'PC1-notes.txt') @('note 1', 'note 2')
        Merge-HistoryFolder -From $b -To $a
        @(Get-Content (Join-Path $a 'PC1.json') -Raw | ConvertFrom-Json).Count | Should -Be 2
        @(Get-Content (Join-Path $a 'PC1-notes.txt')).Count | Should -Be 2
    }
}

Describe 'Révision complète en simulation' -Tag 'Integration' {
    It 'exécute le mode Complet sans rien modifier ni planter' {
        $script:Ctx.DryRun = $true
        $script:Ctx.NoReboot = $true
        $script:Ctx.Mode = 'Complet'
        $script:Ctx.Results.Clear(); $script:Ctx.Findings.Clear()
        Start-Session -ReportRoot (Join-Path $TestDrive 'rapports')
        $list = Get-AtelysTasks -Preset Complet | Where-Object Id -ne 'av.kvrt'
        Invoke-AtelysTasks -TaskList $list | Should -Be 'done'
        $html = New-AtelysReport -Technician 'CI' -Mode 'Complet (simulation)'
        Copy-Item $html (Join-Path $env:TEMP 'atelys-simulation.html') -Force
        $script:Ctx.Results | Format-Table Id, Status, Summary -AutoSize | Out-String -Width 220 | Write-Host
        $script:Ctx.Results.Count | Should -Be $list.Count
        # Une erreur dans une tâche trahit un bug de script (en simulation, rien ne devrait échouer)
        $script:Ctx.Results | Where-Object Status -eq 'Erreur' | Select-Object Id, Summary | Should -BeNullOrEmpty
    }
    It 'exécute la mise en service en simulation' {
        $script:Ctx.DryRun = $true; $script:Ctx.NoReboot = $true; $script:Ctx.Mode = 'MiseEnService'
        $script:Ctx.NewPcName = 'PC-TEST'; $script:Ctx.ClientAccount = 'ClientTest'
        $script:Ctx.Results.Clear()
        Start-Session -ReportRoot (Join-Path $TestDrive 'mes')
        $list = Get-AtelysTasks -Preset MiseEnService
        Invoke-AtelysTasks -TaskList $list | Should -Be 'done'
        $script:Ctx.Results | Where-Object Status -eq 'Erreur' | Select-Object Id, Summary | Should -BeNullOrEmpty
        Get-LocalUser -Name 'ClientTest' -ErrorAction SilentlyContinue | Should -BeNullOrEmpty
    }
}

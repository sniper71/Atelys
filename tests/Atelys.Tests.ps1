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
        $t | Should -Match 'besoin d.une intervention'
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

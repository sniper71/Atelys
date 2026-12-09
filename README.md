# Atelys 2.1.1

**La suite d'intervention des techniciens Windows**, en quatre volets :

| Volet | Contenu |
|---|---|
| **Révision automatique** | 73 tâches en 10 étapes et 6 modes : Rapide, Complet, Audit, Revente, Mise en service, Personnalisé |
| **Boîte à outils** | 83 outils de dépannage à la demande |
| **Chez le client** | Maintenance préventive, assistance à distance, sauvegarde automatique |
| **Atelys Secours** | Clé de démarrage pour les PC qui ne démarrent plus |

S'y ajoute la gestion de l'atelier : bons de dépôt, historique par PC, devis, factures, journal des ventes, tableau de bord des clients et des échéances.

---

## L'interface
Une barre latérale donne accès à la **Révision**, à la **Boîte à outils**, aux **clients et parc**, aux **rapports**, aux **factures** et aux **réglages**. Le reste de l'écran change selon le moment :
- **Préparation** : carte d'état du PC (disque, batterie, protection, écrans bleus, Windows 10), modes en grandes cartes, informations du client, interrupteurs, bouton « Lancer ». La liste des tâches reste repliée, accessible par « Personnaliser ».
- **Pendant l'intervention** : anneau de progression, compteurs en direct (espace libéré, mises à jour, menaces, température), frise des étapes, découvertes au fil de l'eau. Le journal détaillé est disponible sur demande.
- **Boîte à outils** : une carte par catégorie, un bouton par outil, recherche instantanée, résultat en bas de l'écran.

Couleurs : bleu marine pour la navigation, vert pour les actions et la sélection.

## Démarrage
| Fichier | Rôle |
|---|---|
| `Atelys.cmd` | Lance Atelys (droits administrateur demandés) : **[G] Interface graphique**, **[C] Console** ou **[B] Boîte à outils** |
| `Tableau-de-bord.cmd` | Interventions, clients et parc, échéances à proposer |
| `Preparer-Cle.cmd` | Télécharge KVRT, AdwCleaner et PhotoRec pour travailler sans Internet |

**Depuis une clé USB (usage principal)** : on branche la clé, on lance `Atelys.cmd`, et rien n'est installé sur le PC du client. Les rapports, l'historique et les outils restent sur la clé.

Si un redémarrage est nécessaire (mises à jour, test mémoire…), Atelys se copie temporairement sur le PC (`C:\ProgramData\Atelys\reprise`) et reprend depuis cette copie. La clé peut donc être retirée ou changer de lettre. À la fin, les rapports sont recopiés sur la clé, retrouvée automatiquement, puis la copie est effacée. Si la clé n'est pas rebranchée, les rapports attendent sur le PC et sont récupérés au prochain lancement d'Atelys depuis la clé.

**Installé (poste de l'atelier)** : l'installeur `Atelys-Installation-x.y.z.exe` sert pour le comptoir (tableau de bord, factures, bons de dépôt). Avec `-DossierRapports` ou un NAS, toutes les clés peuvent alimenter le même historique.

En ligne de commande (télémaintenance, déploiement) :
```powershell
.\Atelys.ps1 -Mode Rapide -Auto
.\Atelys.ps1 -Mode Complet -Profil Senior -Pack Senior -Client 'Mme Martin' -EmailClient martin@exemple.fr
.\Atelys.ps1 -Mode MiseEnService -NomPC PC-MARTIN -CompteClient Marie -Pack Essentiel
.\Atelys.ps1 -Mode Revente
.\Atelys.ps1 -Mode Audit -Auto -DossierRapports \\serveur\rapports
.\Atelys.ps1 -Outil net.diagnostic
.\Atelys.ps1 -Lister ; .\Atelys.ps1 -ListerOutils
```
Autres options : `-Simulation`, `-Exclure`, `-Taches`, `-Sauvegarde`, `-SansRedemarrage`, `-Technicien`, `-SansMiseAJour`, `-TableauDeBord`, `-PreparerCle`.

---

## 1. Révision automatique

### Les modes
| Mode | Durée | Contenu |
|---|---|---|
| **Rapide** | 30 à 60 min | Diagnostic, nettoyage, débloat, Defender, SFC, mises à jour, audit de sécurité |
| **Complet** | 2 à 4 h | Mode Rapide, plus DISM, AdwCleaner, KVRT, analyse complète, banc d'essai, vitesse du disque, pilotes… |
| **Audit** | 5 min | Lecture seule, pour un devis ; c'est aussi le mode de la maintenance préventive |
| **Revente** | 10 min + effacement | Fiche pour l'acheteur, vérifications, attestation, réinitialisation avec nettoyage du lecteur |
| **Mise en service** | 30 à 90 min | PC neuf prêt à livrer : nom du PC, compte du client, confidentialité, confort, débloat, logiciels, mises à jour, contrôle avant livraison |
| **Simulation** | — | Option pour tous les modes : rien n'est modifié |

### Les étapes
0. **Préparation et diagnostic** : inventaire, santé et usure des disques, batterie, journaux d'événements (écrans bleus **expliqués en français**, arrêts brutaux, erreurs de disque et WHEA), réseau et Wi-Fi, périphériques en erreur, point de restauration, sauvegardes (registre, pilotes, documents), test de la mémoire vive.
1. **Nettoyage** : fichiers temporaires, caches des navigateurs et de Windows Update, rapports d'erreurs, DISM, nettoyage de disque Windows.
2. **Débloat** : applications sponsorisées, logiciels d'essai, publicités, widgets, télémétrie. Copilot et Recall sont en option.
3. **Désinfection** : Defender, protection PUA, AdwCleaner, KVRT, démarrage suspect, extensions, hosts, proxy.
4. **Réparation** : DISM, SFC, disque, WMI, Windows Update, réseau, impression.
5. **Mises à jour** : Windows (avec reprise après redémarrage), winget, Store, Office, packs de logiciels.
6. **Optimisation** : TRIM ou défragmentation, alimentation, démarrage, Assistant Stockage, vitesse du disque, **banc d'essai WinSAT** (gain avant/après).
7. **Sécurité** : fin de support de Windows, protections (avec réactivation), BitLocker/TPM/Secure Boot, comptes, SMBv1, compatibilité Windows 11, **logiciels de prise en main à distance** (arnaques au faux support), **état de la sauvegarde du client**.
8. **Revente** et 9. **Mise en service**.

La température est surveillée en arrière-plan pendant toute l'intervention. L'historique par PC compare chaque mesure avec la visite précédente.

### Ce que reçoit le client
- `rapport.html` : rapport technique, avec l'évolution depuis la visite précédente, l'avant/après, les points à signaler, les notes et la check-list ;
- `rapport-client.html` : compte rendu simple, avec un code couleur. Il n'affiche que des formulations écrites pour le client, jamais les conseils techniques ;
- `devis.html` et `devis.json` : proposition de devis à partir des problèmes trouvés ;
- `fiche-revente.html`, `attestation-preparation.html` en mode Revente.

Le compte rendu peut être envoyé au client par e-mail, et l'atelier est notifié sur Teams, Slack ou Discord.

---

## 2. Boîte à outils (83 outils)
Accessible par l'onglet de l'interface, par `[B]` dans la console, ou avec `-Outil`.

| Catégorie | Exemples |
|---|---|
| **Consoles Windows** (20) | Gestionnaire de périphériques, disques, services, événements, fiabilité, registre… |
| **Système** | Fiche express du PC, **expliquer un code d'erreur**, écrans bleus expliqués, **banc d'essai**, BIOS, mode sans échec, WinRE, « ce qui ralentit le PC » |
| **Réseau** | Diagnostic avec conclusion, réparation, DNS, mots de passe Wi-Fi, connexions actives, test de port, impression |
| **Disques et données** | Espace disque, SMART, CHKDSK, transfert vers un nouveau PC, Corbeille, **PhotoRec** (fichiers supprimés), **TestDisk** (partition perdue) |
| **Réparations Windows** | Store, recherche, icônes, Windows Update, mise à jour à désinstaller, SFC/DISM, pilotes, **clé d'installation de Windows préparée** (français, compte local, pilotes du PC) |
| **Comptes et licences** | Comptes, mot de passe local, compte de dépannage, licences |
| **Sécurité** | Analyse hors ligne, faux support, notifications abusives, hosts, **fuite de l'e-mail du client**, **fuite d'un mot de passe** (anonyme) |
| **Chez le client** | **Maintenance préventive**, **assistance à distance RustDesk**, **sauvegarde automatique** et son état |
| **Atelier** | Bon de prise en charge, notes sur le PC, historique, logiciels installés, installation de logiciels ou de packs, **facture**, **journal des ventes**, **check-list de fin d'intervention**, tableau de bord |

---

## 3. Chez le client
- **Maintenance préventive** : Atelys est copié sur le PC et lance un audit en lecture seule chaque mois (ou chaque semaine). L'atelier est prévenu, par webhook et si besoin par e-mail, dès qu'un disque faiblit, que la sauvegarde s'arrête, qu'un antivirus est coupé, qu'un logiciel de prise en main apparaît… Aucun mot de passe SMTP n'est copié chez le client, sauf si vous le choisissez.
- **Assistance à distance** : installation de RustDesk, raccordement à votre serveur si vous en avez un, icône « Assistance <votre atelier> » sur le bureau, identifiant noté dans les notes du PC.
- **Sauvegarde automatique** : copie quotidienne ou hebdomadaire des documents vers un disque externe ou un NAS. Son état est vérifié par chaque révision et par la maintenance.

## 4. Atelys Secours (`secours\`)
Système de démarrage (Debian) pour les PC qui ne démarrent plus :
- sauvetage automatique de tous les fichiers, y compris quand Windows est en veille prolongée ;
- déverrouillage BitLocker avec la clé de récupération ;
- copie prudente d'un disque abîmé ;
- PhotoRec et TestDisk guidés.

Le workflow `construire.yml` produit `Atelys-Secours.iso` et **`Atelys-Cle.zip`** : Atelys, Atelys Secours, la configuration Ventoy et le guide. Il suffit de le copier sur une clé Ventoy (voir `secours\docs\PREPARER-LA-CLE.txt`).

## 5. Gestion de l'atelier
- **Bon de prise en charge** imprimable, **notes** attachées au PC, **historique** par numéro de série.
- **Devis automatique**, puis **facture numérotée** (sans trou, par année) avec vos mentions légales, et **journal des ventes** en CSV pour la comptabilité.
- **Check-list** de fin d'intervention, ajoutée au rapport.
- **Tableau de bord** : interventions, **clients et parc**, **échéances à proposer** (batterie, SSD usé, sauvegarde arrêtée, Windows 10, révision annuelle).

## Réglages
Les réglages se superposent en couches :
- `config\defaut.json` : réglages livrés, remplacés lors des mises à jour ;
- `config\profil.json` : **vos réglages**, jamais écrasés ;
- `config\profils\*.json` : profils de client (Senior, Gamer, Entreprise).

Sections à remplir dans `profil.json` :

| Section | Usage |
|---|---|
| `Atelier` | Nom, logo, coordonnées, conseils au client |
| `Entreprise` | Raison sociale, SIRET, TVA, mentions, franchise de TVA |
| `Email` | Envoi au client et alertes de maintenance |
| `Notification` | Webhook Teams, Slack ou Discord |
| `Maintenance` | E-mail de l'atelier, fréquence |
| `Assistance` | Serveur RustDesk |
| `Securite` | Clé HIBP, logiciels de prise en main autorisés (ex. : RustDesk) |
| `Devis` | Tarifs et règles |
| `Checklist` | Points de la check-list |
| `Packs` | Packs de logiciels |
| `MiseAJour` | Votre dépôt GitHub |

Les codes d'erreur expliqués sont dans `config\codes-erreur.json`, complétable.

## Étendre Atelys
- **Une tâche** : `Register-Task` dans `lib\stages\`. Les modifications passent par `Invoke-Change`, `Set-RegValue` ou `Clear-Folder`, ce qui les rend compatibles avec la simulation.
- **Un outil** : `Register-Tool` dans `lib\tools\`, avec `-Inputs` (paramètres demandés) et `-Confirm` (confirmation).

## Construire et distribuer
| Workflow | Ce qu'il fait |
|---|---|
| **Vérifier Atelys** (`verifier.yml`) | Analyse statique, tests Pester, révisions Complète et Mise en service en simulation, à chaque modification |
| **Construire Atelys** (`construire.yml`) | Installeur Windows (Inno Setup), ISO d'Atelys Secours, kit pour la clé USB. L'étape de signature de code est prête à activer. |

Avant de diffuser ou de vendre Atelys, suivez `docs\COMMERCIALISER.md` : marque, signature, licences, RGPD, facturation électronique, assurance.

## État des vérifications
**Vérifié ici :**
- syntaxe de tous les scripts PowerShell, XAML, JSON, structure du fichier de réponse Windows généré ;
- références entre profils, modes et tâches ;
- tests Python d'Atelys Secours.

Ni PowerShell ni Windows n'étaient disponibles dans mon environnement : **la partie Windows n'a encore jamais été exécutée**.

**Les tests Pester sont prêts** : catalogue, simulation, jonctions, réglages, profils, documents, historique, outils en lecture seule, codes d'erreur, fichier de réponse, factures, check-list, échéances, révisions en simulation.

**Par ordre de priorité :**
1. Lancer « Vérifier Atelys » sur GitHub et corriger.
2. Tester sur une machine virtuelle Windows 11, puis Windows 10.
3. Tester en réel sur des PC de l'atelier, une partie à la fois.

**Points à valider en particulier :**
- les options en ligne de commande de KVRT, AdwCleaner et RustDesk ;
- la lecture de SFC, winget et WinSAT sur un Windows en français ;
- la reprise après redémarrage ;
- le fichier de réponse sur la version actuelle de Windows 11 ;
- l'envoi d'e-mail ;
- l'ISO Atelys Secours sur du vrai matériel.

## Dépannage
**« Impossible de charger le fichier Atelys.ps1… n'est pas signé numériquement »**

Une stratégie de groupe du PC impose des scripts signés (`AllSigned`) ; c'est fréquent sur un PC professionnel. Pour le vérifier, tapez `Get-ExecutionPolicy -List` dans PowerShell. Si `MachinePolicy` ou `UserPolicy` vaut `AllSigned` :
1. sur un PC d'entreprise, demandez d'abord l'accord du service informatique ;
2. lancez une fois `Signer-Atelys.cmd` en administrateur : il crée un certificat de signature propre à ce PC, l'ajoute aux éditeurs approuvés et signe tous les scripts ;
3. relancez `Atelys.cmd`.

À refaire après chaque mise à jour d'Atelys : `Atelys.cmd` le signale de lui-même. Pour diffuser Atelys à d'autres techniciens, un vrai certificat de signature de code évite cette étape (voir `docs\COMMERCIALISER.md`).

## Prudence
- Faites une image disque avant toute intervention lourde.
- Sauvegardez d'abord les données si un disque est signalé en mauvaise santé.
- Vérifiez que le client a sa clé BitLocker avant de toucher au BIOS.
- Les outils sensibles (mots de passe, Wi-Fi, prise en main à distance, effacement) ne s'utilisent qu'avec l'accord du client.

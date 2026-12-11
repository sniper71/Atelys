# Diffuser ou vendre Atelys : la check-list

Ce document liste ce qu'il faut régler avant de distribuer Atelys à d'autres techniciens. Il ne remplace pas l'avis d'un juriste ou d'un expert-comptable.

## 1. Le nom et la marque
- Vérifier la disponibilité d'« Atelys » sur la base des marques de l'INPI (classes 9 et 42 : logiciels et services informatiques), sur celle de l'EUIPO si vous visez l'Europe, et pour le nom de domaine.
- Déposer la marque si le projet est sérieux.

## 2. La confiance de Windows
- **Signature de code** : sans signature, Windows SmartScreen affiche « Windows a protégé votre PC » et les antivirus se méfient des scripts qui touchent au système. Achetez un certificat de signature de code (OV ou EV) chez une autorité reconnue, puis activez l'étape « Signature » du workflow `construire.yml`. Signez aussi les scripts PowerShell (`Set-AuthenticodeSignature`) pour pouvoir lever l'option `-ExecutionPolicy Bypass`.
- Envoyer l'installeur aux éditeurs d'antivirus (Microsoft, Kaspersky, ESET…) pour éviter les faux positifs : un outil qui modifie le registre, désinstalle des logiciels et télécharge des exécutables ressemble à un logiciel malveillant aux yeux d'une analyse automatique.

## 3. Les licences
- **Licence d'Atelys** : à choisir (propriétaire avec licence par technicien, ou libre).
- **Atelys Secours** (clé de démarrage) : la distribution Debian, PhotoRec/TestDisk, ntfs-3g et dislocker sont sous GPL. Joindre les licences et rendre le code source disponible (`--source true` dans `secours/live/auto/config`).
- **Outils téléchargés** : KVRT (Kaspersky), AdwCleaner (Malwarebytes), RustDesk (AGPL), PhotoRec. Vérifier leurs conditions d'usage professionnel et commercial.
- **Système de licences** : intégré (clé par atelier, signée par vous, vérifiée hors ligne, voir « Licence » dans le README). Pour encaisser automatiquement et envoyer la clé après paiement, un service comme Lemon Squeezy ou Paddle peut appeler `outils\licence.ps1` ; la clé privée ne doit jamais quitter votre poste.

## 4. Les données des clients (RGPD)
Atelys conserve des données personnelles : noms, e-mails, historique des PC, notes, bons de dépôt, factures.
- Tenir un registre des traitements et informer les clients, par exemple par une mention sur le bon de prise en charge.
- Fixer des durées de conservation : factures 10 ans, historique technique à définir.
- Protéger le dossier `rapports` (chiffrement BitLocker de la clé ou du PC de l'atelier) et le fichier `profil.json`, qui peut contenir un mot de passe SMTP.
- Mots de passe Wi-Fi, clés BitLocker, réinitialisation de mot de passe : ne s'en servir qu'avec l'accord explicite du client, et ne rien conserver.
- La maintenance préventive et l'assistance à distance s'installent chez le client : un accord écrit est recommandé, par exemple dans le contrat de maintenance.

## 5. La facturation
- Le module de factures numérote les factures dans l'ordre chronologique et sans trou, et tient un journal des ventes. Une facture émise ne se supprime pas : on fait un avoir.
- **Réforme de la facturation électronique** : réception obligatoire pour toutes les entreprises depuis le 1er septembre 2026. Émission obligatoire pour les PME, TPE et micro-entreprises au 1er septembre 2027, pour les ventes entre professionnels (B2B). Les ventes aux particuliers relèvent de l'« e-reporting ». À cette date, les factures B2B devront passer par une plateforme agréée : Atelys devra alors exporter vers votre logiciel de facturation ou votre plateforme plutôt que produire lui-même la facture finale.

## 6. Le produit
- Tester sur un parc varié : Windows 10 et 11, toutes les éditions, portables et fixes, Windows en anglais.
- Traduire l'interface si vous visez la Belgique, la Suisse ou le Canada (claviers et formats différents).
- Prévoir un support, une documentation en ligne et un rythme de mises à jour : les listes de débloat et les fins de support de Windows évoluent.
- Souscrire une assurance responsabilité civile professionnelle qui couvre la perte de données.

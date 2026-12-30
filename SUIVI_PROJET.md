# AchatPC — Tableau de pilotage du projet

Suivi centralisé des 7 chantiers : **chaque chantier est une issue GitHub** (les cases se cochent directement dans l'issue, avec traçabilité des commentaires). Ce fichier fait le lien et trace les décisions.

**Validation automatique** : chaque push déclenche [l'action GitHub « Validation AchatPC »](../../actions) — syntaxe PowerShell, audit statique du dépôt, génération du rapport d'exemple et harnais JS de 22 scénarios.

## Vue d'ensemble

| Chantier | Priorité | Issue | État |
|---|---|---|---|
| 1. Audit et sécurisation technique | P0 | [#1](../../issues/1) | Socle CI/audit en place · DPAPI, TLS, journal, timeouts à faire |
| 2. Validation Windows réelle | P0 | [#2](../../issues/2) | Non-régression HTML automatisée · tests WPF réels à faire |
| 3. Monétisation (licences, crédits, marque blanche) | P0 | [#3](../../issues/3) | **Implémenté v3.1.0** · restent : règles fines, tests adversariaux, migrations |
| 4. Validation commerciale à Abidjan | P1 | [#4](../../issues/4) | Non commencé |
| 5. Automatisation de la gestion | P1 | [#5](../../issues/5) | Non commencé |
| 6. Amélioration fonctionnelle | P2 | [#6](../../issues/6) | Non commencé |
| 7. Développement commercial | P2 | [#7](../../issues/7) | Non commencé |

## Ordre d'exécution

1. **Chantiers 1 → 2 → 3 (P0)** : aucune vente avant interface validée sur Windows réel et système de crédits en place.
2. **Chantiers 4 → 5 (P1)** : ventes manuelles Wave d'abord ; automatisation seulement après ~6 ventes/mois.
3. **Chantiers 6 → 7 (P2)** : croissances technique et commerciale, pilotées par les retours clients.

## Comment travailler avec ce dépôt

- **Une action = une case** dans l'issue de son chantier. Cocher dans l'issue, pas ici.
- **Toute modification de code** doit passer la CI verte avant push sur `main`.
- **Chaque version publiée** reçoit un tag git (`v3.0.0`, `v3.1.0`, …).
- **Les décisions structurantes** sont journalisées ci-dessous (quoi, pourquoi, quand).

## Journal des décisions

| Date | Décision | Raison |
|---|---|---|
| 2025-12 | Version 3.0.0 publiée : curseurs 1–5, test clavier, multi-composants, estimation prix, avis IA optionnel | Prise en compte des retours du test réel |
| 2025-12 | Modèle : 5 rapports gratuits puis carnets de crédits (abonnement écarté en phase locale) | Encaissement manuel Wave sans relance ; alignement sur l'usage des revendeurs |
| 2025-12 | Clés de licences émises manuellement pendant 2 mois | Valider la demande avant d'automatiser |
| 2025-12 | Dépôt public = moteur du produit ; générateur de licences jamais dans ce dépôt | Le code étant public, toute logique de licence y serait contournable |
| 2025-12 | Socle de pilotage : CI GitHub Actions + audit statique + harnais jsdom + issues par chantier | Traçabilité et non-régression avant toute évolution commerciale |
| 2025-12 | v3.1.0 — licences à crédits RSA (jetons `ACHATPC1.`), 5 gratuits/machine, marque blanche (nom + contact + logo), filigrane, bandeau juridique durci ; clés générées par le vendeur hors dépôt (`outils/creer_cles.ps1`, `outils/generer_licence.ps1`) ; compteur fichier + miroir registre ; consommation 1×/diagnostic | Chantier 3 : monétisation hors ligne, sans serveur, résistante à la falsification de jeton ; la clé privée ne quitte jamais le vendeur |
| 2025-12 | v3.2.0 — intégration smartctl (S.M.A.R.T. façon CrystalDiskInfo : cartes disque, règles de notation HDD/NVMe, timeout 10 s/disque, détection sans élévation) + stabilité (alertes vides filtrées, journal événementiel par événement, espace disque sur tous les volumes) ; smartctl.exe non embarqué (dépôt public) : placé par le vendeur dans `tools/smartctl/` | Lot 1 + Lot 2 du cahier des charges pro ; sans smartctl le produit garde tout son fonctionnement |
| 2025-12 | v3.5.0 — retour terrain : déduplication des défauts par clé de domaine (bilan + réparations, badge « Sources : Auto + Physique », coût manuel jamais écrasé), devise à changement confirmé (zéro chiffre aberrant type « 579 FCFA » sans avertissement), bouton ▶ Tester dans chaque ligne d'inspection avec retour/focus automatique, clavier en rangées physiques AZERTY/QWERTY + pavé numérique optionnel + règle Échap (1 appui = vert, double appui = fermer), reçu de licence exportable | 6 irritants remontés du test Windows réel ; priorité à la confiance utilisateur avant toute nouvelle fonctionnalité |
| 2025-12 | v3.4.0 — bilan retravaillé (badge PROVISOIRE/FINAL, plafonnement de note explicite, colonnes bloquants/positifs cliquables, bandeau sticky avec retour au bilan) + module financier multi-profils (particulier/revendeur/pro, réparations avec payeur acheteur/vendeur/50-50, TCO, offre max au vendeur, verdict BON PRIX/À NÉGOCIER/TROP CHER, devises sans conversion automatique) | Réponse à la critique « 64/100 vs Mauvais » (transparence du plafonnement) et besoin des 3 profils clients ; l'estimation reste indicative et invitée au calibrage local |
| 2025-12 | v3.3.0 — tests interactifs dans le rapport HTML (clavier AZERTY sur `e.code`, écran couleurs + damier + plein écran, pavé tactile, audio stéréo, micro vumètre, webcam) ; décision produit : les tests interactifs vivent **uniquement dans le HTML** (pas de doublon WPF), un test réussi valide le composant | Lot 3 du cahier des charges pro, version HTML ; corrige le défaut « 66/75 touches » (détection sur le code physique de la touche) ; caméra/micro bloqués sur certains navigateurs en `file://` → message de repli clair |

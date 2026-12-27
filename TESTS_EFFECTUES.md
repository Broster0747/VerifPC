# AchatPC — Tests réellement effectués pendant la création

L'outil a été développé dans un environnement Linux qui **ne dispose pas de Windows ni d'interface
graphique WPF**. La compilation d'un `.exe` Windows n'y était pas possible ; l'outil est donc fourni en
script PowerShell 5.1 + lanceur, technologie disponible d'origine sur Windows 10 et 11.

## Version 2.0.0 — tests ajoutés

1. **Validation de syntaxe** du script complet (analyseur PowerShell 7.4) : aucune erreur.
2. **Calcul de l'état général (`Get-EtatGeneral`) testé unitairement** sur 10 scénarios :
   tout réussi → Très bon 100/100 ; 1 à surveiller → Très bon 92/100 ; 5 à surveiller → Bon 68/100 ;
   1 échec → Acceptable (plafonné depuis 75/100) ; 2 échecs → Mauvais ; 3 échecs → Très mauvais ;
   indisponibles nombreux → jamais pénalisés + mention « évaluation incomplète ». Tous conformes.
3. **Logique du rapport HTML testée par un harnais DOM (Node.js)** exécutant le vrai JavaScript du
   rapport généré, avec 13 scénarios cochés :
   - exclusivité OK / Problème / Sans objet par ligne (une seule case cochable) ;
   - tout OK → avis « Bon candidat à l'achat », progression « 13 points vérifiés sur 13 » ;
   - écran en problème (poids 3) → avis « À éviter » ;
   - anomalie légère seule (poids 1) → avis « À négocier » ;
   - tout « Sans objet » → aucun plantage, score cohérent ;
   - décochage → retour au « Bilan provisoire » ;
   - mémorisation localStorage des 13 points et des notes ;
   - prix + devise saisis → repris dans les raisons du bilan.
   Résultat : **tous les scénarios passent** (au passage, deux défauts de logique d'avis ont été
   trouvés et corrigés grâce à ce harnais).
4. **Nouveau rapport HTML (`-AutoTest`)** vérifié structurellement : jauge double, fiche technique
   alimentée, 39 cases (13 zones × 3 états), poids `[3,2,2,2,2,3,2,1,1,1,3,3,2]` (total 27),
   9 devises, échappement CSS des cases corrigé (`content:"\2715"`), bouton effacer avec confirmation.
5. **Mode `-SansInterface` retesté** dans l'environnement très dégradé (sans Windows, sans WMI) :
   code de sortie 0, stderr vide, 11 contrôles retombés proprement sur Indisponible/Échec,
   rapport HTML automatique créé à côté du logiciel.
6. **Fenêtre WPF** : nouveau code (bandeau état général, filtres, recherche, fiche, boutons
   d'ouverture) validé à l'analyse syntaxique uniquement — **le rendu visuel réel reste à confirmer
   sur un vrai PC Windows** (voir limites ci-dessous).

## Tests de la version initiale (1.0 à 1.2)

1. **Validation de syntaxe complète** du script avec le moteur PowerShell 7.4 (même analyseur de
   syntaxe que PowerShell 5.1) : aucune erreur, aucun avertissement.
2. **Mode `-AutoTest`** exécuté : génération réelle d'un rapport TXT et d'un rapport HTML à partir de
   données d'exemple. Vérifié dans les fichiers produits :
   - en-tête avec date, version, modèle ;
   - résumé global avec compteurs corrects (4 réussis, 1 à surveiller, 1 droits requis) ;
   - verdict global cohérent ;
   - liste de contrôle physique présente ;
   - note de non-certification présente.
3. **Masquage des numéros de série** vérifié dans les deux sens :
   - rapport par défaut : séries remplacées par « •••••• (masqué) » ;
   - rapport avec séries : valeurs d'exemple présentes.
4. **Robustesse maximale** : exécution réelle des 11 contrôles dans un environnement **sans Windows,
   sans WMI, sans journaux, sans `powercfg`** (équivalent d'une machine très dégradée) :
   - aucun crash, code de sortie 0 ;
   - chaque contrôle est retombé proprement sur « Indisponible » ou « Échec » avec message clair ;
   - les erreurs ont bien été inscrites au journal de diagnostic ;
   - le rapport console complet a été généré et sauvegardé (`-RapportChemin`).
5. **Analyse du rapport batterie XML** (`powercfg /batteryreport /XML`) validée sur un fichier XML
   synthétique reprenant la structure réelle (espaces de noms, séparateurs de milliers) :
   capacité nominale, capacité actuelle et nombre de cycles extraits correctement (santé 72 % calculée).
6. **Décodage de l'état antivirus** (Centre de sécurité Windows) validé sur trois valeurs réelles
   (actif, inactif, définitions obsolètes).
7. **Encodage** : le script est enregistré en UTF-8 avec BOM (requis par PowerShell 5.1 pour les
   accents) ; le lanceur `.cmd` est en ASCII pur avec gestion des chemins contenant des espaces
   (`"%~dp0..."`).

## Tests non réalisables ici (à faire sur un vrai PC Windows 10/11)

- L'affichage de la fenêtre WPF et les clics sur les boutons (le code XAML est standard et minimal,
  mais il n'a pas pu être rendu dans cet environnement).
- Les lectures WMI réelles (elles sont testées sur machine réelle au premier lancement : tout échec
  retombe sur « Indisponible » + journal, comme démontré au point 4).
- Génération du rapport batterie officiel par `powercfg` sur une vraie batterie.

C'est précisément pour ces points que le journal de diagnostic intégré existe : en cas de souci sur
une machine réelle, le bouton « Journal de diagnostic » montre exactement ce qui n'a pas fonctionné.

## Mise à jour 1.0.1 — retour de test sur une vraie machine Windows

Un utilisateur a exécuté AchatPC 1.0.0 sur un vrai PC Windows 10/11 :

- ✅ Le lanceur, l'affichage des erreurs et la création du journal de diagnostic
  ont fonctionné comme prévu.
- ❌ **Bug détecté** (non testable sous Linux, où il n'y a pas de WPF) :
  `ShowDialog()` était appelé alors que la fenêtre était encore affichée avec
  `Show()` — WPF refuse `ShowDialog()` sur une fenêtre visible.
- ✅ **Correction 1.0.1** : la fenêtre est masquée (`Hide()`) juste avant
  `ShowDialog()`, et le programme sort proprement si l'utilisateur a fermé la
  fenêtre pendant les contrôles.

## Mise à jour 1.1.0 — rapport HTML interactif + interface relookée

- Nouveau **rapport HTML « tableau de bord »** : jauge SVG de score global, tuiles de compteurs,
  cartes de contrôle colorées avec détails repliables, filtres (alertes seulement), recherche plein
  texte, check-list cochable mémorisée (localStorage), impression optimisée — le tout dans un
  **fichier autonome hors ligne** (aucune ressource externe, aucun réseau).
- **Génération et ouverture automatiques** du rapport HTML en fin de contrôle (mode graphique et
  mode console), avec repli : si le dossier du logiciel n'est pas accessible en écriture (clé USB
  protégée), le rapport est écrit dans le dossier temporaire ; si le navigateur ne s'ouvre pas,
  l'erreur est notée au journal et le chemin reste affiché.
- **Interface WPF repensée** : tuiles de synthèse colorées (réussis / à surveiller / échecs /
  indisponibles / droits requis) mises à jour en temps réel, palette et typographie modernisées,
  boutons stylés, légende en badges colorés.
- Tests exécutés : syntaxe (analyseur PowerShell), `-AutoTest` (rapport d'exemple vérifié : jauge,
  5 tuiles, 6 cartes, 14 cases de check-list, score 90/100 exact), `-SansInterface` sur
  environnement dégradé (sortie 0, stderr vide, rapport automatique créé, erreur d'ouverture
  navigateur correctement consignée au journal).
- **Reste à valider sur un vrai PC Windows** : rendu de la nouvelle fenêtre WPF, ouverture
  automatique du navigateur (dépend du navigateur par défaut), rendu du rapport.

## Mise à jour 1.2.0 — bilan vivant, cases animées et avis final

- **Cases de check-list à double état** : pour chaque point, deux cases animées — **OK** (verte)
  ou **Problème** (rouge), mutuellement exclusives. Animation : « pop » de la case + tracé du
  symbole, puis **balayage lumineux** de toute la ligne (vert ou rouge) — le remplissage lumineux
  demandé.
- **Chaque ligne a un poids** (important / moyen / secondaire) affiché par une pastille.
- **Panneau « Bilan complet & avis final »** recalculé **en direct** à chaque case cochée :
  - barres de progression : score automatique (fixe), score d'inspection (live), score global
    combiné (70 % automatique + 30 % inspection) ;
  - jauge circulaire et libellé mis à jour instantanément ;
  - **avis d'achat final** : « Bon candidat à l'achat » / « À négocier » / « À éviter en l'état » /
    « Bilan provisoire », avec la liste des raisons qui le justifient.
- État mémorisé dans le navigateur (localStorage) et restauré à la réouverture.
- Tests exécutés : syntaxe OK ; génération vérifiée (1 panneau bilan, 13 cases OK + 13 Problème,
  13 pastilles de poids, jauge globale, POIDS=[3,2,2,2,3,1,1,3,3,1,2,1,3], TOTAL=27) ;
  **règles d'avis validées par exécution JavaScript** (Node.js) sur 6 scénarios : rien coché →
  provisoire ou à négocier selon les signaux Windows ; tout vérifié OK → bon candidat ; problème
  majeur ou échec automatique → à éviter ; anomalie légère → à négocier.
- Reste à valider sur un vrai PC : rendu des animations (navigateur), impression.

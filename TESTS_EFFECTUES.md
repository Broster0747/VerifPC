# AchatPC — Tests réellement effectués pendant la création

L'outil a été développé dans un environnement Linux qui **ne dispose pas de Windows ni d'interface
graphique WPF**. La compilation d'un `.exe` Windows n'y était pas possible ; l'outil est donc fourni en
script PowerShell 5.1 + lanceur, technologie disponible d'origine sur Windows 10 et 11.

## Version 3.5.0 — terrain : déduplication, devise explicite, tests par ligne, clavier physique

1. **Déduplication par clé de domaine** (`battery`, `storage`, `display`, `keyboard`, `touchpad`,
   `audio`, `mic`, `webcam`, `chassis`, `hinges`, `thermal`, `ports`, `network`, `security`) :
   l'import des réparations et les colonnes du bilan fusionnent les défauts venant de plusieurs
   sources (scan auto + inspection physique) en **une seule ligne** par composant, avec la
   **gravité la plus élevée** et un badge **« Sources : Auto + Physique »** ; un coût saisi
   manuellement n'est **jamais écrasé** par un ré-import ; le repli « Réparation à préciser »
   ne s'ajoute plus à chaque ré-import (bug détecté par le test S19a puis corrigé).
2. **Devise explicite** : changer de devise affiche une confirmation (« garder les chiffres /
   annuler ») — aucun changement silencieux ; si la devise n'est pas l'euro et qu'aucune
   référence manuelle n'est saisie, la valeur auto est explicitement marquée « base calculée en €,
   saisissez votre référence locale ». FCFA sans décimales, autres devises à 2 décimales.
3. **Bouton « ▶ Tester » dans chaque ligne d'inspection concernée** (écran, clavier, pavé tactile,
   audio, micro, webcam) : plus besoin de descendre à la barre d'outils ; à la fermeture du test,
   retour automatique à la ligne (défilement + **focus sur le curseur 1–5**) et badge
   **« ✔ Test effectué à l'instant »** sans effacer la note saisie.
4. **Clavier physique en rangées fidèles** : Échap/F1–F12, chiffres, AZERTYUIOP + Entrée,
   QSDFGHJKLM + Verr Maj, WXCVBN, espace + flèches en T inversé ; **sélecteur AZERTY/QWERTY**
   (disposition physique, pas les caractères) ; **case « Afficher le pavé numérique »** (17 touches
   Numpad détectées via `e.code`) ; bouton **Réinitialiser** ; progression **conservée** à la
   fermeture et restituée à la réouverture.
5. **Règle Échap sécurisée** : dans le test clavier, **1 appui sur Échap = touche testée (verte)** ;
   **2 appuis rapides (< 450 ms)** ou le bouton Fermer ferment la modale. Pour les autres tests,
   Échap ferme directement comme avant.
6. **Licence (Lot D)** : l'activation à 1 champ + statut lisible existait (v3.1.0) ; ajout du
   bouton **« Exporter le reçu de licence »** (fichier .txt : licence, titulaire, crédits, émise
   le, empreinte machine, date du reçu).
7. **Vérification automatisée** : 9 nouveaux scénarios jsdom (S19a–i) + S16f/S18e/S18f adaptés —
   harnais 60/60 PASS, validation 16/16 PASS.

## Version 3.4.0 — bilan retravaillé et module financier multi-profils

1. **Badge PROVISOIRE/FINAL** sur le bilan : affiche « PROVISOIRE (X/13) » tant que l'inspection
   n'est pas complète, « FINAL » une fois les 13 points évalués.
2. **Règle de plafonnement explicite** : quand la note est plafonnée par un défaut grave alors que
   le score paraît correct, une note orange affiche « Score brut : X/100 — note plafonnée à
   « … » car … » (défaut grave à l'inspection / contrôle automatique en échec / anomalies
   secondaires).
3. **Colonnes « Ce qui bloque ou se négocie » / « Ce qui est bon »** : les défauts nommés
   (contrôles en échec ou à surveiller avec nombre d'alertes, zones d'inspection notées 1–3 avec
   leur note, informations indisponibles) et les points OK sont listés ; chaque élément est
   cliquable et amène à la carte ou à la ligne concernée (défilement + surbrillance 1,6 s).
4. **Bandeau fixe (sticky) en bas de l'inspection** : état du bilan (provisoire/final + X/13) et
   score en temps réel, bouton « Voir le bilan mis à jour ↑ » (défilement doux + flash) ;
   masqué à l'impression.
5. **Module financier V2** : profil d'achat (Particulier / Revendeur / Pro-reconditionneur),
   valeur de référence marché (estimation automatique « à calibrer » ou référence manuelle),
   fourchette ± % réglable, marge/décote cible et frais fixes pour les profils professionnels.
6. **Réparations avec payeur** : chaque ligne porte un payeur (acheteur / vendeur / 50-50) ;
   le **coût net réel** (TCO) n'inclut que la part acheteur, l'**offre maximum au vendeur** =
   plafond du profil − réparations à la charge de l'acheteur ; affichage des deux parts.
7. **Verdict affiné** : BON PRIX (coût réel sous la borne basse de la fourchette et prix ≤ offre
   max), À NÉGOCIER (montant à demander affiché), TROP CHER (écart affiché).
8. **Devises** : FCFA sans décimales, autres devises à 2 décimales ; aucune conversion
   automatique ; avertissement « estimation indicative, à calibrer » avec invite à saisir sa
   propre référence (moyenne d'annonces locales).
9. **Import des défauts détectés** : pré-remplit les réparations depuis les contrôles en échec
   (nom de la carte), la santé batterie < 60 % (SPECS) et les zones d'inspection notées 1–2,
   sans doublons, coût à saisir par l'utilisateur.
10. **Vérification automatisée** : 15 nouveaux scénarios jsdom (S17a–h, S18a–f) + S7/S8 réécrits
    pour le modèle V2 — harnais complet 51/51 PASS, validation 16/16 PASS.

## Version 3.3.0 — tests interactifs dans le rapport HTML

1. **Barre « Tests interactifs »** en bas du rapport : 6 boutons (clavier, écran, pavé tactile,
   audio, micro, webcam) ouvrant une modale plein écran autonome (aucun serveur, aucun accès réseau).
2. **Test clavier corrigé** : détection sur le **code physique** de la touche (`e.code`) et non plus
   sur le caractère produit — les touches mortes AZERTY (`^ ¨`), les symboles (`! §`, `* µ`, `ù %`),
   `Retour arrière` et les flèches sont désormais détectées. Compteur « X / N touches détectées » ;
   flèches, Retour arrière et Espace neutralisés (`preventDefault`) pour ne pas faire défiler la page.
3. **Test écran** : séquence blanc → noir → rouge → vert → bleu → gris → damier (canvas) + plein écran.
4. **Test pavé tactile** : tracé au glisser + compteurs clic gauche / clic droit (contextmenu neutralisé) / molette.
5. **Test audio** : tonalité 520 Hz sur canaux gauche / centre / droite via Web Audio + StereoPannerNode
   (avec repli GainNode si StereoPanner absent).
6. **Micro et webcam** : `getUserMedia` avec vumètre en direct (analyser) et aperçu vidéo ; aucun flux
   conservé, arrêt des pistes à la fermeture ; message clair si l'accès est refusé ou indisponible
   (certains navigateurs bloquent caméra/micro pour un fichier local).
7. **Nettoyage garanti** : Échap ou bouton Fermer arrête les flux média, retire les écouteurs clavier,
   quitte le plein écran et vide la modale.
8. **Vérification automatisée** : 7 nouveaux scénarios jsdom (S16a–g) — 6 boutons présents, modale
   cachée au chargement, ouverture du test clavier, compteur initial 0/N, détection `e.code` de
   Backspace comptée une seule fois, fermeture par Échap, présence des codes AZERTY (IntlBackslash,
   BracketLeft, flèches) et des API media dans la source. Harnais complet : 36/36 PASS.

## Version 3.2.0 — S.M.A.R.T. (smartctl) et corrections de stabilité

1. **Tests unitaires S.M.A.R.T.** (`tests/test_smart.ps1`, 28/28 PASS) : règles de notation vérifiées
   sur JSON synthétiques — réalloués 12 → Échec / 2 → Surveiller ; en attente 6 → Échec / 2 → Surveiller ;
   incorrigibles ≥ 1 → Échec ; usure NVMe 95 % → Échec / 75 % → Surveiller ; blocs de réserve 8 % → Échec /
   15 % → Surveiller ; températures (NVMe 62 → Surveiller, 72 → Échec ; HDD 52 → Surveiller, 62 → Échec) ;
   auto-diagnostic échoué → Échec ; 16 000 h → Surveiller ; cumuls d'alertes.
2. **Invocation du binaire testée avec un faux smartctl** : scan `--scan -j` parsé, détail `-a -j` parsé,
   **délai dépassé** (processus tué après 1 s contre un sommeil de 5 s, retour propre),
   sortie non-JSON → retour propre + journalisation, smartctl absent → `Disponible = false` sans plantage.
3. **Synthèse complète** avec faux smartctl à 2 disques (SATA + NVMe) : modèles lus, statuts agrégés,
   attributs bruts collectés, **numéros de série masqués** (vérifié via `Expand-Texte`).
4. **Rapport HTML** : cartes disque façon CrystalDiskInfo (pastille d'état, 4 compteurs : température,
   heures, allumages, usure/secteurs ; attributs bruts dépliables) — vérifiées par le harnais jsdom
   (scénarios S14a–d) sur le rapport AutoTest qui inclut 2 disques de démonstration.
5. **Stabilité** : alertes vides filtrées à la source (`New-Resultat` — plus jamais d'alerte « Réseau : »
   vide, vérifié par scénario S15 du harnais) ; lecture du journal d'événements avec try/catch
   **par événement** (un événement malformé n'interrompt plus le contrôle) ; nom de fournisseur
   d'événement sanitisé (accolades) ; alerte d'espace disque étendue à **tous les volumes fixes**
   (> 90 % plein, seuil 10 % libre) et non plus seulement C:.
6. **Version unifiée** : une seule source `$script:VersionOutil` (titre fenêtre, TXT, HTML) — vérifié
   par l'audit statique (aucune version codée en dur ailleurs).

## Version 3.1.0 — licences, crédits et marque blanche

1. **Tests unitaires licences** (`tests/test_licences.ps1`, exécutés : 14/14 PASS) : jeton valide activé ;
   jetons malformé / falsifié après signature / signé par une autre clé **refusés** ; cumul de plusieurs
   licences (+25 puis +10 crédits) ; consommation des crédits ; crédits épuisés → filigrane (les 5 gratuits
   de découverte ne sont pas consommables après une licence) ; configuration boutique + logo rechargée ;
   refus propre quand la clé publique n'est pas configurée.
2. **Génération de licences de bout en bout** : `creer_cles.ps1` → paire RSA 2048 ;
   `generer_licence.ps1` → jeton `ACHATPC1.` (454 caractères, nom avec accents) ; vérification du jeton
   par les fonctions du produit → « VÉRIFIÉ : id=… nom=Boutique Adjamé crédits=25 ».
3. **Intégration sur exécutions réelles** (`-SansInterface`, dossier de données isolé) : 1er rapport
   **sans** filigrane (mode découverte) ; compteurs à 5 forcé → rapport suivant **avec** filigrane
   « Établi avec AchatPC » ; fichier `etat_licence.json` correctement tenu (compteur, date, empreinte).
4. **Rapport HTML** : bande boutique (nom + contact + logo base64) en mode licence/démonstration ;
   bandeau juridique durci (« document informatif… ne constitue ni une garantie, ni une expertise
   certifiée ») toujours présent ; filigrane visible en mode gratuit épuisé. Vérifié par le harnais
   jsdom (scénarios S12/S13) et par recherche dans l'HTML produit.
5. **Consommation une fois par diagnostic** : la régénération du rapport dans la même session (ex. après
   l'avis IA) ne consomme pas de second crédit.
6. **Compteur à double emplacement** : fichier `%LOCALAPPDATA%\AchatPC\etat_licence.json` + miroir
   registre `HKCU\Software\AchatPC` (maximum des deux) — résiste à la suppression du fichier sur Windows.
7. **Empreinte machine** : SHA256 du `MachineGuid` Windows (repli automatique si indisponible).
8. **Non-régression** : harnais jsdom 24/24 PASS, validation complète 15/15 PASS, `-AutoTest` en mode
   démonstration (bande boutique d'exemple, **aucun crédit consommé**).

## Version 3.0.0 — tests ajoutés

1. **Validation de syntaxe** complète (analyseur PowerShell 7.4) et **XAML de la fenêtre principale
   vérifié XML bien formé**.
2. **Multi-composants** :
   - **batteries multiples** testées avec un faux `powercfg` renvoyant un rapport XML à 2 blocs :
     agrégation correcte (capacités sommées, santé globale 70 %), détails par bloc (id, cycles,
     numéro de série masqué), alerte d'usure déclenchée ; PC fixe sans batterie → « normal » ;
   - l'AutoTest inclut désormais une machine avec **2 GPU (Intel + NVIDIA MX150), 2 disques
     (NVMe + HDD), 2 batteries et 2 écrans** : le rapport HTML les affiche tous ;
   - RAM : affichage du nombre d'**emplacements occupés** (Win32_PhysicalMemoryArray) ; disques,
     GPU, adaptateurs réseau, périphériques en anomalie : boucles existantes revérifiées.
3. **Curseurs d'inspection 1–5** : **22 scénarios JS exécutés sur le vrai script du rapport**
   (harnais DOM Node.js) — tout à 5 → « Bon candidat » (score combiné 94) ; écran (poids 3) à 1 →
   « À éviter » ; anomalie légère → « À négocier » ; tout à 3 → « À négocier » ; tout à 0 →
   « Bilan provisoire » avec mémorisation vidée ; persistance des évaluations ; progression.
4. **Estimation de prix** : CPU testés sur 4 classes (i5-1235U → tier A, i5-8250U → tier B,
   Celeron → entrée de gamme, Ryzen 5 5500U → tier B) ; valeur indicative calculée à 574 (égal à
   la somme attendue des postes), fourchette ±15 %, verdicts BON PRIX (450) / À NÉGOCIER (550) /
   TROP CHER (900) corrects.
5. **Test clavier** : fenêtre WPF construite dynamiquement (aucun XAML à échouer), détection
   AZERTY/QWERTY, touche → bouton vert via KeyDown (avec gestion Alt via SystemKey) — logique
   revue ; **le rendu réel reste à valider sur un vrai PC Windows**.
6. **Avis IA (en ligne)** : code revu pour PowerShell 5.1 (Invoke-RestMethod, clé jamais en dur,
   mémorisation locale optionnelle, erreurs réseau/401 traduites en français). **L'appel réel
   nécessite Internet et une clé gratuite personnelle : à tester chez vous.**
7. **Mode `-SansInterface`** en environnement très dégradé : code de sortie 0, stderr vide, 11
   contrôles propres, rapport HTML automatique généré.
8. **Regressions v2** : les tests d'état général (7 scénarios) et les 22 tests JS v3 passent.

## Version 2.0.0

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

# AchatPC — Guide d'utilisation

**AchatPC** est un petit outil portable, en français, qui fonctionne **hors ligne**, **sans installation**
et **sans droits administrateur** pour les contrôles ordinaires. Il aide à vérifier l'état général d'un PC
**avant de l'acheter** (occasion ou reconditionné).

> AchatPC est informatif : il ne certifie pas la machine et ne garantit pas l'absence de défaut.

---

## 1. Démarrage (30 secondes)

1. Copiez **tout le dossier `AchatPC`** (tous les fichiers) sur une clé USB, ou directement sur le PC à examiner.
2. Branchez la clé sur le PC à examiner et allumez le PC.
3. Double-cliquez sur **`LANCER_AchatPC.cmd`**.
4. Une fenêtre s'ouvre : les contrôles défilent (quelques secondes à quelques dizaines de secondes).
5. Lisez le résumé global, puis cliquez sur chaque ligne pour voir le détail.

Si une fenêtre d'avertissement « Windows a protégé votre ordinateur » (SmartScreen) apparaît :
cliquez sur **Informations complémentaires** puis **Exécuter quand même**. AchatPC ne contient aucun
programme inconnu : c'est un simple script utilisant Windows PowerShell, déjà présent dans Windows.

Aucune installation, aucun redémarrage, aucune modification du PC : vous pouvez retirer la clé à tout
moment après avoir fermé la fenêtre.

## 2. Lire les résultats

Chaque contrôle a un statut :

| Statut | Couleur | Signification |
|---|---|---|
| **Réussi** | vert | Le contrôle a été fait et rien d'anormal n'a été trouvé. |
| **À surveiller** | orange | Un point mérite une vérification complémentaire (l'alerte explique quoi faire). |
| **Échec** | rouge | Un vrai problème a été détecté (l'alerte explique sa gravité). |
| **Indisponible** | gris | Windows n'a pas fourni l'information sur cette machine. **Ce n'est pas une panne.** |
| **Droits requis** | violet | Ce contrôle aurait besoin d'une exécution en administrateur. Les autres contrôles continuent. |

Chaque alerte indique **ce qu'elle signifie**, sa **gravité** et **quoi vérifier**.

## 3. Le rapport, automatique et interactif

**Dès la fin des contrôles, AchatPC génère automatiquement un rapport HTML et l'ouvre dans votre
navigateur** (enregistré à côté du logiciel, nommé `Rapport_AchatPC_date_heure.html` ; si la clé USB
est en lecture seule, il est placé dans le dossier temporaire de Windows). Ce rapport est un
**tableau de bord interactif**, utilisable hors ligne :

- **état général en 5 niveaux** affiché en grand (Très mauvais → Mauvais → Acceptable → Bon →
  Très bon) avec **jauge de score** (0-100) et **tuiles de compteurs** colorées ;
- **filtres** : « Alertes seulement », **recherche plein texte**, déplier/replier tous les détails ;
- chaque contrôle est une **carte** colorée selon son statut, avec son détail technique repliable ;
- la **fiche technique compacte** (marque, modèle, processeur, RAM, stockage, graphique, batterie,
  système) avec un bouton **« Copier la fiche »** — pratique pour préparer une annonce ou comparer
  plusieurs PC ;
- un **dossier d'achat facultatif** : **prix demandé, devise** (€, $, £, CHF, DH, DA, DT, FCFA…),
  vendeur et commentaire — tout reste dans votre navigateur, rien n'est transmis ;
- la **check-list physique** avec un **curseur de 1 à 5 par point** (1 = très mauvais → 5 =
  excellent, 0 = non évalué) : la ligne se colore et s'anime, la note est **mémorisée** dans le
  navigateur, et les points importants (écran, ports, ventilation, chargeur) pèsent plus lourd
  dans le score ;
- le panneau **« Bilan complet & avis final »** se met à jour **en direct** avec vos curseurs :
  badge **PROVISOIRE (X/13)** qui passe en **FINAL** quand l'inspection est complète, score
  d'inspection, score global combiné (70 % automatique + 30 % inspection), **avis d'achat final**
  (Bon candidat / À négocier / À éviter / Bilan provisoire) ;
- si la note est **plafonnée** par un défaut grave alors que le score semble correct, une ligne
  l'explique clairement : *« Score brut : 64/100 — note plafonnée à « Mauvais » car au moins un
  défaut grave a été détecté… »* ;
- deux colonnes **« Ce qui bloque ou se négocie »** / **« Ce qui est bon »** nomment directement
  les défauts et les points OK (chaque élément est **cliquable** et amène à la carte ou à la ligne
  d'inspection concernée avec une surbrillance) ;
- en bas du tableau d'inspection, un **bandeau fixe** affiche le bilan en temps réel
  (provisoire/final + score) avec un bouton **« Voir le bilan mis à jour ↑ »** qui remonte au
  bilan en le mettant en évidence ;
- la section **« Prix, réparations et estimation »** adaptée à **votre profil d'achat**
  (Particulier / Revendeur / Pro-reconditionneur) :
  - **réparations avec payeur** : indiquez pour chaque ligne qui paie (acheteur, vendeur ou 50/50) —
    seule la part acheteur entre dans votre coût réel ;
  - **valeur de référence marché** : estimation automatique *(indicative, à calibrer)* ou votre
    propre référence (moyenne d'annonces locales), avec fourchette ± % réglable ;
  - **coût net réel** (prix demandé + réparations à votre charge), **offre maximum conseillée au
    vendeur** (marge et frais fixes pris en compte pour revendeur/pro) et **verdict** :
    BON PRIX / À NÉGOCIER (montant à demander) / TROP CHER (écart) ;
  - bouton **« Importer les défauts détectés »** : pré-remplit les réparations depuis les contrôles
    en échec et les points d'inspection notés 1 ou 2 ;
  - **devise** : FCFA sans décimales, €/$/£/CHF/DH/DA/DT avec 2 décimales — **aucune conversion
    automatique** : en cas de changement de devise, un choix explicite vous demande si les chiffres
    restent identiques ; si la devise n'est pas l'euro, la valeur auto est marquée « base calculée
    en € » pour éviter tout chiffre aberrant ;
- la section **« Avis IA »** apparaît uniquement si vous l'avez demandée depuis la fenêtre
  (bouton **🤖 Avis IA (en ligne)**, voir ci-dessous) ;
- dans le tableau d'inspection, un bouton **« ▶ Tester »** directement sur les lignes écran,
  clavier, pavé tactile, audio, micro et webcam ; à la fermeture du test, retour automatique à la
  ligne avec **focus sur le curseur 1–5** et badge « ✔ Test effectué à l'instant » (la note saisie
  n'est jamais effacée) ;
- les défauts listés dans le bilan et importés dans les réparations sont **dédupliqués par
  composant** (un même défaut repéré par le scan auto et l'inspection ne donne qu'une seule ligne,
  avec badge « Sources : Auto + Physique ») ;
- un bouton **Imprimer** intégré (les détails s'ouvrent automatiquement à l'impression ; utilisez
  « Enregistrer en PDF » de votre navigateur si besoin).

En bas de la fenêtre, les boutons permettent en plus :

- **Enregistrer le rapport TXT** — rapport lisible dans le Bloc-notes.
- **Enregistrer le rapport HTML** — rapport coloré, imprimable, avec la liste de contrôle physique.
- **Ouvrir le rapport / Ouvrir le dossier** — rouvrez le dernier rapport ou son dossier.
- **Copier la fiche technique** — copie les caractéristiques principales dans le presse-papiers.
- **Tester le clavier** — un clavier complet s'affiche à l'écran : appuyez sur chaque touche
  physique, elle devient **verte** si Windows la détecte. Une touche qui reste blanche alors que
  vous appuyez dessus est probablement morte. Le bouton « Copier le résultat » vous donne le
  décompte à recopier dans la note « Clavier » du rapport (disposition AZERTY détectée
  automatiquement, sinon QWERTY).
- **Avis IA (en ligne)** — **le seul bouton qui utilise Internet, et uniquement sur votre clic** :
  il envoie la fiche technique et le résumé des contrôles (jamais les numéros de série, jamais de
  donnée personnelle) à un assistant IA gratuit (Mistral ou OpenRouter, avec votre clé API
  gratuite personnelle) et renvoie : points de vigilance, questions à poser au vendeur,
  évaluation du prix demandé et verdict. Sans clic, AchatPC reste 100 % hors ligne.
- **Rapport batterie détaillé** — génère le rapport officiel de Windows (puissance d'origine, capacité
  actuelle, historique d'utilisation), à ouvrir dans un navigateur.
- **Inspection physique** — liste de contrôle à faire à la main (écran, clavier, ports, etc.).
- **Journal de diagnostic** — détail technique de ce qui n'a pas pu être lu, utile si vous demandez de l'aide.

La fenêtre principale affiche aussi en haut **l'état général avec son score**, un **résumé
« Points à vérifier »** (les alertes les plus importantes) et des **filtres + recherche** dans la
liste des contrôles (Tous / À surveiller / Problèmes / Indisponibles).

Par défaut, la boîte de dialogue propose d'enregistrer **à côté du logiciel** (par exemple sur la clé USB).
Vous pouvez choisir n'importe quel dossier. Les numéros de série sont **masqués par défaut** ; décochez la
case « Masquer les numéros de série » si vous souhaitez les faire apparaître dans le rapport.

## 4. Contrôles nécessitant l'administrateur (facultatif)

Trois informations demandent des droits élevés sur certaines machines : **activation de Windows**,
**Secure Boot**, **chiffrement BitLocker** et **détails SMART avancés des disques**. AchatPC les signale
par le statut violet « Droits requis » et poursuit tous les autres contrôles. Si vous le souhaitez,
cliquez sur **« Relancer en administrateur »** (une confirmation Windows s'affiche). Ce n'est pas obligatoire.

## 5. Inspection physique (indispensable)

Beaucoup de défauts d'occasion ne se voient pas dans Windows : AchatPC fournit donc une **liste de
contrôle physique** de 13 points, chacun noté avec un **curseur de 1 à 5** (1 = très mauvais,
2 = mauvais, 3 = moyen, 4 = bon, 5 = excellent ; 0 = non évalué) : écran, châssis, charnières,
clavier, pavé tactile, ports USB, sortie vidéo, audio, webcam, microphone, ventilation, chargeur,
batterie. Utilisez le bouton **« Tester le clavier »** de la fenêtre pour tester les touches une
par une. Le **bilan et l'avis d'achat final se recalculent en direct**, et « X points évalués sur
13 » s'affiche en haut du tableau. Les points les plus importants pèsent plus lourd que les
secondaires, et une note de 1 ou 2 sur un point important plafonne l'état général de la machine.

## 6. En cas de problème

- Si la fenêtre ne s'ouvre pas : ouvrez `LANCER_AchatPC.cmd`, un message explique l'erreur et la fenêtre reste ouverte.
- Si un contrôle échoue : le bouton **Journal de diagnostic** montre ce qui s'est passé, sans jargon inutile.
- Vous pouvez aussi lancer le mode console : ouvrez PowerShell dans le dossier et exécutez
  `powershell -NoProfile -ExecutionPolicy Bypass -File .\AchatPC.ps1 -SansInterface`.

## 7. Licences, crédits et marque blanche (revendeurs)

**Pour l'acheteur particulier : AchatPC est gratuit.** Les 5 premiers rapports par machine sont complets
(mode découverte). Ensuite, le diagnostic reste gratuit et complet, les rapports portent simplement un
filigrane « Établi avec AchatPC ».

**Pour les revendeurs, ateliers et acheteurs-revendeurs** : une licence débloque les **rapports en marque
blanche** — votre nom de boutique, votre contact et votre logo apparaissent en tête de chaque rapport remis
à vos clients, ce qui justifie votre prix de vente.

Fonctionnement :

1. Après votre paiement (carnet de 10, 25 ou 50 rapports), vous recevez un **jeton de licence** (une longue
   ligne commençant par `ACHATPC1.`).
2. Dans AchatPC, cliquez sur **🔑 Licence et boutique**, collez le jeton, cliquez **Activer la licence**.
3. Renseignez le **nom de votre boutique**, votre contact et éventuellement un logo (petite image) puis
   **Enregistrer la marque blanche**.
4. Chaque rapport généré consomme 1 crédit et porte votre marque. Un crédit = un diagnostic complet
   (plusieurs rapports d'un même diagnostic ne consomment qu'un crédit).

Le jeton est signé (RSA 2048) et vérifié **hors ligne** : aucun serveur, aucun compte, aucun Internet.
Le compteur est lié à l'empreinte de la machine (les 5 rapports gratuits sont comptés par machine).

Tarifs indicatifs (Afrique de l'Ouest) : carnet 10 = 5 000 FCFA · carnet 25 = 10 000 FCFA · carnet 50 = 17 500 FCFA.
Contact : votre revendeur AchatPC habituel.

## 8. Santé S.M.A.R.T. des disques (optionnel, façon CrystalDiskInfo)

AchatPC peut lire la **santé réelle des disques** (secteurs défectueux, usure SSD, température, heures
d'utilisation) via l'outil libre `smartctl` (smartmontools). Sans lui, l'outil utilise les informations
de Windows — déjà utiles, mais moins détaillées.

**Installation (une fois, par le vendeur)** :
1. Téléchargez smartmontools pour Windows (smartmontools.org) ou récupérez `smartctl.exe`.
2. Créez un sous-dossier `tools\smartctl\` à côté de `AchatPC.ps1` et copiez `smartctl.exe` dedans.
3. Relancez AchatPC **en administrateur** (bouton dédié) : la lecture S.M.A.R.T. bas niveau exige ces droits.

Ce qui change quand smartctl est présent :
- Le contrôle **Stockage** affiche la santé de chaque disque et le rapport HTML gagne des **cartes
  façon CrystalDiskInfo** : pastille d'état (Correct / Prudence / Mauvais), température, heures
  d'usage, allumages, usure/secteurs défectueux, et les attributs S.M.A.R.T. bruts dépliables.
- Alertes automatiques : secteurs réalloués, secteurs en attente ou incorrigibles, usure NVMe,
  blocs de réserve NVMe, température (HDD dès 50 °C, NVMe dès 55 °C), heures > 15 000 h.
- **Règle anti-masquage** : un seul disque en échec dégrade l'état général du PC.
- Les numéros de série restent masqués par défaut dans les rapports.

Si un disque résiste à la lecture (contrôleur RAID/USB), il passe proprement en « Indisponible »
après 10 secondes maximum — l'outil ne se bloque jamais.

## 9. Tests interactifs dans le rapport (clavier, écran, audio…)

En bas du rapport HTML, une barre **Tests interactifs** permet de vérifier certains composants
directement dans le navigateur, pendant ou après l'inspection :

| Test | Ce qu'il fait |
|---|---|
| ⌨ **Test clavier** | Clavier en **rangées physiques fidèles** (Échap/F1–F12, chiffres, AZERTYUIOP, QSDFGHJKLM, WXCVBN, espace + flèches) : chaque touche pressée passe au **vert** (détection sur le code physique, fiable pour les touches mortes et symboles). Sélecteur **AZERTY/QWERTY**, case **« Afficher le pavé numérique »**, bouton **Réinitialiser**, compteur « X / N touches détectées ». **Échap : 1 appui = touche testée ; 2 appuis rapides = fermer** — la progression est conservée à la fermeture. |
| 🖥 **Test écran** | Enchaînement blanc → noir → rouge → vert → bleu → gris → **damier** au clic, pour repérer pixels morts, taches et fuites de lumière. Bouton **Plein écran**. |
| 🖱 **Test pavé tactile** | Zone de tracé + compteurs de clics gauche, clic droit et molette. |
| 🔊 **Test audio** | Tonalité côté **gauche**, **centre**, **droite** : repère un haut-parleur muet ou grésillant. |
| 🎙 **Test micro** | Vumètre en direct (aucun enregistrement conservé). |
| 📷 **Test webcam** | Aperçu vidéo en direct (la caméra est libérée à la fermeture). |

À savoir :
- **Échap** ou le bouton rouge ferme la fenêtre de test et arrête caméra/micro.
- Le micro et la webcam nécessitent l'autorisation du navigateur ; certains navigateurs les
  refusent pour un fichier local — dans ce cas un message clair s'affiche.
- Un test réussi ici **valide le composant** : pas besoin de le refaire ailleurs.
- La barre n'apparaît pas à l'impression.

## 10. Fichiers du dossier

| Fichier | Rôle |
|---|---|
| `LANCER_AchatPC.cmd` | Le lanceur à double-cliquer. |
| `LANCER_VerifPC.cmd` | Ancien lanceur, conservé par compatibilité : il lance aussi AchatPC. |
| `AchatPC.ps1` | Le programme lui-même (ne pas modifier). |
| `LIRE_MOI.txt` | Démarrage rapide en 3 lignes. |
| `GUIDE_UTILISATION.md` | Ce guide. |
| `LIMITES_ET_STATUTS.md` | Ce que Windows permet (ou non) de lire, détail des statuts. |
| `TESTS_EFFECTUES.md` | Les tests réellement effectués pendant la création. |

AchatPC n'accède pas à Internet, n'installe rien, ne modifie rien au système et ne supprime aucune donnée.

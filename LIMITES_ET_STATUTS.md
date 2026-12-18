# VerifPC — Limites des contrôles et signification des statuts

## 1. Ce que Windows permet (ou non) de lire

VerifPC s'appuie uniquement sur ce que **Windows 10/11 expose déjà** (WMI/CIM, journaux d'événements,
applets système comme `powercfg`). Il n'installe aucun pilote. Conséquences :

| Information | Ce que VerifPC fait | Limite |
|---|---|---|
| Modèle, numéro de série, BIOS | Lus dans le BIOS via WMI | Le numéro de série est parfois vide ou générique (ex. « Default string ») selon le fabricant. |
| Processeur : nom, cœurs, fréquence | Lus via WMI | La température n'est presque jamais exposée par les pilotes grand public ; son absence n'est pas une panne. |
| Mémoire : modules, capacité, vitesse | Lus via WMI | Les **erreurs de barrettes** ne sont pas remontées par Windows : seul un test mémoire dédié (MemTest86 sur clé USB) peut en détecter. |
| Disques : santé SMART, type HDD/SSD/NVMe | Lus via le sous-système de stockage de Windows | Les détails SMART avancés (erreurs corrigées, température, usure) exigent souvent des droits administrateur et des pilotes fabricants. Le type HDD/SSD peut rester « non identifiable ». |
| Batterie : capacité d'origine vs actuelle, cycles | Lis via `powercfg /batteryreport` | Tous les fabricants ne renseignent pas le nombre de cycles ni la capacité nominale. |
| Carte graphique : modèle, pilote, résolution | Lus via WMI | La mémoire vidéo de plus de 4 Go est souvent plafonnée à 4 Go dans le compteur Windows (contourné par la lecture du registre quand il est disponible). |
| Réseau : adaptateurs Wi-Fi/Ethernet/Bluetooth | Lus via WMI / PnP | « Non connecté » est normal : VerifPC ne teste jamais Internet. |
| Arrêts inattendus, écrans bleus | Comptés dans le journal Système (30 derniers jours) | Un arrêt isolé peut venir d'une simple coupure de courant. Seule la répétition est alarmante. |
| Activation Windows, Secure Boot, BitLocker | Vérifiés quand les droits le permettent | Ces trois points nécessitent souvent des droits administrateur : VerifPC le signale au lieu d'échouer. |
| Comptes, mots de passe, verrous antivol | **Non vérifiables** depuis Windows | Les mots de passe BIOS/UEFI, les comptes Microsoft de l'ancien propriétaire et les verrous de gestion d'entreprise (MDM) doivent être vérifiés avec le vendeur (test de redémarrage complet). |
| État physique (écran, clavier, ports, bruits) | **Non automatisable** | D'où la liste de contrôle physique fournie dans le rapport. |

VerifPC n'effectue **aucun test destructif**, ne modifie rien, n'écrit sur le disque que le rapport que vous
demandez, et n'accède pas à Internet.

## 2. Les cinq statuts

| Statut | Signification exacte | Ce que vous devez faire |
|---|---|---|
| ✔ **Réussi** | Contrôle exécuté, rien d'anormal trouvé. | Rien. |
| ⚠ **À surveiller** | Un point mérite une vérification humaine. L'alerte dit laquelle. | Suivez les conseils de l'alerte devant le vendeur. |
| ✖ **Échec** | Un vrai problème a été détecté (ex. : disque défaillant, arrêts inattendus répétés). | Lisez la gravité dans l'alerte ; demandez une réparation ou renoncez. |
| ○ **Indisponible** | Windows n'a pas fourni l'information sur cette machine. **Ce n'est pas une panne.** | Ne la comptez pas comme un défaut ; si besoin, relancez en administrateur. |
| ▲ **Droits requis** | Le contrôle exige une exécution en administrateur. | Facultatif : bouton « Relancer en administrateur ». |

Règle générale : **plusieurs « À surveiller » ou un seul « Échec » = négocier ou renoncer ; des
« Indisponible » = normal** ; et l'inspection physique reste indispensable dans tous les cas.

## 3. Confidentialité

- Le rapport ne contient ni nom d'utilisateur, ni adresse IP, ni historique de navigation.
- Les numéros de série sont **masqués par défaut** (case cochée dans la fenêtre) ; décochez la case pour les inclure.
- Les rapports ne quittent jamais le PC/clé USB : aucune transmission n'existe dans le programme.

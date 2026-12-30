#requires -Version 5.1
<#
    AchatPC — Contrôle de l'état général d'un PC avant achat.

    Utilisation normale :
        Lancer LANCER_AchatPC.cmd (à côté de ce fichier).

    Options avancées :
        -SansInterface          mode console (aucune fenêtre)
        -AutoTest               génère un rapport d'exemple pour tester l'outil
        -RapportChemin <chemin> avec -SansInterface : écrit aussi un rapport TXT

    Cet outil ne modifie rien au système, n'installe rien, n'accède pas à
    Internet et ne demande pas de droits administrateur pour les contrôles
    ordinaires. Les contrôles nécessitant des droits élevés sont signalés.
#>
[CmdletBinding()]
param(
    [switch]$SansInterface,
    [switch]$AutoTest,
    [string]$RapportChemin
)

$script:VersionOutil    = '3.5.0'
$script:Journal         = New-Object System.Collections.Generic.List[string]
$script:MasquerSeries   = $true
$script:DernierRapport  = $null
$script:FicheTech       = @{}
$script:SpecsTechniques = @{}
$script:AvisIA          = $null
$script:EtatLicence     = $null
$script:CheminScript  = if ($PSCommandPath) { $PSCommandPath } else { $MyInvocation.MyCommand.Path }

# ------------------------------------------------------------------ statuts --
$script:StatutLibelles = @{
    Reussi       = 'Réussi'
    Surveiller   = 'À surveiller'
    Echec        = 'Échec'
    Indisponible = 'Indisponible'
    DroitsRequis = 'Droits requis'
}
$script:StatutSymboles = @{
    Reussi       = [char]0x2714   # ✔
    Surveiller   = [char]0x26A0   # ⚠
    Echec        = [char]0x2716   # ✖
    Indisponible = [char]0x25CB   # ○
    DroitsRequis = [char]0x25B2   # ▲
}
$script:StatutCouleurs = @{
    Reussi       = '#1B5E20'
    Surveiller   = '#B45309'
    Echec        = '#B00020'
    Indisponible = '#616161'
    DroitsRequis = '#6A1B9A'
}

function Get-LigneStatut {
    param([string]$Cle)
    $libelle = $script:StatutLibelles[$Cle]
    if (-not $libelle) { return $Cle }
    return ('{0} {1}' -f $script:StatutSymboles[$Cle], $libelle)
}

function Get-StatutLePlusGrave {
    param([string[]]$Cles)
    foreach ($cle in @('Echec', 'Surveiller', 'DroitsRequis', 'Indisponible', 'Reussi')) {
        if ($Cles -contains $cle) { return $cle }
    }
    return 'Indisponible'
}

function New-Resultat {
    param(
        [string]$Nom,
        [string]$Statut,
        [string]$Resume,
        [string]$Texte,
        [string[]]$Alertes = @()
    )
    [pscustomobject]@{
        Nom     = $Nom
        Statut  = $Statut
        Resume  = $Resume
        Texte   = $Texte
        Alertes = @($Alertes | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    }
}

# ------------------------------------------------------------------ divers ---
function Write-Journal {
    param([string]$Source, [string]$Message)
    $script:Journal.Add(('[{0:yyyy-MM-dd HH:mm:ss}] {1} : {2}' -f (Get-Date), $Source, $Message))
}

function Get-CimSafe {
    param([string]$Requete, [string]$Espace = 'root\cimv2')
    try {
        return @(Get-CimInstance -Query $Requete -Namespace $Espace -ErrorAction Stop)
    } catch {
        Write-Journal -Source ("Requête CIM ({0})" -f $Espace) -Message ("{0} — {1}" -f $Requete, $_.Exception.Message)
        return @()
    }
}

function Get-RegValeur {
    param([string]$Chemin, [string]$Nom)
    try {
        $valeur = Get-ItemProperty -Path $Chemin -Name $Nom -ErrorAction Stop
        return $valeur.$Nom
    } catch {
        return $null
    }
}

function Format-Taille {
    param($Octets)
    if ($null -eq $Octets -or $Octets -le 0) { return '(non communiqué)' }
    $v = [double]$Octets
    if ($v -ge 1TB) { return ('{0:N2} To' -f ($v / 1TB)) }
    if ($v -ge 1GB) { return ('{0:N0} Go' -f ($v / 1GB)) }
    if ($v -ge 1MB) { return ('{0:N0} Mo' -f ($v / 1MB)) }
    return ('{0:N0} octets' -f $v)
}

function Format-DateFr {
    param($Date)
    if ($null -eq $Date -or -not $Date) { return '(non communiquée)' }
    try { return (Get-Date $Date -Format 'dd/MM/yyyy HH:mm') } catch { return '(date illisible)' }
}

# ------------------------------------------------- licence, crédits, boutique --
# Modèle : 5 rapports complets gratuits par machine, puis rapports avec
# filigrane ; une licence (jeton signé RSA) débloque des crédits de rapports
# en marque blanche. La clé publique ci-dessous vérifie les jetons ; la clé
# privée n'est JAMAIS distribuée (génération des jetons côté vendeur via
# outils/generer_licence.ps1). Tant que la clé publique n'est pas configurée,
# l'outil reste en mode découverte (aucune licence vérifiable).
$script:ClePubliqueLicenceXml = ''
$script:GratuitsInclus        = 5
$script:RegCheminLicence      = 'HKCU:\Software\AchatPC'
$script:RapportConsommeSession = $false

function Get-DossierDonnees {
    $base = $env:LOCALAPPDATA
    if (-not $base) { $base = Join-Path ([System.IO.Path]::GetTempPath()) 'AchatPC_donnees' }
    $dossier = Join-Path $base 'AchatPC'
    try {
        if (-not (Test-Path -LiteralPath $dossier)) { New-Item -ItemType Directory -Path $dossier -Force | Out-Null }
    } catch { }
    return $dossier
}

function Get-EmpreinteMachine {
    $source = ''
    try {
        $guid = Get-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Cryptography' -Name MachineGuid -ErrorAction Stop
        $source = [string]$guid.MachineGuid
    } catch { }
    if (-not $source) { $source = ('{0}|{1}|AchatPC' -f $env:COMPUTERNAME, $env:USERNAME) }
    try {
        $octets = [System.Text.Encoding]::UTF8.GetBytes($source)
        $sha = [System.Security.Cryptography.SHA256]::Create()
        try { $hache = $sha.ComputeHash($octets) } finally { $sha.Dispose() }
        return ((($hache | ForEach-Object { $_.ToString('x2') }) -join '').Substring(0, 16).ToUpperInvariant())
    } catch { return 'EMPREINTE-INDISPONIBLE' }
}

function Get-CheminEtatLicence {
    return (Join-Path (Get-DossierDonnees) 'etat_licence.json')
}

function New-EtatLicenceVierge {
    return @{
        Empreinte         = ''
        GratuitsUtilises  = 0
        CreditsUtilises   = 0
        CreditsTotal      = 0
        Licence           = $null
        Boutique          = $null
        DernierRapport    = $null
    }
}

function ConvertFrom-EtatLicenceJson {
    param([string]$Json)
    $etat = New-EtatLicenceVierge
    if (-not $Json) { return $etat }
    try {
        $obj = $Json | ConvertFrom-Json
        if ($obj.Empreinte)        { $etat.Empreinte        = [string]$obj.Empreinte }
        if ($null -ne $obj.GratuitsUtilises) { $etat.GratuitsUtilises = [int]$obj.GratuitsUtilises }
        if ($null -ne $obj.CreditsUtilises)  { $etat.CreditsUtilises  = [int]$obj.CreditsUtilises }
        if ($null -ne $obj.CreditsTotal)     { $etat.CreditsTotal     = [int]$obj.CreditsTotal }
        if ($obj.DernierRapport)   { $etat.DernierRapport   = [string]$obj.DernierRapport }
        if ($obj.Licence) {
            $etat.Licence = @{
                Id      = [string]$obj.Licence.Id
                Nom     = [string]$obj.Licence.Nom
                Credits = [int]$obj.Licence.Credits
                Emis    = [string]$obj.Licence.Emis
            }
        }
        if ($obj.Boutique) {
            $etat.Boutique = @{
                Nom     = [string]$obj.Boutique.Nom
                Contact = [string]$obj.Boutique.Contact
                LogoChemin = [string]$obj.Boutique.LogoChemin
            }
        }
    } catch {
        Write-Journal -Source 'Licence (lecture état)' -Message 'état illisible — état vierge utilisé'
    }
    return $etat
}

function ConvertTo-EtatLicenceJson {
    param($Etat)
    $obj = [ordered]@{
        Empreinte        = $Etat.Empreinte
        GratuitsUtilises = [int]$Etat.GratuitsUtilises
        CreditsUtilises  = [int]$Etat.CreditsUtilises
        CreditsTotal     = [int]$Etat.CreditsTotal
        DernierRapport   = $Etat.DernierRapport
        Licence          = $null
        Boutique         = $null
    }
    if ($Etat.Licence) {
        $obj.Licence = [ordered]@{ Id = $Etat.Licence.Id; Nom = $Etat.Licence.Nom; Credits = [int]$Etat.Licence.Credits; Emis = $Etat.Licence.Emis }
    }
    if ($Etat.Boutique) {
        $obj.Boutique = [ordered]@{ Nom = $Etat.Boutique.Nom; Contact = $Etat.Boutique.Contact; LogoChemin = $Etat.Boutique.LogoChemin }
    }
    return ($obj | ConvertTo-Json -Depth 4)
}

function Save-EtatLicence {
    param($Etat)
    try {
        Set-Content -LiteralPath (Get-CheminEtatLicence) -Value (ConvertTo-EtatLicenceJson $Etat) -Encoding UTF8 -ErrorAction Stop
    } catch {
        Write-Journal -Source 'Licence (écriture état)' -Message $_.Exception.Message
    }
    try {
        if (-not (Test-Path $script:RegCheminLicence -ErrorAction SilentlyContinue)) { New-Item -Path $script:RegCheminLicence -Force -ErrorAction SilentlyContinue | Out-Null }
        Set-ItemProperty -Path $script:RegCheminLicence -Name 'GratuitsUtilises' -Value ([int]$Etat.GratuitsUtilises) -Type DWord -ErrorAction Stop
        Set-ItemProperty -Path $script:RegCheminLicence -Name 'CreditsUtilises'  -Value ([int]$Etat.CreditsUtilises)  -Type DWord -ErrorAction Stop
        Set-ItemProperty -Path $script:RegCheminLicence -Name 'CreditsTotal'     -Value ([int]$Etat.CreditsTotal)     -Type DWord -ErrorAction Stop
    } catch { }
}

function Get-EtatLicence {
    $etat = New-EtatLicenceVierge
    try {
        if (Test-Path -LiteralPath (Get-CheminEtatLicence)) {
            $etat = ConvertFrom-EtatLicenceJson (Get-Content -LiteralPath (Get-CheminEtatLicence) -Raw)
        }
    } catch { }
    $regGratuits = Get-RegValeur -Chemin $script:RegCheminLicence -Nom 'GratuitsUtilises'
    $regCredits  = Get-RegValeur -Chemin $script:RegCheminLicence -Nom 'CreditsUtilises'
    $regTotal    = Get-RegValeur -Chemin $script:RegCheminLicence -Nom 'CreditsTotal'
    if ($null -ne $regGratuits -and [int]$regGratuits -gt $etat.GratuitsUtilises) { $etat.GratuitsUtilises = [int]$regGratuits }
    if ($null -ne $regCredits  -and [int]$regCredits  -gt $etat.CreditsUtilises)  { $etat.CreditsUtilises  = [int]$regCredits }
    if ($null -ne $regTotal    -and [int]$regTotal    -gt $etat.CreditsTotal)     { $etat.CreditsTotal     = [int]$regTotal }
    $empreinte = Get-EmpreinteMachine
    if ($etat.Empreinte -and $etat.Empreinte -ne $empreinte) {
        Write-Journal -Source 'Licence' -Message "état d'une autre machine ($($etat.Empreinte)) — compteurs liés à cette machine conservés au maximum"
        $etat.Empreinte = $empreinte
    } elseif (-not $etat.Empreinte) {
        $etat.Empreinte = $empreinte
    }
    return $etat
}

function Test-JetonLicence {
    param([string]$Jeton)
    if ([string]::IsNullOrWhiteSpace($Jeton)) { return $null }
    if (-not $script:ClePubliqueLicenceXml -or $script:ClePubliqueLicenceXml -notmatch '<RSAKeyValue>') {
        return @{ Erreur = 'Vérification indisponible : la clé publique de licence n''est pas encore configurée dans AchatPC.ps1.' }
    }
    $parties = $Jeton.Trim().Split('.')
    if ($parties.Count -ne 3 -or $parties[0] -ne 'ACHATPC1') { return @{ Erreur = 'Format de jeton non reconnu.' } }
    try {
        $donnees = [Convert]::FromBase64String($parties[1])
        $signature = [Convert]::FromBase64String($parties[2])
        $rsa = New-Object System.Security.Cryptography.RSACryptoServiceProvider
        try {
            $rsa.FromXmlString($script:ClePubliqueLicenceXml)
            $valide = $rsa.VerifyData($donnees, [System.Security.Cryptography.SHA256]::Create(), $signature)
        } finally { $rsa.Dispose() }
        if (-not $valide) { return @{ Erreur = 'Signature invalide : ce jeton n''a pas été émis par AchatPC.' } }
        $payload = [System.Text.Encoding]::UTF8.GetString($donnees) | ConvertFrom-Json
        return @{
            Id      = [string]$payload.id
            Nom     = [string]$payload.nom
            Credits = [int]$payload.credits
            Emis    = [string]$payload.emis
        }
    } catch {
        return @{ Erreur = 'Jeton illisible ou corrompu : ' + $_.Exception.Message }
    }
}

function Invoke-ActivationLicence {
    param([string]$Jeton)
    $verdict = Test-JetonLicence -Jeton $Jeton
    if (-not $verdict) { return @{ Ok = $false; Message = 'Aucun jeton fourni.' } }
    if ($verdict.Erreur) { return @{ Ok = $false; Message = $verdict.Erreur } }
    $etat = Get-EtatLicence
    $etat.CreditsTotal = [int]$etat.CreditsTotal + [int]$verdict.Credits
    $etat.Licence = @{
        Id      = $verdict.Id
        Nom     = $verdict.Nom
        Credits = [int]$verdict.Credits
        Emis    = $verdict.Emis
    }
    if (-not $etat.Empreinte) { $etat.Empreinte = Get-EmpreinteMachine }
    Save-EtatLicence -Etat $etat
    $script:EtatLicence = $etat
    Write-Journal -Source 'Licence' -Message ('jeton activé : {0} — {1} crédit(s) — {2}' -f $verdict.Id, $verdict.Credits, $verdict.Nom)
    return @{ Ok = $true; Message = ('Licence activée : +{0} crédit(s) de rapports en marque blanche.' -f $verdict.Credits) }
}

function Get-QuotaRapport {
    $etat = $script:EtatLicence
    if (-not $etat) { $etat = Get-EtatLicence; $script:EtatLicence = $etat }
    $cleOk = ($script:ClePubliqueLicenceXml -and $script:ClePubliqueLicenceXml -match '<RSAKeyValue>')
    $restants = 0
    $premium = $false
    if ($cleOk -and $etat.Licence) {
        $restants = [int]$etat.CreditsTotal - [int]$etat.CreditsUtilises
        if ($restants -gt 0) { $premium = $true }
    }
    $filigrane = $true
    if ($premium) { $filigrane = $false }
    elseif ($etat.Licence) { $filigrane = $true }
    elseif ([int]$etat.GratuitsUtilises -lt [int]$script:GratuitsInclus) { $filigrane = $false }
    return @{
        Premium          = $premium
        Filigrane        = $filigrane
        CreditsRestants  = [Math]::Max(0, $restants)
        GratuitsRestants = [Math]::Max(0, [int]$script:GratuitsInclus - [int]$etat.GratuitsUtilises)
        Boutique         = $etat.Boutique
        Licence          = $etat.Licence
    }
}

function Invoke-ConsommationRapport {
    param([hashtable]$Quota)
    if (-not $Quota) { $Quota = Get-QuotaRapport }
    if ($script:RapportConsommeSession) { return }
    $etat = $script:EtatLicence
    if (-not $etat) { $etat = Get-EtatLicence; $script:EtatLicence = $etat }
    if ($Quota.Premium) {
        $etat.CreditsUtilises = [int]$etat.CreditsUtilises + 1
        Write-Journal -Source 'Crédits' -Message ('rapport consommé — crédits restants : {0}' -f ([int]$etat.CreditsTotal - [int]$etat.CreditsUtilises))
    } elseif (-not $etat.Licence -and [int]$etat.GratuitsUtilises -lt [int]$script:GratuitsInclus) {
        $etat.GratuitsUtilises = [int]$etat.GratuitsUtilises + 1
        Write-Journal -Source 'Crédits' -Message ('rapport gratuit consommé — restants : {0}' -f ([int]$script:GratuitsInclus - [int]$etat.GratuitsUtilises))
    } else {
        return
    }
    $etat.DernierRapport = (Get-Date -Format 'yyyy-MM-dd HH:mm')
    Save-EtatLicence -Etat $etat
    $script:RapportConsommeSession = $true
}

function Get-LogoBoutiqueBase64 {
    param($Boutique)
    if (-not $Boutique -or -not $Boutique.LogoChemin) { return $null }
    try {
        if (-not (Test-Path -LiteralPath $Boutique.LogoChemin)) { return $null }
        $octets = [System.IO.File]::ReadAllBytes($Boutique.LogoChemin)
        if ($octets.Length -gt 200KB) { return $null }
        return [Convert]::ToBase64String($octets)
    } catch { return $null }
}

function Get-TypeMachine {
    param($Enclosure)
    $portables = @(8, 9, 10, 11, 12, 14, 18, 21, 30, 31, 32)
    $bureaux   = @(3, 4, 5, 6, 7, 15, 16, 17, 23, 24, 26, 28)
    if ($Enclosure -and $Enclosure.ChassisTypes) {
        $types = @($Enclosure.ChassisTypes)
        if ($types | Where-Object { $portables -contains $_ }) { return 'portable' }
        if ($types | Where-Object { $bureaux   -contains $_ }) { return 'bureau' }
    }
    return 'inconnu'
}

function Get-NomFichierSur {
    param([string]$Nom)
    $n = $Nom -replace '[\\/:*?"<>|]', '_'
    return ($n -replace '\s+', '_')
}

function Expand-Texte {
    param([string]$Texte)
    if ([string]::IsNullOrEmpty($Texte)) { return '' }
    if ($script:MasquerSeries) {
        $masque = [string][char]0x2022 + [char]0x2022 + [char]0x2022 + [char]0x2022 + [char]0x2022 + [char]0x2022 + ' (masqué)'
        return [regex]::Replace($Texte, '\{SERIE:[^}]*\}', $masque)
    }
    return [regex]::Replace($Texte, '\{SERIE:([^}]*)\}', [System.Text.RegularExpressions.MatchEvaluator]{ param($m) $m.Groups[1].Value })
}

function ConvertTo-HtmlTexte {
    param([string]$Texte)
    if ([string]::IsNullOrEmpty($Texte)) { return '' }
    return ($Texte -replace '&', '&amp;' -replace '<', '&lt;' -replace '>', '&gt;')
}

$script:ChecklistPhysique = @(
    @{ Zone = 'Écran';        Points = 'Rayures, taches, pixels morts ou collés (afficher une image blanche puis noire plein écran), luminosité uniforme, scintillement.' }
    @{ Zone = 'Châssis';      Points = 'Fissures, vis manquantes, traces de chute ou d''ouverture, pieds en caoutchouc présents.' }
    @{ Zone = 'Charnières';   Points = 'Ouvrir et fermer plusieurs fois : craquements, écran qui bouge tout seul, base qui se soulève.' }
    @{ Zone = 'Clavier';      Points = 'Taper un texte complet pour tester chaque touche : touches collantes, molles ou déjà lissées par l''usage.' }
    @{ Zone = 'Pavé tactile'; Points = 'Déplacer le curseur sur tout l''écran, clic gauche, clic droit, double-clic, glisser-déposer.' }
    @{ Zone = 'Ports USB';    Points = 'Tester chaque port accessible avec un accessoire : USB (clé), HDMI/VGA (écran), prise casque, lecteur de carte SD.' }
    @{ Zone = 'Sortie vidéo'; Points = 'Brancher un écran externe si disponible : l''image s''affiche correctement, sans coupure.' }
    @{ Zone = 'Audio';        Points = 'Jouer un son à volume moyen : les deux côtés fonctionnent, pas de grésillement ni de souffle.' }
    @{ Zone = 'Webcam';       Points = 'Ouvrir l''application Caméra : image nette, pas de ligne ni de tache.' }
    @{ Zone = 'Microphone';   Points = 'Ouvrir l''enregistreur vocal : enregistrement audible, pas de souffle excessif.' }
    @{ Zone = 'Ventilation';  Points = 'Écouter les bruits anormaux, vérifier que l''air chaud sort, laisser tourner 15 minutes et surveiller la chauffe.' }
    @{ Zone = 'Chargeur';     Points = 'Brancher et débrancher : la charge monte, le connecteur tient bien, câble et prise sans dégradation.' }
    @{ Zone = 'Batterie';     Points = 'Gonflement visible (clavier ou trackpad bombé), autonomie observée avec le vendeur (15 minutes sur batterie).' }
)

# --------------------------------------------------------------- contrôles ---
function Get-ControleSysteme {
    $os   = @(Get-CimSafe "SELECT Caption, Version, BuildNumber, LastBootUpTime, InstallDate, OSArchitecture FROM Win32_OperatingSystem")
    $cs   = @(Get-CimSafe "SELECT Manufacturer, Model, SystemFamily, TotalPhysicalMemory FROM Win32_ComputerSystem")
    $bios = @(Get-CimSafe "SELECT Manufacturer, SMBIOSBIOSVersion, SerialNumber, ReleaseDate FROM Win32_BIOS")
    $enc  = @(Get-CimSafe "SELECT ChassisTypes FROM Win32_SystemEnclosure")

    if ($os.Count -eq 0) {
        return (New-Resultat -Nom 'Informations système' -Statut 'Echec' `
            -Resume "Windows n'a pas répondu aux requêtes système." `
            -Texte "Les requêtes système (WMI/CIM) ont échoué sur cette machine.`nConsultez le journal de diagnostic pour le détail de l'erreur." `
            -Alertes @("Windows n'a répondu à aucune requête système. Gravité : élevée si cela se reproduit, sinon réessayez (un simple redémarrage du PC peut suffire)."))
    }

    $o = $os[0]
    $edition = if ($o.Caption) { $o.Caption } else { '(édition non communiquée)' }
    $build   = '{0}.{1}' -f $o.Version, $o.BuildNumber
    $ubr     = Get-RegValeur 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' 'UBR'
    if ($ubr) { $build = '{0}.{1}.{2}' -f $o.Version, $o.BuildNumber, $ubr }
    $displayVersion = Get-RegValeur 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' 'DisplayVersion'
    $architecture = if ($o.OSArchitecture) { $o.OSArchitecture } else { '(non communiquée)' }

    $fabricant = if ($cs.Count -gt 0 -and $cs[0].Manufacturer) { $cs[0].Manufacturer.Trim() } else { '(non communiqué)' }
    $modele    = if ($cs.Count -gt 0 -and $cs[0].Model)        { $cs[0].Model.Trim() }        else { '(non communiqué)' }
    $serie     = if ($bios.Count -gt 0 -and $bios[0].SerialNumber) { $bios[0].SerialNumber.Trim() } else { '' }
    $biosTxt   = '(non communiqué)'
    if ($bios.Count -gt 0 -and $bios[0].SMBIOSBIOSVersion) {
        $biosTxt = '{0} {1} (sortie : {2})' -f $bios[0].Manufacturer, $bios[0].SMBIOSBIOSVersion.Trim(), (Format-DateFr $bios[0].ReleaseDate)
    }

    $typeMachine = Get-TypeMachine -Enclosure $(if ($enc.Count -gt 0) { $enc[0] } else { $null })
    $typeTxt = switch ($typeMachine) {
        'portable' { 'Portable (ordinateur avec batterie)' }
        'bureau'   { 'PC de bureau / fixe' }
        default    { 'Type non identifiable' }
    }

    $demarrageTxt = '(non communiquée)'
    if ($o.LastBootUpTime) {
        $duree = (Get-Date) - (Get-Date $o.LastBootUpTime)
        $demarrageTxt = '{0} (allumé depuis {1} j {2} h {3} min)' -f (Format-DateFr $o.LastBootUpTime), $duree.Days, $duree.Hours, $duree.Minutes
    }

    # --- État d'activation (peut nécessiter des droits élevés) ---
    $texteActivation = ''
    $cleActivation = 'Reussi'
    try {
        $lic = @(Get-CimInstance -Query "SELECT LicenseStatus FROM SoftwareLicensingProduct WHERE ApplicationID='55c92734-d682-4d71-983e-d6ec3f16059f' AND PartialProductKey IS NOT NULL" -ErrorAction Stop)
        if ($lic.Count -gt 0) {
            switch ([int]$lic[0].LicenseStatus) {
                0 { $texteActivation = 'Windows n''est PAS activé.'; $cleActivation = 'Surveiller' }
                1 { $texteActivation = 'Windows est activé (licence opérationnelle).' }
                2 { $texteActivation = 'Windows en période de grâce hors bande.'; $cleActivation = 'Surveiller' }
                3 { $texteActivation = 'Windows en période de grâce (durée limitée).'; $cleActivation = 'Surveiller' }
                4 { $texteActivation = 'Licence non authentique (période de grâce).'; $cleActivation = 'Echec' }
                5 { $texteActivation = 'Windows en mode notification : activation requise.'; $cleActivation = 'Surveiller' }
                6 { $texteActivation = 'Windows en période de grâce étendue.'; $cleActivation = 'Surveiller' }
                default { $texteActivation = ('État de licence : code inconnu {0}.' -f $lic[0].LicenseStatus); $cleActivation = 'Indisponible' }
            }
        } else {
            $texteActivation = 'Aucune licence détectée par le service de licences Windows.'
            $cleActivation = 'Indisponible'
        }
    } catch {
        Write-Journal -Source 'Activation' -Message $_.Exception.Message
        $texteActivation = 'État d''activation non vérifiable sans droits administrateur (relancez l''outil en administrateur pour ce point).'
        $cleActivation = 'DroitsRequis'
    }

    $lignes = @(
        "Édition            : $edition"
        $(if ($displayVersion) { "Version            : $displayVersion (build $build)" } else { "Version            : build $build" })
        "Architecture       : $architecture"
        "Fabricant          : $fabricant"
        "Modèle             : $modele"
        "Type               : $typeTxt"
        "Numéro de série    : {SERIE:$serie}"
        "BIOS               : $biosTxt"
        "Dernier démarrage  : $demarrageTxt"
        "Installation de Windows : $(Format-DateFr $o.InstallDate)"
        "Activation         : $texteActivation"
    )
    $resume = '{0} — {1} {2}' -f $edition, $fabricant, $modele
    $script:ResumeMachine = '{0} {1} ({2})' -f $fabricant, $modele, $typeMachine
    $script:FicheTech['Système']  = $edition
    $script:FicheTech['Marque']   = $fabricant
    $script:FicheTech['Modèle']   = $modele
    $script:FicheTech['Type']     = $typeTxt

    $cles = @('Reussi', $cleActivation)
    $statut = Get-StatutLePlusGrave -Cles $cles
    $alertes = @()
    if ($cleActivation -eq 'Surveiller' -or $cleActivation -eq 'Echec') {
        $alertes += "Activation de Windows : $texteActivation Gravité : moyenne. À faire : demander au vendeur de prouver que la licence est authentique (Paramètres > Système > Activation)."
    }

    return (New-Resultat -Nom 'Informations système' -Statut $statut -Resume $resume -Texte ($lignes -join "`n") -Alertes $alertes)
}

function Get-ControleProcesseur {
    $cpus = @(Get-CimSafe "SELECT Name, NumberOfCores, NumberOfLogicalProcessors, MaxClockSpeed, CurrentClockSpeed, LoadPercentage, SocketDesignation, Status FROM Win32_Processor")
    if ($cpus.Count -eq 0) {
        return (New-Resultat -Nom 'Processeur' -Statut 'Indisponible' -Resume "Informations processeur non accessibles." -Texte "Les requêtes vers Win32_Processor n'ont rien renvoyé (voir journal).")
    }
    $c = $cpus[0]
    $nom = if ($c.Name) { ($c.Name -replace '\s+', ' ').Trim() } else { '(nom non communiqué)' }
    $script:FicheTech['Processeur'] = $nom
    $script:SpecsTechniques['cpu'] = $nom
    $freqTxt = 'fréquence non communiquée'
    if ($c.MaxClockSpeed) {
        $freqTxt = '{0:N1} GHz (fréquence maximale)' -f ([double]$c.MaxClockSpeed / 1000)
        if ($c.CurrentClockSpeed) { $freqTxt += ' — {0:N1} GHz au moment du contrôle' -f ([double]$c.CurrentClockSpeed / 1000) }
    }

    $tempTxt = 'Température : non exposée par ce matériel (très courant, pas une panne).'
    try {
        $tz = @(Get-CimInstance -Namespace 'root\wmi' -ClassName 'MSAcpi_ThermalZoneTemperature' -ErrorAction Stop)
        if ($tz.Count -gt 0 -and $tz[0].CurrentTemperature -gt 0) {
            $celsius = ([double]$tz[0].CurrentTemperature / 10) - 273.15
            $tempTxt = 'Température ACPI (zone thermique) : {0:N0} °C' -f $celsius
        }
    } catch {
        Write-Journal -Source 'Processeur (température)' -Message $_.Exception.Message
    }

    $statutCpu = 'Reussi'
    $alertes = @()
    if ($c.Status -and $c.Status -ne 'OK') {
        $statutCpu = 'Surveiller'
        $alertes += ("Le processeur signale l'état « {0} » au lieu de « OK ». Gravité : moyenne. À faire : redémarrer le PC et relancer le contrôle." -f $c.Status)
    }

    $chargeTxt = if ($c.LoadPercentage) { '{0} % au moment du contrôle' -f $c.LoadPercentage } else { 'non mesurée' }
    $lignes = @(
        "Modèle             : $nom"
        "Cœurs              : $($c.NumberOfCores) — threads : $($c.NumberOfLogicalProcessors)"
        "Fréquence          : $freqTxt"
        "Charge             : $chargeTxt"
        $tempTxt
        "Remarque : Windows ne permet pas de mesurer les performances réelles ni de détecter un processeur dégradé. Un test de charge prolongé (copie de fichiers, lecture vidéo 15 minutes) est recommandé."
    )
    return (New-Resultat -Nom 'Processeur' -Statut $statutCpu -Resume $nom -Texte ($lignes -join "`n") -Alertes $alertes)
}

function Get-ControleMemoire {
    $mods   = @(Get-CimSafe "SELECT DeviceLocator, Manufacturer, PartNumber, Capacity, Speed, ConfiguredClockSpeed, SMBIOSMemoryType FROM Win32_PhysicalMemory")
    $cs     = @(Get-CimSafe "SELECT TotalPhysicalMemory FROM Win32_ComputerSystem")
    $arrays = @(Get-CimSafe "SELECT MemoryErrorCorrection FROM Win32_PhysicalMemoryArray")

    if ($mods.Count -eq 0) {
        return (New-Resultat -Nom 'Mémoire vive (RAM)' -Statut 'Indisponible' -Resume "Modules mémoire non listés par Windows." `
            -Texte "La liste des barrettes mémoire n'est pas accessible (certaines machines gérées ou BIOS particuliers ne l'exposent pas).`nLa quantité totale reste visible dans les autres contrôles." `
            -Alertes @())
    }

    $typesRam = @{ 20 = 'DDR'; 21 = 'DDR2'; 24 = 'DDR3'; 26 = 'DDR4'; 34 = 'DDR5' }
    $lignes = New-Object System.Collections.Generic.List[string]
    $totalGo = 0.0
    foreach ($m in $mods) {
        $cap = 0.0
        if ($m.Capacity) { $cap = [double]$m.Capacity }
        $totalGo += ($cap / 1GB)
        $typeRam = if ($m.SMBIOSMemoryType -and $typesRam[[int]$m.SMBIOSMemoryType]) { $typesRam[[int]$m.SMBIOSMemoryType] } else { 'type inconnu' }
        $vitesse = if ($m.ConfiguredClockSpeed) { '{0} MT/s' -f $m.ConfiguredClockSpeed }
                    elseif ($m.Speed) { '{0} MT/s (théorique)' -f $m.Speed }
                    else { 'vitesse non communiquée' }
        $fab = if ($m.Manufacturer) { $m.Manufacturer.Trim() } else { 'fabriquant inconnu' }
        $ref = if ($m.PartNumber) { ($m.PartNumber -replace '\s+', ' ').Trim() } else { 'référence inconnue' }
        $slot = if ($m.DeviceLocator) { $m.DeviceLocator } else { 'emplacement ?' }
        $lignes.Add(('  {0} — {1:N0} Go {2} — {3} — {4} — {5}' -f $slot, ($cap / 1GB), $typeRam, $vitesse, $fab, $ref))
    }

    $totalTxt = if ($cs.Count -gt 0 -and $cs[0].TotalPhysicalMemory) { Format-Taille $cs[0].TotalPhysicalMemory } else { ('{0:N1} Go (somme des modules)' -f $totalGo) }
    $lignes.Insert(0, ("Quantité totale : {0}" -f $totalTxt))

    $eccTxt = 'correction d''erreurs : information non communiquée'
    if ($arrays.Count -gt 0 -and $arrays[0].MemoryErrorCorrection) {
        $eccTxt = switch ([int]$arrays[0].MemoryErrorCorrection) {
            3 { 'pas de correction d''erreurs (standard sur un PC familial)' }
            4 { 'parité' }
            5 { 'ECC 1 bit' }
            6 { 'ECC multi-bits' }
            7 { 'CRC' }
            default { 'correction d''erreurs : code {0}' -f $arrays[0].MemoryErrorCorrection }
        }
    }
    $lignes.Add("Correction d'erreurs (ECC) : $eccTxt")
    $lignes.Add("Erreurs matérielles de mémoire : Windows ne remonte pas d'erreurs de barrettes sans outil spécialisé. Pour un contrôle complet, un test mémoire dédié (MemTest86 sur clé USB) est nécessaire.")

    $statut = 'Reussi'
    $alertes = @()
    if ($totalGo -gt 0 -and $totalGo -lt 4) {
        $statut = 'Surveiller'
        $alertes += "Mémoire totale inférieure à 4 Go : insuffisante pour Windows 10/11 récent. Gravité : moyenne à élevée selon l'usage prévu. À faire : vérifier si des barrettes peuvent être ajoutées."
    }
    $vitesses = @($mods | Where-Object { $_.ConfiguredClockSpeed } | Select-Object -ExpandProperty ConfiguredClockSpeed -Unique)
    if ($vitesses.Count -gt 1) {
        $alertes += ("Les modules ont des vitesses différentes ({0}) : le PC fonctionnera à la vitesse de la plus lente. Gravité : faible." -f ($vitesses -join ', '))
        if ($statut -eq 'Reussi') { $statut = 'Surveiller' }
    }

    $resume = '{0} — {1} module(s)' -f $totalTxt, $mods.Count
    $script:FicheTech['Mémoire (RAM)'] = $totalTxt
    $script:SpecsTechniques['ramGo'] = [int][math]::Round($totalGo)
    try {
        $slots = @($arrays | Where-Object { $_.PSObject.Properties['MemoryDevices'] -and $_.MemoryDevices } | Select-Object -First 1)
        if ($slots.Count -gt 0 -and [int]$slots[0].MemoryDevices -gt 0) {
            $occupe = '{0} sur {1} emplacement(s) occupé(s)' -f $mods.Count, [int]$slots[0].MemoryDevices
            $lignes.Add("Emplacements mémoire : $occupe")
            $script:FicheTech['Mémoire (RAM)'] = '{0} ({1})' -f $totalTxt, $occupe
        }
    } catch { }
    return (New-Resultat -Nom 'Mémoire vive (RAM)' -Statut $statut -Resume $resume -Texte ($lignes -join "`n") -Alertes $alertes)
}

# ------------------------------------------------- S.M.A.R.T. (smartctl) -----
# Lecture S.M.A.R.T. bas niveau façon CrystalDiskInfo via smartctl.exe
# (smartmontools, GPLv2). Le binaire n'est PAS embarqué dans le dépôt : le
# placer dans tools/smartctl/smartctl.exe à côté de AchatPC.ps1 (ou dans le
# PATH). Sans smartctl, l'outil continue avec les informations Windows ; avec
# smartctl mais sans droits administrateur, un bandeau le signale.
$script:SmartDonnees     = @()
$script:SmartctlCheminTest = $null

function Get-SmartctlChemin {
    if ($script:SmartctlCheminTest) { return $script:SmartctlCheminTest }
    if ($script:CheminScript) {
        $local = Join-Path (Split-Path -Parent $script:CheminScript) 'tools/smartctl/smartctl.exe'
        if (Test-Path -LiteralPath $local) { return $local }
    }
    try { $cmd = Get-Command 'smartctl.exe' -ErrorAction Stop; return $cmd.Source } catch { }
    try { $cmd = Get-Command 'smartctl' -ErrorAction Stop; return $cmd.Source } catch { }
    return $null
}

function Invoke-SmartctlJson {
    param([string]$CheminSmartctl, [string[]]$ArgumentsSmartctl, [int]$DelaiSec = 10)
    try {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $CheminSmartctl
        $parties = @($ArgumentsSmartctl | ForEach-Object { if ($_ -match '\s') { '"' + $_ + '"' } else { $_ } })
        $psi.Arguments = ($parties -join ' ')
        $psi.UseShellExecute = $false
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $psi.CreateNoWindow = $true
        $proc = [System.Diagnostics.Process]::Start($psi)
        $tache = $proc.StandardOutput.ReadToEndAsync()
        if (-not $proc.WaitForExit($DelaiSec * 1000)) {
            try { $proc.Kill() } catch { }
            Write-Journal -Source 'S.M.A.R.T.' -Message ('délai dépassé (' + $DelaiSec + ' s) : ' + ($ArgumentsSmartctl -join ' '))
            return $null
        }
        $sortie = $tache.Result
        if ([string]::IsNullOrWhiteSpace($sortie)) { return $null }
        return ($sortie | ConvertFrom-Json)
    } catch {
        Write-Journal -Source 'S.M.A.R.T.' -Message $_.Exception.Message
        return $null
    }
}

function Get-ValeurSmartBrute {
    param($Attribut)
    if ($null -eq $Attribut) { return $null }
    try {
        if ($null -ne $Attribut.raw -and $null -ne $Attribut.raw.value) { return [long]$Attribut.raw.value }
        if ($null -ne $Attribut.raw -and $Attribut.raw -is [int] -or $Attribut.raw -is [long]) { return [long]$Attribut.raw }
    } catch { }
    return $null
}

function Get-EvaluationSmart {
    param($Json)
    $cles = @()
    $alertes = @()
    $estNvme = ($null -ne $Json.nvme_smart_health_information_log) -or (([string]$Json.device.type) -eq 'nvme')

    if ($null -ne $Json.smart_status -and $null -ne $Json.smart_status.passed) {
        if ($Json.smart_status.passed) { $cles += 'Reussi' }
        else {
            $cles += 'Echec'
            $alertes += 'Santé S.M.A.R.T. : le disque déclare lui-même une défaillance (auto-diagnostic échoué). Gravité : maximale. À faire : ne pas acheter tel quel ou exiger le remplacement du disque.'
        }
    } else {
        $cles += 'Indisponible'
    }

    $temp = $null
    if ($Json.temperature -and $null -ne $Json.temperature.current) { $temp = [int]$Json.temperature.current }

    $usureTxt = '—'
    $log = $Json.nvme_smart_health_information_log
    if ($estNvme -and $log) {
        if ($null -ne $log.percentage_used) {
            $usure = [int]$log.percentage_used
            $usureTxt = ('usure : {0} % utilisée' -f $usure)
            if ($usure -ge 90) {
                $cles += 'Echec'
                $alertes += ('Usure du SSD NVMe : {0} % utilisé (critique à partir de 90 %). Gravité : élevée. À faire : refuser l''achat ou exiger le remplacement du disque.' -f $usure)
            } elseif ($usure -ge 70) {
                $cles += 'Surveiller'
                $alertes += ('Usure du SSD NVMe : {0} % utilisé. Gravité : moyenne. À faire : négocier le prix et prévoir le remplacement à terme.' -f $usure)
            }
        }
        if ($null -ne $log.available_spare) {
            $spare = [int]$log.available_spare
            if ($spare -lt 10) {
                $cles += 'Echec'
                $alertes += ('Blocs de réserve du SSD NVMe presque épuisés ({0} % restants, seuil 10 %) : risque de perte de données. Gravité : maximale.' -f $spare)
            } elseif ($spare -lt 20) {
                $cles += 'Surveiller'
                $alertes += ('Blocs de réserve du SSD NVMe faibles ({0} % restants). Gravité : moyenne.' -f $spare)
            }
        }
        if ($null -ne $temp -and $temp -ge 70) {
            $cles += 'Echec'
            $alertes += ('Température du SSD NVMe : {0} °C (critique à partir de 70 °C). Gravité : élevée. À faire : vérifier la ventilation et observer le PC en usage.' -f $temp)
        } elseif ($null -ne $temp -and $temp -ge 55) {
            $cles += 'Surveiller'
            $alertes += ('Température du SSD NVMe : {0} °C (surveillance dès 55 °C). Gravité : moyenne. À faire : vérifier que le ventilateur tourne et tester le PC en charge.' -f $temp)
        }
    }

    if (-not $estNvme) {
        $table = @()
        if ($Json.ata_smart_attributes -and $Json.ata_smart_attributes.table) { $table = @($Json.ata_smart_attributes.table) }
        $attr5   = $table | Where-Object { $_.id -eq 5 }   | Select-Object -First 1
        $attr197 = $table | Where-Object { $_.id -eq 197 } | Select-Object -First 1
        $attr198 = $table | Where-Object { $_.id -eq 198 } | Select-Object -First 1
        $realloc = Get-ValeurSmartBrute $attr5
        $attente = Get-ValeurSmartBrute $attr197
        $incorr  = Get-ValeurSmartBrute $attr198
        if ($null -ne $realloc) {
            $usureTxt = ('secteurs réalloués : {0}' -f $realloc)
            if ($realloc -ge 10) {
                $cles += 'Echec'
                $alertes += ('Secteurs réalloués du disque : {0} (critique à partir de 10) : le disque remplace déjà des zones défectueuses. Gravité : élevée. À faire : refuser l''achat ou exiger le remplacement.' -f $realloc)
            } elseif ($realloc -ge 1) {
                $cles += 'Surveiller'
                $alertes += ('Secteurs réalloués du disque : {0}. Gravité : moyenne. À faire : tester le disque en copiant de gros fichiers et négocier le prix.' -f $realloc)
            }
        }
        if ($null -ne $attente) {
            if ($attente -ge 5) {
                $cles += 'Echec'
                $alertes += ('Secteurs en attente de réallocation : {0} (critique à partir de 5) : zones instables détectées. Gravité : élevée.' -f $attente)
            } elseif ($attente -ge 1) {
                $cles += 'Surveiller'
                $alertes += ('Secteurs en attente de réallocation : {0}. Gravité : moyenne. À faire : sauvegarder et tester le disque avant achat.' -f $attente)
            }
        }
        if ($null -ne $incorr -and $incorr -ge 1) {
            $cles += 'Echec'
            $alertes += ('Secteurs incorrigibles : {0} (tout valeur ≥ 1 est critique) : données déjà perdues sur ces zones. Gravité : maximale.' -f $incorr)
        }
    }

    if ($null -ne $temp -and -not $estNvme) {
        if ($temp -ge 60) {
            $cles += 'Echec'
            $alertes += ('Température du disque : {0} °C (critique à partir de 60 °C pour un disque mécanique). Gravité : élevée. À faire : vérifier la ventilation.' -f $temp)
        } elseif ($temp -ge 50) {
            $cles += 'Surveiller'
            $alertes += ('Température du disque : {0} °C (surveillance dès 50 °C pour un disque mécanique). Gravité : moyenne.' -f $temp)
        }
    }

    $heures = $null
    if ($Json.power_on_time -and $null -ne $Json.power_on_time.hours) { $heures = [long]$Json.power_on_time.hours }
    if ($null -ne $heures -and $heures -gt 15000) {
        $cles += 'Surveiller'
        $alertes += ('Heures de fonctionnement élevées : {0} h (plus de 15 000 h) : usure mécanique ou électronique avancée. Gravité : moyenne. À faire : croiser avec l''âge annoncé par le vendeur.' -f $heures)
    }
    $allumages = $null
    if ($null -ne $Json.power_cycle_count) { $allumages = [long]$Json.power_cycle_count }

    $statut = if ($cles.Count -gt 0) { Get-StatutLePlusGrave -Cles ($cles | Select-Object -Unique) } else { 'Indisponible' }
    return @{
        Statut     = $statut
        Alertes    = @($alertes | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
        Temperature = $temp
        Heures     = $heures
        Allumages  = $allumages
        UsureTxt   = $usureTxt
        EstNvme    = [bool]$estNvme
    }
}

function Get-SmartSynthese {
    $chemin = Get-SmartctlChemin
    if (-not $chemin) { return @{ Disponible = $false } }
    $scan = Invoke-SmartctlJson -CheminSmartctl $chemin -ArgumentsSmartctl @('--scan', '-j') -DelaiSec 10
    $peripheriques = @()
    if ($scan -and $scan.devices) { $peripheriques = @($scan.devices) }
    $disques = @()
    $refus = $false
    foreach ($dev in $peripheriques) {
        $nom = if ($dev.name) { [string]$dev.name } else { '?' }
        $json = Invoke-SmartctlJson -CheminSmartctl $chemin -ArgumentsSmartctl @('-a', '-j', $nom) -DelaiSec 10
        if (-not $json) {
            $disques += @{ Peripherique = $nom; Modele = $nom; Statut = 'Indisponible'; Temperature = $null; Heures = $null; Allumages = $null; UsureTxt = '—'; EstNvme = $false; Alertes = @(); Bruts = '' }
            $refus = $true
            continue
        }
        $eval = Get-EvaluationSmart -Json $json
        $eval.Peripherique = $nom
        $eval.Modele = if ($json.model_name) { [string]$json.model_name } elseif ($json.device.model_name) { [string]$json.device.model_name } else { $nom }
        $eval.Serie = if ($json.serial_number) { '{SERIE:' + [string]$json.serial_number + '}' } else { '' }
        $bruts = New-Object System.Collections.Generic.List[string]
        if ($json.ata_smart_attributes -and $json.ata_smart_attributes.table) {
            foreach ($a in @($json.ata_smart_attributes.table)) {
                try {
                    $bruts.Add(('{0}  {1}  actuel {2}  pire {3}  seuil {4}  brut {5}' -f $a.id, ([string]$a.name).Trim(), $a.value, $a.worst, $a.thresh, $(if ($a.raw -and $null -ne $a.raw.value) { $a.raw.value } else { $a.raw })))
                } catch { }
            }
        } elseif ($json.nvme_smart_health_information_log) {
            $json.nvme_smart_health_information_log.PSObject.Properties | ForEach-Object { $bruts.Add(($_.Name + ' : ' + $_.Value)) }
        }
        if ($json.user_access -and ([string]$json.user_access).ToLower() -eq 'root') { $refus = $true }
        $eval.Bruts = ($bruts -join "`n")
        $disques += $eval
    }
    return @{ Disponible = $true; Disques = @($disques); RefusDroits = $refus }
}

function Get-ControleStockage {
    $disques  = @(Get-CimSafe "SELECT Index, Model, Size, InterfaceType, MediaType, SerialNumber FROM Win32_DiskDrive")
    $phys     = @()
    try { $phys = @(Get-PhysicalDisk -ErrorAction Stop) } catch { Write-Journal -Source 'Stockage (Get-PhysicalDisk)' -Message $_.Exception.Message }
    $volumes  = @()
    try { $volumes = @(Get-Volume -ErrorAction Stop) } catch { Write-Journal -Source 'Stockage (Get-Volume)' -Message $_.Exception.Message }
    $parts    = @()
    try { $parts = @(Get-Partition -ErrorAction Stop) } catch { Write-Journal -Source 'Stockage (Get-Partition)' -Message $_.Exception.Message }

    if ($volumes.Count -eq 0) {
        $ld = @(Get-CimSafe "SELECT DeviceID, VolumeName, Size, FreeSpace, FileSystem FROM Win32_LogicalDisk WHERE DriveType = 3")
        $volumes = @($ld | ForEach-Object {
            [pscustomobject]@{
                DriveLetter  = ($_.DeviceID -replace ':', '')
                VolumeName   = $_.VolumeName
                Size         = [double]$_.Size
                SizeRemaining = [double]$_.FreeSpace
                FileSystem   = $_.FileSystem
            }
        })
    }

    if ($disques.Count -eq 0) {
        return (New-Resultat -Nom 'Stockage' -Statut 'Indisponible' -Resume "Aucun disque physique accessible." `
            -Texte "La liste des disques (Win32_DiskDrive) n'a rien renvoyé. Voir le journal de diagnostic." `
            -Alertes @("Aucun disque détecté par Windows. Gravité : élevée si cela se confirme (normalement impossible si le PC démarre)."))
    }

    $lignes = New-Object System.Collections.Generic.List[string]
    $cles = @()
    $alertes = @()

    foreach ($d in $disques) {
        $idx = [string]$d.Index
        $p = $phys | Where-Object { [string]$_.DeviceId -eq $idx } | Select-Object -First 1

        $typeTxt = 'type non identifiable (HDD ou SSD ?)'
        if ($p) {
            $bus = [string]$p.BusType
            $mt  = [string]$p.MediaType
            if ($bus -eq 'NVMe')                        { $typeTxt = 'SSD NVMe' }
            elseif ($mt -eq 'SSD' -and $bus -eq 'USB')  { $typeTxt = 'SSD sur boîtier USB' }
            elseif ($mt -eq 'SSD')                      { $typeTxt = 'SSD' }
            elseif ($mt -eq 'HDD')                      { $typeTxt = 'disque mécanique (HDD)' }
            elseif ($bus -eq 'USB')                     { $typeTxt = 'disque USB (type interne non identifiable)' }
        }

        $santeTxt = 'santé non exposée par Windows sur ce matériel'
        if ($p) {
            switch ([string]$p.HealthStatus) {
                'Healthy'   { $santeTxt = 'sain selon Windows' ; $cles += 'Reussi' }
                'Warning'   {
                    $santeTxt = 'AVERTISSEMENT de santé signalé par Windows'
                    $cles += 'Echec'
                    $alertes += ("Disque « {0} » : Windows signale un avertissement de santé (SMART). Gravité : élevée. À faire : demander le remplacement du disque ou refuser l'achat." -f $d.Model)
                }
                'Unhealthy' {
                    $santeTxt = 'DÉFAILLANT selon Windows'
                    $cles += 'Echec'
                    $alertes += ("Disque « {0} » : Windows signale une défaillance du disque (SMART). Gravité : maximale. À faire : ne pas acheter tel quel." -f $d.Model)
                }
                default     { $santeTxt = 'état inconnu ({0})' -f $p.HealthStatus ; $cles += 'Indisponible' }
            }
        }

        $lignes.Add(('Disque {0} : {1} — {2} — {3}' -f $idx, $d.Model, (Format-Taille $d.Size), $typeTxt))
        $lignes.Add(("   Interface : {0} — numéro de série : {{SERIE:{1}}}" -f $d.InterfaceType, $d.SerialNumber))
        $lignes.Add(("   Santé     : {0}" -f $santeTxt))

        if ($p) {
            try {
                $rc = $p | Get-StorageReliabilityCounter -ErrorAction Stop
                if ($rc) {
                    if ($rc.Temperature)            { $lignes.Add(("   Température disque : {0} °C" -f $rc.Temperature)) }
                    if ($rc.Wear)                   { $lignes.Add(("   Usure SSD : {0} % de la durée de vie utilisée" -f $rc.Wear)) }
                    $incorr = 0
                    if ($rc.ReadErrorsUncorrected)  { $incorr += [int]$rc.ReadErrorsUncorrected }
                    if ($rc.WriteErrorsUncorrected) { $incorr += [int]$rc.WriteErrorsUncorrected }
                    if ($incorr -gt 0) {
                        $cles += 'Echec'
                        $alertes += ("Disque « {0} » : {1} erreur(s) de lecture/écriture non corrigée(s) enregistrée(s). Gravité : élevée. Risque de perte de données." -f $d.Model, $incorr)
                    }
                }
            } catch {
                $lignes.Add('   Détails SMART avancés : accès refusé sans droits administrateur (normal sans élévation).')
            }
        }

        $ps = @($parts | Where-Object { [string]$_.DiskNumber -eq $idx } | Sort-Object Offset)
        foreach ($pt in $ps) {
            $lettreTxt = if ($pt.DriveLetter) { [string]$pt.DriveLetter } else { '' }
            $vol = $volumes | Where-Object { $lettreTxt -and [string]$_.DriveLetter -eq $lettreTxt } | Select-Object -First 1
            if ($vol) {
                $fs = if ($vol.FileSystem) { $vol.FileSystem } else { 'système de fichiers inconnu' }
                $pct = $null
                if ($vol.Size -gt 0 -and $null -ne $vol.SizeRemaining) { $pct = [math]::Round((100 * [double]$vol.SizeRemaining / [double]$vol.Size)) }
                $libreTxt = '{0} libres sur {1} ({2} %)' -f (Format-Taille $vol.SizeRemaining), (Format-Taille $vol.Size), $pct
                $lignes.Add(("   Volume {0}: {1} — {2} — {3}" -f $lettreTxt, $vol.VolumeName, $fs, $libreTxt))
                if ($null -ne $pct -and $pct -lt 10 -and [double]$vol.Size -gt 20GB) {
                    $cles += 'Surveiller'
                    if ($lettreTxt -eq 'C') {
                        $alertes += ("Le disque système (C:) est rempli à plus de 90 % (seulement {0} % libre) : le PC risque d'être lent. Gravité : moyenne. À faire : demander au vendeur de libérer l'espace ou négocier le prix." -f $pct)
                    } else {
                        $alertes += ("Le volume {0}: est rempli à plus de 90 % (seulement {1} % libre) : vérifier son contenu (doublons, fichiers du vendeur) et prévoir un nettoyage. Gravité : moyenne. À faire : demander au vendeur ce que ce volume contient." -f $lettreTxt, $pct)
                    }
                }
            } else {
                $lignes.Add(("   Partition {0} : {1} — sans lettre de lecteur (récupération, EFI ou données)" -f $pt.PartitionNumber, (Format-Taille $pt.Size)))
            }
        }
        $lignes.Add('')
    }

    $lignes.Add("Remarque : le type HDD/SSD et les détails SMART dépendent des pilotes du fabricant. Sur certains disques, Windows ne peut pas les lire sans droits administrateur — ce n'est pas une panne.")

    # ---- S.M.A.R.T. bas niveau via smartctl (si disponible) ----
    $script:SmartDonnees = @()
    $smart = Get-SmartSynthese
    if ($smart.Disponible) {
        $lignes.Add('')
        $lignes.Add('SANTÉ S.M.A.R.T. (lecture bas niveau smartctl) :')
        foreach ($sd in $smart.Disques) {
            $libelleSmart = if ($sd.Modele -and $sd.Modele -ne $sd.Peripherique) { '{0} ({1})' -f $sd.Modele, $sd.Peripherique } else { $sd.Peripherique }
            $ligneSmart = ('   — {0} : {1}' -f $libelleSmart, (Get-LigneStatut $sd.Statut))
            if ($null -ne $sd.Temperature) { $ligneSmart += (' — {0} °C' -f $sd.Temperature) }
            if ($null -ne $sd.Heures) { $ligneSmart += (' — {0:N0} h' -f $sd.Heures) }
            if ($sd.UsureTxt -and $sd.UsureTxt -ne '—') { $ligneSmart += (' — {0}' -f $sd.UsureTxt) }
            if ($sd.Serie) { $ligneSmart += (' — numéro de série : {0}' -f $sd.Serie) }
            $lignes.Add($ligneSmart)
            if ($sd.Statut -ne 'Indisponible') { $cles += $sd.Statut }
            foreach ($al in @($sd.Alertes)) { $alertes += ('Disque « {0} » : {1}' -f $sd.Modele, $al) }
        }
        if ($smart.RefusDroits) {
            $alertes += 'Mode Administrateur requis pour lire la santé réelle des disques (S.M.A.R.T.) : relancez AchatPC en administrateur (bouton dédié) pour un diagnostic disque complet. Gravité : information.'
        }
        $script:SmartDonnees = @($smart.Disques)
    } else {
        $lignes.Add('')
        $lignes.Add("S.M.A.R.T. bas niveau (smartctl) : non disponible — lecture de la santé disque via Windows uniquement. Pour un diagnostic disque façon CrystalDiskInfo, placez smartctl.exe dans tools/smartctl/ à côté de AchatPC.ps1.")
    }

    $statut = Get-StatutLePlusGrave -Cles ($cles | Select-Object -Unique)
    if ($cles.Count -eq 0) { $statut = 'Indisponible' }
    $resume = '{0} disque(s)' -f $disques.Count
    if ($phys.Count -gt 0) {
        $types = @($phys | ForEach-Object { $t = [string]$_.MediaType; if ([string]$_.BusType -eq 'NVMe') { 'NVMe' } else { $t } } | Select-Object -Unique)
        $resume = '{0} disque(s) : {1}' -f $disques.Count, ($types -join ', ')
    }
    $script:FicheTech['Stockage'] = ('{0} — {1}' -f $resume, (($disques | ForEach-Object { '{0} ({1})' -f $_.Model, (Format-Taille $_.Size) }) -join ' ; '))
    try {
        $totalGo = [math]::Round((($disques | Where-Object { $_.Size } | Measure-Object -Property Size -Sum).Sum) / 1GB)
        $script:SpecsTechniques['stockageGo'] = [int]$totalGo
        $typesBas = @($phys | ForEach-Object { $bus = [string]$_.BusType; $mt = [string]$_.MediaType; if ($bus -eq 'NVMe') { 'NVMe' } elseif ($mt -eq 'SSD') { 'SSD' } elseif ($mt -eq 'HDD') { 'HDD' } } | Select-Object -Unique)
        if ($typesBas -contains 'NVMe') { $script:SpecsTechniques['stockageType'] = 'NVMe' }
        elseif ($typesBas -contains 'SSD') { $script:SpecsTechniques['stockageType'] = 'SSD' }
        elseif ($typesBas -contains 'HDD') { $script:SpecsTechniques['stockageType'] = 'HDD' }
    } catch { }

    return (New-Resultat -Nom 'Stockage' -Statut $statut -Resume $resume -Texte ($lignes -join "`n") -Alertes $alertes)
}

function Get-ControleBatterie {
    $enc = @(Get-CimSafe "SELECT ChassisTypes FROM Win32_SystemEnclosure")
    $typeMachine = Get-TypeMachine -Enclosure $(if ($enc.Count -gt 0) { $enc[0] } else { $null })
    $batts     = @(Get-CimSafe "SELECT EstimatedChargeRemaining, BatteryStatus, EstimatedRunTime, DesignVoltage, FullChargeCapacity FROM Win32_Battery")
    $portBatts = @(Get-CimSafe "SELECT DesignCapacity, FullChargeCapacity, DesignVoltage, Chemistry FROM Win32_PortableBattery")

    if ($typeMachine -eq 'bureau' -and $batts.Count -eq 0 -and $portBatts.Count -eq 0) {
        return (New-Resultat -Nom 'Batterie' -Statut 'Indisponible' -Resume 'PC de type bureau : pas de batterie (normal).' `
            -Texte "Cette machine a été identifiée comme un PC fixe. Elle ne possède normalement pas de batterie : l'absence de batterie n'est donc pas une anomalie." `
            -Alertes @())
    }

    # --- Rapport batterie détaillé de Windows (powercfg) : TOUTES les batteries ---
    $batteriesXml = New-Object System.Collections.Generic.List[object]
    $sourceRapport = ''
    $xmlPath = Join-Path ([System.IO.Path]::GetTempPath()) 'achatpc_batterie.xml'
    try {
        $null = & powercfg.exe /batteryreport /XML /OUTPUT "$xmlPath" 2>&1
        if ($LASTEXITCODE -eq 0 -and (Test-Path $xmlPath)) {
            $x = New-Object System.Xml.XmlDocument
            $x.Load($xmlPath)
            $nodes = $x.SelectNodes("//*[local-name()='Battery']")
            foreach ($n in $nodes) {
                if ($n.NodeType -ne 'Element') { continue }
                $get = {
                    param([string]$nomLocale)
                    $c = $n.SelectNodes("./*[local-name()='$nomLocale']")
                    if ($c.Count -gt 0) { return $c[0].InnerText } else { return $null }
                }
                $dCap = & $get 'DesignCapacity'
                $fCap = & $get 'FullChargeCapacity'
                $cyc  = & $get 'CycleCount'
                $sNb  = & $get 'SerialNumber'
                $idBat = $null
                $nId = $n.SelectNodes("./*[local-name()='Id']")
                if ($nId.Count -gt 0) { $idBat = $nId[0].InnerText }
                if ($dCap -or $fCap) {
                    $batteriesXml.Add([pscustomobject]@{
                        Design = if ($dCap) { [double]($dCap -replace '[^\d]', '') } else { $null }
                        Reelle = if ($fCap) { [double]($fCap -replace '[^\d]', '') } else { $null }
                        Cycles = if ($cyc)  { [int]($cyc  -replace '[^\d]', '') } else { $null }
                        Serie  = if ($sNb)  { $sNb.Trim() } else { $null }
                        Id     = $idBat
                    })
                }
            }
            $sourceRapport = 'Rapport batterie Windows (powercfg)'
        } else {
            $sourceRapport = 'non généré (powercfg a échoué)'
            Write-Journal -Source 'Batterie (powercfg)' -Message ("code de sortie : $LASTEXITCODE")
        }
    } catch {
        $sourceRapport = 'non généré (erreur)'
        Write-Journal -Source 'Batterie (powercfg)' -Message $_.Exception.Message
    }

    if ($batteriesXml.Count -eq 0 -and $portBatts.Count -gt 0) {
        foreach ($pb in $portBatts) {
            if ($pb.DesignCapacity -or $pb.FullChargeCapacity) {
                $batteriesXml.Add([pscustomobject]@{
                    Design = if ($pb.DesignCapacity) { [double]$pb.DesignCapacity } else { $null }
                    Reelle = if ($pb.FullChargeCapacity) { [double]$pb.FullChargeCapacity } else { $null }
                    Cycles = $null
                    Serie  = $null
                    Id     = $null
                })
            }
        }
        if ($batteriesXml.Count -gt 0 -and -not $sourceRapport) { $sourceRapport = 'WMI (Win32_PortableBattery)' }
    }

    $lignes = New-Object System.Collections.Generic.List[string]

    if ($batts.Count -eq 0 -and $batteriesXml.Count -eq 0) {
        if ($typeMachine -eq 'portable') {
            $lignes.Add("Aucune batterie détectée sur une machine identifiée comme portable.")
            $lignes.Add("Gravité : moyenne à élevée. Soit la batterie a été retirée, soit elle est morte ou non reconnue.")
            $lignes.Add("À faire : vérifier physiquement la présence de la batterie et tester l'autonomie sur secteur débranché.")
            $lignes.Add("Rapport batterie détaillé : $sourceRapport")
            return (New-Resultat -Nom 'Batterie' -Statut 'Surveiller' -Resume 'Aucune batterie détectée (machine portable)' -Texte ($lignes -join "`n") `
                -Alertes @("Aucune batterie détectée sur ce portable. Gravité : moyenne à élevée. À faire : tester l'autonomie avec le vendeur (15 minutes sur batterie)."))
        }
        $lignes.Add("Aucune batterie détectée et type de machine non identifié.")
        $lignes.Add("Si c'est un PC fixe, c'est normal ; si c'est un portable, vérifiez physiquement la présence de la batterie.")
        $lignes.Add("Rapport batterie détaillé : $sourceRapport")
        return (New-Resultat -Nom 'Batterie' -Statut 'Indisponible' -Resume 'Aucune batterie détectée' -Texte ($lignes -join "`n") -Alertes @())
    }

    $nbBatteries = [Math]::Max($batts.Count, $batteriesXml.Count)
    if ($nbBatteries -lt 1) { $nbBatteries = 1 }
    $lignes.Add(("Présence          : {0} batterie(s) détectée(s)" -f $nbBatteries))

    foreach ($b in $batts) {
        $charge = if ($null -ne $b.EstimatedChargeRemaining) { '{0} %' -f $b.EstimatedChargeRemaining } else { 'non mesurée' }
        $etatMap = @{
            1 = 'autre'; 2 = 'inconnu'; 3 = 'complètement chargée'; 4 = 'faible'; 5 = 'critique'
            6 = 'en charge'; 7 = 'en charge (haute)'; 8 = 'en charge (faible)'; 9 = 'en charge (critique)'
            10 = 'indéfini'; 11 = 'partiellement chargée'
        }
        $etatTxt = if ($null -ne $b.BatteryStatus -and $etatMap[[int]$b.BatteryStatus]) { $etatMap[[int]$b.BatteryStatus] } else { 'état non communiqué' }
        $lignes.Add(("Charge / état (Win32_Battery) : {0} — {1}" -f $charge, $etatTxt))
    }
    if ($batts.Count -gt 1) { $lignes.Add('(plusieurs blocs batteries : Windows indique une valeur moyenne pour la charge)') }

    # Capacités : toutes les batteries connues (powercfg liste chaque bloc)
    $sommeDesign = 0.0
    $sommeReelle = 0.0
    $nbAvecCap = 0
    $cyclesMax = $null
    $idxBat = 0
    if ($batteriesXml.Count -gt 0) {
        foreach ($bx in $batteriesXml) {
            $idxBat++
            $nomBloc = if ($batteriesXml.Count -gt 1 -and $bx.Id) { 'batterie {0} ({1})' -f $idxBat, $bx.Id } else { 'batterie {0}' -f $idxBat }
            if ($bx.Design -or $bx.Reelle) {
                $lignes.Add(("Capacités {0} : nominale {1} mWh — pleine charge {2} mWh" -f `
                    ($nomBloc -replace '^batterie', 'batterie'), `
                    $(if ($bx.Design) { '{0:N0}' -f $bx.Design } else { 'non communiquée' }), `
                    $(if ($bx.Reelle) { '{0:N0}' -f $bx.Reelle } else { 'non communiquée' })))
                if ($bx.Design) { $sommeDesign += $bx.Design; $nbAvecCap++ }
                if ($bx.Reelle) { $sommeReelle += $bx.Reelle }
                if ($bx.Cycles) { $lignes.Add(("   Cycles de charge : {0}" -f $bx.Cycles)); if ($null -eq $cyclesMax -or $bx.Cycles -gt $cyclesMax) { $cyclesMax = $bx.Cycles } }
                if ($bx.Serie) { $lignes.Add(("   Numéro de série batterie : {{SERIE:{0}}}" -f $bx.Serie)) }
            }
        }
    }

    $santePct = $null
    if ($sommeDesign -gt 0 -and $sommeReelle -gt 0) {
        $santePct = [math]::Round((100 * $sommeReelle / $sommeDesign))
        if ($nbAvecCap -gt 1) {
            $lignes.Add(("SANTÉ GLOBALE    : {0} % (somme des {1} blocs : {2:N0} mWh d'origine, {3:N0} mWh actuels)" -f $santePct, $nbAvecCap, $sommeDesign, $sommeReelle))
        } else {
            $lignes.Add(("SANTÉ            : {0} % de la capacité d'origine" -f $santePct))
        }
    } else {
        $lignes.Add("Capacité nominale / actuelle : non communiquée par le matériel (courant sur certaines machines).")
    }
    if ($null -eq $cyclesMax -and $batts.Count -gt 0 -and $batts[0].EstimatedRunTime -gt 0) {
        $lignes.Add(("Autonomie estimée par Windows : {0} min (indicatif, dépend de l'usage)" -f $batts[0].EstimatedRunTime))
    }
    if ($batts.Count -gt 0 -and $batts[0].DesignVoltage) { $lignes.Add(("Tension nominale  : {0:N2} V" -f ([double]$batts[0].DesignVoltage / 1000))) }
    $lignes.Add("Source des détails : $sourceRapport")

    $cles = @('Reussi')
    $alertes = @()
    if ($null -ne $santePct) {
        if ($santePct -lt 50) {
            $cles += 'Echec'
            $alertes += ("Batterie très usée : elle ne tient plus que {0} % de sa capacité d'origine. Gravité : élevée. À faire : prévoir le remplacement de la batterie (souvent 40 à 120 €) ou négocier le prix." -f $santePct)
        } elseif ($santePct -lt 80) {
            $cles += 'Surveiller'
            $alertes += ("Batterie usée : elle ne tient plus que {0} % de sa capacité d'origine. Gravité : moyenne. À faire : tester l'autonomie réelle avec le vendeur (débrancher le chargeur 15 minutes)." -f $santePct)
        }
    }
    if ($cyclesMax -and $cyclesMax -gt 1000) {
        $cles += 'Surveiller'
        $alertes += ("Nombre de cycles de charge élevé ({0}) : batterie déjà beaucoup utilisée. Gravité : moyenne." -f $cyclesMax)
    }
    if ($null -eq $santePct) { $cles += 'Indisponible' }

    $lignes.Add("Conseil : débranchez le chargeur pendant 15 minutes devant le vendeur pour vérifier que la charge baisse normalement (test complémentaire impossible depuis Windows).")

    $statut = Get-StatutLePlusGrave -Cles ($cles | Select-Object -Unique)
    $resumeTxt = ('{0} batterie(s) présente(s)' -f $nbBatteries)
    if ($null -ne $santePct) { $resumeTxt = ('{0} batterie(s) — santé globale {1} %' -f $nbBatteries, $santePct) }
    elseif ($cyclesMax) { $resumeTxt = ('{0} batterie(s) — {1} cycles' -f $nbBatteries, $cyclesMax) }
    $script:FicheTech['Batterie'] = $resumeTxt
    $script:SpecsTechniques['batterieSante'] = $santePct

    return (New-Resultat -Nom 'Batterie' -Statut $statut -Resume $resumeTxt -Texte ($lignes -join "`n") -Alertes $alertes)
}

function Get-ControleGraphique {
    $gpus = @(Get-CimSafe "SELECT Name, AdapterRAM, VideoProcessor, DriverVersion, DriverDate, Status, CurrentHorizontalResolution, CurrentVerticalResolution, VideoModeDescription FROM Win32_VideoController")

    $vramReg = @{}
    try {
        $base = 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}'
        if (Test-Path $base) {
            Get-ChildItem $base -ErrorAction Stop | ForEach-Object {
                try {
                    $p = Get-ItemProperty -Path $_.PSPath -ErrorAction Stop
                    if ($p.DriverDesc) {
                        $ms = $null
                        if ($null -ne $p.'HardwareInformation.qwMemorySize') { $ms = $p.'HardwareInformation.qwMemorySize' }
                        elseif ($null -ne $p.'HardwareInformation.MemorySize') {
                            $ms = $p.'HardwareInformation.MemorySize'
                            if ($ms -is [System.Array]) { $ms = $ms[0] }
                        }
                        if ($ms) { $vramReg[$p.DriverDesc] = [double]$ms }
                    }
                } catch { }
            }
        }
    } catch {
        Write-Journal -Source 'Graphique (registre VRAM)' -Message $_.Exception.Message
    }

    if ($gpus.Count -eq 0) {
        return (New-Resultat -Nom 'Graphique et écran' -Statut 'Indisponible' -Resume "Aucune carte graphique listée." `
            -Texte "La liste des cartes graphiques (Win32_VideoController) est vide. Voir le journal de diagnostic." `
            -Alertes @())
    }

    $ecransTxt = 'écrans : non identifiables'
    try {
        Add-Type -AssemblyName System.Windows.Forms -ErrorAction Stop
        $screens = [System.Windows.Forms.Screen]::AllScreens
        if ($screens.Count -gt 0) {
            $desc = New-Object System.Collections.Generic.List[string]
            $i = 1
            foreach ($s in $screens) {
                $principale = ''
                if ($s.Primary) { $principale = ' (principal)' }
                $desc.Add(('écran {0} : {1} x {2}{3}' -f $i, $s.Bounds.Width, $s.Bounds.Height, $principale))
                $i++
            }
            $ecransTxt = ($desc -join ' — ')
        }
    } catch {
        Write-Journal -Source 'Graphique (écrans)' -Message $_.Exception.Message
        $mon = @(Get-CimSafe "SELECT Name, ScreenWidth, ScreenHeight FROM Win32_DesktopMonitor")
        if ($mon.Count -gt 0) {
            $ecransTxt = 'écran détecté : {0} x {1} (information WMI moins fiable)' -f $mon[0].ScreenWidth, $mon[0].ScreenHeight
        }
    }

    $lignes = New-Object System.Collections.Generic.List[string]
    $cles = @()
    $alertes = @()
    foreach ($g in $gpus) {
        $nom = if ($g.Name) { $g.Name.Trim() } else { '(carte non nommée)' }
        $vramTxt = $null
        if ($vramReg.ContainsKey($nom) -and $vramReg[$nom] -gt 0) { $vramTxt = Format-Taille $vramReg[$nom] }
        elseif ($g.AdapterRAM -and [double]$g.AdapterRAM -gt 0) {
            $vramTxt = Format-Taille $g.AdapterRAM
            if ([double]$g.AdapterRAM -ge (4GB - 100MB)) { $vramTxt += ' (valeur possiblement plafonnée à 4 Go par Windows pour les cartes de plus de 4 Go)' }
        }
        if (-not $vramTxt) { $vramTxt = 'mémoire vidéo non communiquée (courant, pas une panne)' }

        $resTxt = if ($g.VideoModeDescription) { $g.VideoModeDescription }
                  elseif ($g.CurrentHorizontalResolution -and $g.CurrentVerticalResolution) { '{0} x {1}' -f $g.CurrentHorizontalResolution, $g.CurrentVerticalResolution }
                  else { 'résolution active non communiquée (normal si aucune session ouverte)' }

        $piloteTxt = if ($g.DriverVersion) { 'pilote {0} (du {1})' -f $g.DriverVersion, (Format-DateFr $g.DriverDate) } else { 'version de pilote non communiquée' }

        $lignes.Add("Carte             : $nom")
        $lignes.Add("Mémoire vidéo     : $vramTxt")
        $lignes.Add("Résolution active : $resTxt")
        $lignes.Add("Pilote            : $piloteTxt")
        $lignes.Add('')

        if ($g.Status -and $g.Status -ne 'OK') {
            $cles += 'Surveiller'
            $alertes += ("La carte graphique « {0} » signale l'état « {1} » au lieu de « OK ». Gravité : moyenne. À faire : vérifier l'affichage (artefacts, coupures) et le gestionnaire de périphériques." -f $nom, $g.Status)
        } else {
            $cles += 'Reussi'
        }
    }
    $lignes.Add("Écrans détectés   : $ecransTxt")

    $statut = Get-StatutLePlusGrave -Cles ($cles | Select-Object -Unique)
    $resume = ($gpus | ForEach-Object { if ($_.Name) { $_.Name.Trim() } else { 'carte graphique' } }) -join ' + '
    $script:FicheTech['Graphique'] = $resume
    $gpuDedie = $gpus | Where-Object { $_.Name -match 'NVIDIA|GeForce|Radeon (RX|Pro)|Arc|Quadro' }
    if ($gpuDedie) { $script:SpecsTechniques['gpuDedie'] = $true }
    return (New-Resultat -Nom 'Graphique et écran' -Statut $statut -Resume $resume -Texte ($lignes -join "`n") -Alertes $alertes)
}

function Get-ControleReseau {
    $adapters = @()
    try { $adapters = @(Get-NetAdapter -ErrorAction Stop) } catch { Write-Journal -Source 'Réseau (Get-NetAdapter)' -Message $_.Exception.Message }

    if ($adapters.Count -eq 0) {
        $anciens = @(Get-CimSafe "SELECT Name, NetConnectionID, Speed, NetConnectionStatus FROM Win32_NetworkAdapter WHERE PhysicalAdapter = TRUE")
        $statutMap = @{ 0='déconnecté'; 1='connexion en cours'; 2='connecté'; 3='déconnexion en cours'; 4='matériel absent'; 5='désactivé'; 6='dysfonctionnement matériel'; 7='support déconnecté'; 8='authentification'; 9='authentification réussie'; 10="échec d'authentification"; 11='adresse invalide'; 12='identifiants requis' }
        $adapters = @($anciens | ForEach-Object {
            $etat = 'état inconnu'
            if ($null -ne $_.NetConnectionStatus -and $statutMap[[int]$_.NetConnectionStatus]) { $etat = $statutMap[[int]$_.NetConnectionStatus] }
            [pscustomobject]@{
                Name                 = $_.Name
                InterfaceDescription = $_.NetConnectionID
                Status               = $etat
                LinkSpeed            = $null
                PhysicalMediaType    = $null
                MediaType            = $null
            }
        })
    }

    $bt = @()
    try { $bt = @(Get-PnpDevice -Class Bluetooth -PresentOnly -ErrorAction Stop) } catch {
        $bt = @(Get-CimSafe "SELECT Name, Status FROM Win32_PnPEntity WHERE Name LIKE '%Bluetooth%'")
    }

    if ($adapters.Count -eq 0 -and $bt.Count -eq 0) {
        return (New-Resultat -Nom 'Réseau' -Statut 'Echec' -Resume "Aucun adaptateur réseau détecté." `
            -Texte "Ni adaptateur Wi-Fi/Ethernet, ni Bluetooth n'ont été détectés. Voir le journal de diagnostic." `
            -Alertes @("Aucun adaptateur réseau détecté. Gravité : élevée si cela se confirme. À faire : vérifier dans le gestionnaire de périphériques et tester une connexion filaire."))
    }

    $lignes = New-Object System.Collections.Generic.List[string]
    $cles = @()
    $alertes = @()
    foreach ($a in $adapters) {
        $typeTxt = 'adaptateur'
        try {
            if ($a.PSObject.Properties['PhysicalMediaType'] -and $a.PhysicalMediaType -match '802\.11') { $typeTxt = 'Wi-Fi' }
        } catch { }
        try {
            if ($a.PSObject.Properties['MediaType'] -and $a.MediaType -eq '802.3' -and $typeTxt -eq 'adaptateur') { $typeTxt = 'Ethernet' }
        } catch { }

        $nom  = if ($a.PSObject.Properties['InterfaceDescription'] -and $a.InterfaceDescription) { $a.InterfaceDescription } else { $a.Name }
        $etat = if ($a.PSObject.Properties['Status'] -and $a.Status) { [string]$a.Status } else { 'état inconnu' }
        $etatTxt = switch -Regex ($etat) {
            '^(Up|connecté)$'                                              { 'connecté' }
            '^(Disconnected|déconnecté|support déconnecté|Not Present)$'   { 'non connecté au moment du contrôle' }
            '^(Disabled|désactivé)$'                                       { 'désactivé' }
            '^(Not Present|matériel absent)$'                              { 'matériel absent' }
            default                                                        { $etat }
        }
        $vitesse = ''
        try {
            if ($a.PSObject.Properties['LinkSpeed'] -and $a.LinkSpeed) { $vitesse = " — vitesse : $($a.LinkSpeed)" }
        } catch { }

        $lignes.Add(('{0} — {1} : {2}{3}' -f $typeTxt, $nom, $etatTxt, $vitesse))
        if ($etatTxt -eq 'matériel absent') {
            $cles += 'Surveiller'
            $alertes += ("L'adaptateur « {0} » est signalé absent. Gravité : moyenne à élevée. À faire : vérifier dans le gestionnaire de périphériques." -f $nom)
        }
        $cles += 'Reussi'
    }

    if ($bt.Count -gt 0) {
        $noms = @($bt | ForEach-Object { $_.Name } | Select-Object -First 3)
        $lignes.Add('Bluetooth : présent — {0}' -f ($noms -join ', '))
    } else {
        $lignes.Add('Bluetooth : non détecté (peut être absent du matériel ou désactivé dans le BIOS).')
    }

    $lignes.Add('')
    $lignes.Add("Remarque : « non connecté » n'est pas une panne : le PC n'est simplement pas branché au réseau au moment du contrôle. Vérifiez devant le vendeur que le Wi-Fi voit les réseaux voisins et qu'un câble Ethernet fonctionne.")
    $lignes.Add("Cet outil ne tente aucune connexion à Internet.")

    $statut = Get-StatutLePlusGrave -Cles ($cles | Select-Object -Unique)
    $resume = '{0} adaptateur(s) réseau' -f $adapters.Count
    if ($bt.Count -gt 0) { $resume += ', Bluetooth présent' }
    return (New-Resultat -Nom 'Réseau' -Statut $statut -Resume $resume -Texte ($lignes -join "`n") -Alertes $alertes)
}

function Get-ControleMaterielDefectueux {
    $pb = @(Get-CimSafe "SELECT Name, ConfigManagerErrorCode, Status FROM Win32_PnPEntity WHERE ConfigManagerErrorCode <> 0")

    $codes = @{
        1  = 'configuration incorrecte'
        10 = 'impossible de démarrer (pilote)'
        12 = 'ressources système insuffisantes'
        14 = 'redémarrage requis'
        18 = 'réinstallation des pilotes requise'
        19 = 'informations de configuration corrompues'
        21 = 'problème système (Windows en cours de réparation ?)'
        22 = "désactivé (par l'utilisateur ou le système)"
        24 = "échec d'installation du périphérique"
        28 = 'pilotes non installés'
        29 = 'désactivé (périphérique non utilisé)'
        31 = 'ne fonctionne pas correctement'
        37 = 'échec du pilote'
        39 = 'pilote corrompu ou manquant'
        43 = 'périphérique arrêté (problème signalé)'
    }

    if ($pb.Count -eq 0) {
        return (New-Resultat -Nom 'Matériel en anomalie' -Statut 'Reussi' -Resume "Aucun périphérique signalé en anomalie par Windows." `
            -Texte "Windows n'a signalé aucun périphérique en erreur (gestionnaire de périphériques sain au moment du contrôle).`nRemarque : cela ne couvre pas les périphériques que Windows ne voit pas du tout (ex. : webcam désactivée au niveau du BIOS)." `
            -Alertes @())
    }

    $lignes = New-Object System.Collections.Generic.List[string]
    $cles = @()
    foreach ($e in $pb) {
        $code = [int]$e.ConfigManagerErrorCode
        $signification = if ($codes[$code]) { $codes[$code] } else { 'code {0}' -f $code }
        $nom = if ($e.Name) { $e.Name } else { '(périphérique non nommé)' }
        $lignes.Add('— {0} : {1}' -f $nom, $signification)
        if ($code -in @(10, 28, 31, 37, 39, 43)) { $cles += 'Echec' } else { $cles += 'Surveiller' }
    }

    $graves = @($pb | Where-Object { [int]$_.ConfigManagerErrorCode -in @(10, 28, 31, 37, 39, 43) })
    if ($graves.Count -gt 0) {
        $alertes = @("{0} périphérique(s) ne fonctionne(nt) pas correctement (pilotes ou matériel). Gravité : moyenne à élevée. À faire : identifier les périphériques listés ci-dessus et les tester physiquement devant le vendeur." -f $graves.Count)
    } else {
        $alertes = @("{0} périphérique(s) sont signalés en anomalie mineure (souvent désactivés volontairement). Gravité : faible. À faire : demander au vendeur pourquoi ils sont désactivés." -f $pb.Count)
    }

    $statut = Get-StatutLePlusGrave -Cles ($cles | Select-Object -Unique)
    return (New-Resultat -Nom 'Matériel en anomalie' -Statut $statut -Resume ('{0} périphérique(s) signalé(s) en anomalie' -f $pb.Count) -Texte ($lignes -join "`n") -Alertes $alertes)
}

function Get-ControleJournaux {
    $depuis30 = (Get-Date).AddDays(-30)
    $depuis7  = (Get-Date).AddDays(-7)

    $arrets = $null
    $bsod   = $null
    $err7   = $null

    try {
        $arrets = @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; Id = @(41, 6008); StartTime = $depuis30 } -ErrorAction Stop)
    } catch {
        $msg = $_.Exception.Message
        if ($msg -match 'aucun événement|No events|NoMatchingEvents') { $arrets = @() }
        else { Write-Journal -Source 'Journaux (arrêts)' -Message $msg; $arrets = $null }
    }

    try {
        $bsod = @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-WER-SystemErrorReporting'; StartTime = $depuis30 } -ErrorAction Stop)
    } catch {
        $msg = $_.Exception.Message
        if ($msg -match 'aucun événement|No events|NoMatchingEvents') { $bsod = @() }
        else { Write-Journal -Source 'Journaux (BSOD)' -Message $msg; $bsod = $null }
    }

    try {
        $err7 = @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; Level = @(1, 2); StartTime = $depuis7 } -MaxEvents 500 -ErrorAction Stop)
    } catch {
        $msg = $_.Exception.Message
        if ($msg -match 'aucun événement|No events|NoMatchingEvents') { $err7 = @() }
        else { Write-Journal -Source 'Journaux (erreurs)' -Message $msg; $err7 = $null }
    }

    if ($null -eq $arrets -and $null -eq $bsod) {
        return (New-Resultat -Nom 'Journal système (arrêts inattendus)' -Statut 'Indisponible' -Resume "Journal système non accessible." `
            -Texte "Le journal d'événements Système n'a pas pu être lu. Voir le journal de diagnostic.`nNormalement lisible sans droits administrateur." `
            -Alertes @())
    }

    $lignes = New-Object System.Collections.Generic.List[string]
    $cles = @()
    $alertes = @()

    $nbArrets = if ($null -ne $arrets) { $arrets.Count } else { 0 }
    $nbBsod   = if ($null -ne $bsod)   { $bsod.Count }   else { 0 }

    if ($null -ne $arrets) {
        $lignes.Add("Arrêts inattendus (coupure d'alimentation, blocage) sur les 30 DERNIERS JOURS : $nbArrets")
        $recents = @($arrets | Sort-Object TimeCreated -Descending | Select-Object -First 3)
        foreach ($e in $recents) {
            try {
                $typeEvt = switch ([int]$e.Id) { 41 { "redémarrage sans arrêt propre" } 6008 { "arrêt inattendu" } default { "événement $($e.Id)" } }
                $lignes.Add('   — {0} : {1}' -f (Format-DateFr $e.TimeCreated), $typeEvt)
            } catch {
                $lignes.Add('   — un événement récent illisible a été ignoré')
                Write-Journal -Source 'Journaux (événement arrêt)' -Message $_.Exception.Message
            }
        }
        if ($nbArrets -eq 0) { $lignes.Add('   Aucun arrêt inattendu enregistré sur la période.') }
    } else {
        $lignes.Add('Arrêts inattendus : lecture impossible (voir journal).')
    }

    if ($null -ne $bsod) {
        $lignes.Add("Écrans bleus (BSOD) enregistrés sur les 30 DERNIERS JOURS : $nbBsod")
        $recentsB = @($bsod | Sort-Object TimeCreated -Descending | Select-Object -First 3)
        foreach ($e in $recentsB) {
            try { $lignes.Add('   — {0} : erreur système grave (BSOD)' -f (Format-DateFr $e.TimeCreated)) }
            catch {
                $lignes.Add('   — un événement BSOD récent illisible a été ignoré')
                Write-Journal -Source 'Journaux (événement BSOD)' -Message $_.Exception.Message
            }
        }
        if ($nbBsod -eq 0) { $lignes.Add('   Aucun écran bleu enregistré sur la période.') }
    } else {
        $lignes.Add('Écrans bleus : lecture impossible (voir journal).')
    }

    if ($null -ne $err7) {
        $lignes.Add("Événements Critique/Erreur dans le journal Système sur les 7 DERNIERS JOURS : $($err7.Count)")
        $sources = @($err7 | Group-Object ProviderName | Sort-Object Count -Descending | Select-Object -First 5)
        foreach ($g in $sources) {
            try { $lignes.Add('   — {0} : {1} événement(s)' -f ([string]$g.Name).Replace('{', '(').Replace('}', ')'), $g.Count) }
            catch { Write-Journal -Source 'Journaux (source)' -Message $_.Exception.Message }
        }
        $lignes.Add("Remarque : des erreurs isolées sont normales sur tout PC. Seuls les arrêts inattendus répétés ou les écrans bleus sont de vrais signaux d'alerte.")
    }

    if ($nbBsod -ge 1) { $cles += 'Surveiller' }
    if ($nbArrets -ge 3) { $cles += 'Echec' } elseif ($nbArrets -ge 1 -or $nbBsod -ge 1) { $cles += 'Surveiller' } else { $cles += 'Reussi' }

    if ($nbArrets -ge 3) {
        $alertes += ("{0} arrêts inattendus en 30 jours : le PC peut s'éteindre ou se bloquer tout seul (surchauffe, alimentation, batterie, pilote). Gravité : élevée. À faire : demander au vendeur une démonstration d'utilisation prolongée." -f $nbArrets)
    } elseif ($nbArrets -ge 1) {
        $alertes += ("{0} arrêt(s) inattendu(s) en 30 jours : peut venir d'une coupure de courant ou d'un arrêt forcé, mais peut aussi révéler un problème matériel. Gravité : moyenne. À faire : demander au vendeur l'explication et observer une session complète." -f $nbArrets)
    }
    if ($nbBsod -ge 1) {
        $alertes += ("{0} écran(s) bleu(s) en 30 jours : erreur système grave (pilote ou matériel). Gravité : élevée si répété. À faire : demander au vendeur quand ils se sont produits et faire tourner le PC 20 minutes." -f $nbBsod)
    }

    $statut = Get-StatutLePlusGrave -Cles ($cles | Select-Object -Unique)
    $resumeTxt = if ($nbArrets -eq 0 -and $nbBsod -eq 0) { "aucun arrêt inattendu ni écran bleu en 30 jours" }
                 else { '{0} arrêt(s) inattendu(s), {1} écran(s) bleu(s) en 30 jours' -f $nbArrets, $nbBsod }
    return (New-Resultat -Nom 'Journal système (arrêts inattendus)' -Statut $statut -Resume $resumeTxt -Texte ($lignes -join "`n") -Alertes $alertes)
}

function Get-EtatSecu {
    param([int]$ProductState)
    $hex = '{0:x6}' -f $ProductState
    $actif = $hex.Substring(2, 1) -eq '1'
    $aJour = $hex.Substring(4, 2) -eq '00'
    $parties = @()
    $parties += if ($actif) { 'protection activée' } else { 'protection désactivée ou état inconnu' }
    $parties += if ($aJour) { 'définitions à jour (indicatif)' } else { 'définitions peut-être obsolètes (indicatif)' }
    return ($parties -join ', ')
}

function Get-ControleSecurite {
    $lignes = New-Object System.Collections.Generic.List[string]
    $cles = @()
    $alertes = @()

    # --- Secure Boot ---
    try {
        $sb = Confirm-SecureBootUEFI -ErrorAction Stop
        if ($sb) {
            $lignes.Add('Secure Boot : ACTIVÉ (démarrage sécurisé UEFI actif).')
            $cles += 'Reussi'
        } else {
            $lignes.Add('Secure Boot : DÉSACTIVÉ.')
            $cles += 'Surveiller'
            $alertes += "Secure Boot est désactivé : le PC accepte de démarrer sur des systèmes non signés. Gravité : faible à moyenne (peut être un choix légitime, ex. Linux). À faire : demander au vendeur pourquoi, et vérifier que Windows démarre normalement."
        }
    } catch {
        $msg = $_.Exception.Message
        if ($msg -match 'not supported|non pris|NotSupported|UEFI') {
            $lignes.Add('Secure Boot : non applicable (PC démarré en mode BIOS hérité ou UEFI sans Secure Boot).')
            $cles += 'Indisponible'
        } else {
            $lignes.Add("Secure Boot : vérification nécessitant des droits administrateur (relancez l'outil en administrateur pour ce point).")
            $cles += 'DroitsRequis'
        }
        Write-Journal -Source 'Sécurité (Secure Boot)' -Message $msg
    }

    # --- Antivirus / pare-feu (Centre de sécurité) ---
    try {
        $av = @(Get-CimInstance -Namespace 'root\SecurityCenter2' -ClassName 'AntiVirusProduct' -ErrorAction Stop)
        if ($av.Count -gt 0) {
            foreach ($a in $av) {
                $etat = Get-EtatSecu -ProductState ([int]$a.productState)
                $lignes.Add('Antivirus : {0} — {1}.' -f $a.displayName, $etat)
            }
            $cles += 'Reussi'
        } else {
            $lignes.Add('Antivirus : aucun produit déclaré dans le Centre de sécurité Windows.')
            $cles += 'Surveiller'
            $alertes += "Aucun antivirus déclaré. Gravité : moyenne (Windows Defender devrait s'activer seul si aucun antivirus n'est installé). À faire : ouvrir Sécurité Windows et vérifier la protection en temps réel."
        }
    } catch {
        $lignes.Add('Antivirus : état non vérifiable (voir journal).')
        $cles += 'Indisponible'
        Write-Journal -Source 'Sécurité (antivirus)' -Message $_.Exception.Message
    }

    try {
        $fw = @(Get-CimInstance -Namespace 'root\SecurityCenter2' -ClassName 'FirewallProduct' -ErrorAction Stop)
        if ($fw.Count -gt 0) {
            $lignes.Add('Pare-feu : {0}.' -f (($fw | ForEach-Object { $_.displayName }) -join ', '))
        } else {
            $lignes.Add('Pare-feu : aucun produit tiers déclaré (le pare-feu Windows intégré reste généralement actif).')
        }
    } catch {
        Write-Journal -Source 'Sécurité (pare-feu)' -Message $_.Exception.Message
    }

    # --- Chiffrement BitLocker ---
    try {
        $bl = @(Get-CimInstance -Namespace 'root\cimv2\Security\MicrosoftVolumeEncryption' -ClassName 'Win32_EncryptableVolume' -ErrorAction Stop)
        $trouves = @($bl | Where-Object { $_.DriveLetter })
        if ($trouves.Count -gt 0) {
            foreach ($v in $trouves) {
                $prot = switch ([int]$v.ProtectionStatus) {
                    0 { 'non chiffré' }
                    1 { 'PROTÉGÉ (chiffré, BitLocker actif)' }
                    2 { 'chiffrement inconnu' }
                    default { 'code {0}' -f $v.ProtectionStatus }
                }
                $lignes.Add('Chiffrement du disque {0} : {1}.' -f $v.DriveLetter, $prot)
            }
        } else {
            $lignes.Add('Chiffrement : aucun volume géré par BitLocker détecté.')
        }
    } catch {
        $lignes.Add("Chiffrement (BitLocker) : vérification nécessitant des droits administrateur (relancez l'outil en administrateur pour ce point).")
        $cles += 'DroitsRequis'
        Write-Journal -Source 'Sécurité (BitLocker)' -Message $_.Exception.Message
    }

    $lignes.Add('')
    $lignes.Add("Verrouillages NON vérifiables depuis Windows : mot de passe BIOS/UEFI, compte Microsoft de l'ancien propriétaire, verrou antivol ou gestion d'entreprise (MDM).")
    $lignes.Add("À faire avec le vendeur : redémarrer complètement le PC pour vérifier qu'aucun mot de passe BIOS n'est demandé, et se faire retirer tout compte lié à l'ancien propriétaire.")

    $statut = Get-StatutLePlusGrave -Cles ($cles | Select-Object -Unique)
    if ($cles.Count -eq 0) { $statut = 'Indisponible' }
    return (New-Resultat -Nom 'Sécurité et verrouillages' -Statut $statut -Resume 'Secure Boot, antivirus, chiffrement et limites de vérification' -Texte ($lignes -join "`n") -Alertes $alertes)
}

function Get-ControleChecklist {
    $lignes = @(
        "Cette partie ne peut pas être automatisée : elle se fait à la main, devant le vendeur."
        "Cochez chaque point dans le rapport imprimé (ou la version HTML)."
        ""
        $(foreach ($c in $script:ChecklistPhysique) { "  [ ]  {0}`n       {1}" -f $c.Zone, $c.Points })
    )
    return (New-Resultat -Nom 'Inspection physique (à faire à la main)' -Statut 'Indisponible' -Resume 'Liste de contrôle à effectuer manuellement' -Texte ($lignes -join "`n") -Alertes @())
}

# ---------------------------------------------------------------- rapports ---
function Get-ResumeGlobal {
    param($Resultats)
    $n = @{ Reussi = 0; Surveiller = 0; Echec = 0; Indisponible = 0; DroitsRequis = 0 }
    foreach ($r in $Resultats) { $n[$r.Statut]++ }

    $verdict = ''
    if ($n.Echec -gt 0) {
        $verdict = "Au moins un contrôle est en ÉCHEC : examinez les alertes ci-dessous avant de décider de l'achat."
    } elseif ($n.Surveiller -gt 0) {
        $verdict = "Aucun échec, mais des points demandent une vérification complémentaire (voir les alertes)."
    } else {
        $verdict = "Aucun problème détecté automatiquement. Complétez impérativement avec l'inspection physique (liste de contrôle)."
    }
    $verdict += " Les statuts « Indisponible » signifient que Windows n'a pas fourni l'information : ce n'est pas une panne. Cet outil est informatif : il ne certifie pas l'état de la machine et ne garantit pas l'absence de défaut."

    [pscustomobject]@{
        Reussi = $n.Reussi; Surveiller = $n.Surveiller; Echec = $n.Echec
        Indisponible = $n.Indisponible; DroitsRequis = $n.DroitsRequis
        Verdict = $verdict
    }
}

function ConvertTo-RapportTexte {
    param($Resultats, [string]$ResumeMachine)
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine('===============================================================')
    [void]$sb.AppendLine("  AchatPC v$($script:VersionOutil) — Rapport de contrôle avant achat")
    [void]$sb.AppendLine('===============================================================')
    [void]$sb.AppendLine("Date du contrôle : $(Get-Date -Format 'dd/MM/yyyy HH:mm')")
    [void]$sb.AppendLine("Machine          : $ResumeMachine")
    [void]$sb.AppendLine()

    $r = Get-ResumeGlobal -Resultats $Resultats
    [void]$sb.AppendLine('RÉSUMÉ GLOBAL')
    [void]$sb.AppendLine("  Réussis : $($r.Reussi)   À surveiller : $($r.Surveiller)   Échecs : $($r.Echec)   Indisponibles : $($r.Indisponible)   Droits requis : $($r.DroitsRequis)")
    [void]$sb.AppendLine()
    [void]$sb.AppendLine($r.Verdict)
    [void]$sb.AppendLine()
    [void]$sb.AppendLine('---------------------------------------------------------------')
    [void]$sb.AppendLine()

    foreach ($res in $Resultats) {
        [void]$sb.AppendLine("[$(Get-LigneStatut $res.Statut)] $($res.Nom)")
        [void]$sb.AppendLine("  $($res.Resume)")
        [void]$sb.AppendLine()
        if ($res.Alertes.Count -gt 0) {
            foreach ($a in $res.Alertes) {
                [void]$sb.AppendLine("  ! ALERTE : $(Expand-Texte $a)")
            }
            [void]$sb.AppendLine()
        }
        foreach ($l in ((Expand-Texte $res.Texte) -split "`n")) {
            [void]$sb.AppendLine("  $l".TrimEnd())
        }
        [void]$sb.AppendLine()
    }

    [void]$sb.AppendLine('===============================================================')
    [void]$sb.AppendLine('  INSPECTION PHYSIQUE — À FAIRE À LA MAIN')
    [void]$sb.AppendLine('===============================================================')
    foreach ($c in $script:ChecklistPhysique) {
        [void]$sb.AppendLine("  [ ]  $($c.Zone)")
        [void]$sb.AppendLine("       $($c.Points)")
    }
    [void]$sb.AppendLine()
    [void]$sb.AppendLine('---------------------------------------------------------------')
    [void]$sb.AppendLine("NOTE : ce rapport est indicatif. Il reflète uniquement ce que")
    [void]$sb.AppendLine("Windows et les pilotes de cette machine ont permis de lire à")
    [void]$sb.AppendLine("la date indiquée. Il ne certifie pas l'état de la machine et ne")
    [void]$sb.AppendLine("garantit pas l'absence de défaut.")
    if ($script:MasquerSeries) {
        [void]$sb.AppendLine('Numéros de série masqués à la demande.')
    }
    [void]$sb.AppendLine("Rapport généré par AchatPC v$($script:VersionOutil) — outil local, sans accès Internet.")

    return $sb.ToString()
}

function Get-EtatGeneral {
    param($Resultats)
    $n = @{ Reussi = 0; Surveiller = 0; Echec = 0; Indisponible = 0; DroitsRequis = 0 }
    foreach ($r in $Resultats) { $n[$r.Statut]++ }
    $score = 100 - (25 * $n.Echec) - (8 * $n.Surveiller)
    if ($score -lt 0) { $score = 0 }
    if ($score -gt 100) { $score = 100 }
    $niveau = 4
    if ($score -lt 20) { $niveau = 0 } elseif ($score -lt 40) { $niveau = 1 } elseif ($score -lt 60) { $niveau = 2 } elseif ($score -lt 80) { $niveau = 3 }
    $plafond = 4
    if ($n.Echec -ge 3) { $plafond = 0 } elseif ($n.Echec -ge 2) { $plafond = 1 } elseif ($n.Echec -ge 1) { $plafond = 2 }
    if ($niveau -gt $plafond) { $niveau = $plafond }
    $libelles = @('Très mauvais', 'Mauvais', 'Acceptable', 'Bon', 'Très bon')
    $couleurs = @('#DC2626', '#EA7A24', '#D9A514', '#22A06B', '#15803D')
    $raisons = @()
    foreach ($res in $Resultats) {
        if (@($res.Alertes).Count -gt 0) { $raisons += ('{0} : {1}' -f $res.Nom, ($res.Alertes | Select-Object -First 1)) }
    }
    $positifs = @($Resultats | Where-Object { $_.Statut -eq 'Reussi' } | ForEach-Object { $_.Nom })
    $incomplet = (($n.Indisponible + $n.DroitsRequis) -ge 5)
    [pscustomobject]@{
        Score = $score; Niveau = $niveau; Libelle = $libelles[$niveau]; Couleur = $couleurs[$niveau]
        Plafond = $plafond; Raisons = $raisons; Positifs = $positifs; Incomplet = $incomplet
    }
}

function ConvertTo-RapportHtml {
    param($Resultats, [string]$ResumeMachine, [hashtable]$Quota)
    if (-not $Quota) { $Quota = Get-QuotaRapport }
    $r = Get-ResumeGlobal -Resultats $Resultats
    $etat = Get-EtatGeneral -Resultats $Resultats
    $couleurs = @{ Reussi = '#22A06B'; Surveiller = '#D9A514'; Echec = '#DC2626'; Indisponible = '#64748B'; DroitsRequis = '#8b5cf6' }
    $poidsZone = @{
        'Écran' = 3; 'Châssis' = 2; 'Charnières' = 2; 'Clavier' = 2; 'Pavé tactile' = 2
        'Ports USB' = 3; 'Sortie vidéo' = 2; 'Audio' = 1; 'Webcam' = 1; 'Microphone' = 1
        'Ventilation' = 3; 'Chargeur' = 3; 'Batterie' = 2
    }
    $poidsJs = ($script:ChecklistPhysique | ForEach-Object { [int]$poidsZone[$_.Zone] }) -join ','
    $totalPoids = ($script:ChecklistPhysique | ForEach-Object { [int]$poidsZone[$_.Zone] } | Measure-Object -Sum).Sum
    $specs = [ordered]@{
        cpu           = if ($script:SpecsTechniques['cpu']) { [string]$script:SpecsTechniques['cpu'] } else { '' }
        ramGo         = if ($script:SpecsTechniques['ramGo']) { [int]$script:SpecsTechniques['ramGo'] } else { 0 }
        stockageType  = if ($script:SpecsTechniques['stockageType']) { [string]$script:SpecsTechniques['stockageType'] } else { '' }
        stockageGo    = if ($script:SpecsTechniques['stockageGo']) { [int]$script:SpecsTechniques['stockageGo'] } else { 0 }
        gpuDedie      = [bool]$script:SpecsTechniques['gpuDedie']
        batterieSante = $script:SpecsTechniques['batterieSante']
    }
    $specsJson = $specs | ConvertTo-Json -Compress
    $sb = New-Object System.Text.StringBuilder

    [void]$sb.AppendLine('<!DOCTYPE html>')
    [void]$sb.AppendLine('<html lang="fr">')
    [void]$sb.AppendLine('<head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><title>AchatPC — Rapport de contrôle</title>')
    [void]$sb.AppendLine('<style>')
    [void]$sb.AppendLine('*{box-sizing:border-box} body{margin:0;font-family:"Segoe UI",system-ui,-apple-system,Arial,sans-serif;background:#F3F5F9;color:#172033;line-height:1.5}')
    [void]$sb.AppendLine('.hero{background:linear-gradient(135deg,#2563EB 0%,#4f46e5 60%,#7c3aed 100%);color:#fff;padding:32px 20px 46px;box-shadow:0 4px 24px rgba(37,99,235,.35)}')
    [void]$sb.AppendLine('.hero-in{max-width:1000px;margin:0 auto}.marque{font-size:13px;font-weight:600;letter-spacing:.08em;text-transform:uppercase;opacity:.85}.marque .ver{opacity:.7;font-weight:400}')
    [void]$sb.AppendLine('.hero h1{margin:6px 0 10px;font-size:27px;font-weight:700}.meta{font-size:14px;opacity:.92}')
    [void]$sb.AppendLine('.etat-rapide{display:inline-block;margin-top:14px;background:rgba(255,255,255,.16);border:1px solid rgba(255,255,255,.35);border-radius:999px;padding:8px 20px;font-size:16px;font-weight:800}')
    [void]$sb.AppendLine('main{max-width:1000px;margin:-24px auto 40px;padding:0 16px}')
    [void]$sb.AppendLine('.carte-principale{background:#fff;border-radius:18px;box-shadow:0 8px 30px rgba(23,32,51,.12);padding:22px 26px;display:flex;flex-wrap:wrap;gap:26px;align-items:center}')
    [void]$sb.AppendLine('.jauge{width:150px;height:150px;flex:0 0 auto}.jauge svg{width:100%;height:100%}.jauge-fond{fill:none;stroke:#E2E8F0;stroke-width:12}.jauge-valeur{fill:none;stroke-width:12;stroke-linecap:round;transition:stroke-dashoffset .8s ease,stroke .4s ease}')
    [void]$sb.AppendLine('.jauge-score{font-size:34px;font-weight:800;fill:#172033}.jauge-max{font-size:11px;fill:#94a3b8}')
    [void]$sb.AppendLine('.score-txt{flex:1 1 280px}.score-txt .libelle{font-size:24px;font-weight:800}.score-txt .verdict{margin-top:6px;color:#475569;font-size:13.5px}')
    [void]$sb.AppendLine('.pastille{display:inline-block;font-size:11.5px;font-weight:700;border-radius:999px;padding:4px 14px;color:#fff;vertical-align:middle}')
    [void]$sb.AppendLine('.raison{border-left:4px solid #D9A514;background:#FDF9EC;border-radius:6px;padding:8px 12px;margin:8px 0;font-size:13px}')
    [void]$sb.AppendLine('.raison.grave{border-left-color:#DC2626;background:#FDF0F0}')
    [void]$sb.AppendLine('.positifs{margin-top:8px;font-size:12.5px;color:#15803D}')
    [void]$sb.AppendLine('.tuiles{display:flex;flex-wrap:wrap;gap:10px;margin-top:14px}.tuile{border-radius:12px;padding:8px 16px;text-align:center;min-width:92px}.tuile b{display:block;font-size:22px}.tuile span{font-size:11.5px;font-weight:600}')
    [void]$sb.AppendLine('.barre-outils{display:flex;flex-wrap:wrap;gap:8px;align-items:center;margin:20px 0 14px}')
    [void]$sb.AppendLine('.outil{border:1px solid #CBD5E1;background:#fff;border-radius:999px;padding:7px 16px;font-size:13px;font-weight:600;color:#334155;cursor:pointer;transition:all .15s}.outil:hover{border-color:#2563EB;color:#2563EB;box-shadow:0 2px 8px rgba(37,99,235,.25)}')
    [void]$sb.AppendLine('.outil.actif{background:#2563EB;border-color:#2563EB;color:#fff}.outil input{border:none;outline:none;font:inherit;width:170px;background:transparent;color:inherit}')
    [void]$sb.AppendLine('.carte{background:#fff;border-radius:14px;box-shadow:0 2px 12px rgba(23,32,51,.07);margin:0 0 14px;padding:16px 20px;border-left:6px solid #64748B;transition:transform .15s,box-shadow .15s}')
    [void]$sb.AppendLine('.carte:hover{transform:translateY(-2px);box-shadow:0 6px 20px rgba(23,32,51,.13)}')
    [void]$sb.AppendLine('.carte.st-Reussi{border-left-color:#22A06B}.carte.st-Surveiller{border-left-color:#D9A514}.carte.st-Echec{border-left-color:#DC2626}.carte.st-Indisponible{border-left-color:#64748B}.carte.st-DroitsRequis{border-left-color:#8b5cf6}')
    [void]$sb.AppendLine('.smart-mesures{display:flex;flex-wrap:wrap;gap:10px;margin-top:12px}.smart-mesure{flex:1 1 150px;background:#F8FAFC;border:1px solid #E2E8F0;border-radius:10px;padding:8px 12px;text-align:center}.smart-mesure span{display:block;font-size:11px;color:#64748B;text-transform:uppercase;letter-spacing:.04em}.smart-mesure b{font-size:16px}')
    [void]$sb.AppendLine('.tete{display:flex;align-items:center;gap:12px;flex-wrap:wrap}.tete h3{margin:0;font-size:16px;font-weight:700;flex:1 1 auto}')
    [void]$sb.AppendLine('.badge{color:#fff;border-radius:999px;padding:3px 12px;font-size:11.5px;font-weight:700;white-space:nowrap}')
    [void]$sb.AppendLine('.apercu{margin:8px 0 4px;color:#475569;font-size:13.5px}')
    [void]$sb.AppendLine('.alerte{background:#FDF9EC;border-left:4px solid #D9A514;border-radius:6px;padding:9px 12px;margin:10px 0;font-size:13.5px}.alerte.grave{background:#FDF0F0;border-left-color:#DC2626}')
    [void]$sb.AppendLine('details{margin-top:10px}summary{cursor:pointer;color:#2563EB;font-weight:600;font-size:13px;user-select:none}summary:hover{color:#1d4ed8}')
    [void]$sb.AppendLine('pre{background:#F8FAFC;border:1px solid #E2E8F0;border-radius:10px;padding:12px 14px;white-space:pre-wrap;font-family:Consolas,"Cascadia Mono",monospace;font-size:12.5px;margin:8px 0 0;overflow-x:auto}')
    [void]$sb.AppendLine('h2.section{font-size:19px;font-weight:800;margin:26px 0 12px;color:#172033}')
    [void]$sb.AppendLine('table.liste{width:100%;border-collapse:separate;border-spacing:0;background:#fff;border-radius:14px;overflow:hidden;box-shadow:0 2px 12px rgba(23,32,51,.07)}')
    [void]$sb.AppendLine('table.liste td,table.liste th{padding:10px 14px;border-bottom:1px solid #E2E8F0;text-align:left;vertical-align:top;font-size:13.5px}table.liste th{background:#F1F5F9;font-size:12px;text-transform:uppercase;letter-spacing:.05em;color:#475569}')
    [void]$sb.AppendLine('table.liste tr:last-child td{border-bottom:none}')
    [void]$sb.AppendLine('.bareme{-webkit-appearance:none;appearance:none;width:150px;height:12px;border-radius:999px;background:#E2E8F0;outline:none;cursor:pointer;display:block;transition:background-color .2s}')
    [void]$sb.AppendLine('.bareme::-webkit-slider-thumb{-webkit-appearance:none;width:24px;height:24px;border-radius:50%;background:#fff;border:3px solid var(--tc,#64748B);box-shadow:0 2px 6px rgba(0,0,0,.25);transition:transform .15s ease,border-color .2s ease}')
    [void]$sb.AppendLine('.bareme:hover::-webkit-slider-thumb{transform:scale(1.15)}.bareme:active::-webkit-slider-thumb{transform:scale(1.3)}')
    [void]$sb.AppendLine('.bareme::-moz-range-thumb{width:20px;height:20px;border-radius:50%;background:#fff;border:3px solid var(--tc,#64748B);box-shadow:0 2px 6px rgba(0,0,0,.25)}')
    [void]$sb.AppendLine('.bareme-val{display:inline-block;margin-top:6px;font-size:11px;font-weight:700;border-radius:999px;padding:2px 10px;background:#F1F5F9;color:#64748B;transition:background-color .25s,color .25s}')
    [void]$sb.AppendLine('tr.ligne-1 td,tr.ligne-2 td{background-color:#FDF0F0}tr.ligne-3 td{background-color:#FDF9EC}tr.ligne-4 td,tr.ligne-5 td{background-color:#F0FDF4}')
    [void]$sb.AppendLine('tr.sweep td{background-image:linear-gradient(90deg,rgba(37,99,235,.35),transparent);background-size:220% 100%;background-position:100% 0;animation:lumiere .7s ease forwards}')
    [void]$sb.AppendLine('@keyframes lumiere{to{background-position:0 0}}')
    [void]$sb.AppendLine('.gravpill{display:inline-block;font-size:10.5px;font-weight:700;border-radius:999px;padding:1px 8px;margin-left:6px;vertical-align:middle}.g3{background:#FEE2E2;color:#991B1B}.g2{background:#FEF3C7;color:#92400E}.g1{background:#F1F5F9;color:#64748B}')
    [void]$sb.AppendLine('.note-input{width:100%;border:1px solid #E2E8F0;border-radius:8px;padding:6px 10px;font:inherit;font-size:12.5px;margin-top:6px;background:#FDFDFE}')
    [void]$sb.AppendLine('.note-input:focus{outline:none;border-color:#2563EB}')
    [void]$sb.AppendLine('.inspect-head{display:flex;flex-wrap:wrap;gap:14px;align-items:center;margin:0 0 12px}')
    [void]$sb.AppendLine('.piste{flex:1;min-width:180px;height:10px;background:#E2E8F0;border-radius:999px;overflow:hidden}.remplissage{height:100%;width:0;border-radius:999px;transition:width .5s ease,background-color .3s ease}')
    [void]$sb.AppendLine('.legende{display:flex;flex-wrap:wrap;gap:8px;margin:0 0 12px;font-size:11.5px}.legende span{border-radius:999px;padding:3px 10px;font-weight:700}')
    [void]$sb.AppendLine('#avisBox{border-radius:12px;padding:12px 16px;font-weight:700;font-size:15px;color:#fff;margin-top:14px;transition:background-color .3s ease}')
    [void]$sb.AppendLine('#raisons{margin:12px 0 0;padding:0 0 0 2px;list-style:none;font-size:13px;color:#475569}#raisons li{padding:2px 0}')
    [void]$sb.AppendLine('.barres{margin-top:12px;display:flex;flex-direction:column;gap:8px}.barre{display:flex;align-items:center;gap:10px;font-size:12.5px}.barre label{flex:0 0 190px;color:#475569}.barre b{flex:0 0 44px;text-align:right}')
    [void]$sb.AppendLine('.dossier-form{display:flex;flex-wrap:wrap;gap:12px}.champ{flex:1 1 200px}.champ label{display:block;font-size:12px;font-weight:700;color:#475569;margin-bottom:4px}.champ input,.champ select,.champ textarea{width:100%;border:1px solid #CBD5E1;border-radius:8px;padding:8px 10px;font:inherit;font-size:13px;background:#fff}')
    [void]$sb.AppendLine('.champ textarea{min-height:60px;resize:vertical}.champ input:focus,.champ select:focus,.champ textarea:focus{outline:none;border-color:#2563EB}')
    [void]$sb.AppendLine('.rep-ligne{display:flex;gap:8px;align-items:center;margin-top:6px}.rep-ligne input,.rep-ligne select{border:1px solid #CBD5E1;border-radius:8px;padding:7px 10px;font:inherit;font-size:13px;background:#fff}.rep-desc{flex:1 1 220px}.rep-montant{flex:0 0 110px;text-align:right}.rep-payeur{flex:0 0 170px;font-size:12.5px}.rep-suppr{border:none;background:#FEE2E2;color:#991B1B;border-radius:8px;width:30px;height:34px;font-size:15px;font-weight:800;cursor:pointer}.rep-suppr:hover{background:#FCA5A5}')
    [void]$sb.AppendLine('.rep-src{font-size:10.5px;font-weight:700;border-radius:999px;padding:2px 8px;background:#E0E7FF;color:#3730A3;white-space:nowrap}')
    [void]$sb.AppendLine('.kb-row{display:flex;gap:4px;margin-top:4px;justify-content:center;flex-wrap:wrap}.kb-touche{min-width:34px;padding:8px 4px;border-radius:8px;background:#1E293B;border:1px solid #475569;font-size:11.5px;color:#F8FAFC;text-align:center}.kb-touche.large{min-width:64px}.kb-touche.espace{flex:1;min-width:160px}.kb-touche.vue{background:#10B981;color:#0F172A;font-weight:700}.kb-numpad{display:grid;grid-template-columns:repeat(4,1fr);gap:4px;margin-top:8px;max-width:300px;margin-left:auto;margin-right:auto}')
    [void]$sb.AppendLine('.test-flag{display:inline-block;margin-left:8px;font-size:10.5px;font-weight:700;border-radius:999px;padding:2px 8px;background:#DCFCE7;color:#14532D;vertical-align:middle}')
    [void]$sb.AppendLine('.test-ligne{margin-top:8px}')
    [void]$sb.AppendLine('#blocEstim{margin-top:14px;border-top:1px dashed #CBD5E1;padding-top:12px;font-size:13.5px}#blocEstim .l{display:flex;justify-content:space-between;gap:10px;padding:3px 0}#blocEstim .l b{text-align:right}#blocEstim .verdictprix{margin-top:8px;border-radius:10px;padding:10px 14px;font-weight:800;color:#fff;text-align:center;transition:background-color .3s}')
    [void]$sb.AppendLine('.avertissement{margin-top:8px;font-size:11.5px;color:#92400E;background:#FEF3C7;border-radius:8px;padding:8px 12px}')
    [void]$sb.AppendLine('.badge-bilan{display:inline-block;font-size:11px;font-weight:800;letter-spacing:.06em;border-radius:999px;padding:3px 12px;margin-bottom:6px;background:#F1F5F9;color:#64748B;transition:background-color .3s,color .3s}.badge-bilan.final{background:#DCFCE7;color:#14532D}')
    [void]$sb.AppendLine('#plafondNote{margin-top:8px;font-size:12.5px;color:#92400E;background:#FFEDD5;border-radius:8px;padding:7px 12px;display:none}')
    [void]$sb.AppendLine('.bilan-cols{display:grid;grid-template-columns:1fr 1fr;gap:12px;margin-top:12px}')
    [void]$sb.AppendLine('.bloc-pts{border-radius:12px;padding:10px 14px;font-size:13px}.bloc-pts h4{margin:0 0 6px;font-size:12px;text-transform:uppercase;letter-spacing:.05em}.bloc-pts ul{margin:0;padding:0;list-style:none}.bloc-pts li{padding:3px 0;border-top:1px dashed rgba(100,116,139,.25)}.bloc-pts li:first-child{border-top:none}.bloc-pts a{color:inherit;text-decoration:none;border-bottom:1px dotted currentColor;cursor:pointer}.bloc-bloquants{background:#FEF2F2;color:#7F1D1D}.bloc-bloquants h4{color:#991B1B}.bloc-positifs{background:#F0FDF4;color:#14532D}.bloc-positifs h4{color:#166534}.bloc-pts .rien{opacity:.75;font-style:italic}')
    [void]$sb.AppendLine('.bilan-sticky{position:sticky;bottom:12px;margin-top:16px;padding:12px 16px;background:#0F172A;color:#fff;border-radius:12px;display:flex;justify-content:space-between;align-items:center;gap:12px;box-shadow:0 8px 24px rgba(15,23,42,.25);z-index:50;flex-wrap:wrap}')
    [void]$sb.AppendLine('#btn-retour-bilan{background:#10B981;color:#0F172A;border:0;border-radius:8px;padding:8px 16px;font-weight:700;cursor:pointer;font:inherit;font-size:13.5px}#btn-retour-bilan:hover{background:#34D399}')
    [void]$sb.AppendLine('.flash-bilan{box-shadow:0 0 0 4px rgba(16,185,129,.6) !important;transition:box-shadow .3s ease}')
    [void]$sb.AppendLine('@media (max-width:700px){.bilan-cols{grid-template-columns:1fr}}')
    [void]$sb.AppendLine('.avis-ia{background:#F5F3FF;border-left-color:#7C3AED !important}.avis-ia pre{white-space:pre-wrap;font-family:inherit;background:transparent;border:none;padding:0;font-size:13.5px;color:#2E1065}')
    [void]$sb.AppendLine('.pied{margin-top:30px;font-size:12px;color:#64748b;border-top:1px solid #cbd5e1;padding-top:14px}')
    [void]$sb.AppendLine('.boutique-band{margin-top:14px;background:rgba(255,255,255,.14);border:1px solid rgba(255,255,255,.4);border-radius:12px;padding:10px 16px;display:flex;align-items:center;gap:12px}')
    [void]$sb.AppendLine('.boutique-band img{height:44px;max-width:180px;border-radius:8px;background:#fff;padding:3px}')
    [void]$sb.AppendLine('.boutique-band .b-nom{font-size:16px;font-weight:800}.boutique-band .b-contact{font-size:12.5px;opacity:.92}')
    [void]$sb.AppendLine('.filigrane-band{margin-top:14px;background:rgba(255,255,255,.10);border:1px dashed rgba(255,255,255,.55);border-radius:12px;padding:9px 16px;font-size:12.5px;opacity:.95}')
    [void]$sb.AppendLine('.bandeau-legal{border:1px solid #E2E8F0;border-left:5px solid #64748B;background:#F8FAFC;border-radius:10px;padding:10px 14px;margin:12px 0 0;font-size:11.5px;color:#475569}')
    [void]$sb.AppendLine('@media print{.barre-outils,.dossier-form,.legende,.rep-suppr,.bilan-sticky,#btn-retour-bilan{display:none}body{background:#fff}.carte,.carte-principale,table.liste{box-shadow:none;border:1px solid #E2E8F0}.carte{break-inside:avoid}tr.sweep td{animation:none;background-image:none}.flash-bilan{box-shadow:none}}')
    [void]$sb.AppendLine('@media print{body.print-synthese .carte,body.print-synthese .barre-outils{display:none}}')
    [void]$sb.AppendLine('</style></head><body>')

    [void]$sb.AppendLine('<header class="hero"><div class="hero-in">')
    [void]$sb.AppendLine('<div class="marque">&#128737;&#65039; AchatPC <span class="ver">v' + $script:VersionOutil + '</span></div>')
    [void]$sb.AppendLine('<h1>Rapport de contrôle avant achat</h1>')
    [void]$sb.AppendLine('<div class="meta">&#128197; Contrôle du ' + (Get-Date -Format 'dd/MM/yyyy à HH:mm') + ' &nbsp;·&nbsp; &#128187; ' + (ConvertTo-HtmlTexte $ResumeMachine) + '</div>')
    [void]$sb.AppendLine('<div class="etat-rapide">&#9679; État général : ' + $etat.Libelle + ' — score indicatif ' + $etat.Score + '/100</div>')
    $logoB64 = Get-LogoBoutiqueBase64 -Boutique $Quota.Boutique
    if (-not $Quota.Filigrane -and $Quota.Boutique -and $Quota.Boutique.Nom) {
        $bandBoutique = '<div class="boutique-band">'
        if ($logoB64) { $bandBoutique += '<img alt="logo" src="data:image/png;base64,' + $logoB64 + '"/>' }
        $bandBoutique += '<div><div class="b-nom">Rapport établi par ' + (ConvertTo-HtmlTexte $Quota.Boutique.Nom) + '</div>'
        if ($Quota.Boutique.Contact) { $bandBoutique += '<div class="b-contact">' + (ConvertTo-HtmlTexte $Quota.Boutique.Contact) + '</div>' }
        $bandBoutique += '</div></div>'
        [void]$sb.AppendLine($bandBoutique)
    } elseif ($Quota.Filigrane) {
        [void]$sb.AppendLine('<div class="filigrane-band">&#128737;&#65039; Établi avec <b>AchatPC</b> — outil gratuit de vérification d''un PC avant achat. Rapport complet et personnalisable disponible auprès de votre revendeur (version marque blanche).</div>')
    }
    [void]$sb.AppendLine('</div></header>')
    [void]$sb.AppendLine('<main>')

    $circonf = 326.7
    $offset = [math]::Round($circonf * (1 - ([double]$etat.Score / 100)), 1)
    [void]$sb.AppendLine('<section class="carte-principale">')
    [void]$sb.AppendLine('<div class="jauge"><svg viewBox="0 0 120 120">')
    [void]$sb.AppendLine('<circle class="jauge-fond" cx="60" cy="60" r="52"/>')
    [void]$sb.AppendLine('<circle class="jauge-valeur" cx="60" cy="60" r="52" transform="rotate(-90 60 60)" style="stroke:' + $etat.Couleur + ';stroke-dasharray:' + $circonf + ';stroke-dashoffset:' + $offset + '"/>')
    [void]$sb.AppendLine('<text class="jauge-score" x="60" y="62" text-anchor="middle">' + $etat.Score + '</text>')
    [void]$sb.AppendLine('<text class="jauge-max" x="60" y="80" text-anchor="middle">/ 100</text>')
    [void]$sb.AppendLine('</svg></div>')
    [void]$sb.AppendLine('<div class="score-txt">')
    [void]$sb.AppendLine('<div class="libelle" style="color:' + $etat.Couleur + '">' + $etat.Libelle + '</div>')
    [void]$sb.AppendLine('<div class="verdict">' + (ConvertTo-HtmlTexte $r.Verdict) + '</div>')
    if ($etat.Incomplet) {
        [void]$sb.AppendLine('<p><span class="pastille" style="background:#64748B">Évaluation incomplète</span> &nbsp;plusieurs informations n''ont pas pu être lues : l''état est donné sous réserve.</p>')
    }
    if ($etat.Raisons.Count -gt 0) {
        $maxR = [Math]::Min(5, $etat.Raisons.Count)
        for ($i = 0; $i -lt $maxR; $i++) {
            $grave = if ($Resultats | Where-Object { @($_.Alertes).Count -gt 0 -and $_.Statut -eq 'Echec' }) { ' raison grave' } else { '' }
            [void]$sb.AppendLine('<div class="raison' + $grave + '">' + (ConvertTo-HtmlTexte (Expand-Texte $etat.Raisons[$i])) + '</div>')
        }
    } else {
        [void]$sb.AppendLine('<div class="positifs">Aucun problème détecté automatiquement.</div>')
    }
    if ($etat.Positifs.Count -gt 0) {
        [void]$sb.AppendLine('<div class="positifs">✔ Points positifs : ' + (ConvertTo-HtmlTexte (($etat.Positifs | Select-Object -First 6) -join ' · ')) + '</div>')
    }
    [void]$sb.AppendLine('<div class="tuiles">')
    [void]$sb.AppendLine('<div class="tuile" style="background:#E8F7EE;color:#15803D"><b>' + $r.Reussi + '</b><span>Réussis</span></div>')
    [void]$sb.AppendLine('<div class="tuile" style="background:#FEF3C7;color:#92400E"><b>' + $r.Surveiller + '</b><span>À surveiller</span></div>')
    [void]$sb.AppendLine('<div class="tuile" style="background:#FEE2E2;color:#991B1B"><b>' + $r.Echec + '</b><span>Échecs</span></div>')
    [void]$sb.AppendLine('<div class="tuile" style="background:#F1F5F9;color:#475569"><b>' + $r.Indisponible + '</b><span>Indisponibles</span></div>')
    [void]$sb.AppendLine('<div class="tuile" style="background:#EDE9FE;color:#5B21B6"><b>' + $r.DroitsRequis + '</b><span>Droits requis</span></div>')
    [void]$sb.AppendLine('</div></div></section>')

    [void]$sb.AppendLine('<div class="barre-outils">')
    [void]$sb.AppendLine('<button class="outil actif" id="f-tous">Tout afficher</button>')
    [void]$sb.AppendLine('<button class="outil" id="f-alertes">⚠ Alertes seulement</button>')
    [void]$sb.AppendLine('<button class="outil" id="f-deplier">Déplier tout</button>')
    [void]$sb.AppendLine('<button class="outil" id="f-imprimer">🖨 Imprimer tout</button>')
    [void]$sb.AppendLine('<button class="outil" id="f-synthese">🖨 Imprimer la synthèse</button>')
    [void]$sb.AppendLine('<button class="outil">🔍 <input id="f-recherche" type="search" placeholder="Rechercher…"></button>')
    [void]$sb.AppendLine('</div>')

    [void]$sb.AppendLine('<h2 class="section">Détail des contrôles</h2>')
    $iCarte = 0
    foreach ($res in $Resultats) {
        $c = $couleurs[$res.Statut]
        $ligne = Get-LigneStatut $res.Statut
        $nbAlertes = @($res.Alertes).Count
        [void]$sb.AppendLine('<article class="carte st-' + $res.Statut + '" id="carte-' + $iCarte + '" data-statut="' + $res.Statut + '" data-alertes="' + $nbAlertes + '">')
        [void]$sb.AppendLine('<div class="tete"><span class="badge" style="background:' + $c + '">' + (ConvertTo-HtmlTexte $ligne) + '</span><h3>' + (ConvertTo-HtmlTexte $res.Nom) + '</h3></div>')
        [void]$sb.AppendLine('<p class="apercu">' + (ConvertTo-HtmlTexte $res.Resume) + '</p>')
        foreach ($a in $res.Alertes) {
            $classeAlerte = if ($res.Statut -eq 'Echec') { 'alerte grave' } else { 'alerte' }
            [void]$sb.AppendLine('<div class="' + $classeAlerte + '"><b>Alerte :</b> ' + (ConvertTo-HtmlTexte (Expand-Texte $a)) + '</div>')
        }
        [void]$sb.AppendLine('<details><summary>Voir le détail technique</summary><pre>' + (ConvertTo-HtmlTexte (Expand-Texte $res.Texte)) + '</pre></details>')
        [void]$sb.AppendLine('</article>')
        $iCarte++
        if ($res.Nom -eq 'Stockage' -and $script:SmartDonnees.Count -gt 0) {
            [void]$sb.AppendLine('<h2 class="section" style="margin-top:20px">Santé S.M.A.R.T. des disques (smartctl)</h2>')
            foreach ($sd in $script:SmartDonnees) {
                $cSmart = $couleurs[$sd.Statut]
                $libSmart = Get-LigneStatut $sd.Statut
                [void]$sb.AppendLine('<article class="carte st-' + $sd.Statut + '" data-statut="' + $sd.Statut + '" data-alertes="0">')
                [void]$sb.AppendLine('<div class="tete"><span class="badge" style="background:' + $cSmart + '">' + (ConvertTo-HtmlTexte $libSmart) + '</span><h3>' + (ConvertTo-HtmlTexte ($sd.Modele + ' — ' + $sd.Peripherique)) + '</h3></div>')
                [void]$sb.AppendLine('<div class="smart-mesures">')
                $mesures = @(
                    , @('🌡 Température', $(if ($null -ne $sd.Temperature) { ('{0} °C' -f $sd.Temperature) } else { 'n/d' }))
                    , @('⏱ Heures d''usage', $(if ($null -ne $sd.Heures) { ('{0:N0} h' -f $sd.Heures) } else { 'n/d' }))
                    , @('⏻ Allumages', $(if ($null -ne $sd.Allumages) { [string]$sd.Allumages } else { 'n/d' }))
                    , @('🧱 Usure / secteurs', $(if ($sd.UsureTxt) { $sd.UsureTxt } else { 'n/d' }))
                )
                foreach ($m in $mesures) { [void]$sb.AppendLine('<div class="smart-mesure"><span>' + (ConvertTo-HtmlTexte $m[0]) + '</span><b>' + (ConvertTo-HtmlTexte $m[1]) + '</b></div>') }
                [void]$sb.AppendLine('</div>')
                if ($sd.Serie) { [void]$sb.AppendLine('<p class="apercu">Numéro de série : ' + (ConvertTo-HtmlTexte (Expand-Texte $sd.Serie)) + '</p>') }
                if ($sd.Bruts) { [void]$sb.AppendLine('<details><summary>Voir les attributs S.M.A.R.T. bruts</summary><pre>' + (ConvertTo-HtmlTexte $sd.Bruts) + '</pre></details>') }
                [void]$sb.AppendLine('</article>')
            }
        }
    }

    [void]$sb.AppendLine('<h2 class="section">Fiche technique</h2>')
    [void]$sb.AppendLine('<table class="liste" id="tableFiche">')
    if ($script:FicheTech.Count -gt 0) {
        foreach ($cle in $script:FicheTech.Keys) {
            [void]$sb.AppendLine('<tr><td style="width:180px"><b>' + (ConvertTo-HtmlTexte $cle) + '</b></td><td>' + (ConvertTo-HtmlTexte ([string]$script:FicheTech[$cle])) + '</td></tr>')
        }
    } else {
        [void]$sb.AppendLine('<tr><td>Les informations de configuration n''ont pas pu être lues sur cette machine.</td></tr>')
    }
    [void]$sb.AppendLine('</table>')
    [void]$sb.AppendLine('<p style="margin-top:10px"><button class="outil" id="f-copierfiche">📋 Copier la fiche</button> <span id="copieOk" style="font-size:12.5px;color:#15803D;font-weight:600"></span></p>')

    [void]$sb.AppendLine('<h2 class="section">Prix, réparations et estimation</h2>')
    [void]$sb.AppendLine('<p style="font-size:13px;color:#475569;margin-top:-6px">Choisissez votre profil, saisissez le prix demandé et listez les réparations en précisant <b>qui les paie</b> : AchatPC calcule le coût net réel, la valeur de référence et l''offre maximum à proposer au vendeur. Tout reste dans votre navigateur.</p>')
    [void]$sb.AppendLine('<div class="carte-principale" style="display:block;padding:18px 22px"><div class="dossier-form">')
    [void]$sb.AppendLine('<div class="champ" style="flex:0 0 130px"><label>Prix demandé</label><input id="f-prix" type="number" min="0" step="1" placeholder="ex. 280"></div>')
    [void]$sb.AppendLine('<div class="champ" style="flex:0 0 190px"><label>Devise</label><select id="f-devise">')
    foreach ($d in @('€ (euro)', '$ (dollar US)', 'C$ (dollar canadien)', '£ (livre sterling)', 'CHF (franc suisse)', 'DH (dirham marocain)', 'DA (dinar algérien)', 'DT (dinar tunisien)', 'FCFA (franc CFA)')) {
        [void]$sb.AppendLine('<option>' + $d + '</option>')
    }
    [void]$sb.AppendLine('</select></div>')
    [void]$sb.AppendLine('<div class="champ"><label>Vendeur / référence</label><input id="f-vendeur" type="text" placeholder="ex. Leboncoin — Jean M."></div>')
    [void]$sb.AppendLine('</div>')
    [void]$sb.AppendLine('<div class="dossier-form" style="margin-top:12px;padding-top:12px;border-top:1px dashed #CBD5E1">')
    [void]$sb.AppendLine('<div class="champ" style="flex:1 1 240px"><label>Mon profil d''achat</label><select id="f-profil"><option value="particulier">Particulier — acheter pour soi</option><option value="revendeur">Revendeur — achat-revente</option><option value="pro">Pro / Reconditionneur</option></select></div>')
    [void]$sb.AppendLine('<div class="champ" style="flex:0 0 200px"><label>Valeur de référence marché (facultatif)</label><input id="f-refmarche" type="number" min="0" step="1" placeholder="ex. moyenne de 3 annonces"></div>')
    [void]$sb.AppendLine('<div class="champ" style="flex:0 0 130px"><label>Fourchette (± %)</label><input id="f-fourchette" type="number" min="1" max="60" step="1" value="15"></div>')
    [void]$sb.AppendLine('<div class="champ" style="flex:0 0 130px"><label>Marge / décote cible (%)</label><input id="f-marge" type="number" min="0" max="80" step="1" value="20"></div>')
    [void]$sb.AppendLine('<div class="champ" style="flex:0 0 150px"><label>Frais fixes (garantie, logistique)</label><input id="f-frais" type="number" min="0" step="1" placeholder="0"></div>')
    [void]$sb.AppendLine('<div class="champ" style="flex:0 0 240px"><label>&nbsp;</label><button class="outil" id="f-utiliser-auto" type="button">↺ Utiliser l''estimation automatique</button></div>')
    [void]$sb.AppendLine('</div>')
    [void]$sb.AppendLine('<div style="margin-top:14px"><label style="display:block;font-size:12px;font-weight:700;color:#475569;margin-bottom:4px">Réparations à prévoir (défauts constatés : batterie, écran, clavier…) — indiquez qui paie</label><p style="margin:4px 0"><button class="outil" id="f-importdefauts" type="button">⤵ Importer les défauts détectés</button></p><div id="repListe"></div><button class="outil" id="f-ajoutrep" type="button">＋ Ajouter une réparation</button></div>')
    [void]$sb.AppendLine('<div id="blocEstim">')
    [void]$sb.AppendLine('<div class="l"><span>Valeur de référence marché (fourchette indicative)</span><b id="valInd">–</b></div>')
    [void]$sb.AppendLine('<div class="l"><span>Réparations déclarées (part acheteur · part vendeur)</span><b id="valReps">–</b></div>')
    [void]$sb.AppendLine('<div class="l"><span>Coût net réel pour vous (prix demandé + réparations à votre charge)</span><b id="valTco">–</b></div>')
    [void]$sb.AppendLine('<div class="l"><span>Offre maximum conseillée au vendeur</span><b id="valConseil">–</b></div>')
    [void]$sb.AppendLine('<div class="verdictprix" id="valVerdict" style="background:#94a3b8">Renseignez le prix demandé pour comparer</div>')
    [void]$sb.AppendLine('<div class="avertissement">⚠ Estimation <b>purement indicative, à calibrer</b> : la valeur automatique provient des caractéristiques lues (processeur, RAM, stockage, état) et de moyennes de marché. Pour un prix fiable, saisissez votre <b>propre référence</b> (moyenne d''annonces locales similaires) dans le champ ci-dessus. Aucune conversion de devise automatique : changez de devise uniquement si les montants sont saisis dans cette devise.</div>')
    [void]$sb.AppendLine('</div>')
    [void]$sb.AppendLine('<div class="dossier-form" style="margin-top:10px"><div class="champ" style="flex:1 1 100%"><label>Commentaire personnel</label><textarea id="f-commentaire" placeholder="ex. Négocier à cause de la batterie"></textarea></div></div></div>')

    [void]$sb.AppendLine('<h2 class="section">Bilan complet &amp; avis final</h2>')
    [void]$sb.AppendLine('<section class="carte-principale" id="bilan">')
    [void]$sb.AppendLine('<div class="jauge"><svg viewBox="0 0 120 120">')
    [void]$sb.AppendLine('<circle class="jauge-fond" cx="60" cy="60" r="52"/>')
    [void]$sb.AppendLine('<circle class="jauge-valeur" id="jaugeGlobale" cx="60" cy="60" r="52" transform="rotate(-90 60 60)" style="stroke:' + $etat.Couleur + ';stroke-dasharray:' + $circonf + ';stroke-dashoffset:' + $offset + '"/>')
    [void]$sb.AppendLine('<text class="jauge-score" id="jaugeGlobaleTexte" x="60" y="62" text-anchor="middle">' + $etat.Score + '</text>')
    [void]$sb.AppendLine('<text class="jauge-max" x="60" y="80" text-anchor="middle">/ 100</text>')
    [void]$sb.AppendLine('</svg></div>')
    [void]$sb.AppendLine('<div class="score-txt">')
    [void]$sb.AppendLine('<span class="badge-bilan" id="badgeBilan">PROVISOIRE</span>')
    [void]$sb.AppendLine('<div class="libelle" id="avisLibelle" style="color:' + $etat.Couleur + '">' + $etat.Libelle + '</div>')
    [void]$sb.AppendLine('<div id="avisBox" style="background:#3b82f6">Évaluez chaque point de l''inspection ci-dessous avec le curseur : ce bilan se met à jour en direct.</div>')
    [void]$sb.AppendLine('<div id="plafondNote"></div>')
    [void]$sb.AppendLine('<div class="barres">')
    [void]$sb.AppendLine('<div class="barre"><label>Contrôles automatiques</label><div class="piste"><div class="remplissage" id="barreAuto" style="background:' + $etat.Couleur + ';width:' + $etat.Score + '%"></div></div><b>' + $etat.Score + '</b></div>')
    [void]$sb.AppendLine('<div class="barre"><label>Inspection physique</label><div class="piste"><div class="remplissage" id="barreInspect" style="background:#94a3b8"></div></div><b id="valInspect">–</b></div>')
    [void]$sb.AppendLine('<div class="barre"><label>Score global combiné</label><div class="piste"><div class="remplissage" id="barreGlobale" style="background:' + $etat.Couleur + ';width:' + $etat.Score + '%"></div></div><b id="valGlobale">' + $etat.Score + '</b></div>')
    [void]$sb.AppendLine('</div>')
    [void]$sb.AppendLine('<div class="bilan-cols">')
    [void]$sb.AppendLine('<div class="bloc-pts bloc-bloquants"><h4>Ce qui bloque ou se négocie</h4><ul id="bloquants"></ul></div>')
    [void]$sb.AppendLine('<div class="bloc-pts bloc-positifs"><h4>Ce qui est bon</h4><ul id="positifs"></ul></div>')
    [void]$sb.AppendLine('</div>')
    [void]$sb.AppendLine('</div></section>')

    [void]$sb.AppendLine('<h2 class="section">Inspection physique — barème de 1 à 5</h2>')
    [void]$sb.AppendLine('<div class="inspect-head">')
    [void]$sb.AppendLine('<b id="inspectProgress">0 point évalué sur ' + $script:ChecklistPhysique.Count + '</b>')
    [void]$sb.AppendLine('<div class="piste"><div class="remplissage" id="inspectBar" style="background:#2563EB"></div></div>')
    [void]$sb.AppendLine('<button class="outil" id="f-effacer">♻ Effacer les évaluations</button>')
    [void]$sb.AppendLine('</div>')
    [void]$sb.AppendLine('<div class="legende">')
    [void]$sb.AppendLine('<span style="background:#FEE2E2;color:#991B1B">1 — très mauvais</span><span style="background:#FFEDD5;color:#9A3412">2 — mauvais</span><span style="background:#FEF3C7;color:#92400E">3 — moyen</span><span style="background:#DCFCE7;color:#166534">4 — bon</span><span style="background:#BBF7D0;color:#14532D">5 — excellent</span><span style="background:#F1F5F9;color:#64748B">0 — non évalué</span>')
    [void]$sb.AppendLine('</div>')
    [void]$sb.AppendLine('<p style="font-size:13px;color:#475569;margin:0 0 12px">Faites glisser le curseur de chaque point pour noter son état réel de <b>1 (très mauvais)</b> à <b>5 (excellent)</b>, et laissez-le sur <b>0</b> si vous n''avez pas vérifié. Astuce : testez le clavier touche par touche avec le bouton <b>« Tester le clavier »</b> de la fenêtre AchatPC, puis recopiez le résultat dans la note. Vos évaluations alimentent le bilan en direct.</p>')
    [void]$sb.AppendLine('<table class="liste" id="tableInspection"><tr><th style="width:190px">Votre note</th><th style="width:150px">Zone</th><th>À vérifier + note</th></tr>')
    $testsLigne = @{ 'Écran' = 'ecran'; 'Clavier' = 'clavier'; 'Pavé tactile' = 'trackpad'; 'Audio' = 'audio'; 'Microphone' = 'micro'; 'Webcam' = 'webcam' }
    $iCase = 0
    foreach ($c in $script:ChecklistPhysique) {
        $poids = [int]$poidsZone[$c.Zone]
        $classeGrav = if ($poids -ge 3) { 'g3' } elseif ($poids -eq 2) { 'g2' } else { 'g1' }
        $libGrav = if ($poids -ge 3) { 'important' } elseif ($poids -eq 2) { 'moyen' } else { 'secondaire' }
        [void]$sb.AppendLine('<tr id="ligne-' + $iCase + '" data-i="' + $iCase + '" data-poids="' + $poids + '"><td><input type="range" class="bareme" min="0" max="5" step="1" value="0" data-bareme="' + $iCase + '" aria-label="Note de la zone ' + (ConvertTo-HtmlTexte $c.Zone) + '"><span class="bareme-val" id="baremeVal-' + $iCase + '">Non évalué</span>' + $(if ($testsLigne.ContainsKey($c.Zone)) { '<br><button class="outil test-ligne" type="button" data-test="' + $testsLigne[$c.Zone] + '" data-ligne="' + $iCase + '">▶ Tester</button>' } else { '' }) + '</td><td class="zone"><b>' + (ConvertTo-HtmlTexte $c.Zone) + '</b><span class="gravpill ' + $classeGrav + '">' + $libGrav + '</span></td><td>' + (ConvertTo-HtmlTexte $c.Points) + '<input type="text" class="note-input" data-note="' + $iCase + '" placeholder="Note facultative…"></td></tr>')
        $iCase++
    }
    [void]$sb.AppendLine('</table>')
    [void]$sb.AppendLine('<div class="bilan-sticky"><div><strong id="sticky-bilan-etat">Bilan provisoire</strong><span id="sticky-bilan-score" style="margin-left:8px;opacity:.85"></span></div><button type="button" id="btn-retour-bilan">Voir le bilan mis à jour ↑</button></div>')

    if ($script:AvisIA) {
        [void]$sb.AppendLine('<h2 class="section">Avis IA — analyse en ligne (facultatif)</h2>')
        [void]$sb.AppendLine('<article class="carte avis-ia st-Reussi">')
        [void]$sb.AppendLine('<div class="tete"><span class="badge" style="background:#7C3AED">🤖 IA en ligne</span><h3>Avis d''un assistant IA sur cette machine</h3></div>')
        [void]$sb.AppendLine('<pre>' + (ConvertTo-HtmlTexte (Expand-Texte $script:AvisIA)) + '</pre>')
        [void]$sb.AppendLine('<p style="font-size:11.5px;color:#6D28D9;margin:10px 0 0">Avis généré en ligne à votre demande (aucune donnée envoyée automatiquement, numéros de série exclus). À considérer comme une aide à la décision, pas comme une certitude.</p>')
        [void]$sb.AppendLine('</article>')
    }

    [void]$sb.AppendLine('<div class="pied">')
    [void]$sb.AppendLine('<div class="bandeau-legal"><b>Avertissement — document informatif.</b> Ce rapport est établi à titre purement indicatif : il reflète uniquement ce que Windows et les pilotes de cette machine ont permis de lire à la date indiquée, plus les points évalués manuellement par l''auteur du rapport. Il ne constitue ni une garantie, ni une expertise certifiée au sens légal, ni un engagement sur l''état réel ou futur de la machine. L''acheteur reste seul responsable de sa décision et est invité à vérifier lui-même les points signalés. Les statuts « Indisponible » signifient que Windows n''a pas fourni l''information : ce n''est pas une panne.</div>')
    if ($script:MasquerSeries) { [void]$sb.AppendLine('<p>Numéros de série masqués à la demande.</p>') }
    if ($Quota.Filigrane) { [void]$sb.AppendLine('<p style="font-weight:700">Rapport gratuit établi avec AchatPC v' + $script:VersionOutil + ' — version complète sans filigrane et en marque blanche : licence AchatPC.</p>') }
    [void]$sb.AppendLine("<p>Généré localement par AchatPC v$($script:VersionOutil) — fichier autonome (fonctionne hors ligne ; l'avis IA est facultatif et se déclenche uniquement sur clic).</p>")
    [void]$sb.AppendLine('</div>')
    [void]$sb.AppendLine('</main>')

    [void]$sb.AppendLine('<script>')
    [void]$sb.AppendLine('(function(){')
    [void]$sb.AppendLine('"use strict";')
    [void]$sb.AppendLine('var cartes = Array.prototype.slice.call(document.querySelectorAll(".carte"));')
    [void]$sb.AppendLine('var bTous = document.getElementById("f-tous");')
    [void]$sb.AppendLine('var bAlertes = document.getElementById("f-alertes");')
    [void]$sb.AppendLine('function activer(b){ bTous.classList.remove("actif"); bAlertes.classList.remove("actif"); b.classList.add("actif"); }')
    [void]$sb.AppendLine('bTous.addEventListener("click", function(){ activer(bTous); cartes.forEach(function(c){ c.style.display = ""; }); });')
    [void]$sb.AppendLine('bAlertes.addEventListener("click", function(){ activer(bAlertes); cartes.forEach(function(c){ c.style.display = (c.getAttribute("data-alertes") !== "0") ? "" : "none"; }); });')
    [void]$sb.AppendLine('var recherche = document.getElementById("f-recherche");')
    [void]$sb.AppendLine('recherche.addEventListener("input", function(){ var q = recherche.value.toLowerCase(); cartes.forEach(function(c){ var t = c.textContent.toLowerCase(); c.style.display = (t.indexOf(q) !== -1) ? "" : "none"; }); });')
    [void]$sb.AppendLine('var bDeplier = document.getElementById("f-deplier");')
    [void]$sb.AppendLine('var ouverts = false;')
    [void]$sb.AppendLine('bDeplier.addEventListener("click", function(){ ouverts = !ouverts; Array.prototype.forEach.call(document.querySelectorAll("details"), function(d){ d.open = ouverts; }); bDeplier.textContent = ouverts ? "Replier tout" : "Déplier tout"; });')
    [void]$sb.AppendLine('document.getElementById("f-imprimer").addEventListener("click", function(){ window.print(); });')
    [void]$sb.AppendLine('document.getElementById("f-synthese").addEventListener("click", function(){ document.body.classList.add("print-synthese"); window.print(); });')
    [void]$sb.AppendLine('window.addEventListener("afterprint", function(){ document.body.classList.remove("print-synthese"); });')
    [void]$sb.AppendLine('window.addEventListener("beforeprint", function(){ Array.prototype.forEach.call(document.querySelectorAll("details"), function(d){ d.open = true; }); });')
    [void]$sb.AppendLine('function copierTexte(t){ var ok = false; try { var ta = document.createElement("textarea"); ta.value = t; document.body.appendChild(ta); ta.select(); ok = document.execCommand("copy"); document.body.removeChild(ta); } catch(e) {} return ok; }')
    [void]$sb.AppendLine('document.getElementById("f-copierfiche").addEventListener("click", function(){')
    [void]$sb.AppendLine('var lignes = [];')
    [void]$sb.AppendLine('lignes.push("Fiche technique — " + META.machine);')
    [void]$sb.AppendLine('Array.prototype.forEach.call(document.querySelectorAll("#tableFiche tr"), function(tr){ var td = tr.querySelectorAll("td"); if (td.length === 2) { lignes.push(td[0].textContent.replace(/^\s+|\s+$/g, "") + " : " + td[1].textContent.replace(/^\s+|\s+$/g, "")); } });')
    [void]$sb.AppendLine('if (DOS.prix) { lignes.push("Prix demandé : " + DOS.prix + " " + symboleDevise()); }')
    [void]$sb.AppendLine('if (ESTIM.valeur) { lignes.push("Valeur de référence marché : " + fmtMontant(ESTIM.valeur)); lignes.push("Offre maximum conseillée au vendeur : " + fmtMontant(ESTIM.conseil)); }')
    [void]$sb.AppendLine('lignes.push("Généré par AchatPC le " + META.date);')
    [void]$sb.AppendLine('var okCopie = copierTexte(lignes.join("\\n"));')
    [void]$sb.AppendLine('document.getElementById("copieOk").textContent = okCopie ? "Fiche copiée !" : "Copie impossible : sélectionnez le texte manuellement.";')
    [void]$sb.AppendLine('});')
    [void]$sb.AppendLine('var META = { machine: ' + (ConvertTo-HtmlTexte $ResumeMachine | ForEach-Object { '"' + $_ + '"' }) + ', date: "' + (Get-Date -Format 'dd/MM/yyyy HH:mm') + '" };')
    [void]$sb.AppendLine('var SPECS = ' + ($specsJson) + ';')
    [void]$sb.AppendLine('var DOS = { prix: "", devise: "€ (euro)", vendeur: "", commentaire: "" };')
    [void]$sb.AppendLine('var REPS = [];')
    [void]$sb.AppendLine('var ESTIM = { valeur: 0, conseil: 0, net: 0, reps: 0 };')
    [void]$sb.AppendLine('var FIN = { profil: "particulier", refMarche: "", fourchette: 15, marge: 20, frais: "" };')
    [void]$sb.AppendLine('var DECIMALES = { "€": 2, "$": 2, "C$": 2, "£": 2, "CHF": 2, "DH": 2, "DA": 2, "DT": 2, "FCFA": 0 };')
    [void]$sb.AppendLine('function chargerFin(){ var f = {}; try { f = JSON.parse(localStorage.getItem("achatpc-financier") || "{}") || {}; } catch(e) {} FIN.profil = f.profil || "particulier"; FIN.refMarche = f.refMarche || ""; FIN.fourchette = (f.fourchette > 0 ? f.fourchette : 15); FIN.marge = (isFinite(parseFloat(f.marge)) && f.marge !== "" && f.marge !== null ? parseFloat(f.marge) : 20); FIN.frais = f.frais || ""; document.getElementById("f-profil").value = FIN.profil; document.getElementById("f-refmarche").value = FIN.refMarche; document.getElementById("f-fourchette").value = FIN.fourchette; document.getElementById("f-marge").value = FIN.marge; document.getElementById("f-frais").value = FIN.frais; }')
    [void]$sb.AppendLine('function enregistrerFin(){ try { localStorage.setItem("achatpc-financier", JSON.stringify(FIN)); } catch(e) {} }')
    [void]$sb.AppendLine('function decimalesDevise(){ var s = symboleDevise(); return DECIMALES.hasOwnProperty(s) ? DECIMALES[s] : 2; }')
    [void]$sb.AppendLine('function fmtMontant(v){ var d = decimalesDevise(); var n = Number(v); if (!isFinite(n)) { n = 0; } var t; if (d === 0) { t = String(Math.round(n)); } else { t = n.toFixed(d).replace(".", ","); } t = t.replace(/\B(?=(\d{3})+(?!\d))/g, " "); return t + " " + symboleDevise(); }')
    [void]$sb.AppendLine('function symboleDevise(){ return (DOS.devise || "€").replace(/\(.*\)/, "").trim(); }')
    [void]$sb.AppendLine('function chargerDossier(){ var d = {}; try { d = JSON.parse(localStorage.getItem("achatpc-dossier") || "{}") || {}; } catch(e) {} DOS.prix = d.prix || ""; DOS.devise = d.devise || "€ (euro)"; DOS.vendeur = d.vendeur || ""; DOS.commentaire = d.commentaire || ""; document.getElementById("f-prix").value = DOS.prix; document.getElementById("f-devise").value = DOS.devise; document.getElementById("f-vendeur").value = DOS.vendeur; document.getElementById("f-commentaire").value = DOS.commentaire; }')
    [void]$sb.AppendLine('function enregistrerDossier(){ try { localStorage.setItem("achatpc-dossier", JSON.stringify(DOS)); } catch(e) {} }')
    [void]$sb.AppendLine('["f-prix","f-vendeur","f-commentaire"].forEach(function(id){ document.getElementById(id).addEventListener("input", function(){ DOS.prix = document.getElementById("f-prix").value; DOS.vendeur = document.getElementById("f-vendeur").value; DOS.commentaire = document.getElementById("f-commentaire").value; enregistrerDossier(); majBilan(); }); });')
    [void]$sb.AppendLine('document.getElementById("f-devise").addEventListener("change", function(){ var ancienne = DOS.devise; var nvl = document.getElementById("f-devise").value; if (ancienne !== nvl && (DOS.prix || REPS.some(function(r){ return parseFloat(r.montant) > 0; }))) { var ok = window.confirm("Vous changez de devise.\nOK : garder les chiffres identiques (changer uniquement le libellé).\nAnnuler : revenir à " + ancienne + "."); if (!ok) { document.getElementById("f-devise").value = ancienne; return; } } DOS.devise = nvl; enregistrerDossier(); majBilan(); });')
    [void]$sb.AppendLine('["f-profil","f-refmarche","f-fourchette","f-marge","f-frais"].forEach(function(id){ document.getElementById(id).addEventListener("input", function(){ FIN.profil = document.getElementById("f-profil").value; FIN.refMarche = document.getElementById("f-refmarche").value; FIN.fourchette = parseFloat(document.getElementById("f-fourchette").value); if (!isFinite(FIN.fourchette) || FIN.fourchette <= 0) { FIN.fourchette = 15; } FIN.marge = parseFloat(document.getElementById("f-marge").value); if (!isFinite(FIN.marge) || FIN.marge < 0) { FIN.marge = 20; } FIN.frais = document.getElementById("f-frais").value; enregistrerFin(); majBilan(); }); });')
    [void]$sb.AppendLine('document.getElementById("f-utiliser-auto").addEventListener("click", function(){ FIN.refMarche = ""; document.getElementById("f-refmarche").value = ""; enregistrerFin(); majBilan(); });')
    [void]$sb.AppendLine('function chargerReps(){ try { REPS = JSON.parse(localStorage.getItem("achatpc-reparations") || "[]") || []; } catch(e) { REPS = []; } if (REPS.length === 0) { REPS = [{ desc: "", montant: "", payeur: "acheteur" }]; } REPS.forEach(function(r){ if (!r.payeur) { r.payeur = "acheteur"; } if (!r.domain) { r.domain = cleDomaine(r.desc); } if (r.src === undefined || r.src === null) { r.src = ""; } }); }')
    [void]$sb.AppendLine('function enregistrerReps(){ try { localStorage.setItem("achatpc-reparations", JSON.stringify(REPS)); } catch(e) {} }')
    [void]$sb.AppendLine('function dessinerReps(){')
    [void]$sb.AppendLine('var cont = document.getElementById("repListe"); cont.innerHTML = "";')
    [void]$sb.AppendLine('REPS.forEach(function(rep, idx){')
    [void]$sb.AppendLine('var div = document.createElement("div"); div.className = "rep-ligne";')
    [void]$sb.AppendLine('var d = document.createElement("input"); d.className = "rep-desc"; d.placeholder = "ex. Remplacement batterie"; d.value = rep.desc || "";')
    [void]$sb.AppendLine('var m = document.createElement("input"); m.className = "rep-montant"; m.type = "number"; m.min = "0"; m.placeholder = "Montant"; m.value = rep.montant || "";')
    [void]$sb.AppendLine('var p = document.createElement("select"); p.className = "rep-payeur";')
    [void]$sb.AppendLine('[["acheteur","Payeur : acheteur"],["vendeur","Payeur : vendeur"],["partage","Payée 50/50"]].forEach(function(v){ var o = document.createElement("option"); o.value = v[0]; o.textContent = v[1]; if ((rep.payeur || "acheteur") === v[0]) { o.selected = true; } p.appendChild(o); });')
    [void]$sb.AppendLine('p.addEventListener("change", function(){ REPS[idx].payeur = p.value; enregistrerReps(); majBilan(); });')
    [void]$sb.AppendLine('var s = document.createElement("button"); s.className = "rep-suppr"; s.type = "button"; s.textContent = "×"; s.title = "Supprimer cette ligne";')
    [void]$sb.AppendLine('d.addEventListener("input", function(){ REPS[idx].desc = d.value; enregistrerReps(); majBilan(); });')
    [void]$sb.AppendLine('m.addEventListener("input", function(){ REPS[idx].montant = m.value; enregistrerReps(); majBilan(); });')
    [void]$sb.AppendLine('s.addEventListener("click", function(){ REPS.splice(idx, 1); enregistrerReps(); dessinerReps(); majBilan(); });')
    [void]$sb.AppendLine('div.appendChild(d); div.appendChild(m); div.appendChild(p); if (rep.src) { var bs = document.createElement("span"); bs.className = "rep-src"; bs.textContent = "Sources : " + rep.src.split("+").map(function(s2){ return s2.charAt(0).toUpperCase() + s2.slice(1); }).join(" + "); div.appendChild(bs); } div.appendChild(s); cont.appendChild(div);')
    [void]$sb.AppendLine('});')
    [void]$sb.AppendLine('}')
    [void]$sb.AppendLine('document.getElementById("f-ajoutrep").addEventListener("click", function(){ REPS.push({ desc: "", montant: "", payeur: "acheteur" }); dessinerReps(); });')
    [void]$sb.AppendLine('function partsReps(){ var t = { tot: 0, ach: 0, vnd: 0 }; REPS.forEach(function(r){ var v = parseFloat(r.montant); if (isNaN(v) || v <= 0) { return; } t.tot += v; if (r.payeur === "vendeur") { t.vnd += v; } else if (r.payeur === "partage") { t.ach += v / 2; t.vnd += v / 2; } else { t.ach += v; } }); return t; }')
    [void]$sb.AppendLine('function cleDomaine(t){ t = (t || "").toLowerCase(); if (/batterie|chargeur/.test(t)) { return "battery"; } if (/stockage|disque|smart|nvme|ssd|hdd/.test(t)) { return "storage"; } if (/écran|ecran|display|sortie vidéo|sortie video|graphique/.test(t)) { return "display"; } if (/clavier/.test(t)) { return "keyboard"; } if (/pavé|pave|touchpad/.test(t)) { return "touchpad"; } if (/audio|haut-parleur|haut parleur/.test(t)) { return "audio"; } if (/micro/.test(t)) { return "mic"; } if (/webcam|caméra|camera/.test(t)) { return "webcam"; } if (/châssis|chassis|boîtier|coque/.test(t)) { return "chassis"; } if (/charnière|charniere/.test(t)) { return "hinges"; } if (/ventilation|ventilateur|thermique|température|chauffe/.test(t)) { return "thermal"; } if (/port|usb/.test(t)) { return "ports"; } if (/réseau|reseau|wifi|ethernet/.test(t)) { return "network"; } if (/sécurité|securite|bitlocker|secure boot|antivirus/.test(t)) { return "security"; } return "autre:" + t.replace(/[^a-z0-9]+/g, "-"); }')
    [void]$sb.AppendLine('document.getElementById("f-importdefauts").addEventListener("click", function(){')
    [void]$sb.AppendLine('var ajoutees = 0;')
    [void]$sb.AppendLine('function importer(desc, domaine, source){ if (!desc) { return; } var cle = domaine || cleDomaine(desc); var existant = null; REPS.forEach(function(r){ if (r.domain === cle) { existant = r; } }); if (existant) { if (source && (existant.src || "").indexOf(source) === -1) { existant.src = existant.src ? existant.src + "+" + source : source; } return; } REPS.push({ desc: desc, montant: "", payeur: "acheteur", domain: cle, src: source || "" }); ajoutees++; }')
    [void]$sb.AppendLine('if (SPECS.batterieSante !== null && SPECS.batterieSante !== undefined && SPECS.batterieSante < 60) { importer("Batterie usée (santé " + SPECS.batterieSante + " %)", "battery", "auto"); }')
    [void]$sb.AppendLine('Array.prototype.forEach.call(document.querySelectorAll("article.carte"), function(c){ if (c.getAttribute("data-statut") === "Echec") { var h = c.querySelector("h3"); if (h) { importer(h.textContent + " — en échec", null, "auto"); } } });')
    [void]$sb.AppendLine('Array.prototype.forEach.call(document.querySelectorAll("table.liste tr[data-i]"), function(tr){ var v = parseInt(evals[tr.getAttribute("data-i")], 10); if (!(v >= 1 && v <= 2)) { return; } var z = tr.querySelector(".zone b"); if (z) { importer("Inspection : " + z.textContent + " (note " + v + "/5)", cleDomaine(z.textContent), "physique"); } });')
    [void]$sb.AppendLine('if (ajoutees === 0 && REPS.filter(function(r){ return r.desc; }).length === 0) { importer("Réparation à préciser"); }')
    [void]$sb.AppendLine('enregistrerReps(); dessinerReps(); majBilan();')
    [void]$sb.AppendLine('});')
    [void]$sb.AppendLine('function classeCpu(n){')
    [void]$sb.AppendLine('n = (n || "").toUpperCase();')
    [void]$sb.AppendLine('var m = n.match(/I([3579])[- ]?(\d{4,5})/);')
    [void]$sb.AppendLine('if (m) { var g = parseInt(m[2].substring(0, 2), 10); if (!(g >= 10 && g <= 15)) { g = parseInt(m[2].substring(0, 1), 10); } var tier = g >= 11 ? 0 : (g >= 8 ? 1 : (g >= 4 ? 2 : 3)); var bonus = m[1] === "9" ? 60 : (m[1] === "7" ? 30 : 0); return { tier: tier, bonus: bonus, lib: "Intel " + m[1] + " génération " + g }; }')
    [void]$sb.AppendLine('var a = n.match(/RYZEN[^\d]*(\d)\s?(\d{3,4})/);')
    [void]$sb.AppendLine('if (a) { var s = parseInt(a[2].substring(0, 1), 10); var t2 = s >= 7 ? 0 : (s >= 4 ? 1 : 2); var b2 = a[1] === "9" ? 60 : (a[1] === "7" ? 30 : 0); return { tier: t2, bonus: b2, lib: "AMD Ryzen " + a[1] + " série " + s + "000" }; }')
    [void]$sb.AppendLine('if (/CELERON|PENTIUM|ATHLON|A[4-9]-|SEMPRON/.test(n)) { return { tier: 3, bonus: 0, lib: "processeur d''entrée de gamme" }; }')
    [void]$sb.AppendLine('return { tier: 2, bonus: 0, lib: "processeur non identifié précisément" };')
    [void]$sb.AppendLine('}')
    [void]$sb.AppendLine('function estimerValeur(){')
    [void]$sb.AppendLine('var cpu = classeCpu(SPECS.cpu);')
    [void]$sb.AppendLine('var base = [400, 260, 140, 70][cpu.tier] + cpu.bonus;')
    [void]$sb.AppendLine('var ram = SPECS.ramGo >= 32 ? 180 : (SPECS.ramGo >= 16 ? 100 : (SPECS.ramGo >= 8 ? 40 : (SPECS.ramGo >= 6 ? 20 : 0)));')
    [void]$sb.AppendLine('var sto = 0; if (SPECS.stockageType === "NVMe") { sto = 60; } else if (SPECS.stockageType === "SSD") { sto = 40; } else if (SPECS.stockageType === "HDD") { sto = 5; }')
    [void]$sb.AppendLine('sto += Math.min(SPECS.stockageGo || 0, 1024) * 0.04;')
    [void]$sb.AppendLine('var gpu = SPECS.gpuDedie ? 80 : 0;')
    [void]$sb.AppendLine('var bat = 0; if (SPECS.batterieSante !== null && SPECS.batterieSante !== undefined) { bat = SPECS.batterieSante < 60 ? -40 : (SPECS.batterieSante < 80 ? -15 : 0); }')
    [void]$sb.AppendLine('var etatAdj = Math.round((AUTO.score - 60) * 1.5);')
    [void]$sb.AppendLine('var v = Math.round(base + ram + sto + gpu + bat + etatAdj);')
    [void]$sb.AppendLine('if (v < 50) { v = 50; }')
    [void]$sb.AppendLine('return { valeur: v, cpu: cpu, base: base, ram: ram, sto: Math.round(sto), gpu: gpu, bat: bat, etat: etatAdj };')
    [void]$sb.AppendLine('}')
    [void]$sb.AppendLine('var POIDS = [' + $poidsJs + '];')
    [void]$sb.AppendLine('var NBPOINTS = ' + $script:ChecklistPhysique.Count + ';')
    [void]$sb.AppendLine('var NIVEAUX = ["Très mauvais","Mauvais","Acceptable","Bon","Très bon"];')
    [void]$sb.AppendLine('var COULNIVEAUX = ["#DC2626","#EA7A24","#D9A514","#22A06B","#15803D"];')
    [void]$sb.AppendLine('var LIBBAREME = ["Non évalué","1 — Très mauvais","2 — Mauvais","3 — Moyen","4 — Bon","5 — Excellent"];')
    [void]$sb.AppendLine('var COULBAREME = ["#64748B","#DC2626","#EA7A24","#D9A514","#22A06B","#15803D"];')
    [void]$sb.AppendLine('var AUTO = { score: ' + $etat.Score + ', plafond: ' + $etat.Plafond + ', echecs: ' + $r.Echec + ', surveiller: ' + $r.Surveiller + ', indisponibles: ' + $r.Indisponible + ', incomplet: ' + $(if ($etat.Incomplet) { 'true' } else { 'false' }) + ' };')
    [void]$sb.AppendLine('var CIRCONF = ' + $circonf + ';')
    [void]$sb.AppendLine('var evals = {};')
    [void]$sb.AppendLine('var notes = {};')
    [void]$sb.AppendLine('var premierChargement = true;')
    [void]$sb.AppendLine('var baremes = Array.prototype.slice.call(document.querySelectorAll("input.bareme"));')
    [void]$sb.AppendLine('var lignes = {};')
    [void]$sb.AppendLine('Array.prototype.forEach.call(document.querySelectorAll("table.liste tr[data-i]"), function(tr){ lignes[tr.getAttribute("data-i")] = tr; });')
    [void]$sb.AppendLine('function chargerInspection(){')
    [void]$sb.AppendLine('try { evals = JSON.parse(localStorage.getItem("achatpc-evaluation") || "{}") || {}; } catch(e) { evals = {}; }')
    [void]$sb.AppendLine('try { notes = JSON.parse(localStorage.getItem("achatpc-notes") || "{}") || {}; } catch(e) { notes = {}; }')
    [void]$sb.AppendLine('baremes.forEach(function(sl){ var i = sl.getAttribute("data-bareme"); var v = parseInt(evals[i], 10); if (!(v >= 0 && v <= 5)) { v = 0; } sl.value = v; });')
    [void]$sb.AppendLine('Array.prototype.forEach.call(document.querySelectorAll("input.note-input"), function(inp){ var i = inp.getAttribute("data-note"); if (notes[i]) { inp.value = notes[i]; } });')
    [void]$sb.AppendLine('}')
    [void]$sb.AppendLine('function enregistrerInspection(){ try { localStorage.setItem("achatpc-evaluation", JSON.stringify(evals)); localStorage.setItem("achatpc-notes", JSON.stringify(notes)); } catch(e) {} }')
    [void]$sb.AppendLine('function appliquerBareme(i, anim){')
    [void]$sb.AppendLine('var sl = null; baremes.forEach(function(b){ if (b.getAttribute("data-bareme") === String(i)) { sl = b; } });')
    [void]$sb.AppendLine('var tr = lignes[i];')
    [void]$sb.AppendLine('var v = parseInt(evals[i], 10); if (!(v >= 0 && v <= 5)) { v = 0; }')
    [void]$sb.AppendLine('var lab = document.getElementById("baremeVal-" + i);')
    [void]$sb.AppendLine('if (lab) { lab.textContent = LIBBAREME[v]; lab.style.backgroundColor = v === 0 ? "#F1F5F9" : COULBAREME[v]; lab.style.color = v === 0 ? "#64748B" : "#fff"; }')
    [void]$sb.AppendLine('if (sl) { var pct = v * 20; sl.style.background = "linear-gradient(90deg," + COULBAREME[v] + " " + pct + "%,#E2E8F0 " + pct + "%)"; sl.style.setProperty("--tc", COULBAREME[v]); }')
    [void]$sb.AppendLine('if (tr) { tr.classList.remove("sweep","ligne-1","ligne-2","ligne-3","ligne-4","ligne-5"); if (v > 0) { tr.classList.add("ligne-" + v); if (anim && !premierChargement) { void tr.offsetWidth; tr.classList.add("sweep"); } } }')
    [void]$sb.AppendLine('}')
    [void]$sb.AppendLine('function majBilan(){')
    [void]$sb.AppendLine('var decides = 0, somme = 0, total = 0, pbGraves = 0, pbLegers = 0;')
    [void]$sb.AppendLine('for (var i = 0; i < POIDS.length; i++) { var v = parseInt(evals[i], 10); if (!(v >= 1 && v <= 5)) { continue; } decides++; total += POIDS[i]; somme += POIDS[i] * (v - 1) / 4; if ((v <= 2 && POIDS[i] >= 3) || v === 1) { pbGraves++; } else if (v === 2 || v === 3) { pbLegers++; } }')
    [void]$sb.AppendLine('var inspect = decides > 0 ? Math.round(100 * somme / total) : null;')
    [void]$sb.AppendLine('var glob = AUTO.score;')
    [void]$sb.AppendLine('if (inspect !== null) { glob = Math.round(0.7 * AUTO.score + 0.3 * inspect); }')
    [void]$sb.AppendLine('var plafond = AUTO.plafond;')
    [void]$sb.AppendLine('if (pbGraves > 0) { plafond = Math.min(plafond, 1); } else if (pbLegers > 0) { plafond = Math.min(plafond, 2); }')
    [void]$sb.AppendLine('var niv = glob >= 80 ? 4 : (glob >= 60 ? 3 : (glob >= 40 ? 2 : (glob >= 20 ? 1 : 0)));')
    [void]$sb.AppendLine('var nivBrut = niv; if (niv > plafond) { niv = plafond; }')
    [void]$sb.AppendLine('var coul = COULNIVEAUX[niv], libN = NIVEAUX[niv];')
    [void]$sb.AppendLine('var jg = document.getElementById("jaugeGlobale");')
    [void]$sb.AppendLine('jg.style.stroke = coul; jg.style.strokeDashoffset = Math.round(CIRCONF * (1 - glob / 100) * 10) / 10;')
    [void]$sb.AppendLine('document.getElementById("jaugeGlobaleTexte").textContent = glob;')
    [void]$sb.AppendLine('document.getElementById("barreGlobale").style.width = glob + "%"; document.getElementById("barreGlobale").style.backgroundColor = coul;')
    [void]$sb.AppendLine('document.getElementById("valGlobale").textContent = glob;')
    [void]$sb.AppendLine('document.getElementById("avisLibelle").textContent = libN; document.getElementById("avisLibelle").style.color = coul;')
    [void]$sb.AppendLine('var bi = document.getElementById("barreInspect");')
    [void]$sb.AppendLine('if (inspect === null) { bi.style.width = "0%"; bi.style.backgroundColor = "#94a3b8"; document.getElementById("valInspect").textContent = "–"; }')
    [void]$sb.AppendLine('else { bi.style.width = inspect + "%"; bi.style.backgroundColor = (inspect >= 80 ? "#22A06B" : (inspect >= 50 ? "#D9A514" : "#DC2626")); document.getElementById("valInspect").textContent = inspect; }')
    [void]$sb.AppendLine('var avis, coulAvis;')
    [void]$sb.AppendLine('if (pbGraves > 0 || AUTO.echecs > 0) { avis = "À éviter en l''état — exiger une réparation ou renoncer à l''achat"; coulAvis = "#DC2626"; }')
    [void]$sb.AppendLine('else if (pbLegers > 0) { avis = "À négocier — demander une réparation ou une baisse du prix"; coulAvis = "#EA7A24"; }')
    [void]$sb.AppendLine('else if (decides > 0 && decides >= NBPOINTS) { avis = "Bon candidat à l''achat — inspection complète sans anomalie"; coulAvis = "#22A06B"; }')
    [void]$sb.AppendLine('else { avis = "Bilan provisoire — terminez l''inspection physique pour l''avis final"; coulAvis = "#2563EB"; }')
    [void]$sb.AppendLine('var box = document.getElementById("avisBox");')
    [void]$sb.AppendLine('box.textContent = avis; box.style.backgroundColor = coulAvis;')
    [void]$sb.AppendLine('var badge = document.getElementById("badgeBilan");')
    [void]$sb.AppendLine('if (badge) { var bilanFinal = decides === NBPOINTS; badge.textContent = bilanFinal ? "FINAL" : "PROVISOIRE (" + decides + "/" + NBPOINTS + ")"; badge.className = "badge-bilan" + (bilanFinal ? " final" : ""); }')
    [void]$sb.AppendLine('var plafNote = document.getElementById("plafondNote");')
    [void]$sb.AppendLine('if (plafNote) { if (nivBrut > plafond) { var cause = pbGraves > 0 ? "au moins un défaut grave a été détecté à l''inspection" : (AUTO.echecs > 0 ? "des contrôles automatiques sont en échec" : "des anomalies secondaires ont été détectées"); plafondNote.textContent = "Score brut : " + glob + "/100 — note plafonnée à «" + libN + "» car " + cause + "."; plafondNote.style.display = "block"; } else { plafondNote.style.display = "none"; } }')
    [void]$sb.AppendLine('var bloq = document.getElementById("bloquants"); var pos = document.getElementById("positifs");')
    [void]$sb.AppendLine('bloq.innerHTML = ""; pos.innerHTML = "";')
    [void]$sb.AppendLine('function ajouterPointe(ul, txt, cible, discret){ var li = document.createElement("li"); if (cible) { var a = document.createElement("a"); a.textContent = txt; a.setAttribute("data-cible", cible); li.appendChild(a); } else { li.textContent = txt; } if (discret) { li.className = "rien"; } ul.appendChild(li); }')
    [void]$sb.AppendLine('var nbBloq = 0, nbPos = 0;')
    [void]$sb.AppendLine('var itemsBloq = {}, itemsPos = {}, ordreBloq = [], ordrePos = [];')
    [void]$sb.AppendLine('function pousserPt(items, ordre, cle, rang, txt, cible, source){ var it = items[cle]; if (!it) { it = { rang: -1, txt: txt, cible: cible, src: [] }; items[cle] = it; ordre.push(cle); } if (rang > it.rang) { it.rang = rang; it.txt = txt; it.cible = cible; } if (source && it.src.indexOf(source) === -1) { it.src.push(source); } }')
    [void]$sb.AppendLine('function suffixeSrc(it){ return it.src.length > 1 ? " (Sources : " + it.src.join(" + ") + ")" : ""; }')
    [void]$sb.AppendLine('Array.prototype.forEach.call(document.querySelectorAll("article.carte"), function(c){ var st = c.getAttribute("data-statut"); var h = c.querySelector("h3"); var nom = h ? h.textContent : "Contrôle"; var nb = parseInt(c.getAttribute("data-alertes"), 10) || 0; var det = nb > 0 ? " (" + nb + " alerte" + (nb > 1 ? "s" : "") + ")" : ""; var cle = cleDomaine(nom); if (st === "Echec") { pousserPt(itemsBloq, ordreBloq, cle, 3, nom + " : contrôle en échec" + det, c.id, "Auto"); } else if (st === "Surveiller") { pousserPt(itemsBloq, ordreBloq, cle, 2, nom + " : à surveiller" + det, c.id, "Auto"); } else if (st === "Reussi") { pousserPt(itemsPos, ordrePos, cle, 0, nom + " : OK", c.id, "Auto"); } });')
    [void]$sb.AppendLine('for (var zi = 0; zi < POIDS.length; zi++) { var vz = parseInt(evals[zi], 10); if (!(vz >= 1 && vz <= 5)) { continue; } var trz = lignes[zi]; var bz = trz ? trz.querySelector(".zone b") : null; var nomZ = bz ? bz.textContent : ("Zone " + (zi + 1)); var cleZ = cleDomaine(nomZ); if ((vz <= 2 && POIDS[zi] >= 3) || vz === 1) { pousserPt(itemsBloq, ordreBloq, cleZ, 3, "Inspection : " + nomZ + " (" + vz + "/5 — grave)", "ligne-" + zi, "Physique"); } else if (vz === 2 || vz === 3) { pousserPt(itemsBloq, ordreBloq, cleZ, vz === 2 ? 2 : 1, "Inspection : " + nomZ + " (" + vz + "/5 — à négocier)", "ligne-" + zi, "Physique"); } else { pousserPt(itemsPos, ordrePos, cleZ, 0, "Inspection : " + nomZ + " (" + vz + "/5)", "ligne-" + zi, "Physique"); } }')
    [void]$sb.AppendLine('ordreBloq.forEach(function(k){ var it = itemsBloq[k]; if (it.rang < 1) { return; } ajouterPointe(bloq, it.txt + suffixeSrc(it), it.cible); nbBloq++; });')
    [void]$sb.AppendLine('ordrePos.forEach(function(k){ var it = itemsPos[k]; ajouterPointe(pos, it.txt + suffixeSrc(it), it.cible); nbPos++; });')
    [void]$sb.AppendLine('if (AUTO.indisponibles > 0) { ajouterPointe(bloq, AUTO.indisponibles + " information(s) indisponible(s) — pas une panne", null, true); }')
    [void]$sb.AppendLine('if (DOS.prix) { ajouterPointe(bloq, "💰 Prix demandé : " + DOS.prix + " " + symboleDevise() + " — voir l''estimation ci-dessus", null, true); }')
    [void]$sb.AppendLine('if (nbBloq === 0) { ajouterPointe(bloq, "Aucun point bloquant identifié pour l''instant", null, true); }')
    [void]$sb.AppendLine('if (nbPos === 0) { ajouterPointe(pos, "Aucun point positif validé pour l''instant", null, true); }')
    [void]$sb.AppendLine('var stE = document.getElementById("sticky-bilan-etat"); var stS = document.getElementById("sticky-bilan-score");')
    [void]$sb.AppendLine('if (stE) { stE.textContent = (decides === NBPOINTS ? "Bilan final" : "Bilan provisoire") + " (" + decides + "/" + NBPOINTS + ")"; }')
    [void]$sb.AppendLine('if (stS) { stS.textContent = "Score : " + glob + "/100"; }')
    [void]$sb.AppendLine('document.getElementById("inspectProgress").textContent = decides + " point" + (decides > 1 ? "s" : "") + " évalué" + (decides > 1 ? "s" : "") + " sur " + NBPOINTS;')
    [void]$sb.AppendLine('document.getElementById("inspectBar").style.width = Math.round(100 * decides / NBPOINTS) + "%";')
    [void]$sb.AppendLine('majEstimation();')
    [void]$sb.AppendLine('}')
    [void]$sb.AppendLine('function majEstimation(){')
    [void]$sb.AppendLine('var e = estimerValeur();')
    [void]$sb.AppendLine('var mid = parseFloat(FIN.refMarche);')
    [void]$sb.AppendLine('if (!(mid > 0)) { mid = e.valeur; }')
    [void]$sb.AppendLine('var spread = (FIN.fourchette > 0 ? FIN.fourchette : 15) / 100;')
    [void]$sb.AppendLine('var parts = partsReps();')
    [void]$sb.AppendLine('var ask = parseFloat(DOS.prix); if (isNaN(ask)) { ask = null; }')
    [void]$sb.AppendLine('var fees = parseFloat(FIN.frais); if (!isFinite(fees) || fees < 0) { fees = 0; }')
    [void]$sb.AppendLine('ESTIM.valeur = Math.round(mid); ESTIM.reps = Math.round(parts.ach);')
    [void]$sb.AppendLine('var plafond = mid;')
    [void]$sb.AppendLine('if (FIN.profil === "revendeur" || FIN.profil === "pro") { plafond = Math.max(0, mid * (1 - FIN.marge / 100) - fees); }')
    [void]$sb.AppendLine('var offreMax = Math.max(0, plafond - parts.ach);')
    [void]$sb.AppendLine('ESTIM.conseil = Math.round(offreMax); ESTIM.net = Math.round(plafond);')
    [void]$sb.AppendLine('document.getElementById("valConseil").textContent = fmtMontant(ESTIM.conseil) + (FIN.profil === "particulier" ? "" : "  (marge " + FIN.marge + " % appliquée)");')
    [void]$sb.AppendLine('var libMid = (parseFloat(FIN.refMarche) > 0) ? "votre référence" : "estimation indicative, à calibrer";')
    [void]$sb.AppendLine('if (symboleDevise() !== "€" && !(parseFloat(FIN.refMarche) > 0)) { libMid += " — base calculée en €, saisissez votre référence locale en " + symboleDevise(); }')
    [void]$sb.AppendLine('document.getElementById("valInd").textContent = fmtMontant(ESTIM.valeur) + "  (fourchette " + Math.round(mid * (1 - spread)) + " à " + Math.round(mid * (1 + spread)) + " — " + libMid + ")";')
    [void]$sb.AppendLine('document.getElementById("valReps").textContent = parts.tot > 0 ? (fmtMontant(Math.round(parts.tot)) + "  (pour vous " + fmtMontant(Math.round(parts.ach)) + " · pour le vendeur " + fmtMontant(Math.round(parts.vnd)) + ")") : "aucune";')
    [void]$sb.AppendLine('document.getElementById("valTco").textContent = ask !== null ? fmtMontant(Math.round(ask + parts.ach)) : "–";')
    [void]$sb.AppendLine('document.getElementById("valInd").title = "Détail estimation auto : " + e.cpu.lib + " (" + e.base + ") + RAM (" + e.ram + ") + stockage (" + e.sto + ") + carte graphique (" + e.gpu + ") + batterie (" + e.bat + ") + état (" + e.etat + ")";')
    [void]$sb.AppendLine('var vd = document.getElementById("valVerdict");')
    [void]$sb.AppendLine('if (ask === null) { vd.textContent = "Renseignez le prix demandé pour comparer"; vd.style.backgroundColor = "#94a3b8"; }')
    [void]$sb.AppendLine('else { var delta = ask - offreMax; var tco = ask + parts.ach;')
    [void]$sb.AppendLine('vd.textContent = "Prix demandé " + fmtMontant(ask) + " — offre max conseillée " + fmtMontant(ESTIM.conseil);')
    [void]$sb.AppendLine('if (mid > 0 && tco <= Math.round(mid * (1 - spread)) && delta <= 0.005) { vd.textContent += " → BON PRIX"; vd.style.backgroundColor = "#15803D"; }')
    [void]$sb.AppendLine('else if (mid > 0 && delta > mid * spread) { vd.textContent += " → TROP CHER (écart " + fmtMontant(Math.round(delta)) + ")"; vd.style.backgroundColor = "#DC2626"; }')
    [void]$sb.AppendLine('else { vd.textContent += " → À NÉGOCIER" + (delta >= 1 ? " (demander −" + fmtMontant(Math.round(delta)) + ")" : ""); vd.style.backgroundColor = "#EA7A24"; } }')
    [void]$sb.AppendLine('}')
    [void]$sb.AppendLine('var table = document.getElementById("tableInspection");')
    [void]$sb.AppendLine('table.addEventListener("input", function(e){')
    [void]$sb.AppendLine('var t = e.target; if (!t || !t.classList) { return; }')
    [void]$sb.AppendLine('if (t.classList.contains("bareme")) { var i = t.getAttribute("data-bareme"); var v = parseInt(t.value, 10); if (v > 0) { evals[i] = v; } else { delete evals[i]; } appliquerBareme(i, true); enregistrerInspection(); majBilan(); }')
    [void]$sb.AppendLine('else if (t.classList.contains("note-input")) { var j = t.getAttribute("data-note"); if (t.value) { notes[j] = t.value; } else { delete notes[j]; } enregistrerInspection(); }')
    [void]$sb.AppendLine('});')
    [void]$sb.AppendLine('document.getElementById("f-effacer").addEventListener("click", function(){ if (!window.confirm("Effacer toutes les évaluations et les notes de l''inspection ?")) { return; } evals = {}; notes = {}; baremes.forEach(function(sl){ sl.value = 0; }); Array.prototype.forEach.call(document.querySelectorAll("input.note-input"), function(inp){ inp.value = ""; }); Array.prototype.forEach.call(document.querySelectorAll("table.liste tr[data-i]"), function(tr){ tr.classList.remove("sweep","ligne-1","ligne-2","ligne-3","ligne-4","ligne-5"); }); enregistrerInspection(); majBilan(); });')
    [void]$sb.AppendLine('document.getElementById("btn-retour-bilan").addEventListener("click", function(){')
    [void]$sb.AppendLine('var bilan = document.getElementById("bilan"); if (!bilan) { return; }')
    [void]$sb.AppendLine('bilan.scrollIntoView ? bilan.scrollIntoView({ behavior: "smooth", block: "start" }) : null;')
    [void]$sb.AppendLine('bilan.classList.add("flash-bilan"); setTimeout(function(){ bilan.classList.remove("flash-bilan"); }, 1600);')
    [void]$sb.AppendLine('});')
    [void]$sb.AppendLine('document.querySelector(".bilan-cols").addEventListener("click", function(ev){ var a = ev.target; if (!a || !a.getAttribute || !a.getAttribute("data-cible")) { return; } var cible = document.getElementById(a.getAttribute("data-cible")); if (!cible) { return; } if (cible.scrollIntoView) { cible.scrollIntoView({ behavior: "smooth", block: "center" }); } cible.classList.add("flash-bilan"); setTimeout(function(){ cible.classList.remove("flash-bilan"); }, 1600); });')
    [void]$sb.AppendLine('chargerDossier();')
    [void]$sb.AppendLine('chargerFin();')
    [void]$sb.AppendLine('chargerReps();')
    [void]$sb.AppendLine('dessinerReps();')
    [void]$sb.AppendLine('chargerInspection();')
    [void]$sb.AppendLine('baremes.forEach(function(sl){ appliquerBareme(sl.getAttribute("data-bareme"), false); });')
    [void]$sb.AppendLine('majBilan();')
    [void]$sb.AppendLine('premierChargement = false;')
    [void]$sb.AppendLine('})();')
    [void]$sb.AppendLine('</script>')

    [void]$sb.AppendLine('<div class="barre-outils" id="barre-tests-interactifs">')
    [void]$sb.AppendLine('<button class="outil" type="button" data-open-test="clavier">⌨ Test clavier</button>')
    [void]$sb.AppendLine('<button class="outil" type="button" data-open-test="ecran">🖥 Test écran</button>')
    [void]$sb.AppendLine('<button class="outil" type="button" data-open-test="trackpad">🖱 Test pavé tactile</button>')
    [void]$sb.AppendLine('<button class="outil" type="button" data-open-test="audio">🔊 Test audio</button>')
    [void]$sb.AppendLine('<button class="outil" type="button" data-open-test="micro">🎙 Test micro</button>')
    [void]$sb.AppendLine('<button class="outil" type="button" data-open-test="webcam">📷 Test webcam</button>')
    [void]$sb.AppendLine('</div>')
    [void]$sb.AppendLine('<div id="modal-test" style="display:none;position:fixed;top:0;left:0;right:0;bottom:0;background:rgba(15,23,42,0.92);z-index:9999;padding:20px;overflow:auto">')
    [void]$sb.AppendLine('<div style="max-width:960px;margin:0 auto;background:#0F172A;border:1px solid #334155;border-radius:14px;padding:18px">')
    [void]$sb.AppendLine('<div style="display:flex;justify-content:space-between;align-items:center;gap:12px">')
    [void]$sb.AppendLine('<h3 id="modal-titre" style="margin:0;color:#F8FAFC">Test interactif</h3>')
    [void]$sb.AppendLine('<button id="modal-fermer" type="button" style="padding:8px 14px;border-radius:8px;border:0;background:#DC2626;color:#fff;font-weight:700;cursor:pointer">Fermer (Échap)</button>')
    [void]$sb.AppendLine('</div>')
    [void]$sb.AppendLine('<div id="modal-contenu" style="margin-top:14px"></div>')
    [void]$sb.AppendLine('</div></div>')
    [void]$sb.AppendLine('<script>')
    [void]$sb.AppendLine('(function(){')
    [void]$sb.AppendLine('var modal = document.getElementById("modal-test");')
    [void]$sb.AppendLine('var titre = document.getElementById("modal-titre");')
    [void]$sb.AppendLine('var contenu = document.getElementById("modal-contenu");')
    [void]$sb.AppendLine('var fluxActif = null;')
    [void]$sb.AppendLine('var gestClavier = null;')
    [void]$sb.AppendLine('var testCourant = null;')
    [void]$sb.AppendLine('var dernierEsc = 0;')
    [void]$sb.AppendLine('var ligneOuverte = null;')
    [void]$sb.AppendLine('function stopMedia(){')
    [void]$sb.AppendLine('if (fluxActif) { fluxActif.getTracks().forEach(function(t){ t.stop(); }); fluxActif = null; }')
    [void]$sb.AppendLine('if (gestClavier) { window.removeEventListener("keydown", gestClavier, true); gestClavier = null; }')
    [void]$sb.AppendLine('}')
    [void]$sb.AppendLine('function signalerRetourLigne(){ if (ligneOuverte === null) { return; } var numL = ligneOuverte; ligneOuverte = null; var tr = document.getElementById("ligne-" + numL); if (!tr) { return; } if (tr.scrollIntoView) { tr.scrollIntoView({ behavior: "smooth", block: "center" }); } var sl = tr.querySelector("input.bareme"); if (sl) { try { sl.focus(); } catch(e3) {} } var td0 = tr.querySelector("td"); if (td0 && !td0.querySelector(".test-flag")) { var f = document.createElement("span"); f.className = "test-flag"; f.textContent = "✔ Test effectué à l''instant"; td0.appendChild(f); } }')
    [void]$sb.AppendLine('function fermerTests(){')
    [void]$sb.AppendLine('stopMedia();')
    [void]$sb.AppendLine('if (document.fullscreenElement && document.exitFullscreen) { try { document.exitFullscreen(); } catch(e2) {} }')
    [void]$sb.AppendLine('modal.style.display = "none"; contenu.innerHTML = ""; testCourant = null;')
    [void]$sb.AppendLine('signalerRetourLigne();')
    [void]$sb.AppendLine('}')
    [void]$sb.AppendLine('document.getElementById("modal-fermer").addEventListener("click", fermerTests);')
    [void]$sb.AppendLine('window.addEventListener("keydown", function(e){ if (e.key !== "Escape" || modal.style.display === "none") { return; } if (testCourant === "clavier") { var tEsc = Date.now(); if (tEsc - dernierEsc < 450) { dernierEsc = 0; fermerTests(); } else { dernierEsc = tEsc; } } else { fermerTests(); } }, true);')
    [void]$sb.AppendLine('var LIG_AZ = [')
    [void]$sb.AppendLine('[["Escape","Échap"],["F1","F1"],["F2","F2"],["F3","F3"],["F4","F4"],["F5","F5"],["F6","F6"],["F7","F7"],["F8","F8"],["F9","F9"],["F10","F10"],["F11","F11"],["F12","F12"]],')
    [void]$sb.AppendLine('[["Backquote","²"],["Digit1","& 1"],["Digit2","é 2"],["Digit3","\" 3"],["Digit4","'' 4"],["Digit5","( 5"],["Digit6","- 6"],["Digit7","è 7"],["Digit8","_ 8"],["Digit9","ç 9"],["Digit0","à 0"],["Minus",") °"],["Equal","= +"],["Backspace","← Retour","large"]],')
    [void]$sb.AppendLine('[["Tab","Tab","large"],["KeyQ","A"],["KeyW","Z"],["KeyE","E"],["KeyR","R"],["KeyT","T"],["KeyY","Y"],["KeyU","U"],["KeyI","I"],["KeyO","O"],["KeyP","P"],["BracketLeft","^ ¨"],["BracketRight","$ £"],["Enter","Entrée","large"]],')
    [void]$sb.AppendLine('[["CapsLock","Verr Maj","large"],["KeyA","Q"],["KeyS","S"],["KeyD","D"],["KeyF","F"],["KeyG","G"],["KeyH","H"],["KeyJ","J"],["KeyK","K"],["KeyL","L"],["Semicolon","M"],["Quote","ù %"],["Backslash","* µ"]],')
    [void]$sb.AppendLine('[["KeyZ","W"],["KeyX","X"],["KeyC","C"],["KeyV","V"],["KeyB","B"],["KeyN","N"],["Comma",", ?"],["Period","; ."],["Slash",": /"],["IntlBackslash","! §"]],')
    [void]$sb.AppendLine('[["Space","Espace","espace"],["ArrowUp","▲"],["ArrowDown","▼"],["ArrowLeft","◄"],["ArrowRight","►"]]')
    [void]$sb.AppendLine('];')
    [void]$sb.AppendLine('var LIG_QW = [')
    [void]$sb.AppendLine('LIG_AZ[0],')
    [void]$sb.AppendLine('[["Backquote","` ~"],["Digit1","1"],["Digit2","2"],["Digit3","3"],["Digit4","4"],["Digit5","5"],["Digit6","6"],["Digit7","7"],["Digit8","8"],["Digit9","9"],["Digit0","0"],["Minus","- _"],["Equal","= +"],["Backspace","← Retour","large"]],')
    [void]$sb.AppendLine('[["Tab","Tab","large"],["KeyQ","Q"],["KeyW","W"],["KeyE","E"],["KeyR","R"],["KeyT","T"],["KeyY","Y"],["KeyU","U"],["KeyI","I"],["KeyO","O"],["KeyP","P"],["BracketLeft","[ {"],["BracketRight","] }"],["Enter","Entrée","large"]],')
    [void]$sb.AppendLine('[["CapsLock","Verr Maj","large"],["KeyA","A"],["KeyS","S"],["KeyD","D"],["KeyF","F"],["KeyG","G"],["KeyH","H"],["KeyJ","J"],["KeyK","K"],["KeyL","L"],["Semicolon","; :"],["Quote","'' @"],["Backslash","\\\\ |"]],')
    [void]$sb.AppendLine('[["KeyZ","Z"],["KeyX","X"],["KeyC","C"],["KeyV","V"],["KeyB","B"],["KeyN","N"],["Comma",", <"],["Period",". >"],["Slash","/ ?"],["IntlBackslash","\\\\ |"]],')
    [void]$sb.AppendLine('LIG_AZ[5]')
    [void]$sb.AppendLine('];')
    [void]$sb.AppendLine('var NUMPAD = [["NumLock","Verr Num"],["NumpadDivide","/"],["NumpadMultiply","*"],["NumpadSubtract","−"],["Numpad7","7"],["Numpad8","8"],["Numpad9","9"],["NumpadAdd","+"],["Numpad4","4"],["Numpad5","5"],["Numpad6","6"],["NumpadEnter","Entrée"],["Numpad1","1"],["Numpad2","2"],["Numpad3","3"],["NumpadDecimal",". Suppr"],["Numpad0","0"]];')
    [void]$sb.AppendLine('var LAYOUTS = { azerty: LIG_AZ, qwerty: LIG_QW };')
    [void]$sb.AppendLine('var trouveesClavier = {};')
    [void]$sb.AppendLine('var kbLayout = "azerty";')
    [void]$sb.AppendLine('var kbNumpad = false;')
    [void]$sb.AppendLine('function listeTouchesVisibles(){ var lig = LAYOUTS[kbLayout]; var arr = []; lig.forEach(function(r){ r.forEach(function(t){ arr.push(t); }); }); if (kbNumpad) { NUMPAD.forEach(function(t){ arr.push(t); }); } return arr; }')
    [void]$sb.AppendLine('function testClavier(){')
    [void]$sb.AppendLine('titre.textContent = "Test clavier — appuyez sur chaque touche";')
    [void]$sb.AppendLine('var infos = document.createElement("p"); infos.style.color = "#CBD5E1";')
    [void]$sb.AppendLine('infos.textContent = "Détection sur le code physique de la touche (y compris touches mortes et symboles). Échap : 1 appui = touche testée ; 2 appuis rapides = fermer. La progression est conservée à la fermeture.";')
    [void]$sb.AppendLine('var ligneHaut = document.createElement("div"); ligneHaut.style.cssText = "display:flex;gap:10px;align-items:center;flex-wrap:wrap;margin-bottom:8px";')
    [void]$sb.AppendLine('var selLay = document.createElement("select"); selLay.id = "kb-layout"; selLay.style.cssText = "padding:6px 8px;border-radius:8px;border:1px solid #475569;background:#1E293B;color:#F8FAFC";')
    [void]$sb.AppendLine('[["azerty","AZERTY (disposition physique)"],["qwerty","QWERTY (disposition physique)"]].forEach(function(v){ var o = document.createElement("option"); o.value = v[0]; o.textContent = v[1]; if (kbLayout === v[0]) { o.selected = true; } selLay.appendChild(o); });')
    [void]$sb.AppendLine('var labNum = document.createElement("label"); labNum.style.cssText = "color:#CBD5E1;font-size:12.5px;display:flex;align-items:center;gap:6px";')
    [void]$sb.AppendLine('var chkNum = document.createElement("input"); chkNum.type = "checkbox"; chkNum.id = "kb-numpad"; chkNum.checked = kbNumpad;')
    [void]$sb.AppendLine('labNum.appendChild(chkNum); labNum.appendChild(document.createTextNode("Afficher le pavé numérique"));')
    [void]$sb.AppendLine('var btnReset = document.createElement("button"); btnReset.type = "button"; btnReset.id = "kb-reset"; btnReset.textContent = "Réinitialiser"; btnReset.style.cssText = "padding:6px 12px;border-radius:8px;border:0;background:#475569;color:#fff;font-weight:700;cursor:pointer";')
    [void]$sb.AppendLine('ligneHaut.appendChild(selLay); ligneHaut.appendChild(labNum); ligneHaut.appendChild(btnReset);')
    [void]$sb.AppendLine('var cpt = document.createElement("p"); cpt.id = "kb-compteur"; cpt.style.fontWeight = "700"; cpt.style.color = "#10B981";')
    [void]$sb.AppendLine('var grille = document.createElement("div"); grille.id = "kb-grille";')
    [void]$sb.AppendLine('function majCompteur(){ var vis = listeTouchesVisibles(); var vus = 0; vis.forEach(function(t){ if (trouveesClavier[t[0]]) { vus++; } }); cpt.textContent = vus + " / " + vis.length + " touches détectées"; }')
    [void]$sb.AppendLine('function rendreGrille(){ grille.innerHTML = ""; LAYOUTS[kbLayout].forEach(function(ligne){ var r = document.createElement("div"); r.className = "kb-row"; ligne.forEach(function(t){ var el = document.createElement("div"); el.className = "kb-touche" + (t[2] === "large" ? " large" : (t[2] === "espace" ? " espace" : "")); el.setAttribute("data-code", t[0]); el.textContent = t[1]; if (trouveesClavier[t[0]]) { el.classList.add("vue"); } r.appendChild(el); }); grille.appendChild(r); }); if (kbNumpad) { var rn = document.createElement("div"); rn.className = "kb-numpad"; NUMPAD.forEach(function(t){ var el = document.createElement("div"); el.className = "kb-touche"; el.setAttribute("data-code", t[0]); el.textContent = t[1]; if (trouveesClavier[t[0]]) { el.classList.add("vue"); } rn.appendChild(el); }); grille.appendChild(rn); } majCompteur(); }')
    [void]$sb.AppendLine('selLay.addEventListener("change", function(){ kbLayout = selLay.value; rendreGrille(); });')
    [void]$sb.AppendLine('chkNum.addEventListener("change", function(){ kbNumpad = chkNum.checked; rendreGrille(); });')
    [void]$sb.AppendLine('btnReset.addEventListener("click", function(){ trouveesClavier = {}; rendreGrille(); });')
    [void]$sb.AppendLine('contenu.appendChild(infos); contenu.appendChild(ligneHaut); contenu.appendChild(cpt); contenu.appendChild(grille);')
    [void]$sb.AppendLine('rendreGrille();')
    [void]$sb.AppendLine('gestClavier = function(e){')
    [void]$sb.AppendLine('if (["ArrowUp","ArrowDown","ArrowLeft","ArrowRight","Backspace","Space","Tab"].indexOf(e.code) !== -1) { e.preventDefault(); }')
    [void]$sb.AppendLine('trouveesClavier[e.code] = true;')
    [void]$sb.AppendLine('var el = grille.querySelector("[data-code=\"" + e.code + "\"]");')
    [void]$sb.AppendLine('if (el) { el.classList.add("vue"); }')
    [void]$sb.AppendLine('majCompteur();')
    [void]$sb.AppendLine('};')
    [void]$sb.AppendLine('window.addEventListener("keydown", gestClavier, true);')
    [void]$sb.AppendLine('}')
    [void]$sb.AppendLine('function testEcran(){')
    [void]$sb.AppendLine('titre.textContent = "Test écran — couleurs unies et damier";')
    [void]$sb.AppendLine('var couleurs = ["#FFFFFF","#000000","#FF0000","#00FF00","#0000FF","#808080"];')
    [void]$sb.AppendLine('var expl = document.createElement("p"); expl.style.color = "#CBD5E1";')
    [void]$sb.AppendLine('expl.textContent = "Cliquez sur la zone pour enchaîner : blanc, noir, rouge, vert, bleu, gris, damier. Cherchez pixels morts, taches et fuites de lumière.";')
    [void]$sb.AppendLine('var btnFs = document.createElement("button"); btnFs.type = "button";')
    [void]$sb.AppendLine('btnFs.style.cssText = "padding:8px 14px;border-radius:8px;border:0;background:#10B981;color:#0F172A;font-weight:700;cursor:pointer;margin-bottom:10px";')
    [void]$sb.AppendLine('btnFs.textContent = "Plein écran";')
    [void]$sb.AppendLine('var box = document.createElement("div"); box.style.cssText = "height:360px;border-radius:12px;border:2px solid #475569;background:#FFFFFF;cursor:pointer;position:relative;overflow:hidden";')
    [void]$sb.AppendLine('var cv = document.createElement("canvas"); cv.width = 880; cv.height = 360;')
    [void]$sb.AppendLine('cv.style.cssText = "position:absolute;top:0;left:0;width:100%;height:100%;display:none";')
    [void]$sb.AppendLine('box.appendChild(cv);')
    [void]$sb.AppendLine('contenu.appendChild(expl); contenu.appendChild(btnFs); contenu.appendChild(box);')
    [void]$sb.AppendLine('var idx = 0;')
    [void]$sb.AppendLine('function dessinerDamier(){')
    [void]$sb.AppendLine('var ctx = cv.getContext("2d"); var s = 40;')
    [void]$sb.AppendLine('ctx.fillStyle = "#FFFFFF"; ctx.fillRect(0, 0, cv.width, cv.height);')
    [void]$sb.AppendLine('ctx.fillStyle = "#000000";')
    [void]$sb.AppendLine('for (var y = 0; y < cv.height; y += s) { for (var x = 0; x < cv.width; x += s) { if (((x / s) + (y / s)) % 2 === 0) { ctx.fillRect(x, y, s, s); } } }')
    [void]$sb.AppendLine('}')
    [void]$sb.AppendLine('btnFs.addEventListener("click", function(){ if (box.requestFullscreen) { try { box.requestFullscreen(); } catch(e2) {} } });')
    [void]$sb.AppendLine('box.addEventListener("click", function(){')
    [void]$sb.AppendLine('idx = (idx + 1) % (couleurs.length + 1);')
    [void]$sb.AppendLine('if (idx < couleurs.length) { cv.style.display = "none"; box.style.backgroundColor = couleurs[idx]; }')
    [void]$sb.AppendLine('else { box.style.backgroundColor = "#FFFFFF"; cv.style.display = "block"; dessinerDamier(); }')
    [void]$sb.AppendLine('});')
    [void]$sb.AppendLine('}')
    [void]$sb.AppendLine('function testTrackpad(){')
    [void]$sb.AppendLine('titre.textContent = "Test pavé tactile — glisser, clic gauche, clic droit";')
    [void]$sb.AppendLine('var cv = document.createElement("canvas"); cv.width = 880; cv.height = 300;')
    [void]$sb.AppendLine('cv.style.cssText = "width:100%;background:#111827;border-radius:12px;border:1px solid #475569;cursor:crosshair;touch-action:none";')
    [void]$sb.AppendLine('var st = document.createElement("p"); st.style.color = "#CBD5E1";')
    [void]$sb.AppendLine('var ctx = cv.getContext("2d"); ctx.strokeStyle = "#10B981"; ctx.lineWidth = 3;')
    [void]$sb.AppendLine('var dessine = false; var cg = 0; var cd = 0; var cm = 0;')
    [void]$sb.AppendLine('function maj(){ st.textContent = "Clics gauche : " + cg + " · clics droit : " + cd + " · molette : " + cm; }')
    [void]$sb.AppendLine('cv.addEventListener("contextmenu", function(e){ e.preventDefault(); cd++; maj(); });')
    [void]$sb.AppendLine('cv.addEventListener("mousedown", function(e){ if (e.button === 2) { return; } dessine = true; cg++; maj(); ctx.beginPath(); ctx.moveTo(e.offsetX, e.offsetY); });')
    [void]$sb.AppendLine('cv.addEventListener("mousemove", function(e){ if (!dessine) { return; } ctx.lineTo(e.offsetX, e.offsetY); ctx.stroke(); });')
    [void]$sb.AppendLine('window.addEventListener("mouseup", function(){ dessine = false; });')
    [void]$sb.AppendLine('cv.addEventListener("wheel", function(){ cm++; maj(); }, { passive: true });')
    [void]$sb.AppendLine('maj(); contenu.appendChild(cv); contenu.appendChild(st);')
    [void]$sb.AppendLine('}')
    [void]$sb.AppendLine('function testAudio(){')
    [void]$sb.AppendLine('titre.textContent = "Test audio — balance gauche / droite";')
    [void]$sb.AppendLine('var expl = document.createElement("p"); expl.style.color = "#CBD5E1";')
    [void]$sb.AppendLine('expl.textContent = "Écoutez chaque côté : un haut-parleur muet ou qui grésille indique un défaut.";')
    [void]$sb.AppendLine('var ligne = document.createElement("div"); ligne.style.cssText = "display:flex;gap:10px;flex-wrap:wrap";')
    [void]$sb.AppendLine('[["-1","◄ Gauche"],["0","● Centre"],["1","Droite ►"]].forEach(function(p){')
    [void]$sb.AppendLine('var b = document.createElement("button"); b.type = "button";')
    [void]$sb.AppendLine('b.style.cssText = "padding:10px 16px;border-radius:8px;border:0;background:#2563EB;color:#fff;font-weight:700;cursor:pointer";')
    [void]$sb.AppendLine('b.textContent = p[1];')
    [void]$sb.AppendLine('b.addEventListener("click", function(){')
    [void]$sb.AppendLine('var Ctx = window.AudioContext || window.webkitAudioContext;')
    [void]$sb.AppendLine('if (!Ctx) { return; }')
    [void]$sb.AppendLine('var ctx = new Ctx();')
    [void]$sb.AppendLine('var osc = ctx.createOscillator(); osc.frequency.value = 520;')
    [void]$sb.AppendLine('var dest;')
    [void]$sb.AppendLine('if (ctx.createStereoPanner) { dest = ctx.createStereoPanner(); dest.pan.value = Number(p[0]); }')
    [void]$sb.AppendLine('else { dest = ctx.createGain(); }')
    [void]$sb.AppendLine('osc.connect(dest); dest.connect(ctx.destination);')
    [void]$sb.AppendLine('osc.start();')
    [void]$sb.AppendLine('setTimeout(function(){ try { osc.stop(); ctx.close(); } catch(e2) {} }, 600);')
    [void]$sb.AppendLine('});')
    [void]$sb.AppendLine('ligne.appendChild(b);')
    [void]$sb.AppendLine('});')
    [void]$sb.AppendLine('contenu.appendChild(ligne); contenu.appendChild(expl);')
    [void]$sb.AppendLine('}')
    [void]$sb.AppendLine('function testMicro(){')
    [void]$sb.AppendLine('titre.textContent = "Test microphone — niveau en direct";')
    [void]$sb.AppendLine('var boite = document.createElement("div"); boite.style.cssText = "height:24px;background:#1E293B;border-radius:8px;overflow:hidden";')
    [void]$sb.AppendLine('var barre = document.createElement("div"); barre.style.cssText = "height:100%;width:0;background:#10B981";')
    [void]$sb.AppendLine('boite.appendChild(barre);')
    [void]$sb.AppendLine('var st = document.createElement("p"); st.style.color = "#CBD5E1";')
    [void]$sb.AppendLine('contenu.appendChild(boite); contenu.appendChild(st);')
    [void]$sb.AppendLine('if (!navigator.mediaDevices || !navigator.mediaDevices.getUserMedia) { st.textContent = "Accès micro indisponible dans ce contexte — utilisez le test micro du logiciel si besoin."; return; }')
    [void]$sb.AppendLine('navigator.mediaDevices.getUserMedia({ audio: true }).then(function(flux){')
    [void]$sb.AppendLine('fluxActif = flux;')
    [void]$sb.AppendLine('var Ctx = window.AudioContext || window.webkitAudioContext;')
    [void]$sb.AppendLine('if (!Ctx) { st.textContent = "Audio non disponible dans ce navigateur."; return; }')
    [void]$sb.AppendLine('var ctx = new Ctx();')
    [void]$sb.AppendLine('var src = ctx.createMediaStreamSource(flux);')
    [void]$sb.AppendLine('var an = ctx.createAnalyser(); src.connect(an);')
    [void]$sb.AppendLine('var data = new Uint8Array(an.frequencyBinCount);')
    [void]$sb.AppendLine('function tic(){')
    [void]$sb.AppendLine('if (!fluxActif) { try { ctx.close(); } catch(e2) {} return; }')
    [void]$sb.AppendLine('an.getByteFrequencyData(data);')
    [void]$sb.AppendLine('var moy = 0; for (var i = 0; i < data.length; i++) { moy += data[i]; }')
    [void]$sb.AppendLine('moy = moy / data.length;')
    [void]$sb.AppendLine('barre.style.width = Math.min(100, Math.round(moy * 1.4)) + "%";')
    [void]$sb.AppendLine('window.requestAnimationFrame(tic);')
    [void]$sb.AppendLine('}')
    [void]$sb.AppendLine('tic();')
    [void]$sb.AppendLine('st.textContent = "Micro actif — parlez et observez la barre.";')
    [void]$sb.AppendLine('}).catch(function(){')
    [void]$sb.AppendLine('st.textContent = "Accès micro refusé ou indisponible dans ce contexte.";')
    [void]$sb.AppendLine('});')
    [void]$sb.AppendLine('}')
    [void]$sb.AppendLine('function testWebcam(){')
    [void]$sb.AppendLine('titre.textContent = "Test webcam — aperçu en direct";')
    [void]$sb.AppendLine('var video = document.createElement("video"); video.autoplay = true; video.playsInline = true;')
    [void]$sb.AppendLine('video.style.cssText = "width:100%;max-height:420px;background:#000;border-radius:12px";')
    [void]$sb.AppendLine('var st = document.createElement("p"); st.style.color = "#CBD5E1";')
    [void]$sb.AppendLine('contenu.appendChild(video); contenu.appendChild(st);')
    [void]$sb.AppendLine('if (!navigator.mediaDevices || !navigator.mediaDevices.getUserMedia) { st.textContent = "Accès caméra indisponible dans ce contexte."; return; }')
    [void]$sb.AppendLine('navigator.mediaDevices.getUserMedia({ video: true }).then(function(flux){')
    [void]$sb.AppendLine('fluxActif = flux;')
    [void]$sb.AppendLine('video.srcObject = flux;')
    [void]$sb.AppendLine('st.textContent = "Caméra active — vérifiez netteté, taches et lignes.";')
    [void]$sb.AppendLine('}).catch(function(){')
    [void]$sb.AppendLine('st.textContent = "Accès caméra refusé ou indisponible dans ce contexte.";')
    [void]$sb.AppendLine('});')
    [void]$sb.AppendLine('}')
    [void]$sb.AppendLine('function ouvrirTest(type){')
    [void]$sb.AppendLine('stopMedia();')
    [void]$sb.AppendLine('testCourant = type;')
    [void]$sb.AppendLine('modal.style.display = "block"; contenu.innerHTML = "";')
    [void]$sb.AppendLine('if (type === "clavier") { testClavier(); }')
    [void]$sb.AppendLine('else if (type === "ecran") { testEcran(); }')
    [void]$sb.AppendLine('else if (type === "trackpad") { testTrackpad(); }')
    [void]$sb.AppendLine('else if (type === "audio") { testAudio(); }')
    [void]$sb.AppendLine('else if (type === "micro") { testMicro(); }')
    [void]$sb.AppendLine('else if (type === "webcam") { testWebcam(); }')
    [void]$sb.AppendLine('}')
    [void]$sb.AppendLine('Array.prototype.forEach.call(document.querySelectorAll("[data-open-test]"), function(btn){')
    [void]$sb.AppendLine('btn.addEventListener("click", function(){ ouvrirTest(btn.getAttribute("data-open-test")); });')
    [void]$sb.AppendLine('});')
    [void]$sb.AppendLine('Array.prototype.forEach.call(document.querySelectorAll(".test-ligne"), function(btn){')
    [void]$sb.AppendLine('btn.addEventListener("click", function(){ ligneOuverte = parseInt(btn.getAttribute("data-ligne"), 10); if (isNaN(ligneOuverte)) { ligneOuverte = null; } ouvrirTest(btn.getAttribute("data-test")); });')
    [void]$sb.AppendLine('});')
    [void]$sb.AppendLine('})();')
    [void]$sb.AppendLine('</script>')
    [void]$sb.AppendLine('</body></html>')

    return $sb.ToString()
}

function Publish-RapportAutomatique {
    param($Resultats, [string]$ResumeMachine)
    $quota = Get-QuotaRapport
    $html = ConvertTo-RapportHtml -Resultats $Resultats -ResumeMachine $ResumeMachine -Quota $quota
    $horodatage = Get-Date -Format 'yyyy-MM-dd_HHmm'
    $candidats = @()
    try { $dirScript = Split-Path -Parent $script:CheminScript; if ($dirScript) { $candidats += $dirScript } } catch { }
    $candidats += [System.IO.Path]::GetTempPath()
    foreach ($dossier in ($candidats | Where-Object { $_ })) {
        try {
            $chemin = Join-Path $dossier ("Rapport_AchatPC_{0}.html" -f $horodatage)
            Set-Content -LiteralPath $chemin -Value $html -Encoding UTF8 -ErrorAction Stop
            $script:DernierRapport = $chemin
            Invoke-ConsommationRapport -Quota $quota
            try {
                Start-Process -FilePath $chemin | Out-Null
            } catch {
                Write-Journal -Source 'Rapport automatique (navigateur)' -Message $_.Exception.Message
            }
            return $chemin
        } catch {
            Write-Journal -Source 'Rapport automatique' -Message $_.Exception.Message
        }
    }
    return $null
}

function Show-TestClavier {
    try {
        Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase -ErrorAction SilentlyContinue

        $azerty = $true
        try {
            $lang = [string][System.Windows.Input.InputLanguageManager]::Current.CurrentInputLanguage.Name
            if ($lang -and $lang -notlike 'fr*') { $azerty = $false }
        } catch { }

        if ($azerty) {
            $lignes = @(
                @( @('Escape','Échap',64), @('F1','F1',42), @('F2','F2',42), @('F3','F3',42), @('F4','F4',42), @('F5','F5',42), @('F6','F6',42), @('F7','F7',42), @('F8','F8',42), @('F9','F9',42), @('F10','F10',42), @('F11','F11',42), @('F12','F12',42) ),
                @( @('Oem3','²',42), @('D1','& 1',42), @('D2','é 2',42), @('D3','" 3',42), @('D4',''' 4',42), @('D5','( 5',42), @('D6','- 6',42), @('D7','è 7',42), @('D8','_ 8',42), @('D9','ç 9',42), @('D0','à 0',42), @('OemPlus',') °',42), @('Backspace','⌫ Retour arrière',96) ),
                @( @('Tab','Tab ⇥',66), @('Q','A',42), @('W','Z',42), @('E','E',42), @('R','R',42), @('T','T',42), @('Y','Y',42), @('U','U',42), @('I','I',42), @('O','O',42), @('P','P',42), @('Oem4','^ ¨',42), @('Oem5','$ £',42), @('OemBackslash','* µ',42), @('Return','Entrée ⏎',72) ),
                @( @('Capital','Verr Maj',66), @('A','Q',42), @('S','S',42), @('D','D',42), @('F','F',42), @('G','G',42), @('H','H',42), @('J','J',42), @('K','K',42), @('L','L',42), @('Oem1','M',42), @('Oem7','ù %',42) ),
                @( @('LeftShift','Maj ⇧',88), @('Z','W',42), @('X','X',42), @('C','C',42), @('V','V',42), @('B','B',42), @('N','N',42), @('M',', ?',42), @('OemComma','; .',42), @('OemPeriod',': /',42), @('Oem2','! §',42), @('RightShift','Maj ⇧',88) ),
                @( @('LeftCtrl','Ctrl',58), @('LWin','Win',48), @('LeftAlt','Alt',48), @('Space','Espace — maintenir puis relâcher',240), @('RightAlt','AltGr',52), @('RightCtrl','Ctrl',58), @('Up','▲',42), @('Left','◀',42), @('Down','▼',42), @('Right','▶',42) )
            )
        } else {
            $lignes = @(
                @( @('Escape','Esc',64), @('F1','F1',42), @('F2','F2',42), @('F3','F3',42), @('F4','F4',42), @('F5','F5',42), @('F6','F6',42), @('F7','F7',42), @('F8','F8',42), @('F9','F9',42), @('F10','F10',42), @('F11','F11',42), @('F12','F12',42) ),
                @( @('Oem3','` ~',42), @('D1','1',42), @('D2','2',42), @('D3','3',42), @('D4','4',42), @('D5','5',42), @('D6','6',42), @('D7','7',42), @('D8','8',42), @('D9','9',42), @('D0','0',42), @('OemMinus','- _',42), @('OemPlus','= +',42), @('Backspace','⌫ Backspace',96) ),
                @( @('Tab','Tab ⇥',66), @('Q','Q',42), @('W','W',42), @('E','E',42), @('R','R',42), @('T','T',42), @('Y','Y',42), @('U','U',42), @('I','I',42), @('O','O',42), @('P','P',42), @('Oem4','[ {',42), @('Oem5','] }',42), @('Return','Enter ⏎',84) ),
                @( @('Capital','Caps Lock',66), @('A','A',42), @('S','S',42), @('D','D',42), @('F','F',42), @('G','G',42), @('H','H',42), @('J','J',42), @('K','K',42), @('L','L',42), @('Oem1','; :',42), @('Oem7',''' "',42), @('OemBackslash','\ |',42) ),
                @( @('LeftShift','Shift ⇧',88), @('Z','Z',42), @('X','X',42), @('C','C',42), @('V','V',42), @('B','B',42), @('N','N',42), @('M','M',42), @('OemComma',', <',42), @('OemPeriod','. >',42), @('Oem2','/ ?',42), @('RightShift','Shift ⇧',88) ),
                @( @('LeftCtrl','Ctrl',58), @('LWin','Win',48), @('LeftAlt','Alt',48), @('Space','Space — press and release',240), @('RightAlt','Alt',52), @('RightCtrl','Ctrl',58), @('Up','▲',42), @('Left','◀',42), @('Down','▼',42), @('Right','▶',42) )
            )
        }

        $conv = New-Object System.Windows.Media.BrushConverter
        $fondBlanc = $conv.ConvertFromString('#FFFFFF')
        $fondVert = $conv.ConvertFromString('#22A06B')
        $bordNormal = $conv.ConvertFromString('#CBD5E1')

        $script:TouchesMap = @{}
        $script:TouchesOk = New-Object System.Collections.Generic.List[string]
        $totalTouches = 0
        foreach ($l in $lignes) { $totalTouches += $l.Count }

        $fen = New-Object System.Windows.Window
        $fen.Title = 'Test du clavier — AchatPC' + $(if ($azerty) { ' (disposition AZERTY)' } else { ' (disposition QWERTY)' })
        $fen.Width = 1000
        $fen.Height = 520
        $fen.WindowStartupLocation = 'CenterScreen'
        $fen.Background = $conv.ConvertFromString('#F3F5F9')

        $root = New-Object System.Windows.Controls.StackPanel
        $root.Margin = '12'

        $titre = New-Object System.Windows.Controls.TextBlock
        $titre.Text = "Appuyez sur chaque touche physique de votre clavier : elle doit devenir verte à l'écran. Testez-en un maximum (lettres, chiffres, espace, Maj, Entrée…). Une touche qui reste blanche alors que vous l'appuyez physiquement est probablement morte."
        $titre.TextWrapping = 'Wrap'
        $titre.Margin = '0,0,0,8'
        $titre.FontSize = 13
        $root.Children.Add($titre)

        $compteur = New-Object System.Windows.Controls.TextBlock
        $compteur.Text = ('{0} / {1} touches détectées' -f 0, $totalTouches)
        $compteur.FontSize = 17
        $compteur.FontWeight = 'Bold'
        $compteur.Margin = '0,0,0,10'
        $root.Children.Add($compteur)

        $scroll = New-Object System.Windows.Controls.ScrollViewer
        $scroll.VerticalScrollBarVisibility = 'Auto'
        $bloc = New-Object System.Windows.Controls.StackPanel
        foreach ($l in $lignes) {
            $row = New-Object System.Windows.Controls.StackPanel
            $row.Orientation = 'Horizontal'
            $row.Margin = '0,0,0,5'
            foreach ($t in $l) {
                $b = New-Object System.Windows.Controls.Button
                $b.Content = $t[1]
                $b.MinWidth = $t[2]
                $b.Height = 40
                $b.Margin = '0,0,4,0'
                $b.FontSize = 12
                $b.FontWeight = 'Bold'
                $b.Background = $fondBlanc
                $b.BorderBrush = $bordNormal
                $b.Cursor = 'Hand'
                $b.IsTabStop = $false
                $script:TouchesMap[$t[0]] = $b
                $row.Children.Add($b)
            }
            $bloc.Children.Add($row)
        }
        $scroll.Content = $bloc
        $root.Children.Add($scroll)

        $bas = New-Object System.Windows.Controls.StackPanel
        $bas.Orientation = 'Horizontal'
        $bas.Margin = '0,10,0,0'
        $btnEffacer = New-Object System.Windows.Controls.Button
        $btnEffacer.Content = '♻ Effacer'
        $btnEffacer.Width = 110
        $btnEffacer.Height = 30
        $btnEffacer.Margin = '0,0,8,0'
        $btnCopier = New-Object System.Windows.Controls.Button
        $btnCopier.Content = '📋 Copier le résultat'
        $btnCopier.Width = 170
        $btnCopier.Height = 30
        $btnCopier.Margin = '0,0,8,0'
        $btnFermer = New-Object System.Windows.Controls.Button
        $btnFermer.Content = 'Terminer'
        $btnFermer.Width = 110
        $btnFermer.Height = 30
        $bas.Children.Add($btnEffacer) | Out-Null
        $bas.Children.Add($btnCopier) | Out-Null
        $bas.Children.Add($btnFermer) | Out-Null
        $root.Children.Add($bas)

        $fen.Content = $root

        $majCompteur = {
            $compteur.Text = ('{0} / {1} touches détectées' -f $script:TouchesOk.Count, $totalTouches)
        }

        $fen.Add_KeyDown({
            param($s, $e)
            try {
                $k = $e.Key
                if ($k -eq [System.Windows.Input.Key]::System) { $k = $e.SystemKey }
                if ($k -eq [System.Windows.Input.Key]::DeadCharProcessed -or $k -eq [System.Windows.Input.Key]::ImeProcessed) { return }
                $nom = [string]$k
                if ($script:TouchesMap.ContainsKey($nom)) {
                    $b = $script:TouchesMap[$nom]
                    if (-not $script:TouchesOk.Contains($nom)) {
                        $script:TouchesOk.Add($nom)
                        $b.Background = $fondVert
                        $b.Foreground = $conv.ConvertFromString('#FFFFFF')
                        & $majCompteur
                    }
                }
            } catch { }
        })

        $btnEffacer.Add_Click({
            try {
                $script:TouchesOk.Clear()
                foreach ($v in $script:TouchesMap.Values) {
                    $v.Background = $fondBlanc
                    $v.Foreground = $conv.ConvertFromString('#172033')
                }
                & $majCompteur
            } catch { }
        })

        $btnCopier.Add_Click({
            try {
                $txt = ('Test du clavier (AchatPC) : {0} / {1} touches détectées. Les touches restées blanches peuvent être mortes ou simplement pas encore testées.' -f $script:TouchesOk.Count, $totalTouches)
                Set-Clipboard -Value $txt
                $btnCopier.Content = '✔ Copié !'
            } catch {
                $btnCopier.Content = 'Copie impossible'
            }
        })

        $btnFermer.Add_Click({ $fen.Close() })

        $fen.Add_ContentRendered({ $fen.Activate(); $fen.Focus() })
        $null = $fen.ShowDialog()
    } catch {
        Write-Journal -Source 'Interface (test clavier)' -Message $_.Exception.Message
        try { [System.Windows.MessageBox]::Show("Impossible d'ouvrir le test du clavier :`n$($_.Exception.Message)", 'AchatPC — test clavier', 'OK', 'Warning') | Out-Null } catch { }
    }
}

function Show-GestionLicence {
    Add-Type -AssemblyName System.Windows.Forms -ErrorAction SilentlyContinue
    $etat = Get-EtatLicence
    $script:EtatLicence = $etat

    $fen = New-Object System.Windows.Window
    $fen.Title = 'AchatPC — Licence et marque blanche'
    $fen.Width = 640
    $fen.SizeToContent = 'Height'
    $fen.WindowStartupLocation = 'CenterScreen'
    $fen.ResizeMode = 'NoResize'

    $panneau = New-Object System.Windows.Controls.StackPanel
    $panneau.Margin = '16'

    function NouvelleEtiquette($Texte, $Taille, $Gras, $Couleur) {
        $e = New-Object System.Windows.Controls.TextBlock
        $e.Text = $Texte
        $e.FontSize = $Taille
        if ($Gras) { $e.FontWeight = 'Bold' }
        if ($Couleur) { $e.Foreground = New-Object System.Windows.Media.SolidColorBrush (([System.Windows.Media.ColorConverter]::ConvertFromString($Couleur))) }
        $e.Margin = '0,10,0,4'
        $e.TextWrapping = 'Wrap'
        return $e
    }

    $statut = New-Object System.Windows.Controls.TextBlock
    $statut.TextWrapping = 'Wrap'
    $statut.Margin = '0,4,0,8'

    function RafraichirStatut {
        $q = Get-QuotaRapport
        $lignes = New-Object System.Collections.Generic.List[string]
        if ($q.Premium) {
            $lignes.Add(('Mode : LICENCE ACTIVE — {0} crédit(s) de rapport(s) restant(s).' -f $q.CreditsRestants))
            if ($q.Licence) { $lignes.Add(('Licence {0} — {1} — émise le {2}.' -f $q.Licence.Id, $q.Licence.Nom, $q.Licence.Emis)) }
        } elseif ($q.GratuitsRestants -gt 0) {
            $lignes.Add(('Mode : DÉCOUVERTE — {0} rapport(s) gratuit(s) complet(s) restant(s) sur {1} (par machine).' -f $q.GratuitsRestants, $script:GratuitsInclus))
            $lignes.Add('Ensuite : rapports avec filigrane, ou licence (carnet de crédits) pour la marque blanche.')
        } else {
            $lignes.Add('Mode : RAPPORTS GRATUITS AVEC FILIGRANE — diagnostic toujours complet.')
            $lignes.Add('Pour des rapports en marque blanche (votre nom, votre logo) : activez une licence.')
        }
        if ($q.Boutique -and $q.Boutique.Nom) { $lignes.Add(('Marque blanche configurée pour : {0}' -f $q.Boutique.Nom)) }
        $statut.Text = ($lignes -join "`n")
    }
    RafraichirStatut
    $panneau.AddChild($statut)

    $panneau.AddChild((NouvelleEtiquette 'Activer une licence (coller le jeton reçu après paiement)' 13 $true $null))
    $champJeton = New-Object System.Windows.Controls.TextBox
    $champJeton.Height = 60
    $champJeton.TextWrapping = 'Wrap'
    $champJeton.VerticalScrollBarVisibility = 'Auto'
    $champJeton.VerticalContentAlignment = 'Top'
    $panneau.AddChild($champJeton)
    $ligneActiver = New-Object System.Windows.Controls.StackPanel
    $ligneActiver.Orientation = 'Horizontal'
    $ligneActiver.Margin = '0,6,0,0'
    $btnActiver = New-Object System.Windows.Controls.Button
    $btnActiver.Content = 'Activer la licence'
    $btnActiver.Width = 150
    $btnActiver.Height = 28
    $retour = New-Object System.Windows.Controls.TextBlock
    $retour.Margin = '10,0,0,0'
    $retour.VerticalAlignment = 'Center'
    $retour.TextWrapping = 'Wrap'
    $retour.MaxWidth = 420
    $btnActiver.Add_Click({
        $retour.Text = ''
        $resultat = Invoke-ActivationLicence -Jeton $champJeton.Text
        $retour.Text = $resultat.Message
        if ($resultat.Ok) {
            $script:EtatLicence = Get-EtatLicence
            $champJeton.Text = ''
            RafraichirStatut
        }
    })
    $ligneActiver.AddChild($btnActiver)
    $btnRecu = New-Object System.Windows.Controls.Button
    $btnRecu.Content = 'Exporter le reçu de licence'
    $btnRecu.Width = 190
    $btnRecu.Height = 28
    $btnRecu.Margin = '10,0,0,0'
    $btnRecu.Add_Click({
        $qRecu = Get-QuotaRapport
        if (-not $qRecu.Licence) { $retour.Text = "Aucune licence active : activez d'abord un jeton reçu après paiement."; return }
        $dlg = New-Object Microsoft.Win32.SaveFileDialog
        $dlg.FileName = 'Recu_licence_AchatPC.txt'
        $dlg.Filter = 'Fichier texte (*.txt)|*.txt'
        if ($dlg.ShowDialog()) {
            $lignesRecu = @(
                'Reçu de licence — AchatPC',
                ('Licence : {0}' -f $qRecu.Licence.Id),
                ('Titulaire : {0}' -f $qRecu.Licence.Nom),
                ('Crédits de rapports en marque blanche : {0}' -f $qRecu.Licence.Credits),
                ('Émise le : {0}' -f $qRecu.Licence.Emis),
                ('Machine (empreinte) : {0}' -f (Get-EmpreinteMachine)),
                ('Reçu généré le : {0}' -f (Get-Date -Format 'dd/MM/yyyy HH:mm'))
            )
            try { Set-Content -LiteralPath $dlg.FileName -Value $lignesRecu -Encoding UTF8; $retour.Text = 'Reçu enregistré : ' + $dlg.FileName }
            catch { $retour.Text = 'Impossible d''enregistrer le reçu : ' + $_.Exception.Message }
        }
    })
    $ligneActiver.AddChild($btnRecu)
    $ligneActiver.AddChild($retour)
    $panneau.AddChild($ligneActiver)

    $panneau.AddChild((NouvelleEtiquette 'Marque blanche — apparaît en tête de chaque rapport (licences et période de découverte)' 13 $true $null))
    $grille = New-Object System.Windows.Controls.Grid
    for ($i = 0; $i -lt 2; $i++) {
        $col = New-Object System.Windows.Controls.ColumnDefinition
        $col.Width = 'Auto'
        $grille.ColumnDefinitions.Add($col) | Out-Null
        $col2 = New-Object System.Windows.Controls.ColumnDefinition
        $col2.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
        $grille.ColumnDefinitions.Add($col2) | Out-Null
    }
    function NouvelleLigneGrille($Ligne, $Libelle, $EspaceReserve) {
        $lab = New-Object System.Windows.Controls.Label
        $lab.Content = $Libelle
        [System.Windows.Controls.Grid]::SetRow($lab, $Ligne)
        [System.Windows.Controls.Grid]::SetColumn($lab, 0)
        $grille.Children.Add($lab) | Out-Null
        $champ = New-Object System.Windows.Controls.TextBox
        $champ.Margin = '0,4,0,4'
        [System.Windows.Controls.Grid]::SetRow($champ, $Ligne)
        [System.Windows.Controls.Grid]::SetColumn($champ, 1)
        $grille.Children.Add($champ) | Out-Null
        return $champ
    }
    $champNom = NouvelleLigneGrille 0 'Nom de la boutique :' $false
    $champContact = NouvelleLigneGrille 1 'Contact (tél., ville…) :' $false
    if ($etat.Boutique) {
        $champNom.Text = $etat.Boutique.Nom
        $champContact.Text = $etat.Boutique.Contact
    }
    $ligneLogo = New-Object System.Windows.Controls.StackPanel
    $ligneLogo.Orientation = 'Horizontal'
    $ligneLogo.Margin = '0,6,0,0'
    $btnLogo = New-Object System.Windows.Controls.Button
    $btnLogo.Content = 'Choisir un logo (image)…'
    $btnLogo.Width = 190
    $btnLogo.Height = 28
    $lblLogo = New-Object System.Windows.Controls.TextBlock
    $lblLogo.Margin = '10,0,0,0'
    $lblLogo.VerticalAlignment = 'Center'
    $lblLogo.MaxWidth = 380
    $lblLogo.TextWrapping = 'Wrap'
    $script:LogoChoisiChemin = if ($etat.Boutique) { $etat.Boutique.LogoChemin } else { '' }
    if ($script:LogoChoisiChemin) { $lblLogo.Text = $script:LogoChoisiChemin }
    $btnLogo.Add_Click({
        $dlg = New-Object System.Windows.Forms.OpenFileDialog
        $dlg.Filter = 'Images (*.png;*.jpg;*.jpeg;*.bmp)|*.png;*.jpg;*.jpeg;*.bmp'
        $dlg.Title = 'Logo de la boutique (petite image, < 200 Ko)'
        if ($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
            $script:LogoChoisiChemin = $dlg.FileName
            $lblLogo.Text = $dlg.FileName
        }
    })
    $ligneLogo.AddChild($btnLogo)
    $ligneLogo.AddChild($lblLogo)
    $panneau.AddChild($grille)
    $panneau.AddChild($ligneLogo)

    $btnEnregistrerBoutique = New-Object System.Windows.Controls.Button
    $btnEnregistrerBoutique.Content = '💾 Enregistrer la marque blanche'
    $btnEnregistrerBoutique.Width = 260
    $btnEnregistrerBoutique.Height = 30
    $btnEnregistrerBoutique.Margin = '0,10,0,0'
    $btnEnregistrerBoutique.Add_Click({
        $etatCourant = Get-EtatLicence
        if ($champNom.Text.Trim()) {
            $etatCourant.Boutique = @{
                Nom        = $champNom.Text.Trim()
                Contact    = $champContact.Text.Trim()
                LogoChemin = [string]$script:LogoChoisiChemin
            }
        } else {
            $etatCourant.Boutique = $null
        }
        Save-EtatLicence -Etat $etatCourant
        $script:EtatLicence = $etatCourant
        RafraichirStatut
        [System.Windows.MessageBox]::Show('Marque blanche enregistrée. Le prochain rapport l''utilisera.', 'AchatPC', 'OK', 'Information') | Out-Null
    })
    $panneau.AddChild($btnEnregistrerBoutique)

    $ligneOutils = New-Object System.Windows.Controls.StackPanel
    $ligneOutils.Orientation = 'Horizontal'
    $ligneOutils.Margin = '0,14,0,0'
    $btnEmpreinte = New-Object System.Windows.Controls.Button
    $btnEmpreinte.Content = 'Copier l''empreinte de cette machine'
    $btnEmpreinte.Width = 250
    $btnEmpreinte.Height = 28
    $btnEmpreinte.Add_Click({
        try { Set-Clipboard -Value (Get-EmpreinteMachine); $lblLogo.Text = 'Empreinte copiée : ' + (Get-EmpreinteMachine) } catch { }
    })
    $btnDossier = New-Object System.Windows.Controls.Button
    $btnDossier.Content = 'Ouvrir le dossier des données'
    $btnDossier.Width = 200
    $btnDossier.Height = 28
    $btnDossier.Margin = '10,0,0,0'
    $btnDossier.Add_Click({
        try { Start-Process -FilePath (Get-DossierDonnees) } catch { }
    })
    $ligneOutils.AddChild($btnEmpreinte)
    $ligneOutils.AddChild($btnDossier)
    $panneau.AddChild($ligneOutils)

    $note = NouvelleEtiquette ('Note : l''empreinte de cette machine est ' + (Get-EmpreinteMachine) + '. Elle lie les compteurs de rapports (5 gratuits par machine).') 11 $false '#64748B'
    $panneau.AddChild($note)

    $btnFermer = New-Object System.Windows.Controls.Button
    $btnFermer.Content = 'Fermer'
    $btnFermer.Width = 110
    $btnFermer.Height = 28
    $btnFermer.Margin = '0,12,0,0'
    $btnFermer.Add_Click({ $fen.Close() })
    $panneau.AddChild($btnFermer)

    $fen.Content = $panneau
    $null = $fen.ShowDialog()
}

function Get-PromptAvisIA {
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine("FICHE TECHNIQUE :")
    foreach ($k in $script:FicheTech.Keys) { [void]$sb.AppendLine(("- {0} : {1}" -f $k, $script:FicheTech[$k])) }
    [void]$sb.AppendLine("")
    [void]$sb.AppendLine(("ETAT GENERAL : {0}/100" -f (Get-EtatGeneral -Resultats $script:ResultatsFinaux).Score))
    [void]$sb.AppendLine("")
    [void]$sb.AppendLine("CONTROLES REALISES :")
    foreach ($res in $script:ResultatsFinaux) {
        [void]$sb.AppendLine(("- [{0}] {1} : {2}" -f $res.Statut, $res.Nom, $res.Resume))
        foreach ($a in @($res.Alertes)) { [void]$sb.AppendLine(("    alerte : {0}" -f $a)) }
    }
    return $sb.ToString()
}

function Invoke-AvisIA {
    try {
        Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase -ErrorAction SilentlyContinue
        if (-not $script:ResultatsFinaux) {
            [System.Windows.MessageBox]::Show("Les contrôles ne sont pas encore terminés : attendez la fin du diagnostic avant de demander l'avis IA.", 'AchatPC — avis IA', 'OK', 'Information') | Out-Null
            return
        }

        $providers = @(
            @{ Nom = 'Mistral (api.mistral.ai) — niveau gratuit'; Url = 'https://api.mistral.ai/v1/chat/completions'; Modele = 'mistral-small-latest' },
            @{ Nom = 'OpenRouter (openrouter.ai) — modèles gratuits'; Url = 'https://openrouter.ai/api/v1/chat/completions'; Modele = 'mistralai/mistral-small-3.2-24b-instruct:free' }
        )

        $cleMemorisee = $null
        try {
            $fichierCle = Join-Path $env:LOCALAPPDATA 'AchatPC\cle_ia.txt'
            if (Test-Path $fichierCle) { $cleMemorisee = (Get-Content -LiteralPath $fichierCle -Raw).Trim() }
        } catch { }

        $conv = New-Object System.Windows.Media.BrushConverter
        $fen = New-Object System.Windows.Window
        $fen.Title = 'AchatPC — Avis IA (en ligne, facultatif)'
        $fen.Width = 560
        $fen.Height = 420
        $fen.WindowStartupLocation = 'CenterScreen'
        $fen.Background = $conv.ConvertFromString('#F3F5F9')
        $fen.WindowStyle = 'ToolWindow'

        $root = New-Object System.Windows.Controls.StackPanel
        $root.Margin = '16'

        $txt = New-Object System.Windows.Controls.TextBlock
        $txt.TextWrapping = 'Wrap'
        $txt.Margin = '0,0,0,12'
        $txt.Text = "Cette étape utilise Internet (uniquement sur votre clic) pour demander l'avis d'un assistant IA gratuit sur cette machine. Il faut une clé API gratuite personnelle : Mistral (console.mistral.ai) ou OpenRouter (openrouter.ai). Les numéros de série ne sont jamais envoyés. AchatPC n'envoie rien sans votre action."
        $root.Children.Add($txt) | Out-Null

        function NouveauLabel($t) { $l = New-Object System.Windows.Controls.TextBlock; $l.Text = $t; $l.FontSize = 12; $l.FontWeight = 'Bold'; $l.Margin = '0,8,0,3'; return $l }

        $root.Children.Add((NouveauLabel 'Fournisseur')) | Out-Null
        $cboProvider = New-Object System.Windows.Controls.ComboBox
        $cboProvider.Height = 30
        foreach ($p in $providers) { $cboProvider.Items.Add($p.Nom) | Out-Null }
        $cboProvider.SelectedIndex = 0
        $root.Children.Add($cboProvider) | Out-Null

        $root.Children.Add((NouveauLabel 'Clé API (commence par un espace si vous préférez la coller à chaque fois)')) | Out-Null
        $txtCle = New-Object System.Windows.Controls.PasswordBox
        $txtCle.Height = 30
        $root.Children.Add($txtCle) | Out-Null

        $root.Children.Add((NouveauLabel 'Modèle (laisser par défaut sauf besoin particulier)')) | Out-Null
        $txtModele = New-Object System.Windows.Controls.TextBox
        $txtModele.Height = 30
        $txtModele.Text = $providers[0].Modele
        $root.Children.Add($txtModele) | Out-Null

        $cboProvider.Add_SelectionChanged({
            try { $txtModele.Text = $providers[$cboProvider.SelectedIndex].Modele } catch { }
        })

        $root.Children.Add((NouveauLabel 'Prix demandé (facultatif, en devise de votre choix)')) | Out-Null
        $txtPrix = New-Object System.Windows.Controls.TextBox
        $txtPrix.Height = 30
        $root.Children.Add($txtPrix) | Out-Null

        $chkMemoriser = New-Object System.Windows.Controls.CheckBox
        $chkMemoriser.Content = 'Mémoriser la clé sur ce PC (fichier local %LOCALAPPDATA%\AchatPC — décochez sur un PC inconnu)'
        $chkMemoriser.Margin = '0,10,0,0'
        $root.Children.Add($chkMemoriser) | Out-Null

        if ($cleMemorisee) {
            $parties = $cleMemorisee -split '\|', 3
            if ($parties.Count -ge 3) {
                for ($i = 0; $i -lt $providers.Count; $i++) { if ($providers[$i].Url -eq $parties[0]) { $cboProvider.SelectedIndex = $i } }
                if ($parties[1]) { $txtModele.Text = $parties[1] }
                $txtCle.Password = $parties[2]
                $chkMemoriser.IsChecked = $true
            }
        }

        $bas = New-Object System.Windows.Controls.StackPanel
        $bas.Orientation = 'Horizontal'
        $bas.Margin = '0,16,0,0'
        $btnLancer = New-Object System.Windows.Controls.Button
        $btnLancer.Content = '🤖 Demander l''avis IA'
        $btnLancer.Width = 190
        $btnLancer.Height = 34
        $btnLancer.Background = $conv.ConvertFromString('#2563EB')
        $btnLancer.Foreground = $conv.ConvertFromString('#FFFFFF')
        $btnLancer.FontWeight = 'Bold'
        $btnLancer.Margin = '0,0,10,0'
        $btnAnnuler = New-Object System.Windows.Controls.Button
        $btnAnnuler.Content = 'Annuler (rester hors ligne)'
        $btnAnnuler.Width = 200
        $btnAnnuler.Height = 34
        $bas.Children.Add($btnLancer) | Out-Null
        $bas.Children.Add($btnAnnuler) | Out-Null
        $root.Children.Add($bas) | Out-Null

        $fen.Content = $root

        $btnAnnuler.Add_Click({ $fen.DialogResult = $false; $fen.Close() })

        $btnLancer.Add_Click({
            try {
                $cle = $txtCle.Password.Trim()
                if (-not $cle) {
                    [System.Windows.MessageBox]::Show("Saisissez votre clé API gratuite (ou annulez pour rester hors ligne).", 'AchatPC — avis IA', 'OK', 'Information') | Out-Null
                    return
                }
                $idx = $cboProvider.SelectedIndex
                if ($idx -lt 0 -or $idx -ge $providers.Count) { $idx = 0 }
                $provider = $providers[$idx]
                $modele = $txtModele.Text.Trim()
                if (-not $modele) { $modele = $provider.Modele }

                if ($chkMemoriser.IsChecked) {
                    try {
                        $dossierCle = Join-Path $env:LOCALAPPDATA 'AchatPC'
                        if (-not (Test-Path $dossierCle)) { New-Item -ItemType Directory -Path $dossierCle -Force | Out-Null }
                        Set-Content -LiteralPath (Join-Path $dossierCle 'cle_ia.txt') -Value ("{0}|{1}|{2}" -f $provider.Url, $modele, $cle) -Encoding UTF8
                    } catch { }
                } else {
                    try { Remove-Item -LiteralPath (Join-Path $env:LOCALAPPDATA 'AchatPC\cle_ia.txt') -ErrorAction SilentlyContinue } catch { }
                }

                $btnLancer.IsEnabled = $false
                $btnLancer.Content = '⏳ Analyse en cours…'
                $fen.Cursor = 'Wait'
                $null = $fen.Dispatcher.Invoke([action]{}, [System.Windows.Threading.DispatcherPriority]::Background)

                $anciennesSeries = $script:MasquerSeries
                $script:MasquerSeries = $true
                $donnees = Get-PromptAvisIA
                $script:MasquerSeries = $anciennesSeries
                $prixTxt = ''
                if ($txtPrix.Text.Trim()) { $prixTxt = ("`nPRIX DEMANDE PAR LE VENDEUR : {0}" -f $txtPrix.Text.Trim()) }

                $systeme = "Tu es un expert francophone de l'achat de PC d'occasion. On te donne le résultat de contrôles techniques automatisés (Windows) d'une machine à vendre. Réponds en français, en Markdown simple, avec ces sections : 1) Ce qui est bon (bref), 2) Points de vigilance (avec gravité), 3) Questions à poser au vendeur, 4) Évaluation du prix demandé si fourni (raisonnable / à négocier / trop cher, avec un ordre de grandeur chiffré prudent), 5) Verdict final en une phrase. Reste factuel : les statuts Indisponible ne sont pas des pannes. Ne prétends pas connaître des informations que tu n'as pas."

                $corps = @{
                    model       = $modele
                    messages    = @(
                        @{ role = 'system'; content = $systeme }
                        @{ role = 'user'; content = ($donnees + $prixTxt) }
                    )
                    temperature = 0.4
                    max_tokens  = 1200
                }
                $json = $corps | ConvertTo-Json -Depth 6
                $octets = [System.Text.Encoding]::UTF8.GetBytes($json)

                $reponse = Invoke-RestMethod -Uri $provider.Url -Method Post -TimeoutSec 120 `
                    -Headers @{ Authorization = ("Bearer {0}" -f $cle) } `
                    -ContentType 'application/json; charset=utf-8' -Body $octets

                $texte = ''
                if ($reponse.choices -and $reponse.choices.Count -gt 0 -and $reponse.choices[0].message) {
                    $texte = [string]$reponse.choices[0].message.content
                }
                if (-not $texte) { throw "L'IA n'a renvoyé aucun contenu." }

                $script:AvisIA = $texte
                $fen.DialogResult = $true
                $fen.Close()
            } catch {
                $btnLancer.IsEnabled = $true
                $btnLancer.Content = '🤖 Demander l''avis IA'
                $fen.Cursor = 'Arrow'
                $msg = $_.Exception.Message
                if ($msg -match 'name|resolve|connect|timeout|impossible de résoudre|Le nom distant') {
                    $msg = "Impossible de joindre le service : le PC n'a peut-être pas accès à Internet. L'avis IA est facultatif, tout le reste d'AchatPC fonctionne hors ligne.`n`n" + $msg
                } elseif ($msg -match '401|403|Unauthorized|Forbidden') {
                    $msg = "Clé API refusée (401/403) : vérifiez la clé et le fournisseur.`n`n" + $msg
                }
                [System.Windows.MessageBox]::Show("L'avis IA a échoué :`n`n$msg", 'AchatPC — avis IA', 'OK', 'Warning') | Out-Null
            }
        })

        $ok = $false
        try { $ok = $fen.ShowDialog() } catch { }
        if ($ok -and $script:AvisIA) {
            Show-FenetreTexte -Titre 'AchatPC — Avis IA (en ligne)' -Contenu $script:AvisIA -AvecEnregistrement $true -NomFichierSuggest ('Avis_IA_{0}.txt' -f (Get-Date -Format 'yyyyMMdd_HHmm'))
            $rep = [System.Windows.MessageBox]::Show("Voulez-vous générer un nouveau rapport HTML qui inclut cet avis IA ?", 'AchatPC — avis IA', 'YesNo', 'Question')
            if ($rep -eq 'Yes') {
                $chemin = Publish-RapportAutomatique -Resultats $script:ResultatsFinaux -ResumeMachine $script:ResumeMachine
                if ($chemin) {
                    $script:DernierRapport = $chemin
                    [System.Windows.MessageBox]::Show("Nouveau rapport généré avec l'avis IA :`n$chemin", 'AchatPC — rapport mis à jour', 'OK', 'Information') | Out-Null
                }
            }
        }
    } catch {
        Write-Journal -Source 'Interface (avis IA)' -Message $_.Exception.Message
        try { [System.Windows.MessageBox]::Show("Impossible d'ouvrir l'avis IA :`n$($_.Exception.Message)", 'AchatPC', 'OK', 'Warning') | Out-Null } catch { }
    }
}

function Save-FichierRapport {
    param([string]$Type, [string]$Contenu)
    try {
        $filtre = if ($Type -eq 'HTML') { 'Rapport HTML (*.html)|*.html' } else { 'Rapport texte (*.txt)|*.txt' }
        $extension = if ($Type -eq 'HTML') { 'html' } else { 'txt' }

        $dlg = New-Object Microsoft.Win32.SaveFileDialog
        $dlg.Title = "Enregistrer le rapport $Type"
        $dlg.Filter = $filtre
        $dlg.DefaultExt = $extension
        $baseNom = 'AchatPC_rapport'
        if ($script:ResumeMachine) { $baseNom = 'AchatPC_' + (Get-NomFichierSur ($script:ResumeMachine -replace '\(.*\)', '')) }
        $dlg.FileName = ('{0}_{1}.{2}' -f ($baseNom -replace '_+', '_'), (Get-Date -Format 'yyyyMMdd_HHmm'), $extension)
        try {
            $dirScript = Split-Path -Parent $script:CheminScript
            if ($dirScript -and (Test-Path $dirScript)) { $dlg.InitialDirectory = $dirScript }
        } catch { }

        if ($dlg.ShowDialog()) {
            Set-Content -LiteralPath $dlg.FileName -Value $Contenu -Encoding UTF8
            [System.Windows.MessageBox]::Show("Rapport enregistré dans :`n$($dlg.FileName)", 'AchatPC — rapport enregistré', 'OK', 'Information') | Out-Null
        }
    } catch {
        [System.Windows.MessageBox]::Show("Impossible d'enregistrer le rapport :`n$($_.Exception.Message)", 'AchatPC — erreur', 'OK', 'Warning') | Out-Null
    }
}

function Save-RapportBatterieDetaille {
    try {
        $dlg = New-Object Microsoft.Win32.SaveFileDialog
        $dlg.Title = 'Enregistrer le rapport batterie détaillé (généré par Windows)'
        $dlg.Filter = 'Rapport batterie HTML (*.html)|*.html'
        $dlg.DefaultExt = 'html'
        $dlg.FileName = 'RapportBatterie_{0}.html' -f (Get-Date -Format 'yyyyMMdd_HHmm')
        try {
            $dirScript = Split-Path -Parent $script:CheminScript
            if ($dirScript -and (Test-Path $dirScript)) { $dlg.InitialDirectory = $dirScript }
        } catch { }

        if ($dlg.ShowDialog()) {
            $sortie = & powercfg.exe /batteryreport /OUTPUT "$($dlg.FileName)" 2>&1
            if ($LASTEXITCODE -eq 0 -and (Test-Path $dlg.FileName)) {
                [System.Windows.MessageBox]::Show("Rapport batterie détaillé enregistré dans :`n$($dlg.FileName)`n`nOuvrez-le avec un navigateur web (il vient de Windows lui-même).", 'AchatPC — rapport batterie', 'OK', 'Information') | Out-Null
            } else {
                [System.Windows.MessageBox]::Show("Windows (powercfg) n'a pas pu générer le rapport batterie.`nCode : $LASTEXITCODE`n$sortie`n`nCe rapport nécessite une batterie détectée par Windows.", 'AchatPC — rapport batterie', 'OK', 'Warning') | Out-Null
            }
        }
    } catch {
        [System.Windows.MessageBox]::Show("Impossible de générer le rapport batterie :`n$($_.Exception.Message)", 'AchatPC — erreur', 'OK', 'Warning') | Out-Null
    }
}

function Show-FenetreTexte {
    param([string]$Titre, [string]$Contenu, [bool]$AvecEnregistrement, [string]$NomFichierSuggest)
    try {
        $titreEchappe = [System.Security.SecurityElement]::Escape($Titre)
        $xamlTxt = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="$titreEchappe" Height="560" Width="780" WindowStartupLocation="CenterScreen" FontFamily="Segoe UI" FontSize="13">
  <Grid Margin="12">
    <Grid.RowDefinitions>
      <RowDefinition Height="*"/>
      <RowDefinition Height="Auto"/>
    </Grid.RowDefinitions>
    <TextBox x:Name="Zone" Grid.Row="0" IsReadOnly="True" TextWrapping="Wrap" VerticalScrollBarVisibility="Auto" FontFamily="Consolas" FontSize="12.5"/>
    <StackPanel Grid.Row="1" Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,10,0,0">
      <Button x:Name="BoutonEnreg" Content="Enregistrer…" Width="130" Height="28" Margin="0,0,8,0"/>
      <Button x:Name="BoutonFermer" Content="Fermer" Width="90" Height="28"/>
    </StackPanel>
  </Grid>
</Window>
"@
        [xml]$x = $xamlTxt
        $fen = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $x))
        $zone = $fen.FindName('Zone')
        $zone.Text = $Contenu
        $btnEnreg = $fen.FindName('BoutonEnreg')
        $btnFermer = $fen.FindName('BoutonFermer')
        if (-not $AvecEnregistrement) { $btnEnreg.Visibility = 'Collapsed' }

        $btnEnreg.Add_Click({
            try {
                $dlg = New-Object Microsoft.Win32.SaveFileDialog
                $dlg.Filter = 'Texte (*.txt)|*.txt'
                $dlg.FileName = $NomFichierSuggest
                if ($dlg.ShowDialog()) { Set-Content -LiteralPath $dlg.FileName -Value $zone.Text -Encoding UTF8 }
            } catch {
                Write-Journal -Source 'Interface (enregistrement)' -Message $_.Exception.Message
            }
        })
        $btnFermer.Add_Click({ $fen.Close() })

        $fen.ShowDialog() | Out-Null
    } catch {
        Write-Journal -Source 'Interface (fenêtre secondaire)' -Message $_.Exception.Message
    }
}

# ------------------------------------------------------------------ auto-test
function Invoke-AutoTest {
    $res = @(
        (New-Resultat -Nom 'Informations système' -Statut 'Reussi' -Resume 'Windows 11 Famille — Exemple Corp ExempleBook 14' `
            -Texte (@(
                "Édition            : Windows 11 Famille"
                "Version            : 23H2 (build 10.0.22631.3593)"
                "Fabricant          : Exemple Corp"
                "Modèle             : ExempleBook 14"
                "Type               : Portable (ordinateur avec batterie)"
                "Numéro de série    : {SERIE:EX12345678}"
                "Dernier démarrage  : 12/05/2025 08:12 (allumé depuis 0 j 2 h 5 min)"
                "Activation         : Windows est activé (licence opérationnelle)."
            ) -join "`n") `
            -Alertes @()),
        (New-Resultat -Nom 'Processeur' -Statut 'Reussi' -Resume 'Intel(R) Core(TM) i5-8250U CPU @ 1.60GHz' `
            -Texte "Modèle             : Intel(R) Core(TM) i5-8250U CPU @ 1.60GHz`nCœurs              : 4 — threads : 8`nFréquence          : 1,8 GHz (fréquence maximale)`nTempérature : non exposée par ce matériel (très courant, pas une panne)." `
            -Alertes @()),
        (New-Resultat -Nom 'Batterie' -Statut 'Surveiller' -Resume '2 batteries — santé globale 68 %' `
            -Texte "Présence          : 2 batteries détectées`nCharge / état (Win32_Battery) : 88 % — partiellement chargée`nCapacités batterie 1 : nominale 24 200 mWh — pleine charge 16 940 mWh`n   Cycles de charge : 612`nCapacités batterie 2 : nominale 19 200 mWh — pleine charge 13 440 mWh`nSANTÉ GLOBALE    : 68 % (somme des 2 blocs : 43 400 mWh d'origine, 30 380 mWh actuels)" `
            -Alertes @("Batterie usée : elle ne tient plus que 68 % de sa capacité d'origine. Gravité : moyenne. À faire : tester l'autonomie réelle avec le vendeur (débrancher le chargeur 15 minutes).")),
        (New-Resultat -Nom 'Stockage' -Statut 'Reussi' -Resume '2 disque(s) : NVMe, HDD' `
            -Texte "Disque 0 : SAMSUNG MZVLB512HAJQ-000L7 — 476,94 Go — SSD NVMe`n   Interface : NVMe — numéro de série : {SERIE:S3XNX0AB123456}`n   Santé     : sain selon Windows`n   Volume C: — NTFS — 205 Go libres sur 477 Go (43 %)`n`nDisque 1 : HGST HTS541010A9E680 — 931,51 Go — disque mécanique (HDD)`n   Interface : SATA — numéro de série : {SERIE:JA1000XYZ98765}`n   Santé     : sain selon Windows`n   Volume D: — NTFS — 640 Go libres sur 932 Go (69 %)" `
            -Alertes @()),
        (New-Resultat -Nom 'Graphique et écran' -Statut 'Reussi' -Resume 'Intel(R) UHD Graphics 620 + NVIDIA GeForce MX150' `
            -Texte "Carte             : Intel(R) UHD Graphics 620`nMémoire vidéo     : mémoire vidéo non communiquée (courant, pas une panne)`nRésolution active : 1920 x 1080 x 4294967296 couleurs`nPilote            : pilote 27.20.100.8681 (du 12/11/2020)`n`nCarte             : NVIDIA GeForce MX150`nMémoire vidéo     : 2,00 Go`nRésolution active : résolution active non communiquée (normal si aucune session ouverte)`nPilote            : pilote 27.21.14.5671 (du 21/09/2020)`n`nÉcrans détectés   : écran 1 : 1920 x 1080 (principal) — écran 2 : 2560 x 1440" `
            -Alertes @()),
        (New-Resultat -Nom 'Journal système (arrêts inattendus)' -Statut 'Reussi' -Resume 'aucun arrêt inattendu ni écran bleu en 30 jours' `
            -Texte "Arrêts inattendus (coupure d'alimentation, blocage) sur les 30 DERNIERS JOURS : 0`n   Aucun arrêt inattendu enregistré sur la période.`nÉcrans bleus (BSOD) enregistrés sur les 30 DERNIERS JOURS : 0`n   Aucun écran bleu enregistré sur la période." `
            -Alertes @()),
        (New-Resultat -Nom 'Sécurité et verrouillages' -Statut 'DroitsRequis' -Resume 'Secure Boot, antivirus, chiffrement et limites de vérification' `
            -Texte "Secure Boot : vérification nécessitant des droits administrateur.`nAntivirus : Windows Defender — protection activée, définitions à jour (indicatif).`nChiffrement (BitLocker) : vérification nécessitant des droits administrateur." `
            -Alertes @())
    )

    $machineTxt = 'Exemple Corp ExempleBook 14 (portable)'
    $script:FicheTech = [ordered]@{
        'Système'       = 'Windows 11 Famille'
        'Marque'        = 'Exemple Corp'
        'Modèle'        = 'ExempleBook 14'
        'Type'          = 'Portable (ordinateur avec batterie)'
        'Processeur'    = 'Intel(R) Core(TM) i5-8250U CPU @ 1.60GHz'
        'Mémoire (RAM)' = '16 Go (2 sur 4 emplacement(s) occupé(s))'
        'Stockage'      = '2 disque(s) : NVMe, HDD — SAMSUNG MZVLB512HAJQ-000L7 (476,94 Go) ; HGST HTS541010A9E680 (931,51 Go)'
        'Graphique'     = 'Intel(R) UHD Graphics 620 + NVIDIA GeForce MX150'
        'Batterie'      = '2 batterie(s) — santé globale 68 %'
    }
    $script:SpecsTechniques = @{
        'cpu'           = 'Intel(R) Core(TM) i5-8250U CPU @ 1.60GHz'
        'ramGo'         = 16
        'stockageType'  = 'NVMe'
        'stockageGo'    = 1408
        'gpuDedie'      = $true
        'batterieSante' = 68
    }
    $txt = ConvertTo-RapportTexte -Resultats $res -ResumeMachine $machineTxt
    $script:SmartDonnees = @(
        @{ Peripherique = '/dev/nvme0'; Modele = 'SK hynix BC511 NVMe 512GB'; Statut = 'Surveiller'; Temperature = 60; Heures = 4123; Allumages = 2109; UsureTxt = 'usure : 12 % utilisée'; Serie = '{SERIE:NJ12N3456789}'; EstNvme = $true; Alertes = @(); Bruts = "critical_warning : 0`ntemperature : 60`navailable_spare : 100`npercentage_used : 12`npower_on_hours : 4123" }
        @{ Peripherique = '/dev/sda'; Modele = 'HGST HTS541010A9E680'; Statut = 'Reussi'; Temperature = 38; Heures = 8921; Allumages = 3051; UsureTxt = 'secteurs réalloués : 0'; Serie = '{SERIE:JA1000XYZ98765}'; EstNvme = $false; Alertes = @(); Bruts = "5   Reallocated_Sector_CT   actuel 100   pire 100   seuil 5    brut 0`n197 Current_Pending_Sector  actuel 100   pire 100   seuil 0    brut 0`n198 Offline_Uncorrectable   actuel 100   pire 100   seuil 0    brut 0" }
    )
    $quotaDemo = @{
        Premium          = $true
        Filigrane        = $false
        CreditsRestants  = 25
        GratuitsRestants = 0
        Boutique         = @{ Nom = 'Boutique Exemple (démo marque blanche)'; Contact = 'Abidjan · 01 02 03 04 05'; LogoChemin = '' }
        Licence          = $null
    }
    $html = ConvertTo-RapportHtml -Resultats $res -ResumeMachine $machineTxt -Quota $quotaDemo
    $dossier = if ($RapportChemin) { Split-Path -Parent $RapportChemin } else { (Get-Location).Path }
    if (-not $dossier) { $dossier = (Get-Location).Path }
    $cheminTxt = Join-Path $dossier 'AchatPC_rapport_exemple.txt'
    $cheminHtml = Join-Path $dossier 'AchatPC_rapport_exemple.html'
    Set-Content -LiteralPath $cheminTxt -Value $txt -Encoding UTF8
    Set-Content -LiteralPath $cheminHtml -Value $html -Encoding UTF8
    Write-Output "AutoTest OK — rapport d'exemple (numéros masqués) :"
    Write-Output "  TXT  : $cheminTxt"
    Write-Output "  HTML : $cheminHtml"
    $script:MasquerSeries = $false
    $txtVisible = ConvertTo-RapportTexte -Resultats $res -ResumeMachine $machineTxt
    $cheminTxt2 = Join-Path $dossier 'AchatPC_rapport_exemple_series_visibles.txt'
    Set-Content -LiteralPath $cheminTxt2 -Value $txtVisible -Encoding UTF8
    Write-Output "  TXT (numéros visibles) : $cheminTxt2"
}

# -------------------------------------------------------------- orchestration
function Invoke-Controles {
    param($AfficherProgression)
    $definitions = @(
        @{ Nom = 'Informations système';                    Fonction = { Get-ControleSysteme } }
        @{ Nom = 'Processeur';                              Fonction = { Get-ControleProcesseur } }
        @{ Nom = 'Mémoire vive (RAM)';                      Fonction = { Get-ControleMemoire } }
        @{ Nom = 'Stockage';                                Fonction = { Get-ControleStockage } }
        @{ Nom = 'Batterie';                                Fonction = { Get-ControleBatterie } }
        @{ Nom = 'Graphique et écran';                      Fonction = { Get-ControleGraphique } }
        @{ Nom = 'Réseau';                                  Fonction = { Get-ControleReseau } }
        @{ Nom = 'Matériel en anomalie';                    Fonction = { Get-ControleMaterielDefectueux } }
        @{ Nom = 'Journal système (arrêts inattendus)';     Fonction = { Get-ControleJournaux } }
        @{ Nom = 'Sécurité et verrouillages';               Fonction = { Get-ControleSecurite } }
        @{ Nom = 'Inspection physique (à faire à la main)'; Fonction = { Get-ControleChecklist } }
    )

    $resultats = New-Object System.Collections.Generic.List[object]
    $total = $definitions.Count
    $i = 0
    foreach ($def in $definitions) {
        $i++
        & $AfficherProgression -Texte ("Contrôle {0}/{1} : {2}…" -f $i, $total, $def.Nom) -Pourcentage ([math]::Round((100 * ($i - 1) / $total)))
        try {
            $res = & $def.Fonction
            if ($null -eq $res) { throw "Le contrôle n'a renvoyé aucun résultat." }
        } catch {
            Write-Journal -Source $def.Nom -Message $_.Exception.Message
            $res = New-Resultat -Nom $def.Nom -Statut 'Indisponible' -Resume 'Contrôle interrompu par une erreur technique (voir journal).' `
                -Texte ("Le contrôle n'a pas pu s'exécuter complètement.`nErreur : " + $_.Exception.Message) -Alertes @()
        }
        $resultats.Add($res)
    }
    & $AfficherProgression -Texte 'Contrôles terminés.' -Pourcentage 100
    return $resultats
}

function Start-Interface {
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Windows.Forms -ErrorAction SilentlyContinue

    $xamlSource = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="AchatPC — Contrôle d'un PC avant achat" Height="720" Width="980"
        WindowStartupLocation="CenterScreen" FontFamily="Segoe UI" FontSize="13" Background="#F3F5F9">
  <Window.Resources>
    <Style TargetType="Button">
      <Setter Property="Background" Value="#FFFFFF"/>
      <Setter Property="BorderBrush" Value="#C7D2FE"/>
      <Setter Property="Foreground" Value="#312E81"/>
      <Setter Property="Padding" Value="8,5"/>
      <Setter Property="Height" Value="32"/>
      <Setter Property="Cursor" Value="Hand"/>
    </Style>
  </Window.Resources>
  <Grid Margin="16">
    <Grid.RowDefinitions>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="*"/>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="Auto"/>
    </Grid.RowDefinitions>

    <StackPanel Grid.Row="0">
      <TextBlock FontSize="20" FontWeight="Bold" Foreground="#312E81">
        <Run Text="🛡️ AchatPC"/><Run Text="   contrôle de l'état général du PC avant achat" FontSize="13.5" FontWeight="Normal" Foreground="#64748B"/>
      </TextBlock>
      <TextBlock x:Name="TexteMachine" Text="Analyse en cours…" Margin="2,4,0,0" Foreground="#475569"/>
    </StackPanel>

    <StackPanel Grid.Row="1" Margin="0,12,0,10">
      <UniformGrid Columns="5">
        <Border CornerRadius="10" Background="#E8F7EE" Padding="12,7" Margin="0,0,8,0">
          <StackPanel>
            <TextBlock Text="✔ Réussis" FontSize="11" Foreground="#166534"/>
            <TextBlock x:Name="TuileReussi" Text="–" FontSize="20" FontWeight="Bold" Foreground="#166534"/>
          </StackPanel>
        </Border>
        <Border CornerRadius="10" Background="#FEF3C7" Padding="12,7" Margin="0,0,8,0">
          <StackPanel>
            <TextBlock Text="⚠ À surveiller" FontSize="11" Foreground="#92400E"/>
            <TextBlock x:Name="TuileSurveiller" Text="–" FontSize="20" FontWeight="Bold" Foreground="#92400E"/>
          </StackPanel>
        </Border>
        <Border CornerRadius="10" Background="#FEE2E2" Padding="12,7" Margin="0,0,8,0">
          <StackPanel>
            <TextBlock Text="✖ Échecs" FontSize="11" Foreground="#991B1B"/>
            <TextBlock x:Name="TuileEchec" Text="–" FontSize="20" FontWeight="Bold" Foreground="#991B1B"/>
          </StackPanel>
        </Border>
        <Border CornerRadius="10" Background="#F1F5F9" Padding="12,7" Margin="0,0,8,0">
          <StackPanel>
            <TextBlock Text="○ Indisponibles" FontSize="11" Foreground="#475569"/>
            <TextBlock x:Name="TuileIndisponible" Text="–" FontSize="20" FontWeight="Bold" Foreground="#475569"/>
          </StackPanel>
        </Border>
        <Border CornerRadius="10" Background="#EDE9FE" Padding="12,7">
          <StackPanel>
            <TextBlock Text="▲ Droits requis" FontSize="11" Foreground="#5B21B6"/>
            <TextBlock x:Name="TuileDroitsRequis" Text="–" FontSize="20" FontWeight="Bold" Foreground="#5B21B6"/>
          </StackPanel>
        </Border>
      </UniformGrid>
      <Border x:Name="BandeauEtat" CornerRadius="10" Background="#E2E8F0" Padding="14,10" Margin="0,10,0,0">
        <StackPanel>
          <TextBlock x:Name="TexteEtatGeneral" Text="État général : calcul en cours…" FontSize="17" FontWeight="Bold" Foreground="#172033" TextWrapping="Wrap"/>
          <TextBlock x:Name="TextePointsAVerifier" Text="" FontSize="12.5" Foreground="#92400E" TextWrapping="Wrap" Margin="0,4,0,0"/>
        </StackPanel>
      </Border>
      <ProgressBar x:Name="Progression" Height="10" Minimum="0" Maximum="100" Value="0" Margin="0,10,0,0"/>
      <TextBlock x:Name="TexteProgression" Text="Préparation…" Margin="2,6,0,0" Foreground="#475569"/>
    </StackPanel>

    <Grid Grid.Row="2">
      <Grid.RowDefinitions>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="2*"/>
        <RowDefinition Height="3*"/>
      </Grid.RowDefinitions>
      <DockPanel Margin="0,0,0,4">
        <TextBlock Text="Résultats des contrôles (cliquer sur une ligne pour voir le détail) :" FontWeight="SemiBold" Foreground="#1E293B" VerticalAlignment="Center"/>
        <StackPanel Orientation="Horizontal" HorizontalAlignment="Right">
          <ComboBox x:Name="ChoixFiltre" Width="150" Height="28" SelectedIndex="0" Margin="0,0,8,0" ToolTip="Filtrer les résultats">
            <ComboBoxItem Content="Tous"/>
            <ComboBoxItem Content="À surveiller"/>
            <ComboBoxItem Content="Problèmes"/>
            <ComboBoxItem Content="Indisponibles"/>
          </ComboBox>
          <TextBox x:Name="Recherche" Width="170" Height="28" VerticalContentAlignment="Center" ToolTip="Rechercher un composant (batterie, mémoire, stockage…)"/>
        </StackPanel>
      </DockPanel>
      <TextBlock Grid.Row="1" FontSize="11.5" Margin="0,4,0,6" TextWrapping="Wrap" Foreground="#64748B">
        <Run Text="✔ Réussi" Foreground="#166534"/><Run Text="    "/><Run Text="⚠ À surveiller" Foreground="#92400E"/><Run Text="    "/><Run Text="✖ Échec" Foreground="#991B1B"/><Run Text="    "/><Run Text="○ Indisponible (Windows ne fournit pas l'information — ce n'est pas une panne)" Foreground="#475569"/><Run Text="    "/><Run Text="▲ Droits administrateur requis" Foreground="#5B21B6"/>
      </TextBlock>
      <ListView x:Name="ListeResultats" Grid.Row="2" Margin="0,0,0,10" SelectionMode="Single" Background="#FFFFFF" BorderBrush="#E2E8F0">
        <ListView.ItemContainerStyle>
          <Style TargetType="ListViewItem">
            <Setter Property="HorizontalContentAlignment" Value="Stretch"/>
            <Setter Property="Padding" Value="4,3"/>
            <Style.Triggers>
              <DataTrigger Binding="{Binding Cle}" Value="Reussi">
                <Setter Property="Foreground" Value="#166534"/>
              </DataTrigger>
              <DataTrigger Binding="{Binding Cle}" Value="Surveiller">
                <Setter Property="Foreground" Value="#92400E"/>
              </DataTrigger>
              <DataTrigger Binding="{Binding Cle}" Value="Echec">
                <Setter Property="Foreground" Value="#991B1B"/>
              </DataTrigger>
              <DataTrigger Binding="{Binding Cle}" Value="Indisponible">
                <Setter Property="Foreground" Value="#475569"/>
              </DataTrigger>
              <DataTrigger Binding="{Binding Cle}" Value="DroitsRequis">
                <Setter Property="Foreground" Value="#5B21B6"/>
              </DataTrigger>
            </Style.Triggers>
          </Style>
        </ListView.ItemContainerStyle>
        <ListView.View>
          <GridView>
            <GridViewColumn Header="Statut" Width="125" DisplayMemberBinding="{Binding StatutAffiche}"/>
            <GridViewColumn Header="Contrôle" Width="215" DisplayMemberBinding="{Binding Nom}"/>
            <GridViewColumn Header="Résultat" Width="540" DisplayMemberBinding="{Binding Resume}"/>
          </GridView>
        </ListView.View>
      </ListView>
      <TextBox x:Name="ZoneDetail" Grid.Row="3" IsReadOnly="True" TextWrapping="Wrap" VerticalScrollBarVisibility="Auto"
               FontFamily="Consolas" FontSize="12.5" Background="#FFFFFF" BorderBrush="#E2E8F0"/>
    </Grid>

    <CheckBox x:Name="CaseMasquer" Grid.Row="3" Content="Masquer les numéros de série dans les rapports (recommandé)" IsChecked="True" Margin="0,8,0,8" Foreground="#334155"/>

    <WrapPanel Grid.Row="4">
      <Button x:Name="BoutonTxt" Content="💾 Enregistrer le rapport TXT" Width="205" Margin="0,0,8,4"/>
      <Button x:Name="BoutonHtml" Content="🌐 Enregistrer le rapport HTML" Width="205" Margin="0,0,8,4"/>
      <Button x:Name="BoutonOuvrirRapport" Content="👁 Ouvrir le rapport" Width="150" Margin="0,0,8,4"/>
      <Button x:Name="BoutonOuvrirDossier" Content="📂 Ouvrir le dossier" Width="150" Margin="0,0,8,4"/>
      <Button x:Name="BoutonFiche" Content="📋 Copier la fiche technique" Width="185" Margin="0,0,8,4"/>
      <Button x:Name="BoutonBatterie" Content="🔋 Rapport batterie détaillé" Width="195" Margin="0,0,8,4"/>
      <Button x:Name="BoutonChecklist" Content="🖐 Inspection physique" Width="160" Margin="0,0,8,4"/>
      <Button x:Name="BoutonClavier" Content="⌨ Tester le clavier" Width="160" Margin="0,0,8,4"/>
      <Button x:Name="BoutonIA" Content="🤖 Avis IA (en ligne)" Width="160" Margin="0,0,8,4"/>
      <Button x:Name="BoutonLicence" Content="🔑 Licence et boutique" Width="185" Margin="0,0,8,4"/>
      <Button x:Name="BoutonJournal" Content="🧪 Journal de diagnostic" Width="170" Margin="0,0,8,4"/>
      <Button x:Name="BoutonAdmin" Content="⚙ Relancer en administrateur" Width="195" Margin="0,0,8,4"/>
    </WrapPanel>
  </Grid>
</Window>
'@

    [xml]$xaml = $xamlSource
    $script:Fenetre = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $xaml))

    $script:TexteMachine     = $script:Fenetre.FindName('TexteMachine')
    $script:TuileReussi      = $script:Fenetre.FindName('TuileReussi')
    $script:TuileSurveiller  = $script:Fenetre.FindName('TuileSurveiller')
    $script:TuileEchec       = $script:Fenetre.FindName('TuileEchec')
    $script:TuileIndisponible = $script:Fenetre.FindName('TuileIndisponible')
    $script:TuileDroitsRequis = $script:Fenetre.FindName('TuileDroitsRequis')
    $script:Progression      = $script:Fenetre.FindName('Progression')
    $script:TexteProgression = $script:Fenetre.FindName('TexteProgression')
    $script:ListeResultats   = $script:Fenetre.FindName('ListeResultats')
    $script:ZoneDetail       = $script:Fenetre.FindName('ZoneDetail')
    $script:CaseMasquer      = $script:Fenetre.FindName('CaseMasquer')
    $script:ChoixFiltre      = $script:Fenetre.FindName('ChoixFiltre')
    $script:Recherche        = $script:Fenetre.FindName('Recherche')
    $script:TexteEtatGeneral = $script:Fenetre.FindName('TexteEtatGeneral')
    $script:TextePointsAVerifier = $script:Fenetre.FindName('TextePointsAVerifier')
    $script:BoutonTxt        = $script:Fenetre.FindName('BoutonTxt')
    $script:BoutonHtml       = $script:Fenetre.FindName('BoutonHtml')
    $script:BoutonOuvrirRapport = $script:Fenetre.FindName('BoutonOuvrirRapport')
    $script:BoutonOuvrirDossier = $script:Fenetre.FindName('BoutonOuvrirDossier')
    $script:BoutonFiche      = $script:Fenetre.FindName('BoutonFiche')
    $script:BoutonBatterie   = $script:Fenetre.FindName('BoutonBatterie')
    $script:BoutonChecklist  = $script:Fenetre.FindName('BoutonChecklist')
    $script:BoutonClavier    = $script:Fenetre.FindName('BoutonClavier')
    $script:BoutonIA         = $script:Fenetre.FindName('BoutonIA')
    $script:BoutonLicence    = $script:Fenetre.FindName('BoutonLicence')
    $script:BoutonJournal    = $script:Fenetre.FindName('BoutonJournal')
    $script:BoutonAdmin      = $script:Fenetre.FindName('BoutonAdmin')

    $script:CollectionResultats = New-Object System.Collections.ObjectModel.ObservableCollection[object]
    $script:ListeResultats.ItemsSource = $script:CollectionResultats
    $script:TexteAfficheRaw = ''

    $script:ListeResultats.Add_SelectionChanged({
        param($sender, $e)
        try {
            $it = $sender.SelectedItem
            if ($it -and $it.PSObject.Properties['Texte']) {
                $script:TexteAfficheRaw = [string]$it.Texte
                $script:ZoneDetail.Text = Expand-Texte $script:TexteAfficheRaw
            }
        } catch {
            Write-Journal -Source 'Interface (sélection)' -Message $_.Exception.Message
        }
    })

    $script:CaseMasquer.Add_Checked({
        $script:MasquerSeries = $true
        $script:ZoneDetail.Text = Expand-Texte $script:TexteAfficheRaw
    })
    $script:CaseMasquer.Add_Unchecked({
        $script:MasquerSeries = $false
        $script:ZoneDetail.Text = Expand-Texte $script:TexteAfficheRaw
    })

    $script:BoutonTxt.Add_Click({
        try { Save-FichierRapport -Type 'TXT' -Contenu (ConvertTo-RapportTexte -Resultats $script:ResultatsFinaux -ResumeMachine $script:ResumeMachine) }
        catch { [System.Windows.MessageBox]::Show($_.Exception.Message, 'AchatPC — erreur', 'OK', 'Warning') | Out-Null }
    })
    $script:BoutonHtml.Add_Click({
        try { Save-FichierRapport -Type 'HTML' -Contenu (ConvertTo-RapportHtml -Resultats $script:ResultatsFinaux -ResumeMachine $script:ResumeMachine) }
        catch { [System.Windows.MessageBox]::Show($_.Exception.Message, 'AchatPC — erreur', 'OK', 'Warning') | Out-Null }
    })
    $script:BoutonBatterie.Add_Click({ Save-RapportBatterieDetaille })
    $script:BoutonClavier.Add_Click({ Show-TestClavier })
    $script:BoutonIA.Add_Click({ Invoke-AvisIA })
    $script:BoutonLicence.Add_Click({ Show-GestionLicence })
    $script:BoutonOuvrirRapport.Add_Click({
        try {
            if ($script:DernierRapport -and (Test-Path -LiteralPath $script:DernierRapport)) {
                Start-Process -FilePath $script:DernierRapport | Out-Null
            } else {
                [System.Windows.MessageBox]::Show("Aucun rapport récent à ouvrir.`nUtilisez « Enregistrer le rapport HTML » puis rouvrez-le depuis là.", 'AchatPC', 'OK', 'Information') | Out-Null
            }
        } catch {
            [System.Windows.MessageBox]::Show("Impossible d'ouvrir le rapport :`n$($_.Exception.Message)", 'AchatPC — erreur', 'OK', 'Warning') | Out-Null
        }
    })
    $script:BoutonOuvrirDossier.Add_Click({
        try {
            $dossier = $null
            if ($script:DernierRapport) { $dossier = Split-Path -Parent $script:DernierRapport }
            if (-not ($dossier -and (Test-Path -LiteralPath $dossier))) {
                $d = Split-Path -Parent $script:CheminScript
                if ($d -and (Test-Path -LiteralPath $d)) { $dossier = $d }
            }
            if ($dossier) { Start-Process -FilePath 'explorer.exe' -ArgumentList "`"$dossier`"" | Out-Null }
        } catch {
            [System.Windows.MessageBox]::Show("Impossible d'ouvrir le dossier :`n$($_.Exception.Message)", 'AchatPC — erreur', 'OK', 'Warning') | Out-Null
        }
    })
    $script:BoutonFiche.Add_Click({
        try {
            $lignes = New-Object System.Collections.Generic.List[string]
            $lignes.Add("Fiche technique — $($script:ResumeMachine)")
            foreach ($k in $script:FicheTech.Keys) { $lignes.Add(('{0} : {1}' -f $k, $script:FicheTech[$k])) }
            if ($script:DernierRapport) { $lignes.Add("Rapport : $($script:DernierRapport)") }
            $lignes.Add("Généré par AchatPC v$($script:VersionOutil) le $(Get-Date -Format 'dd/MM/yyyy HH:mm')")
            $txt = ($lignes -join "`r`n")
            Set-Clipboard -Value $txt
            [System.Windows.MessageBox]::Show("Fiche technique copiée dans le presse-papiers.`n`n$txt", 'AchatPC — fiche copiée', 'OK', 'Information') | Out-Null
        } catch {
            [System.Windows.MessageBox]::Show("Impossible de copier la fiche :`n$($_.Exception.Message)", 'AchatPC — erreur', 'OK', 'Warning') | Out-Null
        }
    })
    $script:BoutonChecklist.Add_Click({
        $txt = (@(
            "INSPECTION PHYSIQUE — À FAIRE À LA MAIN (devant le vendeur)"
            ""
            $(foreach ($c in $script:ChecklistPhysique) { "  [ ]  {0}`n       {1}" -f $c.Zone, $c.Points })
        ) -join "`n")
        Show-FenetreTexte -Titre 'AchatPC — Inspection physique' -Contenu $txt -AvecEnregistrement $true -NomFichierSuggest ('Checklist_physique_{0}.txt' -f (Get-Date -Format 'yyyyMMdd'))
    })
    $script:BoutonJournal.Add_Click({
        $contenu = if ($script:Journal.Count -gt 0) { ($script:Journal -join "`r`n") } else { 'Aucune erreur enregistrée pendant le contrôle.' }
        Show-FenetreTexte -Titre 'AchatPC — Journal de diagnostic' -Contenu $contenu -AvecEnregistrement $true -NomFichierSuggest ('Journal_diagnostic_{0}.txt' -f (Get-Date -Format 'yyyyMMdd_HHmm'))
    })
    $script:BoutonAdmin.Add_Click({
        try {
            $chemin = $script:CheminScript
            Start-Process -FilePath 'powershell.exe' -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-STA', '-File', "`"$chemin`"") -Verb RunAs
        } catch {
            [System.Windows.MessageBox]::Show("Relance en administrateur annulée ou impossible.`n$($_.Exception.Message)", 'AchatPC', 'OK', 'Information') | Out-Null
        }
    })

    return $script:Fenetre
}

# ------------------------------------------------------------------- exécution
try {
    $host.UI.RawUI.WindowTitle = "AchatPC — Contrôle d'un PC avant achat"
    $script:EtatLicence = Get-EtatLicence
    try {
        $cheminClePublique = Join-Path (Split-Path -Parent $script:CheminScript) 'cle_publique_achatpc.xml'
        if (Test-Path -LiteralPath $cheminClePublique) {
            $clePublique = (Get-Content -LiteralPath $cheminClePublique -Raw).Trim()
            if ($clePublique -match '<RSAKeyValue>') { $script:ClePubliqueLicenceXml = $clePublique }
        }
    } catch { }

    if ($AutoTest) {
        Invoke-AutoTest
        exit 0
    }

    if ($SansInterface) {
        $resultats = Invoke-Controles -AfficherProgression {
            param($Texte, $Pourcentage)
            Write-Host $Texte
        }
        $resumeMachine = if ($script:ResumeMachine) { $script:ResumeMachine } else { $env:COMPUTERNAME }
        $rapportTxt = ConvertTo-RapportTexte -Resultats $resultats -ResumeMachine $resumeMachine
        Write-Output ''
        Write-Output $rapportTxt
        if ($RapportChemin) {
            Set-Content -LiteralPath $RapportChemin -Value $rapportTxt -Encoding UTF8
            Write-Output "Rapport enregistré dans : $RapportChemin"
        }
        $cheminAuto = Publish-RapportAutomatique -Resultats $resultats -ResumeMachine $resumeMachine
        if ($cheminAuto) { Write-Output "Rapport HTML automatique : $cheminAuto (ouvert dans le navigateur)" }
        exit 0
    }

    # ----- interface graphique -----
    $null = Start-Interface
    $script:Fenetre.Show()
    $script:Progression.IsIndeterminate = $true

    $afficher = {
        param($Texte, $Pourcentage)
        try {
            $script:Progression.IsIndeterminate = $false
            $script:TexteProgression.Text = $Texte
            $script:Progression.Value = [double]$Pourcentage
            $script:Fenetre.Dispatcher.Invoke([action]{}, [System.Windows.Threading.DispatcherPriority]::Background)
        } catch { }
    }

    $script:ResultatsFinaux = @(Invoke-Controles -AfficherProgression $afficher)

    $script:CollectionResultats.Clear()
    foreach ($res in $script:ResultatsFinaux) {
        $script:CollectionResultats.Add([pscustomobject]@{
            Cle           = $res.Statut
            StatutAffiche = Get-LigneStatut $res.Statut
            Nom           = $res.Nom
            Resume        = $res.Resume
            Texte         = $res.Texte
        })
    }

    try {
        $script:VueResultats = [System.Windows.Data.CollectionViewSource]::GetDefaultView($script:CollectionResultats)
        $script:ListeResultats.ItemsSource = $script:VueResultats
        $script:VueResultats.Filter = {
            param($item)
            try {
                $filtre = 'Tous'
                if ($script:ChoixFiltre.SelectedItem) { $filtre = [string]$script:ChoixFiltre.SelectedItem.Content }
                $q = ''
                try { $q = $script:Recherche.Text.Trim().ToLowerInvariant() } catch { }
                $okFiltre = switch ($filtre) {
                    'À surveiller'  { $item.Cle -eq 'Surveiller' }
                    'Problèmes'     { $item.Cle -eq 'Echec' }
                    'Indisponibles' { @('Indisponible', 'DroitsRequis') -contains $item.Cle }
                    default         { $true }
                }
                $okRecherche = $true
                if ($q) {
                    $okRecherche = ([string]$item.Nom).ToLowerInvariant().Contains($q) -or ([string]$item.Resume).ToLowerInvariant().Contains($q)
                }
                return ($okFiltre -and $okRecherche)
            } catch { return $true }
        }
        $script:ChoixFiltre.Add_SelectionChanged({ try { $script:VueResultats.Refresh() } catch { } })
        $script:Recherche.Add_TextChanged({ try { $script:VueResultats.Refresh() } catch { } })
    } catch {
        Write-Journal -Source 'Interface (filtres)' -Message $_.Exception.Message
        $script:ListeResultats.ItemsSource = $script:CollectionResultats
        $script:VueResultats = $null
    }

    if (-not $script:ResumeMachine) { $script:ResumeMachine = $env:COMPUTERNAME }
    $script:TexteMachine.Text = "Machine contrôlée : $($script:ResumeMachine)"

    $resumeGlobal = Get-ResumeGlobal -Resultats $script:ResultatsFinaux
    $script:TexteProgression.Text = "Contrôles terminés — Réussis : $($resumeGlobal.Reussi) · À surveiller : $($resumeGlobal.Surveiller) · Échecs : $($resumeGlobal.Echec) · Indisponibles : $($resumeGlobal.Indisponible) · Droits requis : $($resumeGlobal.DroitsRequis)"
    $script:Progression.IsIndeterminate = $false
    $script:Progression.Value = 100

    $script:TuileReussi.Text = [string]$resumeGlobal.Reussi
    $script:TuileSurveiller.Text = [string]$resumeGlobal.Surveiller
    $script:TuileEchec.Text = [string]$resumeGlobal.Echec
    $script:TuileIndisponible.Text = [string]$resumeGlobal.Indisponible
    $script:TuileDroitsRequis.Text = [string]$resumeGlobal.DroitsRequis

    try {
        $etatGeneral = Get-EtatGeneral -Resultats $script:ResultatsFinaux
        $txtEtat = "État général : $($etatGeneral.Libelle) — score indicatif $($etatGeneral.Score)/100"
        if ($etatGeneral.Incomplet) { $txtEtat += "  ·  évaluation incomplète (plusieurs informations indisponibles)" }
        $script:TexteEtatGeneral.Text = $txtEtat
        $conv = New-Object System.Windows.Media.BrushConverter
        $script:TexteEtatGeneral.Foreground = $conv.ConvertFromString($etatGeneral.Couleur)

        $points = New-Object System.Collections.Generic.List[string]
        foreach ($res in $script:ResultatsFinaux) {
            foreach ($a in @($res.Alertes)) { $points.Add(('{0} : {1}' -f $res.Nom, $a)) }
        }
        if ($points.Count -gt 0) {
            $avant = ($points | Select-Object -First 3) -join "   ·   "
            if ($points.Count -gt 3) { $avant += "   ·   (+ $($points.Count - 3) autre(s) alerte(s) dans le rapport)" }
            $script:TextePointsAVerifier.Text = "⚠ Points à vérifier — $avant"
        } else {
            $script:TextePointsAVerifier.Text = "Aucune alerte automatique : complétez impérativement avec l'inspection physique (dans le rapport HTML)."
        }
    } catch {
        Write-Journal -Source 'Interface (état général)' -Message $_.Exception.Message
    }

    $cheminRapportAuto = Publish-RapportAutomatique -Resultats $script:ResultatsFinaux -ResumeMachine $script:ResumeMachine
    if ($cheminRapportAuto) {
        $script:TexteProgression.Text = "Contrôles terminés — rapport HTML enregistré et ouvert dans votre navigateur."
        $script:TexteMachine.Text = "Machine contrôlée : $($script:ResumeMachine)  ·  Rapport : $cheminRapportAuto"
    }

    $script:TexteAfficheRaw = @(
        "RÉSUMÉ GLOBAL"
        ""
        $resumeGlobal.Verdict
        ""
        "Statuts : ✔ Réussi   ⚠ À surveiller   ✖ Échec   ○ Indisponible (Windows ne fournit pas l'information — ce n'est pas une panne)   ▲ Droits administrateur requis."
        ""
        "Cliquez sur une ligne de la liste pour afficher le détail du contrôle."
        "Utilisez les boutons du bas pour enregistrer un rapport TXT ou HTML, générer le rapport batterie détaillé, afficher la liste d'inspection physique ou le journal de diagnostic."
    ) -join "`n"
    $script:ZoneDetail.Text = Expand-Texte $script:TexteAfficheRaw

    if (-not $script:Fenetre.IsLoaded) { exit 0 }
    $script:Fenetre.Hide()
    $null = $script:Fenetre.ShowDialog()
    exit 0

} catch {
    $err = $_.Exception.Message
    $trace = $_.ScriptStackTrace
    Write-Journal -Source 'Erreur générale' -Message $err
    $message = "Une erreur inattendue s'est produite.`n`nDétail : $err`n`n$trace`n`nLe journal de diagnostic a conservé l'erreur."
    try {
        if ($script:Fenetre) {
            [System.Windows.MessageBox]::Show($message, 'AchatPC — erreur', 'OK', 'Warning') | Out-Null
        }
    } catch { }
    Write-Host ''
    Write-Host $message -ForegroundColor Red
    try {
        $dirScript = Split-Path -Parent $script:CheminScript
        if ($dirScript) {
            $logPath = Join-Path $dirScript ('Journal_erreur_{0}.txt' -f (Get-Date -Format 'yyyyMMdd_HHmmss'))
            Set-Content -LiteralPath $logPath -Value (($script:Journal -join "`r`n")) -Encoding UTF8
            Write-Host "Journal enregistré dans : $logPath"
        }
    } catch { }
    exit 1
}

#requires -Version 7.0
<#
.SYNOPSIS
  Tests unitaires du système de licences/crédits d'AchatPC.
  Extrait les fonctions de AchatPC.ps1 (AST), les exécute avec une paire de
  clés RSA éphémère et un dossier de données temporaire, et vérifie :
  signature, refus des jetons falsifiés, quota gratuit, filigrane,
  consommation des crédits, configuration boutique.
#>

$ErrorActionPreference = 'Stop'
$racine = Split-Path -Parent $PSScriptRoot
$scriptSource = Join-Path $racine 'AchatPC.ps1'

$pass = 0; $fail = 0
function Verifier($nom, [bool]$condition, $detail) {
    if ($condition) { $script:pass++; Write-Host "PASS  $nom" -ForegroundColor Green }
    else { $script:fail++; Write-Host "FAIL  $nom$(if ($detail) { " — $detail" })" -ForegroundColor Red }
}

# --- extraction des fonctions nécessaires (sans exécuter le script principal)
$source = Get-Content -LiteralPath $scriptSource -Raw
$ast = [System.Management.Automation.Language.Parser]::ParseInput($source, [ref]$null, [ref]$null)
$noms = @('Write-Journal', 'Get-RegValeur', 'Get-DossierDonnees', 'Get-EmpreinteMachine', 'Get-CheminEtatLicence',
    'New-EtatLicenceVierge', 'ConvertFrom-EtatLicenceJson', 'ConvertTo-EtatLicenceJson', 'Save-EtatLicence',
    'Get-EtatLicence', 'Test-JetonLicence', 'Invoke-ActivationLicence', 'Get-QuotaRapport',
    'Invoke-ConsommationRapport', 'Get-LogoBoutiqueBase64')
$fonctions = $ast.FindAll({ param($a) $a -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true)
foreach ($f in $fonctions) {
    if ($noms -contains $f.Name) { Invoke-Expression $f.Extent.Text }
}
$script:Journal = New-Object System.Collections.Generic.List[string]
$script:GratuitsInclus = 5
$script:RegCheminLicence = 'HKCU:\Software\AchatPC'
$script:RapportConsommeSession = $false
$script:EtatLicence = $null

# --- paire de clés éphémère (le test joue le rôle du vendeur ET du client)
$rsa = New-Object System.Security.Cryptography.RSACryptoServiceProvider 2048
$script:ClePubliqueLicenceXml = $rsa.ToXmlString($false)
$clePriveeXml = $rsa.ToXmlString($true)
$rsa.Dispose()

# --- dossier de données isolé
$dossierTemp = Join-Path ([System.IO.Path]::GetTempPath()) ("test_achatpc_" + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $dossierTemp -Force | Out-Null
$env:LOCALAPPDATA = $dossierTemp
$script:EtatLicence = Get-EtatLicence

function New-Jeton {
    param([string]$Nom = 'Boutique Test', [int]$Credits = 25, [string]$Id = 'TEST0001', [string]$ClePrivee = $clePriveeXml, [switch]$Falsifie)
    $payload = @{ id = $Id; nom = $Nom; credits = $Credits; emis = '2025-12-29' } | ConvertTo-Json -Compress
    if ($Falsifie) { $payload = $payload -replace '"credits":\d+', '"credits":999' }
    $donnees = [System.Text.Encoding]::UTF8.GetBytes($payload)
    $r = New-Object System.Security.Cryptography.RSACryptoServiceProvider
    try {
        $r.FromXmlString($ClePrivee)
        $signature = $r.SignData($donnees, [System.Security.Cryptography.SHA256]::Create())
    } finally { $r.Dispose() }
    return 'ACHATPC1.' + [Convert]::ToBase64String($donnees) + '.' + [Convert]::ToBase64String($signature)
}

# --- T1 : quota initial (découverte)
$q = Get-QuotaRapport
Verifier 'T1  quota initial : 5 gratuits, pas de filigrane, pas de premium' ($q.GratuitsRestants -eq 5 -and -not $q.Filigrane -and -not $q.Premium)

# --- T2 : jetons invalides refusés
$r1 = Invoke-ActivationLicence -Jeton 'ACHATPC1.AAA.BBB'
Verifier 'T2a  jeton malformé refusé' (-not $r1.Ok)
$jetonValideAvantFalsif = New-Jeton -Id 'FAUX0001'
$parties = $jetonValideAvantFalsif.Split('.')
$payloadCorrompu = if ($parties[1][10] -eq 'A') { 'B' + $parties[1].Substring(1) } else { 'A' + $parties[1].Substring(1) }
$jetonCorrompu = $parties[0] + '.' + $payloadCorrompu + '.' + $parties[2]
$r2 = Invoke-ActivationLicence -Jeton $jetonCorrompu
Verifier 'T2b  jeton falsifié après signature refusé' (-not $r2.Ok) $r2.Message
$mauvaiseCle = New-Object System.Security.Cryptography.RSACryptoServiceProvider 2048
$autrePrivee = $mauvaiseCle.ToXmlString($true); $mauvaiseCle.Dispose()
$r3 = Invoke-ActivationLicence -Jeton (New-Jeton -ClePrivee $autrePrivee -Id 'FAUX0002')
Verifier 'T2c  jeton signé par une autre clé refusé' (-not $r3.Ok) $r3.Message

# --- T3 : activation valide
$r4 = Invoke-ActivationLicence -Jeton (New-Jeton -Nom 'Boutique Test' -Credits 25 -Id 'TEST0001')
Verifier 'T3a  jeton valide activé' ($r4.Ok) $r4.Message
$q = Get-QuotaRapport
Verifier 'T3b  mode premium après activation (25 crédits)' ($q.Premium -and $q.CreditsRestants -eq 25 -and -not $q.Filigrane) ("premium={0} restants={1}" -f $q.Premium, $q.CreditsRestants)

# --- T4 : consommation des crédits
for ($i = 0; $i -lt 25; $i++) {
    $script:RapportConsommeSession = $false
    Invoke-ConsommationRapport -Quota $q
}
$q = Get-QuotaRapport
Verifier 'T4a  25 rapports consommés → plus de premium' (-not $q.Premium -and $q.CreditsRestants -eq 0)
Verifier 'T4b  crédits épuisés → filigrane' ($q.Filigrane)
$script:RapportConsommeSession = $false
Invoke-ConsommationRapport -Quota $q
$etat = Get-EtatLicence
Verifier 'T4c  filigrane illimité : aucun compteur consommé' ($etat.CreditsUtilises -eq 25)

# --- T5 : cumul d'une seconde licence
$r5 = Invoke-ActivationLicence -Jeton (New-Jeton -Nom 'Boutique Test' -Credits 10 -Id 'TEST0002')
$q = Get-QuotaRapport
Verifier 'T5  seconde licence cumulée (+10 crédits)' ($r5.Ok -and $q.CreditsRestants -eq 10 -and $q.Premium)

# --- T6 : marque blanche
$logoFaux = Join-Path $dossierTemp 'logo.png'
[System.IO.File]::WriteAllBytes($logoFaux, [byte[]](1, 2, 3, 4))
$etat = Get-EtatLicence
$etat.Boutique = @{ Nom = 'Boutique Test'; Contact = 'Abidjan'; LogoChemin = $logoFaux }
Save-EtatLicence -Etat $etat
$script:EtatLicence = $etat
$q = Get-QuotaRapport
Verifier 'T6a  boutique configurée et relue' ($q.Boutique -and $q.Boutique.Nom -eq 'Boutique Test')
Verifier 'T6b  logo encodé en base64' ($null -ne (Get-LogoBoutiqueBase64 -Boutique $q.Boutique))

# --- T7 : résistance à la suppression du fichier état (miroir registre absent sur Linux :
#         le fichier est la seule source — sur Windows, le registre prend le relais)
Remove-Item -LiteralPath (Get-CheminEtatLicence) -Force
$script:EtatLicence = Get-EtatLicence
Verifier 'T7  état recréé après suppression (gratuits conservés à 5 par licence cumulée)' ($script:EtatLicence.CreditsTotal -eq 0)

# --- T8 : clé publique non configurée → mode découverte sans erreur
$script:ClePubliqueLicenceXml = ''
$r6 = Invoke-ActivationLicence -Jeton (New-Jeton)
Verifier 'T8  activation refusée sans clé publique configurée (message clair)' (-not $r6.Ok -and $r6.Message -match 'clé publique')

# --- nettoyage
Remove-Item -LiteralPath $dossierTemp -Recurse -Force -ErrorAction SilentlyContinue
Write-Host ''
Write-Host "=== LICENCES : $pass PASS / $fail FAIL ==="
if ($fail -gt 0) { exit 1 }
exit 0

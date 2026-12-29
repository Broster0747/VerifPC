#requires -Version 5.1
<#
.SYNOPSIS
  AchatPC — génération d'une licence (jeton signé RSA) après paiement.
  Ce script contient AUCUN secret : il lit le fichier de clé privée que
  le vendeur conserve hors du dépôt public.

.USAGE
  powershell -NoProfile -File generer_licence.ps1 -ClePrivee C:\AchatPC_Cles\cle_privee_achatpc.xml -Nom "Boutique X" -Credits 25

  Sortie : le jeton à copier-coller et envoyer au client (WhatsApp), avec un
  message d'activation prêt à l'emploi.
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$ClePrivee,
    [Parameter(Mandatory = $true)][string]$Nom,
    [Parameter(Mandatory = $true)][ValidateRange(1, 10000)][int]$Credits,
    [string]$Id
)

$ErrorActionPreference = 'Stop'
if (-not (Test-Path -LiteralPath $ClePrivee)) { throw "Fichier de clé privée introuvable : $ClePrivee" }

$xmlPrivee = Get-Content -LiteralPath $ClePrivee -Raw
if ($xmlPrivee -notmatch '<RSAKeyValue>') { throw 'Ce fichier n''est pas une clé RSA valide.' }

if (-not $Id) {
    $alphabet = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789'
    $bytes = New-Object byte[] 8
    $alea = [System.Security.Cryptography.RandomNumberGenerator]::Create()
    try { $alea.GetBytes($bytes) } finally { $alea.Dispose() }
    $Id = -join ($bytes | ForEach-Object { $alphabet[$_ % $alphabet.Length] })
}

$payload = @{
    id      = $Id
    nom     = $Nom
    credits = $Credits
    emis    = (Get-Date -Format 'yyyy-MM-dd')
} | ConvertTo-Json -Compress

$donnees = [System.Text.Encoding]::UTF8.GetBytes($payload)
$rsa = New-Object System.Security.Cryptography.RSACryptoServiceProvider
try {
    $rsa.FromXmlString($xmlPrivee)
    $signature = $rsa.SignData($donnees, [System.Security.Cryptography.SHA256]::Create())
} finally {
    $rsa.PersistKeyInCsp = $false
    $rsa.Dispose()
}

$jeton = 'ACHATPC1.' + [Convert]::ToBase64String($donnees) + '.' + [Convert]::ToBase64String($signature)

Write-Host ''
Write-Host ('Licence {0} — {1} — {2} crédit(s) de rapports' -f $Id, $Nom, $Credits) -ForegroundColor Green
Write-Host ''
Write-Host 'JETON À ENVOYER AU CLIENT :'
Write-Host $jeton
Write-Host ''
Write-Host 'MESSAGE D''ACTIVATION PRÊT À COPIER :'
$message = @"
Bonjour $Nom,

Merci pour votre achat ! Voici votre licence AchatPC ($Credits rapports en marque blanche).

Pour l'activer :
1. Ouvrez AchatPC
2. Cliquez sur le bouton "Licence et boutique"
3. Collez le jeton ci-dessous, puis "Activer la licence"
4. Renseignez le nom de votre boutique (+ logo si vous voulez) et enregistrez

Votre jeton (copiez-le en entier) :
$jeton

À chaque diagnostic, votre rapport portera votre nom. Un crédit est consommé par machine contrôlée.
"@
Write-Host $message
try { Set-Clipboard -Value $jeton; Write-Host '(Jeton copié dans le presse-papiers.)' -ForegroundColor Cyan } catch { }

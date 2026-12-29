#requires -Version 5.1
<#
.SYNOPSIS
  AchatPC — création de la paire de clés de licences (à exécuter UNE FOIS,
  sur la machine du vendeur, en dehors du dépôt public).

.USAGE
  powershell -NoProfile -File creer_cles.ps1 -DossierSortie C:\AchatPC_Cles

.QU'IL SE PASSE
  - Génère une paire RSA 2048 bits.
  - Écrit "cle_privee_achatpc.xml" (SECRET — à conserver hors ligne, jamais
    dans le dépôt, jamais envoyée par email/WhatsApp).
  - Écrit "cle_publique_achatpc.xml" et affiche la ligne à copier dans
    AchatPC.ps1 ($script:ClePubliqueLicenceXml).
#>

[CmdletBinding()]
param(
    [string]$DossierSortie = '.'
)

$ErrorActionPreference = 'Stop'
if (-not (Test-Path -LiteralPath $DossierSortie)) { New-Item -ItemType Directory -Path $DossierSortie -Force | Out-Null }

$rsa = New-Object System.Security.Cryptography.RSACryptoServiceProvider 2048
try {
    $privee = $rsa.ToXmlString($true)
    $publique = $rsa.ToXmlString($false)
} finally {
    $rsa.PersistKeyInCsp = $false
    $rsa.Dispose()
}

$cheminPrivee = Join-Path $DossierSortie 'cle_privee_achatpc.xml'
$cheminPublique = Join-Path $DossierSortie 'cle_publique_achatpc.xml'
Set-Content -LiteralPath $cheminPrivee -Value $privee -Encoding UTF8
Set-Content -LiteralPath $cheminPublique -Value $publique -Encoding UTF8

Write-Host ''
Write-Host 'Cles creees.' -ForegroundColor Green
Write-Host ''
Write-Host "  CLE PRIVEE  : $cheminPrivee" -ForegroundColor Yellow
Write-Host '  -> SECRET ABSOLU. Copiez ce fichier sur une cle USB ou un coffre'
Write-Host '     personnel. Ne le committez JAMAIS, ne l''envoyez JAMAIS.'
Write-Host "  CLE PUBLIQUE: $cheminPublique"
Write-Host ''
Write-Host 'PROCHAINE ETAPE — 2 options (la 1re est recommandée) :' -ForegroundColor Cyan
Write-Host ''
Write-Host 'Option A : copiez le fichier cle_publique_achatpc.xml à côté de AchatPC.ps1'
Write-Host '(dans le dossier de l''outil). Il sera chargé automatiquement au démarrage.'
Write-Host ''
Write-Host 'Option B : ouvrez AchatPC.ps1, cherchez la ligne "$script:ClePubliqueLicenceXml"'
Write-Host 'et remplacez-la par :'
Write-Host ''
Write-Host ('$script:ClePubliqueLicenceXml = @' + "'")
Write-Host $publique
Write-Host ("'@")
Write-Host ''
Write-Host ('Les licences seront alors générées avec : generer_licence.ps1 -ClePrivee "' + $cheminPrivee + '" -Nom "Boutique X" -Credits 25')

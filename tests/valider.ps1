#requires -Version 7.0
<#
.SYNOPSIS
  Validation automatique d'AchatPC : syntaxe, audit statique du dépôt,
  génération du rapport d'exemple (-AutoTest) et harnais JavaScript (jsdom).

.USAGE
  pwsh -NoProfile -File tests/valider.ps1
  # avec Node + jsdom installés dans tests/ (npm install) pour le harnais complet

.CODE DE SORTIE
  0 = tout passe ; 1 = au moins un contrôle en échec.
#>

[CmdletBinding()]
param(
    [switch]$SansHarnaisJs
)

$ErrorActionPreference = 'Stop'
$racine = Split-Path -Parent $PSScriptRoot
$script = Join-Path $racine 'AchatPC.ps1'
$echecs = [System.Collections.Generic.List[string]]::new()
$ok     = [System.Collections.Generic.List[string]]::new()

function Verifier($nom, [bool]$condition, $detail) {
    if ($condition) { $ok.Add($nom) | Out-Null; Write-Host "PASS  $nom" -ForegroundColor Green }
    else { $echecs.Add($nom) | Out-Null; Write-Host "FAIL  $nom$(if ($detail) { " — $detail" })" -ForegroundColor Red }
}

Write-Host "=== Validation AchatPC — $(Get-Date -Format 'yyyy-MM-dd HH:mm') ===" -ForegroundColor Cyan

# 1. Syntaxe PowerShell
$errs = $null
[System.Management.Automation.Language.Parser]::ParseFile($script, [ref]$null, [ref]$errs) | Out-Null
Verifier 'Syntaxe PowerShell' ($errs.Count -eq 0) (($errs | Select-Object -First 3 | ForEach-Object { $_.Message }) -join ' | ')

# 2. Audit statique du dépôt + tests unitaires licences
$audit = Join-Path $PSScriptRoot '..' | Join-Path -ChildPath 'outils' | Join-Path -ChildPath 'audit_depot.ps1'
if (Test-Path $audit) {
    & $audit
    Verifier 'Audit statique du dépôt' ($LASTEXITCODE -eq 0) 'voir détails ci-dessus'
} else {
    Verifier 'Audit statique du dépôt' $false "script introuvable : $audit"
}
Write-Host '--- Tests unitaires licences/crédits ---' -ForegroundColor Cyan
& (Join-Path $PSScriptRoot 'test_licences.ps1')
Verifier 'Tests unitaires licences' ($LASTEXITCODE -eq 0) "échecs : $LASTEXITCODE"
Write-Host '--- Tests unitaires S.M.A.R.T. (smartctl) ---' -ForegroundColor Cyan
& (Join-Path $PSScriptRoot 'test_smart.ps1')
Verifier 'Tests unitaires S.M.A.R.T.' ($LASTEXITCODE -eq 0) "échecs : $LASTEXITCODE"

# 3. Génération du rapport d'exemple (-AutoTest)
$dossierTemp = if ($env:RUNNER_TEMP) { $env:RUNNER_TEMP } elseif ($env:TEMP) { $env:TEMP } else { '/tmp' }
$rapportHtml = Join-Path $dossierTemp 'AchatPC_rapport_exemple.html'
if (Test-Path $rapportHtml) { Remove-Item $rapportHtml -Force }
Push-Location $dossierTemp
try     { $sortie = & $script -AutoTest 2>&1 }
finally { Pop-Location }
Verifier '-AutoTest s''exécute sans erreur' ($LASTEXITCODE -eq 0) (($sortie | Select-Object -Last 2) -join ' | ')
Verifier 'Rapport HTML généré' (Test-Path $rapportHtml) $rapportHtml

if (Test-Path $rapportHtml) {
    $html = Get-Content $rapportHtml -Raw
    Verifier 'Rapport : 13 curseurs d''inspection' (([regex]::Matches($html, 'data-bareme=')).Count -ge 13)
    Verifier 'Rapport : SPECS injectés' ($html -match 'var SPECS = \{"cpu":"[^"]+"')
    Verifier 'Rapport : estimation de prix présente' ($html -match 'valInd' -and $html -match 'valConseil')
    Verifier 'Rapport : section avis IA présente' ($html -match 'avis-ia' -or $html -match 'Avis IA')
    Verifier 'Rapport : mentions de non-garantie' ($html -match 'indicatif|non-garantie|à confirmer|ne constitue pas' )
    Verifier 'Rapport : bande de marque blanche (démo AutoTest)' ($html -match 'boutique-band')
    Verifier 'Rapport : bandeau juridique durci' ($html -match 'bandeau-legal')

    # Intégration licences : 1re exécution → rapport gratuit ; état forcé à 5 → filigrane
    $envLocalAppData = $env:LOCALAPPDATA
    $dossierLicence = Join-Path ([System.IO.Path]::GetTempPath()) ("valider_licence_" + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $dossierLicence -Force | Out-Null
    $env:LOCALAPPDATA = $dossierLicence
    try {
        Push-Location $dossierLicence
        try     { & $script -SansInterface *> $null } finally { Pop-Location }
        $rapports = Get-ChildItem (Join-Path $racine 'Rapport_AchatPC_*.html') -ErrorAction SilentlyContinue | Sort-Object LastWriteTime
        if ($rapports) {
            $html1 = Get-Content ($rapports | Select-Object -Last 1).FullName -Raw
            Verifier 'Licence : 1er rapport sans filigrane (mode découverte)' ($html1 -notmatch 'class="filigrane-band"')
            $fichierEtat = Join-Path $dossierLicence 'AchatPC\etat_licence.json'
            if (Test-Path $fichierEtat) {
                $etatForce = Get-Content $fichierEtat -Raw | ConvertFrom-Json
                $etatForce.GratuitsUtilises = 5
                Set-Content -LiteralPath $fichierEtat -Value ($etatForce | ConvertTo-Json) -Encoding UTF8
                Push-Location $dossierLicence
                try     { & $script -SansInterface *> $null } finally { Pop-Location }
                $rapports = Get-ChildItem (Join-Path $racine 'Rapport_AchatPC_*.html') -ErrorAction SilentlyContinue | Sort-Object LastWriteTime
                $html2 = Get-Content ($rapports | Select-Object -Last 1).FullName -Raw
                Verifier 'Licence : 5 gratuits épuisés → filigrane actif' ($html2 -match 'class="filigrane-band"')
            } else {
                Verifier 'Licence : fichier d''état créé par l''exécution' $false
            }
        } else {
            Verifier 'Licence : rapport généré en mode -SansInterface' $false
        }
    } finally {
        $env:LOCALAPPDATA = $envLocalAppData
        Get-ChildItem (Join-Path $racine 'Rapport_AchatPC_*.html') -ErrorAction SilentlyContinue | Remove-Item -Force
        Remove-Item -LiteralPath $dossierLicence -Recurse -Force -ErrorAction SilentlyContinue
    }
}

# 4. Harnais JavaScript (jsdom) si Node disponible
if (-not $SansHarnaisJs) {
    $node = (Get-Command node -ErrorAction SilentlyContinue)
    if ($node) {
        $dossierTests = $PSScriptRoot
        if (-not (Test-Path (Join-Path $dossierTests 'node_modules/jsdom'))) {
            Write-Host 'Installation de jsdom (npm install)...' -ForegroundColor Yellow
            Push-Location $dossierTests
            npm install --no-audit --no-fund 2>&1 | Out-Null
            Pop-Location
        }
        if (Test-Path (Join-Path $dossierTests 'node_modules/jsdom')) {
            Write-Host '--- Harnais JS (rapport réel dans jsdom) ---' -ForegroundColor Cyan
            & node (Join-Path $dossierTests 'harnais_rapport.mjs') $rapportHtml
            Verifier 'Harnais JS du rapport' ($LASTEXITCODE -eq 0) "scénarios en échec : $LASTEXITCODE"
        } else {
            Verifier 'Harnais JS du rapport' $false 'jsdom non installé (npm install dans tests/)'
        }
    } else {
        Write-Host 'Node.js absent — harnais JS ignoré.' -ForegroundColor Yellow
    }
}

# 5. Bilan
Write-Host ''
Write-Host "=== RÉSULTAT : $($ok.Count) PASS / $($echecs.Count) FAIL ===" -ForegroundColor $(if ($echecs.Count -eq 0) { 'Green' } else { 'Red' })
if ($echecs.Count -gt 0) {
    Write-Host 'Contrôles en échec :' -ForegroundColor Red
    $echecs | ForEach-Object { Write-Host "  - $_" -ForegroundColor Red }
    exit 1
}
exit 0

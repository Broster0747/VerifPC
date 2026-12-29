#requires -Version 7.0
<#
.SYNOPSIS
  Audit statique du dépôt AchatPC : bugs connus, secrets, propreté,
  documentation, cohérence de version. Sans exécution du produit.

.USAGE
  pwsh -NoProfile -File outils/audit_depot.ps1

.CODE DE SORTIE
  0 = aucune erreur ; 1 = au moins une erreur (les alertes n'arrêtent pas).
#>

[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$racine = Split-Path -Parent $PSScriptRoot
$script = Join-Path $racine 'AchatPC.ps1'
$erreurs  = [System.Collections.Generic.List[string]]::new()
$alertes  = [System.Collections.Generic.List[string]]::new()

function Erreur($nom, $detail) { $erreurs.Add("$nom — $detail") | Out-Null; Write-Host "ERREUR $nom — $detail" -ForegroundColor Red }
function Alerte($nom, $detail) { $alertes.Add("$nom — $detail") | Out-Null; Write-Host "ALERTE $nom — $detail" -ForegroundColor Yellow }
function Ok($nom, $detail)     { Write-Host "OK     $nom$(if ($detail) { " — $detail" })" -ForegroundColor Green }

Write-Host "=== Audit statique du dépôt AchatPC — $(Get-Date -Format 'yyyy-MM-dd HH:mm') ===" -ForegroundColor Cyan

if (-not (Test-Path $script)) { Erreur 'Script principal' "$script introuvable"; exit 1 }
$contenu = Get-Content $script -Raw

# 1. Classe de bug connue : regex JS à double backslash dans les chaînes PS simple-quotes
$doubleBackslash = [regex]::Matches($contenu, "'[^'\r\n]*\\\\[ds()][^'\r\n]*'")
if ($doubleBackslash.Count -gt 0) {
    Erreur 'Regex JS doublées (bug connu v3)' "$($doubleBackslash.Count) occurrence(s) de \\d/\\s/\\( /\\) dans des chaînes simple-quotes — regex JS invalides"
} else {
    Ok 'Regex JS doublées' 'aucune occurrence de la classe de bug connue'
}

# 2. Secrets en dur
$motifsSecrets = @(
    @{ Nom = 'Clé API type sk-…';        Regex = 'sk-[A-Za-z0-9]{16,}' },
    @{ Nom = 'Clé assignée en dur';      Regex = "(?i)(api[_-]?key|secret|token)\s*=\s*['""][A-Za-z0-9_\-]{20,}['""]" },
    @{ Nom = 'Bearer en dur';            Regex = "Bearer\s+[A-Za-z0-9_\-\.]{20,}" }
)
foreach ($m in $motifsSecrets) {
    $trouves = [regex]::Matches($contenu, $m.Regex)
    if ($trouves.Count -gt 0) { Erreur "Secret en dur : $($m.Nom)" "$($trouves.Count) occurrence(s) — retirer immédiatement et révoquer la clé" }
    else { Ok "Secrets : $($m.Nom)" 'aucun' }
}

# 3. Fichiers générés oubliés dans le dépôt
$residus = Get-ChildItem $racine -File | Where-Object { $_.Name -match '^(Rapport_AchatPC_.*\.html|Rapport_AchatPC_.*\.txt|Journal_erreur_.*\.txt|AchatPC_rapport_exemple.*)$' }
if ($residus) { Alerte 'Fichiers générés committés' (($residus | ForEach-Object Name) -join ', ') }
else { Ok 'Propreté du dépôt' 'aucun rapport/journal généré' }

# 4. Documentation présente
foreach ($doc in 'LIRE_MOI.txt', 'GUIDE_UTILISATION.md', 'LIMITES_ET_STATUTS.md', 'TESTS_EFFECTUES.md') {
    if (Test-Path (Join-Path $racine $doc)) { Ok "Documentation : $doc" }
    else { Alerte "Documentation : $doc" 'fichier manquant' }
}

# 5. Cohérence de version (script vs documentation)
$mVersion = [regex]::Match($contenu, "\`$script:VersionOutil\s*=\s*'([^']+)'")
if ($mVersion.Success) {
    $version = $mVersion.Groups[1].Value
    $docsVersionnes = Get-ChildItem $racine -File -Include '*.md', '*.txt' | Where-Object { $_.Name -ne 'SUIVI_PROJET.md' }
    $incoherents = @()
    foreach ($d in $docsVersionnes) {
        $t = Get-Content $d.FullName -Raw
        $mentions = [regex]::Matches($t, '(?<![\d.])v?(\d+\.\d+\.\d+)(?![\d.])') | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique
        if ($mentions -and ($mentions -notcontains $version) -and ($mentions.Count -gt 0) -and ($mentions | Where-Object { $_ -like "$($version.Split('.')[0]).*" }).Count -eq 0) {
            $incoherents += "$($d.Name) ($($mentions -join '/'))"
        }
    }
    if ($incoherents) { Alerte 'Version documentée divergente' "script = $version ; $($incoherents -join ' ; ')" }
    else { Ok 'Cohérence de version' "script = $version" }
} else {
    Alerte 'Version' 'chaîne $script:VersionOutil introuvable'
}

# 6. Éléments commerciaux attendus (licences, marque blanche) — alerte informative
foreach ($attendu in @('licence', 'credit', 'marque blanche', 'filigrane')) {
    if ($contenu -notmatch "(?i)$attendu") { Alerte 'Monétisation' "aucune trace de « $attendu » dans le code (fonctionnalité commerciale non implémentée ?)" }
}

# 7. État git (informatif)
try {
    $modifs = git -C $racine status --porcelain
    if ($modifs) { Alerte 'Git' "$(($modifs | Measure-Object).Count) fichier(s) non commité(s)" }
    else { Ok 'Git' 'dépôt propre' }
    $tag = git -C $racine tag --list --points-at HEAD
    if (-not $tag) { Alerte 'Git' 'aucun tag sur HEAD — penser à taguer chaque version publiée' }
    else { Ok 'Git' "tag : $tag" }
} catch { Alerte 'Git' "vérification impossible : $($_.Exception.Message)" }

# 8. Bilan
Write-Host ''
if ($erreurs.Count -gt 0) {
    Write-Host "=== AUDIT : $($erreurs.Count) ERREUR(S), $($alertes.Count) ALERTE(S) ===" -ForegroundColor Red
    exit 1
}
Write-Host "=== AUDIT : aucune erreur, $($alertes.Count) alerte(s) ===" -ForegroundColor $(if ($alertes.Count) { 'Yellow' } else { 'Green' })
exit 0

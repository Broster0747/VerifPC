#requires -Version 7.0
<#
.SYNOPSIS
  Tests unitaires de l'intégration S.M.A.R.T. (smartctl) d'AchatPC :
  règles de notation (HDD ATA et NVMe), températures, usure, invocation
  du binaire (JSON, délai dépassé, sortie illisible), synthèse complète
  avec un faux smartctl et masquage des numéros de série.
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
$noms = @('Write-Journal', 'Get-LigneStatut', 'Get-StatutLePlusGrave', 'Get-SmartctlChemin',
    'Invoke-SmartctlJson', 'Get-ValeurSmartBrute', 'Get-EvaluationSmart', 'Get-SmartSynthese', 'Expand-Texte')
$fonctions = $ast.FindAll({ param($a) $a -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true)
foreach ($f in $fonctions) {
    if ($noms -contains $f.Name) { Invoke-Expression $f.Extent.Text }
}
$script:Journal = New-Object System.Collections.Generic.List[string]
$script:StatutLibelles = @{ Reussi = 'Réussi'; Surveiller = 'À surveiller'; Echec = 'Échec'; Indisponible = 'Indisponible'; DroitsRequis = 'Droits requis' }
$script:StatutSymboles = @{ Reussi = '✔'; Surveiller = '⚠'; Echec = '✖'; Indisponible = '○'; DroitsRequis = '▲' }
$script:MasquerSeries = $true
$script:SmartctlCheminTest = $null
$script:CheminScript = $scriptSource

function JHdd {
    param([int]$Realloc = 0, [int]$Attente = 0, [int]$Incorr = 0, [int]$Temp = 38, [int]$Heures = 3000, [bool]$Passe = $true)
    @{ device = @{ type = 'sat' }; smart_status = @{ passed = $Passe }; temperature = @{ current = $Temp }
       power_on_time = @{ hours = $Heures }; power_cycle_count = 1200
       ata_smart_attributes = @{ table = @(
           @{ id = 5;   name = 'Reallocated_Sector_Ct';  value = 100; worst = 100; thresh = 5;  raw = @{ value = $Realloc } }
           @{ id = 197; name = 'Current_Pending_Sector'; value = 100; worst = 100; thresh = 0;  raw = @{ value = $Attente } }
           @{ id = 198; name = 'Offline_Uncorrectable';  value = 100; worst = 100; thresh = 0;  raw = @{ value = $Incorr } }
       ) } }
}
function JNvme {
    param([int]$Usure = 5, [int]$Spare = 100, [int]$Temp = 45, [int]$Heures = 2000, [bool]$Passe = $true)
    @{ device = @{ type = 'nvme' }; smart_status = @{ passed = $Passe }; temperature = @{ current = $Temp }
       power_on_time = @{ hours = $Heures }; power_cycle_count = 800
       nvme_smart_health_information_log = @{ percentage_used = $Usure; available_spare = $Spare; critical_warning = 0 } }
}

# --- T1 : disques sains
$e = Get-EvaluationSmart -Json (JHdd)
Verifier 'T1a  HDD sain → Réussi, aucune alerte' ($e.Statut -eq 'Reussi' -and $e.Alertes.Count -eq 0) ($e.Statut + ' / ' + $e.Alertes.Count + ' alerte(s)')
$e = Get-EvaluationSmart -Json (JNvme)
Verifier 'T1b  NVMe sain → Réussi, aucune alerte' ($e.Statut -eq 'Reussi' -and $e.Alertes.Count -eq 0)

# --- T2 : secteurs ATA
$e = Get-EvaluationSmart -Json (JHdd -Realloc 12)
Verifier 'T2a  réalloués 12 → Échec' ($e.Statut -eq 'Echec') $e.Statut
$e = Get-EvaluationSmart -Json (JHdd -Realloc 2)
Verifier 'T2b  réalloués 2 → Surveiller' ($e.Statut -eq 'Surveiller') $e.Statut
$e = Get-EvaluationSmart -Json (JHdd -Attente 6)
Verifier 'T2c  en attente 6 → Échec' ($e.Statut -eq 'Echec')
$e = Get-EvaluationSmart -Json (JHdd -Attente 2)
Verifier 'T2d  en attente 2 → Surveiller' ($e.Statut -eq 'Surveiller')
$e = Get-EvaluationSmart -Json (JHdd -Incorr 1)
Verifier 'T2e  incorrigibles 1 → Échec' ($e.Statut -eq 'Echec')

# --- T3 : NVMe usure / blocs de réserve
$e = Get-EvaluationSmart -Json (JNvme -Usure 95)
Verifier 'T3a  NVMe usure 95 % → Échec' ($e.Statut -eq 'Echec')
$e = Get-EvaluationSmart -Json (JNvme -Usure 75)
Verifier 'T3b  NVMe usure 75 % → Surveiller' ($e.Statut -eq 'Surveiller')
$e = Get-EvaluationSmart -Json (JNvme -Spare 8)
Verifier 'T3c  NVMe réserve 8 % → Échec' ($e.Statut -eq 'Echec')
$e = Get-EvaluationSmart -Json (JNvme -Spare 15)
Verifier 'T3d  NVMe réserve 15 % → Surveiller' ($e.Statut -eq 'Surveiller')

# --- T4 : températures (seuils HDD 50/60, NVMe 55/70)
$e = Get-EvaluationSmart -Json (JNvme -Temp 62)
Verifier 'T4a  NVMe 62 °C → Surveiller' ($e.Statut -eq 'Surveiller') $e.Statut
$e = Get-EvaluationSmart -Json (JNvme -Temp 72)
Verifier 'T4b  NVMe 72 °C → Échec' ($e.Statut -eq 'Echec')
$e = Get-EvaluationSmart -Json (JHdd -Temp 52)
Verifier 'T4c  HDD 52 °C → Surveiller' ($e.Statut -eq 'Surveiller') $e.Statut
$e = Get-EvaluationSmart -Json (JHdd -Temp 62)
Verifier 'T4d  HDD 62 °C → Échec' ($e.Statut -eq 'Echec')

# --- T5 : santé globale et heures
$e = Get-EvaluationSmart -Json (JHdd -Passe $false)
Verifier 'T5a  auto-diagnostic échoué → Échec' ($e.Statut -eq 'Echec')
$e = Get-EvaluationSmart -Json (JHdd -Heures 16000)
Verifier 'T5b  16 000 h → Surveiller (usure élevée)' ($e.Statut -eq 'Surveiller')
$e = Get-EvaluationSmart -Json (JNvme -Passe $false -Usure 95)
Verifier 'T5c  cumul NVMe : échec + alertes' ($e.Statut -eq 'Echec' -and $e.Alertes.Count -ge 2)

# --- T6 : invocation du binaire (faux smartctl)
$dossier = Join-Path ([System.IO.Path]::GetTempPath()) ("test_smart_" + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $dossier -Force | Out-Null
$fauxBin = Join-Path $dossier 'fake_smartctl'
@'
#!/bin/sh
if [ "$1" = "--scan" ]; then
  printf '{"devices":[{"name":"/dev/sda","type":"sat"},{"name":"/dev/nvme0","type":"nvme"}]}'
  exit 0
fi
dev="$3"
if [ "$dev" = "/dev/sda" ]; then
  printf '{"device":{"type":"sat","name":"/dev/sda"},"model_name":"HGST HTS541010A9E680","serial_number":"JA1000XYZ98765","smart_status":{"passed":true},"temperature":{"current":38},"power_on_time":{"hours":8921},"power_cycle_count":3051,"ata_smart_attributes":{"table":[{"id":5,"name":"Reallocated_Sector_Ct","value":100,"worst":100,"thresh":5,"raw":{"value":0}}]}}'
else
  printf '{"device":{"type":"nvme","name":"/dev/nvme0"},"model_name":"SK hynix BC511 NVMe 512GB","serial_number":"NJ12N3456789","smart_status":{"passed":true},"temperature":{"current":60},"power_on_time":{"hours":4123},"power_cycle_count":2109,"nvme_smart_health_information_log":{"percentage_used":12,"available_spare":100}}'
fi
'@ | Set-Content -LiteralPath $fauxBin -Encoding UTF8
chmod +x $fauxBin
$fauxLent = Join-Path $dossier 'fake_smartctl_lent'
@'
#!/bin/sh
sleep 5
'@ | Set-Content -LiteralPath $fauxLent -Encoding UTF8
chmod +x $fauxLent
$fauxFou = Join-Path $dossier 'fake_smartctl_fou'
@'
#!/bin/sh
printf 'ceci n est pas du json {ouvert'
'@ | Set-Content -LiteralPath $fauxFou -Encoding UTF8
chmod +x $fauxFou

$json = Invoke-SmartctlJson -CheminSmartctl $fauxBin -ArgumentsSmartctl @('--scan', '-j') -DelaiSec 10
Verifier 'T6a  faux smartctl : scan JSON parsé (2 périphériques)' ($json -and @($json.devices).Count -eq 2)
$json = Invoke-SmartctlJson -CheminSmartctl $fauxBin -ArgumentsSmartctl @('-a', '-j', '/dev/sda') -DelaiSec 10
Verifier 'T6b  faux smartctl : détail disque parsé' ($json -and $json.model_name -eq 'HGST HTS541010A9E680')
$json = Invoke-SmartctlJson -CheminSmartctl $fauxLent -ArgumentsSmartctl @('-a', '-j', '/dev/sda') -DelaiSec 1
Verifier 'T6c  délai dépassé (1 s vs 5 s) → $null, pas de blocage' ($null -eq $json)
$json = Invoke-SmartctlJson -CheminSmartctl $fauxFou -ArgumentsSmartctl @('-a', '-j', '/dev/sda') -DelaiSec 5
Verifier 'T6d  sortie illisible → $null, erreur journalisée' ($null -eq $json)

# --- T7 : synthèse complète (détection auto du faux smartctl)
$script:SmartctlCheminTest = $fauxBin
$syn = Get-SmartSynthese
Verifier 'T7a  synthèse : smartctl détecté, 2 disques' ($syn.Disponible -and @($syn.Disques).Count -eq 2)
$sda = $syn.Disques | Where-Object { $_.Peripherique -eq '/dev/sda' }
$nvme = $syn.Disques | Where-Object { $_.Peripherique -eq '/dev/nvme0' }
Verifier 'T7b  disque SATA : Réussi, modèle lu' ($sda.Statut -eq 'Reussi' -and $sda.Modele -like 'HGST*')
Verifier 'T7c  NVMe : Surveiller (60 °C)' ($nvme.Statut -eq 'Surveiller') $nvme.Statut
Verifier 'T7d  attributs bruts présents pour le SATA' ($sda.Bruts -match 'Reallocated_Sector_Ct')

# --- T8 : masquage des numéros de série
$serieMasquee = Expand-Texte $sda.Serie
Verifier 'T8  numéro de série masqué dans la synthèse' ($sda.Serie -match '^\{SERIE:' -and $serieMasquee -notmatch 'JA1000')

# --- T9 : smartctl absent → synthèse non disponible (pas d'erreur)
$script:SmartctlCheminTest = $null
$script:CheminScript = Join-Path $dossier 'inexistant.ps1'
$syn2 = Get-SmartSynthese
Verifier 'T9  smartctl absent → Disponible = false, aucun plantage' (-not $syn2.Disponible)

# --- nettoyage
$script:SmartctlCheminTest = $null
Remove-Item -LiteralPath $dossier -Recurse -Force -ErrorAction SilentlyContinue
Write-Host ''
Write-Host "=== SMART : $pass PASS / $fail FAIL ==="
if ($fail -gt 0) { exit 1 }
exit 0

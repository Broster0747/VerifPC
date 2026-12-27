@echo off
rem ============================================================
rem  AchatPC - Lanceur (aucune installation, aucun droit admin)
rem  Usage : double-cliquer sur ce fichier.
rem ============================================================
setlocal
title AchatPC - Verification d'un PC avant achat
cd /d "%~dp0"

echo.
echo   ============================================================
echo     AchatPC - Verification de l'etat general du PC
echo     La fenetre de controle va s'ouvrir. Merci de patienter.
echo   ============================================================
echo.

where powershell >nul 2>nul
if errorlevel 1 (
  echo   [ERREUR] Windows PowerShell est introuvable sur ce PC.
  echo   AchatPC a besoin de Windows PowerShell 5.1, inclus d'origine
  echo   dans Windows 10 et Windows 11.
  echo.
  pause
  exit /b 1
)

rem Le programme a ete renomme VerifPC.ps1 -> AchatPC.ps1 (version 2.0.0) :
rem on garde la compatibilite avec les anciens dossiers mal melanges.
set "SCRIPT=%~dp0AchatPC.ps1"
if not exist "%SCRIPT%" set "SCRIPT=%~dp0VerifPC.ps1"
if not exist "%SCRIPT%" (
  echo   [ERREUR] AchatPC.ps1 est introuvable a cote de ce lanceur.
  echo   Re-telechargez le dossier complet depuis le depot et extrayez-le
  echo   entierement dans un dossier vide.
  echo.
  pause
  exit /b 1
)
powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File "%SCRIPT%"
set CODE=%ERRORLEVEL%

if not "%CODE%"=="0" (
  echo.
  echo   [ERREUR] AchatPC s'est arrete avec le code %CODE%.
  echo   Le detail de l'erreur figure ci-dessus.
  echo   Un fichier "Journal_erreur_..." a peut-etre ete cree a cote
  echo   de ce lanceur : il peut etre transmis a une personne aide.
  echo.
  pause
)

endlocal & exit /b %CODE%

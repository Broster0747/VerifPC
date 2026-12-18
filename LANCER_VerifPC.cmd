@echo off
rem ============================================================
rem  VerifPC - Lanceur (aucune installation, aucun droit admin)
rem  Usage : double-cliquer sur ce fichier.
rem ============================================================
setlocal
title VerifPC - Verification d'un PC avant achat
cd /d "%~dp0"

echo.
echo   ============================================================
echo     VerifPC - Verification de l'etat general du PC
echo     La fenetre de controle va s'ouvrir. Merci de patienter.
echo   ============================================================
echo.

where powershell >nul 2>nul
if errorlevel 1 (
  echo   [ERREUR] Windows PowerShell est introuvable sur ce PC.
  echo   VerifPC a besoin de Windows PowerShell 5.1, inclus d'origine
  echo   dans Windows 10 et Windows 11.
  echo.
  pause
  exit /b 1
)

powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File "%~dp0VerifPC.ps1"
set CODE=%ERRORLEVEL%

if not "%CODE%"=="0" (
  echo.
  echo   [ERREUR] VerifPC s'est arrete avec le code %CODE%.
  echo   Le detail de l'erreur figure ci-dessus.
  echo   Un fichier "Journal_erreur_..." a peut-etre ete cree a cote
  echo   de ce lanceur : il peut etre transmis a une personne aide.
  echo.
  pause
)

endlocal & exit /b %CODE%

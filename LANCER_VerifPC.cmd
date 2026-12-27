@echo off
rem ============================================================
rem  Compatibilite : VerifPC s'appelle maintenant AchatPC.
rem  Ce fichier lance le nouveau programme pour eviter les
rem  erreurs si vous double-cliquez l'ancien lanceur.
rem ============================================================
setlocal
title AchatPC (anciennement VerifPC)
cd /d "%~dp0"
echo.
echo   VerifPC s'appelle maintenant AchatPC : lancement du
echo   nouveau programme. Pensez a utiliser LANCER_AchatPC.cmd
echo   a l'avenir, et supprimez les anciens fichiers VerifPC*.
echo.
if exist "%~dp0AchatPC.ps1" (
  powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File "%~dp0AchatPC.ps1"
) else (
  echo   [ERREUR] AchatPC.ps1 est introuvable dans ce dossier.
  echo   Re-telechargez le dossier complet depuis le depot et
  echo   extrayez-le entierement dans un dossier vide.
  echo.
)
pause
endlocal

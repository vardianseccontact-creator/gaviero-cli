@echo off
rem VardianSec - permite escribir "vardiansec <orden>" en CMD (lo copia el instalador junto a vardiansec.ps1)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0vardiansec.ps1" %*
exit /b %ERRORLEVEL%

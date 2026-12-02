@echo off
rem VardianSec - Instalar el comando vardiansec. Abre CMD como administrador, entra en esta carpeta y escribe: instalar
rem Acepta las mismas opciones que instalar.ps1, por ejemplo:  instalar -Hora 13:00
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0instalar.ps1" %*
exit /b %ERRORLEVEL%

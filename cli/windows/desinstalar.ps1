<#
VardianSec - Quita el comando «vardiansec» de este equipo Windows

Uso (en CMD como administrador):  vardiansec desinstalar [-Si] [-ConservarConfig]
-Si: sin preguntar.  -ConservarConfig: deja C:\ProgramData\VardianSec (la clave y el registro).
Los programas que este equipo ya subió siguen en vuestra lista: se quitan desde el panel.
#>
[CmdletBinding()]
param([switch]$Si, [switch]$ConservarConfig)
$ErrorActionPreference = 'Stop'
$TAREA = 'VardianSec CLI inventario'
$DEST = Join-Path $env:ProgramFiles 'VardianSec'
$DATOS = Join-Path $env:ProgramData 'VardianSec'
$yo = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
if (-not $yo.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { Write-Host 'Hay que lanzarlo como administrador.'; exit 2 }
if (-not $Si) {
  $r = Read-Host ('¿Quitar vardiansec de este equipo' + $(if ($ConservarConfig) { ' (conservando la configuración)' } else { ', con su configuración y su clave' }) + '? (s/n)')
  if ($r -notmatch '^(s|si|sí)$') { Write-Host 'No se ha quitado nada.'; exit 0 }
}
if (Get-ScheduledTask -TaskName $TAREA -ErrorAction SilentlyContinue) { Unregister-ScheduledTask -TaskName $TAREA -Confirm:$false }
$path = [Environment]::GetEnvironmentVariable('Path', 'Machine')
$nuevo = (($path -split ';') | Where-Object { $_ -and $_ -ne $DEST }) -join ';'
if ($nuevo -ne $path) { [Environment]::SetEnvironmentVariable('Path', $nuevo, 'Machine') }
if (Test-Path -LiteralPath $DEST) { Remove-Item -LiteralPath $DEST -Recurse -Force -ErrorAction SilentlyContinue }
if (-not $ConservarConfig -and (Test-Path -LiteralPath $DATOS)) { Remove-Item -LiteralPath $DATOS -Recurse -Force }
Write-Host 'Quitado. Los programas que este equipo subió siguen en vuestra lista; si ya no los queréis, quitadlos desde el panel.'

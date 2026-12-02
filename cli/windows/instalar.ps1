<#
VardianSec - Instala el comando «vardiansec» en este equipo Windows y programa el envío diario del inventario.

Uso (en CMD abierto como administrador, dentro de esta carpeta):
  instalar
  instalar -Hora 13:00
  instalar -Hora 09:00 -Url https://api-xxxx.vardiansec.com -ClaveArchivo clave.txt      (sin preguntas, p. ej. con GPO o Intune)

-Hora: principio de la franja de 2 horas en la que se envía cada día (por defecto 09:00).
-Url, -ClaveArchivo, -Equipo, -Proxy y -Ca se pasan a «vardiansec configurar». Borrad clave.txt al terminar.
Volver a lanzarlo actualiza el programa y conserva la configuración.

Deja:  C:\Program Files\VardianSec (programa, y el comando vardiansec en el PATH)
       C:\ProgramData\VardianSec (configuración con la clave y registro; solo SYSTEM y administradores)
       la tarea programada «VardianSec CLI inventario», que corre como SYSTEM aunque nadie haya iniciado sesión
#>
[CmdletBinding()]
param(
  [ValidatePattern('^([01][0-9]|2[0-3]):[0-5][0-9]$')][string]$Hora = '09:00',
  [string]$Url = '', [string]$ClaveArchivo = '', [string]$Equipo = '', [string]$Proxy = '', [string]$Ca = ''
)
$ErrorActionPreference = 'Stop'
$TAREA = 'VardianSec CLI inventario'
$DEST = Join-Path $env:ProgramFiles 'VardianSec'
$DATOS = Join-Path $env:ProgramData 'VardianSec'

$yo = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
if (-not $yo.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
  Write-Host 'Hay que instalarlo como administrador: abre CMD con «Ejecutar como administrador», entra en esta carpeta y escribe: instalar'
  exit 2
}
if (-not (Get-Command curl.exe -CommandType Application -ErrorAction SilentlyContinue)) { Write-Host 'Falta curl.exe (viene con Windows 10 1803 y posteriores).'; exit 2 }

# En el paquete, todo va al lado; en la carpeta del proyecto, el inventario está en ..\..\kit_inventario
$inv = Join-Path $PSScriptRoot 'inventario_windows.ps1'
if (-not (Test-Path -LiteralPath $inv)) { $inv = Join-Path $PSScriptRoot '..\..\kit_inventario\inventario_windows.ps1' }
if (-not (Test-Path -LiteralPath $inv)) { Write-Host 'No encuentro inventario_windows.ps1 (ni aquí ni en kit_inventario).'; exit 2 }
foreach ($f in 'vardiansec.ps1', 'vardiansec.cmd', 'desinstalar.ps1') {
  if (-not (Test-Path -LiteralPath (Join-Path $PSScriptRoot $f))) { Write-Host "Falta $f en $PSScriptRoot"; exit 2 }
}

Write-Host "Instalando en $DEST …"
New-Item -ItemType Directory -Path $DEST -Force | Out-Null
foreach ($f in 'vardiansec.ps1', 'vardiansec.cmd', 'desinstalar.ps1', 'LEEME.html') {
  $o = Join-Path $PSScriptRoot $f; if (Test-Path -LiteralPath $o) { Copy-Item -LiteralPath $o -Destination $DEST -Force }
}
Copy-Item -LiteralPath $inv -Destination (Join-Path $DEST 'inventario_windows.ps1') -Force
# Los ficheros descargados de internet llevan la «marca de la web»; se quita para que la tarea no pida confirmación
Get-ChildItem -LiteralPath $DEST -File | Unblock-File -ErrorAction SilentlyContinue

# El comando «vardiansec» en el PATH de todo el equipo
$path = [Environment]::GetEnvironmentVariable('Path', 'Machine')
if (($path -split ';') -notcontains $DEST) { [Environment]::SetEnvironmentVariable('Path', ($path.TrimEnd(';') + ';' + $DEST), 'Machine') }

# Carpeta de datos: solo SYSTEM y Administradores (por SID, así vale en Windows en cualquier idioma)
New-Item -ItemType Directory -Path $DATOS -Force | Out-Null
$acl = New-Object System.Security.AccessControl.DirectorySecurity
$acl.SetAccessRuleProtection($true, $false)
foreach ($sid in 'S-1-5-18', 'S-1-5-32-544') {
  $id = New-Object System.Security.Principal.SecurityIdentifier($sid)
  $acl.AddAccessRule((New-Object System.Security.AccessControl.FileSystemAccessRule($id, 'FullControl', 'ContainerInherit,ObjectInherit', 'None', 'Allow')))
}
$acl.SetOwner((New-Object System.Security.Principal.SecurityIdentifier('S-1-5-32-544')))
Set-Acl -LiteralPath $DATOS -AclObject $acl
Get-ChildItem -LiteralPath $DATOS -Recurse -Force -ErrorAction SilentlyContinue | ForEach-Object {
  $a = Get-Acl -LiteralPath $_.FullName; $a.SetAccessRuleProtection($false, $false); Set-Acl -LiteralPath $_.FullName -AclObject $a
}

# Configuración (antes de crear la tarea)
$vs = Join-Path $DEST 'vardiansec.ps1'
if ($Url -or $ClaveArchivo) {
  $args2 = @('configurar')
  foreach ($par in @(@('-Url', $Url), @('-ClaveArchivo', $ClaveArchivo), @('-Equipo', $Equipo), @('-Proxy', $Proxy), @('-Ca', $Ca))) {
    if ($par[1]) { $args2 += $par[0]; $args2 += $par[1] }
  }
  & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $vs @args2
  if ($LASTEXITCODE -ne 0) { exit 1 }
} elseif (Test-Path -LiteralPath (Join-Path $DATOS 'config')) {
  Write-Host "Se conserva la configuración de $DATOS\config."
} else {
  Write-Host ''
  & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $vs configurar
  if ($LASTEXITCODE -ne 0) { exit 1 }
}

# Tarea diaria como SYSTEM: a una hora fija al azar dentro de la franja (la misma cada día para este equipo) y al arrancar.
# «-SiToca» hace que no se repita si ya hubo un envío bueno en las últimas 20 horas.
$h, $m = $Hora.Split(':'); $azar = Get-Random -Minimum 0 -Maximum 120
$cuando = (Get-Date).Date.AddHours([int]$h).AddMinutes([int]$m + $azar)
$accion = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument ('-NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File "{0}" enviar -Programado -SiToca' -f $vs) -WorkingDirectory $DEST
$diaria = New-ScheduledTaskTrigger -Daily -At $cuando
$arranque = New-ScheduledTaskTrigger -AtStartup; $arranque.Delay = 'PT5M'
$quien = New-ScheduledTaskPrincipal -UserId 'S-1-5-18' -LogonType ServiceAccount -RunLevel Highest
$ajustes = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Minutes 30) -MultipleInstances IgnoreNew
Register-ScheduledTask -TaskName $TAREA -Action $accion -Trigger @($diaria, $arranque) -Principal $quien -Settings $ajustes -Description 'Envía cada día el inventario de software de este equipo a VardianSec (comando vardiansec).' -Force | Out-Null
Write-Host ("Tarea diaria «{0}»: cada día a las {1} y al arrancar, como SYSTEM." -f $TAREA, $cuando.ToString('HH:mm'))

# Si este equipo usaba la sincronización del kit (automatico\programar_windows.ps1), habría dos envíos al día
if (Get-ScheduledTask -TaskName 'VardianSec inventario' -ErrorAction SilentlyContinue) {
  Write-Host 'Aviso: este equipo tiene también la tarea «VardianSec inventario» del kit. Ya no hace falta: quítala con  programar_windows.ps1 -Quitar'
}
Write-Host ''
Write-Host 'Instalado. Abre una ventana nueva de CMD (como administrador) y comprueba que funciona con:  vardiansec enviar   y luego   vardiansec estado'

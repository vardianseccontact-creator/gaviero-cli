<#
VardianSec - Inventario de software de un equipo Windows

Genera un CSV (software,version,fabricante,origen,purl) con:
  - Windows (edición, versión y compilación);
  - los programas instalados para todo el equipo (64 y 32 bits) y, si quieres, los del usuario actual.
La columna purl lleva el fabricante («pkg:generic/Mozilla%20Corporation/…») o, si el módulo Microsoft.WinGet.Client está
instalado, el identificador fijo de winget («pkg:winget/Mozilla.Firefox@…»). Con ellos se identifica mejor cada programa.

No envía nada. Revisa el fichero y, cuando estés conforme, súbelo con subir_inventario.ps1.

Uso (en PowerShell, desde la carpeta del kit):
  powershell -ExecutionPolicy Bypass -File .\inventario_windows.ps1
  powershell -ExecutionPolicy Bypass -File .\inventario_windows.ps1 -Salida inventario_puesto3.csv -SinUsuario

-TodosLosUsuarios (19-11-2026, para el comando vardiansec, que corre como SYSTEM): en vez del usuario actual, lee los
programas instalados solo para cada usuario del equipo. De los que tienen la sesión abierta se leen en el momento; de los
demás se usa lo que se vio la última vez (se guarda en -CarpetaUsuarios), para que su software no desaparezca de la lista
solo porque ese día no entraron. Nunca se cargan perfiles de usuario cerrados.

No necesita permisos de administrador. Funciona con Windows PowerShell 5.1 y con PowerShell 7.
#>
[CmdletBinding()]
param(
  [string]$Salida = ("inventario_{0}.csv" -f $env:COMPUTERNAME),
  [switch]$SinUsuario,
  [switch]$TodosLosUsuarios,
  [string]$CarpetaUsuarios = ''
)
$ErrorActionPreference = 'Stop'

function Limpio([object]$t) {
  if ($null -eq $t) { return '' }
  return (([string]$t) -replace '[\r\n\t]', ' ').Trim()
}

function Purl([string]$nombre, [string]$version, [string]$fabricante, [string]$idWinget) {
  $v = [uri]::EscapeDataString($version)
  if ($idWinget) { return ('pkg:winget/{0}@{1}' -f [uri]::EscapeDataString($idWinget), $v) }
  if ($fabricante) { return ('pkg:generic/{0}/{1}@{2}' -f [uri]::EscapeDataString($fabricante), [uri]::EscapeDataString($nombre), $v) }
  return ''
}

# Identificadores de winget (solo si el módulo Microsoft.WinGet.Client está instalado; si no, se usa el fabricante del registro)
$idsWinget = @{}
if (Get-Command Get-WinGetPackage -ErrorAction SilentlyContinue) {
  try {
    foreach ($w in @(Get-WinGetPackage -ErrorAction Stop)) {
      if ($w.Id -and $w.Name -and $w.Source -eq 'winget') { $idsWinget[([string]$w.Name).ToLowerInvariant()] = [string]$w.Id }
    }
  } catch { }
}

$filas = New-Object System.Collections.Generic.List[object]

# --- Windows ---
$cv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
# Mismo nombre y versión que usa Microsoft en sus avisos: «Windows 11 Version 23H2» y «10.0.22631.4317»
$build = Limpio $cv.CurrentBuildNumber
$producto = Limpio $cv.ProductName
$familia = $(if ($producto -match 'Server') { $producto -replace ' (Standard|Datacenter|Essentials).*$', '' } elseif ([int]$build -ge 22000) { 'Windows 11' } else { 'Windows 10' })   # Windows 11 sigue diciendo «Windows 10» en el registro
$rama = Limpio $cv.DisplayVersion
if (-not $rama) { $rama = Limpio $cv.ReleaseId }
$nombre = $(if ($rama -and $familia -notmatch 'Server') { "$familia Version $rama" } else { $familia })
$filas.Add([pscustomobject]@{ software = $nombre; version = ('10.0.{0}.{1}' -f $build, (Limpio $cv.UBR)); fabricante = 'Microsoft'; origen = 'sistema'; purl = '' })

# --- Programas instalados ---
$claves = @(
  @{ Ruta = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'; Origen = 'equipo (64 bits)' },
  @{ Ruta = 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'; Origen = 'equipo (32 bits)' }
)
if (-not $SinUsuario -and -not $TodosLosUsuarios) { $claves += @{ Ruta = 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'; Origen = 'usuario' } }

foreach ($c in $claves) {
  $items = @(Get-ItemProperty -Path $c.Ruta -ErrorAction SilentlyContinue)
  foreach ($p in $items) {
    $n = Limpio $p.DisplayName
    if (-not $n) { continue }
    if ($p.SystemComponent -eq 1) { continue }                    # piezas internas que Windows no enseña
    if ($p.ParentKeyName -or $p.ReleaseType) { continue }          # parches y actualizaciones de otro programa
    if ($n -match '^(Security )?Update for |\(KB\d{6,}\)') { continue }
    $ver = Limpio $p.DisplayVersion; $fab = Limpio $p.Publisher
    $filas.Add([pscustomobject]@{ software = $n; version = $ver; fabricante = $fab; origen = $c.Origen; purl = (Purl $n $ver $fab $idsWinget[$n.ToLowerInvariant()]) })
  }
}

# --- Programas de cada usuario (-TodosLosUsuarios) ---
# Perfiles de personas (S-1-5-21-…) de ProfileList. Si su registro está cargado (sesión abierta), se lee y se guarda en
# <CarpetaUsuarios>\<SID>.csv; si no, se usa ese fichero de la última vez. No se carga ningún perfil cerrado.
if ($TodosLosUsuarios -and -not $SinUsuario) {
  if ($CarpetaUsuarios -and -not (Test-Path -LiteralPath $CarpetaUsuarios)) { New-Item -ItemType Directory -Path $CarpetaUsuarios -Force | Out-Null }
  $perfiles = @(Get-ChildItem 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList' -ErrorAction SilentlyContinue |
    Where-Object { $_.PSChildName -match '^S-1-5-21-[\d-]+$' })
  foreach ($pf in $perfiles) {
    $sid = $pf.PSChildName
    $quien = Split-Path -Leaf ([string](Get-ItemProperty -LiteralPath $pf.PSPath -ErrorAction SilentlyContinue).ProfileImagePath)
    if (-not $quien) { $quien = $sid }
    $origenU = "usuario ($quien)"
    $raiz = "Registry::HKEY_USERS\$sid"
    $cache = $(if ($CarpetaUsuarios) { Join-Path $CarpetaUsuarios "$sid.csv" } else { '' })
    if (Test-Path -LiteralPath $raiz) {
      $deEste = New-Object System.Collections.Generic.List[object]
      foreach ($p in @(Get-ItemProperty -Path "$raiz\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*" -ErrorAction SilentlyContinue)) {
        $n = Limpio $p.DisplayName
        if (-not $n) { continue }
        if ($p.SystemComponent -eq 1) { continue }
        if ($p.ParentKeyName -or $p.ReleaseType) { continue }
        if ($n -match '^(Security )?Update for |\(KB\d{6,}\)') { continue }
        $ver = Limpio $p.DisplayVersion; $fab = Limpio $p.Publisher
        $deEste.Add([pscustomobject]@{ software = $n; version = $ver; fabricante = $fab; origen = $origenU; purl = (Purl $n $ver $fab $idsWinget[$n.ToLowerInvariant()]) })
      }
      foreach ($f in $deEste) { $filas.Add($f) }
      if ($cache) { try { $deEste | Export-Csv -LiteralPath $cache -NoTypeInformation -Encoding UTF8 } catch { } }
    } elseif ($cache -and (Test-Path -LiteralPath $cache)) {
      foreach ($f in @(Import-Csv -LiteralPath $cache)) { $filas.Add([pscustomobject]@{ software = $f.software; version = $f.version; fabricante = $f.fabricante; origen = $origenU; purl = $f.purl }) }
    }
  }
}

# Sin repetidos (el mismo programa y versión en 32 y 64 bits cuenta una vez)
$vistos = @{}
$unicos = foreach ($f in ($filas | Sort-Object software, version)) {
  $k = ('{0}|{1}' -f $f.software, $f.version).ToLowerInvariant()
  if ($vistos.ContainsKey($k)) { continue }
  $vistos[$k] = $true
  $f
}

$ruta = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Salida)
$csv = $unicos | ConvertTo-Csv -NoTypeInformation
if ($csv.Count -gt 0) { $csv[0] = 'software,version,fabricante,origen,purl' }   # cabecera sin comillas, la misma en todas las versiones
[System.IO.File]::WriteAllLines($ruta, [string[]]$csv, (New-Object System.Text.UTF8Encoding($false)))

$total = @($unicos).Count
$sinVersion = @($unicos | Where-Object { -not $_.version }).Count
Write-Host ("Hecho: {0} programas en {1}" -f $total, $ruta)
if ($sinVersion) { Write-Host ("Atención: {0} no tienen versión. Pon la versión a mano o borra esas filas." -f $sinVersion) }
Write-Host ("Revísalo (puedes borrar filas o corregir nombres y versiones) y súbelo con: powershell -ExecutionPolicy Bypass -File .\subir_inventario.ps1 {0}" -f $Salida)

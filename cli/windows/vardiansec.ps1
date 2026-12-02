<#
VardianSec - Comando «vardiansec» para Windows (fase 1 del CLI instalable)

Saca el inventario de software de este equipo con inventario_windows.ps1 del kit (Windows, programas de todo el equipo y,
con -TodosLosUsuarios, los instalados solo para cada usuario) y lo manda a la API de VardianSec como «la parte de este
equipo» de vuestra lista:  POST <API>/v1/inventory?mode=sync&source=<equipo>

Uso (en CMD o PowerShell abiertos como administrador):
  vardiansec configurar     pide la dirección de la API, la clave y el nombre del equipo
  vardiansec ver [f.csv]    muestra el inventario sin enviar nada (con un fichero, lo guarda ahí)
  vardiansec enviar         lo manda ahora (lo hace solo cada día la tarea que deja el instalador)
  vardiansec estado         configuración, próxima ejecución y últimos envíos
  vardiansec desinstalar    lo quita todo de este equipo
  vardiansec version

Opciones de «enviar»: -Forzar (sube aunque haya menos de la mitad de programas que la vez anterior).
Opciones de «configurar», para instalar en muchos equipos sin preguntas:
  -Url https://vuestra-api.example  -ClaveArchivo clave.txt (o -ClaveStdin)  -Equipo <nombre>  -Proxy <url>  -Ca <fichero.pem>

19-11-2026. Funciona con Windows PowerShell 5.1 y PowerShell 7. Usa curl.exe (viene con Windows 10 1803 y posteriores).
#>
[CmdletBinding()]
param(
  [Parameter(Position = 0)][string]$Orden = 'ayuda',
  [Parameter(Position = 1)][string]$Fichero = '',
  [string]$Url = '', [string]$Equipo = '', [string]$Proxy = '', [string]$Ca = '', [string]$ClaveArchivo = '',
  [switch]$ClaveStdin, [switch]$Forzar, [switch]$Programado, [switch]$SiToca, [switch]$Si, [switch]$ConservarConfig
)
$ErrorActionPreference = 'Stop'
$VERSION = '1.2.1'
$TAREA = 'VardianSec CLI inventario'

# Rutas. Las variables VARDIANSEC_* solo sirven para las pruebas; instalado, no hace falta tocarlas.
$LIB = $(if ($env:VARDIANSEC_LIB) { $env:VARDIANSEC_LIB } else { $PSScriptRoot })
$DATOS = $(if ($env:VARDIANSEC_DATOS) { $env:VARDIANSEC_DATOS } else { Join-Path $env:ProgramData 'VardianSec' })
$CONF = Join-Path $DATOS 'config'
$ESTADO = Join-Path $DATOS 'estado'
$LOG = Join-Path $ESTADO 'vardiansec.log'
$ESPERA = $(if ($env:VARDIANSEC_ESPERA) { [int]$env:VARDIANSEC_ESPERA } else { 30 })   # 30 s, 2 min, 8 min

function Di([string]$t) { if (-not $Programado) { Write-Host $t } }
function Log([string]$t) {
  try { if (-not (Test-Path -LiteralPath $ESTADO)) { New-Item -ItemType Directory -Path $ESTADO -Force | Out-Null }
        Add-Content -LiteralPath $LOG -Value ('{0} {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $t) -Encoding UTF8 } catch { }
}
function Fallo([string]$t, [int]$codigo = 1) { Log "ERROR: $t"; [Console]::Error.WriteLine("Error: $t"); exit $codigo }

# Lee una clave del fichero de configuración (CLAVE=valor), sin ejecutar nada
function Leer([string]$k) {
  if (-not (Test-Path -LiteralPath $CONF)) { return '' }
  try { $l = @(Get-Content -LiteralPath $CONF -Encoding UTF8 | Where-Object { $_ -like "$k=*" }) } catch { return '' }
  if ($l.Count -eq 0) { return '' }
  return $l[-1].Substring($k.Length + 1).Trim()
}
function NombreEquipo {
  $e = ($env:COMPUTERNAME -replace '[^A-Za-z0-9._-]', '-') -replace '^[^A-Za-z0-9]+', '' -replace '-+$', ''
  if ($e.Length -gt 64) { $e = $e.Substring(0, 64) }
  if (-not $e) { $e = 'windows' }
  return $e
}
function UrlValida([string]$u) { return ($u -match '^https://[A-Za-z0-9.:/_-]+$') }
function ClaveValida([string]$c) { return ($c -match '^[A-Za-z0-9._~+/=-]{16,256}$') }
function EquipoValido([string]$e) { return ($e -match '^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$') }
function RutaCurl {   # no llamarla «Curl»: en Windows PowerShell 5.1 curl es un alias de Invoke-WebRequest y gana a la función
  $c = Get-Command curl.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
  if (-not $c) { Fallo 'falta curl.exe (viene con Windows 10 1803 y posteriores).' 2 }
  return $c.Source
}

# ------------------------------------------------------------------------------------------------------------ configurar
function Configurar {
  if (-not (Test-Path -LiteralPath $DATOS)) {
    try { New-Item -ItemType Directory -Path $DATOS -Force | Out-Null } catch { Fallo "no puedo crear $DATOS. Abre CMD como administrador." 2 }
  }
  $antUrl = Leer 'URL'; $antEq = Leer 'EQUIPO'; $antClave = Leer 'CLAVE'
  $u = $Url
  if (($ClaveStdin -or $ClaveArchivo) -and -not $u) { Fallo 'con -ClaveArchivo o -ClaveStdin hay que dar también -Url' 2 }
  if (-not $u) { $u = Read-Host ('Dirección de vuestra API' + $(if ($antUrl) { " [$antUrl]" } else { '' })); if (-not $u) { $u = $antUrl } }
  $u = ($u -replace '\s', '').TrimEnd('/')
  if (-not (UrlValida $u)) { Fallo 'la dirección tiene que empezar por https:// (por ejemplo https://vuestra-api.example)' 2 }

  if ($ClaveArchivo) {
    if (-not (Test-Path -LiteralPath $ClaveArchivo)) { Fallo "no encuentro $ClaveArchivo" 2 }
    $c = @(Get-Content -LiteralPath $ClaveArchivo -TotalCount 1)[0]
  } elseif ($ClaveStdin) {
    $c = [Console]::In.ReadLine()
  } else {
    $seg = Read-Host -AsSecureString ('Clave de la API (no se ve al escribir)' + $(if ($antClave) { ' [Intro = dejar la actual]' } else { '' }))
    $ptr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($seg)
    try { $c = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($ptr) } finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr) }
    if (-not $c) { $c = $antClave }
  }
  $c = ([string]$c -replace '\s', '')
  if ($c -match '^(?i)x-api-key:') { $c = $c.Substring($c.IndexOf(':') + 1) }
  if (-not (ClaveValida $c)) { Fallo 'la clave no parece válida (de 16 a 256 letras, números o ._~+/=-)' 2 }

  $e = $Equipo
  if (-not $e -and -not $ClaveStdin -and -not $ClaveArchivo) {
    $def = $(if ($antEq) { $antEq } else { NombreEquipo })
    $e = Read-Host "Nombre de este equipo en vuestra lista [$def]"; if (-not $e) { $e = $def }
  }
  if (-not $e) { $e = $(if ($antEq) { $antEq } else { NombreEquipo }) }
  if (-not (EquipoValido $e)) { Fallo 'el nombre del equipo solo puede llevar letras, números, puntos, guiones y _ (hasta 64)' 2 }
  if ($Ca -and -not (Test-Path -LiteralPath $Ca)) { Fallo "no encuentro el certificado $Ca" 2 }
  if ($Proxy -and $Proxy -notmatch '^(https?|socks5h?)://[^\s"]+$') { Fallo 'el proxy tiene que empezar por http://, https:// o socks5://' 2 }
  if ($Ca -match '["\r\n]') { Fallo 'la ruta del certificado lleva caracteres no permitidos' 2 }

  $lineas = @("# VardianSec - configuración del comando vardiansec ($(Get-Date -Format 'yyyy-MM-dd')). Solo la pueden leer SYSTEM y los administradores.",
              "URL=$u", "CLAVE=$c", "EQUIPO=$e")
  if ($Proxy) { $lineas += "PROXY=$Proxy" }
  if ($Ca) { $lineas += "CA=$Ca" }
  $tmp = "$CONF.nuevo"
  [System.IO.File]::WriteAllLines($tmp, [string[]]$lineas, (New-Object System.Text.UTF8Encoding($false)))
  Move-Item -LiteralPath $tmp -Destination $CONF -Force
  Log "Configurado: $u, equipo $e"
  Write-Host "Guardado en $CONF (solo lo pueden leer SYSTEM y los administradores)."
  Write-Host 'Pruébalo ahora con:  vardiansec enviar'
}

# ------------------------------------------------------------------------------------------------------------ inventario
function Inventario([string]$csv) {
  $inv = Join-Path $LIB 'inventario_windows.ps1'
  if (-not (Test-Path -LiteralPath $inv)) { Fallo "no encuentro $inv (¿está bien instalado?)" 2 }
  $cache = Join-Path $DATOS 'usuarios'
  try { & $inv -Salida $csv -TodosLosUsuarios -CarpetaUsuarios $cache *> $null } catch { Log "AVISO: el inventario dio un error: $($_.Exception.Message)" }
  if (-not (Test-Path -LiteralPath $csv)) { return 0 }
  return @(Import-Csv -LiteralPath $csv).Count
}

function Ver {
  $csv = [System.IO.Path]::GetTempFileName() + '.csv'
  try {
    $n = Inventario $csv
    Write-Host "Inventario de este equipo: $n programas (no se ha enviado nada)."
    if ($n -lt 1) { exit 1 }
    $filas = @(Import-Csv -LiteralPath $csv)
    $filas | Group-Object origen | Sort-Object Count -Descending | ForEach-Object { Write-Host ('  {0,6}  {1}' -f $_.Count, $_.Name) }
    if ($Fichero) { Copy-Item -LiteralPath $csv -Destination $Fichero -Force; Write-Host "Guardado en $Fichero" }
    else { Write-Host ''; Write-Host 'Primeras filas:'; Get-Content -LiteralPath $csv -TotalCount 11 | ForEach-Object { Write-Host $_ }; Write-Host '…  (para verlo entero: vardiansec ver inventario.csv)' }
  } finally { Remove-Item -LiteralPath $csv, ($csv -replace '\.csv$', '') -ErrorAction SilentlyContinue }
}

# ------------------------------------------------------------------------------------------------------------ enviar
# La clave va a curl por su entrada (-K -), nunca en la línea de órdenes, para que no se vea en la lista de procesos.
# Desde la 1.2.0, el sistema de este equipo va en la dirección: os=windows y os_version = compilación 10.0.x.y
function PlataformaQs {
  $v = ''
  try { $cv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'; $v = '10.0.{0}.{1}' -f $cv.CurrentBuildNumber, $cv.UBR } catch { }
  $v = $v -replace '[^A-Za-z0-9._-]', ''
  if ($v -notmatch '^10\.0\.\d+\.\d+$') { $v = '' }
  return ('&os=windows' + $(if ($v) { '&os_version=' + [uri]::EscapeDataString($v) } else { '' }))
}
function Llamar([string]$curl, [string]$csv, [string]$resp, [string]$err, [hashtable]$c) {
  $ruta = ('{0}/v1/inventory?mode=sync&source={1}' -f $c.URL, $c.EQUIPO) + (PlataformaQs)
  $a = @('-sS', '-K', '-', '-o', $resp, '-D', "$resp.cab", '--stderr', $err, '-w', '%{http_code}', '--max-time', '120', '--connect-timeout', '20',
         '--proto', '=https', '--tlsv1.2', '-H', 'content-type: text/csv', '-H', "user-agent: vardiansec-cli/$VERSION (windows)",
         '--data-binary', "@$csv")
  if ($c.PROXY) { $a += @('--proxy', $c.PROXY) }
  if ($c.CA) { $a += @('--cacert', $c.CA) }
  $a += $ruta
  # Con la consola en UTF-8, Windows PowerShell 5.1 (tanto «... | & $curl» como Process.Start) manda primero una marca BOM
  # por la entrada y curl lee «?header». Por eso se arranca curl con la codificación de entrada en UTF-8 sin BOM.
  $encAntes = $null
  try { $encAntes = [Console]::InputEncoding; [Console]::InputEncoding = New-Object System.Text.UTF8Encoding($false) } catch { }
  $psi = New-Object System.Diagnostics.ProcessStartInfo
  $psi.FileName = $curl
  $psi.Arguments = ($a | ForEach-Object { '"' + (($_ -replace '(\\*)"', '$1$1\"') -replace '(\\+)$', '$1$1') + '"' }) -join ' '
  $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
  $psi.RedirectStandardInput = $true; $psi.RedirectStandardOutput = $true
  try { $p = [System.Diagnostics.Process]::Start($psi) } finally { if ($encAntes) { try { [Console]::InputEncoding = $encAntes } catch { } } }
  $w =New-Object System.IO.StreamWriter($p.StandardInput.BaseStream, (New-Object System.Text.UTF8Encoding($false)))
  $w.Write(('header = "X-API-Key: {0}"' -f $c.CLAVE) + "`n"); $w.Close()
  $code = $p.StandardOutput.ReadToEnd(); $p.WaitForExit()
  if (-not $code) { $code = '000' }
  return ([string]$code).Trim()
}

function Enviar {
  if (-not (Test-Path -LiteralPath $CONF)) { Fallo "falta la configuración ($CONF). Ejecuta: vardiansec configurar (como administrador)" 2 }
  try { $null = Get-Content -LiteralPath $CONF -TotalCount 1 } catch { Fallo "no puedo leer $CONF. Abre CMD como administrador." 2 }
  $c = @{ URL = (Leer 'URL'); CLAVE = (Leer 'CLAVE'); EQUIPO = (Leer 'EQUIPO'); PROXY = (Leer 'PROXY'); CA = (Leer 'CA') }
  if (-not $c.EQUIPO) { $c.EQUIPO = NombreEquipo }
  if (-not (UrlValida $c.URL)) { Fallo "URL no válida en $CONF" 2 }
  if (-not (ClaveValida $c.CLAVE)) { Fallo "CLAVE no válida en $CONF" 2 }
  if (-not (EquipoValido $c.EQUIPO)) { Fallo "EQUIPO no válido en $CONF" 2 }
  if (-not (Test-Path -LiteralPath $ESTADO)) { New-Item -ItemType Directory -Path $ESTADO -Force | Out-Null }
  $curl = RutaCurl

  $okF = Join-Path $ESTADO 'ultimo_ok'; $totF = Join-Path $ESTADO 'ultimo_total'
  if ($SiToca -and (Test-Path -LiteralPath $okF)) {
    $t = 0; [long]::TryParse((Get-Content -LiteralPath $okF -Raw).Trim(), [ref]$t) | Out-Null
    if (([DateTimeOffset]::UtcNow.ToUnixTimeSeconds() - $t) -lt 72000) { exit 0 }
  }

  # Un solo envío a la vez (la tarea diaria y uno a mano)
  $mutex = New-Object System.Threading.Mutex($false, 'Global\VardianSecInventario')
  $tengo = $false
  try { $tengo = $mutex.WaitOne(0) } catch [System.Threading.AbandonedMutexException] { $tengo = $true }
  if (-not $tengo) { Di 'Ya hay un envío en marcha.'; Log 'AVISO: ya había un envío en marcha'; exit 0 }

  $base = [System.IO.Path]::GetTempFileName()
  $csv = "$base.csv"; $resp = "$base.resp"; $err = "$base.err"
  try {
    $total = Inventario $csv
    if ($total -lt 1) { Fallo 'el inventario ha salido vacío; no se sube nada' }
    $antes = 0
    if (Test-Path -LiteralPath $totF) { [int]::TryParse((Get-Content -LiteralPath $totF -Raw).Trim(), [ref]$antes) | Out-Null }
    if (-not $Forzar -and $antes -gt 0 -and ($total * 2) -lt $antes) {
      Fallo "$total programas frente a $antes la vez anterior; no se sube por si es un fallo. Si es correcto: vardiansec enviar -Forzar"
    }
    $tam = (Get-Item -LiteralPath $csv).Length
    if ($tam -gt 1000000) { Fallo "el inventario pasa de 1 MB ($tam bytes); la API no lo admite" }
    Di ('Enviando {0} programas de «{1}» a {2} …' -f $total, $c.EQUIPO, $c.URL)

    $intento = 1; $espera = $ESPERA
    while ($true) {
      Set-Content -LiteralPath $resp -Value '' -NoNewline; Set-Content -LiteralPath $err -Value '' -NoNewline; Set-Content -LiteralPath "$resp.cab" -Value '' -NoNewline
      $code = Llamar $curl $csv $resp $err $c
      if (@('409', '429', '500', '502', '503', '504', '000') -notcontains $code -or $intento -ge 4) { break }
      if ($code -eq '429') {
        # primero la cabecera Retry-After (en segundos); si no viene, retry_after del JSON
        $ra = 0
        try { $h = @(Get-Content -LiteralPath "$resp.cab" -ErrorAction Stop | Where-Object { $_ -match '^(?i)retry-after:\s*(\d+)\s*$' }); if ($h.Count) { $ra = [int]($h[-1] -replace '^(?i)retry-after:\s*', '').Trim() } } catch { }
        if (-not $ra) { try { $ra = [int](Get-Content -LiteralPath $resp -Raw | ConvertFrom-Json).retry_after } catch { } }
        if ($ra -gt $espera -and $ra -le 900) { $espera = $ra }
      }
      Log "AVISO: respuesta $code (intento $intento); reintento en $espera s"
      Di $(if ($code -eq '000') { "No hay conexión con la API; reintento en $espera s…" } else { "La API responde $code; reintento en $espera s…" })
      Start-Sleep -Seconds $espera; $intento++; $espera *= 4
    }

    $cuerpo = ''; try { $cuerpo = [string](Get-Content -LiteralPath $resp -Raw -Encoding UTF8) } catch { }
    $j = $null; try { $j = $cuerpo | ConvertFrom-Json } catch { }
    $msg = $(if ($j -and $j.message) { [string]$j.message } else { '' })
    $corto = ($cuerpo -replace '\s+', ' '); if ($corto.Length -gt 300) { $corto = $corto.Substring(0, 300) }
    switch ($code) {
      '200' {
        Set-Content -LiteralPath $totF -Value $total
        Set-Content -LiteralPath $okF -Value ([DateTimeOffset]::UtcNow.ToUnixTimeSeconds())
        Log ('OK equipo {0}: {1} programas. {2}' -f $c.EQUIPO, $total, $msg)
        Di "Hecho. $msg"
        exit 0
      }
      '000' { $d = ''; try { $d = ((Get-Content -LiteralPath $err -Raw) -replace '\s+', ' ').Trim() } catch { }
              Fallo ('no se pudo conectar con {0} ({1}). ¿Hay conexión con la API? Si solo responde dentro de vuestra VPN, comprobad que está encendida.' -f $c.URL, $d) }
      '401' { Fallo '401: la API no acepta esta dirección o esta clave. Revisad las dos con: vardiansec configurar' }
      '403' {
        $ec = $(if ($j -and $j.error) { [string]$j.error } else { '' })
        if ($ec -eq 'otro_equipo') { Fallo ('403: esta clave ya está en uso en otro equipo; pide una nueva desde tu cuenta.' + $(if ($msg) { " La API dice: $msg" } else { '' })) }
        elseif ($ec -eq 'limit_reached') { Fallo "403: vuestro plan no admite tantos programas. La API dice: $msg. Pedidnos subir el límite o quitad programas desde el panel" }
        elseif (@('', 'forbidden', 'unauthorized', 'invalid_key', 'invalid_api_key') -contains $ec) { Fallo '403: la API no acepta esta dirección o esta clave. Revisad las dos con: vardiansec configurar' }
        else { Fallo "403 ($ec): $msg" }
      }
      '413' { Fallo ('413: ' + $(if ($msg) { $msg } else { 'el inventario es demasiado grande para la API (más de 1 MB o de 10.000 programas)' })) }
      '422' { $ec = $(if ($j -and $j.error) { [string]$j.error } else { '' }); Fallo ('422' + $(if ($ec) { " ($ec)" } else { '' }) + ': ' + $(if ($msg) { $msg } else { 'la API no acepta el inventario' })) }
      default { Fallo "respuesta $code tras $intento intentos: $corto" }
    }
  } finally {
    Remove-Item -LiteralPath $base, $csv, $resp, "$resp.cab", $err -ErrorAction SilentlyContinue
    if ($tengo) { try { $mutex.ReleaseMutex() } catch { } }
  }
}

# ------------------------------------------------------------------------------------------------------------ estado
function Estado {
  Write-Host "vardiansec $VERSION"
  $legible = $false; try { if (Test-Path -LiteralPath $CONF) { $null = Get-Content -LiteralPath $CONF -TotalCount 1; $legible = $true } } catch { }
  if ($legible) {
    $c = Leer 'CLAVE'
    Write-Host ('API:     {0}' -f (Leer 'URL'))
    Write-Host ('Equipo:  {0}' -f (Leer 'EQUIPO'))
    Write-Host ('Clave:   …{0}' -f $(if ($c.Length -ge 4) { $c.Substring($c.Length - 4) } else { '' }))
    $p = Leer 'PROXY'; if ($p) { Write-Host "Proxy:   $p" }
  } elseif (Test-Path -LiteralPath $CONF) { Write-Host "Configuración: $CONF (solo la pueden leer los administradores; abre CMD como administrador)" }
  else { Write-Host 'Sin configurar. Ejecuta (como administrador): vardiansec configurar' }
  $t = Get-ScheduledTask -TaskName $TAREA -ErrorAction SilentlyContinue
  if ($t) {
    $i = Get-ScheduledTaskInfo -TaskName $TAREA -ErrorAction SilentlyContinue
    $prox = $(if ($i -and $i.NextRunTime) { $i.NextRunTime.ToString('yyyy-MM-dd HH:mm') } else { '?' })
    Write-Host ("Tarea diaria: «{0}» ({1}), próxima: {2}" -f $TAREA, $t.State, $prox)
    if ($i -and $i.LastRunTime -and $i.LastRunTime.Year -gt 2000) { Write-Host ('  Última ejecución: {0} (resultado {1})' -f $i.LastRunTime.ToString('yyyy-MM-dd HH:mm'), $i.LastTaskResult) }
  } else { Write-Host 'Tarea diaria: no programada (vuelve a ejecutar el instalador)' }
  $okF = Join-Path $ESTADO 'ultimo_ok'
  if (Test-Path -LiteralPath $okF) {
    $s = 0; [long]::TryParse((Get-Content -LiteralPath $okF -Raw).Trim(), [ref]$s) | Out-Null
    $f = [DateTimeOffset]::FromUnixTimeSeconds($s).ToLocalTime().ToString('yyyy-MM-dd HH:mm')
    Write-Host ("Último envío bueno: {0} ({1} programas)" -f $f, ((Get-Content -LiteralPath (Join-Path $ESTADO 'ultimo_total') -Raw -ErrorAction SilentlyContinue) -replace '\s', ''))
  } else { Write-Host 'Último envío bueno: ninguno todavía' }
  if (Test-Path -LiteralPath $LOG) {
    try { $u = Get-Content -LiteralPath $LOG -Tail 5 -Encoding UTF8; Write-Host ''; Write-Host "Últimas líneas de ${LOG}:"; $u | ForEach-Object { Write-Host $_ } } catch { }
  }
}

switch ($Orden.ToLowerInvariant()) {
  'configurar' { Configurar }
  'ver' { Ver }
  'enviar' { Enviar }
  'estado' { Estado }
  'desinstalar' {
    $d = Join-Path $LIB 'desinstalar.ps1'
    if (-not (Test-Path -LiteralPath $d)) { Fallo "no encuentro $d" 2 }
    & $d -Si:$Si -ConservarConfig:$ConservarConfig; exit $LASTEXITCODE
  }
  { $_ -in @('version', '--version', '-v') } { Write-Host "vardiansec $VERSION" }
  { $_ -in @('ayuda', 'help', '-h', '--help', '/?') } {
    $txt = Get-Content -LiteralPath $PSCommandPath -Encoding UTF8 -TotalCount 22
    $txt[1..20] | ForEach-Object { Write-Host $_ }
  }
  default { [Console]::Error.WriteLine("Orden desconocida: $Orden. Mira: vardiansec ayuda"); exit 2 }
}

# Gaviero CLI, de VardianSec

Repositorio: https://github.com/vardianseccontact-creator/gaviero-cli

**Gaviero CLI** es el comando `vardiansec` de Gaviero, de [VardianSec](https://vardiansec.com), para Linux, macOS y Windows. Saca el **inventario de software** de un equipo (nombre y **versión exacta** de cada programa o paquete) y lo envía **una vez al día por HTTPS** a Gaviero, que lo compara con los avisos de vulnerabilidades (CVE).

- La clave que usa **solo permite subir la lista** de software: no da acceso a nada más.
- El comando **no instala ni cambia nada** en el equipo, aparte de sí mismo y de su tarea diaria.
- Podéis ver exactamente qué se enviaría, sin enviarlo, con `vardiansec ver`.

English: [README.en.md](README.en.md)

## Qué datos envía

Un CSV con una fila por programa o paquete, más el nombre del equipo y su sistema operativo. Ejemplo de Linux:

```csv
software,version,purl,origen
openssl,3.0.13-0ubuntu3.4,pkg:deb/ubuntu/openssl@3.0.13-0ubuntu3.4?arch=source&distro=noble,paquete
Ubuntu,24.04,,sistema
```

- **Linux:** paquetes instalados (dpkg, rpm o apk) con su versión exacta y su identificador de paquete (purl), el sistema y el núcleo, y los nombres de las imágenes de contenedor descargadas (Docker o Podman).
- **macOS:** la versión de macOS, las apps de `/Applications` (con su identificador, por ejemplo `org.mozilla.firefox`) y los paquetes de Homebrew.
- **Windows:** la versión exacta de Windows y los programas instalados para todo el equipo y para cada usuario (nombre, versión y fabricante, como salen en «Aplicaciones instaladas»).
- En la dirección de la petición: el nombre del equipo (por defecto, el del sistema; se puede cambiar) y el sistema operativo y su versión (y en Linux, la distribución).

**No envía:** ficheros ni su contenido, usuarios, contraseñas, direcciones IP de vuestra red, historial, correos ni ningún dato de vuestro trabajo.

## Instalación

Descargad el paquete de vuestro sistema y su fichero `.sha256` de la página de versiones (Releases), y **comprobad la suma antes de instalar**.

### Linux (systemd o cron)

```sh
sha256sum -c vardiansec-linux-1.2.1.tar.gz.sha256
tar xzf vardiansec-linux-1.2.1.tar.gz && cd vardiansec-linux-1.2.1
sudo sh instalar.sh --hora 09:00
```

Sin preguntas (por ejemplo, para muchos equipos):

```sh
sudo sh instalar.sh --hora 09:00 --url https://vuestra-api.example --clave-stdin < clave.txt
```

### macOS

```sh
shasum -a 256 -c vardiansec-mac-1.2.1.tar.gz.sha256
tar xzf vardiansec-mac-1.2.1.tar.gz && cd vardiansec-mac-1.2.1
sudo sh instalar.sh --hora 09:00
```

### Windows (CMD como administrador)

```bat
certutil -hashfile vardiansec-windows-1.2.1.zip SHA256
```

Comparad el resultado con el de `vardiansec-windows-1.2.1.zip.sha256`, descomprimid y, dentro de la carpeta:

```bat
instalar -Hora 09:00
```

Sin preguntas (GPO, Intune…): `instalar -Hora 09:00 -Url https://vuestra-api.example -ClaveArchivo clave.txt`

La dirección de vuestra API (`https://vuestra-api.example`) y la clave os las damos al daros de alta. No hay dirección por defecto: hay que indicarla siempre.

## Uso

| Orden | Para qué |
|---|---|
| `sudo vardiansec configurar` | Dirección de la API, clave y nombre del equipo |
| `sudo vardiansec ver [fichero.csv]` | Enseña el inventario **sin enviar nada** (con un fichero, lo guarda entero) |
| `sudo vardiansec enviar` | Lo envía ahora (la tarea diaria lo hace sola) |
| `sudo vardiansec estado` | Configuración, próxima ejecución y últimos envíos |
| `sudo vardiansec desinstalar` | Lo quita todo del equipo |

En Windows, las mismas órdenes sin `sudo`, en CMD como administrador.

Ejemplos:

```sh
sudo vardiansec ver inventario.csv      # mirad qué se enviaría
sudo vardiansec enviar --forzar         # enviar aunque haya menos de la mitad de programas que la vez anterior
sudo vardiansec enviar --sin-contenedores
```

## Desinstalar

```sh
sudo vardiansec desinstalar
```

Quita el comando, la configuración (con la clave), el registro y la tarea diaria.

## Cómo está hecho

- `cli/linux/vardiansec`: shell POSIX (Linux y macOS). Usa `curl`; la clave va por la entrada de curl (`-K -`), nunca en la línea de órdenes, para que no se vea en la lista de procesos. Solo `https://`.
- `cli/windows/vardiansec.ps1`: PowerShell 5.1 o 7, con `curl.exe`.
- `kit_inventario/`: los scripts que sacan el inventario. Se pueden usar solos: generan el CSV y no envían nada.
- Reintentos en 409, 429 y 5xx (30 s, 2 min y 8 min). Si el inventario sale vacío o con menos de la mitad de programas que la vez anterior, no se sube (por si es un fallo).

## Pruebas

```sh
sh cli/linux/pruebas/probar_cli.sh
```

Necesita Linux con `curl`, `openssl` y `python3`. Levanta una API falsa en HTTPS y no toca el sistema.

## Licencia

Apache-2.0. Ver [LICENSE](LICENSE). Para informar de un fallo de seguridad: [SECURITY.md](SECURITY.md).

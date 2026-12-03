# Gaviero CLI, by VardianSec

Repository: https://github.com/vardianseccontact-creator/gaviero-cli

**Gaviero CLI** is the `vardiansec` command of Gaviero, by [VardianSec](https://vardiansec.com), for Linux, macOS and Windows. It takes the **software inventory** of a computer (name and **exact version** of every program or package) and sends it **once a day over HTTPS** to Gaviero, which checks it against vulnerability advisories (CVE).

- The key it uses **can only upload the list** of software: it gives access to nothing else.
- The command **installs and changes nothing** on the computer, apart from itself and its daily task.
- You can see exactly what would be sent, without sending it, with `vardiansec ver`.

Español: [README.md](README.md)

## What data it sends

A CSV with one row per program or package, plus the computer name and its operating system. Linux example:

```csv
software,version,purl,origen
openssl,3.0.13-0ubuntu3.4,pkg:deb/ubuntu/openssl@3.0.13-0ubuntu3.4?arch=source&distro=noble,paquete
Ubuntu,24.04,,sistema
```

- **Linux:** installed packages (dpkg, rpm or apk) with their exact version and package identifier (purl), the system and the kernel, and the names of downloaded container images (Docker or Podman).
- **macOS:** the macOS version, the apps in `/Applications` (with their identifier, for example `org.mozilla.firefox`) and Homebrew packages.
- **Windows:** the exact Windows version and the programs installed for the whole computer and for each user (name, version and publisher, as shown in "Installed apps").
- In the request address: the computer name (by default the system's own name; it can be changed) and the operating system and its version (and, on Linux, the distribution).

**It does not send:** files or their contents, users, passwords, IP addresses of your network, history, e-mails or any of your work data.

## Installation

Download the package for your system and its `.sha256` file from the Releases page, and **check the checksum before installing**.

### Linux (systemd or cron)

```sh
sha256sum -c vardiansec-linux-1.2.1.tar.gz.sha256
tar xzf vardiansec-linux-1.2.1.tar.gz && cd vardiansec-linux-1.2.1
sudo sh instalar.sh --hora 09:00
```

Unattended (for example, for many computers):

```sh
sudo sh instalar.sh --hora 09:00 --url https://your-api.example --clave-stdin < key.txt
```

### macOS

```sh
shasum -a 256 -c vardiansec-mac-1.2.1.tar.gz.sha256
tar xzf vardiansec-mac-1.2.1.tar.gz && cd vardiansec-mac-1.2.1
sudo sh instalar.sh --hora 09:00
```

### Windows (CMD as administrator)

```bat
certutil -hashfile vardiansec-windows-1.2.1.zip SHA256
```

Compare the result with `vardiansec-windows-1.2.1.zip.sha256`, unzip and, inside the folder:

```bat
instalar -Hora 09:00
```

Unattended (GPO, Intune…): `instalar -Hora 09:00 -Url https://your-api.example -ClaveArchivo key.txt`

We give you your API address (`https://your-api.example`) and key when you sign up. There is no default address: it must always be given.

## Usage

The commands are in Spanish:

| Command | What for |
|---|---|
| `sudo vardiansec configurar` | API address, key and computer name |
| `sudo vardiansec ver [file.csv]` | Shows the inventory **without sending anything** (with a file name, saves it in full) |
| `sudo vardiansec enviar` | Sends it now (the daily task does it on its own) |
| `sudo vardiansec estado` | Settings, next run and last uploads |
| `sudo vardiansec desinstalar` | Removes everything from the computer |

On Windows, the same commands without `sudo`, in CMD as administrator.

Examples:

```sh
sudo vardiansec ver inventory.csv       # see what would be sent
sudo vardiansec enviar --forzar         # send even if there are fewer than half the programs of last time
sudo vardiansec enviar --sin-contenedores
```

## Uninstall

```sh
sudo vardiansec desinstalar
```

Removes the command, the settings (with the key), the log and the daily task.

## How it is built

- `cli/linux/vardiansec`: POSIX shell (Linux and macOS). Uses `curl`; the key goes through curl's standard input (`-K -`), never on the command line, so it does not show in the process list. `https://` only.
- `cli/windows/vardiansec.ps1`: PowerShell 5.1 or 7, with `curl.exe`.
- `kit_inventario/`: the scripts that take the inventory. They can be used on their own: they write the CSV and send nothing.
- Retries on 409, 429 and 5xx (30 s, 2 min and 8 min). If the inventory is empty or has fewer than half the programs of last time, it is not uploaded (in case it is a fault).

## Tests

```sh
sh cli/linux/pruebas/probar_cli.sh
```

Needs Linux with `curl`, `openssl` and `python3`. It starts a fake HTTPS API and does not touch the system.

## License

Apache-2.0. See [LICENSE](LICENSE). To report a security issue: [SECURITY.md](SECURITY.md).

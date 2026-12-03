#!/bin/sh
# VardianSec · Prepara los paquetes para dar al cliente (Linux, Mac y Windows), cada uno con su .sha256
# Uso (en la carpeta del proyecto):   sh cli/empaquetar.sh [carpeta_de_salida]
# Cada paquete lleva dentro su inventario del kit (../kit_inventario), así el cliente solo necesita un fichero.
# Salen: vardiansec-linux-<v>.tar.gz, vardiansec-mac-<v>.tar.gz y vardiansec-windows-<v>.zip
set -eu
AQUI=$(cd "$(dirname "$0")" && pwd)
KIT="$AQUI/../kit_inventario"
SALIDA=${1:-$AQUI/dist}
V=$(sed -n 's/^VERSION="\(.*\)"/\1/p' "$AQUI/linux/vardiansec")
VW=$(sed -n "s/^\$VERSION = '\(.*\)'.*/\1/p" "$AQUI/windows/vardiansec.ps1" | tr -d '\r')
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
mkdir -p "$SALIDA"

D="$T/vardiansec-linux-$V"; mkdir -p "$D"
cp "$AQUI/linux/vardiansec" "$AQUI/linux/instalar.sh" "$AQUI/linux/desinstalar.sh" "$AQUI/linux/vardiansec.service" "$AQUI/linux/vardiansec.timer" "$AQUI/linux/LEEME.html" "$KIT/inventario_linux.sh" "$D/"
chmod 755 "$D"/*.sh "$D/vardiansec"; chmod 644 "$D"/*.service "$D"/*.timer "$D"/*.html
tar -C "$T" --owner=0 --group=0 -czf "$SALIDA/vardiansec-linux-$V.tar.gz" "vardiansec-linux-$V"

D="$T/vardiansec-mac-$V"; mkdir -p "$D"
cp "$AQUI/linux/vardiansec" "$AQUI/mac/instalar.sh" "$AQUI/mac/desinstalar.sh" "$AQUI/mac/com.vardiansec.inventario.plist" "$AQUI/mac/LEEME.html" "$KIT/inventario_mac.sh" "$D/"
chmod 755 "$D"/*.sh "$D/vardiansec"; chmod 644 "$D"/*.plist "$D"/*.html
tar -C "$T" --owner=0 --group=0 -czf "$SALIDA/vardiansec-mac-$V.tar.gz" "vardiansec-mac-$V"

D="$T/vardiansec-windows-$VW"; mkdir -p "$D"
cp "$AQUI/windows/vardiansec.ps1" "$AQUI/windows/vardiansec.cmd" "$AQUI/windows/instalar.ps1" "$AQUI/windows/instalar.cmd" "$AQUI/windows/desinstalar.ps1" "$AQUI/windows/LEEME.html" "$KIT/inventario_windows.ps1" "$D/"
( cd "$T" && python3 -c "import sys,zipfile,os
z=zipfile.ZipFile(sys.argv[1],'w',zipfile.ZIP_DEFLATED)
for r,_,fs in os.walk(sys.argv[2]):
  for f in sorted(fs): z.write(os.path.join(r,f))
z.close()" "$SALIDA/vardiansec-windows-$VW.zip" "vardiansec-windows-$VW" )

cd "$SALIDA"
for f in "vardiansec-linux-$V.tar.gz" "vardiansec-mac-$V.tar.gz" "vardiansec-windows-$VW.zip"; do sha256sum "$f" > "$f.sha256"; cat "$f.sha256"; done
echo "Hecho: paquetes en $SALIDA"

#!/bin/sh
# VardianSec · Prepara el paquete para dar al cliente: vardiansec-linux-<versión>.tar.gz y su .sha256
# Uso (en la carpeta del proyecto):   sh cli/linux/empaquetar.sh [carpeta_de_salida]
# Mete el inventario_linux.sh del kit (../../kit_inventario), así el cliente solo necesita este fichero.
set -eu
AQUI=$(cd "$(dirname "$0")" && pwd)
SALIDA=${1:-$AQUI/dist}
V=$(sed -n 's/^VERSION="\(.*\)"/\1/p' "$AQUI/vardiansec")
INV="$AQUI/../../kit_inventario/inventario_linux.sh"
[ -f "$INV" ] || { echo "No encuentro $INV" >&2; exit 2; }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
D="$T/vardiansec-linux-$V"; mkdir -p "$D"
cp "$AQUI/vardiansec" "$AQUI/instalar.sh" "$AQUI/desinstalar.sh" "$AQUI/vardiansec.service" "$AQUI/vardiansec.timer" "$AQUI/LEEME.html" "$INV" "$D/"
chmod 755 "$D/vardiansec" "$D/instalar.sh" "$D/desinstalar.sh" "$D/inventario_linux.sh"
chmod 644 "$D/vardiansec.service" "$D/vardiansec.timer" "$D/LEEME.html"
mkdir -p "$SALIDA"
tar -C "$T" --owner=0 --group=0 -czf "$SALIDA/vardiansec-linux-$V.tar.gz" "vardiansec-linux-$V"
( cd "$SALIDA" && sha256sum "vardiansec-linux-$V.tar.gz" > "vardiansec-linux-$V.tar.gz.sha256" )
echo "Hecho: $SALIDA/vardiansec-linux-$V.tar.gz"
cat "$SALIDA/vardiansec-linux-$V.tar.gz.sha256"

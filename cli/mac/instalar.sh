#!/bin/sh
# VardianSec · Instala el comando «vardiansec» en este Mac y programa el envío diario del inventario (launchd).
#
# Uso (en Terminal, dentro de esta carpeta):
#   sudo sh instalar.sh [--hora HH:MM]
#   sudo sh instalar.sh --hora 09:00 --url https://api-xxxx.vardiansec.com --clave-stdin < clave.txt   (sin preguntas, p. ej. con un MDM)
#
# --hora: principio de la franja de 2 horas en la que se envía cada día (por defecto 09:00).
# El resto de opciones (--url, --clave-stdin, --equipo, --proxy, --ca) se pasan a «vardiansec configurar».
# Volver a lanzarlo actualiza el programa y conserva la configuración.
#
# Deja:  /usr/local/vardiansec (programa)  ·  /usr/local/bin/vardiansec  ·  /etc/vardiansec/config (clave, solo root)
#        /var/db/vardiansec (registro)  ·  /Library/LaunchDaemons/com.vardiansec.inventario.plist

set -u
umask 022
AQUI=$(cd "$(dirname "$0")" && pwd)
DEST=/usr/local/vardiansec
PLIST=/Library/LaunchDaemons/com.vardiansec.inventario.plist
HORA=09:00
CONFIG_ARGS=""
hay_config_args=0
while [ $# -gt 0 ]; do
  case "$1" in
    --hora) HORA=${2:-}; shift ;;
    --url|--equipo|--proxy|--ca) CONFIG_ARGS="$CONFIG_ARGS $1 $(printf '%s' "${2:-}" | sed "s/'/'\\\\''/g; s/^/'/; s/\$/'/")"; hay_config_args=1; shift ;;
    --clave-stdin) CONFIG_ARGS="$CONFIG_ARGS --clave-stdin"; hay_config_args=1 ;;
    -h|--help) sed -n '2,14p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "Opción desconocida: $1" >&2; exit 2 ;;
  esac
  shift
done
case "$HORA" in [0-2][0-9]:[0-5][0-9]) ;; *) echo "La hora tiene que ser HH:MM, por ejemplo 09:00." >&2; exit 2 ;; esac
H=$(expr "${HORA%:*}" + 0); M=$(expr "${HORA#*:}" + 0)
[ "$H" -le 23 ] || { echo "La hora tiene que ser HH:MM, por ejemplo 09:00." >&2; exit 2; }

[ "$(uname -s)" = Darwin ] || { echo "Este instalador es para macOS. Para Linux, usa cli/linux/instalar.sh." >&2; exit 2; }
[ "$(id -u)" = 0 ] || { echo "Hay que instalarlo como administrador: sudo sh instalar.sh" >&2; exit 2; }
command -v curl >/dev/null 2>&1 || { echo "Falta curl." >&2; exit 2; }

# En el paquete, todo va al lado; en la carpeta del proyecto, el comando está en ../linux y el inventario en ../../kit_inventario
buscar() { for d in "$AQUI" "$AQUI/../linux" "$AQUI/../../kit_inventario"; do [ -f "$d/$1" ] && { printf '%s' "$d/$1"; return 0; }; done; return 1; }
VS=$(buscar vardiansec) || { echo "No encuentro el programa vardiansec." >&2; exit 2; }
INV=$(buscar inventario_mac.sh) || { echo "No encuentro inventario_mac.sh." >&2; exit 2; }
[ -f "$AQUI/desinstalar.sh" ] || { echo "Falta desinstalar.sh en $AQUI" >&2; exit 2; }
[ -f "$AQUI/com.vardiansec.inventario.plist" ] || { echo "Falta com.vardiansec.inventario.plist en $AQUI" >&2; exit 2; }

echo "Instalando en $DEST …"
mkdir -p "$DEST"
cp "$VS" "$DEST/vardiansec"; cp "$INV" "$DEST/inventario_mac.sh"; cp "$AQUI/desinstalar.sh" "$DEST/desinstalar.sh"
[ -f "$AQUI/LEEME.html" ] && cp "$AQUI/LEEME.html" "$DEST/"
chown -R root:wheel "$DEST"
chmod 755 "$DEST" "$DEST/vardiansec" "$DEST/inventario_mac.sh" "$DEST/desinstalar.sh"
mkdir -p /usr/local/bin && ln -sf "$DEST/vardiansec" /usr/local/bin/vardiansec
mkdir -p /etc/vardiansec /var/db/vardiansec && chmod 700 /etc/vardiansec /var/db/vardiansec

# Tarea diaria: hora fija al azar dentro de la franja, la misma cada día para este Mac
azar=$(od -An -N2 -tu2 /dev/urandom 2>/dev/null | tr -d ' '); azar=$(( ${azar:-0} % 120 ))
t=$(( (H * 60 + M + azar) % 1440 ))
launchctl bootout system "$PLIST" >/dev/null 2>&1
awk -v h=$((t / 60)) -v m=$((t % 60)) '
  /<key>Hour<\/key>/ {print "    <key>Hour</key><integer>" h "</integer>"; next}
  /<key>Minute<\/key>/ {print "    <key>Minute</key><integer>" m "</integer>"; next}
  {print}' "$AQUI/com.vardiansec.inventario.plist" > "$PLIST"
chown root:wheel "$PLIST"; chmod 644 "$PLIST"
plutil -lint "$PLIST" >/dev/null || { echo "El fichero de la tarea ($PLIST) no es válido." >&2; exit 1; }

# Configuración (antes de cargar la tarea, que se lanza al cargarla)
if [ "$hay_config_args" = 1 ]; then
  eval "\"$DEST/vardiansec\" configurar $CONFIG_ARGS" || exit 1
elif [ -s /etc/vardiansec/config ]; then
  echo "Se conserva la configuración de /etc/vardiansec/config."
elif [ -t 0 ]; then
  echo; "$DEST/vardiansec" configurar || exit 1
else
  echo "Falta configurarlo: sudo vardiansec configurar"
fi

launchctl bootstrap system "$PLIST" 2>/dev/null || launchctl load -w "$PLIST" 2>/dev/null \
  || { echo "No se pudo activar la tarea. Mira: sudo launchctl print system/com.vardiansec.inventario" >&2; exit 1; }
printf 'Tarea diaria: cada día a las %02d:%02d (y al arrancar si ese día no se envió).\n' $((t / 60)) $((t % 60))
echo
echo "Instalado. Comprueba que funciona con:  sudo vardiansec enviar   y luego   sudo vardiansec estado"

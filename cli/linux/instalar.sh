#!/bin/sh
# VardianSec · Instala el comando «vardiansec» en este equipo Linux y programa el envío diario del inventario.
#
# Uso:   sudo sh instalar.sh [--hora HH:MM]
#        sudo sh instalar.sh --hora 09:00 --url https://api-xxxx.vardiansec.com --clave-stdin < clave.txt   (sin preguntas)
#
# --hora: principio de la franja de 2 horas en la que se envía cada día (por defecto 09:00).
# El resto de opciones (--url, --clave-stdin, --equipo, --proxy, --ca) se pasan a «vardiansec configurar».
# Volver a lanzarlo actualiza el programa y conserva la configuración.
#
# Deja:  /opt/vardiansec (programa)  ·  /usr/local/bin/vardiansec  ·  /etc/vardiansec/config (clave, solo root)
#        /var/lib/vardiansec (registro)  ·  vardiansec.timer de systemd, o /etc/cron.d/vardiansec si no hay systemd

set -u
umask 022
AQUI=$(cd "$(dirname "$0")" && pwd)
DEST=/opt/vardiansec
HORA=09:00
CONFIG_ARGS=""
hay_config_args=0
while [ $# -gt 0 ]; do
  case "$1" in
    --hora) HORA=${2:-}; shift ;;
    --url|--equipo|--proxy|--ca) CONFIG_ARGS="$CONFIG_ARGS $1 $(printf '%s' "${2:-}" | sed "s/'/'\\\\''/g; s/^/'/; s/\$/'/")"; hay_config_args=1; shift ;;
    --clave-stdin) CONFIG_ARGS="$CONFIG_ARGS --clave-stdin"; hay_config_args=1 ;;
    -h|--help) sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "Opción desconocida: $1" >&2; exit 2 ;;
  esac
  shift
done
case "$HORA" in [0-2][0-9]:[0-5][0-9]) ;; *) echo "La hora tiene que ser HH:MM, por ejemplo 09:00." >&2; exit 2 ;; esac
H=$(expr "${HORA%:*}" + 0); M=$(expr "${HORA#*:}" + 0)
[ "$H" -le 23 ] || { echo "La hora tiene que ser HH:MM, por ejemplo 09:00." >&2; exit 2; }

[ "$(id -u)" = 0 ] || { echo "Hay que instalarlo como administrador: sudo sh instalar.sh" >&2; exit 2; }
command -v curl >/dev/null 2>&1 || { echo "Falta curl. Instálalo (apt install curl / dnf install curl / apk add curl) y vuelve a lanzarlo." >&2; exit 2; }

# El inventario es el del kit: en el paquete va al lado; en la carpeta del proyecto, en ../../kit_inventario
INV="$AQUI/inventario_linux.sh"
[ -f "$INV" ] || INV="$AQUI/../../kit_inventario/inventario_linux.sh"
[ -f "$INV" ] || { echo "No encuentro inventario_linux.sh (ni aquí ni en kit_inventario)." >&2; exit 2; }
for f in vardiansec desinstalar.sh vardiansec.service vardiansec.timer; do
  [ -f "$AQUI/$f" ] || { echo "Falta $f en $AQUI" >&2; exit 2; }
done

echo "Instalando en $DEST …"
mkdir -p "$DEST"
cp "$AQUI/vardiansec" "$AQUI/desinstalar.sh" "$DEST/"
cp "$INV" "$DEST/inventario_linux.sh"
[ -f "$AQUI/LEEME.html" ] && cp "$AQUI/LEEME.html" "$DEST/"
chown -R root:root "$DEST" 2>/dev/null
chmod 755 "$DEST" "$DEST/vardiansec" "$DEST/desinstalar.sh" "$DEST/inventario_linux.sh"
[ -f "$DEST/LEEME.html" ] && chmod 644 "$DEST/LEEME.html"
mkdir -p /usr/local/bin && ln -sf "$DEST/vardiansec" /usr/local/bin/vardiansec
mkdir -p /etc/vardiansec /var/lib/vardiansec && chmod 700 /etc/vardiansec /var/lib/vardiansec

# Tarea diaria
if command -v systemctl >/dev/null 2>&1 && [ -d /run/systemd/system ]; then
  rm -f /etc/cron.d/vardiansec
  cp "$AQUI/vardiansec.service" /etc/systemd/system/vardiansec.service
  sed "s/^OnCalendar=.*/OnCalendar=*-*-* $(printf '%02d:%02d' "$H" "$M"):00/" "$AQUI/vardiansec.timer" > /etc/systemd/system/vardiansec.timer
  chmod 644 /etc/systemd/system/vardiansec.service /etc/systemd/system/vardiansec.timer
  systemctl daemon-reload && systemctl enable --now vardiansec.timer >/dev/null 2>&1 \
    || { echo "No se pudo activar vardiansec.timer. Mira: systemctl status vardiansec.timer" >&2; exit 1; }
  echo "Tarea diaria: temporizador del sistema, cada día entre las $HORA y dos horas después."
elif [ -d /etc/cron.d ]; then
  # Sin systemd: cron, a una hora al azar de la franja (fija para este equipo) y al arrancar si hace más de 20 h del último envío
  azar=$(od -An -N2 -tu2 /dev/urandom 2>/dev/null | tr -d ' '); azar=$(( ${azar:-0} % 120 ))
  t=$(( (H * 60 + M + azar) % 1440 ))
  { echo "# VardianSec · envío diario del inventario (lo deja instalar.sh; lo quita desinstalar.sh)"
    echo "SHELL=/bin/sh"
    echo "PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
    printf '%d %d * * * root %s/vardiansec enviar --programado\n' $((t % 60)) $((t / 60)) "$DEST"
    printf '@reboot root sleep 300 && %s/vardiansec enviar --programado --si-toca\n' "$DEST"
  } > /etc/cron.d/vardiansec
  chmod 644 /etc/cron.d/vardiansec
  printf 'Tarea diaria: cron, cada día a las %02d:%02d (y al arrancar si ese día no se envió).\n' $((t / 60)) $((t % 60))
  command -v crontab >/dev/null 2>&1 || echo "Aviso: no veo el servicio cron instalado (paquete cron o cronie); sin él la tarea no se lanza." >&2
else
  echo "Aviso: no hay systemd ni /etc/cron.d. El comando queda instalado, pero el envío diario hay que programarlo a mano." >&2
fi

# Configuración
if [ "$hay_config_args" = 1 ]; then
  eval "\"$DEST/vardiansec\" configurar $CONFIG_ARGS" || exit 1
elif [ -s /etc/vardiansec/config ]; then
  echo "Se conserva la configuración de /etc/vardiansec/config."
elif [ -t 0 ]; then
  echo; "$DEST/vardiansec" configurar || exit 1
else
  echo "Falta configurarlo: sudo vardiansec configurar"
fi
echo
echo "Instalado. Comprueba que funciona con:  sudo vardiansec enviar   y luego   sudo vardiansec estado"

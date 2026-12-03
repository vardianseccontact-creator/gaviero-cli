#!/bin/sh
# VardianSec · Quita el comando «vardiansec» de este equipo Linux
#
# Uso:   sudo vardiansec desinstalar [--si] [--conservar-config]
#        (o  sudo sh /opt/vardiansec/desinstalar.sh)
# --si: sin preguntar.  --conservar-config: deja /etc/vardiansec (la clave) y /var/lib/vardiansec (el registro).
# Los programas que este equipo ya subió siguen en vuestra lista: se quitan desde el panel.

set -u
SI=0; CONSERVAR=0
for a in "$@"; do
  case "$a" in
    --si) SI=1 ;;
    --conservar-config) CONSERVAR=1 ;;
    -h|--help) sed -n '2,8p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "Opción desconocida: $a" >&2; exit 2 ;;
  esac
done
[ "$(id -u)" = 0 ] || { echo "Hay que lanzarlo como administrador: sudo vardiansec desinstalar" >&2; exit 2; }
if [ "$SI" = 0 ]; then
  printf '¿Quitar vardiansec de este equipo%s? (s/n) ' "$([ "$CONSERVAR" = 1 ] && echo ' (conservando la configuración)' || echo ', con su configuración y su clave')"
  read -r r
  case "$r" in s|S|si|sí|SI|Sí) ;; *) echo "No se ha quitado nada."; exit 0 ;; esac
fi
if command -v systemctl >/dev/null 2>&1 && [ -d /run/systemd/system ]; then
  systemctl disable --now vardiansec.timer >/dev/null 2>&1
  systemctl stop vardiansec.service >/dev/null 2>&1
fi
rm -f /etc/systemd/system/vardiansec.timer /etc/systemd/system/vardiansec.service /etc/cron.d/vardiansec
command -v systemctl >/dev/null 2>&1 && [ -d /run/systemd/system ] && systemctl daemon-reload >/dev/null 2>&1
[ -L /usr/local/bin/vardiansec ] && rm -f /usr/local/bin/vardiansec
rm -rf /opt/vardiansec
[ "$CONSERVAR" = 1 ] || rm -rf /etc/vardiansec /var/lib/vardiansec
echo "Quitado. Los programas que este equipo subió siguen en vuestra lista; si ya no los queréis, quitadlos desde el panel."

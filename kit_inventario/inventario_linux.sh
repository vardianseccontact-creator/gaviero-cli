#!/bin/sh
# VardianSec · Inventario de software de un equipo Linux
#
# Genera un CSV (software,version,purl,origen) con:
#   - los paquetes instalados (Debian/Ubuntu con dpkg, Red Hat/Rocky/Alma/SUSE con rpm, Alpine con apk);
#   - el sistema operativo;
#   - las imágenes de contenedor de Docker o Podman, si las hay.
#
# No envía nada. Revisa el fichero y, cuando estés conforme, súbelo con subir_inventario.sh.
#
# Uso:   sh inventario_linux.sh [fichero.csv] [--sin-paquetes] [--sin-contenedores]
# Ej.:   sh inventario_linux.sh inventario_servidor1.csv
#
# No necesita root (si Docker lo pide, lánzalo con sudo o desde un usuario del grupo docker).

set -u
SALIDA="inventario_$(hostname 2>/dev/null || echo equipo).csv"
PAQUETES=1
CONTENEDORES=1
for a in "$@"; do
  case "$a" in
    --sin-paquetes) PAQUETES=0 ;;
    --sin-contenedores) CONTENEDORES=0 ;;
    -h|--help) sed -n '2,15p' "$0"; exit 0 ;;
    -*) echo "Opción desconocida: $a" >&2; exit 2 ;;
    *) SALIDA="$a" ;;
  esac
done

TMP=$(mktemp) || exit 1
trap 'rm -f "$TMP"' EXIT INT TERM

# Quita comas, comillas y saltos de línea de un campo
limpio() { printf '%s' "$1" | tr -d '\r\n"' | tr ',' ' '; }
# Codifica lo mínimo para un purl (espacios, @, ?, #, %)
pc() { printf '%s' "$1" | sed -e 's/%/%25/g' -e 's/ /%20/g' -e 's/@/%40/g' -e 's/?/%3F/g' -e 's/#/%23/g'; }
fila() { printf '%s,%s,%s,%s\n' "$(limpio "$1")" "$(limpio "$2")" "$(limpio "$3")" "$4" >> "$TMP"; }

# --- Sistema operativo ---
ID=linux
ED=""
if [ -r /etc/os-release ]; then
  # shellcheck disable=SC1091
  . /etc/os-release
  ID=${ID:-linux}
  ED=${VERSION_CODENAME:-$VERSION_ID}   # edición de la distro para el purl
  fila "${NAME:-Linux}" "${VERSION_ID:-}" "" "sistema"
fi
# El núcleo lleva el purl del paquete de origen que trae el fichero del núcleo en uso (dpkg -S / rpm -qf),
# con su versión exacta y «distro=», para comparar con el aviso de la distro (OSV). «linux-signed…» es el mismo núcleo que «linux…».
KR=$(uname -r 2>/dev/null)
KP=""
for kf in "/boot/vmlinuz-$KR" "/lib/modules/$KR/vmlinuz"; do
  [ -n "$KR" ] && [ -e "$kf" ] || continue
  if command -v dpkg >/dev/null 2>&1 && command -v dpkg-query >/dev/null 2>&1; then
    bp=$(dpkg -S "$kf" 2>/dev/null | head -n 1 | cut -d: -f1)
    [ -n "$bp" ] || continue
    sp=$(dpkg-query -W -f='${source:Package}' "$bp" 2>/dev/null | sed -e 's/-signed-amd64$//' -e 's/-signed-arm64$//' -e 's/-signed-i386$//' -e 's/-signed$//' -e 's/-signed-/-/')
    kv=$(dpkg-query -W -f='${Version}' "$bp" 2>/dev/null)
    ep=""; case "$kv" in [0-9]*:*) ep=${kv%%:*}; kv=${kv#*:} ;; esac
    [ -n "$sp" ] && [ -n "$kv" ] && KP="pkg:deb/$ID/$(pc "$sp")@$(pc "$kv")?arch=source${ep:+&epoch=$ep}${ED:+&distro=$ED}"
  elif command -v rpm >/dev/null 2>&1; then
    s=$(rpm -qf --qf '%{SOURCERPM}\t%{EPOCH}\n' "$kf" 2>/dev/null | head -n 1)
    ep=${s#*	}; s=${s%%	*}
    case "$s" in *.src.rpm) ;; *) continue ;; esac
    s=${s%.src.rpm}; rel=${s##*-}; s=${s%-*}; kv="${s##*-}-$rel"; sp=${s%-*}
    q="arch=src"; [ -n "$ep" ] && [ "$ep" != "(none)" ] && q="$q&epoch=$ep"; [ -n "$ED" ] && q="$q&distro=$ED"
    KP="pkg:rpm/$ID/$(pc "$sp")@$(pc "$kv")?$q"
  fi
  [ -n "$KP" ] && break
done
fila "Linux kernel" "$KR" "$KP" "sistema"

# --- Paquetes ---
n_paq=0
if [ "$PAQUETES" = 1 ]; then
  if command -v dpkg-query >/dev/null 2>&1; then
    # Paquete de ORIGEN («openssh», no «openssh-client»): es el nombre con el que se publican los CVE (29-10-2026). Sin la época
    # («1:2.3.2-2» -> 2.3.2-2), que no forma parte de la versión del programa; el purl la guarda aparte.
    dpkg-query -W -f='${db:Status-Abbrev}\t${source:Package}\t${source:Version}\n' 2>/dev/null | while IFS="$(printf '\t')" read -r st n v; do
      case "$st" in ii*|hi*) ;; *) continue ;; esac
      ep=""; case "$v" in [0-9]*:*) ep=${v%%:*}; v=${v#*:} ;; esac
      # + «distro=» (edición: focal, bookworm…), para comparar con el aviso de la distro (OSV)
      fila "$n" "$v" "pkg:deb/$ID/$(pc "$n")@$(pc "$v")?arch=source${ep:+&epoch=$ep}${ED:+&distro=$ED}" "paquete"
    done
  elif command -v rpm >/dev/null 2>&1; then
    # Paquete de ORIGEN (SOURCERPM «openssh-8.7p1-34.el9.src.rpm» -> openssh, 8.7p1-34.el9), como en Debian
    rpm -qa --qf '%{SOURCERPM}\t%{EPOCH}\n' 2>/dev/null | while IFS="$(printf '\t')" read -r s ep; do
      case "$s" in *.src.rpm) ;; *) continue ;; esac
      s=${s%.src.rpm}; rel=${s##*-}; s=${s%-*}; v="${s##*-}-$rel"; n=${s%-*}
      q="arch=src"; [ "$ep" != "(none)" ] && q="$q&epoch=$ep"; [ -n "$ED" ] && q="$q&distro=$ED"   # edición (RHEL «9.4») para el aviso de la distro
      fila "$n" "$v" "pkg:rpm/$ID/$(pc "$n")@$(pc "$v")?$q" "paquete"
    done
  elif command -v apk >/dev/null 2>&1; then
    apk info -v 2>/dev/null | sed -n 's/^\(.*\)-\([0-9][^-]*-r[0-9]*\)$/\1\t\2/p' | while IFS="$(printf '\t')" read -r n v; do
      fila "$n" "$v" "pkg:apk/$ID/$(pc "$n")@$(pc "$v")" "paquete"
    done
  else
    echo "Aviso: no encuentro dpkg, rpm ni apk; solo saco el sistema y los contenedores." >&2
  fi
fi

# --- Contenedores (imágenes descargadas en este equipo) ---
if [ "$CONTENEDORES" = 1 ]; then
  for motor in docker podman; do
    command -v "$motor" >/dev/null 2>&1 || continue
    "$motor" images --format '{{.Repository}}\t{{.Tag}}' 2>/dev/null | sort -u | while IFS="$(printf '\t')" read -r r t; do
      [ "$r" = "<none>" ] && continue
      [ "$t" = "<none>" ] && t=""
      nombre=${r##*/}
      fila "$nombre" "$t" "pkg:docker/$(pc "$r")${t:+@$(pc "$t")}" "contenedor ($motor)"
    done
  done
fi

{
  printf 'software,version,purl,origen\n'
  sort -u "$TMP"
} > "$SALIDA"
total=$(($(wc -l < "$SALIDA") - 1))
echo "Hecho: $total programas en $SALIDA"
echo "Revísalo (puedes borrar filas o corregir nombres y versiones) y súbelo con: sh subir_inventario.sh $SALIDA"

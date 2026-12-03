#!/bin/sh
# VardianSec · Inventario de software de un Mac
#
# Genera un CSV (software,version,fabricante,origen,purl) con:
#   - macOS (versión del sistema);
#   - las apps de /Applications y ~/Applications, con su identificador («org.mozilla.firefox»), que dice el fabricante y el producto
#     aunque el nombre visible sea corto o genérico;
#   - las fórmulas de Homebrew, si está instalado (los casks ya salen como apps).
#
# No envía nada. Revisa el fichero y, cuando estés conforme, súbelo con subir_inventario.sh.
#
# Uso:   sh inventario_mac.sh [fichero.csv] [--sin-brew]
# Ej.:   sh inventario_mac.sh inventario_portatil.csv
#
# No necesita permisos de administrador.
# Como administrador (lo hace el comando vardiansec, que corre como root): lee también las apps de la carpeta Applications de
# cada usuario (/Users/*/Applications) y las fórmulas de Homebrew directamente de su carpeta Cellar, porque Homebrew no se
# deja ejecutar como root (19-11-2026).

set -u
SALIDA="inventario_$(scutil --get ComputerName 2>/dev/null | tr ' ' '_' || hostname).csv"
BREW=1
for a in "$@"; do
  case "$a" in
    --sin-brew) BREW=0 ;;
    -h|--help) sed -n '2,16p' "$0"; exit 0 ;;
    -*) echo "Opción desconocida: $a" >&2; exit 2 ;;
    *) SALIDA="$a" ;;
  esac
done

TMP=$(mktemp) || exit 1
trap 'rm -f "$TMP"' EXIT INT TERM

# Quita comas, comillas y saltos de línea de un campo
limpio() { printf '%s' "$1" | tr -d '\r\n"' | tr ',' ' '; }
# Codifica lo mínimo para un purl (espacios, @, ?, #, %, /)
pc() { printf '%s' "$1" | sed -e 's/%/%25/g' -e 's/ /%20/g' -e 's/@/%40/g' -e 's/?/%3F/g' -e 's/#/%23/g' -e 's#/#%2F#g'; }
fila() { printf '%s,%s,%s,%s,%s\n' "$(limpio "$1")" "$(limpio "$2")" "$(limpio "$3")" "$4" "$5" >> "$TMP"; }
# Lee una clave del Info.plist de una app («» si no está)
clave() { /usr/bin/plutil -extract "$2" raw -o - "$1/Contents/Info.plist" 2>/dev/null; }

# --- Sistema ---
fila "macOS" "$(sw_vers -productVersion 2>/dev/null)" "Apple" "sistema" ""

# --- Apps ---
n_apps=0
ES_ROOT=0; [ "$(id -u)" = 0 ] && ES_ROOT=1
DIRS_USUARIO="$HOME/Applications"
if [ "$ES_ROOT" = 1 ]; then DIRS_USUARIO=$(for u in /Users/*/Applications; do [ -d "$u" ] && printf '%s\n' "$u"; done); fi
printf '%s\n' /Applications /Applications/Utilities "$DIRS_USUARIO" | while IFS= read -r dir; do
  [ -d "$dir" ] || continue
  for app in "$dir"/*.app; do
    [ -f "$app/Contents/Info.plist" ] || continue
    id=$(clave "$app" CFBundleIdentifier)
    nombre=$(clave "$app" CFBundleDisplayName); [ -n "$nombre" ] || nombre=$(clave "$app" CFBundleName)
    [ -n "$nombre" ] || nombre=$(basename "$app" .app)
    v=$(clave "$app" CFBundleShortVersionString); [ -n "$v" ] || v=$(clave "$app" CFBundleVersion)
    # Las apps del propio sistema (com.apple.*) van con macOS: sus fallos se publican como fallos de macOS
    case "$id" in com.apple.*) continue ;; esac
    fab=""; case "$id" in *.*.*) fab=$(printf '%s' "$id" | cut -d. -f2) ;; esac
    purl=""
    [ -n "$id" ] && purl="pkg:generic/$(pc "${fab:-app}")/$(pc "$nombre")@$(pc "$v")?bundle_id=$(pc "$id")"
    fila "$nombre" "$v" "$fab" "app" "$purl"
    n_apps=$((n_apps + 1))
  done
done

# --- Homebrew ---
n_brew=0
if [ "$BREW" = 1 ] && [ "$ES_ROOT" = 1 ]; then
  # Como root, sin ejecutar brew: cada carpeta Cellar/<fórmula>/<versión> es una fórmula instalada (lo mismo que «brew list --versions»)
  for cellar in /opt/homebrew/Cellar /usr/local/Cellar /home/linuxbrew/.linuxbrew/Cellar; do
    [ -d "$cellar" ] || continue
    for fd in "$cellar"/*/*/; do
      [ -d "$fd" ] || continue
      v=$(basename "$fd"); n=$(basename "$(dirname "$fd")")
      fila "$n" "$v" "" "brew" "pkg:brew/$(pc "$n")@$(pc "$v")"
    done
  done
elif [ "$BREW" = 1 ] && command -v brew >/dev/null 2>&1; then
  # Fórmulas: como un paquete de distro («openssl@3», «python@3.12»)
  brew list --formula --versions 2>/dev/null | while read -r n v _; do
    [ -n "$n" ] && fila "$n" "$v" "" "brew" "pkg:brew/$(pc "$n")@$(pc "$v")"
  done
  # (los casks no: son apps y ya salen arriba con su identificador)
fi
n_brew=$(grep -c ',brew,pkg:brew/' "$TMP" 2>/dev/null || echo 0)

# Sin repetidos (misma app en dos carpetas)
{ echo "software,version,fabricante,origen,purl"; sort -u "$TMP"; } > "$SALIDA"
total=$(($(wc -l < "$SALIDA") - 1))
n_apps=$(grep -c ',app,' "$TMP" 2>/dev/null || echo 0)
echo "Hecho: $total programas en $SALIDA ($n_apps apps, $n_brew fórmulas de Homebrew)"
echo "Revísalo (puedes borrar filas o corregir nombres y versiones) y súbelo con: sh subir_inventario.sh $SALIDA"

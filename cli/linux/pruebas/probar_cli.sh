#!/bin/sh
# VardianSec · Pruebas del comando vardiansec contra una API falsa en HTTPS (no toca el sistema; no hace falta root).
# Uso:  sh cli/linux/pruebas/probar_cli.sh
# Necesita: curl, openssl, python3. Usa el inventario_linux.sh del kit (../../kit_inventario).
set -u
AQUI=$(cd "$(dirname "$0")" && pwd); LINUX=$(dirname "$AQUI")
T=$(mktemp -d); PUERTO=$((20000 + $$ % 20000))
trap 'kill $SRV 2>/dev/null; rm -rf "$T"' EXIT INT TERM
bien=0; mal=0
ok() { bien=$((bien + 1)); echo "  bien: $1"; }
ko() { mal=$((mal + 1)); echo "  MAL:  $1"; }
comprueba() { if eval "$2"; then ok "$1"; else ko "$1"; fi; }

# Instalación de prueba en $T/opt (el comando + el inventario del kit)
mkdir -p "$T/opt" "$T/api" "$T/bin"
cp "$LINUX/vardiansec" "$LINUX/desinstalar.sh" "$T/opt/"
INV="$LINUX/inventario_linux.sh"; [ -f "$INV" ] || INV="$LINUX/../../kit_inventario/inventario_linux.sh"
cp "$INV" "$T/opt/inventario_linux.sh"
chmod +x "$T/opt/vardiansec" "$T/opt/desinstalar.sh" "$T/opt/inventario_linux.sh"   # por si el repositorio no guarda el permiso de ejecución
export VARDIANSEC_LIB="$T/opt" VARDIANSEC_CONF="$T/etc/config" VARDIANSEC_ESTADO="$T/estado" VARDIANSEC_ESPERA=0
V="$T/opt/vardiansec"

# curl espía: apunta sus argumentos para comprobar que la clave nunca va en la línea de comandos
REAL=$(command -v curl)
printf '#!/bin/sh\nprintf "%%s\\n" "$*" >> "%s/argv_curl"\nexec "%s" "$@"\n' "$T" "$REAL" > "$T/bin/curl"; chmod +x "$T/bin/curl"
export PATH="$T/bin:$PATH"

openssl req -x509 -newkey rsa:2048 -nodes -days 1 -subj "/CN=localhost" -addext "subjectAltName=DNS:localhost" \
  -keyout "$T/clave.pem" -out "$T/cert.pem" >/dev/null 2>&1
python3 "$AQUI/api_falsa.py" "$PUERTO" "$T/cert.pem" "$T/clave.pem" "$T/api" & SRV=$!
sleep 1
URL="https://localhost:$PUERTO"; CLAVE=$(printf 'a%.0s' $(seq 64))
pide() { if [ -f "$T/api/peticiones.jsonl" ]; then wc -l < "$T/api/peticiones.jsonl" | tr -d " "; else echo 0; fi; }
respuestas() { printf '%s\n' "$@" > "$T/api/respuestas"; }

echo "1. Configurar"
comprueba "rechaza http://" "! echo $CLAVE | $V configurar --url http://localhost:$PUERTO --clave-stdin --ca $T/cert.pem >/dev/null 2>&1"
comprueba "rechaza una clave corta" "! echo corta | $V configurar --url $URL --clave-stdin --ca $T/cert.pem >/dev/null 2>&1"
comprueba "rechaza un nombre de equipo raro" "! echo $CLAVE | $V configurar --url $URL --clave-stdin --equipo 'a b' >/dev/null 2>&1"
comprueba "--clave-stdin sin --url da error" "! echo $CLAVE | $V configurar --clave-stdin >/dev/null 2>&1"
comprueba "configura sin --ca ni --proxy" "echo $CLAVE | $V configurar --url $URL --clave-stdin --equipo servidor-1 >/dev/null && ! grep -q '^CA=' $T/etc/config"
comprueba "guarda el proxy" "echo $CLAVE | $V configurar --url $URL --clave-stdin --equipo servidor-1 --proxy http://proxy.local:3128 >/dev/null && grep -qx 'PROXY=http://proxy.local:3128' $T/etc/config"
comprueba "configura sin preguntas" "echo $CLAVE | $V configurar --url $URL/ --clave-stdin --equipo servidor-1 --ca $T/cert.pem >/dev/null"
comprueba "config con permisos 600" "[ \"\$(stat -c %a $T/etc/config)\" = 600 ]"
comprueba "quita la barra final de la URL" "grep -qx 'URL=$URL' $T/etc/config"
comprueba "acepta la clave pegada como 'X-API-Key: …'" "echo 'X-API-Key: $CLAVE' | $V configurar --url $URL --clave-stdin --equipo servidor-1 --ca $T/cert.pem >/dev/null && grep -qx 'CLAVE=$CLAVE' $T/etc/config"

echo "2. Ver (sin enviar)"
antes=$(pide)
out=$($V ver 2>&1)
comprueba "muestra el inventario" "printf '%s' \"\$out\" | grep -q 'programas (no se ha enviado nada)'"
comprueba "no envía nada" "[ \"\$(pide)\" = \"$antes\" ]"
$V ver "$T/inv.csv" >/dev/null 2>&1
comprueba "guarda el CSV con cabecera del kit" "head -1 $T/inv.csv | grep -qx 'software,version,purl,origen'"

echo "3. Enviar"
respuestas 200
comprueba "envío bueno" "$V enviar >/dev/null 2>&1"
ult=$(tail -1 "$T/api/peticiones.jsonl")
comprueba "ruta inventory con sync y source" "printf '%s' '$ult' | grep -q '\"ruta\": \"/v1/inventory?mode=sync&source=servidor-1&os=linux'"
comprueba "lleva X-API-Key" "printf '%s' '$ult' | grep -qi '\"x-api-key\": \"$CLAVE\"'"
comprueba "lleva content-type text/csv" "printf '%s' '$ult' | grep -qi '\"content-type\": \"text/csv\"'"
comprueba "el cuerpo es el CSV del kit" "printf '%s' '$ult' | grep -q 'software,version,purl,origen'"
if command -v dpkg-query >/dev/null 2>&1 || command -v rpm >/dev/null 2>&1; then
  comprueba "los purl de paquetes llevan distro= (OSV)" "printf '%s' '$ult' | grep -q 'distro='"
fi
comprueba "la clave nunca va en los argumentos de curl" "! grep -q $CLAVE $T/argv_curl"
comprueba "solo https (--proto =https)" "grep -q -- '--proto =https' $T/argv_curl"
comprueba "apunta el total" "[ -s $T/estado/ultimo_total ] && [ -s $T/estado/ultimo_ok ]"
comprueba "registro OK" "tail -1 $T/estado/vardiansec.log | grep -q 'OK equipo servidor-1'"

echo "4. Protecciones"
n=$(cat "$T/estado/ultimo_total"); echo $((n * 3)) > "$T/estado/ultimo_total"; antes=$(pide)
comprueba "no sube con menos de la mitad que la vez anterior" "! $V enviar >/dev/null 2>&1 && [ \"\$(pide)\" = \"$antes\" ]"
comprueba "con --forzar sí sube" "$V enviar --forzar >/dev/null 2>&1"
antes=$(pide)
comprueba "--si-toca no envía si hubo uno hace menos de 20 h" "$V enviar --si-toca >/dev/null 2>&1 && [ \"\$(pide)\" = \"$antes\" ]"
echo $(( $(date +%s) - 90000 )) > "$T/estado/ultimo_ok"
comprueba "--si-toca envía si hace más de 20 h" "$V enviar --si-toca >/dev/null 2>&1 && [ \"\$(pide)\" = \"$((antes + 1))\" ]"
comprueba "--programado no escribe nada en pantalla" "[ -z \"\$($V enviar --programado 2>/dev/null)\" ]"

echo "5. Reintentos y errores"
respuestas 503 409 200; antes=$(pide)
comprueba "503 y 409, luego 200: sube al 3.er intento" "$V enviar >/dev/null 2>&1 && [ \"\$(pide)\" = \"$((antes + 3))\" ]"
respuestas 429 200; antes=$(pide)
comprueba "429 respeta retry_after y reintenta" "$V enviar >/dev/null 2>&1 && [ \"\$(pide)\" = \"$((antes + 2))\" ]"
respuestas 503; antes=$(pide)
comprueba "503 siempre: se rinde tras 4 intentos" "! $V enviar >/dev/null 2>&1 && [ \"\$(pide)\" = \"$((antes + 4))\" ]"
respuestas 422; antes=$(pide)
comprueba "422 no se reintenta" "! $V enviar >/dev/null 2>&1 && [ \"\$(pide)\" = \"$((antes + 1))\" ]"
respuestas 4031
out=$($V enviar 2>&1)
comprueba "403 limit_reached explica el límite del plan, no la clave" "printf '%s' \"\$out\" | grep -q 'plan no admite' && printf '%s' \"\$out\" | grep -q 'allows up to 2' && ! printf '%s' \"\$out\" | grep -q 'clave no válida'"
respuestas 4032
out=$($V enviar 2>&1)
comprueba "403 otro_equipo: mensaje propio y el de la API" "printf '%s' \"\$out\" | grep -q 'ya está en uso en otro equipo; pide una nueva desde tu cuenta' && printf '%s' \"\$out\" | grep -q 'another computer (test)'"
respuestas 4131
out=$($V enviar 2>&1)
comprueba "413: enseña el message de la API" "printf '%s' \"\$out\" | grep -q '413: Inventory too large (test).'"
respuestas 4221; antes=$(pide)
out=$($V enviar 2>&1)
comprueba "422 invalid_source: enseña el message y no reintenta" "printf '%s' \"\$out\" | grep -q '422 (invalid_source): source is not valid (test).' && [ \"\$(pide)\" = \"$((antes + 1))\" ]"
respuestas 4222
out=$($V enviar 2>&1)
comprueba "422 empty: enseña el message" "printf '%s' \"\$out\" | grep -q '422 (empty): The inventory is empty (test).'"
respuestas 4291 200; antes=$(pide)
comprueba "429 respeta la cabecera Retry-After (2 s) y reintenta" "$V enviar >/dev/null 2>&1 && [ \"\$(pide)\" = \"$((antes + 2))\" ] && grep -q 'respuesta 429 (intento 1); reintento en 2 s' $T/estado/vardiansec.log"
respuestas 200; antes=$(pide)
sed -i "s|^URL=.*|URL=$URL/mi-cuenta/cli|" "$T/etc/config"
comprueba "URL con ruta: se le añade /v1/inventory" "$V enviar --forzar >/dev/null 2>&1 && tail -1 $T/api/peticiones.jsonl | grep -q '\"ruta\": \"/mi-cuenta/cli/v1/inventory?mode=sync&source=servidor-1'"
echo $CLAVE | $V configurar --url "$URL/mi-cuenta/cli/" --clave-stdin --equipo servidor-1 --ca "$T/cert.pem" >/dev/null 2>&1
comprueba "URL con ruta y barra final: se quita la barra" "grep -qx 'URL=$URL/mi-cuenta/cli' $T/etc/config"
sed -i "s|^URL=.*|URL=$URL|" "$T/etc/config"
respuestas 200
sed -i "s/^CLAVE=.*/CLAVE=$(printf 'b%.0s' $(seq 64))/" "$T/etc/config"
out=$($V enviar 2>&1)
respuestas 200
comprueba "401: dirección o clave, sin decir cuál" "printf '%s' \"\$out\" | grep -q 'no acepta esta dirección o esta clave' && ! printf '%s' \"\$out\" | grep -q 'clave no válida'"
sed -i "s/^CLAVE=.*/CLAVE=$CLAVE/; s|^URL=.*|URL=https://localhost:1|" "$T/etc/config"
out=$($V enviar 2>&1)
comprueba "sin conexión: lo explica" "printf '%s' \"\$out\" | grep -q 'Hay conexión con la API'"
sed -i "s|^URL=.*|URL=$URL|" "$T/etc/config"
sed -i '/^CA=/d' "$T/etc/config"
comprueba "sin el certificado propio no se fía del servidor" "! $V enviar >/dev/null 2>&1"
echo "CA=$T/cert.pem" >> "$T/etc/config"
mv "$T/opt/inventario_linux.sh" "$T/opt/x"; out=$($V enviar 2>&1); mv "$T/opt/x" "$T/opt/inventario_linux.sh"
comprueba "sin inventario_linux.sh avisa" "printf '%s' \"\$out\" | grep -q 'no encuentro'"

echo "6. macOS (con un inventario_mac.sh falso: aquí no hay Mac)"
cat > "$T/opt/inventario_mac.sh" <<'FIN'
#!/bin/sh
printf '%s\n' "$*" > "$(dirname "$0")/args_mac"
{ echo 'software,version,fabricante,origen,purl'; echo 'macOS,14.6.1,Apple,sistema,'; echo 'Firefox,132.0,mozilla,app,pkg:generic/mozilla/Firefox@132.0?bundle_id=org.mozilla.firefox'; echo 'openssl@3,3.3.2,,brew,pkg:brew/openssl%403@3.3.2'; } > "$1"
FIN
respuestas 200; antes=$(pide)
out=$(VARDIANSEC_SO=Darwin $V ver --sin-brew --sin-contenedores 2>&1)
comprueba "en macOS usa inventario_mac.sh" "printf '%s' \"\$out\" | grep -q '3 programas'"
comprueba "en macOS cuenta por la columna origen" "printf '%s' \"\$out\" | grep -q '1  app' && printf '%s' \"\$out\" | grep -q '1  brew'"
comprueba "en macOS pasa --sin-brew y no --sin-contenedores" "grep -q -- '--sin-brew' $T/opt/args_mac && ! grep -q -- '--sin-contenedores' $T/opt/args_mac"
echo 0 > "$T/estado/ultimo_total"
comprueba "en macOS envía (200)" "VARDIANSEC_SO=Darwin $V enviar --forzar >/dev/null 2>&1 && [ \"\$(pide)\" = \"$((antes + 1))\" ]"
comprueba "en macOS el user-agent dice macos" "tail -1 $T/api/peticiones.jsonl | grep -q 'vardiansec-cli/[0-9.]* (macos)'"
out=$($V ver --sin-brew 2>&1)
comprueba "en Linux --sin-brew se ignora" "printf '%s' \"\$out\" | grep -q 'programas (no se ha enviado nada)'"

echo "7. Estado y ayuda"
out=$($V estado 2>&1)
comprueba "estado enseña la API y oculta la clave" "printf '%s' \"\$out\" | grep -q 'API:     $URL' && ! printf '%s' \"\$out\" | grep -q $CLAVE"
comprueba "ayuda" "$V ayuda | grep -q 'vardiansec configurar'"
comprueba "orden desconocida da error" "! $V nada >/dev/null 2>&1"

echo; echo "Resultado: $bien bien, $mal mal"
[ "$mal" = 0 ]

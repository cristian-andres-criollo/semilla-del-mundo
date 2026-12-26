#!/usr/bin/env bash
# Prueba de la red de la Semilla (S29, especificacion/red.md) con servidores reales en Rust y el juego de Godot.
# - Un Nexus índice (--indice) y dos Semillas de dueños distintos que NO se conocen entre sí («pradera», con un mundo,
#   y «montana»): cada una se anuncia sola en el índice (la parte "red" de su federacion.json).
# - Una tercera que dice ser «pradera» con otro certificado: el índice no la deja reemplazarla.
# - El índice revisa las Semillas cada 2 s: cuando «montana» se apaga, baja su reputación y queda fuera de línea.
# - Un jugador reporta una Semilla; otro explora la red desde el juego (--explorar=URL del índice) y entra a un mundo
#   de «pradera» con el certificado que da la red.
# Uso (desde la carpeta semilla):
#   bash pruebas/prueba_red_semilla.sh
#   GODOT=/ruta/a/godot CARDINAL=... NEXUS_RUST=... bash pruebas/prueba_red_semilla.sh
set -u

GODOT="${GODOT:-godot}"
CARDINAL="${CARDINAL:-../servidor/target/release/semilla-cardinal}"
NEXUS_RUST="${NEXUS_RUST:-../servidor/target/release/semilla-nexus}"
PYTHON="$(command -v python3 || command -v python)"
TMP="$(mktemp -d)"
fallos=0

ruta() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else echo "$1"; fi; }
comprobar() {  # comprobar <archivo> <patrón> <descripción>
	if grep -qE "$2" "$1" 2>/dev/null; then echo "  OK    $3"; else echo "  FALLO $3"; fallos=$((fallos + 1)); fi
}
pedir() {  # pedir <cert> <url> [cuerpo]
	"$PYTHON" -I - "$@" <<'PY'
import ssl, sys, urllib.request
cert, url = sys.argv[1], sys.argv[2]
cuerpo = sys.argv[3].encode() if len(sys.argv) > 3 and sys.argv[3] else None
ctx = ssl.create_default_context(cafile=cert)
ctx.check_hostname = False
pedido = urllib.request.Request(url, data=cuerpo, headers={"Content-Type": "application/json"}, method="POST" if cuerpo else "GET")
try:
    with urllib.request.build_opener(urllib.request.HTTPSHandler(context=ctx), urllib.request.ProxyHandler({})).open(pedido, timeout=5) as r:
        print(r.status, r.read().decode())
except urllib.error.HTTPError as e:
    print(e.code, e.read().decode())
PY
}

if [ ! -x "$NEXUS_RUST" ] || [ ! -x "$CARDINAL" ]; then
	echo "OMITIDO: compila los servidores de Rust (cd servidor && cargo build --release)"
	exit 0
fi
echo "Prueba de la red de la Semilla (registros en $TMP)"
for base in indice nexus_a nexus_b nexus_falsa mundo_a; do
	"$CARDINAL" --crear-certificado="$TMP/$base" >/dev/null 2>&1
done
red() {  # red <carpeta> <id> <nombre> <puerto propio>
	mkdir -p "$TMP/$1"
	cat >"$TMP/$1/federacion.json" <<JSON
{"id": "$2", "nombre": "$3", "publico": true, "semillas": [],
 "red": {"indice": "https://127.0.0.1:7850", "cert": "$TMP/indice.crt", "url_publica": "https://127.0.0.1:$4"}}
JSON
}
nexus() {  # nexus <log> <puerto> <carpeta> <base del certificado> [opciones...]
	local log="$1" puerto="$2" carpeta="$3" base="$4"; shift 4
	timeout 40 "$NEXUS_RUST" --puerto-nexus="$puerto" --nexus="$TMP/$carpeta" --nexus-clave="clave-de-$base" \
		--nexus-cert="$TMP/$base.crt" --nexus-llave="$TMP/$base.key" --red-cada=2 "$@" >"$log" 2>&1 &
	echo $!
}
red pradera pradera "La Pradera" 7851
red montana montana "La Montaña" 7852
red falsa pradera "La Pradera de verdad" 7853
nexus "$TMP/indice.log" 7850 indice indice --indice >/dev/null
sleep 1
nexus "$TMP/pradera.log" 7851 pradera nexus_a >/dev/null
montana=$(nexus "$TMP/montana.log" 7852 montana nexus_b)
sleep 1
timeout 36 "$CARDINAL" --mundo=pruebas/federacion_a.seed --puerto=7854 --nexus=https://127.0.0.1:7851 \
	--nexus-cert="$TMP/nexus_a.crt" --nexus-clave=clave-de-nexus_a --cardinal="$TMP/cardinal_a" \
	--cert="$TMP/mundo_a.crt" --llave="$TMP/mundo_a.key" >"$TMP/mundo_a.log" 2>&1 &
sleep 4
nexus "$TMP/falsa.log" 7853 falsa nexus_falsa >/dev/null
sleep 5
pedir "$TMP/indice.crt" https://127.0.0.1:7850/red >"$TMP/red1.txt"
kill -TERM "$montana" 2>/dev/null
sleep 7
pedir "$TMP/indice.crt" https://127.0.0.1:7850/red >"$TMP/red2.txt"
pedir "$TMP/indice.crt" https://127.0.0.1:7850/red/reportar '{"semilla": "pradera", "motivo": "prueba"}' >"$TMP/reporte1.txt"
pedir "$TMP/indice.crt" https://127.0.0.1:7850/red/reportar '{"semilla": "pradera", "motivo": "otra vez"}' >"$TMP/reporte2.txt"
pedir "$TMP/indice.crt" https://127.0.0.1:7850/red/anunciar '{"url": "https://127.0.0.1:7999", "cert": ""}' >"$TMP/anuncio_falso.txt"
timeout 25 "$GODOT" --headless --path . -- --explorar=https://127.0.0.1:7850 --directorio-cert="$(ruta "$TMP/indice.crt")" \
	--explorar-entrar=federacion_a@pradera --nombre=Exploradora --contrasena=clave123 --diagnostico --salir-tras=8 \
	--avatares="$(ruta "$TMP/av")" >"$TMP/exploradora.log" 2>&1
wait 2>/dev/null

echo "Anunciarse en la red:"
comprobar "$TMP/indice.log" "Este Nexus es un índice de la red de la Semilla" "el índice arranca"
comprobar "$TMP/pradera.log" "\[Red\] Anunciada en la red \(https://127.0.0.1:7850\)" "«pradera» se anuncia sola"
comprobar "$TMP/montana.log" "\[Red\] Anunciada en la red" "«montana» también, sin conocer a «pradera»"
comprobar "$TMP/falsa.log" "No se pudo anunciar .*Ya hay en la red una Semilla «pradera» con otro certificado" "una Semilla falsa con el mismo id no la reemplaza"
comprobar "$TMP/anuncio_falso.txt" '"ok":false.*No se pudo leer el directorio de tu Semilla' "una dirección que no responde no entra"
echo "La lista de la red:"
comprobar "$TMP/red1.txt" '^200 .*"formato":"semilla-red"' "GET /red da la red"
comprobar "$TMP/red1.txt" '"id":"pradera".*"url":"https://127.0.0.1:7851"' "con «pradera» en su dirección verdadera"
comprobar "$TMP/red1.txt" '"destino":"federacion_a@pradera"' "y sus mundos"
comprobar "$TMP/red1.txt" '"id":"montana".*"en_linea":true' "y «montana» en línea"
comprobar "$TMP/red2.txt" '"id":"pradera".*"reputacion":([1-9][0-9]*).*"id":"montana".*"en_linea":false' "al apagarse, «montana» queda fuera de línea y detrás de «pradera»"
comprobar "$TMP/reporte1.txt" '"ok":true' "un jugador puede reportar una Semilla"
comprobar "$TMP/reporte2.txt" '"ok":false.*Ya reportaste' "una vez por semana"
echo "Explorar la red desde el juego:"
comprobar "$TMP/exploradora.log" "\[Directorio\] Pidiendo la red de la Semilla" "el juego pide la red al índice"
comprobar "$TMP/exploradora.log" "\(federacion_a@pradera\) en «La Pradera», 127.0.0.1:7854, .*reputación [0-9]+/100" "ve el mundo de «pradera» con su reputación"
comprobar "$TMP/exploradora.log" "\[Aviso\] (¡Bienvenido a la Semilla|Bienvenido de vuelta a .*), Exploradora" "y entra en él con el certificado que da la red"
echo "RESULTADO: $([ $fallos -eq 0 ] && echo "TODO BIEN" || echo "HAY FALLOS") ($fallos fallos)"
exit $fallos

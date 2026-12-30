#!/usr/bin/env bash
# Prueba de los viajes abiertos (especificacion/red.md, «Viajar sin conocerse»): dos Semillas de dueños distintos que
# NO acordaron ninguna clave («pradera» y «montana») solo se anuncian en un índice de la red. Una jugadora cruza el
# portal de «pradera» a un mundo de «montana» y vuelve, con su pasaporte; cada Nexus comprueba con el otro (en la
# dirección y con el certificado de la red) el boleto de un solo uso. Una Semilla que se hace pasar por otra o que no
# está en la red no puede mandar a nadie. Servidores de Rust y el juego de Godot.
# Uso (desde la carpeta semilla):
#   bash pruebas/prueba_viaje_abierto.sh
set -u

GODOT="${GODOT:-godot}"
CARDINAL="${CARDINAL:-../servidor/target/release/semilla-cardinal}"
NEXUS_RUST="${NEXUS_RUST:-../servidor/target/release/semilla-nexus}"
PYTHON="$(command -v python3 || command -v python)"
TMP="$(mktemp -d)"
DURACION=34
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
    with urllib.request.build_opener(urllib.request.HTTPSHandler(context=ctx), urllib.request.ProxyHandler({})).open(pedido, timeout=8) as r:
        print(r.status, r.read().decode())
except urllib.error.HTTPError as e:
    print(e.code, e.read().decode())
PY
}

if [ ! -x "$NEXUS_RUST" ] || [ ! -x "$CARDINAL" ]; then
	echo "OMITIDO: compila los servidores de Rust (cd servidor && cargo build --release)"
	exit 0
fi
echo "Prueba de los viajes abiertos por la red (registros en $TMP)"
for base in indice nexus_a nexus_b mundo_a mundo_b; do
	"$CARDINAL" --crear-certificado="$TMP/$base" >/dev/null 2>&1
done
semilla() {  # semilla <carpeta> <id> <nombre> <puerto>
	mkdir -p "$TMP/$1"
	cat >"$TMP/$1/federacion.json" <<JSON
{"id": "$2", "nombre": "$3", "publico": true, "semillas": [],
 "red": {"indice": "https://127.0.0.1:7860", "cert": "$TMP/indice.crt", "url_publica": "https://127.0.0.1:$4"}}
JSON
}
semilla pradera pradera "La Pradera" 7861
semilla montana montana "La Montaña" 7862
nexus() {  # nexus <log> <puerto> <carpeta> <base del certificado> [opciones]
	local log="$1" puerto="$2" carpeta="$3" base="$4"; shift 4
	timeout $((DURACION + 14)) "$NEXUS_RUST" --puerto-nexus="$puerto" --nexus="$TMP/$carpeta" --nexus-clave="clave-de-$base" \
		--nexus-cert="$TMP/$base.crt" --nexus-llave="$TMP/$base.key" --red-cada=3 "$@" >"$log" 2>&1 &
}
mundo() {  # mundo <log> <mundo> <puerto> <puerto del Nexus> <Nexus> <certificado del mundo>
	timeout $((DURACION + 10)) "$CARDINAL" --mundo="pruebas/$2.seed" --puerto="$3" --nexus="https://127.0.0.1:$4" \
		--nexus-cert="$TMP/$5.crt" --nexus-clave="clave-de-$5" --cardinal="$TMP/cardinal_$2" \
		--cert="$TMP/$6.crt" --llave="$TMP/$6.key" >"$1" 2>&1 &
}
nexus "$TMP/indice.log" 7860 indice indice --indice
sleep 1
nexus "$TMP/nexus_pradera.log" 7861 pradera nexus_a
nexus "$TMP/nexus_montana.log" 7862 montana nexus_b
sleep 1
mundo "$TMP/pradera.log" federacion_a 7863 7861 nexus_a mundo_a
mundo "$TMP/montana.log" federacion_b 7864 7862 nexus_b mundo_b
sleep 4
timeout "$DURACION" "$GODOT" --headless --path . -- --join=127.0.0.1 --puerto=7863 --nombre=Viajera --bot=portal --diagnostico \
	--cert-servidor="$(ruta "$TMP/mundo_a.crt")" --contrasena=clave123 --avatares="$(ruta "$TMP/av")" >"$TMP/viajera.log" 2>&1 &
sleep 4
# Alguien que se hace pasar por «pradera» con un boleto inventado, y una Semilla que no está en la red.
pedir "$TMP/nexus_b.crt" https://127.0.0.1:7862/federacion/abierta/llegada \
	'{"origen": "pradera", "boleto": "inventado", "mundo": "federacion_b", "personaje": {"formato": "semilla-personaje", "nombre": "Intrusa", "nivel": 99}}' >"$TMP/intrusa.txt"
pedir "$TMP/nexus_b.crt" https://127.0.0.1:7862/federacion/abierta/llegada '{"origen": "fantasma", "boleto": "x", "mundo": "federacion_b"}' >"$TMP/fantasma.txt"
pedir "$TMP/nexus_a.crt" https://127.0.0.1:7861/federacion/abierta/boleto '{"boleto": "inventado", "para": "montana"}' >"$TMP/boleto_falso.txt"
wait

echo "Sin conocerse, solo por la red:"
comprobar "$TMP/nexus_pradera.log" "Semillas amigas: ninguna" "«pradera» no tiene ninguna Semilla amiga (ninguna clave)"
comprobar "$TMP/nexus_pradera.log" "\[Red\] Anunciada en la red" "y está en la red"
echo "El viaje de ida:"
comprobar "$TMP/nexus_pradera.log" "'Viajera' viaja de 'federacion_a' a 'federacion_b' en «montana» \(viaje abierto por la red\)" "el portal la manda a «montana» por la red"
comprobar "$TMP/nexus_montana.log" "\[Red\] Viaje abierto desde «pradera» \(boleto comprobado con su Nexus\)" "«montana» comprueba el boleto con el Nexus de «pradera»"
comprobar "$TMP/nexus_montana.log" "Llega 'Viajera', visitante de «pradera» \(confianza: pasaporte\)" "y la recibe como visitante (confianza: pasaporte)"
comprobar "$TMP/montana.log" "Viajera llegó desde 'federacion_a@pradera'" "entra con el pase de viaje"
echo "El viaje de vuelta:"
comprobar "$TMP/nexus_montana.log" "'Viajera' viaja de 'federacion_b' a 'federacion_a' en «pradera» \(viaje abierto por la red\)" "vuelve por el portal de «montana»"
comprobar "$TMP/nexus_pradera.log" "'Viajera' vuelve de «montana» \(confianza: pasaporte\)" "«pradera» la recibe de vuelta"
comprobar "$TMP/pradera/personajes/viajera.json" '"federacion_b"' "con el pasaporte del mundo de la otra Semilla"
echo "Nadie se hace pasar por otra Semilla:"
comprobar "$TMP/intrusa.txt" '^401 .*no reconoce ese boleto' "un boleto inventado en nombre de «pradera» se rechaza"
comprobar "$TMP/fantasma.txt" '^401 .*no está en la red' "una Semilla que no está en la red no puede mandar a nadie"
comprobar "$TMP/boleto_falso.txt" '"ok":false' "y un boleto que «pradera» no dio no vale"
if [ -f "$TMP/montana/personajes/intrusa.json" ]; then echo "  FALLO la intrusa quedó guardada"; fallos=$((fallos + 1)); else echo "  OK    la intrusa no quedó guardada"; fi
echo "RESULTADO: $([ $fallos -eq 0 ] && echo "TODO BIEN" || echo "HAY FALLOS") ($fallos fallos)"
exit $fallos

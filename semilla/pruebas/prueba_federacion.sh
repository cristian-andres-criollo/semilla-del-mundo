#!/usr/bin/env bash
# Prueba de la federación («Seed Nexus»): dos Semillas de dueños distintos
# (cada una con su Nexus, sus certificados y su clave) conectadas por una
# clave del par. Un jugador de Godot cruza el portal de «La Pradera» a «La
# Montaña» como visitante (con un pase de viaje y el certificado del mundo de
# destino) y vuelve a casa con su pasaporte. Servidores de Rust.
# Uso (desde la carpeta semilla):
#   bash pruebas/prueba_federacion.sh
#   GODOT=... CARDINAL=... NEXUS_RUST=... bash pruebas/prueba_federacion.sh
set -u

GODOT="${GODOT:-godot}"
CARDINAL="${CARDINAL:-../servidor/target/release/semilla-cardinal}"
NEXUS_RUST="${NEXUS_RUST:-../servidor/target/release/semilla-nexus}"
PYTHON="$(command -v python3 || command -v python)"
TMP="$(mktemp -d)"
DURACION=34
CLAVE_PAR="clave-del-par-pradera-montana"
fallos=0

ruta() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else echo "$1"; fi; }

comprobar() {  # comprobar <archivo> <patrón> <descripción>
	if grep -qE "$2" "$1" 2>/dev/null; then
		echo "  OK    $3"
	else
		echo "  FALLO $3"
		fallos=$((fallos + 1))
	fi
}

# Pedido a un Nexus verificando su certificado (el CN es "semilla", no la IP).
pedir() {  # pedir <cert> <url> [cuerpo] [cabeceras JSON]
	"$PYTHON" -I - "$@" <<'EOF'
import json, ssl, sys, urllib.request
cert, url = sys.argv[1], sys.argv[2]
cuerpo = sys.argv[3].encode() if len(sys.argv) > 3 and sys.argv[3] else None
cabeceras = json.loads(sys.argv[4]) if len(sys.argv) > 4 else {}
ctx = ssl.create_default_context(cafile=cert)
ctx.check_hostname = False
pedido = urllib.request.Request(url, data=cuerpo, headers={"Content-Type": "application/json", **cabeceras},
                                method="POST" if cuerpo else "GET")
try:
    with urllib.request.build_opener(urllib.request.HTTPSHandler(context=ctx), urllib.request.ProxyHandler({})).open(pedido, timeout=5) as r:
        print(r.status, r.read().decode())
except urllib.error.HTTPError as e:
    print(e.code, e.read().decode())
EOF
}

echo "Prueba de la federación (Godot: $GODOT, registros en $TMP)"
for base in nexus_a nexus_b mundo_a mundo_b; do
	"$CARDINAL" --crear-certificado="$TMP/$base" >/dev/null 2>&1
done
mkdir -p "$TMP/pradera" "$TMP/montana"
cat >"$TMP/pradera/federacion.json" <<EOF
{"id": "pradera", "nombre": "La Pradera", "publico": true, "semillas": [
  {"id": "montana", "url": "https://127.0.0.1:7831", "cert": "$TMP/nexus_b.crt", "clave": "$CLAVE_PAR", "confianza": "pasaporte"}]}
EOF
cat >"$TMP/montana/federacion.json" <<EOF
{"id": "montana", "nombre": "La Montaña", "semillas": [
  {"id": "pradera", "url": "https://127.0.0.1:7830", "cert": "$TMP/nexus_a.crt", "clave": "$CLAVE_PAR", "confianza": "pasaporte"}]}
EOF
nexus() {  # nexus <log> <puerto> <carpeta> <base del certificado>
	timeout $((DURACION + 14)) "$NEXUS_RUST" --puerto-nexus="$2" --nexus="$3" --nexus-clave="clave-de-$4" \
		--nexus-cert="$TMP/$4.crt" --nexus-llave="$TMP/$4.key" >"$1" 2>&1 &
}
mundo() {  # mundo <log> <mundo> <puerto> <puerto del Nexus> <Nexus> <certificado del mundo>
	timeout $((DURACION + 10)) "$CARDINAL" --mundo="pruebas/$2.seed" --puerto="$3" --nexus="https://127.0.0.1:$4" \
		--nexus-cert="$TMP/$5.crt" --nexus-clave="clave-de-$5" --cardinal="$TMP/cardinal_$2" \
		--cert="$TMP/$6.crt" --llave="$TMP/$6.key" >"$1" 2>&1 &
}
nexus "$TMP/nexus_pradera.log" 7830 "$TMP/pradera" nexus_a
nexus "$TMP/nexus_montana.log" 7831 "$TMP/montana" nexus_b
nexus "$TMP/nexus_sola.log" 7834 "$TMP/sola" nexus_a  # una Semilla sin federación
sleep 1
mundo "$TMP/pradera.log" federacion_a 7832 7830 nexus_a mundo_a
mundo "$TMP/montana.log" federacion_b 7833 7831 nexus_b mundo_b
sleep 4
# La viajera solo confía en el certificado de SU mundo: el de la Montaña se lo da el viaje.
timeout "$DURACION" "$GODOT" --headless --path . -- --join=127.0.0.1 --puerto=7832 --nombre=Viajera --bot=portal --diagnostico \
	--cert-servidor="$(ruta "$TMP/mundo_a.crt")" --contrasena=clave123 --avatares="$(ruta "$TMP/av")" >"$TMP/viajera.log" 2>&1 &
# La exploradora solo confía en el Nexus de la Pradera: encuentra la Montaña en su
# directorio y entra directamente (crea allí su cuenta), con el certificado que da el directorio.
timeout "$DURACION" "$GODOT" --headless --path . -- --explorar=https://127.0.0.1:7830 --directorio-cert="$(ruta "$TMP/nexus_a.crt")" \
	--explorar-entrar=federacion_b@montana --nombre=Exploradora --contrasena=clave123 --diagnostico \
	--avatares="$(ruta "$TMP/av2")" >"$TMP/exploradora.log" 2>&1 &
sleep 6
pedir "$TMP/nexus_a.crt" https://127.0.0.1:7830/directorio >"$TMP/directorio.txt"
pedir "$TMP/nexus_a.crt" https://127.0.0.1:7834/directorio >"$TMP/directorio_privado.txt"
pedir "$TMP/nexus_a.crt" https://127.0.0.1:7830/federacion/llegada '{"personaje": {"formato": "semilla-personaje", "nombre": "Intrusa"}, "mundo": "federacion_a"}' \
	'{"X-Federacion-Origen": "montana", "X-Clave-Federacion": "una-clave-que-no-es-la-del-par"}' >"$TMP/intrusa.txt"
sleep $((DURACION - 6))
pedir "$TMP/nexus_b.crt" https://127.0.0.1:7831/entrar '{"nombre": "Viajera", "contrasena": "otra-clave", "mundo": "federacion_b"}' \
	'{"X-Clave-Nexus": "clave-de-nexus_b"}' >"$TMP/suplantar.txt"
wait

echo "Dos Semillas conectadas:"
comprobar "$TMP/nexus_pradera.log" "Esta Semilla es «La Pradera» \(pradera\)\. Semillas amigas: montana \(pasaporte\)" "cada Nexus conoce a su Semilla amiga"
comprobar "$TMP/directorio.txt" '^200 .*"formato":"semilla-directorio".*"destino":"federacion_a@pradera"' "el directorio público muestra sus mundos en línea"
comprobar "$TMP/directorio.txt" '"semillas":\[\{"id":"montana".*"destino":"federacion_b@montana"' "y los de sus Semillas amigas"
comprobar "$TMP/directorio.txt" '"cert":"-----BEGIN CERTIFICATE' "cada mundo con su certificado"
comprobar "$TMP/directorio_privado.txt" '^404' "una Semilla sin federación no publica nada"
comprobar "$TMP/intrusa.txt" '^401' "sin la clave del par no entra nadie"

echo "Explorar mundos desde el juego:"
comprobar "$TMP/exploradora.log" "\[Directorio\] 2 mundos en línea en 2 Semillas" "el juego lee el directorio (con las Semillas amigas)"
comprobar "$TMP/exploradora.log" "\[Directorio\]   Montaña federada \(federacion_b@montana\) en «La Montaña»" "y muestra los mundos de la otra Semilla"
comprobar "$TMP/exploradora.log" "Entrando en 'Montaña federada'" "elige un mundo de la lista"
comprobar "$TMP/montana.log" "Bienvenido a la Semilla, Exploradora" "y entra en él (verificado con el certificado del directorio)"

echo "El viaje de ida (visitante):"
comprobar "$TMP/pradera.log" "Viajera viaja a 'federacion_b@montana'" "el portal lleva a un mundo de otra Semilla"
comprobar "$TMP/nexus_pradera.log" "'Viajera' viaja de 'federacion_a' a 'federacion_b' en «montana»" "su Nexus la manda al de la Montaña"
comprobar "$TMP/nexus_montana.log" "Llega 'Viajera', visitante de «pradera» \(confianza: pasaporte\)" "la Montaña la recibe como visitante"
comprobar "$TMP/viajera.log" "con certificado de otra Semilla" "el cliente recibe el certificado del mundo de destino"
comprobar "$TMP/montana.log" "Viajera llegó desde 'federacion_a@pradera'" "entra con el pase de viaje (sin contraseña)"
comprobar "$TMP/suplantar.txt" '"ok":false.*visitante de la Semilla «pradera»' "nadie se hace pasar por la visitante con una contraseña"

echo "El viaje de vuelta (a casa, con el pasaporte):"
comprobar "$TMP/montana.log" "Viajera viaja a 'federacion_a@pradera'" "vuelve por el portal de la Montaña"
comprobar "$TMP/nexus_pradera.log" "'Viajera' vuelve de «montana» \(confianza: pasaporte\)" "su Nexus la recibe de vuelta"
comprobar "$TMP/pradera.log" "Viajera llegó desde 'federacion_b@montana'" "y entra de nuevo en su mundo"
comprobar "$TMP/pradera/personajes/viajera.json" '"federacion_b"' "su pasaporte recuerda el mundo de la otra Semilla"
comprobar "$TMP/montana/personajes/viajera.json" '"origen": "pradera"' "la Montaña recuerda que es visitante de la Pradera"

echo
if [ "$fallos" -eq 0 ]; then
	echo "RESULTADO: TODO BIEN (0 fallos)"
	exit 0
fi
echo "RESULTADO: HAY FALLOS ($fallos fallos)"
exit 1

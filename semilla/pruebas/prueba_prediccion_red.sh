#!/usr/bin/env bash
# Prueba de la predicción en el cliente (S23, especificacion/prediccion.md) con servidores reales.
# Mundo: pruebas/arena_prediccion.seed (con "juego": {"prediccion": true}).
# - Un cliente de Python (pruebas/cliente_prediccion.py) manda entradas numeradas y revisa los «yo».
# - Un bot de Godot que camina hacia +x se mueve por su cuenta (predicción) y se corrige con el servidor.
# Corre contra el servidor de Godot y, si está compilado, contra el Cardinal de Rust.
# Uso (desde la carpeta semilla):
#   bash pruebas/prueba_prediccion_red.sh
#   GODOT=/ruta/a/godot CARDINAL=../servidor/target/release/semilla-cardinal bash pruebas/prueba_prediccion_red.sh
set -u

GODOT="${GODOT:-godot}"
CARDINAL="${CARDINAL:-../servidor/target/release/semilla-cardinal}"
PYTHON="${PYTHON:-python3}"
TMP="$(mktemp -d)"
fallos=0

ruta() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else echo "$1"; fi; }

jugar() {  # jugar <nombre> <puerto> <servidor.log> <comando del servidor...>
	local nombre="$1" puerto="$2" log="$3"; shift 3
	"$@" >"$log" 2>&1 &
	local servidor=$!
	for _ in $(seq 1 120); do grep -q "en línea" "$log" 2>/dev/null && break; sleep 0.25; done
	timeout 30 "$GODOT" --headless --path . -- --join=127.0.0.1 --puerto="$puerto" --nombre=Andarin --contrasena=secreto1 \
		--cert-servidor="$(ruta "$TMP/mundo.crt")" --bot --diagnostico --salir-tras=8 >"$TMP/${nombre}_bot.log" 2>&1 &
	local b=$!
	timeout 30 "$PYTHON" -I pruebas/cliente_prediccion.py --puerto="$puerto" --cert="$TMP/mundo.crt" \
		--nombre=Veloz --contrasena=clave123 >"$TMP/${nombre}_python.log" 2>&1
	wait $b
	kill -TERM $servidor 2>/dev/null
	wait $servidor 2>/dev/null
}

revisar() {  # revisar <nombre> <servidor.log>
	local nombre="$1" log="$2" bot="$TMP/${1}_bot.log"
	sed 's/^/  /' "$TMP/${nombre}_python.log" | grep -E "OK|FALLO" | sed 's/\[Python\] //'
	fallos=$((fallos + $(grep -c "FALLO" "$TMP/${nombre}_python.log")))
	grep -q "\[Python\]" "$TMP/${nombre}_python.log" || { echo "  FALLO el cliente de Python no corrió"; fallos=$((fallos + 1)); }
	local ultima x sin
	ultima=$(grep "\[Prediccion\] Andarin" "$bot" | tail -1)
	x=$(echo "$ultima" | grep -oP 'POS\(\K-?[0-9.]+')
	sin=$(echo "$ultima" | grep -oP 'sin confirmar \K[0-9]+')
	if [ -n "$x" ] && awk "BEGIN{exit !($x > 10)}"; then echo "  OK    el bot de Godot se mueve por su cuenta (x = $x)"; else echo "  FALLO el bot de Godot se mueve por su cuenta (x = ${x:-?})"; fallos=$((fallos + 1)); fi
	if [ -n "$sin" ] && [ "$sin" -lt 30 ]; then echo "  OK    el servidor le va confirmando las entradas ($sin sin confirmar)"; else echo "  FALLO el servidor le va confirmando las entradas (${sin:-?} sin confirmar)"; fallos=$((fallos + 1)); fi
	echo "  ...   $ultima"
	if grep -q "SCRIPT ERROR" "$log" "$bot"; then
		echo "  FALLO hay errores de script"; fallos=$((fallos + 1))
	fi
}

echo "Prueba de la predicción en el cliente (registros en $TMP)"
timeout 120 "$GODOT" --headless --path . -- --crear-certificado="$(ruta "$TMP/mundo")" >"$TMP/certificado.log" 2>&1

echo "Servidor de Godot:"
jugar godot 8000 "$TMP/godot.log" timeout 40 "$GODOT" --headless --path . -- --server --mundo=res://pruebas/arena_prediccion.seed \
	--puerto=8000 --nexus="$(ruta "$TMP/nexus_g")" --cardinal="$(ruta "$TMP/cardinal_g")" \
	--cert="$(ruta "$TMP/mundo.crt")" --llave="$(ruta "$TMP/mundo.key")"
revisar godot "$TMP/godot.log"

if [ -x "$CARDINAL" ]; then
	echo "Cardinal de Rust:"
	jugar rust 8001 "$TMP/rust.log" timeout 40 "$CARDINAL" --mundo=pruebas/arena_prediccion.seed --puerto=8001 \
		--nexus="$TMP/nexus_r" --cardinal="$TMP/cardinal_r" --cert="$TMP/mundo.crt" --llave="$TMP/mundo.key"
	revisar rust "$TMP/rust.log"
else
	echo "Cardinal de Rust: OMITIDO (no está compilado en $CARDINAL)"
fi

echo "RESULTADO: $([ $fallos -eq 0 ] && echo "TODO BIEN" || echo "HAY FALLOS") ($fallos fallos)"
exit $fallos

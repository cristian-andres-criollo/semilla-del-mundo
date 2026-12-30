#!/usr/bin/env bash
# Prueba de la compensación del retraso al atacar (especificacion/prediccion.md) con servidores reales.
# Mundo: pruebas/arena_retroceso.seed (con predicción). Un cliente de Python (pruebas/cliente_retroceso.py) ataca a
# dos dianas que ya pasaron: a una diciendo cuándo la vio (le da), a la otra sin decirlo (no le da).
# Corre contra el servidor de Godot y, si está compilado, contra el Cardinal de Rust.
# Uso (desde la carpeta semilla):
#   bash pruebas/prueba_retroceso_red.sh
set -u

GODOT="${GODOT:-godot}"
CARDINAL="${CARDINAL:-../servidor/target/release/semilla-cardinal}"
PYTHON="${PYTHON:-python3}"
TMP="$(mktemp -d)"
fallos=0

ruta() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else echo "$1"; fi; }

jugar() {  # jugar <nombre> <puerto> <comando del servidor...>
	local nombre="$1" puerto="$2"; shift 2
	"$@" >"$TMP/${nombre}.log" 2>&1 &
	local servidor=$!
	for _ in $(seq 1 120); do grep -q "en línea" "$TMP/${nombre}.log" 2>/dev/null && break; sleep 0.25; done
	timeout 20 "$PYTHON" -I pruebas/cliente_retroceso.py --puerto="$puerto" --cert="$TMP/mundo.crt" >"$TMP/${nombre}_python.log" 2>&1
	kill -TERM $servidor 2>/dev/null
	wait $servidor 2>/dev/null
	sed 's/^/  /' "$TMP/${nombre}_python.log" | grep -E "OK|FALLO" | sed 's/\[Python\] //'
	fallos=$((fallos + $(grep -c "FALLO" "$TMP/${nombre}_python.log")))
	grep -q "\[Python\]" "$TMP/${nombre}_python.log" || { echo "  FALLO el cliente de Python no corrió"; tail -3 "$TMP/${nombre}_python.log"; fallos=$((fallos + 1)); }
	if grep -q "SCRIPT ERROR" "$TMP/${nombre}.log"; then echo "  FALLO hay errores de script"; fallos=$((fallos + 1)); fi
}

echo "Prueba de la compensación del retraso al atacar (registros en $TMP)"
timeout 120 "$GODOT" --headless --path . -- --crear-certificado="$(ruta "$TMP/mundo")" >"$TMP/certificado.log" 2>&1
echo "Servidor de Godot:"
jugar godot 8500 timeout 30 "$GODOT" --headless --path . -- --server --mundo=res://pruebas/arena_retroceso.seed --puerto=8500 \
	--nexus="$(ruta "$TMP/nexus_g")" --cardinal="$(ruta "$TMP/cardinal_g")" --cert="$(ruta "$TMP/mundo.crt")" --llave="$(ruta "$TMP/mundo.key")"
if [ -x "$CARDINAL" ]; then
	echo "Cardinal de Rust:"
	jugar rust 8501 timeout 30 "$CARDINAL" --mundo=pruebas/arena_retroceso.seed --puerto=8501 --nexus="$TMP/nexus_r" \
		--cardinal="$TMP/cardinal_r" --cert="$TMP/mundo.crt" --llave="$TMP/mundo.key"
else
	echo "Cardinal de Rust: OMITIDO (no está compilado en $CARDINAL)"
fi
echo "RESULTADO: $([ $fallos -eq 0 ] && echo "TODO BIEN" || echo "HAY FALLOS") ($fallos fallos)"
exit $fallos

#!/usr/bin/env bash
# Prueba del puente de sentidos (S30, especificacion/sentidos.md) con servidores reales y el juego de Godot.
# Un jugador de Godot entra con --puente=PUERTO; un dispositivo de mentira (pruebas/dispositivo_falso.py) se conecta
# por UDP, lo mueve hasta la lava, pide atacar y revisa que siente los golpes, la vida, la posición y los mensajes.
# Corre contra el servidor de Godot y, si está compilado, contra el Cardinal de Rust (el puente es del cliente).
# Uso (desde la carpeta semilla):
#   bash pruebas/prueba_sentidos_red.sh
set -u

GODOT="${GODOT:-godot}"
CARDINAL="${CARDINAL:-../servidor/target/release/semilla-cardinal}"
PYTHON="${PYTHON:-python3}"
TMP="$(mktemp -d)"
fallos=0

ruta() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else echo "$1"; fi; }
comprobar() {  # comprobar <archivo> <patrón> <descripción>
	if grep -qE "$2" "$1" 2>/dev/null; then echo "  OK    $3"; else echo "  FALLO $3"; fallos=$((fallos + 1)); fi
}

jugar() {  # jugar <nombre> <puerto> <puerto del puente> <comando del servidor...>
	local nombre="$1" puerto="$2" puente="$3"; shift 3
	"$@" >"$TMP/${nombre}_servidor.log" 2>&1 &
	local servidor=$!
	for _ in $(seq 1 120); do grep -q "en línea" "$TMP/${nombre}_servidor.log" 2>/dev/null && break; sleep 0.25; done
	timeout 30 "$GODOT" --headless --path . -- --join=127.0.0.1 --puerto="$puerto" --nombre=Sentidora --contrasena=secreto1 \
		--cert-servidor="$(ruta "$TMP/mundo.crt")" --puente="$puente" --diagnostico --salir-tras=13 >"$TMP/${nombre}_cliente.log" 2>&1 &
	local cliente=$!
	sleep 2
	timeout 20 "$PYTHON" -I pruebas/dispositivo_falso.py --puerto="$puente" --segundos=9 >"$TMP/${nombre}_dispositivo.log" 2>&1
	wait $cliente
	kill -TERM $servidor 2>/dev/null
	wait $servidor 2>/dev/null
	sed 's/^/  /' "$TMP/${nombre}_dispositivo.log" | grep -E "OK|FALLO" | sed 's/\[Dispositivo\] //'
	fallos=$((fallos + $(grep -c "FALLO" "$TMP/${nombre}_dispositivo.log")))
	grep -q "\[Dispositivo\]" "$TMP/${nombre}_dispositivo.log" || { echo "  FALLO el dispositivo no corrió"; fallos=$((fallos + 1)); }
	comprobar "$TMP/${nombre}_cliente.log" "\[Puente\] Esperando dispositivos en 127.0.0.1:$puente" "el juego abre el puente"
	comprobar "$TMP/${nombre}_cliente.log" "\[Puente\] Se conectó «falso»" "y ve llegar al dispositivo"
	if grep -q "SCRIPT ERROR" "$TMP/${nombre}_cliente.log" "$TMP/${nombre}_servidor.log"; then
		echo "  FALLO hay errores de script"; grep -m3 -A2 "SCRIPT ERROR" "$TMP/${nombre}_cliente.log"; fallos=$((fallos + 1))
	fi
}

echo "Prueba del puente de sentidos (registros en $TMP)"
timeout 120 "$GODOT" --headless --path . -- --crear-certificado="$(ruta "$TMP/mundo")" >"$TMP/certificado.log" 2>&1
echo "Servidor de Godot:"
jugar godot 8400 47810 timeout 40 "$GODOT" --headless --path . -- --server --mundo=res://pruebas/arena_puente.seed --puerto=8400 \
	--nexus="$(ruta "$TMP/nexus_g")" --cardinal="$(ruta "$TMP/cardinal_g")" --cert="$(ruta "$TMP/mundo.crt")" --llave="$(ruta "$TMP/mundo.key")"
if [ -x "$CARDINAL" ]; then
	echo "Cardinal de Rust:"
	jugar rust 8401 47811 timeout 40 "$CARDINAL" --mundo=pruebas/arena_puente.seed --puerto=8401 --nexus="$TMP/nexus_r" \
		--cardinal="$TMP/cardinal_r" --cert="$TMP/mundo.crt" --llave="$TMP/mundo.key"
else
	echo "Cardinal de Rust: OMITIDO (no está compilado en $CARDINAL)"
fi
echo "RESULTADO: $([ $fallos -eq 0 ] && echo "TODO BIEN" || echo "HAY FALLOS") ($fallos fallos)"
exit $fallos

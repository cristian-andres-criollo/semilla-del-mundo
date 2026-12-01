#!/usr/bin/env bash
# Prueba del terreno en el juego: un mundo con una colina donde aparecen los jugadores.
# El jugador debe quedar parado sobre la colina (no atravesarla), con el servidor de
# Godot y con el de Rust (que calcula la misma altura).
# Uso (desde la carpeta semilla): bash pruebas/prueba_terreno.sh
set -u
cd "$(dirname "$0")/.."
GODOT="${GODOT:-godot}"
CARDINAL="${CARDINAL:-../servidor/target/release/semilla-cardinal}"
TMP="$(mktemp -d)"
fallos=0
comprobar() {  # comprobar <archivo> <patrón> <descripción>
	if grep -qE "$2" "$1"; then echo "  OK    $3"; else echo "  FALLO $3 (ver $1)"; fallos=$((fallos + 1)); fi
}
echo "Prueba del terreno (registros en $TMP)"
timeout 30 "$GODOT" --headless --path . -- --server --mundo=res://pruebas/arena_terreno.seed --puerto=7971 --nexus="$TMP/n1" >"$TMP/godot_servidor.log" 2>&1 &
if [ -x "$CARDINAL" ]; then
	CARDINAL="$(realpath "$CARDINAL")"; MUNDO="$(realpath pruebas/arena_terreno.seed)"
	(cd "$TMP" && timeout 30 "$CARDINAL" --mundo="$MUNDO" --puerto=7972 --nexus="$TMP/n2" >"$TMP/rust_servidor.log" 2>&1 &)
fi
sleep 5
timeout 16 "$GODOT" --headless --path . -- --join=127.0.0.1 --puerto=7971 --nombre=Montanera --contrasena=clave123 --bot=quieto --diagnostico >"$TMP/godot_cliente.log" 2>&1 &
if [ -x "$CARDINAL" ]; then
	timeout 16 "$GODOT" --headless --path . -- --join=127.0.0.1 --puerto=7972 --nombre=Montanera --contrasena=clave123 \
		--cert-servidor="$TMP/tls/mundo.crt" --bot=quieto --diagnostico >"$TMP/rust_cliente.log" 2>&1 &
fi
wait
# La colina mide 4 m en el centro; en (0,3; 0,2), donde aparece el jugador, el terreno
# está a 3,67 m. Rust da esa altura exacta; en Godot la cápsula del jugador se apoya en
# la pendiente un poco más arriba (3,8). Debajo de 3,5 sería que atravesó la colina.
SOBRE='Montanera [^|]*POS\(0\.[0-9]+,3\.[5-9][0-9],0\.[0-9]+\)'
echo "Servidor de Godot:"
comprobar "$TMP/godot_cliente.log" "Cliente Montanera .*$SOBRE" "el jugador queda parado sobre la colina"
if [ -x "$CARDINAL" ]; then
	echo "Servidor de Rust:"
	comprobar "$TMP/rust_cliente.log" "Cliente Montanera .*$SOBRE" "el jugador queda parado sobre la colina (misma altura)"
fi
if grep -qE "SCRIPT ERROR" "$TMP"/*.log; then echo "  FALLO hay errores de script"; fallos=$((fallos + 1)); fi
if [ "$fallos" -eq 0 ]; then echo "RESULTADO: TODO BIEN (0 fallos)"; else echo "RESULTADO: $fallos FALLOS"; exit 1; fi

#!/usr/bin/env bash
# Prueba de las mecánicas en el juego (pruebas/arena_mecanicas.seed): un juego 2D de mapa
# cerrado. El bot camina a la derecha: cruza lava (pierde vida), una zona de curación,
# una corriente de viento (sube) y termina contra el muro invisible del final, en su plano.
# Con el servidor de Godot y con el de Rust, que deben dar lo mismo.
# Uso (desde la carpeta semilla): bash pruebas/prueba_mecanicas.sh
set -u
cd "$(dirname "$0")/.."
GODOT="${GODOT:-godot}"
CARDINAL="${CARDINAL:-../servidor/target/release/semilla-cardinal}"
TMP="$(mktemp -d)"
fallos=0
comprobar() {  # comprobar <archivo> <patrón> <descripción>
	if grep -qE "$2" "$1"; then echo "  OK    $3"; else echo "  FALLO $3 (ver $1)"; fallos=$((fallos + 1)); fi
}
echo "Prueba de las mecánicas (registros en $TMP)"
timeout 34 "$GODOT" --headless --path . -- --server --mundo=res://pruebas/arena_mecanicas.seed --puerto=7975 --nexus="$TMP/n1" >"$TMP/godot_servidor.log" 2>&1 &
if [ -x "$CARDINAL" ]; then
	CARDINAL="$(realpath "$CARDINAL")"; MUNDO="$(realpath pruebas/arena_mecanicas.seed)"
	(cd "$TMP" && timeout 34 "$CARDINAL" --mundo="$MUNDO" --puerto=7976 --nexus="$TMP/n2" >"$TMP/rust_servidor.log" 2>&1 &)
fi
sleep 5
timeout 22 "$GODOT" --headless --path . -- --join=127.0.0.1 --puerto=7975 --nombre=Saltarina --contrasena=clave123 --bot --diagnostico >"$TMP/godot_cliente.log" 2>&1 &
if [ -x "$CARDINAL" ]; then
	timeout 22 "$GODOT" --headless --path . -- --join=127.0.0.1 --puerto=7976 --nombre=Saltarina --contrasena=clave123 \
		--cert-servidor="$TMP/tls/mundo.crt" --bot --diagnostico >"$TMP/rust_cliente.log" 2>&1 &
fi
wait
revisar() {  # revisar <log del cliente>
	comprobar "$1" "Saltarina [^|]*HP[0-9]{1,2}/100" "la lava quita vida"
	comprobar "$1" "Saltarina [^|]*POS\(-?[0-9.]+,([3-9]|[1-9][0-9])\.[0-9]+," "el viento lo levanta (más de 3 m)"
	comprobar "$1" "Saltarina [^|]*POS\(19\.60,0\.[0-9]+,0\.00\)" "termina contra el muro invisible (x = 19,6) y en su plano (z = 0)"
	if grep -E "Saltarina [^|]*POS\(" "$1" | grep -qvE "POS\([^,]+,[^,]+,-?0\.00\)"; then
		echo "  FALLO se salió del plano 2D"; fallos=$((fallos + 1))
	else
		echo "  OK    nunca sale del plano 2D"
	fi
}
# Modos: "un_jugador" (cupo 1: el segundo no entra) y "jcj" (dos jugadores quietos que
# atacan sin parar en el mismo punto se quitan vida entre ellos; no hay enemigos ni lava).
sed -e 's/"modo": "cooperativo"/"modo": "un_jugador"/' pruebas/arena_mecanicas.seed >"$TMP/solo.seed"
python3 - "$TMP/jcj.seed" <<'PY'
import json, sys
m = json.load(open("pruebas/arena_mecanicas.seed"))
m["juego"]["modo"] = "jcj"
m["bloques"] = m["bloques"][:1]
json.dump(m, open(sys.argv[1], "w"))
PY
modos() {  # modos <puerto solo> <puerto jcj> <prefijo> [opciones del cliente]
	local a=$1 b=$2 n=$3; shift 3
	sleep 5
	timeout 12 "$GODOT" --headless --path . -- --join=127.0.0.1 --puerto=$a --nombre=Primera --contrasena=clave123 --bot=quieto "$@" >"$TMP/${n}_solo1.log" 2>&1 &
	sleep 3
	timeout 8 "$GODOT" --headless --path . -- --join=127.0.0.1 --puerto=$a --nombre=Segunda --contrasena=clave123 --bot=quieto "$@" >"$TMP/${n}_solo2.log" 2>&1 &
	timeout 14 "$GODOT" --headless --path . -- --join=127.0.0.1 --puerto=$b --nombre=Duelista --contrasena=clave123 --bot=quieto --diagnostico "$@" >"$TMP/${n}_jcj1.log" 2>&1 &
	timeout 14 "$GODOT" --headless --path . -- --join=127.0.0.1 --puerto=$b --nombre=Rival --contrasena=clave123 --bot=quieto "$@" >"$TMP/${n}_jcj2.log" 2>&1 &
	wait
}
timeout 28 "$GODOT" --headless --path . -- --server --mundo="$TMP/solo.seed" --puerto=7977 --nexus="$TMP/n3" >"$TMP/godot_solo.log" 2>&1 &
timeout 28 "$GODOT" --headless --path . -- --server --mundo="$TMP/jcj.seed" --puerto=7978 --nexus="$TMP/n4" >"$TMP/godot_jcj.log" 2>&1 &
modos 7977 7978 godot
if [ -x "$CARDINAL" ]; then
	(cd "$TMP" && timeout 28 "$CARDINAL" --mundo="$TMP/solo.seed" --puerto=7979 --nexus="$TMP/n5" >"$TMP/rust_solo.log" 2>&1 &)
	(cd "$TMP" && timeout 28 "$CARDINAL" --mundo="$TMP/jcj.seed" --puerto=7980 --nexus="$TMP/n6" >"$TMP/rust_jcj.log" 2>&1 &)
	modos 7979 7980 rust --cert-servidor="$TMP/tls/mundo.crt"
fi
revisar_modos() {  # revisar_modos <prefijo>
	comprobar "$TMP/$1_solo2.log" "lleno \(máximo 1 jugador\)" "un jugador: el segundo no puede entrar"
	comprobar "$TMP/$1_jcj1.log" "Duelista [^|]*HP[0-9]{1,2}/100" "JcJ: los jugadores se quitan vida"
}

echo "Servidor de Godot:"
revisar "$TMP/godot_cliente.log"
revisar_modos godot
if [ -x "$CARDINAL" ]; then
	echo "Servidor de Rust:"
	revisar "$TMP/rust_cliente.log"
	revisar_modos rust
fi
if grep -qE "SCRIPT ERROR" "$TMP"/*.log; then echo "  FALLO hay errores de script"; fallos=$((fallos + 1)); fi
if [ "$fallos" -eq 0 ]; then echo "RESULTADO: TODO BIEN (0 fallos)"; else echo "RESULTADO: $fallos FALLOS"; exit 1; fi

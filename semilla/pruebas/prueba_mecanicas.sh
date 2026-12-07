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
# Que los servidores ya escuchen (no un tiempo fijo: en GitHub arrancan lento).
for _ in $(seq 1 40); do
	grep -q "Servidor escuchando" "$TMP/godot_servidor.log" 2>/dev/null && { [ ! -x "$CARDINAL" ] || grep -q "Servidor escuchando\|escuchando" "$TMP/rust_servidor.log" 2>/dev/null; } && break
	sleep 0.5
done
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
# Un hechizo de área sin coste: en JcJ también alcanza a los otros jugadores.
m["version"] = 2
m["reglas"] = {"habilidades": {"onda": {"nombre": "Onda", "objetivo": "area", "alcance": 4, "espera": 1.0, "coste": {}, "danio": "3", "color": "#a060ff"}}}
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
	comprobar "$TMP/$1_jcj.log" "(Duelista|Rival) usó Onda sobre 1 enemigo" "JcJ: las habilidades también alcanzan al otro jugador"
}

# Zonas que cambian con eventos (pruebas/arena_zonas.seed): al empezar, un evento oculta la
# lava (no quita vida) y trae el viento desde lejos (levanta).
zonas() {  # zonas <puerto> <prefijo> [opciones del cliente]
	local p=$1 n=$2; shift 2
	sleep 4
	timeout 20 "$GODOT" --headless --path . -- --join=127.0.0.1 --puerto=$p --nombre=Zonera --contrasena=clave123 --bot \
		--diagnostico "$@" >"$TMP/${n}_zonas.log" 2>&1
}
timeout 30 "$GODOT" --headless --path . -- --server --mundo=res://pruebas/arena_zonas.seed --puerto=7983 --nexus="$TMP/n7" >"$TMP/godot_zonas_servidor.log" 2>&1 &
zonas 7983 godot
if [ -x "$CARDINAL" ]; then
	MUNDO_ZONAS="$(realpath pruebas/arena_zonas.seed)"
	(cd "$TMP" && timeout 30 "$CARDINAL" --mundo="$MUNDO_ZONAS" --puerto=7984 --nexus="$TMP/n8" >"$TMP/rust_zonas_servidor.log" 2>&1 &)
	zonas 7984 rust --cert-servidor="$TMP/tls/mundo.crt"
fi
revisar_zonas() {  # revisar_zonas <prefijo>
	if grep -qE "Zonera [^|]*HP[0-9]{1,2}/100" "$TMP/$1_zonas.log"; then
		echo "  FALLO un evento ocultó la lava, pero igual quitó vida"; fallos=$((fallos + 1))
	else
		comprobar "$TMP/$1_zonas.log" "Zonera [^|]*HP100/100" "un evento oculta la zona de lava (ya no quita vida)"
	fi
	comprobar "$TMP/$1_zonas.log" "Zonera [^|]*POS\(-?[0-9.]+,([3-9]|[1-9][0-9])\.[0-9]+," "un evento trae la corriente de viento (y levanta)"
}

echo "Servidor de Godot:"
revisar "$TMP/godot_cliente.log"
revisar_zonas godot
revisar_modos godot
if [ -x "$CARDINAL" ]; then
	echo "Servidor de Rust:"
	revisar "$TMP/rust_cliente.log"
	revisar_modos rust
	revisar_zonas rust
fi
if grep -qE "SCRIPT ERROR" "$TMP"/*.log; then echo "  FALLO hay errores de script"; fallos=$((fallos + 1)); fi
if [ "$fallos" -eq 0 ]; then echo "RESULTADO: TODO BIEN (0 fallos)"; else echo "RESULTADO: $fallos FALLOS"; exit 1; fi

#!/usr/bin/env bash
# Prueba de la partida (S19, especificacion/partida.md) con servidores reales.
# Mundo: pruebas/arena_partida.seed (dos equipos; rondas de 10 s o hasta 2 puntos; 2 s entre rondas).
# - Ana entra: va al equipo Rojos y el evento «entrar_mundo» le da 2 puntos → los Rojos ganan la ronda 1.
# - Beto entra unos segundos después, ya en la ronda 2: va a los Azules y los Azules la ganan.
# - En la ronda 3 nadie suma: se acaba el tiempo y es empate.
# Se revisan los mensajes «partida» y «anuncio», el HUD que arma el cliente y los eventos de ronda.
# Corre contra el servidor de Godot y, si está compilado, contra el Cardinal de Rust.
# Uso (desde la carpeta semilla):
#   bash pruebas/prueba_partida_red.sh
#   GODOT=/ruta/a/godot CARDINAL=../servidor/target/release/semilla-cardinal bash pruebas/prueba_partida_red.sh
set -u

GODOT="${GODOT:-godot}"
CARDINAL="${CARDINAL:-../servidor/target/release/semilla-cardinal}"
TMP="$(mktemp -d)"
fallos=0

ruta() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else echo "$1"; fi; }
comprobar() {  # comprobar <archivo> <patrón> <descripción>
	if grep -qE "$2" "$1" 2>/dev/null; then echo "  OK    $3"; else echo "  FALLO $3"; fallos=$((fallos + 1)); fi
}

cliente() {  # cliente <nombre> <puerto> <log> <segundos>
	timeout 45 "$GODOT" --headless --path . -- --join=127.0.0.1 --puerto="$2" --nombre="$1" --contrasena=secreto1 \
		--cert-servidor="$(ruta "$TMP/mundo.crt")" --bot=quieto --salir-tras="$4" >"$3" 2>&1
}

jugar() {  # jugar <nombre> <puerto> <servidor.log> <comando del servidor...>
	local nombre="$1" puerto="$2" log="$3"; shift 3
	"$@" >"$log" 2>&1 &
	local servidor=$!
	for _ in $(seq 1 120); do grep -q "en línea" "$log" 2>/dev/null && break; sleep 0.25; done
	cliente Ana "$puerto" "$TMP/${nombre}_ana.log" 28 &
	local a=$!
	# Beto entra cuando ya empezó la ronda 2.
	for _ in $(seq 1 80); do grep -q "Empieza la ronda 2" "$log" 2>/dev/null && break; sleep 0.25; done
	sleep 1
	cliente Beto "$puerto" "$TMP/${nombre}_beto.log" 22
	wait $a
	kill -TERM $servidor 2>/dev/null
	wait $servidor 2>/dev/null
}

revisar() {  # revisar <nombre> <servidor.log>
	local nombre="$1" log="$2" ana="$TMP/${1}_ana.log" beto="$TMP/${1}_beto.log"
	comprobar "$log" "Fin de la ronda 1: ¡Gana el equipo Rojos!" "los Rojos ganan la ronda 1 por puntos"
	comprobar "$log" "Fin de la ronda 2: ¡Gana el equipo Azules!" "los Azules ganan la ronda 2"
	comprobar "$log" "Fin de la ronda 3: ¡Empate!" "la ronda 3 termina por tiempo en empate"
	comprobar "$log" "Empieza la ronda 4" "y empieza la ronda 4"
	comprobar "$ana" "\[Partida\] Ana \| fin ronda 1 .*\"Puntos: 2 · Equipo: Rojos \(2\)\"" "Ana ve su equipo y sus puntos en el HUD"
	comprobar "$ana" "\[Partida\] Ana \| fin ronda 1 \| equipos \{\"azul\":0,\"rojo\":2\}|\[Partida\] Ana \| fin ronda 1 \| equipos \{\"rojo\":2,\"azul\":0\}" "Ana recibe el fin de la ronda 1 con los puntos"
	comprobar "$ana" "\[Anuncio\] Ana \| ¡Gana el equipo Rojos!" "Ana ve el anuncio del ganador"
	comprobar "$ana" "\[Anuncio\] Ana \| ¡Llegó Beto! Ronda 2" "y el anuncio a todos de un evento"
	comprobar "$ana" "\[Aviso\] Ronda 1: ganó el equipo 1" "el evento «ronda_termina» sabe quién ganó"
	comprobar "$ana" "\[Aviso\] Ronda 3 sin ganador" "y cuando no ganó nadie"
	comprobar "$beto" "\[Partida\] Beto \| fin ronda 2 .*\[\"Beto\",\"azul\",2\]" "Beto entra en los Azules"
	comprobar "$beto" "\[Partida\] Beto \| fin ronda 2 .*\"Rondas empezadas: 2\"" "el HUD muestra la variable del mundo"
	comprobar "$beto" "\[Partida\] Beto \| fin ronda 2 .*Azules: 2" "el marcador del HUD"
	comprobar "$beto" "\[Partida\] Beto \| jugando ronda 3 .*\"Puntos: 0 · Equipo: Azules \(0\)\"" "los puntos vuelven a 0 en la ronda nueva"
	if grep -q "SCRIPT ERROR" "$log" "$ana" "$beto"; then
		echo "  FALLO hay errores de script"; fallos=$((fallos + 1))
	fi
}

echo "Prueba de la partida (registros en $TMP)"
timeout 120 "$GODOT" --headless --path . -- --crear-certificado="$(ruta "$TMP/mundo")" >"$TMP/certificado.log" 2>&1

echo "Servidor de Godot:"
jugar godot 7992 "$TMP/godot.log" timeout 50 "$GODOT" --headless --path . -- --server --mundo=res://pruebas/arena_partida.seed \
	--puerto=7992 --nexus="$(ruta "$TMP/nexus_g")" --cardinal="$(ruta "$TMP/cardinal_g")" \
	--cert="$(ruta "$TMP/mundo.crt")" --llave="$(ruta "$TMP/mundo.key")"
revisar godot "$TMP/godot.log"

if [ -x "$CARDINAL" ]; then
	echo "Cardinal de Rust:"
	jugar rust 7993 "$TMP/rust.log" timeout 50 "$CARDINAL" --mundo=pruebas/arena_partida.seed --puerto=7993 \
		--nexus="$TMP/nexus_r" --cardinal="$TMP/cardinal_r" --cert="$TMP/mundo.crt" --llave="$TMP/mundo.key"
	revisar rust "$TMP/rust.log"
else
	echo "Cardinal de Rust: OMITIDO (no está compilado en $CARDINAL)"
fi

echo "RESULTADO: $([ $fallos -eq 0 ] && echo "TODO BIEN" || echo "HAY FALLOS") ($fallos fallos)"
exit $fallos

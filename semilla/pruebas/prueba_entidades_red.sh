#!/usr/bin/env bash
# Prueba de las entidades por componentes (especificacion/entidades.md) con servidores reales:
# el mundo pruebas/arena_entidades.seed tiene un cofre que se rompe (suelta una poción, da
# experiencia y reaparece), una moneda que se recoge y un muro sólido. Dos bots de Godot juegan:
# «Quieto» golpea sin moverse y «Andarin» camina hacia el muro.
# Corre contra el servidor de Godot y, si está compilado, contra el Cardinal de Rust.
# Uso (desde la carpeta semilla):
#   bash pruebas/prueba_entidades_red.sh
#   GODOT=/ruta/a/godot CARDINAL=../servidor/target/release/semilla-cardinal bash pruebas/prueba_entidades_red.sh
set -u

GODOT="${GODOT:-godot}"
CARDINAL="${CARDINAL:-../servidor/target/release/semilla-cardinal}"
TMP="$(mktemp -d)"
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
contar_al_menos() {  # contar_al_menos <archivo> <patrón> <n> <descripción>
	local n
	n=$(grep -cE "$2" "$1" 2>/dev/null)
	if [ "${n:-0}" -ge "$3" ]; then echo "  OK    $4 ($n)"; else echo "  FALLO $4 (${n:-0})"; fallos=$((fallos + 1)); fi
}

# Cuánto avanzó en x el bot que camina hacia el muro (la última posición que ve su cliente).
x_final() { grep -oP "Andarin Nv\d+ .*?POS\(\K-?[0-9.]+" "$1" | tail -1; }

jugar() {  # jugar <nombre> <puerto> <servidor.log> <comando del servidor...>
	local nombre="$1" puerto="$2" log="$3"; shift 3
	"$@" >"$log" 2>&1 &
	local servidor=$!
	for _ in $(seq 1 120); do grep -q "en línea" "$log" 2>/dev/null && break; sleep 0.25; done
	timeout 25 "$GODOT" --headless --path . -- --join=127.0.0.1 --puerto="$puerto" --nombre=Quieto --contrasena=secreto1 \
		--cert-servidor="$(ruta "$TMP/mundo.crt")" --bot=quieto --diagnostico --salir-tras=14 >"$TMP/${nombre}_quieto.log" 2>&1 &
	local q=$!
	sleep 2
	timeout 25 "$GODOT" --headless --path . -- --join=127.0.0.1 --puerto="$puerto" --nombre=Andarin --contrasena=secreto1 \
		--cert-servidor="$(ruta "$TMP/mundo.crt")" --bot --diagnostico --salir-tras=10 >"$TMP/${nombre}_andarin.log" 2>&1
	wait $q
	kill -TERM $servidor 2>/dev/null
	wait $servidor 2>/dev/null
}

revisar() {  # revisar <nombre> <servidor.log>
	local nombre="$1" log="$2"
	comprobar "$log" "3 entidades de 3 tipos|entidades: 3" "el servidor pone las 3 entidades del mundo"
	comprobar "$TMP/${nombre}_quieto.log" "entidades [23] \|" "el cliente las ve aparecer"
	contar_al_menos "$log" "Quieto rompió Cofre viejo" 2 "el cofre se rompe a golpes y reaparece"
	comprobar "$log" "Quieto recogió Moneda" "la moneda se recoge al tocarla"
	comprobar "$TMP/${nombre}_quieto.log" 'INV\{[^}]*"moneda_oro":2' "y da 2 monedas de oro"
	comprobar "$log" "Quieto recogió Poción" "el cofre suelta la poción"
	comprobar "$TMP/${nombre}_quieto.log" "Quieto Nv[0-9]+ [^|]*EXP([7-9]|[1-9][0-9])" "y da su experiencia"
	local x
	x=$(x_final "$TMP/${nombre}_andarin.log")
	if [ -n "$x" ] && awk "BEGIN { exit !($x > 2.0 && $x < 3.6) }"; then
		echo "  OK    el muro sólido para al que camina (x = $x)"
	else
		echo "  FALLO el muro sólido para al que camina (x = ${x:-?})"; fallos=$((fallos + 1))
	fi
	if grep -q "SCRIPT ERROR" "$log" "$TMP/${nombre}_quieto.log" "$TMP/${nombre}_andarin.log"; then
		echo "  FALLO hay errores de script"; fallos=$((fallos + 1))
	fi
}

echo "Prueba de las entidades en red (registros en $TMP)"
timeout 120 "$GODOT" --headless --path . -- --crear-certificado="$(ruta "$TMP/mundo")" >"$TMP/certificado.log" 2>&1

echo "Servidor de Godot:"
jugar godot 7940 "$TMP/godot.log" timeout 40 "$GODOT" --headless --path . -- --server --mundo=res://pruebas/arena_entidades.seed \
	--puerto=7940 --nexus="$(ruta "$TMP/nexus_g")" --cardinal="$(ruta "$TMP/cardinal_g")" \
	--cert="$(ruta "$TMP/mundo.crt")" --llave="$(ruta "$TMP/mundo.key")"
revisar godot "$TMP/godot.log"

if [ -x "$CARDINAL" ]; then
	echo "Cardinal de Rust:"
	jugar rust 7941 "$TMP/rust.log" timeout 40 "$CARDINAL" --mundo=pruebas/arena_entidades.seed --puerto=7941 \
		--nexus="$TMP/nexus_r" --cardinal="$TMP/cardinal_r" --cert="$TMP/mundo.crt" --llave="$TMP/mundo.key"
	revisar rust "$TMP/rust.log"
else
	echo "Cardinal de Rust: OMITIDO (no está compilado en $CARDINAL)"
fi

echo "RESULTADO: $([ $fallos -eq 0 ] && echo "TODO BIEN" || echo "HAY FALLOS") ($fallos fallos)"
exit $fallos

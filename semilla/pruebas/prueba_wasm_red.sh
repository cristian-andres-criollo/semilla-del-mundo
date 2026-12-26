#!/usr/bin/env bash
# Prueba del código avanzado en WebAssembly (S20, especificacion/wasm.md) con servidores reales.
# Mundo: pruebas/arena_wasm.seed, con el módulo pruebas/arena_wasm/ejemplo.wasm (compilado desde Rust:
# especificacion/wasm_ejemplo). Ana entra y el módulo la saluda según su nivel y cuenta el saludo en
# mundo.saludos; Beto entra después y el evento ve que ya van 2. Se revisa también que una función que
# no existe o con otra cantidad de valores solo se anote en el registro, y que el módulo no se reparte.
# Corre contra el servidor de Godot y, si está compilado, contra el Cardinal de Rust.
# Uso (desde la carpeta semilla):
#   bash pruebas/prueba_wasm_red.sh
#   GODOT=/ruta/a/godot CARDINAL=../servidor/target/release/semilla-cardinal bash pruebas/prueba_wasm_red.sh
set -u

GODOT="${GODOT:-godot}"
CARDINAL="${CARDINAL:-../servidor/target/release/semilla-cardinal}"
TMP="$(mktemp -d)"
fallos=0

ruta() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else echo "$1"; fi; }
comprobar() {  # comprobar <archivo> <patrón> <descripción>
	if grep -qE "$2" "$1" 2>/dev/null; then echo "  OK    $3"; else echo "  FALLO $3"; fallos=$((fallos + 1)); fi
}
nunca() {  # nunca <archivo> <patrón> <descripción>
	if grep -qE "$2" "$1" 2>/dev/null; then echo "  FALLO $3"; fallos=$((fallos + 1)); else echo "  OK    $3"; fi
}

cliente() {  # cliente <nombre> <puerto> <log> <segundos>
	timeout 40 "$GODOT" --headless --path . -- --join=127.0.0.1 --puerto="$2" --nombre="$1" --contrasena=secreto1 \
		--cert-servidor="$(ruta "$TMP/mundo.crt")" --bot=quieto --salir-tras="$4" >"$3" 2>&1
}

jugar() {  # jugar <nombre> <puerto> <servidor.log> <comando del servidor...>
	local nombre="$1" puerto="$2" log="$3"; shift 3
	"$@" >"$log" 2>&1 &
	local servidor=$!
	for _ in $(seq 1 120); do grep -q "en línea" "$log" 2>/dev/null && break; sleep 0.25; done
	cliente Ana "$puerto" "$TMP/${nombre}_ana.log" 14 &
	local a=$!
	for _ in $(seq 1 60); do grep -q "Nivel 01: hola" "$TMP/${nombre}_ana.log" 2>/dev/null && break; sleep 0.25; done
	cliente Beto "$puerto" "$TMP/${nombre}_beto.log" 8
	wait $a
	kill -TERM $servidor 2>/dev/null
	wait $servidor 2>/dev/null
}

revisar() {  # revisar <nombre> <servidor.log>
	local nombre="$1" log="$2" ana="$TMP/${1}_ana.log" beto="$TMP/${1}_beto.log"
	comprobar "$log" "\[WASM\] 1 módulos de código avanzado listos" "el servidor carga el módulo"
	comprobar "$log" "\[WASM\] ejemplo.no_existe: no exporta la función 'no_existe'" "una función que no existe solo se anota"
	comprobar "$log" "\[WASM\] ejemplo.primos: la función 'primos' recibe 1 valores y se le dieron 2" "y otra cantidad de valores también"
	comprobar "$ana" "\[Aviso\] Nivel 01: hola" "el módulo saluda a Ana según su nivel"
	comprobar "$beto" "\[Aviso\] Nivel 01: hola" "y a Beto"
	comprobar "$ana" "\[Aviso\] Ya van 2 saludos" "el módulo cambió mundo.saludos y el código lo ve"
	nunca "$ana" "Descargando" "el módulo no se reparte a los jugadores"
	if grep -q "SCRIPT ERROR" "$log" "$ana" "$beto"; then
		echo "  FALLO hay errores de script"; fallos=$((fallos + 1))
	fi
}

echo "Prueba del código avanzado en WebAssembly (registros en $TMP)"
timeout 120 "$GODOT" --headless --path . -- --crear-certificado="$(ruta "$TMP/mundo")" >"$TMP/certificado.log" 2>&1

echo "Servidor de Godot:"
jugar godot 7994 "$TMP/godot.log" timeout 40 "$GODOT" --headless --path . -- --server --mundo=res://pruebas/arena_wasm.seed \
	--puerto=7994 --nexus="$(ruta "$TMP/nexus_g")" --cardinal="$(ruta "$TMP/cardinal_g")" \
	--cert="$(ruta "$TMP/mundo.crt")" --llave="$(ruta "$TMP/mundo.key")"
revisar godot "$TMP/godot.log"

if [ -x "$CARDINAL" ]; then
	echo "Cardinal de Rust:"
	jugar rust 7995 "$TMP/rust.log" timeout 40 "$CARDINAL" --mundo=pruebas/arena_wasm.seed --puerto=7995 \
		--nexus="$TMP/nexus_r" --cardinal="$TMP/cardinal_r" --cert="$TMP/mundo.crt" --llave="$TMP/mundo.key"
	revisar rust "$TMP/rust.log"
else
	echo "Cardinal de Rust: OMITIDO (no está compilado en $CARDINAL)"
fi

echo "RESULTADO: $([ $fallos -eq 0 ] && echo "TODO BIEN" || echo "HAY FALLOS") ($fallos fallos)"
exit $fallos

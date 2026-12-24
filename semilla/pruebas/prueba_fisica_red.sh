#!/usr/bin/env bash
# Prueba de la física general (S21, especificacion/fisica.md) con servidores reales.
# Mundo: pruebas/arena_fisica.seed. Entran a la vez:
# - un cliente de Python (pruebas/cliente_fisica.py) que mira caer la pelota, recibe el proyectil de la
#   torreta (sensor), se sube al carro, lo maneja y se baja;
# - un bot de Godot que se queda quieto y dice dónde ve las entidades que se mueven.
# Corre contra el servidor de Godot y, si está compilado, contra el Cardinal de Rust.
# Uso (desde la carpeta semilla):
#   bash pruebas/prueba_fisica_red.sh
#   GODOT=/ruta/a/godot CARDINAL=../servidor/target/release/semilla-cardinal bash pruebas/prueba_fisica_red.sh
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

jugar() {  # jugar <nombre> <puerto> <servidor.log> <comando del servidor...>
	local nombre="$1" puerto="$2" log="$3"; shift 3
	"$@" >"$log" 2>&1 &
	local servidor=$!
	for _ in $(seq 1 120); do grep -q "en línea" "$log" 2>/dev/null && break; sleep 0.25; done
	timeout 30 "$GODOT" --headless --path . -- --join=127.0.0.1 --puerto="$puerto" --nombre=Quieto --contrasena=secreto1 \
		--cert-servidor="$(ruta "$TMP/mundo.crt")" --bot=quieto --diagnostico --salir-tras=12 >"$TMP/${nombre}_quieto.log" 2>&1 &
	local q=$!
	timeout 30 "$PYTHON" -I pruebas/cliente_fisica.py --puerto="$puerto" --cert="$TMP/mundo.crt" \
		--nombre=Fisica --contrasena=clave123 >"$TMP/${nombre}_python.log" 2>&1
	wait $q
	kill -TERM $servidor 2>/dev/null
	wait $servidor 2>/dev/null
}

revisar() {  # revisar <nombre> <servidor.log>
	local nombre="$1" log="$2"
	sed 's/^/  /' "$TMP/${nombre}_python.log" | grep -E "OK|FALLO" | sed 's/\[Python\] //'
	fallos=$((fallos + $(grep -c "FALLO" "$TMP/${nombre}_python.log")))
	grep -q "\[Python\]" "$TMP/${nombre}_python.log" || { echo "  FALLO el cliente de Python no corrió"; fallos=$((fallos + 1)); }
	comprobar "$log" "Fisica se subió a 'carro'" "el servidor sube al jugador al carro"
	comprobar "$log" "El código creó 'bala'" "la torreta lanza una bala"
	comprobar "$TMP/${nombre}_quieto.log" "pelota\[\|#ffffff\]@8\.0,0\.0,8\.0" "el cliente de Godot ve la pelota en el suelo"
	comprobar "$TMP/${nombre}_quieto.log" "carro\[\|#3366cc\]@(9|[1-9][0-9])\." "y el carro movido"
	if grep -q "SCRIPT ERROR" "$log" "$TMP/${nombre}_quieto.log"; then
		echo "  FALLO hay errores de script"; fallos=$((fallos + 1))
	fi
}

echo "Prueba de la física general (registros en $TMP)"
timeout 120 "$GODOT" --headless --path . -- --crear-certificado="$(ruta "$TMP/mundo")" >"$TMP/certificado.log" 2>&1

echo "Servidor de Godot:"
jugar godot 7996 "$TMP/godot.log" timeout 40 "$GODOT" --headless --path . -- --server --mundo=res://pruebas/arena_fisica.seed \
	--puerto=7996 --nexus="$(ruta "$TMP/nexus_g")" --cardinal="$(ruta "$TMP/cardinal_g")" \
	--cert="$(ruta "$TMP/mundo.crt")" --llave="$(ruta "$TMP/mundo.key")"
revisar godot "$TMP/godot.log"

if [ -x "$CARDINAL" ]; then
	echo "Cardinal de Rust:"
	jugar rust 7997 "$TMP/rust.log" timeout 40 "$CARDINAL" --mundo=pruebas/arena_fisica.seed --puerto=7997 \
		--nexus="$TMP/nexus_r" --cardinal="$TMP/cardinal_r" --cert="$TMP/mundo.crt" --llave="$TMP/mundo.key"
	revisar rust "$TMP/rust.log"
else
	echo "Cardinal de Rust: OMITIDO (no está compilado en $CARDINAL)"
fi

echo "RESULTADO: $([ $fallos -eq 0 ] && echo "TODO BIEN" || echo "HAY FALLOS") ($fallos fallos)"
exit $fallos

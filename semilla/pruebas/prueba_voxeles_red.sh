#!/usr/bin/env bash
# Prueba de los mundos de cubos (S22, especificacion/voxeles.md) con servidores reales.
# Mundo: pruebas/arena_voxeles.seed. Un cliente de Python (pruebas/cliente_voxeles.py) se para sobre
# los cubos, rompe y pone (y el servidor rechaza lo que no vale); un bot de Godot recibe los cambios.
# Después se reinicia el servidor con la misma carpeta y se revisa que los cambios se guardaron.
# Corre contra el servidor de Godot y, si está compilado, contra el Cardinal de Rust.
# Uso (desde la carpeta semilla):
#   bash pruebas/prueba_voxeles_red.sh
#   GODOT=/ruta/a/godot CARDINAL=../servidor/target/release/semilla-cardinal bash pruebas/prueba_voxeles_red.sh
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

arrancar() {  # arrancar <servidor.log> <comando...>: deja el pid en $servidor
	local log="$1"; shift
	"$@" >"$log" 2>&1 &
	servidor=$!
	for _ in $(seq 1 120); do grep -q "en línea" "$log" 2>/dev/null && break; sleep 0.25; done
}

jugar() {  # jugar <nombre> <puerto> <comando del servidor...>
	local nombre="$1" puerto="$2"; shift 2
	arrancar "$TMP/${nombre}.log" "$@"
	timeout 30 "$GODOT" --headless --path . -- --join=127.0.0.1 --puerto="$puerto" --nombre=Quieto --contrasena=secreto1 \
		--cert-servidor="$(ruta "$TMP/mundo.crt")" --bot=quieto --salir-tras=10 >"$TMP/${nombre}_quieto.log" 2>&1 &
	local q=$!
	timeout 30 "$PYTHON" -I pruebas/cliente_voxeles.py --puerto="$puerto" --cert="$TMP/mundo.crt" \
		--nombre=Minero --contrasena=clave123 >"$TMP/${nombre}_python.log" 2>&1
	wait $q
	sleep 6   # se guardan los cambios (cada 5 s)
	kill -TERM $servidor 2>/dev/null
	wait $servidor 2>/dev/null
	# Otra vez con la misma carpeta: los cambios vuelven.
	arrancar "$TMP/${nombre}_2.log" "$@"
	sleep 1
	kill -TERM $servidor 2>/dev/null
	wait $servidor 2>/dev/null
}

revisar() {  # revisar <nombre>
	local nombre="$1"
	sed 's/^/  /' "$TMP/${nombre}_python.log" | grep -E "OK|FALLO" | sed 's/\[Python\] //'
	fallos=$((fallos + $(grep -c "FALLO" "$TMP/${nombre}_python.log")))
	grep -q "\[Python\]" "$TMP/${nombre}_python.log" || { echo "  FALLO el cliente de Python no corrió"; fallos=$((fallos + 1)); }
	comprobar "$TMP/${nombre}_quieto.log" "\[Voxel\] Quieto \| 18,7,16 = 0" "el bot de Godot recibe el cubo roto"
	comprobar "$TMP/${nombre}_2.log" "[1-9][0-9]* cubos cambiados recuperados" "al reiniciar, los cambios vuelven (guardado)"
	if grep -q "SCRIPT ERROR" "$TMP/${nombre}.log" "$TMP/${nombre}_quieto.log"; then
		echo "  FALLO hay errores de script"; fallos=$((fallos + 1))
	fi
}

echo "Prueba de los mundos de cubos (registros en $TMP)"
timeout 120 "$GODOT" --headless --path . -- --crear-certificado="$(ruta "$TMP/mundo")" >"$TMP/certificado.log" 2>&1

echo "Servidor de Godot:"
jugar godot 7998 timeout 40 "$GODOT" --headless --path . -- --server --mundo=res://pruebas/arena_voxeles.seed \
	--puerto=7998 --nexus="$(ruta "$TMP/nexus_g")" --cardinal="$(ruta "$TMP/cardinal_g")" \
	--cert="$(ruta "$TMP/mundo.crt")" --llave="$(ruta "$TMP/mundo.key")"
revisar godot

if [ -x "$CARDINAL" ]; then
	echo "Cardinal de Rust:"
	jugar rust 7999 timeout 40 "$CARDINAL" --mundo=pruebas/arena_voxeles.seed --puerto=7999 \
		--nexus="$TMP/nexus_r" --cardinal="$TMP/cardinal_r" --cert="$TMP/mundo.crt" --llave="$TMP/mundo.key"
	revisar rust
else
	echo "Cardinal de Rust: OMITIDO (no está compilado en $CARDINAL)"
fi

echo "RESULTADO: $([ $fallos -eq 0 ] && echo "TODO BIEN" || echo "HAY FALLOS") ($fallos fallos)"
exit $fallos

#!/usr/bin/env bash
# Prueba del código por entidad (S18, especificacion/codigo.md) con servidores reales.
# Mundo: pruebas/arena_codigo_entidades.seed. Entran a la vez:
# - un cliente de Python (pruebas/cliente_codigo_entidades.py) que usa, toca, golpea y pulsa teclas
#   de acción, y revisa lo que hace el código de cada entidad;
# - un bot de Godot que se queda quieto y dice qué entidades ve y cómo (letrero y color).
# Corre contra el servidor de Godot y, si está compilado, contra el Cardinal de Rust.
# Uso (desde la carpeta semilla):
#   bash pruebas/prueba_codigo_entidades.sh
#   GODOT=/ruta/a/godot CARDINAL=../servidor/target/release/semilla-cardinal bash pruebas/prueba_codigo_entidades.sh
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
nunca() {  # nunca <archivo> <patrón> <descripción>
	if grep -qE "$2" "$1" 2>/dev/null; then echo "  FALLO $3"; fallos=$((fallos + 1)); else echo "  OK    $3"; fi
}

jugar() {  # jugar <nombre> <puerto> <servidor.log> <comando del servidor...>
	local nombre="$1" puerto="$2" log="$3"; shift 3
	"$@" >"$log" 2>&1 &
	local servidor=$!
	for _ in $(seq 1 120); do grep -q "en línea" "$log" 2>/dev/null && break; sleep 0.25; done
	timeout 30 "$GODOT" --headless --path . -- --join=127.0.0.1 --puerto="$puerto" --nombre=Quieto --contrasena=secreto1 \
		--cert-servidor="$(ruta "$TMP/mundo.crt")" --bot=quieto --diagnostico --salir-tras=12 >"$TMP/${nombre}_quieto.log" 2>&1 &
	local q=$!
	timeout 30 "$PYTHON" -I pruebas/cliente_codigo_entidades.py --puerto="$puerto" --cert="$TMP/mundo.crt" \
		--nombre=Pythonia --contrasena=clave123 >"$TMP/${nombre}_python.log" 2>&1
	wait $q
	kill -TERM $servidor 2>/dev/null
	wait $servidor 2>/dev/null
}

revisar() {  # revisar <nombre> <servidor.log>
	local nombre="$1" log="$2"
	sed 's/^/  /' "$TMP/${nombre}_python.log" | grep -E "OK|FALLO" | sed 's/\[Python\] //'
	fallos=$((fallos + $(grep -c "FALLO" "$TMP/${nombre}_python.log")))
	grep -q "\[Python\]" "$TMP/${nombre}_python.log" || { echo "  FALLO el cliente de Python no corrió"; fallos=$((fallos + 1)); }
	comprobar "$log" "El código de 'boton' la cambió" "el servidor ejecuta el código «usar»"
	comprobar "$log" "El código creó 'moneda'" "el código «tocar» crea una moneda"
	comprobar "$log" "El código borró 'caja_tecla'" "el código «tecla» borra la caja"
	comprobar "$log" "Ya hay 100 entidades creadas por código" "el tope de entidades creadas por código avisa"
	comprobar "$TMP/${nombre}_quieto.log" "boton\[Usado 1 veces por Pythonia" "el cliente de Godot ve el botón cambiado"
	comprobar "$TMP/${nombre}_quieto.log" "senal\[Desde código" "y la señal cambiada por el evento con código"
	comprobar "$TMP/${nombre}_quieto.log" "moneda\[" "y la moneda creada por código"
	if grep -q "SCRIPT ERROR" "$log" "$TMP/${nombre}_quieto.log"; then
		echo "  FALLO hay errores de script"; fallos=$((fallos + 1))
	fi
}

echo "Prueba del código por entidad (registros en $TMP)"
timeout 120 "$GODOT" --headless --path . -- --crear-certificado="$(ruta "$TMP/mundo")" >"$TMP/certificado.log" 2>&1

echo "Servidor de Godot:"
jugar godot 7960 "$TMP/godot.log" timeout 45 "$GODOT" --headless --path . -- --server --mundo=res://pruebas/arena_codigo_entidades.seed \
	--puerto=7960 --nexus="$(ruta "$TMP/nexus_g")" --cardinal="$(ruta "$TMP/cardinal_g")" \
	--cert="$(ruta "$TMP/mundo.crt")" --llave="$(ruta "$TMP/mundo.key")"
revisar godot "$TMP/godot.log"

if [ -x "$CARDINAL" ]; then
	echo "Cardinal de Rust:"
	jugar rust 7961 "$TMP/rust.log" timeout 45 "$CARDINAL" --mundo=pruebas/arena_codigo_entidades.seed --puerto=7961 \
		--nexus="$TMP/nexus_r" --cardinal="$TMP/cardinal_r" --cert="$TMP/mundo.crt" --llave="$TMP/mundo.key"
	revisar rust "$TMP/rust.log"
else
	echo "Cardinal de Rust: OMITIDO (no está compilado en $CARDINAL)"
fi

echo "RESULTADO: $([ $fallos -eq 0 ] && echo "TODO BIEN" || echo "HAY FALLOS") ($fallos fallos)"
exit $fallos

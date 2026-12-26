#!/usr/bin/env bash
# Prueba de la conversión de personajes entre mundos (S28, especificacion/mundo.md «La conversión») con
# servidores reales: dos mundos con el mismo Nexus (pruebas/conversion_origen.seed y conversion_destino.seed). Un
# cliente de Python (pruebas/cliente_conversion.py) sube de nivel y consigue un objeto en el origen, y en el destino
# revisa que su nivel, sus objetos y su apariencia cuentan según la conversión de ese mundo.
# Corre contra el servidor de Godot y, si está compilado, contra el Cardinal de Rust.
# Uso (desde la carpeta semilla):
#   bash pruebas/prueba_conversion_red.sh
#   GODOT=/ruta/a/godot CARDINAL=../servidor/target/release/semilla-cardinal bash pruebas/prueba_conversion_red.sh
set -u

GODOT="${GODOT:-godot}"
CARDINAL="${CARDINAL:-../servidor/target/release/semilla-cardinal}"
PYTHON="${PYTHON:-python3}"
TMP="$(mktemp -d)"
fallos=0

ruta() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else echo "$1"; fi; }

servidor() {  # servidor <godot|rust> <mundo> <puerto>
	local log="$TMP/$1_$2.log"
	if [ "$1" = godot ]; then
		timeout 40 "$GODOT" --headless --path . -- --server --mundo="res://pruebas/$2.seed" --puerto="$3" \
			--nexus="$(ruta "$TMP/nexus_godot")" --cardinal="$(ruta "$TMP/cardinal_godot_$2")" \
			--cert="$(ruta "$TMP/mundo.crt")" --llave="$(ruta "$TMP/mundo.key")" >"$log" 2>&1 &
	else
		timeout 40 "$CARDINAL" --mundo="pruebas/$2.seed" --puerto="$3" --nexus="$TMP/nexus_rust" \
			--cardinal="$TMP/cardinal_rust_$2" --cert="$TMP/mundo.crt" --llave="$TMP/mundo.key" >"$log" 2>&1 &
	fi
	echo $!
}

probar() {  # probar <godot|rust> <puerto base>
	local a b
	a=$(servidor "$1" conversion_origen "$2")
	b=$(servidor "$1" conversion_destino $(($2 + 1)))
	for _ in $(seq 1 120); do
		grep -q "en línea" "$TMP/$1_conversion_origen.log" 2>/dev/null && grep -q "en línea" "$TMP/$1_conversion_destino.log" 2>/dev/null && break
		sleep 0.25
	done
	timeout 30 "$PYTHON" -I pruebas/cliente_conversion.py --origen="$2" --destino=$(($2 + 1)) --cert="$TMP/mundo.crt" \
		>"$TMP/$1_python.log" 2>&1
	kill -TERM "$a" "$b" 2>/dev/null
	wait "$a" "$b" 2>/dev/null
	sed 's/^/  /' "$TMP/$1_python.log" | grep -E "OK|FALLO" | sed 's/\[Python\] //'
	fallos=$((fallos + $(grep -c "FALLO" "$TMP/$1_python.log")))
	grep -q "\[Python\]" "$TMP/$1_python.log" || { echo "  FALLO el cliente de Python no corrió"; tail -3 "$TMP/$1_python.log"; fallos=$((fallos + 1)); }
	if grep -q "SCRIPT ERROR" "$TMP/$1_conversion_origen.log" "$TMP/$1_conversion_destino.log"; then
		echo "  FALLO hay errores de script"; fallos=$((fallos + 1))
	fi
}

echo "Prueba de la conversión de personajes entre mundos (registros en $TMP)"
timeout 120 "$GODOT" --headless --path . -- --crear-certificado="$(ruta "$TMP/mundo")" >"$TMP/certificado.log" 2>&1
echo "Servidor de Godot:"
probar godot 8300
if [ -x "$CARDINAL" ]; then
	echo "Cardinal de Rust:"
	probar rust 8310
else
	echo "Cardinal de Rust: OMITIDO (no está compilado en $CARDINAL)"
fi
echo "RESULTADO: $([ $fallos -eq 0 ] && echo "TODO BIEN" || echo "HAY FALLOS") ($fallos fallos)"
exit $fallos

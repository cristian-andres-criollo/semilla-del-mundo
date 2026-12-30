#!/usr/bin/env bash
# Prueba del Cardinal autónomo (S27, especificacion/cardinal.md) con servidores reales.
# Mundo: pruebas/arena_autonomia.seed, con un reto a los 3 s (--retos-cada=0.05). Un cliente de Python
# (pruebas/cliente_autonomia.py) cumple el reto, intenta acciones imposibles y queda atrapado en una jaula que
# aparece encima. Se revisan la consola del servidor, el registro y el informe del dueño (informe.md).
# Corre contra el servidor de Godot y, si está compilado, contra el Cardinal de Rust.
# Uso (desde la carpeta semilla):
#   bash pruebas/prueba_autonomia_red.sh
#   GODOT=/ruta/a/godot CARDINAL=../servidor/target/release/semilla-cardinal bash pruebas/prueba_autonomia_red.sh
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
	timeout 36 "$PYTHON" -I pruebas/cliente_autonomia.py --puerto="$puerto" --cert="$TMP/mundo.crt" \
		--nombre=Pythonia --contrasena=clave123 >"$TMP/${nombre}_python.log" 2>&1
	sleep 6   # que el informe se escriba con todo
	kill -TERM $servidor 2>/dev/null
	wait $servidor 2>/dev/null
}

revisar() {  # revisar <nombre> <servidor.log> <carpeta del cardinal>
	local nombre="$1" log="$2" carpeta="$3"
	sed 's/^/  /' "$TMP/${nombre}_python.log" | grep -E "OK|FALLO" | sed 's/\[Python\] //'
	fallos=$((fallos + $(grep -c "FALLO" "$TMP/${nombre}_python.log")))
	grep -q "\[Python\]" "$TMP/${nombre}_python.log" || { echo "  FALLO el cliente de Python no corrió"; fallos=$((fallos + 1)); }
	comprobar "$log" "Reto nuevo: Consigue 5 puntos" "el servidor crea el reto"
	comprobar "$log" "Pythonia cumplió el reto «Consigue 5 puntos»" "y anota quién lo cumplió"
	comprobar "$log" "El premio de «Consigue 5 puntos» queda ×0.8 para la próxima vez" "como lo cumplieron todos, ese premio baja para la próxima"
	comprobar "$carpeta/retos_estado.json" '"puntos:":0.8' "y se guarda en retos_estado.json"
	comprobar "$log" "Sospecha: Pythonia hizo 1[0-9] acciones imposibles en un minuto \(la última: usar algo que no existe\)" "12 acciones imposibles son una sospecha de trampa"
	comprobar "$log" "Corrección: Pythonia estaba atrapado dentro de algo sólido y salió por arriba" "el jugador atrapado sale por arriba"
	comprobar "$carpeta/registro.jsonl" '"tipo":"sospecha"' "la sospecha queda en el registro"
	comprobar "$carpeta/informe.md" "^# Informe del Cardinal — arena_autonomia" "hay un informe para el dueño"
	comprobar "$carpeta/informe.md" "\| Sospechas de trampa \| 1 \|" "con las sospechas"
	comprobar "$carpeta/informe.md" "\| Retos \(nuevos, cumplidos y terminados\) \| [2-9] \|" "los retos"
	comprobar "$carpeta/informe.md" "\| Correcciones de la vigilancia \| [1-9]" "y las correcciones"
	comprobar "$carpeta/informe.md" "reto · Pythonia: cumplido: Consigue 5 puntos" "y lo último que pasó, en palabras"
	if grep -q "SCRIPT ERROR" "$log"; then echo "  FALLO hay errores de script"; fallos=$((fallos + 1)); fi
}

echo "Prueba del Cardinal autónomo (registros en $TMP)"
timeout 120 "$GODOT" --headless --path . -- --crear-certificado="$(ruta "$TMP/mundo")" >"$TMP/certificado.log" 2>&1

echo "Servidor de Godot:"
jugar godot 8200 "$TMP/godot.log" timeout 55 "$GODOT" --headless --path . -- --server --mundo=res://pruebas/arena_autonomia.seed \
	--puerto=8200 --nexus="$(ruta "$TMP/nexus_g")" --cardinal="$(ruta "$TMP/cardinal_g")" --retos-cada=0.05 --retos-duran=0.15 --sin-encargos \
	--cert="$(ruta "$TMP/mundo.crt")" --llave="$(ruta "$TMP/mundo.key")"
revisar godot "$TMP/godot.log" "$TMP/cardinal_g"

if [ -x "$CARDINAL" ]; then
	echo "Cardinal de Rust:"
	jugar rust 8201 "$TMP/rust.log" timeout 55 "$CARDINAL" --mundo=pruebas/arena_autonomia.seed --puerto=8201 \
		--nexus="$TMP/nexus_r" --cardinal="$TMP/cardinal_r" --retos-cada=0.05 --retos-duran=0.15 --sin-encargos --cert="$TMP/mundo.crt" --llave="$TMP/mundo.key"
	revisar rust "$TMP/rust.log" "$TMP/cardinal_r"
else
	echo "Cardinal de Rust: OMITIDO (no está compilado en $CARDINAL)"
fi

echo "RESULTADO: $([ $fallos -eq 0 ] && echo "TODO BIEN" || echo "HAY FALLOS") ($fallos fallos)"
exit $fallos

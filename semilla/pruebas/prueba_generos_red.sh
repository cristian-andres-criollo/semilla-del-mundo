#!/usr/bin/env bash
# Prueba de los mundos de seis géneros (S26, pruebas/generos/*.seed): construcción, disparos, carreras,
# plataformas, cartas y rol, hechos solo con lo que tiene el creador. Un cliente de Python
# (pruebas/cliente_generos.py) juega cada uno contra el servidor de Godot y, si está compilado, contra el Cardinal
# de Rust. El personaje es el mismo en todos (el mismo Nexus): primero entra a plataformas sin ser héroe, se hace
# héroe en el de rol, y al volver a plataformas el pasaporte lo reconoce.
# Uso (desde la carpeta semilla):
#   bash pruebas/prueba_generos_red.sh
#   GODOT=/ruta/a/godot CARDINAL=../servidor/target/release/semilla-cardinal bash pruebas/prueba_generos_red.sh
set -u

GODOT="${GODOT:-godot}"
CARDINAL="${CARDINAL:-../servidor/target/release/semilla-cardinal}"
PYTHON="${PYTHON:-python3}"
TMP="$(mktemp -d)"
fallos=0

ruta() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else echo "$1"; fi; }

jugar() {  # jugar <servidor: godot|rust> <género> <puerto> <--heroe=...>
	local servidor="$1" genero="$2" puerto="$3" heroe="$4" log="$TMP/${1}_${2}_${3}.log"
	if [ "$servidor" = godot ]; then
		timeout 30 "$GODOT" --headless --path . -- --server --mundo="res://pruebas/generos/$genero.seed" --puerto="$puerto" \
			--nexus="$(ruta "$TMP/nexus_godot")" --cardinal="$(ruta "$TMP/cardinal_godot_$genero")" \
			--cert="$(ruta "$TMP/mundo.crt")" --llave="$(ruta "$TMP/mundo.key")" >"$log" 2>&1 &
	else
		timeout 30 "$CARDINAL" --mundo="pruebas/generos/$genero.seed" --puerto="$puerto" --nexus="$TMP/nexus_rust" \
			--cardinal="$TMP/cardinal_rust_$genero" --cert="$TMP/mundo.crt" --llave="$TMP/mundo.key" >"$log" 2>&1 &
	fi
	local pid=$!
	for _ in $(seq 1 120); do grep -q "en línea" "$log" 2>/dev/null && break; sleep 0.25; done
	timeout 20 "$PYTHON" -I pruebas/cliente_generos.py --genero="$genero" --puerto="$puerto" --cert="$TMP/mundo.crt" \
		--nombre=Pythonia --contrasena=clave123 "$heroe" >"$log.python" 2>&1
	sleep 1   # que el servidor vea la salida y guarde el personaje
	kill -TERM $pid 2>/dev/null
	wait $pid 2>/dev/null
	sed 's/^/  /' "$log.python" | grep -E "OK|FALLO" | sed 's/\[Python\] //'
	fallos=$((fallos + $(grep -c "FALLO" "$log.python")))
	grep -q "\[Python\]" "$log.python" || { echo "  FALLO $genero: el cliente de Python no corrió"; tail -3 "$log.python"; fallos=$((fallos + 1)); }
	if grep -q "SCRIPT ERROR" "$log"; then echo "  FALLO $genero: hay errores de script"; fallos=$((fallos + 1)); fi
}

todos() {  # todos <servidor> <puerto base>
	jugar "$1" plataformas $(($2 + 0)) --heroe=no
	jugar "$1" rol $(($2 + 1)) --heroe=
	jugar "$1" plataformas $(($2 + 2)) --heroe=si
	jugar "$1" construccion $(($2 + 3)) --heroe=
	jugar "$1" disparos $(($2 + 4)) --heroe=
	jugar "$1" carreras $(($2 + 5)) --heroe=
	jugar "$1" cartas $(($2 + 6)) --heroe=
}

echo "Prueba de los mundos de seis géneros (registros en $TMP)"
timeout 120 "$GODOT" --headless --path . -- --crear-certificado="$(ruta "$TMP/mundo")" >"$TMP/certificado.log" 2>&1

echo "Servidor de Godot:"
todos godot 8110
if [ -x "$CARDINAL" ]; then
	echo "Cardinal de Rust:"
	todos rust 8120
else
	echo "Cardinal de Rust: OMITIDO (no está compilado en $CARDINAL)"
fi

echo "RESULTADO: $([ $fallos -eq 0 ] && echo "TODO BIEN" || echo "HAY FALLOS") ($fallos fallos)"
exit $fallos

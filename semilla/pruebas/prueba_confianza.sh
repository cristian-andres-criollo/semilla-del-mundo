#!/usr/bin/env bash
# Prueba de la confianza al primer uso (certificados automáticos):
#   1. un mundo desconocido: el cliente lo «conoce» (sin mandar la contraseña) y pregunta;
#   2. si confía (--confiar-siempre en la prueba), lo recuerda y entra;
#   3. la siguiente vez entra directo;
#   4. si el certificado recordado no coincide, avisa que CAMBIÓ;
#   5. el servidor de Rust también envía su certificado.
# Usa la IP 127.0.0.2 (otra dirección de esta misma PC) para que el mundo no sea «propio».
# Uso (desde la carpeta semilla): bash pruebas/prueba_confianza.sh
set -u
cd "$(dirname "$0")/.."
GODOT="${GODOT:-godot}"
TMP="$(mktemp -d)"
PUERTO=7811
fallos=0

arrancar() {  # arrancar <log> <segundos> <args...>
	local log="$1" segundos="$2"; shift 2
	timeout "$segundos" "$GODOT" --headless --path . -- "$@" >"$log" 2>&1 &
}
comprobar() {  # comprobar <archivo> <patrón> <descripción>
	if grep -qE "$2" "$1"; then echo "  OK    $3"; else echo "  FALLO $3"; fallos=$((fallos + 1)); fi
}
no_contiene() {
	if grep -qE "$2" "$1"; then echo "  FALLO $3"; fallos=$((fallos + 1)); else echo "  OK    $3"; fi
}
olvidar() {
	timeout 60 "$GODOT" --headless --path . --script res://pruebas/confianza_olvidar.gd -- "$@" >/dev/null 2>&1
}

echo "Prueba de confianza al primer uso (registros en $TMP)"
olvidar 127.0.0.2 $PUERTO
arrancar "$TMP/servidor.log" 70 --server --puerto=$PUERTO --mundo=inicio
sleep 6

arrancar "$TMP/sin_confiar.log" 12 --join=127.0.0.2 --puerto=$PUERTO --nombre=Dudoso --contrasena=secreto1 --bot=quieto
sleep 13
comprobar "$TMP/sin_confiar.log" "Mundo nuevo: 127.0.0.2:$PUERTO \(huella [0-9A-F:]{95}\)" "un mundo desconocido muestra su huella y pregunta"
no_contiene "$TMP/sin_confiar.log" "Conectado como" "sin confirmar no entra (ni manda la contraseña)"

arrancar "$TMP/confiado.log" 15 --join=127.0.0.2 --puerto=$PUERTO --nombre=Confiado --contrasena=secreto1 --bot=quieto --confiar-siempre
sleep 16
comprobar "$TMP/confiado.log" "Confías en 127.0.0.2:$PUERTO" "al confiar, el mundo se recuerda"
comprobar "$TMP/confiado.log" "Conectado como 'Confiado'" "y entra verificando el certificado"

arrancar "$TMP/conocido.log" 15 --join=127.0.0.2 --puerto=$PUERTO --nombre=Confiado --contrasena=secreto1 --bot=quieto
sleep 16
no_contiene "$TMP/conocido.log" "Mundo nuevo" "la segunda vez no pregunta"
comprobar "$TMP/conocido.log" "Conectado como 'Confiado'" "la segunda vez entra directo"

# Otro certificado recordado para ese mundo: como si fuera un impostor.
olvidar 127.0.0.2 $PUERTO --falso
arrancar "$TMP/cambio.log" 15 --join=127.0.0.2 --puerto=$PUERTO --nombre=Confiado --contrasena=secreto1 --bot=quieto
sleep 16
comprobar "$TMP/cambio.log" "El certificado CAMBIÓ en 127.0.0.2:$PUERTO" "si el certificado no coincide, avisa que cambió"
no_contiene "$TMP/cambio.log" "Conectado como" "y no entra sin confirmar"
wait

# El servidor de Rust también envía su certificado en la bienvenida.
CARDINAL="${CARDINAL:-../servidor/target/release/semilla-cardinal}"
if [ -x "$CARDINAL" ]; then
	CARDINAL="$(realpath "$CARDINAL")"; MUNDO="$(realpath mundos/inicio.seed)"
	olvidar 127.0.0.2 $PUERTO
	(cd "$TMP" && timeout 40 "$CARDINAL" --puerto=$PUERTO --mundo="$MUNDO" --nexus="$TMP/nexus" >"$TMP/rust.log" 2>&1 &)
	sleep 4
	arrancar "$TMP/rust_cliente.log" 15 --join=127.0.0.2 --puerto=$PUERTO --nombre=Confiado --contrasena=secreto1 --bot=quieto --confiar-siempre
	sleep 16
	comprobar "$TMP/rust_cliente.log" "Mundo nuevo: 127.0.0.2:$PUERTO" "el servidor de Rust envía su certificado"
	comprobar "$TMP/rust_cliente.log" "Conectado como 'Confiado'" "y se entra a él verificándolo"
	wait
else
	echo "  (sin $CARDINAL: se omite la parte de Rust)"
fi
olvidar 127.0.0.2 $PUERTO

if [ "$fallos" -eq 0 ]; then echo "RESULTADO: TODO BIEN (0 fallos)"; else echo "RESULTADO: $fallos FALLOS"; exit 1; fi

#!/usr/bin/env bash
# Prueba de las cuentas (especificacion/nexus.md, «Cuentas»): un personaje nuevo recibe su
# código de recuperación; con él pone otra contraseña (la vieja ya no entra); y con la actual
# la cambia por otra. Con el servidor de Godot (su Nexus) y con el de Rust (el suyo).
# Uso (desde la carpeta semilla): bash pruebas/prueba_cuentas.sh
set -u
cd "$(dirname "$0")/.."
GODOT="${GODOT:-godot}"
CARDINAL="${CARDINAL:-../servidor/target/release/semilla-cardinal}"
TMP="$(mktemp -d)"
fallos=0
comprobar() {  # comprobar <archivo> <patrón> <descripción>
	if grep -qE "$2" "$1" 2>/dev/null; then echo "  OK    $3"; else echo "  FALLO $3 (ver $1)"; fallos=$((fallos + 1)); fi
}
entrar() {  # entrar <log> <puerto> <opciones...>
	local log=$1 puerto=$2; shift 2
	timeout 25 "$GODOT" --headless --path . -- --join=127.0.0.1 --puerto=$puerto --nombre=Kazuto "$@" \
		--salir-tras=4 $CERT >"$log" 2>&1
}
charlar() {  # charlar <log> <puerto> <texto>: entra, escribe en el chat y sale
	timeout 25 "$GODOT" --headless --path . -- --join=127.0.0.1 --puerto=$2 --nombre=Kazuto --contrasena=tercera3 \
		--chat-al-entrar="$3" --salir-tras=9 $CERT >"$1" 2>&1
}
probar() {  # probar <prefijo> <puerto>
	local n=$1 p=$2
	entrar "$TMP/${n}_1.log" $p --contrasena=primera1
	local codigo
	codigo="$(grep -oE "código de recuperación es [2-9A-Z]{4}-[2-9A-Z]{4}-[2-9A-Z]{4}" "$TMP/${n}_1.log" | head -1 | awk '{print $NF}')"
	entrar "$TMP/${n}_2.log" $p --contrasena=segunda2 --recuperar="${codigo:-NADA}"
	entrar "$TMP/${n}_3.log" $p --contrasena=primera1
	entrar "$TMP/${n}_4.log" $p --contrasena=segunda2 --contrasena-nueva=tercera3
	entrar "$TMP/${n}_5.log" $p --contrasena=tercera3
	charlar "$TMP/${n}_6.log" $p "/perfil Me gusta explorar mazmorras"
	charlar "$TMP/${n}_7.log" $p "/perfil"
	comprobar "$TMP/${n}_1.log" "Tu código de recuperación es [2-9A-Z]{4}-[2-9A-Z]{4}-[2-9A-Z]{4}" "el personaje nuevo recibe su código de recuperación"
	comprobar "$TMP/${n}_2.log" "Contraseña cambiada con tu código de recuperación" "con el código pone otra contraseña"
	comprobar "$TMP/${n}_2.log" "Tu código de recuperación es [2-9A-Z]{4}" "y recibe un código nuevo (el usado se gasta)"
	comprobar "$TMP/${n}_3.log" "Contraseña incorrecta para 'Kazuto'" "la contraseña vieja ya no entra"
	comprobar "$TMP/${n}_4.log" "\[Aviso\] Contraseña cambiada\.$" "con la actual, la cambia por otra"
	comprobar "$TMP/${n}_5.log" "Bienvenido de vuelta a .*, Kazuto" "y entra con la nueva"
	comprobar "$TMP/${n}_6.log" "Tu frase quedó en tu perfil: «Me gusta explorar mazmorras»" "/perfil frase pone su frase"
	comprobar "$TMP/${n}_7.log" "Perfil de Kazuto — nivel [0-9]+ · «Me gusta explorar mazmorras»\. Mundos visitados: 1" "y queda guardada en el Nexus (al volver, /perfil la muestra)"
}
echo "Prueba de las cuentas (registros en $TMP)"
CERT=""
timeout 120 "$GODOT" --headless --path . -- --server --mundo=res://pruebas/arena_a.seed --puerto=7981 --nexus="$TMP/n1" >"$TMP/godot_servidor.log" 2>&1 &
servidor=$!
sleep 5
echo "Servidor de Godot:"
probar godot 7981
kill $servidor 2>/dev/null
if [ -x "$CARDINAL" ]; then
	CARDINAL="$(realpath "$CARDINAL")"; MUNDO="$(realpath pruebas/arena_a.seed)"
	(cd "$TMP" && timeout 120 "$CARDINAL" --mundo="$MUNDO" --puerto=7982 --nexus="$TMP/n2" >"$TMP/rust_servidor.log" 2>&1 &)
	sleep 2
	CERT="--cert-servidor=$TMP/tls/mundo.crt"
	echo "Servidor de Rust:"
	probar rust 7982
	pkill -f "^$CARDINAL --mundo=$MUNDO --puerto=7982" 2>/dev/null
fi
if grep -q "SCRIPT ERROR" "$TMP"/*.log; then echo "  FALLO hay errores de script"; fallos=$((fallos + 1)); fi
if grep -rqE "primera1|segunda2|tercera3" "$TMP"/n1 "$TMP"/n2 2>/dev/null; then echo "  FALLO una contraseña quedó en claro en el Nexus"; fallos=$((fallos + 1)); else echo "  OK    ninguna contraseña queda en claro en el Nexus"; fi
if [ "$fallos" -eq 0 ]; then echo "RESULTADO: TODO BIEN (0 fallos)"; else echo "RESULTADO: $fallos FALLOS"; exit 1; fi

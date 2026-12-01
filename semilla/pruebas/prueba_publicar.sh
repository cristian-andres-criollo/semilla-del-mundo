#!/usr/bin/env bash
# Prueba de «Publicar mi mundo»: el juego arranca el servidor de Rust que viene
# con él (sin comandos), entra a jugar, una amiga se une con la IP y el puerto
# (confirmando la huella), y al cerrar el juego el servidor se detiene.
# Uso (desde la carpeta semilla):
#   bash pruebas/prueba_publicar.sh
#   GODOT=... SERVIDORES=../servidor/target/release bash pruebas/prueba_publicar.sh
set -u

GODOT="${GODOT:-godot}"
SERVIDORES="${SERVIDORES:-../servidor/target/release}"
TMP="$(mktemp -d)"
PUERTO=7840
fallos=0

comprobar() {  # comprobar <archivo> <patrón> <descripción>
	if grep -qE "$2" "$1" 2>/dev/null; then
		echo "  OK    $3"
	else
		echo "  FALLO $3"
		fallos=$((fallos + 1))
	fi
}

echo "Prueba de «Publicar mi mundo» (Godot: $GODOT, servidores: $SERVIDORES, registros en $TMP)"
timeout 40 "$GODOT" --headless --path . -- --publicar=inicio --servidores="$SERVIDORES" --puerto=$PUERTO \
	--nombre=Anfitriona --contrasena=clave123 --salir-tras=24 --avatares="$TMP/av1" >"$TMP/anfitriona.log" 2>&1 &
juego=$!
for _ in $(seq 1 40); do grep -q "está publicado en" "$TMP/anfitriona.log" 2>/dev/null && break; sleep 0.5; done
# La amiga solo necesita la IP y el puerto: la primera vez confirma la huella
# (127.0.0.2: otra dirección de esta PC, para que el mundo no sea «propio»).
timeout 60 "$GODOT" --headless --path . --script res://pruebas/confianza_olvidar.gd -- 127.0.0.2 $PUERTO >/dev/null 2>&1
timeout 20 "$GODOT" --headless --path . -- --join=127.0.0.2 --puerto=$PUERTO --nombre=Amiga --contrasena=clave123 \
	--confiar-siempre --salir-tras=10 --avatares="$TMP/av2" >"$TMP/amiga.log" 2>&1
timeout 60 "$GODOT" --headless --path . --script res://pruebas/confianza_olvidar.gd -- 127.0.0.2 $PUERTO >/dev/null 2>&1
# Sin los servidores junto al juego, un aviso claro.
timeout 20 "$GODOT" --headless --path . -- --publicar=inicio --servidores="$TMP/no-existe" --puerto=7841 \
	--salir-tras=3 --avatares="$TMP/av3" >"$TMP/sin_servidores.log" 2>&1
wait $juego
sleep 2

echo "Publicar:"
comprobar "$TMP/anfitriona.log" "\[Publicar\] Arrancando el servidor de 'inicio' en el puerto $PUERTO" "el juego arranca el servidor del mundo elegido"
comprobar "$TMP/anfitriona.log" "\[Servidor\] \[Red\] Servidor escuchando en el puerto $PUERTO .*cifrado TLS.*Cardinal sin Godot, Rust" "es el Cardinal de Rust, cifrado (con su certificado nuevo)"
comprobar "$TMP/anfitriona.log" "\[Servidor\] \[Cardinal\] Autónomo: moderación" "con el Cardinal autónomo"
comprobar "$TMP/anfitriona.log" "Tu mundo 'inicio' está publicado en .*:$PUERTO" "dice dónde quedó publicado y qué compartir"
comprobar "$TMP/anfitriona.log" "\[Aviso\] (¡Bienvenido a la Semilla|Bienvenido de vuelta a .*), Anfitriona" "la anfitriona entra a jugar en su mundo"
echo "Una amiga se une:"
comprobar "$TMP/amiga.log" "\[Aviso\] (¡Bienvenido a la Semilla|Bienvenido de vuelta a .*), Amiga" "con la IP y el puerto (confirmando la huella), la amiga entra"
comprobar "$TMP/anfitriona.log" "\[Servidor\] \[Cardinal\] (¡Bienvenido a la Semilla|Bienvenido de vuelta a .*), Amiga" "la anfitriona la ve llegar (en la consola del servidor)"
echo "Cerrar:"
comprobar "$TMP/anfitriona.log" "\[Publicar\] Servidor detenido" "al cerrar el juego, el servidor se detiene"
if pgrep -f "semilla-cardinal --mundo=.*publicar/inicio.*--puerto=$PUERTO" >/dev/null; then
	echo "  FALLO no queda ningún servidor en marcha"; fallos=$((fallos + 1))
	pkill -f "semilla-cardinal --mundo=.*publicar/inicio.*--puerto=$PUERTO"
else
	echo "  OK    no queda ningún servidor en marcha"
fi
comprobar "$TMP/sin_servidores.log" "No se encontró el servidor .*Viene junto al juego en la descarga completa" "sin los servidores, un aviso claro"

echo
if [ "$fallos" -eq 0 ]; then
	echo "RESULTADO: TODO BIEN (0 fallos)"
	exit 0
fi
echo "RESULTADO: HAY FALLOS ($fallos fallos)"
exit 1

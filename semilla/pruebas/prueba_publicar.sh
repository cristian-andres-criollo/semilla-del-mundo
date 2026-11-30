#!/usr/bin/env bash
# Prueba de «Publicar mi mundo»: el juego arranca el servidor de Rust que viene
# con él (sin comandos), entra a jugar, una amiga se une con el certificado que
# se creó, y al cerrar el juego el servidor se detiene.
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
# La amiga solo necesita la IP y el certificado que creó el juego.
cert=$(sed -nE 's/.*Para que otros entren: tu IP y el certificado (.*\.crt)\.$/\1/p' "$TMP/anfitriona.log" | head -1)
cp "$cert" "$TMP/mundo.crt" 2>/dev/null
timeout 20 "$GODOT" --headless --path . -- --join=127.0.0.1 --puerto=$PUERTO --nombre=Amiga --contrasena=clave123 \
	--cert-servidor="$TMP/mundo.crt" --salir-tras=10 --avatares="$TMP/av2" >"$TMP/amiga.log" 2>&1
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
comprobar "$TMP/anfitriona.log" "\[Aviso\] ¡Bienvenido a la Semilla, Anfitriona!" "la anfitriona entra a jugar en su mundo"
echo "Una amiga se une:"
comprobar "$TMP/amiga.log" "\[Aviso\] ¡Bienvenido a la Semilla, Amiga!" "con la IP y el certificado, la amiga entra"
comprobar "$TMP/anfitriona.log" "\[Servidor\] \[Cardinal\] ¡Bienvenido a la Semilla, Amiga!" "la anfitriona la ve llegar (en la consola del servidor)"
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

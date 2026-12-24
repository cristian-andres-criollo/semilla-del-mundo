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
# Un router falso con UPnP (pruebas/router_falso.py): el juego le pide abrir el puerto.
timeout 45 python3 -I pruebas/router_falso.py --ssdp=19000 --http=19001 --segundos=44 >"$TMP/router.log" 2>&1 &
router=$!
sleep 1
timeout 40 "$GODOT" --headless --path . -- --publicar=inicio --servidores="$SERVIDORES" --puerto=$PUERTO \
	--upnp-ssdp=127.0.0.1:19000 \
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
# Un router que no quiere abrir el puerto: el juego lo dice claro. Arranca justo antes (si arrancara al
# principio, en una máquina lenta ya se habría apagado).
timeout 25 python3 -I pruebas/router_falso.py --ssdp=19010 --http=19011 --rechazar --segundos=24 >"$TMP/router_terco.log" 2>&1 &
router_terco=$!
sleep 1
timeout 20 "$GODOT" --headless --path . -s res://pruebas/upnp_probar.gd -- 127.0.0.1:19010 7850 >"$TMP/upnp_terco.log" 2>&1
# Sin router (nadie responde): no se cuelga, avisa.
timeout 20 "$GODOT" --headless --path . -s res://pruebas/upnp_probar.gd -- 127.0.0.1:19020 7851 >"$TMP/upnp_nadie.log" 2>&1
wait $juego
sleep 2
kill $router $router_terco 2>/dev/null   # que no queden ocupando los puertos

echo "Publicar:"
comprobar "$TMP/anfitriona.log" "\[Publicar\] Arrancando el servidor de 'inicio' en el puerto $PUERTO" "el juego arranca el servidor del mundo elegido"
comprobar "$TMP/anfitriona.log" "\[Servidor\] \[Red\] Servidor escuchando en el puerto $PUERTO .*cifrado TLS.*Cardinal sin Godot, Rust" "es el Cardinal de Rust, cifrado (con su certificado nuevo)"
comprobar "$TMP/anfitriona.log" "\[Servidor\] \[Cardinal\] Autónomo: moderación" "con el Cardinal autónomo"
comprobar "$TMP/anfitriona.log" "Tu mundo 'inicio' está publicado en .*:$PUERTO" "dice dónde quedó publicado y qué compartir"
comprobar "$TMP/anfitriona.log" "\[Aviso\] (¡Bienvenido a la Semilla|Bienvenido de vuelta a .*), Anfitriona" "la anfitriona entra a jugar en su mundo"
echo "Una amiga se une:"
comprobar "$TMP/amiga.log" "\[Aviso\] (¡Bienvenido a la Semilla|Bienvenido de vuelta a .*), Amiga" "con la IP y el puerto (confirmando la huella), la amiga entra"
comprobar "$TMP/anfitriona.log" "\[Servidor\] \[Cardinal\] (¡Bienvenido a la Semilla|Bienvenido de vuelta a .*), Amiga" "la anfitriona la ve llegar (en la consola del servidor)"
echo "UPnP (abrir el puerto en el router solo):"
comprobar "$TMP/router.log" "AddPortMapping NewExternalPort=$PUERTO NewProtocol=TCP NewInternalClient=[0-9.]+ NewPortMappingDescription=Semilla del Mundo" "el juego encuentra el router y le pide abrir el puerto"
comprobar "$TMP/anfitriona.log" "\[UPnP\] Puerto $PUERTO abierto en el router .*IP pública: 203.0.113.7" "el router lo abre y el juego conoce la IP pública"
comprobar "$TMP/anfitriona.log" "Desde internet entran con 203.0.113.7:$PUERTO" "dice qué compartir para entrar desde internet"
comprobar "$TMP/router.log" "DeletePortMapping $PUERTO" "al cerrar, vuelve a cerrar el puerto"
comprobar "$TMP/upnp_terco.log" "no quiso abrir el puerto 7850 \(error 718: ConflictInMappingEntry\).*\"ok\":false" "si el router no quiere, explica por qué"
comprobar "$TMP/upnp_nadie.log" "no se encontró un router con UPnP.*\"ok\":false" "sin router, no se cuelga y lo dice"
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

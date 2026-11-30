#!/usr/bin/env bash
# Prueba de la edición colaborativa en red, sin ventana: una anfitriona y tres
# invitados (bots de pruebas/bot_editor.gd) editan el mismo mundo a la vez.
# Uso (desde la carpeta semilla):
#   bash pruebas/prueba_colaboracion.sh
#   GODOT=/ruta/a/godot bash pruebas/prueba_colaboracion.sh
# Usa el puerto 7920. Guarda el resultado en la carpeta del usuario como
# prueba_colaboracion.seed (no toca los mundos del proyecto).
set -u

GODOT="${GODOT:-godot}"
TMP="$(mktemp -d)"
PUERTO=7920
CLAVE="semilla123"
fallos=0

arrancar() {  # arrancar <log> <segundos> <args...>
	local log="$1" segundos="$2"; shift 2
	timeout "$segundos" "$GODOT" --headless --path . -- "$@" >"$log" 2>&1 &
}

comprobar() {  # comprobar <archivo> <patrón> <descripción>
	if grep -qE "$2" "$1"; then
		echo "  OK    $3"
	else
		echo "  FALLO $3"
		fallos=$((fallos + 1))
	fi
}

echo "Prueba de edición colaborativa (Godot: $GODOT, registros en $TMP)"
COMUN=(--editor-unirse=127.0.0.1 --puerto=$PUERTO)
# El cifrado usa el certificado de esta PC: se crea antes (si no existe)
# para que la anfitriona no lo cree mientras los bots ya lo están leyendo.
timeout 120 "$GODOT" --headless --path . -- --crear-certificado >"$TMP/certificado.log" 2>&1
arrancar "$TMP/ana.log" 28 --editor-servidor=res://pruebas/arena_a.seed --puerto=$PUERTO --nombre=Ana --clave-edicion=$CLAVE --bot-editor=ana
sleep 2
arrancar "$TMP/beto.log" 22 "${COMUN[@]}" --nombre=Beto --clave-edicion=$CLAVE --bot-editor=beto --salir-tras=18
arrancar "$TMP/caro.log" 22 "${COMUN[@]}" --nombre=Caro --clave-edicion=$CLAVE --bot-editor=caro --salir-tras=18
arrancar "$TMP/intruso.log" 8 "${COMUN[@]}" --nombre=Intruso --clave-edicion=otra-clave
sleep 6
arrancar "$TMP/dani.log" 16 "${COMUN[@]}" --nombre=Dani --clave-edicion=$CLAVE --bot-editor=dani --salir-tras=12
wait

echo "Entrar y salir:"
comprobar "$TMP/ana.log"     "Sesión de edición abierta en el puerto $PUERTO" "la anfitriona abre la sesión"
comprobar "$TMP/ana.log"     "Sesión de edición en el puerto $PUERTO \(protocolo Semilla 1 para el editor sobre WebSocket, cifrado TLS\)" "la sesión habla el protocolo propio (WebSocket + TLS)"
comprobar "$TMP/beto.log"    "cifrado TLS, verificando el certificado del anfitrión" "el invitado verifica el certificado del anfitrión"
comprobar "$TMP/beto.log"    "Editando 'Arena de pruebas A' con " "el invitado recibe el mundo completo al unirse"
comprobar "$TMP/ana.log"     "\[Editor\] Beto entró a editar" "aviso cuando alguien entra"
comprobar "$TMP/caro.log"    "\[Editor\] Dani entró a editar" "los demás invitados también reciben el aviso"
comprobar "$TMP/ana.log"     "\[Editor\] Beto salió de la sesión" "aviso cuando alguien sale"
comprobar "$TMP/intruso.log" "Clave de edición incorrecta" "sin la clave de la sesión no se entra"
comprobar "$TMP/dani.log"    "\[BotEditor\] dani en la sesión" "quien llega tarde recibe el mundo ya editado"

echo "Ver a los demás:"
comprobar "$TMP/ana.log"  "Veo el cursor de Beto" "la anfitriona ve el cursor de un invitado"
comprobar "$TMP/beto.log" "Veo el cursor de Ana" "un invitado ve el cursor de la anfitriona"
comprobar "$TMP/beto.log" "Veo el cursor de Caro" "un invitado ve el cursor de otro invitado"

echo "Validación del anfitrión:"
comprobar "$TMP/ana.log"  "Rechazada una operación de Beto: la posición debe ser" "una operación mal formada se rechaza"
comprobar "$TMP/caro.log" "rechazó mi cambio: no existe el tipo de enemigo 'dragon'" "un tipo de enemigo inexistente se rechaza"
comprobar "$TMP/ana.log"  "Rechazada una operación de Ana: no existe el tipo" "también se valida a la anfitriona"
comprobar "$TMP/caro.log" "rechazó mi cambio: ese elemento ya no existe" "borrar dos veces lo mismo se rechaza"
comprobar "$TMP/caro.log" "rechazó mi cambio: Vas demasiado rápido" "el anti-spam frena una ráfaga"
comprobar "$TMP/ana.log"  "Ana guarda: bien" "la anfitriona guarda el mundo"

echo "Todos terminan con el mismo mundo:"
# Ana: 5 bloques - 1 deshecho - 1 que borró Beto o Caro; Beto: 6 - 1 deshecho;
# Caro: 6 - 1 borrado; Dani: 1. Más el suelo de la arena.
ESPERADO="bloques=15 ana=3 beto=5 caro=5 dani=1 enemigos=2 portales=2 aparicion=\[3\.0,1\.0,3\.0\]"
for quien in ana beto caro dani; do
	comprobar "$TMP/$quien.log" "Final $quien: $ESPERADO" "$quien ve el resultado esperado"
done
for quien in beto caro dani; do
	comprobar "$TMP/$quien.log" "Tu copia es idéntica" "$quien comprueba que su copia es igual a la guardada"
done
huellas=$(grep -h "\[BotEditor\] Final" "$TMP"/{ana,beto,caro,dani}.log | sed -nE 's/.*huella=([0-9a-f]+).*/\1/p' | sort -u)
if [ "$(echo "$huellas" | grep -c .)" -eq 1 ]; then
	echo "  OK    las cuatro copias tienen la misma huella ($huellas)"
else
	echo "  FALLO las copias difieren: $(echo $huellas)"
	fallos=$((fallos + 1))
fi
archivo=$(sed -nE 's/.*\[Editor\] Guardado (.*prueba_colaboracion\.seed) \(huella.*/\1/p' "$TMP/ana.log" | tail -1)
if [ -n "$archivo" ] && [ -f "$archivo" ] && [ "$(md5sum "$archivo" | cut -d' ' -f1)" = "$huellas" ]; then
	echo "  OK    el archivo guardado es exactamente esa copia"
else
	echo "  FALLO el archivo guardado es exactamente esa copia (${archivo:-no se guardó})"
	fallos=$((fallos + 1))
fi

echo "Errores de script:"
if grep -l "SCRIPT ERROR" "$TMP"/*.log >/dev/null 2>&1; then
	echo "  FALLO hay errores de script:"
	grep -h -A2 "SCRIPT ERROR" "$TMP"/*.log | head -20
	fallos=$((fallos + 1))
else
	echo "  OK    ningún registro tiene errores de script"
fi

if [ "$fallos" -ne 0 ]; then
	echo "--- Últimas líneas de cada registro ---"
	for f in "$TMP"/*.log; do echo "== $(basename "$f")"; grep -vE "Unreferenced|string_name|RID alloc|PagedAlloc|^\s*$" "$f" | tail -12; done
fi
echo "RESULTADO: $([ "$fallos" -eq 0 ] && echo "TODO BIEN" || echo "HAY FALLOS") ($fallos fallos)"
exit "$fallos"

#!/usr/bin/env bash
# Prueba del modo realidad virtual (OpenXR) SIN visor de verdad: usa Monado,
# un entorno OpenXR libre, con un visor simulado ("qwerty") y sin compositor
# gráfico (XRT_COMPOSITOR_NULL). Comprueba que el juego entra en modo VR,
# recibe la posición de la cabeza y entra en un servidor normal; y que sin
# visor el juego sigue en la pantalla.
#
# Necesita (Linux): monado-service, xvfb-run y Vulkan por software:
#   sudo apt-get install monado-service libopenxr1-monado mesa-vulkan-drivers xvfb
# Si no están, la prueba se omite (no falla).
# Uso (desde la carpeta semilla):
#   bash pruebas/prueba_vr.sh
#   GODOT=/ruta/a/godot bash pruebas/prueba_vr.sh
set -u

GODOT="${GODOT:-godot}"
TMP="$(mktemp -d)"
PUERTO=7930
fallos=0

comprobar() {  # comprobar <archivo> <patrón> <descripción>
	if grep -qE "$2" "$1"; then
		echo "  OK    $3"
	else
		echo "  FALLO $3"
		fallos=$((fallos + 1))
	fi
}

echo "Prueba de realidad virtual (Godot: $GODOT, registros en $TMP)"

# Sin visor: con --xr-mode on pero sin entorno OpenXR, el juego sigue en la pantalla.
timeout 60 "$GODOT" --headless --path . -- --crear-certificado >"$TMP/certificado.log" 2>&1
timeout 120 "$GODOT" --headless --path . -- --server --mundo=res://pruebas/arena_a.seed --puerto=$PUERTO \
	--nexus="$TMP/nexus" --avatares="$TMP/c_servidor" >"$TMP/servidor.log" 2>&1 &
SERVIDOR=$!
sleep 3
XR_RUNTIME_JSON=/nada.json timeout 15 "$GODOT" --headless --path . --xr-mode on -- --join=127.0.0.1 --puerto=$PUERTO \
	--nombre=SinVisor --contrasena=clave123 --avatares="$TMP/c_sin" --vr --salir-tras=8 >"$TMP/sin_visor.log" 2>&1

echo "Sin visor:"
comprobar "$TMP/sin_visor.log" "\[VR\] No hay visor de realidad virtual" "avisa que no hay visor"
comprobar "$TMP/sin_visor.log" "Bienvenido a la Semilla, SinVisor" "y juega en la pantalla igual"

if ! command -v monado-service >/dev/null 2>&1 || ! command -v xvfb-run >/dev/null 2>&1; then
	echo "Con visor simulado: OMITIDA (falta monado-service o xvfb-run)"
else
	export XDG_RUNTIME_DIR="$TMP/xdg"
	mkdir -p "$XDG_RUNTIME_DIR" && chmod 700 "$XDG_RUNTIME_DIR"
	# Monado lee su entrada estándar: se le da una tubería que no se cierra.
	( sleep 90 | XRT_COMPOSITOR_NULL=1 QWERTY_ENABLE=1 timeout 90 monado-service >"$TMP/monado.log" 2>&1 ) &
	MONADO=$!
	# Esperar a que Monado esté listo (crea su conexión en XDG_RUNTIME_DIR): con la
	# máquina cargada puede tardar más de unos segundos.
	for _ in $(seq 1 60); do
		[ -S "$XDG_RUNTIME_DIR/monado_comp_ipc" ] && break
		sleep 0.5
	done
	# En una máquina sin tarjeta gráfica (como GitHub Actions) cada cuadro puede tardar
	# segundos: por eso se le da tiempo y no se comprueba nada que exija jugar fluido.
	timeout 75 xvfb-run -a "$GODOT" --path . --xr-mode on -- --join=127.0.0.1 --puerto=$PUERTO \
		--nombre=Visora --contrasena=clave123 --avatares="$TMP/c_visora" --bot=quieto --salir-tras=45 >"$TMP/visora.log" 2>&1

	echo "Con visor simulado (Monado):"
	comprobar "$TMP/visora.log" "OpenXR: Running on OpenXR runtime" "OpenXR arranca con el entorno simulado"
	comprobar "$TMP/visora.log" "\[VR\] Modo realidad virtual activo" "el juego entra en modo realidad virtual"
	comprobar "$TMP/visora.log" "\[VR\] Cabeza a 1\.[0-9]+ m del suelo" "recibe la posición de la cabeza del visor"
	comprobar "$TMP/visora.log" "Bienvenido a la Semilla, Visora" "juega en un servidor normal"
fi

# Cerrar el servidor y Monado: no dejar puertos ni procesos para la siguiente prueba.
kill "$SERVIDOR" 2>/dev/null
# Solo el Monado de esta prueba ("timeout" pasa la señal a monado-service).
[ -n "${MONADO:-}" ] && pkill -P "$MONADO" 2>/dev/null
wait 2>/dev/null

echo "Errores de script:"
if grep -l "SCRIPT ERROR" "$TMP"/*.log >/dev/null 2>&1; then
	echo "  FALLO hay errores de script:"
	grep -h -A2 "SCRIPT ERROR" "$TMP"/*.log | head -20
	fallos=$((fallos + 1))
else
	echo "  OK    ningún registro tiene errores de script"
fi

if [ "$fallos" -ne 0 ]; then
	for f in "$TMP"/*.log; do echo "== $(basename "$f")"; grep -vE "VK_FORMAT|^\s*$" "$f" | tail -8; done
fi
echo "RESULTADO: $([ "$fallos" -eq 0 ] && echo "TODO BIEN" || echo "HAY FALLOS") ($fallos fallos)"
exit "$fallos"

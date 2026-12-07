#!/usr/bin/env bash
# Prueba del relevo (especificacion/relevo.md): la anfitriona publica su mundo y recibe un
# código corto; una amiga entra solo con ese código, sin IP ni puertos abiertos. El relevo
# copia bytes cifrados de punta a punta. También: la lista de mundos públicos y un código malo.
# Uso (desde la carpeta semilla): bash pruebas/prueba_relevo.sh
set -u
cd "$(dirname "$0")/.."
GODOT="${GODOT:-godot}"
SERVIDORES="${SERVIDORES:-../servidor/target/release}"
RELEVO="$SERVIDORES/semilla-relevo"
TMP="$(mktemp -d)"
PUERTO_RELEVO=7795
fallos=0
comprobar() {  # comprobar <archivo> <patrón> <descripción>
	if grep -qE "$2" "$1" 2>/dev/null; then echo "  OK    $3"; else echo "  FALLO $3 (ver $1)"; fallos=$((fallos + 1)); fi
}
echo "Prueba del relevo (registros en $TMP)"
timeout 60 "$RELEVO" --puerto=$PUERTO_RELEVO >"$TMP/relevo.log" 2>&1 &
relevo=$!
sleep 1
timeout 50 "$GODOT" --headless --path . -- --publicar=inicio --servidores="$SERVIDORES" --puerto=7846 --sin-upnp \
	--relevo=127.0.0.1:$PUERTO_RELEVO --publico --nombre=Anfitriona --contrasena=clave123 --salir-tras=30 \
	--avatares="$TMP/av1" >"$TMP/anfitriona.log" 2>&1 &
juego=$!
CODIGO=""
for _ in $(seq 1 60); do
	CODIGO="$(grep -oE "código SEMILLA-[2-9A-Z]{4}" "$TMP/anfitriona.log" 2>/dev/null | head -1 | cut -d' ' -f2)"
	[ -n "$CODIGO" ] && break
	sleep 0.5
done
echo "  (código: ${CODIGO:-ninguno})"
curl -s "http://127.0.0.1:$PUERTO_RELEVO/mundos" >"$TMP/mundos.json"
timeout 25 "$GODOT" --headless --path . -- --join="$CODIGO" --relevo=127.0.0.1:$PUERTO_RELEVO --nombre=Amiga \
	--contrasena=clave123 --confiar-siempre --salir-tras=12 --diagnostico --avatares="$TMP/av2" >"$TMP/amiga.log" 2>&1
timeout 15 "$GODOT" --headless --path . -- --join=SEMILLA-ZZZZ --relevo=127.0.0.1:$PUERTO_RELEVO --nombre=Perdida \
	--contrasena=clave123 --confiar-siempre --salir-tras=6 --avatares="$TMP/av3" >"$TMP/codigo_malo.log" 2>&1
wait $juego
kill $relevo 2>/dev/null
echo "Relevo:"
comprobar "$TMP/relevo.log" "\[Relevo\] Escuchando en el puerto $PUERTO_RELEVO" "el relevo arranca"
comprobar "$TMP/anfitriona.log" "\[Relevo\] Tu mundo tiene el código SEMILLA-[2-9A-Z]{4}" "al publicar, el mundo recibe un código corto"
comprobar "$TMP/mundos.json" "\"codigo\":\"$CODIGO\",\"nombre\":\"Pradera de Inicio\"" "aparece en la lista de mundos públicos"
comprobar "$TMP/amiga.log" "Conectando con el código $CODIGO por el relevo" "la amiga entra solo con el código"
comprobar "$TMP/amiga.log" "\[Aviso\] (¡Bienvenido a la Semilla|Bienvenido de vuelta a .*), Amiga" "y juega en el mundo de la anfitriona"
comprobar "$TMP/amiga.log" "Amiga Nv[0-9]+ HP" "el juego va por el relevo (posiciones y estado)"
comprobar "$TMP/anfitriona.log" "\[Servidor\] \[Cardinal\] (¡Bienvenido a la Semilla|Bienvenido de vuelta a .*), Amiga" "la anfitriona la ve llegar"
comprobar "$TMP/codigo_malo.log" "No se pudo entrar con el código SEMILLA-ZZZZ: no existe ese codigo" "un código que no existe se explica"
if grep -q "SCRIPT ERROR" "$TMP"/*.log; then echo "  FALLO hay errores de script"; fallos=$((fallos + 1)); fi
if [ "$fallos" -eq 0 ]; then echo "RESULTADO: TODO BIEN (0 fallos)"; else echo "RESULTADO: $fallos FALLOS"; exit 1; fi

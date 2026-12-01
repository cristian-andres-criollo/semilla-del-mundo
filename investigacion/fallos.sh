#!/usr/bin/env bash
# Experimento de aislamiento de fallos (línea de investigación 3 del tratado MVJM).
#
# Para cada subsistema del servidor (Cardinal en Rust) se provoca un fallo (pánico)
# mientras un jugador bot juega 30 s, en tres escenarios:
#   persistente   un fallo cada 4 s con supervisor (debe saltar el cortacircuitos)
#   transitorio   un fallo cada 12 s con supervisor (debe recuperarse solo)
#   sin           un fallo cada 4 s sin supervisor
# Los dos modos:
#   con supervisor   (por defecto): solo ese subsistema se detiene y se reintenta
#   sin supervisor   (--sin-supervisor, como antes): el primer fallo reinicia el servidor
# Se mide: si el servidor siguió en línea, si el jugador perdió la conexión, cuántos
# fallos hubo, cuántos reinicios del subsistema, cuánto tiempo estuvo detenido y si
# terminó apagado (cortacircuitos). El informe queda en investigacion/informes/.
# Uso (desde la raíz del repositorio): bash investigacion/fallos.sh
set -u
cd "$(dirname "$0")/../semilla"
GODOT="${GODOT:-godot}"
CARDINAL="$(realpath "${CARDINAL:-../servidor/target/release/semilla-cardinal}")"
MUNDO="$(realpath pruebas/arena_eventos.seed)"
TMP="$(mktemp -d)"
SUBSISTEMAS="ia eventos encargos equilibrio vigilancia archivos mensajes"
DURACION=30
echo "Experimento de fallos (registros en $TMP)"
timeout 120 "$GODOT" --headless --path . -- --crear-certificado="$TMP/mundo" >/dev/null 2>&1

correr() {  # correr <escenario> <subsistema> <puerto>
	local modo="$1" sub="$2" puerto="$3" dir="$TMP/$1-$2"
	local cada=4
	[ "$modo" = "transitorio" ] && cada=12
	mkdir -p "$dir"
	local extra=()
	[ "$modo" = "sin" ] && extra=(--sin-supervisor)
	(cd "$dir" && timeout $((DURACION + 10)) "$CARDINAL" --mundo="$MUNDO" --puerto="$puerto" --nexus="$dir/nexus" \
		--cert="$TMP/mundo.crt" --llave="$TMP/mundo.key" --inyectar-fallo="$sub:$cada" \
		--estado-supervisor="$dir/estado.json" "${extra[@]}" >"$dir/servidor.log" 2>&1; echo "$?" >"$dir/salida") &
	sleep 3
	timeout "$DURACION" "$GODOT" --headless --path . -- --join=127.0.0.1 --puerto="$puerto" --nombre=Probador \
		--contrasena=clave123 --cert-servidor="$TMP/mundo.crt" --bot=npc --diagnostico --salir-tras=$((DURACION - 4)) \
		--avatares="$dir/av" >"$dir/cliente.log" 2>&1 &
}

for modo in persistente transitorio sin; do
	puerto=7600
	for sub in $SUBSISTEMAS; do
		correr "$modo" "$sub" "$puerto"
		puerto=$((puerto + 1))
	done
	wait
done
cd ..
python3 investigacion/analizar_fallos.py "$TMP" $SUBSISTEMAS

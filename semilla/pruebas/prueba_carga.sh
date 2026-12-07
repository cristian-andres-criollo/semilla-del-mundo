#!/usr/bin/env bash
# Prueba de carga: N jugadores bot (pruebas/carga.py, sin Godot) en un mundo grande
# (pruebas/arena_carga.seed: 300 × 300 m, 60 enemigos) con el Cardinal de Rust.
# Comprueba que entran todos, que responde rápido y que el interés por zonas funciona
# (cada jugador recibe solo lo que tiene cerca y nunca el inventario de otro).
# Uso (desde la carpeta semilla): BOTS=100 bash pruebas/prueba_carga.sh
#   SERVIDOR=godot: el mismo mundo con el servidor de Godot (GODOT=ruta del motor).
set -u
cd "$(dirname "$0")/.."
CARDINAL="$(realpath "${CARDINAL:-../servidor/target/release/semilla-cardinal}")"
BOTS="${BOTS:-60}"
TMP="$(mktemp -d)"
fallos=0
echo "Prueba de carga con $BOTS bots (registros en $TMP)"
"$CARDINAL" --crear-certificado="$TMP/mundo" >/dev/null 2>&1
MUNDO="$(realpath pruebas/arena_carga.seed)"
if [ "${SERVIDOR:-rust}" = "godot" ]; then
	GODOT="${GODOT:-godot}"
	timeout 90 "$GODOT" --headless --path . -- --server --mundo="$MUNDO" --puerto=7965 --nexus="$TMP/nexus" \
		--cert="$TMP/mundo.crt" --llave="$TMP/mundo.key" >"$TMP/servidor.log" 2>&1 &
	PID=$!
	for _ in $(seq 1 40); do grep -q "Servidor escuchando" "$TMP/servidor.log" 2>/dev/null && break; sleep 0.5; done
	PID="$(pgrep -P "$PID" | head -1 || echo "$PID")"
else
	(cd "$TMP" && timeout 90 "$CARDINAL" --mundo="$MUNDO" --puerto=7965 --nexus="$TMP/nexus" \
		--cert="$TMP/mundo.crt" --llave="$TMP/mundo.key" >"$TMP/servidor.log" 2>&1 &)
	sleep 2
	PID="$(pgrep -f "^$CARDINAL --mundo=.*arena_carga" | head -1)"
fi
python3 -I pruebas/carga.py --puerto=7965 --cert="$TMP/mundo.crt" --bots="$BOTS" --segundos=15 --pid="${PID:-0}" \
	--json="$TMP/carga.json" | tee "$TMP/carga.log"
pkill -f "^$CARDINAL --mundo=.*arena_carga" 2>/dev/null
pkill -f -- "--server --mundo=$MUNDO --puerto=7965" 2>/dev/null
python3 - "$TMP/carga.json" "$BOTS" <<'PY' || fallos=$((fallos + 1))
import json, sys
r, bots = json.load(open(sys.argv[1])), int(sys.argv[2])
fallos = 0
def comprobar(c, t):
    global fallos
    print(("  OK    " if c else "  FALLO ") + t)
    fallos += 0 if c else 1
comprobar(r["entraron"] == bots, f"entran los {bots} jugadores ({r['entraron']})")
comprobar(r["ping_ms_p95"] < 250, f"responde rápido: 95 % de los ping bajo 250 ms ({r['ping_ms_p95']} ms)")
comprobar(r["entidades_vistas_promedio"] < bots + 60, f"cada uno ve solo lo cercano ({r['entidades_vistas_promedio']} de {bots + 60})")
comprobar(r["datos_privados_ajenos"] == 0, "nadie recibe el inventario ni las misiones de otro jugador")
comprobar(r["kb_s_por_bot"] < 60, f"ancho de banda por jugador bajo 60 KB/s ({r['kb_s_por_bot']} KB/s)")
sys.exit(1 if fallos else 0)
PY
if grep -qE "ERROR|Pánico" "$TMP/servidor.log"; then echo "  FALLO el servidor registró errores"; fallos=$((fallos + 1)); fi
if [ "$fallos" -eq 0 ]; then echo "RESULTADO: TODO BIEN (0 fallos)"; else echo "RESULTADO: HAY FALLOS"; exit 1; fi

#!/usr/bin/env bash
# Moderación automática en el servidor de Godot (cardinal/moderacion.gd), de punta a punta:
# los mismos jugadores en Python que prueban el Cardinal de Rust (prueba_cardinal_autonomo.py):
# insulto tapado y aviso, bloquear, reporte con las últimas frases, y el dueño veta desde el
# panel (ordenes.jsonl).
# Uso (desde la carpeta semilla):
#   bash pruebas/prueba_moderacion_godot.sh
#   GODOT=/ruta/a/godot bash pruebas/prueba_moderacion_godot.sh
set -u
GODOT="${GODOT:-godot}"
PYTHON="$(command -v python3 || command -v python)"
TMP="$(mktemp -d)"
PUERTO=7931
fallos=0
ruta() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else echo "$1"; fi; }
comprobar() {  # comprobar <archivo> <patrón> <descripción>
	if grep -qE "$2" "$1" 2>/dev/null; then
		echo "  OK    $3"
	else
		echo "  FALLO $3"
		fallos=$((fallos + 1))
	fi
}

echo "Prueba de la moderación en el servidor de Godot (registros en $TMP)"
timeout 120 "$GODOT" --headless --path . -- --crear-certificado="$(ruta "$TMP/mundo")" >"$TMP/certificado.log" 2>&1
timeout 60 "$GODOT" --headless --path . -- --server --mundo=res://pruebas/arena_a.seed --puerto=$PUERTO \
	--nexus="$(ruta "$TMP/nexus")" --cardinal="$(ruta "$TMP/cardinal")" \
	--cert="$(ruta "$TMP/mundo.crt")" --llave="$(ruta "$TMP/mundo.key")" >"$TMP/servidor.log" 2>&1 &
servidor=$!
for i in $(seq 1 120); do grep -q "en línea" "$TMP/servidor.log" 2>/dev/null && break; sleep 0.25; done
timeout 40 "$PYTHON" -I pruebas/prueba_cardinal_autonomo.py --puerto=$PUERTO --cert="$TMP/mundo.crt" \
	--cardinal="$TMP/cardinal" >"$TMP/python.log" 2>&1
sleep 1
kill -TERM $servidor 2>/dev/null
wait $servidor 2>/dev/null

while read -r linea; do echo "  ${linea#\[Python\] }"; done < <(grep "^\[Python\]" "$TMP/python.log")
fallos=$((fallos + $(grep -c "^\[Python\] FALLO" "$TMP/python.log")))
if ! grep -q "^\[Python\] OK" "$TMP/python.log"; then
	echo "  FALLO los jugadores en Python no pudieron jugar (ver $TMP/python.log)"; fallos=$((fallos + 1))
fi
comprobar "$TMP/servidor.log" "Autónomo: moderación con [0-9]+ palabras vigiladas" "el servidor de Godot arranca con la moderación"
comprobar "$TMP/cardinal/registro.jsonl" '"tipo":"aviso".*"jugador":"Beto"|"jugador":"Beto".*"tipo":"aviso"' "el registro guarda el aviso para el dueño"
comprobar "$TMP/cardinal/reportes.jsonl" '"ultimas_frases":\["eres una \*\*\*\*\*\*"' "el reporte guarda las últimas frases del reportado"
comprobar "$TMP/cardinal/registro.jsonl" '"tipo":"veto"' "el veto del dueño queda en el registro"
comprobar "$TMP/nexus/personajes/ana.json" '"bloqueados"' "el bloqueo se guarda con el personaje (viaja entre mundos)"
if grep -q "SCRIPT ERROR" "$TMP/servidor.log"; then
	echo "  FALLO hay errores de script en el servidor"; fallos=$((fallos + 1))
fi
echo "RESULTADO: $([ $fallos -eq 0 ] && echo "TODO BIEN" || echo "HAY FALLOS") ($fallos fallos)"
exit $fallos

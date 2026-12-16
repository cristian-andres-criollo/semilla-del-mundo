#!/usr/bin/env bash
# Prueba del Cardinal autónomo, sin Godot: el servidor de Rust, dos jugadores
# en Python (pruebas/prueba_cardinal_autonomo.py) y un Ollama falso
# (pruebas/ollama_falso.py).
#   - Moderación: lenguaje ofensivo tapado, avisos, bloqueos y reportes, y que
#     todo quede en el registro del Cardinal.
#   - Encargos: misiones nuevas que crea el Cardinal (la IA les da la voz del
#     NPC) y equilibrio automático.
#   - Auto-mantenimiento: copias de seguridad del Nexus y reparación de un
#     personaje dañado.
# Uso (desde la carpeta semilla):
#   bash pruebas/prueba_cardinal_autonomo.sh
#   CARDINAL=... NEXUS_RUST=... bash pruebas/prueba_cardinal_autonomo.sh
set -u

CARDINAL="${CARDINAL:-../servidor/target/release/semilla-cardinal}"
NEXUS_RUST="${NEXUS_RUST:-../servidor/target/release/semilla-nexus}"
PYTHON="$(command -v python3 || command -v python)"
TMP="$(mktemp -d)"
PUERTO=7985
fallos=0

comprobar() {  # comprobar <archivo> <patrón> <descripción>
	if grep -qE "$2" "$1" 2>/dev/null; then
		echo "  OK    $3"
	else
		echo "  FALLO $3"
		fallos=$((fallos + 1))
	fi
}

echo "Prueba del Cardinal autónomo (Cardinal: $CARDINAL, registros en $TMP)"
"$CARDINAL" --crear-certificado="$TMP/mundo" >"$TMP/certificado.log" 2>&1
timeout 40 "$CARDINAL" --mundo=pruebas/arena_a.seed --puerto=$PUERTO --nexus="$TMP/nexus" --cardinal="$TMP/cardinal" \
	--cert="$TMP/mundo.crt" --llave="$TMP/mundo.key" >"$TMP/cardinal.log" 2>&1 &
servidor=$!
sleep 2
timeout 32 "$PYTHON" -I pruebas/prueba_cardinal_autonomo.py --puerto=$PUERTO --cert="$TMP/mundo.crt" --cardinal="$TMP/cardinal" >"$TMP/python.log" 2>&1
sleep 1
kill -TERM $servidor 2>/dev/null
wait $servidor 2>/dev/null

echo "Moderación automática:"
while read -r linea; do echo "  ${linea#\[Python\] }"; done < <(grep "^\[Python\]" "$TMP/python.log")
fallos=$((fallos + $(grep -c "^\[Python\] FALLO" "$TMP/python.log")))
if ! grep -q "^\[Python\] OK" "$TMP/python.log"; then
	echo "  FALLO los jugadores en Python no pudieron jugar (ver $TMP/python.log)"; fallos=$((fallos + 1))
fi
comprobar "$TMP/cardinal.log" "Autónomo: moderación con [0-9]+ palabras vigiladas" "el Cardinal arranca con la moderación"
comprobar "$TMP/cardinal.log" "\[Moderación\] Beto: aviso por lenguaje ofensivo" "la consola cuenta la falta"
comprobar "$TMP/cardinal/registro.jsonl" '"tipo":"aviso".*"jugador":"Beto"' "el registro guarda el aviso para el dueño"
comprobar "$TMP/cardinal/reportes.jsonl" '"de":"Ana".*"a":"Beto".*"ultimas_frases":\["eres una \*\*\*\*\*\*"' \
	"el reporte guarda las últimas frases del reportado"
comprobar "$TMP/nexus/personajes/ana.json" '"bloqueados"' "el bloqueo se guarda con el personaje (viaja entre mundos)"
comprobar "$TMP/cardinal/registro.jsonl" '"tipo":"veto".*"jugador":"Beto"' "el veto del dueño queda en el registro"
comprobar "$TMP/cardinal.log" "Apagando: se guardan todos" "se apaga en orden"

echo "Encargos y equilibrio (un mundo con NPC y una IA falsa):"
timeout 20 "$PYTHON" -I pruebas/ollama_falso.py --puerto=7986 >"$TMP/ollama.log" 2>&1 &
sleep 1
timeout 14 "$CARDINAL" --mundo=mundos/inicio.seed --puerto=7987 --nexus="$TMP/nexus_encargos" --cardinal="$TMP/cardinal_encargos" \
	--ia=http://127.0.0.1:7986 --cert="$TMP/mundo.crt" --llave="$TMP/mundo.key" >"$TMP/encargos.log" 2>&1
comprobar "$TMP/encargos.log" "Equilibrio automático: revisa la dificultad y el botín cada 5 min" "el equilibrio automático está activo"
comprobar "$TMP/encargos.log" "Nuevo encargo de Anciana Kaede: '.+' \((derrotar|recolectar) [0-9]+ × [a-z_]+, [0-9]+ EXP\)" \
	"el Cardinal crea encargos con lo que hay en el mundo"
comprobar "$TMP/encargos.log" "Nuevo encargo de Herrero Bran" "cada NPC recibe los suyos"
comprobar "$TMP/encargos.log" "\[IA\] Anciana Kaede escribió su encargo: 'Limos en mi huerto'" "la IA le da la voz del NPC"
comprobar "$TMP/cardinal_encargos/encargos.json" '"nombre": "Limos en mi huerto"' "los encargos se guardan para el próximo arranque"
comprobar "$TMP/cardinal_encargos/registro.jsonl" '"tipo":"encargo"' "y quedan en el registro"
timeout 8 "$CARDINAL" --mundo=mundos/inicio.seed --puerto=7987 --nexus="$TMP/nexus_encargos" --cardinal="$TMP/cardinal_encargos" \
	--cert="$TMP/mundo.crt" --llave="$TMP/mundo.key" >"$TMP/encargos_2.log" 2>&1
comprobar "$TMP/encargos_2.log" "4 encargos recuperados de la última vez" "al reiniciar recupera sus encargos (y no crea más)"

echo "Auto-mantenimiento del Nexus:"
CLAVE="clave-de-prueba-autonomo"
datos="$TMP/nexus_servicio"
mkdir -p "$datos/personajes"
cp "$TMP/nexus/personajes/ana.json" "$datos/personajes/ana.json"
timeout 10 "$NEXUS_RUST" --puerto-nexus=7823 --nexus="$datos" --nexus-clave="$CLAVE" --nexus-sin-tls >"$TMP/nexus.log" 2>&1 &
nexus=$!
sleep 2
comprobar "$TMP/nexus.log" "Copias de seguridad automáticas cada 60 min" "el Nexus programa sus copias de seguridad"
comprobar "$TMP/nexus.log" "Copia de seguridad [0-9]{8}-[0-9]{6}: 1 personajes" "hace la primera copia al arrancar"
# Un corte de luz deja el archivo de Ana a medias: el Nexus lo repara solo al leerlo.
printf '{"formato": "semilla-pers' >"$datos/personajes/ana.json"
respuesta=$(curl -s --noproxy '*' -m 5 -X POST "http://127.0.0.1:7823/entrar" -H "X-Clave-Nexus: $CLAVE" \
	-H "Content-Type: application/json" -d '{"nombre": "Ana", "contrasena": "clave123", "mundo": "inicio"}')
echo "$respuesta" >"$TMP/entrar.json"
comprobar "$TMP/entrar.json" '"ok": ?true' "Ana entra aunque su archivo se dañó"
comprobar "$TMP/nexus.log" "Reparado el personaje 'Ana'" "el Nexus repara el personaje desde la copia"
comprobar "$TMP/entrar.json" '"bloqueados"' "y no pierde nada (ni sus bloqueos)"
kill -TERM $nexus 2>/dev/null
wait $nexus 2>/dev/null

echo
if [ "$fallos" -eq 0 ]; then
	echo "RESULTADO: TODO BIEN (0 fallos)"
	exit 0
fi
echo "RESULTADO: HAY FALLOS ($fallos fallos)"
exit 1

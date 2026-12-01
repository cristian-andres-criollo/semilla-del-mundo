#!/usr/bin/env bash
# Medición reproducible del acoplamiento de la Semilla (estático + dinámico).
# Escenario fijo: un servidor de Godot con el mundo de pruebas, dos jugadores bot
# (uno habla con un NPC y cumple misiones, otro pelea quieto) y el editor de mundos
# abierto unos segundos. Cada proceso corre con la sonda (--sonda) y al final se
# genera el informe en investigacion/informes/FECHA-COMMIT.md y .json.
# Uso (desde la raíz del repositorio): bash investigacion/medir.sh
set -eu
cd "$(dirname "$0")/../semilla"
GODOT="${GODOT:-godot}"
TMP="$(mktemp -d)"
echo "Midiendo (registros y sondas en $TMP)"
timeout 40 "$GODOT" --headless --path . -- --server --mundo=res://pruebas/arena_a.seed --puerto=7985 \
	--nexus="$TMP/nexus" --sonda="$TMP/servidor.json" >"$TMP/servidor.log" 2>&1 &
sleep 5
timeout 30 "$GODOT" --headless --path . -- --join=127.0.0.1 --puerto=7985 --nombre=Sonda1 --contrasena=clave123 \
	--bot=npc --salir-tras=25 --sonda="$TMP/cliente_npc.json" >"$TMP/cliente_npc.log" 2>&1 &
timeout 30 "$GODOT" --headless --path . -- --join=127.0.0.1 --puerto=7985 --nombre=Sonda2 --contrasena=clave123 \
	--bot=quieto --salir-tras=25 --sonda="$TMP/cliente_quieto.json" >"$TMP/cliente_quieto.log" 2>&1 &
timeout 15 "$GODOT" --headless --path . -- --editor=inicio --salir-tras=10 --sonda="$TMP/editor.json" >"$TMP/editor.log" 2>&1 || true
wait || true
cd ..
python3 investigacion/acoplamiento.py --guardar --dinamico "$TMP"/servidor.json "$TMP"/cliente_npc.json "$TMP"/cliente_quieto.json "$TMP"/editor.json >/dev/null
ls -1t investigacion/informes/*.md | head -1

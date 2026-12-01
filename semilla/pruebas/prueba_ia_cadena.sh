#!/usr/bin/env bash
# Prueba de la cadena de IA de Cardinal (Groq → OpenRouter → Gemini → Ollama → diálogo fijo),
# sin claves de verdad ni internet: dos proveedores falsos compatibles con OpenAI,
# uno «sin cupo» (HTTP 429) y otro que contesta. Para el servidor de Godot y el de Rust.
# Uso (desde la carpeta semilla): bash pruebas/prueba_ia_cadena.sh
set -u
cd "$(dirname "$0")/.."
GODOT="${GODOT:-godot}"
CARDINAL="${CARDINAL:-../servidor/target/release/semilla-cardinal}"
TMP="$(mktemp -d)"
DURACION=22
fallos=0

comprobar() {  # comprobar <archivo> <patrón> <descripción>
	if grep -qE "$2" "$1"; then echo "  OK    $3"; else echo "  FALLO $3 (ver $1)"; fallos=$((fallos + 1)); fi
}
falso() {  # falso <log> <puerto> [--sin-cupo]
	timeout $((DURACION + 15)) "$GODOT" --headless --path . --script res://pruebas/ollama_falso.gd -- --puerto="$2" ${3:-} >"$1" 2>&1 &
}
URLS=(--ia-url-groq=http://127.0.0.1:7960/v1/chat/completions --ia-url-openrouter=http://127.0.0.1:7961/v1/chat/completions --ia-espera=4)

echo "Prueba de la cadena de IA (registros en $TMP)"
falso "$TMP/sin_cupo.log" 7960 --sin-cupo
falso "$TMP/nube.log" 7961
sleep 3

# Godot: Groq sin cupo → OpenRouter contesta.
GROQ_API_KEY=falsa-1 OPENROUTER_API_KEY=falsa-2 timeout $((DURACION + 10)) "$GODOT" --headless --path . -- --server \
	--mundo=res://pruebas/arena_a.seed --puerto=7962 --nexus="$TMP/n1" "${URLS[@]}" >"$TMP/godot_servidor.log" 2>&1 &
# Godot: solo Groq, sin cupo → diálogo fijo.
GROQ_API_KEY=falsa-1 timeout $((DURACION + 10)) "$GODOT" --headless --path . -- --server \
	--mundo=res://pruebas/arena_a.seed --puerto=7964 --nexus="$TMP/n2" "${URLS[@]}" >"$TMP/godot_solo_sin_cupo.log" 2>&1 &
# Rust: la misma cadena.
if [ -x "$CARDINAL" ]; then
	CARDINAL="$(realpath "$CARDINAL")"; MUNDO="$(realpath pruebas/arena_a.seed)"
	(cd "$TMP" && GROQ_API_KEY=falsa-1 OPENROUTER_API_KEY=falsa-2 timeout $((DURACION + 10)) "$CARDINAL" --mundo="$MUNDO" \
		--puerto=7963 --nexus="$TMP/n3" "${URLS[@]}" >"$TMP/rust_servidor.log" 2>&1 &)
fi
sleep 6
timeout "$DURACION" "$GODOT" --headless --path . -- --join=127.0.0.1 --puerto=7962 --nombre=Charlador --contrasena=clave123 \
	--bot=ia >"$TMP/godot_cliente.log" 2>&1 &
timeout "$DURACION" "$GODOT" --headless --path . -- --join=127.0.0.1 --puerto=7964 --nombre=Charlador --contrasena=clave123 \
	--bot=ia >"$TMP/godot_solo_sin_cupo_cliente.log" 2>&1 &
if [ -x "$CARDINAL" ]; then
	timeout "$DURACION" "$GODOT" --headless --path . -- --join=127.0.0.1 --puerto=7963 --nombre=Charlador --contrasena=clave123 \
		--cert-servidor="$TMP/tls/mundo.crt" --bot=ia >"$TMP/rust_cliente.log" 2>&1 &
fi
wait

echo "Servidor de Godot:"
comprobar "$TMP/godot_servidor.log" "\[IA\] NPC con IA: groq \(llama-3.1-8b-instant\) → openrouter" "arma la cadena con las claves que hay"
comprobar "$TMP/godot_servidor.log" "groq sin cupo por ahora \(HTTP 429\)" "Groq sin cupo: se salta"
comprobar "$TMP/godot_cliente.log" "Guía: Tú: Hola, ¿quién eres\? / Soy un guía de la nube" "y contesta el siguiente (OpenRouter)"
comprobar "$TMP/nube.log" "Compatible con OpenAI \(con clave\)" "la clave va en la cabecera"
comprobar "$TMP/godot_solo_sin_cupo_cliente.log" "Tú: Hola, ¿quién eres\? / Hola, soy el guía de pruebas" "si nadie contesta, el NPC usa su diálogo fijo"
if [ -x "$CARDINAL" ]; then
	echo "Servidor de Rust:"
	comprobar "$TMP/rust_servidor.log" "\[IA\] NPC con IA: groq \(llama-3.1-8b-instant\) → openrouter" "arma la cadena con las claves que hay"
	comprobar "$TMP/rust_servidor.log" "groq sin cupo por ahora \(HTTP 429\)" "Groq sin cupo: se salta"
	comprobar "$TMP/rust_cliente.log" "Guía: Tú: Hola, ¿quién eres\? / Soy un guía de la nube" "y contesta el siguiente (OpenRouter)"
fi
if [ "$fallos" -eq 0 ]; then echo "RESULTADO: TODO BIEN (0 fallos)"; else echo "RESULTADO: $fallos FALLOS"; exit 1; fi

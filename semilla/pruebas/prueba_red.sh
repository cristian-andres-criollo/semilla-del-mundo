#!/usr/bin/env bash
# Prueba de red de punta a punta, sin ventana: servidores reales + clientes bot.
# Uso (desde la carpeta semilla):
#   bash pruebas/prueba_red.sh                 # usa "godot" del PATH
#   GODOT=/ruta/a/godot bash pruebas/prueba_red.sh
# Cada prueba usa su propio Nexus temporal: nunca toca tus personajes reales.
set -u

GODOT="${GODOT:-godot}"
TMP="$(mktemp -d)"
DURACION=25
fallos=0

# En Windows (Git Bash) Godot necesita rutas tipo C:/...
ruta() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else echo "$1"; fi; }

# arrancar <log> <segundos> <args...>: lanza Godot sin ventana en segundo plano.
arrancar() {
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

echo "Prueba de red (Godot: $GODOT, registros en $TMP)"

# --- 1. Combate: un bot quieto derrota al enemigo que se le acerca ---------------
N1="$(ruta "$TMP/nexus1")"
arrancar "$TMP/combate_servidor.log" $((DURACION + 5)) --server --mundo=res://pruebas/arena_a.seed --puerto=7901 --nexus="$N1"
# --- 2. Viaje: dos mundos y un bot que camina hacia los portales ----------------
N2="$(ruta "$TMP/nexus2")"
arrancar "$TMP/viaje_a.log" $((DURACION + 5)) --server --mundo=res://pruebas/arena_a.seed --puerto=7902 --nexus="$N2"
arrancar "$TMP/viaje_b.log" $((DURACION + 5)) --server --mundo=res://pruebas/arena_b.seed --puerto=7903 --nexus="$N2"
sleep 4
arrancar "$TMP/combate_cliente.log" "$DURACION" --join=127.0.0.1 --puerto=7901 --nombre=Luchador --bot=quieto --diagnostico
arrancar "$TMP/viaje_cliente.log" "$DURACION" --join=127.0.0.1 --puerto=7902 --nombre=Viajero --bot=portal --diagnostico
sleep $((DURACION + 7))

echo "Combate:"
comprobar "$TMP/combate_servidor.log" "en línea con 1 enemigos" "el servidor carga el mundo y su enemigo"
comprobar "$TMP/combate_cliente.log"  "Conectado como 'Luchador'" "el cliente se conecta"
comprobar "$TMP/combate_cliente.log"  "Bienvenido a la Semilla, Luchador" "Cardinal crea el personaje nuevo"
comprobar "$TMP/combate_servidor.log" "Luchador derrotó a Blanco" "el bot derrota al enemigo"
comprobar "$TMP/combate_servidor.log" "Luchador subió a nivel 2" "sube de nivel con la experiencia"
comprobar "$TMP/combate_cliente.log"  "Luchador Nv[2-9]" "el cliente recibe el nivel replicado"

echo "Viaje entre mundos:"
comprobar "$TMP/viaje_cliente.log" "Viajando a 'Arena de pruebas B'" "el portal envía al cliente al otro servidor"
comprobar "$TMP/viaje_cliente.log" "llegó desde 'arena_a'" "llega a la arena B recordando el origen"
comprobar "$TMP/viaje_cliente.log" "'Arena de pruebas B'.*Viajero Nv[0-9]+ HP3[0-9][0-9]/" "la arena B convierte sus estadísticas"
comprobar "$TMP/viaje_cliente.log" "llegó desde 'arena_b'" "vuelve a la arena A por el otro portal"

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
	for f in "$TMP"/*.log; do echo "== $(basename "$f")"; grep -vE "Unreferenced|string_name|RID alloc|PagedAlloc|^\s*$" "$f" | tail -8; done
fi
echo "RESULTADO: $([ "$fallos" -eq 0 ] && echo "TODO BIEN" || echo "HAY FALLOS") ($fallos fallos)"
exit "$fallos"

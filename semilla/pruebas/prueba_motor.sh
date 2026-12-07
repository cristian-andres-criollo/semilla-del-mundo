#!/usr/bin/env bash
# Prueba del MOTOR de punta a punta, sin ventana: lo que cada mundo y cada
# jugador traen de suyo, con servidores reales y clientes bot:
#   - avatares VRM: subir, validar, repartir, descargar y viajar con ellos;
#   - reglas por mundo: un mundo de magia y la conversión al viajar;
#   - eventos del mundo: zonas, puerta, marcas guardadas, refuerzos y trampa;
#   - contenido propio: modelos, texturas y sonidos que el servidor reparte;
#   - pasaporte universal: un mundo reconoce lo que hiciste en otro.
# Uso (desde la carpeta semilla):
#   bash pruebas/prueba_motor.sh
#   GODOT=/ruta/a/godot bash pruebas/prueba_motor.sh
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

esperar() {  # esperar <archivo> <patrón> <segundos>: hasta que aparezca la línea (no un tiempo fijo)
	for _ in $(seq 1 $(($3 * 2))); do grep -qE "$2" "$1" 2>/dev/null && return 0; sleep 0.5; done
	return 1
}

comprobar() {  # comprobar <archivo> <patrón> <descripción>
	if grep -qE "$2" "$1"; then
		echo "  OK    $3"
	else
		echo "  FALLO $3"
		fallos=$((fallos + 1))
	fi
}

echo "Prueba del motor (Godot: $GODOT, registros en $TMP)"

# Los mundos cifran con TLS (Fase E) con el certificado de esta PC: se crea antes.
timeout 120 "$GODOT" --headless --path . -- --crear-certificado >"$TMP/certificado.log" 2>&1
# Fase D: dos avatares VRM pequeños creados por código (pruebas/vrm_de_prueba.gd).
timeout 60 "$GODOT" --headless --path . -s res://pruebas/vrm_de_prueba.gd -- "$(ruta "$TMP/avatar_a.vrm")" "Avatar A" >"$TMP/vrm.log" 2>&1
timeout 60 "$GODOT" --headless --path . -s res://pruebas/vrm_de_prueba.gd -- "$(ruta "$TMP/avatar_b.vrm")" "Avatar B" >>"$TMP/vrm.log" 2>&1

# --- 8. Avatares VRM: dos jugadores con avatar propio y uno sin avatar -------
N12="$(ruta "$TMP/nexus12")"
arrancar "$TMP/avatar_servidor.log" $((DURACION + 12)) --server --mundo=res://pruebas/arena_a.seed --puerto=7914 --nexus="$N12" --avatares="$(ruta "$TMP/av_servidor")"
# --- 9. Reglas por mundo (Fase F): un mundo de magia y la conversión al viajar ---
N13="$(ruta "$TMP/nexus13")"
arrancar "$TMP/magia_servidor.log" $((DURACION + 12)) --server --mundo=res://pruebas/arena_magia.seed --puerto=7915 --nexus="$N13"
arrancar "$TMP/magia_destino.log" $((DURACION + 12)) --server --mundo=res://pruebas/arena_a.seed --puerto=7916 --nexus="$N13"
# --- 10. Eventos del mundo (Fase F, parte 2): zonas, puerta, marcas, refuerzos, trampa ---
N14="$(ruta "$TMP/nexus14")"
arrancar "$TMP/eventos_servidor.log" $((DURACION + 40)) --server --mundo=res://pruebas/arena_eventos.seed --puerto=7917 --nexus="$N14"
# --- 11. Contenido propio (Fase F, parte 3): un castillo con modelos, textura y sonido ---
timeout 60 "$GODOT" --headless --path . -s res://pruebas/recursos_de_prueba.gd -- "$(ruta "$TMP/mundos")" >"$TMP/recursos_crear.log" 2>&1
N15="$(ruta "$TMP/nexus15")"
arrancar "$TMP/castillo_servidor.log" $((DURACION + 12)) --server --mundo="$(ruta "$TMP/mundos/castillo.seed")" --puerto=7918 --nexus="$N15"
# --- 12. Pasaporte universal (Fase F, parte 5): dos mundos que comparten un Nexus ---
N16="$(ruta "$TMP/nexus16")"
arrancar "$TMP/pasaporte_valle.log" $((DURACION + 12)) --server --mundo=res://pruebas/pasaporte_a.seed --puerto=7924 --nexus="$N16"
arrancar "$TMP/pasaporte_ciudad.log" $((DURACION + 12)) --server --mundo=res://pruebas/pasaporte_b.seed --puerto=7925 --nexus="$N16"
# --- Avatares que viajan: dos mundos que comparten un Nexus -------------------
N2="$(ruta "$TMP/nexus_viaje")"
arrancar "$TMP/viaje_a.log" $((DURACION + 12)) --server --mundo=res://pruebas/arena_a.seed --puerto=7922 --nexus="$N2" --avatares="$(ruta "$TMP/av_viaje_a")"
arrancar "$TMP/viaje_b.log" $((DURACION + 12)) --server --mundo=res://pruebas/arena_b.seed --puerto=7923 --nexus="$N2" --avatares="$(ruta "$TMP/av_viaje_b")"
sleep 3
arrancar "$TMP/magia_maga.log" "$DURACION" --join=127.0.0.1 --puerto=7915 --nombre=Maga --contrasena=clave123 --bot=quieto --diagnostico
# Entra después de la maga: así la maga ocupa el punto de aparición, junto al
# anillo y al gólem (si no, aparece desplazada y su botín puede quedar lejos).
( sleep 6; arrancar "$TMP/magia_viajera.log" $((DURACION - 6)) --join=127.0.0.1 --puerto=7915 --nombre=Conversa --contrasena=clave123 --bot=portal --diagnostico ) &
arrancar "$TMP/eventos_visitante_1.log" 30 --join=127.0.0.1 --puerto=7917 --nombre=Visitante --contrasena=clave123 --bot=quieto --salir-tras=22
# Corredor entra después: así Visitante ocupa el punto de aparición, al alcance de
# los limos (si no, aparece desplazado, no derrota ninguno y la puerta no se abre).
( sleep 3; arrancar "$TMP/eventos_corredor.log" $((DURACION + 8)) --join=127.0.0.1 --puerto=7917 --nombre=Corredor --contrasena=clave123 --bot ) &
# Visitante vuelve cuando el servidor confirma que salió (no tras un tiempo fijo).
( esperar "$TMP/eventos_servidor.log" "Visitante salió del mundo" 35 && \
	timeout 22 "$GODOT" --headless --path . -- --join=127.0.0.1 --puerto=7917 --nombre=Visitante --contrasena=clave123 \
		--salir-tras=9 >"$TMP/eventos_visitante_2.log" 2>&1 ) &
arrancar "$TMP/avatar_ana.log" "$DURACION" --join=127.0.0.1 --puerto=7914 --nombre=Ana --contrasena=clave123 --bot=quieto \
	--avatares="$(ruta "$TMP/av_ana")" --avatar="$(ruta "$TMP/avatar_a.vrm")"
( sleep 4; arrancar "$TMP/avatar_beto.log" $((DURACION - 4)) --join=127.0.0.1 --puerto=7914 --nombre=Beto --contrasena=clave123 --bot=quieto \
	--avatares="$(ruta "$TMP/av_beto")" --avatar="$(ruta "$TMP/avatar_b.vrm")" ) &
( sleep 8; arrancar "$TMP/avatar_caro.log" $((DURACION - 8)) --join=127.0.0.1 --puerto=7914 --nombre=Caro --contrasena=clave123 --bot=quieto \
	--avatares="$(ruta "$TMP/av_caro")" --sin-avatar ) &
arrancar "$TMP/castillo_1.log" 16 --join=127.0.0.1 --puerto=7918 --nombre=Visita --contrasena=clave123 --bot=quieto \
	--recursos="$(ruta "$TMP/cache_castillo")" --salir-tras=10
# Entra después con la misma caché: no debe volver a descargar nada.
( sleep 17; arrancar "$TMP/castillo_2.log" 10 --join=127.0.0.1 --puerto=7918 --nombre=Visita --contrasena=clave123 \
	--recursos="$(ruta "$TMP/cache_castillo")" --salir-tras=6 ) &
arrancar "$TMP/pasaporte_viajera.log" "$DURACION" --join=127.0.0.1 --puerto=7924 --nombre=Viajera --contrasena=clave123 \
	--bot=portal --chat-al-entrar=/pasaporte
( sleep 4; arrancar "$TMP/pasaporte_novata.log" 14 --join=127.0.0.1 --puerto=7925 --nombre=Novata --contrasena=clave123 --salir-tras=10 ) &
arrancar "$TMP/viajero_cliente.log" "$DURACION" --join=127.0.0.1 --puerto=7922 --nombre=Viajero --contrasena=clave123 --bot=portal \
	--avatares="$(ruta "$TMP/av_viajero")" --avatar="$(ruta "$TMP/avatar_a.vrm")"
sleep $((DURACION + 7))
# Los servidores siguen unos segundos más: se espera a que terminen para no dejar
# puertos ocupados (por ejemplo, si se corre la prueba dos veces seguidas).
wait

echo "Avatares VRM (Fase D):"
comprobar "$TMP/vrm.log"              "VRM de prueba creado" "se crean los avatares de prueba"
comprobar "$TMP/avatar_ana.log"       "Subiendo mi avatar al servidor" "el jugador sube su avatar"
comprobar "$TMP/avatar_servidor.log"  "recibido y validado \\('Avatar A', VRM 1.0\\)" "el servidor lo recibe y lo valida"
comprobar "$TMP/avatar_servidor.log"  "recibido y validado \\('Avatar B'" "un segundo avatar también llega"
comprobar "$TMP/avatar_ana.log"       "Ana ahora usa su avatar 'Avatar A'" "cada jugador se ve con su avatar"
comprobar "$TMP/avatar_ana.log"       "Beto ahora usa su avatar 'Avatar B'" "y ve el avatar de quien llega después"
comprobar "$TMP/avatar_caro.log"      "Avatar descargado" "quien no tiene un avatar lo descarga del servidor"
comprobar "$TMP/avatar_caro.log"      "Ana ahora usa su avatar 'Avatar A'" "y ve a los demás con su avatar"
comprobar "$TMP/avatar_caro.log"      "Beto ahora usa su avatar 'Avatar B'" "(los dos avatares)"
iguales=0
for f in "$TMP"/av_caro/*.vrm; do
	[ -f "$f" ] || continue
	cmp -s "$f" "$TMP/avatar_a.vrm" && iguales=$((iguales + 1))
	cmp -s "$f" "$TMP/avatar_b.vrm" && iguales=$((iguales + 1))
done
if [ "$iguales" -eq 2 ]; then
	echo "  OK    los avatares descargados son idénticos a los originales"
else
	echo "  FALLO los avatares descargados son idénticos a los originales ($iguales de 2)"; fallos=$((fallos + 1))
fi
comprobar "$TMP/viaje_b.log"          "recibido y validado \\('Avatar A'" "al viajar, el avatar llega al otro mundo"
comprobar "$TMP/viajero_cliente.log"  "Viajero ahora usa su avatar 'Avatar A'" "y el viajero lo sigue usando"

echo "Reglas por mundo (Fase F):"
comprobar "$TMP/magia_maga.log"     "Maga Nv1 HP60/60 .*ST\\{\"aguante\":1,\"mana\":(40|60),\"poder\":9,\"vida\":60\\}" "el mundo define sus propias estadísticas (vida, maná, poder, aguante)"
comprobar "$TMP/magia_maga.log"     "REC\\{\"mana\":[0-9]+\\}" "el maná es un recurso que llega al cliente"
comprobar "$TMP/magia_servidor.log" "Maga usó Chispa sobre 1 enemigo" "un hechizo del mundo (Chispa) gasta maná y golpea"
comprobar "$TMP/magia_servidor.log" "Maga derrotó a Gólem de prueba" "los hechizos y su fórmula de daño derrotan enemigos"
comprobar "$TMP/magia_servidor.log" "Maga subió a nivel 2" "su propia curva de experiencia"
comprobar "$TMP/magia_servidor.log" "Maga usó Nova sobre" "una habilidad de área que se desbloquea en el nivel 2"
comprobar "$TMP/magia_servidor.log" "Maga equipó Bastón de roble" "equipa en una ranura propia del mundo (bastón)"
comprobar "$TMP/magia_maga.log"     "EQ\\{[^}]*\"baston\":\"baston_roble\"" "el equipo en ranuras nuevas llega al cliente"
comprobar "$TMP/magia_maga.log"     "Maga Nv[2-9] .*\"poder\":(1[5-9]|[2-9][0-9])" "el bastón suma poder a su estadística"
comprobar "$TMP/magia_viajera.log"  "llegó desde 'arena_magia'" "viaja del mundo de magia a la arena de acción"
comprobar "$TMP/magia_viajera.log"  "'Arena de pruebas A'.*Conversa Nv[0-9]+ .*ST\\{\"ataque\":[0-9]+,\"defensa\":[0-9]+,\"vida\":[0-9]+\\}" "LA CONVERSIÓN: allí es ataque y defensa (sin maná ni poder)"

echo "Eventos del mundo (Fase F, parte 2):"
comprobar "$TMP/eventos_servidor.log"   "\\[Eventos\\] 6 eventos, 2 zonas y 2 variables" "Cardinal carga los eventos del mundo"
comprobar "$TMP/eventos_visitante_1.log" "Hola Visitante: es tu visita número 1 \\(visitas del mundo: [12]\\)" "al entrar al mundo: mensaje con variables y marcas"
comprobar "$TMP/eventos_visitante_1.log" "Encontraste 2 pociones en la entrada" "al entrar en una zona: un regalo"
comprobar "$TMP/eventos_visitante_1.log" "INV|pocion" "(y las pociones llegan al inventario)"
comprobar "$TMP/eventos_servidor.log"   "'refuerzos'\\." "un evento por tiempo («cada»)"
comprobar "$TMP/eventos_servidor.log"   "Un evento hizo aparecer a Limo de evento" "un evento hace aparecer un enemigo"
comprobar "$TMP/eventos_servidor.log"   "'abrir_puerta' por" "al derrotar: una condición con una variable del mundo"
comprobar "$TMP/eventos_corredor.log"   "\\[Mundo\\] Bloque 'puerta' oculto" "la puerta se abre en los clientes"
comprobar "$TMP/eventos_corredor.log"   "\\[Mundo\\] Bloque 'puerta' visible en \\(0.0, 1.0, -8.0\\)" "tras esperar, se cierra y se mueve"
comprobar "$TMP/eventos_corredor.log"   "¡Una trampa! Vuelves a la entrada" "una trampa: daño y teletransporte"
comprobar "$TMP/eventos_visitante_2.log" "es tu visita número 2" "las marcas del jugador se guardan en el Nexus"
comprobar "$TMP/eventos_visitante_2.log" "\\[Mundo\\] Bloque 'puerta' visible en \\(0.0, 1.0, -8.0\\)" "quien llega tarde ve la puerta donde está ahora"
if [ "$(grep -c "'regalo' por Visitante" "$TMP/eventos_servidor.log")" = "1" ]; then
	echo "  OK    «una vez por jugador» no se repite al volver"
else
	echo "  FALLO «una vez por jugador» no se repite al volver"; fallos=$((fallos + 1))
fi


echo "Contenido propio (Fase F, parte 3):"
comprobar "$TMP/castillo_servidor.log" "\\[Recursos\\] 3 recursos del mundo listos para repartir" "el servidor lee y revisa los archivos del mundo"
comprobar "$TMP/castillo_servidor.log" "2 modelos colocados" "el servidor coloca los modelos (los sólidos chocan)"
comprobar "$TMP/castillo_1.log"        "Descargando 3 recursos del mundo" "el jugador descarga los recursos que no tiene"
comprobar "$TMP/castillo_1.log"        "3 de 3 recursos del mundo listos" "los revisa y los construye"
comprobar "$TMP/castillo_1.log"        "2 modelos colocados, 2 bloques con textura, música sonando" "ve modelos, texturas y oye la música"
comprobar "$TMP/castillo_1.log"        "Sonido 'pitido'" "un evento hace sonar un sonido del mundo"
iguales=0
for original in torre.glb piedra.png pitido.wav; do
	for f in "$TMP"/cache_castillo/*; do
		cmp -s "$f" "$TMP/mundos/castillo/$original" && iguales=$((iguales + 1))
	done
done
if [ "$iguales" -eq 3 ]; then
	echo "  OK    los archivos descargados son idénticos a los del servidor"
else
	echo "  FALLO los archivos descargados son idénticos a los del servidor ($iguales de 3)"; fallos=$((fallos + 1))
fi
comprobar "$TMP/castillo_2.log"        "3 de 3 recursos del mundo listos" "al volver, los usa desde su caché"
if grep -q "Descargando" "$TMP/castillo_2.log"; then
	echo "  FALLO al volver no descarga nada otra vez"; fallos=$((fallos + 1))
else
	echo "  OK    al volver no descarga nada otra vez"
fi

echo "Pasaporte universal (Fase F, parte 5):"
comprobar "$TMP/pasaporte_viajera.log" "¡Logro conseguido: Explorador del valle!" "un evento da un logro"
comprobar "$TMP/pasaporte_viajera.log" "La puerta antigua reconoce tu llave del valle \\(visitaste el valle 1" "otro mundo lee una marca y las visitas de este (pasaporte)"
comprobar "$TMP/pasaporte_viajera.log" "Tienes 2 logros: eres un coleccionista" "y los logros conseguidos en otros mundos"
comprobar "$TMP/pasaporte_viajera.log" "Pasaporte de Viajera .*pasaporte_a \\(1 vez\\), pasaporte_b \\(1 vez\\).*Logros \\(2\\)" "/pasaporte muestra mundos visitados y logros"
comprobar "$TMP/pasaporte_novata.log"  "La puerta antigua no se abre" "quien no estuvo en el otro mundo no tiene la llave"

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

#!/usr/bin/env bash
# Prueba de Cardinal en Rust (servidor/cardinal, sin Godot) con clientes reales:
# bots de Godot, el cliente en Python y un viaje mixto entre un mundo de Godot y
# uno de Rust que comparten el Nexus.
# Uso (desde la carpeta semilla, con Cardinal compilado: cd ../servidor && cargo build --release):
#   bash pruebas/prueba_cardinal_rust.sh
#   GODOT=/ruta/a/godot CARDINAL=/ruta/a/semilla-cardinal bash pruebas/prueba_cardinal_rust.sh
set -u

GODOT="${GODOT:-godot}"
CARDINAL="${CARDINAL:-../servidor/target/release/semilla-cardinal}"
NEXUS_RUST="${NEXUS_RUST:-../servidor/target/release/semilla-nexus}"
CLAVE_NEXUS="clave-de-prueba-123"
TMP="$(mktemp -d)"
DURACION=24
fallos=0

ruta() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else echo "$1"; fi; }

# Godot sin ventana en segundo plano.
godot() {
	local log="$1" segundos="$2"; shift 2
	timeout "$segundos" "$GODOT" --headless --path . -- "$@" >"$log" 2>&1 &
}

# Cardinal en Rust en segundo plano.
cardinal() {
	local log="$1" segundos="$2"; shift 2
	timeout "$segundos" "$CARDINAL" "$@" >"$log" 2>&1 &
}

esperar_linea() {  # esperar_linea <archivo> <patrón> <segundos>: hasta que aparezca (no un tiempo fijo)
	local i
	for ((i = 0; i < $3 * 4; i++)); do
		grep -qE "$2" "$1" 2>/dev/null && return 0
		sleep 0.25
	done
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

if [ ! -x "$CARDINAL" ]; then
	echo "Falta Cardinal en Rust ($CARDINAL). Compílalo: cd ../servidor && cargo build --release"
	exit 1
fi
echo "Prueba de Cardinal en Rust (Godot: $GODOT, Cardinal: $CARDINAL, registros en $TMP)"

# Un certificado para todos los mundos de la prueba (los clientes confían en él).
timeout 120 "$GODOT" --headless --path . -- --crear-certificado="$(ruta "$TMP/mundo")" >"$TMP/certificado.log" 2>&1
CERT=(--cert="$TMP/mundo.crt" --llave="$TMP/mundo.key")
# Dos avatares VRM pequeños creados por código.
timeout 60 "$GODOT" --headless --path . -s res://pruebas/vrm_de_prueba.gd -- "$(ruta "$TMP/avatar_a.vrm")" "Avatar A" >"$TMP/vrm.log" 2>&1
timeout 60 "$GODOT" --headless --path . -s res://pruebas/vrm_de_prueba.gd -- "$(ruta "$TMP/avatar_b.vrm")" "Avatar B" >>"$TMP/vrm.log" 2>&1
CLIENTE=(--cert-servidor="$(ruta "$TMP/mundo.crt")" --contrasena=clave123)

# El Ollama falso (NPC con IA) arranca antes que todo: el servidor con IA le habla al arrancar.
timeout $((DURACION + 20)) "$GODOT" --headless --path . --script res://pruebas/ollama_falso.gd -- --puerto=7998 >"$TMP/ia_ollama_falso.log" 2>&1 &
# --- 1. Combate, objetos y niveles (un mundo de Rust) -----------------------------
cardinal "$TMP/combate.log" $((DURACION + 10)) --mundo=pruebas/arena_a.seed --puerto=7971 --nexus="$TMP/nexus1" "${CERT[@]}"
# --- 1b. Chat y el cliente en Python (en otro mundo: el enemigo persigue al más cercano) ---
cardinal "$TMP/charla_servidor.log" $((DURACION + 10)) --mundo=pruebas/arena_a.seed --puerto=7978 --nexus="$TMP/nexus5" "${CERT[@]}"
# --- 2. Viaje entre dos mundos de Rust que comparten el Nexus ---------------------
cardinal "$TMP/viaje_a.log" $((DURACION + 10)) --mundo=pruebas/arena_a.seed --puerto=7972 --nexus="$TMP/nexus2" --avatares="$TMP/av_viaje_a" "${CERT[@]}"
cardinal "$TMP/viaje_b.log" $((DURACION + 10)) --mundo=pruebas/arena_b.seed --puerto=7973 --nexus="$TMP/nexus2" --avatares="$TMP/av_viaje_b" "${CERT[@]}"
# --- 3. Viaje mixto: el mundo A es de Godot y el B de Rust, con el mismo Nexus -----
godot "$TMP/mixto_a.log" $((DURACION + 12)) --server --mundo=res://pruebas/arena_a.seed --puerto=7974 --nexus="$(ruta "$TMP/nexus3")" \
	--cert="$(ruta "$TMP/mundo.crt")" --llave="$(ruta "$TMP/mundo.key")"
cardinal "$TMP/mixto_b.log" $((DURACION + 10)) --mundo=pruebas/arena_b.seed --puerto=7975 --nexus="$TMP/nexus3" "${CERT[@]}"
# --- 4. Guardar y volver, contraseña equivocada y un personaje en un solo mundo ----
cardinal "$TMP/cuentas.log" $((DURACION + 24)) --mundo=pruebas/arena_a.seed --puerto=7976 --nexus="$TMP/nexus4" "${CERT[@]}"
cardinal "$TMP/cuentas_b.log" $((DURACION + 10)) --mundo=pruebas/arena_b.seed --puerto=7977 --nexus="$TMP/nexus4" "${CERT[@]}"
# --- 5. NPC y misiones ----------------------------------------------------------
cardinal "$TMP/misiones.log" $((DURACION + 10)) --mundo=pruebas/arena_a.seed --puerto=7979 --nexus="$TMP/nexus6" "${CERT[@]}"
# --- 6. Chat y grupos: dos bots se saludan, forman grupo y cazan juntos ----------
cardinal "$TMP/grupo.log" $((DURACION + 10)) --mundo=pruebas/arena_a.seed --puerto=7980 --nexus="$TMP/nexus7" "${CERT[@]}"
# --- 7. Eventos del mundo: zonas, puerta, marcas, refuerzos y trampa ---------------
cardinal "$TMP/eventos.log" $((DURACION + 10)) --mundo=pruebas/arena_eventos.seed --puerto=7981 --nexus="$TMP/nexus8" "${CERT[@]}"
# --- 8. Pasaporte: un mundo da una llave y un logro; el otro los reconoce ------------
cardinal "$TMP/pasaporte_valle.log" $((DURACION + 10)) --mundo=pruebas/pasaporte_a.seed --puerto=7982 --nexus="$TMP/nexus9" "${CERT[@]}"
cardinal "$TMP/pasaporte_ciudad.log" $((DURACION + 10)) --mundo=pruebas/pasaporte_b.seed --puerto=7983 --nexus="$TMP/nexus9" "${CERT[@]}"
# --- 9. Nexus en red: el servicio en Rust y dos mundos por HTTPS (uno de Rust y otro de Godot) ---
timeout $((DURACION + 14)) "$NEXUS_RUST" --puerto-nexus=7822 --nexus="$TMP/nexus10" --nexus-clave="$CLAVE_NEXUS" >"$TMP/nexus_servicio.log" 2>&1 &
for _ in $(seq 1 40); do [ -f "$TMP/nexus10/tls/nexus.crt" ] && break; sleep 0.25; done
NX=(--nexus=https://127.0.0.1:7822 --nexus-cert="$TMP/nexus10/tls/nexus.crt" --nexus-clave="$CLAVE_NEXUS")
cardinal "$TMP/red_a.log" $((DURACION + 10)) --mundo=pruebas/arena_a.seed --puerto=7991 "${NX[@]}" "${CERT[@]}"
godot "$TMP/red_b.log" $((DURACION + 12)) --server --mundo=res://pruebas/arena_b.seed --puerto=7992 \
	--nexus=https://127.0.0.1:7822 --nexus-cert="$(ruta "$TMP/nexus10/tls/nexus.crt")" --nexus-clave="$CLAVE_NEXUS" \
	--cert="$(ruta "$TMP/mundo.crt")" --llave="$(ruta "$TMP/mundo.key")"
cardinal "$TMP/intruso.log" 10 --mundo=pruebas/arena_b.seed --puerto=7993 --nexus=https://127.0.0.1:7822 \
	--nexus-cert="$TMP/nexus10/tls/nexus.crt" --nexus-clave=clave-equivocada "${CERT[@]}"
cardinal "$TMP/sin_cert_nexus.log" 10 --mundo=pruebas/arena_b.seed --puerto=7994 --nexus=https://127.0.0.1:7822 \
	--nexus-clave="$CLAVE_NEXUS" "${CERT[@]}"
# --- 10. Contenido propio: un castillo con modelos, textura y sonido ----------------
timeout 60 "$GODOT" --headless --path . -s res://pruebas/recursos_de_prueba.gd -- "$(ruta "$TMP/mundos")" >"$TMP/recursos_crear.log" 2>&1
cardinal "$TMP/castillo.log" $((DURACION + 10)) --mundo="$TMP/mundos/castillo.seed" --puerto=7995 --nexus="$TMP/nexus11" "${CERT[@]}"
# --- 11. Avatares VRM: dos jugadores con avatar propio y uno sin avatar --------------
cardinal "$TMP/avatar_servidor.log" $((DURACION + 10)) --mundo=pruebas/arena_a.seed --puerto=7996 --nexus="$TMP/nexus12" --avatares="$TMP/av_servidor" "${CERT[@]}"
# --- 12. NPC con IA: un Ollama falso, otro --ia sin nada y otro sin --ia --------------
esperar_linea "$TMP/ia_ollama_falso.log" "Escuchando en" 30   # en GitHub, Godot tarda en arrancar
cardinal "$TMP/ia_servidor.log" $((DURACION + 10)) --mundo=pruebas/arena_a.seed --puerto=7999 --nexus="$TMP/nexus13" \
	--ia=http://127.0.0.1:7998 --ia-espera=3 "${CERT[@]}"
cardinal "$TMP/ia_caida_servidor.log" $((DURACION + 10)) --mundo=pruebas/arena_a.seed --puerto=8000 --nexus="$TMP/nexus14" \
	--ia=http://127.0.0.1:7997 --ia-espera=3 "${CERT[@]}"
cardinal "$TMP/ia_apagada_servidor.log" $((DURACION + 10)) --mundo=pruebas/arena_a.seed --puerto=8001 --nexus="$TMP/nexus15" "${CERT[@]}"
sleep 4

godot "$TMP/ia_cliente.log" "$DURACION" --join=127.0.0.1 --puerto=7999 --nombre=Charlador --bot=ia --avatares="$(ruta "$TMP/av20")" "${CLIENTE[@]}"
godot "$TMP/ia_caida_cliente.log" "$DURACION" --join=127.0.0.1 --puerto=8000 --nombre=Charlador --bot=ia --avatares="$(ruta "$TMP/av21")" "${CLIENTE[@]}"
godot "$TMP/ia_apagada_cliente.log" "$DURACION" --join=127.0.0.1 --puerto=8001 --nombre=Callado --bot=ia --avatares="$(ruta "$TMP/av22")" "${CLIENTE[@]}"
godot "$TMP/avatar_ana.log" "$DURACION" --join=127.0.0.1 --puerto=7996 --nombre=Ana --bot=quieto --avatares="$(ruta "$TMP/av_ana")" \
	--avatar="$(ruta "$TMP/avatar_a.vrm")" "${CLIENTE[@]}"
( sleep 4; godot "$TMP/avatar_beto.log" $((DURACION - 4)) --join=127.0.0.1 --puerto=7996 --nombre=Beto --bot=quieto --avatares="$(ruta "$TMP/av_beto")" \
	--avatar="$(ruta "$TMP/avatar_b.vrm")" "${CLIENTE[@]}" ) &
( sleep 8; godot "$TMP/avatar_caro.log" $((DURACION - 8)) --join=127.0.0.1 --puerto=7996 --nombre=Caro --bot=quieto --avatares="$(ruta "$TMP/av_caro")" \
	--sin-avatar "${CLIENTE[@]}" ) &
godot "$TMP/castillo_1.log" 16 --join=127.0.0.1 --puerto=7995 --nombre=Visita --bot=quieto --recursos="$(ruta "$TMP/cache_castillo")" \
	--salir-tras=10 --avatares="$(ruta "$TMP/av18")" "${CLIENTE[@]}"
( sleep 17; godot "$TMP/castillo_2.log" 10 --join=127.0.0.1 --puerto=7995 --nombre=Visita --recursos="$(ruta "$TMP/cache_castillo")" \
	--salir-tras=6 --avatares="$(ruta "$TMP/av19")" "${CLIENTE[@]}" ) &
godot "$TMP/red_viajera.log" "$DURACION" --join=127.0.0.1 --puerto=7991 --nombre=Remota --bot=portal --diagnostico --avatares="$(ruta "$TMP/av17")" "${CLIENTE[@]}"
godot "$TMP/eventos_visitante_1.log" 17 --join=127.0.0.1 --puerto=7981 --nombre=Visitante --bot=quieto --salir-tras=13 --avatares="$(ruta "$TMP/av12")" "${CLIENTE[@]}"
# Corredor entra después: así Visitante ocupa el punto de aparición, al alcance de los limos.
( sleep 3; godot "$TMP/eventos_corredor.log" $((DURACION - 3)) --join=127.0.0.1 --puerto=7981 --nombre=Corredor --bot --avatares="$(ruta "$TMP/av13")" "${CLIENTE[@]}" ) &
( sleep 19; godot "$TMP/eventos_visitante_2.log" 10 --join=127.0.0.1 --puerto=7981 --nombre=Visitante --salir-tras=7 --avatares="$(ruta "$TMP/av14")" "${CLIENTE[@]}" ) &
godot "$TMP/pasaporte_viajera.log" "$DURACION" --join=127.0.0.1 --puerto=7982 --nombre=Viajera --bot=portal --chat-al-entrar=/pasaporte --avatares="$(ruta "$TMP/av15")" "${CLIENTE[@]}"
( sleep 4; godot "$TMP/pasaporte_novata.log" 14 --join=127.0.0.1 --puerto=7983 --nombre=Novata --salir-tras=10 --avatares="$(ruta "$TMP/av16")" "${CLIENTE[@]}" ) &
godot "$TMP/grupo_alfa.log" "$DURACION" --join=127.0.0.1 --puerto=7980 --nombre=Alfa --bot=grupo --avatares="$(ruta "$TMP/av10")" "${CLIENTE[@]}"
godot "$TMP/grupo_beta.log" "$DURACION" --join=127.0.0.1 --puerto=7980 --nombre=Beta --bot=grupo --avatares="$(ruta "$TMP/av11")" "${CLIENTE[@]}"
godot "$TMP/misiones_cliente.log" $((DURACION + 8)) --join=127.0.0.1 --puerto=7979 --nombre=Aventurero --bot=npc --diagnostico --avatares="$(ruta "$TMP/av9")" "${CLIENTE[@]}"
godot "$TMP/combate_cliente.log" "$DURACION" --join=127.0.0.1 --puerto=7971 --nombre=Luchador --bot=quieto --diagnostico --avatares="$(ruta "$TMP/av1")" "${CLIENTE[@]}"
godot "$TMP/charla.log" "$DURACION" --join=127.0.0.1 --puerto=7978 --nombre=Charla --chat-al-entrar="Hola desde Godot" --avatares="$(ruta "$TMP/av2")" "${CLIENTE[@]}"
godot "$TMP/viaje_cliente.log" "$DURACION" --join=127.0.0.1 --puerto=7972 --nombre=Viajero --bot=portal --diagnostico --avatares="$(ruta "$TMP/av3")" \
	--avatar="$(ruta "$TMP/avatar_a.vrm")" "${CLIENTE[@]}"
godot "$TMP/mixto_cliente.log" "$DURACION" --join=127.0.0.1 --puerto=7974 --nombre=Mixto --bot=portal --diagnostico --avatares="$(ruta "$TMP/av4")" "${CLIENTE[@]}"
# 20 s desde que arranca (no desde que entra): en GitHub tarda en entrar y debe alcanzar a subir de nivel
# y seguir conectado cuando llegan el impostor y el de «dos mundos».
godot "$TMP/persistencia_1.log" 26 --join=127.0.0.1 --puerto=7976 --nombre=Persistente --bot=quieto --salir-tras=20 --avatares="$(ruta "$TMP/av5")" "${CLIENTE[@]}"
# Cada cliente espera lo que necesita (no un tiempo fijo): en GitHub los primeros arrancan tarde.
( esperar_linea "$TMP/cuentas.log" "Persistente salió del mundo. Progreso guardado" 40; sleep 1
  godot "$TMP/persistencia_2.log" 16 --join=127.0.0.1 --puerto=7976 --nombre=Persistente --diagnostico --salir-tras=12 --avatares="$(ruta "$TMP/av6")" "${CLIENTE[@]}" ) &
( esperar_linea "$TMP/persistencia_1.log" "Bienvenido a la Semilla, Persistente" 20
  godot "$TMP/impostor.log" 18 --join=127.0.0.1 --puerto=7976 --nombre=Persistente --contrasena=otra-clave --cert-servidor="$(ruta "$TMP/mundo.crt")" --avatares="$(ruta "$TMP/av7")" ) &
( esperar_linea "$TMP/persistencia_1.log" "Bienvenido a la Semilla, Persistente" 20
  godot "$TMP/unica_b.log" 18 --join=127.0.0.1 --puerto=7977 --nombre=Persistente --avatares="$(ruta "$TMP/av8")" "${CLIENTE[@]}" ) &
PYTHON="$(command -v python3 || command -v python || true)"
if [ -n "$PYTHON" ]; then
	( sleep 3; timeout 30 "$PYTHON" -I pruebas/cliente_protocolo.py --puerto=7978 --cert="$TMP/mundo.crt" --nombre=Pythonia \
		--segundos=10 >"$TMP/python.log" 2>&1 ) &
fi
sleep $((DURACION + 4))
wait

echo "Combate, objetos y niveles (Godot juega en un mundo de Rust):"
comprobar "$TMP/combate.log" "Cardinal sin Godot, Rust" "el mundo lo sirve Cardinal en Rust"
comprobar "$TMP/combate.log" "en línea con 1 enemigos" "carga el mundo y su enemigo"
comprobar "$TMP/combate_cliente.log" "Bienvenido a la Semilla, Luchador" "el cliente de Godot entra"
comprobar "$TMP/combate.log" "Luchador derrotó a Blanco" "el bot derrota al enemigo"
comprobar "$TMP/combate.log" "Luchador subió a nivel 2" "sube de nivel con las reglas del mundo"
comprobar "$TMP/combate.log" "Luchador recogió Espada de madera" "recoge el botín"
comprobar "$TMP/combate.log" "Luchador equipó Espada de madera" "equipa el arma"
comprobar "$TMP/combate.log" "Luchador usó Poción \(\+40 vida\)" "bebe pociones"
# Solo la parte de Luchador (en la línea también puede salir otro jugador).
ultima=$(grep "Luchador Nv" "$TMP/combate_cliente.log" | sed -E 's/, ([A-Za-z0-9_]+ Nv[0-9])/\n\1/g' \
	| grep "Luchador Nv" | grep 'EQ{"arma":"espada_madera"}' | tail -1)
nv=$(echo "$ultima" | sed -nE 's/.*Luchador Nv([0-9]+).*/\1/p')
atk=$(echo "$ultima" | sed -nE 's/.*ATK([0-9]+).*/\1/p')
if [ -n "$nv" ] && [ -n "$atk" ] && [ "$atk" -eq $((10 + 2 * (nv - 1) + 3)) ]; then
	echo "  OK    el cliente ve las estadísticas que calcula Rust (nivel $nv, ATK $atk con la espada)"
else
	echo "  FALLO el cliente ve las estadísticas que calcula Rust (última línea: ${ultima:-ninguna})"
	fallos=$((fallos + 1))
fi
comprobar "$TMP/charla_servidor.log" "\[Chat\] General Charla: Hola desde Godot" "el chat llega al mundo"
comprobar "$TMP/charla.log" "\[Chat\] (General )?Charla: Hola desde Godot|general.*Hola desde Godot" "y vuelve a los jugadores"

echo "Viaje entre dos mundos de Rust:"
comprobar "$TMP/viaje_a.log" "Viajero viaja a 'arena_b'" "el portal manda al jugador al otro mundo"
comprobar "$TMP/viaje_b.log" "Viajero llegó desde 'arena_a'" "el otro mundo lo recibe desde el Nexus"
comprobar "$TMP/viaje_cliente.log" "'Arena de pruebas B'.*Viajero.*DEF(19|2[0-9]).*EQ\{[^}]*\"armadura\":\"armadura_cuero\"" "la armadura viaja y se convierte (+10 en la arena B)"
comprobar "$TMP/viaje_a.log" "Viajero llegó desde 'arena_b'" "y vuelve (ida y vuelta)"

echo "Viaje mixto (Godot ↔ Rust con el mismo Nexus):"
comprobar "$TMP/mixto_a.log" "Mixto viaja a 'arena_b'" "el mundo de Godot manda al jugador al de Rust"
comprobar "$TMP/mixto_b.log" "Mixto llegó desde 'arena_a'" "el mundo de Rust lo recibe"
comprobar "$TMP/mixto_a.log" "Mixto llegó desde 'arena_b'" "y el de Godot lo recibe de vuelta"

echo "NPC y misiones:"
comprobar "$TMP/misiones_cliente.log" "\\[Diálogo\\] Guía: Hola, soy el guía" "el NPC responde con su diálogo"
comprobar "$TMP/misiones.log" "Aventurero aceptó la misión 'Primer encargo'" "hablar acepta la primera misión"
comprobar "$TMP/misiones.log" "Aventurero cumplió el objetivo de 'Primer encargo'" "derrotar al enemigo cuenta para la misión"
comprobar "$TMP/misiones.log" "Aventurero completó la misión 'Primer encargo'" "volver a hablar entrega la misión"
comprobar "$TMP/misiones.log" "Aventurero completó la misión 'Traer una espada'" "misión de recolectar: entrega el objeto"
comprobar "$TMP/misiones_cliente.log" "INV\\{[^}]*armadura_hierro" "la recompensa llega al inventario"
comprobar "$TMP/misiones_cliente.log" "Pruebas superadas" "con todo hecho, el NPC se despide"

echo "Chat y grupos:"
comprobar "$TMP/grupo.log"      "\\[Chat\\] General Alfa: Hola a todos" "Cardinal recibe el mensaje del canal general"
comprobar "$TMP/grupo_beta.log" "\\[Chat\\] general Alfa: Hola a todos" "el mensaje general llega a los demás jugadores"
comprobar "$TMP/grupo_alfa.log" "\\[Chat\\] sistema : 'Fantasma' no está en este mundo" "un privado a alguien ausente se rechaza"
comprobar "$TMP/grupo.log"      "Beta se unió al grupo de Alfa" "invitar y aceptar forman un grupo"
comprobar "$TMP/grupo_beta.log" "\\[Grupo\\] Alfa, Beta \\(líder: Alfa\\)" "los miembros reciben la lista del grupo"
comprobar "$TMP/grupo_alfa.log" "\\[Chat\\] grupo Beta: Listos para cazar" "el canal de grupo llega a los compañeros"
comprobar "$TMP/grupo_beta.log" "\\[Chat\\] privado_de Alfa: Te cubro la espalda" "el mensaje privado llega a su destino"
comprobar "$TMP/grupo_alfa.log" "Vas demasiado rápido" "el límite anti-spam frena una ráfaga larga"
comprobar "$TMP/grupo.log"      "El grupo de (Alfa|Beta) reparte [0-9]+ EXP entre 2 jugadores" "el grupo comparte la experiencia"

echo "Eventos del mundo:"
comprobar "$TMP/eventos.log" "\\[Eventos\\] 6 eventos, 2 zonas y 2 variables" "Cardinal carga los eventos del mundo"
comprobar "$TMP/eventos_visitante_1.log" "Hola Visitante: es tu visita número 1 \\(visitas del mundo: [12]\\)" "al entrar al mundo: mensaje con variables y marcas"
comprobar "$TMP/eventos_visitante_1.log" "Encontraste 2 pociones en la entrada" "al entrar en una zona: un regalo"
comprobar "$TMP/eventos.log" "'refuerzos'\\." "un evento por tiempo («cada»)"
comprobar "$TMP/eventos.log" "Un evento hizo aparecer a Limo de evento" "un evento hace aparecer un enemigo"
comprobar "$TMP/eventos.log" "'abrir_puerta' por" "al derrotar: una condición con una variable del mundo"
comprobar "$TMP/eventos_corredor.log" "\\[Mundo\\] Bloque 'puerta' oculto" "la puerta se abre en los clientes"
comprobar "$TMP/eventos_corredor.log" "\\[Mundo\\] Bloque 'puerta' visible en \\(0.0, 1.0, -8.0\\)" "tras esperar, se cierra y se mueve"
comprobar "$TMP/eventos_corredor.log" "¡Una trampa! Vuelves a la entrada" "una trampa: daño y teletransporte"
comprobar "$TMP/eventos_visitante_2.log" "es tu visita número 2" "las marcas del jugador se guardan en el Nexus"
comprobar "$TMP/eventos_visitante_2.log" "\\[Mundo\\] Bloque 'puerta' visible en \\(0.0, 1.0, -8.0\\)" "quien llega tarde ve la puerta donde está ahora"
if [ "$(grep -c "'regalo' por Visitante" "$TMP/eventos.log")" = "1" ]; then
	echo "  OK    «una vez por jugador» no se repite al volver"
else
	echo "  FALLO «una vez por jugador» no se repite al volver"; fallos=$((fallos + 1))
fi

echo "Pasaporte universal:"
comprobar "$TMP/pasaporte_viajera.log" "¡Logro conseguido: Explorador del valle!" "un evento da un logro"
comprobar "$TMP/pasaporte_viajera.log" "La puerta antigua reconoce tu llave del valle \\(visitaste el valle 1" "otro mundo lee una marca y las visitas de este"
comprobar "$TMP/pasaporte_viajera.log" "Tienes 2 logros: eres un coleccionista" "y los logros conseguidos en otros mundos"
comprobar "$TMP/pasaporte_viajera.log" "Pasaporte de Viajera .*pasaporte_a \\(1 vez\\), pasaporte_b \\(1 vez\\).*Logros \\(2\\)" "/pasaporte muestra mundos visitados y logros"
comprobar "$TMP/pasaporte_novata.log" "La puerta antigua no se abre" "quien no estuvo en el otro mundo no tiene la llave"

echo "Nexus en red (HTTPS):"
comprobar "$TMP/red_a.log" "Anunciado en el Nexus \\(https://127.0.0.1:7822\\)" "Cardinal en Rust usa el Nexus en red"
comprobar "$TMP/nexus_servicio.log" "Entrada de 'Remota': aceptada" "el Nexus en red acepta la cuenta"
comprobar "$TMP/red_a.log" "Remota viaja a 'arena_b'" "un mundo de Rust manda al jugador a uno de Godot por el Nexus en red"
comprobar "$TMP/red_b.log" "Remota llegó desde 'arena_a'" "el mundo de Godot lo recibe del Nexus en red"
comprobar "$TMP/red_a.log" "Remota llegó desde 'arena_b'" "y vuelve al de Rust"
comprobar "$TMP/nexus_servicio.log" "rechazado a /latido: clave incorrecta" "un mundo sin la clave del Nexus no puede anunciarse"
comprobar "$TMP/sin_cert_nexus.log" "El certificado del Nexus no es el esperado" "un mundo sin el certificado del Nexus no se conecta a él"

echo "NPC con IA (Ollama falso, sin Ollama de verdad):"
comprobar "$TMP/ia_servidor.log" "\\[IA\\] Modelo .* listo" "Cardinal en Rust se conecta con la IA al arrancar"
comprobar "$TMP/ia_cliente.log" "\\[Diálogo\\] Guía: Tú: Hola, ¿quién eres\\? / Soy un guía falso" "el NPC con personalidad responde con la IA"
comprobar "$TMP/ia_ollama_falso.log" "Eres un guia de pruebas muy amable" "el prompt lleva la personalidad del NPC"
comprobar "$TMP/ia_ollama_falso.log" "Primer encargo.*aún no se la has encargado" "el prompt lleva el estado de las misiones del jugador"
comprobar "$TMP/ia_ollama_falso.log" "\"role\":\"assistant\"" "la IA recuerda la conversación (historial corto)"
comprobar "$TMP/ia_cliente.log" "\\[Chat\\] sistema : Espera" "el límite por jugador frena preguntas seguidas"
comprobar "$TMP/ia_servidor.log" "tardó más de 3 s" "si la IA tarda demasiado, Cardinal deja de esperar"
comprobar "$TMP/ia_cliente.log" "Tú: Cuéntame algo lento / Hola, soy el guía de pruebas" "si la IA tarda, el NPC usa su diálogo fijo"
comprobar "$TMP/ia_caida_cliente.log" "Tú: Hola, ¿quién eres\\? / Hola, soy el guía de pruebas" "si no hay IA en esa dirección, el NPC usa su diálogo fijo"
comprobar "$TMP/ia_apagada_cliente.log" "Tú: Hola, ¿quién eres\\? / Hola, soy el guía de pruebas" "sin --ia, el NPC usa su diálogo fijo"

echo "Avatares VRM:"
comprobar "$TMP/vrm.log" "VRM de prueba creado" "se crean los avatares de prueba"
comprobar "$TMP/avatar_ana.log" "Subiendo mi avatar al servidor" "el jugador sube su avatar a Cardinal en Rust"
comprobar "$TMP/avatar_servidor.log" "recibido y validado \\('Avatar A', VRM 1.0\\)" "Rust lo recibe y lo valida (VRM)"
comprobar "$TMP/avatar_servidor.log" "recibido y validado \\('Avatar B'" "un segundo avatar también llega"
comprobar "$TMP/avatar_ana.log" "Ana ahora usa su avatar 'Avatar A'" "cada jugador se ve con su avatar"
comprobar "$TMP/avatar_ana.log" "Beto ahora usa su avatar 'Avatar B'" "y ve el avatar de quien llega después"
comprobar "$TMP/avatar_caro.log" "Avatar descargado" "quien no tiene un avatar lo descarga del servidor de Rust"
comprobar "$TMP/avatar_caro.log" "Ana ahora usa su avatar 'Avatar A'" "y ve a los demás con su avatar"
comprobar "$TMP/avatar_caro.log" "Beto ahora usa su avatar 'Avatar B'" "(los dos avatares)"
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
comprobar "$TMP/viaje_b.log" "recibido y validado \\('Avatar A'" "al viajar, el avatar llega al otro mundo"
comprobar "$TMP/viaje_cliente.log" "Viajero ahora usa su avatar 'Avatar A'" "y el viajero lo sigue usando"

echo "Contenido propio:"
comprobar "$TMP/castillo.log" "\\[Recursos\\] 3 recursos del mundo listos para repartir" "Cardinal en Rust lee y revisa los archivos del mundo"
comprobar "$TMP/castillo.log" "2 modelos colocados \\(1 sólidos\\)" "coloca los modelos (los sólidos chocan)"
comprobar "$TMP/castillo_1.log" "Descargando 3 recursos del mundo" "el jugador descarga los recursos del servidor de Rust"
comprobar "$TMP/castillo_1.log" "3 de 3 recursos del mundo listos" "los revisa y los construye"
comprobar "$TMP/castillo_1.log" "2 modelos colocados, 2 bloques con textura, música sonando" "ve modelos, texturas y oye la música"
comprobar "$TMP/castillo_1.log" "Sonido 'pitido'" "un evento hace sonar un sonido del mundo"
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
comprobar "$TMP/castillo_2.log" "3 de 3 recursos del mundo listos" "al volver, los usa desde su caché"
if grep -q "Descargando" "$TMP/castillo_2.log"; then
	echo "  FALLO al volver no descarga nada otra vez"; fallos=$((fallos + 1))
else
	echo "  OK    al volver no descarga nada otra vez"
fi

echo "Cuentas y sesiones:"
comprobar "$TMP/cuentas.log" "Persistente salió del mundo. Progreso guardado" "al salir se guarda en el Nexus"
comprobar "$TMP/persistencia_2.log" "Bienvenido de vuelta a Arena de pruebas A, Persistente \(nivel [2-9]\)" "al volver conserva el nivel"
comprobar "$TMP/persistencia_2.log" "Persistente .*EQ\{\"arma\":\"espada_madera\"\}" "y el inventario y el equipo"
comprobar "$TMP/impostor.log" "Contraseña incorrecta para 'Persistente'" "una contraseña equivocada no entra"
comprobar "$TMP/unica_b.log" "'Persistente' ya está jugando en otro mundo \(arena_a\)" "no se puede jugar en dos mundos a la vez"
if ! grep -qE "Bienvenido de vuelta a Arena de pruebas A, Persistente \(nivel [2-9]\)" "$TMP/persistencia_2.log" 2>/dev/null; then
	echo "    (para investigar) cuentas.log:"; grep -E "Persistente" "$TMP/cuentas.log" | tail -8 | sed 's/^/      /'
	echo "    persistencia_1.log:"; grep -E "Bienvenido|Saliendo|nivel" "$TMP/persistencia_1.log" | tail -4 | sed 's/^/      /'
	echo "    persistencia_2.log:"; grep -E "Bienvenido|rechaz|ya está" "$TMP/persistencia_2.log" | tail -4 | sed 's/^/      /'
fi

echo "Protocolo abierto (cliente en Python contra Cardinal en Rust):"
if [ -z "$PYTHON" ]; then
	echo "  OMITIDA (falta python3)"
elif grep -q "FALLO" "$TMP/python.log" || ! grep -q "OK    ataca" "$TMP/python.log"; then
	echo "  FALLO el cliente en Python juega en el mundo de Rust (ver $TMP/python.log)"; fallos=$((fallos + 1))
else
	echo "  OK    el cliente en Python juega en el mundo de Rust (sin Godot en ninguna parte)"
fi

echo "Errores:"
if grep -l "SCRIPT ERROR\|panicked" "$TMP"/*.log >/dev/null 2>&1; then
	echo "  FALLO hay errores:"
	grep -h -A2 "SCRIPT ERROR\|panicked" "$TMP"/*.log | head -20
	fallos=$((fallos + 1))
else
	echo "  OK    ningún registro tiene errores"
fi

if [ "$fallos" -ne 0 ]; then
	echo "--- Últimas líneas de cada registro ---"
	for f in "$TMP"/*.log; do echo "== $(basename "$f")"; grep -vE "Unreferenced|string_name|RID alloc|PagedAlloc|^\s*$" "$f" | tail -8; done
fi
if [ "$fallos" -eq 0 ]; then
	echo "RESULTADO: TODO BIEN (0 fallos)"
	exit 0
fi
echo "RESULTADO: HAY FALLOS ($fallos fallos)"
exit 1

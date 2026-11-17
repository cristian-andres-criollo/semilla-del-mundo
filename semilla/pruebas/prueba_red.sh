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
CLAVE_NEXUS="clave-de-prueba-123"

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

# Fase E: los mundos cifran con DTLS usando el certificado de esta PC
# (user://tls/mundo.crt). Se crea antes, una sola vez, para que los servidores
# no lo creen todos a la vez; los clientes de esta PC confían en él.
timeout 120 "$GODOT" --headless --path . -- --crear-certificado >"$TMP/certificado.log" 2>&1
# Otro certificado cualquiera: un cliente que solo confía en él no debe entrar.
timeout 120 "$GODOT" --headless --path . -- --crear-certificado="$(ruta "$TMP/ajeno")" >>"$TMP/certificado.log" 2>&1
# Fase D: dos avatares VRM pequeños creados por código (pruebas/vrm_de_prueba.gd).
timeout 60 "$GODOT" --headless --path . -s res://pruebas/vrm_de_prueba.gd -- "$(ruta "$TMP/avatar_a.vrm")" "Avatar A" >"$TMP/vrm.log" 2>&1
timeout 60 "$GODOT" --headless --path . -s res://pruebas/vrm_de_prueba.gd -- "$(ruta "$TMP/avatar_b.vrm")" "Avatar B" >>"$TMP/vrm.log" 2>&1

# El Ollama falso (prueba 7) arranca antes que todo: el servidor con IA le habla
# nada más arrancar, y bajo carga podría llegar antes que él.
timeout $((DURACION + 20)) "$GODOT" --headless --path . --script res://pruebas/ollama_falso.gd -- --puerto=7990 >"$TMP/ia_ollama_falso.log" 2>&1 &
# --- 1. Combate: un bot quieto derrota al enemigo que se le acerca ---------------
N1="$(ruta "$TMP/nexus1")"
arrancar "$TMP/combate_servidor.log" $((DURACION + 12)) --server --mundo=res://pruebas/arena_a.seed --puerto=7901 --nexus="$N1"
# --- 2. Viaje: dos mundos y un bot que camina hacia los portales ----------------
N2="$(ruta "$TMP/nexus2")"
arrancar "$TMP/viaje_a.log" $((DURACION + 12)) --server --mundo=res://pruebas/arena_a.seed --puerto=7902 --nexus="$N2" --avatares="$(ruta "$TMP/av_viaje_a")"
arrancar "$TMP/viaje_b.log" $((DURACION + 12)) --server --mundo=res://pruebas/arena_b.seed --puerto=7903 --nexus="$N2" --avatares="$(ruta "$TMP/av_viaje_b")"
# --- 3. Persistencia: jugar, salir y volver a entrar con el mismo nombre ---------
N3="$(ruta "$TMP/nexus3")"
arrancar "$TMP/persistencia_servidor.log" $((DURACION + 12)) --server --mundo=res://pruebas/arena_a.seed --puerto=7904 --nexus="$N3"
# --- 4. Misiones: hablar con el NPC, cumplir y entregar dos misiones -------------
N4="$(ruta "$TMP/nexus4")"
arrancar "$TMP/misiones_servidor.log" $((DURACION + 12)) --server --mundo=res://pruebas/arena_a.seed --puerto=7905 --nexus="$N4"
# --- 5. Chat y grupos: dos bots se saludan, forman grupo y cazan juntos ---------
N5="$(ruta "$TMP/nexus5")"
arrancar "$TMP/grupo_servidor.log" $((DURACION + 12)) --server --mundo=res://pruebas/arena_a.seed --puerto=7906 --nexus="$N5"
# --- 6. Nexus en red: un servicio y dos mundos que lo comparten por HTTPS -------
N6="$(ruta "$TMP/nexus6")"
NX="https://127.0.0.1:7810"
NXCERT="$N6/tls/nexus.crt"   # el servicio lo crea al arrancar; los mundos confían en él
arrancar "$TMP/nexus_servicio.log" $((DURACION + 14)) --nexus-servicio --puerto-nexus=7810 --nexus="$N6" --nexus-clave="$CLAVE_NEXUS"
sleep 3
arrancar "$TMP/red_a.log" $((DURACION + 12)) --server --mundo=res://pruebas/arena_a.seed --puerto=7907 --nexus="$NX" --nexus-cert="$NXCERT" --nexus-clave="$CLAVE_NEXUS"
arrancar "$TMP/red_b.log" $((DURACION + 12)) --server --mundo=res://pruebas/arena_b.seed --puerto=7908 --nexus="$NX" --nexus-cert="$NXCERT" --nexus-clave="$CLAVE_NEXUS"
arrancar "$TMP/intruso.log" 10 --server --mundo=res://pruebas/arena_b.seed --puerto=7909 --nexus="$NX" --nexus-cert="$NXCERT" --nexus-clave=clave-equivocada
# Un mundo que no tiene el certificado del Nexus no puede hablar con él.
arrancar "$TMP/sin_cert_nexus.log" 10 --server --mundo=res://pruebas/arena_b.seed --puerto=7910 --nexus="$NX" --nexus-clave="$CLAVE_NEXUS"
# --- 8. Avatares VRM: dos jugadores con avatar propio y uno sin avatar -------
N12="$(ruta "$TMP/nexus12")"
arrancar "$TMP/avatar_servidor.log" $((DURACION + 12)) --server --mundo=res://pruebas/arena_a.seed --puerto=7914 --nexus="$N12" --avatares="$(ruta "$TMP/av_servidor")"
# --- 9. Reglas por mundo (Fase F): un mundo de magia y la conversión al viajar ---
N13="$(ruta "$TMP/nexus13")"
arrancar "$TMP/magia_servidor.log" $((DURACION + 12)) --server --mundo=res://pruebas/arena_magia.seed --puerto=7915 --nexus="$N13"
arrancar "$TMP/magia_destino.log" $((DURACION + 12)) --server --mundo=res://pruebas/arena_a.seed --puerto=7916 --nexus="$N13"
# --- 7. NPC con IA: un Ollama falso (no hace falta Ollama), y otro --ia sin nada ---
N9="$(ruta "$TMP/nexus9")"
arrancar "$TMP/ia_servidor.log" $((DURACION + 12)) --server --mundo=res://pruebas/arena_a.seed --puerto=7911 --nexus="$N9" --ia=http://127.0.0.1:7990 --ia-espera=3
N10="$(ruta "$TMP/nexus10")"
arrancar "$TMP/ia_caida_servidor.log" $((DURACION + 12)) --server --mundo=res://pruebas/arena_a.seed --puerto=7912 --nexus="$N10" --ia=http://127.0.0.1:7991 --ia-espera=3
N11="$(ruta "$TMP/nexus11")"
arrancar "$TMP/ia_apagada_servidor.log" $((DURACION + 12)) --server --mundo=res://pruebas/arena_a.seed --puerto=7913 --nexus="$N11"
sleep 4
arrancar "$TMP/ia_cliente.log" "$DURACION" --join=127.0.0.1 --puerto=7911 --nombre=Charlador --contrasena=clave123 --bot=ia
arrancar "$TMP/ia_caida_cliente.log" "$DURACION" --join=127.0.0.1 --puerto=7912 --nombre=Charlador --contrasena=clave123 --bot=ia
arrancar "$TMP/ia_apagada_cliente.log" "$DURACION" --join=127.0.0.1 --puerto=7913 --nombre=Callado --contrasena=clave123 --bot=ia
arrancar "$TMP/grupo_alfa.log" "$DURACION" --join=127.0.0.1 --puerto=7906 --nombre=Alfa --contrasena=clave123 --bot=grupo
arrancar "$TMP/grupo_beta.log" "$DURACION" --join=127.0.0.1 --puerto=7906 --nombre=Beta --contrasena=clave123 --bot=grupo
arrancar "$TMP/red_viajera.log" "$DURACION" --join=127.0.0.1 --puerto=7907 --nombre=Viajera --contrasena=secreta99 --bot=portal --diagnostico
( sleep 6; arrancar "$TMP/red_impostor.log" 8 --join=127.0.0.1 --puerto=7907 --nombre=Viajera --contrasena=otra-clave --diagnostico ) &
( sleep 6; arrancar "$TMP/red_corta.log" 8 --join=127.0.0.1 --puerto=7907 --nombre=Novato --contrasena=123 ) &
# Fase E: un personaje en un solo mundo a la vez.
arrancar "$TMP/unica_a.log" "$DURACION" --join=127.0.0.1 --puerto=7907 --nombre=Unica --contrasena=solo-una --bot=quieto
( sleep 7; arrancar "$TMP/unica_b.log" 8 --join=127.0.0.1 --puerto=7908 --nombre=Unica --contrasena=solo-una ) &
# Fase E: un cliente que solo confía en otro certificado no se conecta.
arrancar "$TMP/cert_ajeno.log" 12 --join=127.0.0.1 --puerto=7901 --nombre=Desconfiado --contrasena=clave123 --cert-servidor="$(ruta "$TMP/ajeno.crt")"
arrancar "$TMP/misiones_cliente.log" "$DURACION" --join=127.0.0.1 --puerto=7905 --nombre=Aventurero --contrasena=clave123 --bot=npc --diagnostico
arrancar "$TMP/combate_cliente.log" "$DURACION" --join=127.0.0.1 --puerto=7901 --nombre=Luchador --contrasena=clave123 --bot=quieto --diagnostico
arrancar "$TMP/viaje_cliente.log" "$DURACION" --join=127.0.0.1 --puerto=7902 --nombre=Viajero --contrasena=clave123 --bot=portal --diagnostico \
	--avatares="$(ruta "$TMP/av_viajero")" --avatar="$(ruta "$TMP/avatar_a.vrm")"
arrancar "$TMP/magia_maga.log" "$DURACION" --join=127.0.0.1 --puerto=7915 --nombre=Maga --contrasena=clave123 --bot=quieto --diagnostico
arrancar "$TMP/magia_viajera.log" "$DURACION" --join=127.0.0.1 --puerto=7915 --nombre=Conversa --contrasena=clave123 --bot=portal --diagnostico
arrancar "$TMP/avatar_ana.log" "$DURACION" --join=127.0.0.1 --puerto=7914 --nombre=Ana --contrasena=clave123 --bot=quieto \
	--avatares="$(ruta "$TMP/av_ana")" --avatar="$(ruta "$TMP/avatar_a.vrm")"
( sleep 4; arrancar "$TMP/avatar_beto.log" $((DURACION - 4)) --join=127.0.0.1 --puerto=7914 --nombre=Beto --contrasena=clave123 --bot=quieto \
	--avatares="$(ruta "$TMP/av_beto")" --avatar="$(ruta "$TMP/avatar_b.vrm")" ) &
( sleep 8; arrancar "$TMP/avatar_caro.log" $((DURACION - 8)) --join=127.0.0.1 --puerto=7914 --nombre=Caro --contrasena=clave123 --bot=quieto \
	--avatares="$(ruta "$TMP/av_caro")" --sin-avatar ) &
arrancar "$TMP/persistencia_1.log" 20 --join=127.0.0.1 --puerto=7904 --nombre=Persistente --contrasena=clave123 --bot=quieto --salir-tras=13
( sleep 16; arrancar "$TMP/persistencia_2.log" 12 --join=127.0.0.1 --puerto=7904 --nombre=Persistente --contrasena=clave123 --diagnostico --salir-tras=7 ) &
sleep $((DURACION + 7))

echo "Combate:"
comprobar "$TMP/combate_servidor.log" "en línea con 1 enemigos" "el servidor carga el mundo y su enemigo"
comprobar "$TMP/combate_cliente.log"  "Conectado como 'Luchador'" "el cliente se conecta"
comprobar "$TMP/combate_cliente.log"  "Bienvenido a la Semilla, Luchador" "Cardinal crea el personaje nuevo"
comprobar "$TMP/combate_servidor.log" "Luchador derrotó a Blanco" "el bot derrota al enemigo"
comprobar "$TMP/combate_servidor.log" "Luchador subió a nivel 2" "sube de nivel con la experiencia"
comprobar "$TMP/combate_cliente.log"  "Luchador Nv[2-9]" "el cliente recibe el nivel replicado"

echo "Objetos e inventario:"
comprobar "$TMP/combate_servidor.log" "Luchador recogió Espada de madera" "recoge el botín que suelta el enemigo"
comprobar "$TMP/combate_servidor.log" "Luchador equipó Espada de madera" "Cardinal valida y equipa el arma"
# El arma suma ataque: con la espada equipada, ATK = 10 + 2 × (nivel − 1) + 3, sea cual sea el nivel.
ultima=$(grep "Luchador Nv" "$TMP/combate_cliente.log" | grep 'EQ{"arma":"espada_madera"}' | tail -1)
nv=$(echo "$ultima" | sed -nE 's/.*Luchador Nv([0-9]+).*/\1/p')
atk=$(echo "$ultima" | sed -nE 's/.*ATK([0-9]+).*/\1/p')
if [ -n "$nv" ] && [ -n "$atk" ] && [ "$atk" -eq $((10 + 2 * (nv - 1) + 3)) ]; then
	echo "  OK    el arma suma ataque (nivel $nv: $((10 + 2 * (nv - 1))) + 3 de la espada = $atk)"
else
	echo "  FALLO el arma suma ataque (última línea: ${ultima:-ninguna con la espada equipada})"
	fallos=$((fallos + 1))
fi
comprobar "$TMP/combate_cliente.log"  "INV\{[^}]*\"pocion\"" "las pociones llegan al inventario del cliente"
comprobar "$TMP/combate_servidor.log" "Luchador usó Poción \(\+40 vida\)" "beber una poción cura y la gasta"
comprobar "$TMP/viaje_a.log" "Viajero recogió Armadura de cuero" "recoge un objeto colocado en el suelo"
comprobar "$TMP/viaje_cliente.log" "'Arena de pruebas B'.*Viajero.*DEF(19|2[0-9]).*EQ\{\"armadura\":\"armadura_cuero\"\}" "la armadura viaja y se convierte (vale +10 en la arena B)"

echo "Viaje entre mundos:"
comprobar "$TMP/viaje_cliente.log" "Viajando a 'Arena de pruebas B'" "el portal envía al cliente al otro servidor"
comprobar "$TMP/viaje_cliente.log" "llegó desde 'arena_a'" "llega a la arena B recordando el origen"
comprobar "$TMP/viaje_cliente.log" "'Arena de pruebas B'.*Viajero Nv[0-9]+ HP3[0-9][0-9]/" "la arena B convierte sus estadísticas"
comprobar "$TMP/viaje_cliente.log" "llegó desde 'arena_b'" "vuelve a la arena A por el otro portal"

echo "Guardar y reconectar:"
comprobar "$TMP/persistencia_1.log" "Bienvenido a la Semilla, Persistente" "primera conexión: personaje nuevo"
comprobar "$TMP/persistencia_servidor.log" "Persistente salió del mundo. Progreso guardado" "al salir, Cardinal guarda en el Nexus"
comprobar "$TMP/persistencia_2.log" "Bienvenido de vuelta a Arena de pruebas A, Persistente \(nivel [2-9]\)" "al volver, conserva el nivel ganado"
comprobar "$TMP/persistencia_2.log" "Persistente .*EQ\{\"arma\":\"espada_madera\"\}" "al volver, conserva el inventario y el equipo"

echo "NPCs y misiones:"
comprobar "$TMP/misiones_cliente.log"  "\[Diálogo\] Guía: Hola, soy el guía" "el NPC responde con su diálogo"
comprobar "$TMP/misiones_servidor.log" "Aventurero aceptó la misión 'Primer encargo'" "hablar acepta la primera misión"
comprobar "$TMP/misiones_servidor.log" "Aventurero cumplió el objetivo de 'Primer encargo'" "derrotar al enemigo cuenta para la misión"
comprobar "$TMP/misiones_servidor.log" "Aventurero completó la misión 'Primer encargo'" "volver a hablar entrega la misión"
comprobar "$TMP/misiones_servidor.log" "Aventurero completó la misión 'Traer una espada'" "misión de recolectar: entrega el objeto"
comprobar "$TMP/misiones_cliente.log"  "INV\{[^}]*armadura_hierro" "la recompensa llega al inventario"
comprobar "$TMP/misiones_cliente.log"  "Pruebas superadas" "con todo hecho, el NPC se despide"

echo "Chat y grupos:"
comprobar "$TMP/grupo_servidor.log" "\[Chat\] General Alfa: Hola a todos" "Cardinal recibe el mensaje del canal general"
comprobar "$TMP/grupo_beta.log"     "\[Chat\] general Alfa: Hola a todos" "el mensaje general llega a los demás jugadores"
comprobar "$TMP/grupo_alfa.log"     "\[Chat\] sistema : 'Fantasma' no está en este mundo" "un privado a alguien ausente se rechaza"
comprobar "$TMP/grupo_servidor.log" "Beta se unió al grupo de Alfa" "invitar y aceptar forman un grupo"
comprobar "$TMP/grupo_beta.log"     "\[Grupo\] Alfa, Beta \(líder: Alfa\)" "los miembros reciben la lista del grupo"
comprobar "$TMP/grupo_alfa.log"     "\[Chat\] grupo Beta: Listos para cazar" "el canal de grupo llega a los compañeros"
comprobar "$TMP/grupo_beta.log"     "\[Chat\] privado_de Alfa: Te cubro la espalda" "el mensaje privado llega a su destino"
comprobar "$TMP/grupo_alfa.log"     "Vas demasiado rápido" "el límite anti-spam frena una ráfaga larga"
comprobar "$TMP/grupo_servidor.log" "El grupo de (Alfa|Beta) reparte [0-9]+ EXP entre 2 jugadores" "el grupo comparte la experiencia"

echo "Nexus en red y cuentas:"
comprobar "$TMP/nexus_servicio.log" "\\[Nexus\\] Servicio en el puerto 7810" "el servicio del Nexus arranca"
comprobar "$TMP/nexus_servicio.log" "\\(HTTPS, certificado .*nexus.crt \\(recién creado\\)" "el servicio habla HTTPS con un certificado propio"
comprobar "$TMP/red_a.log"          "Anunciado en el Nexus \\(https://127.0.0.1:7810\\)" "el mundo usa el Nexus remoto por HTTPS"
comprobar "$TMP/nexus_servicio.log" "Entrada de 'Viajera': aceptada" "el Nexus crea la cuenta con contraseña"
comprobar "$TMP/red_viajera.log"    "Viajando a 'Arena de pruebas B'" "viaja entre dos mundos que comparten el Nexus por red"
comprobar "$TMP/red_viajera.log"    "llegó desde 'arena_a'" "el otro mundo recibe el personaje desde el Nexus remoto"
comprobar "$TMP/red_impostor.log"   "Contraseña incorrecta para 'Viajera'" "una contraseña equivocada no entra"
comprobar "$TMP/red_corta.log"      "La contraseña debe tener de 6 a 64 caracteres" "una contraseña demasiado corta se rechaza"
comprobar "$TMP/nexus_servicio.log" "rechazado a /latido: clave incorrecta" "un mundo sin la clave del Nexus no puede anunciarse"
comprobar "$TMP/sin_cert_nexus.log" "El certificado del Nexus no es el esperado" "un mundo sin el certificado del Nexus no se conecta a él"

echo "Seguridad (Fase E):"
comprobar "$TMP/combate_servidor.log" "Servidor escuchando en el puerto 7901 \\(cifrado DTLS" "los mundos cifran con DTLS"
comprobar "$TMP/combate_cliente.log"  "cifrado DTLS, verificando el certificado del servidor" "el cliente cifra y verifica al servidor"
comprobar "$TMP/cert_ajeno.log"       "No se pudo conectar" "con otro certificado, el cliente no se conecta"
if grep -q "Bienvenido" "$TMP/cert_ajeno.log"; then
	echo "  FALLO un cliente con otro certificado no debe entrar"; fallos=$((fallos + 1))
fi
comprobar "$TMP/unica_a.log"          "Bienvenido a la Semilla, Unica" "un personaje entra en un mundo"
comprobar "$TMP/unica_b.log"          "'Unica' ya está jugando en otro mundo \\(arena_a\\)" "no puede entrar a la vez en otro mundo"
comprobar "$TMP/viaje_cliente.log"    "llegó desde 'arena_b'" "al viajar, la sesión pasa de un mundo a otro (ida y vuelta)"
comprobar "$TMP/persistencia_2.log"   "Bienvenido de vuelta" "al salir se libera la sesión y puede volver a entrar"
if grep -q '"cuenta"' "$TMP"/red_*.log "$TMP"/nexus_servicio.log; then
	echo "  FALLO la contraseña (hash) nunca sale del Nexus"; fallos=$((fallos + 1))
elif grep -q '"hash"' "$TMP"/nexus6/personajes/viajera.json 2>/dev/null; then
	echo "  OK    la contraseña se guarda solo como hash con sal"
else
	echo "  FALLO la contraseña se guarda solo como hash con sal"; fallos=$((fallos + 1))
fi
if grep -q "secreta99" "$TMP"/nexus6/personajes/viajera.json 2>/dev/null; then
	echo "  FALLO la contraseña aparece en claro en el Nexus"; fallos=$((fallos + 1))
fi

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
comprobar "$TMP/viaje_cliente.log"    "Viajero ahora usa su avatar 'Avatar A'" "y el viajero lo sigue usando"

echo "Reglas por mundo (Fase F):"
comprobar "$TMP/magia_maga.log"     "Maga Nv1 HP60/60 .*ST\\{\"aguante\":1,\"mana\":40,\"poder\":9,\"vida\":60\\}" "el mundo define sus propias estadísticas (vida, maná, poder, aguante)"
comprobar "$TMP/magia_maga.log"     "REC\\{\"mana\":[0-9]+\\}" "el maná es un recurso que llega al cliente"
comprobar "$TMP/magia_servidor.log" "Maga usó Chispa sobre 1 enemigo" "un hechizo del mundo (Chispa) gasta maná y golpea"
comprobar "$TMP/magia_servidor.log" "Maga derrotó a Gólem de prueba" "los hechizos y su fórmula de daño derrotan enemigos"
comprobar "$TMP/magia_servidor.log" "Maga subió a nivel 2" "su propia curva de experiencia"
comprobar "$TMP/magia_servidor.log" "Maga usó Nova sobre" "una habilidad de área que se desbloquea en el nivel 2"
comprobar "$TMP/magia_servidor.log" "Maga equipó Bastón de roble" "equipa en una ranura propia del mundo (bastón)"
comprobar "$TMP/magia_maga.log"     "EQ\\{[^}]*\"baston\":\"baston_roble\"" "el equipo en ranuras nuevas llega al cliente"
comprobar "$TMP/magia_maga.log"     "Maga Nv[2-9] .*\"poder\":(1[5-9]|[2-9][0-9])" "el bastón suma poder a su estadística"
comprobar "$TMP/magia_viajera.log"  "llegó desde 'arena_magia'" "viaja del mundo de magia a la arena de acción"
comprobar "$TMP/magia_viajera.log"  "'Arena de pruebas A'.*Conversa Nv1 HP100/100 ATK10 DEF2 .*ST\\{\"ataque\":10,\"defensa\":2,\"vida\":100\\}" "LA CONVERSIÓN: allí es ataque y defensa (sin maná ni poder)"

echo "NPC con IA (Ollama falso, sin Ollama de verdad):"
comprobar "$TMP/ia_servidor.log"        "\[IA\] Modelo .* listo" "Cardinal se conecta con la IA al arrancar"
comprobar "$TMP/ia_cliente.log"         "\[Diálogo\] Guía: Tú: Hola, ¿quién eres\? / Soy un guía falso" "el NPC con personalidad responde con la IA"
comprobar "$TMP/ia_ollama_falso.log"    "Eres un guia de pruebas muy amable" "el prompt lleva la personalidad del NPC"
comprobar "$TMP/ia_ollama_falso.log"    "Primer encargo.*aún no se la has encargado" "el prompt lleva el estado de las misiones del jugador"
comprobar "$TMP/ia_ollama_falso.log"    "\"role\":\"assistant\"" "la IA recuerda la conversación (historial corto)"
comprobar "$TMP/ia_cliente.log"         "\[Chat\] sistema : Espera" "el límite por jugador frena preguntas seguidas"
comprobar "$TMP/ia_servidor.log"        "tardó más de 3 s" "si la IA tarda demasiado, Cardinal deja de esperar"
comprobar "$TMP/ia_cliente.log"         "Tú: Cuéntame algo lento / Hola, soy el guía de pruebas" "si la IA tarda, el NPC usa su diálogo fijo"
comprobar "$TMP/ia_caida_cliente.log"   "Tú: Hola, ¿quién eres\? / Hola, soy el guía de pruebas" "si no hay IA en esa dirección, el NPC usa su diálogo fijo"
comprobar "$TMP/ia_apagada_cliente.log" "Tú: Hola, ¿quién eres\? / Hola, soy el guía de pruebas" "sin --ia, el NPC usa su diálogo fijo"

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

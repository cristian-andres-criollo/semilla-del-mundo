# La red de la Semilla (S29)

La [federación](federacion.md) conecta dos Semillas cuyos dueños se ponen de acuerdo (se pasan sus certificados y
una clave del par). La **red** es el paso siguiente: un lugar donde **cualquier** Semilla pública aparece, sin que su
dueño conozca a los demás, y donde un jugador encuentra los mundos de todas, con una **reputación** para saber en
cuáles confiar. Es como el «Seed Nexus» de la novela: la lista de todos los mundos.

**Implementación de referencia:** el Nexus en Rust (`servidor/nexus/src/red.rs`) y el juego de Godot
(`semilla/cliente/directorio.gd`, «Explorar mundos»). Prueba: `semilla/pruebas/prueba_red_semilla.sh`.

## 1. El índice

Un **índice** es un Nexus arrancado con `--indice`. No guarda personajes ajenos ni hace viajes: solo junta los
directorios públicos de las Semillas que se anuncian y los revisa cada tanto (`--red-cada=SEGUNDOS`, 300). Puede
haber varios índices (uno oficial en la nube cuando el dueño lo decida, otros de la comunidad); una Semilla puede
anunciarse en el que quiera. Guarda la red en `red.json`, en su carpeta de datos.

| Pedido (sin clave) | Qué hace |
|---|---|
| `GET /red` | La red: todas las Semillas, de la mejor reputación a la peor |
| `POST /red/anunciar` `{"url", "cert"}` | Una Semilla se anuncia con la dirección pública de su Nexus y su certificado (PEM) |
| `POST /red/reportar` `{"semilla", "motivo"}` | Un jugador reporta una Semilla (una vez por persona y Semilla cada 7 días) |

```json
{"ok": true, "formato": "semilla-red", "version": 1,
 "semillas": [{"id": "pradera", "nombre": "La Pradera", "url": "https://203.0.113.5:7800", "cert": "-----BEGIN…",
               "reputacion": 86, "en_linea": true, "desde": 1798000000,
               "mundos": [{"id": "plaza", "nombre": "La plaza", "ip": "203.0.113.5", "puerto": 7777, "jugadores": 3,
                           "destino": "plaza@pradera", "cert": "-----BEGIN CERTIFICATE-----…"}]}]}
```

## 2. Anunciarse

Una Semilla federada y pública ([federacion.md](federacion.md)) agrega a su `federacion.json` la parte `red`:

```json
"red": {"indice": "https://indice.ejemplo:7800", "cert": "indice.crt", "url_publica": "https://203.0.113.5:7800"}
```

Su Nexus se anuncia solo al arrancar y luego cada `--red-cada` segundos. **Cómo prueba que es ella**: el índice le
pide `GET /directorio?solo=propios` a la `url_publica` por TLS **con el certificado que mandó**: si responde con su
directorio, controla esa dirección y ese certificado. Desde entonces el id queda atado a ese certificado: otra Semilla
que diga ser «pradera» con otro certificado no la reemplaza («Ya hay en la red una Semilla «pradera» con otro
certificado»). La misma Semilla, con su certificado, sí puede cambiar de dirección. Como mucho 10 anuncios por minuto
de cada IP para cada dirección; hasta 1000 Semillas por índice.

## 3. Reputación

El índice revisa cada Semilla (pide su directorio con su certificado) y guarda las últimas 48 revisiones. Su
**reputación**, de 0 a 100, es:

`redondear(100 × revisiones en que respondió / revisiones × min(1, (días en la red + 1) / 7)) − 10 × personas que la reportaron en los últimos 7 días`

(entre 0 y 100). Así una Semilla nueva empieza baja (14 el primer día) y sube si se mantiene en línea; una que se
cae seguido baja; y los reportes de los jugadores pesan. `en_linea` dice si respondió en la última revisión. Una
Semilla que lleva **7 días** sin responder sale de la red.

## 4. Explorar la red desde el juego

«Explorar mundos» (`--explorar=URL` por línea de órdenes) pide primero `GET /red`; si ese Nexus no es un índice, pide
su `GET /directorio` como antes. Muestra cada mundo con su Semilla, sus jugadores y la reputación de su Semilla, y
entra confiando en el certificado de ese mundo que trae la red. Solo hace falta confiar en el certificado del índice.

## 5. Viajar sin conocerse

Dos Semillas que están en la red (las dos con `red` en su `federacion.json`) pueden mandarse jugadores **sin haber
acordado una clave**: un portal con destino `mundo@semilla` a una Semilla que no es amiga pero sí está en la red hace
un **viaje abierto**, siempre con confianza `"pasaporte"` (el visitante empieza en nivel 1 y sin inventario; viajan
sus marcas, mundos visitados, logros y bloqueos, como en la [federación](federacion.md)).

Cómo se sabe que el personaje viene de donde dice:

```
Nexus pradera                                        Nexus montana
  boleto de un solo uso (60 s) para «montana»
  ──/federacion/abierta/llegada {origen: "pradera", boleto, mundo}──▶
                                                       busca «pradera» en la red (dirección y certificado)
  ◀──/federacion/abierta/boleto {boleto, para: "montana"}──  (por TLS con ESE certificado)
  {ok, carga: {personaje}}  (y el boleto se borra) ──▶
                                                       recibe al visitante: {ok, pase, servidor}
```

Solo el Nexus que controla la dirección y el certificado que la red tiene para «pradera» conoce el boleto, así que
nadie puede mandar a alguien en nombre de otra Semilla, ni repetir un boleto, ni usarlo para otra. Volver por un
portal hace lo mismo al revés, y **volver a casa sin portal** (entrar en casa con la contraseña) pide al otro Nexus
`/federacion/abierta/devolver {origen, boleto, nombre}` con un boleto que lleva ese nombre. Si una Semilla es amiga
(está en `semillas`), se usa la federación con su clave, no esto.

| Pedido (sin clave) | Qué hace |
|---|---|
| `POST /federacion/abierta/llegada {origen, boleto, mundo}` | Llega un visitante (o vuelve uno propio) de una Semilla de la red |
| `POST /federacion/abierta/devolver {origen, boleto, nombre}` | Su Semilla pide de vuelta a uno de los suyos (entró en casa) |
| `POST /federacion/abierta/boleto {boleto, para}` | La otra Semilla comprueba un boleto de esta: `{ok, carga}` una sola vez |

Prueba: `semilla/pruebas/prueba_viaje_abierto.sh` (ida y vuelta sin claves, y tres intentos de suplantación).

## 6. Lo que todavía no hace

- Que «Publicar mi mundo» anuncie solo en la red: por ahora se configura `federacion.json` (lo hará la app cuando
  exista el índice oficial, que es una decisión de presupuesto del dueño).

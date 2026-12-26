# Nexus (versión 1)

El Nexus guarda los **personajes** y sabe qué mundos están en línea. Solo hablan con él los **servidores de
mundo**; los jugadores nunca. Implementación de referencia: `semilla/nexus/`.

## Transporte

HTTPS (TLS) con cuerpos JSON en UTF-8. Cada pedido, salvo `GET /salud`, lleva la cabecera
`X-Clave-Nexus: <clave>`, una clave compartida por los servidores de mundo de una Semilla (al menos 8 caracteres).
Sin ella o con otra, el Nexus responde `401`. Cuerpo máximo: 256 KB. Una conexión por pedido.

## Rutas

| Ruta | Pide | Responde |
|---|---|---|
| `GET /salud` | — | `{ok: true, servicio: "nexus"}` |
| `POST /entrar` | `{nombre, contrasena, pase, confiar, mundo, cuenta}` | `{ok, personaje, nuevo, recuperacion?, aviso?}` o `{ok: false, motivo}` |
| `POST /guardar` | `{personaje, mundo}` | `{ok}` (`false` si el personaje juega en otro mundo) |
| `POST /salir` | `{personaje, mundo, hacia}` | `{ok, pase}`: guarda y libera la sesión, o la pasa a `hacia` si viaja (con un **pase de viaje**). Con `hacia` = `mundo@semilla` (otra Semilla): `{ok, viaje: {ip, puerto, nombre, cert, pase}}` o `{ok: false, motivo}` ([federacion.md](federacion.md)) |
| `POST /latido` | `{id, nombre, ip, puerto, jugadores: [nombres], cert}` | `{ok, mundos: {id: {id, nombre, ip, puerto, latido, jugadores, cert}}}` (`cert`: el certificado público del mundo, PEM) |
| `GET /directorio` | — (sin clave) | El directorio público de la Semilla (y de sus amigas), si está federada y es pública ([federacion.md](federacion.md)) |
| `POST /federacion/llegada`, `POST /federacion/devolver` | — | Solo entre Semillas federadas, con su propia clave ([federacion.md](federacion.md)) |
| `POST /quitar` | `{id}` | `{ok}` |

- **Cuentas**: nombre de 3 a 16 caracteres `[A-Za-z0-9_]` (sin distinguir mayúsculas). Contraseña de 6 a 64. Se
  guarda `sal` (16 bytes aleatorios) y `hash` = SHA-256 aplicado 10 000 veces a `"sal:contraseña"`. Un personaje
  nuevo se crea con la primera contraseña. Tras 5 fallos seguidos, ese nombre se bloquea 30 s. `confiar: true`
  (el anfitrión que juega en su propio servidor) entra sin contraseña. El hash nunca sale del Nexus.
- **Recuperación y cambio de contraseña**: al crear la cuenta (o, en las de antes, al entrar) el Nexus genera un
  **código de recuperación** (`XXXX-XXXX-XXXX`, 12 caracteres de `23456789ABCDEFGHJKMNPQRSTUVWXYZ`), guarda solo su
  hash (con la misma sal) y lo devuelve **una vez** en `recuperacion`. `cuenta` (texto JSON, opcional):
  `{"recuperacion": código}` pone `contrasena` como la nueva si el código es el de la cuenta (sin importar
  guiones, espacios ni mayúsculas; el código se gasta y llega otro); `{"nueva": otra}` cambia la contraseña,
  comprobando antes la actual (`contrasena`). Un código equivocado cuenta como un intento fallido. `aviso` dice qué
  cambió.
- **Perfil**: `perfil.lema`, una frase del jugador (hasta 120 caracteres, sin caracteres de control).
- **Sesiones** (un personaje en un solo mundo): `entrar` con `mundo` falla si el personaje tiene una sesión
  vigente en otro mundo; la contraseña se comprueba antes. `guardar` y `salir` desde otro mundo no hacen nada.
  Una sesión caduca a los **20 s** sin renovarse; los mundos la renuevan en cada `latido` (cada 5 s).
- **Mundos en línea**: un mundo sin latido en **15 s** se considera apagado. Antes, si se saltó un latido (más de
  **6,5 s**), el Nexus intenta conectar a su puerto desde la IP de la que llegó el latido: si la conexión se
  **rechaza** (nadie escucha), el mundo se cayó de golpe y sale de la lista enseguida, y las sesiones que no se
  renovaron en ese tiempo y eran de ese mundo se liberan. Si no contesta a tiempo no se sabe y se espera a los 15 s.
- **Certificados**: cada mundo manda su certificado público en el `latido`; al viajar, el servidor del mundo de
  origen se lo pasa al cliente (campo `cert` de `viajar`), que lo fija para esa conexión. Así se viaja entre mundos
  de PCs distintas aunque cada uno tenga su propio certificado.
- **Pases de viaje**: al salir hacia otro mundo, el Nexus da un pase (16 bytes al azar, en hexadecimal) y guarda solo
  su huella SHA-256 en la sesión. El mundo de destino lo manda en `entrar` (`pase`) en lugar de la contraseña: vale
  **una vez**, durante **60 s** y solo para ese mundo. Un pase inválido sin contraseña se rechaza.

## Personaje

```json
{
  "formato": "semilla-personaje", "version": 1,
  "nombre": "Kirito", "nivel": 7, "experiencia": 35, "tono": 0.42,
  "inventario": { "pocion": 3 }, "equipo": { "arma": "espada_hierro" },
  "misiones": { "inicio/limpiar_pradera": { "estado": "completada", "progreso": 3 } },
  "marcas": { "valle/llave_antigua": 1 },
  "visitados": { "valle": { "primera": "2026-11-17T22:31:05", "veces": 2 } },
  "logros": { "valle/explorador": { "nombre": "Explorador del valle", "fecha": "2026-11-17T22:31:06" } },
  "bloqueados": ["Molesto"],
  "mundo": "valle", "creado": "2026-11-17 22:30:00"
}
```

Al guardar, el Nexus **sanea**: nivel ≥ 1, experiencia ≥ 0; cantidades enteras de 1 a 99; equipo solo con
objetos del inventario y ranuras `[a-z_][a-z0-9_]{0,19}` (hasta 8); marcas solo numéricas (hasta 500, claves de
hasta 72 caracteres); visitados con ids de mundo válidos (hasta 200); logros con clave `"mundo/id"` y nombre de
hasta 60 caracteres (hasta 500); `origen` y `de_viaje` (ids de Semilla, [federacion.md](federacion.md)) válidos o
nada; bloqueados con nombres válidos sin repetir (hasta 100: las personas cuyos
mensajes e invitaciones no quiere recibir, en ningún mundo). Un mundo no puede cambiar la cuenta (contraseña) al
guardar.

**Auto-mantenimiento** (recomendado): el Nexus hace copias de seguridad de los personajes (`copias/AAAAMMDD-HHMMSS/`,
solo de los archivos que están bien) y, si al leer un personaje su archivo está dañado, lo recupera de la copia más
reciente que sirva y guarda el dañado aparte (`.danado`).

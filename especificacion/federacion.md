# La federación: Semillas conectadas (versión 1)

Una **Semilla** es el conjunto de mundos que comparten un Nexus (los de un mismo dueño). La federación conecta
Semillas de **dueños distintos**: un jugador cruza un portal de una Semilla y llega a un mundo de otra, con su
personaje, como en el «Seed Nexus» de la novela. Nadie depende de un servidor central: cada par de Semillas se
conecta porque sus dueños lo acuerdan.

**Implementación de referencia:** el Nexus en Rust (`servidor/nexus/src/federacion.rs`) y el Cardinal en Rust. El
cliente de Godot entiende los viajes a otra Semilla; los servidores de Godot todavía no los hacen.

## 1. Conectar dos Semillas

Cada Nexus federado tiene `federacion.json` en su carpeta de datos:

```json
{
  "id": "pradera",
  "nombre": "La Semilla de la Pradera",
  "publico": true,
  "semillas": [
    {"id": "montana", "url": "https://203.0.113.7:7800", "cert": "montana.crt",
     "clave": "una-clave-larga-solo-para-este-par", "confianza": "pasaporte"}
  ]
}
```

- `id`: el de esta Semilla, 3 a 32 de `[a-z0-9_-]`. `publico`: si publica su directorio (por defecto sí).
- Por cada Semilla amiga: su `id`, la `url` de su Nexus, su certificado (`cert`, relativo a la carpeta; sin él se
  exige uno reconocido por una autoridad), la **clave del par** (al menos 16 caracteres; la misma en los dos lados,
  distinta para cada par) y la `confianza`.
- Los dos dueños se intercambian la dirección y el certificado (público) de su Nexus y acuerdan la clave del par por
  un canal privado. La clave del Nexus de cada Semilla (la de sus mundos) **nunca** se comparte.

## 2. Confianza

Lo que una Semilla acepta de la otra, a la llegada de un visitante y al volver uno propio:

| `confianza` | Se acepta |
|---|---|
| `"pasaporte"` (por defecto) | Solo el pasaporte: marcas (el valor más alto), mundos visitados, logros y personas bloqueadas. Un visitante empieza en **nivel 1** y sin inventario; lo ganado fuera no cambia el nivel ni el inventario de casa. |
| `"completa"` | Además: nivel, experiencia, inventario, equipo y misiones (como si fueran la misma Semilla). |

Cada mundo sigue convirtiendo el personaje a sus propias reglas ([mundo.md](mundo.md)).

## 3. Viajar

Un portal con destino **`mundo@semilla`** lleva a un mundo de otra Semilla:

```
mundo A1 ──/salir {hacia: "plaza@montana"}──▶ Nexus pradera ──/federacion/llegada──▶ Nexus montana
                                              (guarda; marca "de_viaje")          (recibe al visitante,
                                                                                   pase + mundo + cert)
mundo A1 ◀── {ok, viaje: {ip, puerto, nombre, cert, pase}} ──┘
jugador ◀── viajar {ip, puerto, nombre, pase, cert}
jugador ──── hola {nombre, pase} ──▶ mundo «plaza» ──/entrar {nombre, pase}──▶ Nexus montana
```

- **Pedidos entre Nexus**: `POST /federacion/llegada` y `POST /federacion/devolver`, con las cabeceras
  `X-Federacion-Origen: <id de la Semilla que pide>` y `X-Clave-Federacion: <clave del par>`. Sin ellas o con otras:
  `401`.
- `POST /federacion/llegada {personaje, mundo}` → `{ok, pase, servidor: {ip, puerto, nombre, cert}}` o
  `{ok: false, motivo}`. El personaje viaja sin su cuenta (la contraseña nunca sale de su Semilla). La Semilla de
  destino:
  - si es **uno de los suyos que vuelve** de esa Semilla (`de_viaje` = la que pide), mezcla lo que trae según la
    confianza y quita `de_viaje`;
  - si es un **visitante** (nuevo, o que ya estuvo y tiene `origen` = la que pide), lo guarda con `origen`;
  - si el nombre ya es de un personaje propio o de un visitante de otra Semilla, lo rechaza (nadie se hace pasar por
    otro);
  - si el mundo no está en línea o ese nombre ya está jugando allí, lo rechaza.
- El jugador entra con el **pase de viaje** ([nexus.md](nexus.md)): un visitante no tiene contraseña en esa Semilla
  y no puede entrar con una (`entrar` lo rechaza).
- El **certificado del mundo de destino** (`cert`, PEM) lo publica cada mundo en su latido; el cliente confía en él
  para ese viaje (le llega por conexiones ya verificadas: su mundo y los dos Nexus).
- Un visitante solo puede salir de la Semilla que visita hacia su Semilla de origen.

## 4. Volver a casa sin portal

Si el jugador entra en su Semilla con la contraseña y su personaje tiene `de_viaje`, su Nexus pide a la otra
`POST /federacion/devolver {nombre}` → `{ok, personaje}`, mezcla lo ganado según la confianza y quita `de_viaje`.
Si el personaje está jugando allí en ese momento (`{ok: false, jugando: true}`), no puede entrar en casa a la vez.
Si la otra Semilla no responde, entra con lo que tenía en casa. Esto solo se hace con la contraseña correcta: así
nadie averigua dónde está otro.

## 5. El directorio público

`GET /directorio` (sin clave), si la Semilla está federada y es pública. Trae sus mundos en línea **con el
certificado de cada uno** y los directorios de sus Semillas amigas que también son públicas (el Nexus los pide por el
canal ya verificado entre Nexus, como mucho cada 30 s). Así un jugador solo necesita confiar en un Nexus para
encontrar y verificar los mundos de todas sus amigas. `GET /directorio?solo=propios` da solo los suyos.

```json
{"ok": true, "formato": "semilla-directorio", "version": 1, "id": "pradera", "nombre": "La Semilla de la Pradera",
 "mundos": [{"id": "plaza", "nombre": "La plaza", "ip": "203.0.113.5", "puerto": 7777, "jugadores": 3,
             "destino": "plaza@pradera", "cert": "-----BEGIN CERTIFICATE-----..."}],
 "semillas": [{"id": "montana", "nombre": "La Montaña", "mundos": [ ... ]}]}
```

Para aparecer junto a **todas** las Semillas (también las de dueños que no se conocen), una Semilla se anuncia en
un índice: la [red de la Semilla](red.md). Dos Semillas de la red pueden incluso **mandarse jugadores sin acordar
una clave** (viajes abiertos, con confianza «pasaporte»): ver [red.md](red.md#5-viajar-sin-conocerse).

`destino` es lo que se escribe en un portal para llegar a ese mundo desde otra Semilla. El juego lo muestra en
«Explorar mundos» (`semilla/cliente/directorio.gd`): el jugador elige un mundo y entra confiando en su certificado.

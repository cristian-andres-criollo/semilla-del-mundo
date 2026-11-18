# Servidores de la Semilla sin Godot

Aquí están los servidores de la Semilla escritos en **Rust**, sin Godot ni ningún otro motor. Siguen la
[especificación](../especificacion/) al pie de la letra: cualquier mundo, cliente o herramienta que la cumpla
puede hablar con ellos.

| Programa | Qué hace | Estado |
|---|---|---|
| [`nexus/`](nexus/) → `semilla-nexus` | Guarda los personajes (cuentas, sesiones, pasaporte) y sabe qué mundos están en línea. [`nexus.md`](../especificacion/nexus.md) | ✅ Listo: los mundos de Godot ya lo usan |
| `cardinal/` | El servidor de un mundo. [`mundo.md`](../especificacion/mundo.md), [`protocolo.md`](../especificacion/protocolo.md) | Pendiente |

## El Nexus

Es un reemplazo directo del servicio de Godot (`--nexus-servicio`). Usa las mismas opciones, la misma carpeta
de datos (con los mismos archivos) y las mismas respuestas, así que:

- los mundos se conectan a él igual que antes, sin cambiar nada;
- una carpeta del Nexus creada por Godot sirve tal cual (y al revés);
- las contraseñas guardadas por Godot siguen funcionando (el mismo hash con sal).

### Compilar y arrancar

Hace falta [Rust](https://rustup.rs) (1.85 o más nuevo).

```
cd servidor
cargo build --release
./target/release/semilla-nexus --nexus-clave=UNA-CLAVE-LARGA --nexus=datos-nexus
```

Al arrancar por primera vez crea su certificado en `datos-nexus/tls/nexus.crt` (con su llave `nexus.key`, que
nunca se comparte). Los mundos se conectan así:

```
godot --headless --path semilla -- --server --mundo=... \
      --nexus=https://IP:7800 --nexus-cert=nexus.crt --nexus-clave=UNA-CLAVE-LARGA
```

`semilla-nexus --ayuda` muestra todas las opciones.

### Por qué es mejor que el de Godot

- **No necesita Godot**: un programa de unos 2 MB que funciona en cualquier servidor.
- **Atiende varios pedidos a la vez** (uno por hilo, hasta 256), con 10 s como máximo cada uno.
- **Escribe los archivos de forma segura**: primero en uno temporal y luego lo renombra, así un apagón nunca
  deja un personaje a medio escribir.
- Compara la clave del Nexus en tiempo constante y guarda la llave del certificado solo legible por su dueño.

### Pruebas

```
cd servidor && cargo test                      # pruebas propias (cuentas, sesiones, saneado, hash)
cd semilla && NEXUS_RUST=../servidor/target/release/semilla-nexus bash pruebas/prueba_red.sh
```

La segunda arranca mundos de Godot reales conectados al Nexus de Rust y comprueba cuentas, contraseñas, viajes
entre mundos, la clave y el certificado. Las dos se ejecutan en GitHub en cada cambio.

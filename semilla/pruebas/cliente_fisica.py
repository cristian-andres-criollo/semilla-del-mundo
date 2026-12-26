#!/usr/bin/env python3
"""Juega la física general (S21, especificacion/fisica.md) con el cliente mínimo de Python (sin Godot).
Mundo: pruebas/arena_fisica.seed.

    python3 -I pruebas/cliente_fisica.py --puerto=7996 --cert=mundo.crt

Comprueba que:
- la pelota cae desde 5 m, rebota («¡Bote!») y queda en el suelo (sus posiciones llegan en `estado`);
- la torreta (sensor) ve al jugador («Te vi») y le lanza un proyectil que lo golpea («¡Te dieron!»,
  le baja la vida) y desaparece;
- el jugador se sube al carro (E), lo maneja hacia +x (el carro y él avanzan) y se baja (E);
- al alejarse, el sensor de la torreta dice «Te fuiste».
"""

import argparse
import os
import socket
import ssl
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from cliente_protocolo import WebSocket  # noqa: E402


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--host", default="127.0.0.1")
    p.add_argument("--puerto", type=int, default=7777)
    p.add_argument("--cert", default="")
    p.add_argument("--nombre", default="Fisica")
    p.add_argument("--contrasena", default="clave123")
    a = p.parse_args()
    bien = True

    def comprobar(condicion, texto):
        nonlocal bien
        print(("[Python] OK    " if condicion else "[Python] FALLO ") + texto, flush=True)
        bien = bien and condicion

    ws = WebSocket(a.host, a.puerto, a.cert)
    yo = ws.recibir().get("id")
    ws.enviar({"t": "hola", "protocolo": 1, "nombre": a.nombre, "contrasena": a.contrasena})
    tipos = {}        # id -> tipo de entidad
    pos = {}          # id -> [x, y, z] (lo último que llegó)
    ys_pelota = []
    xs_carro = []
    avisos = []
    vidas = []
    balas_vistas, balas_idas = set(), set()
    inicio = time.time()
    ws.s.settimeout(0.05)
    subio = bajo = False
    ultima_entrada = 0.0
    while time.time() - inicio < 11:
        try:
            m = ws.recibir()
        except (socket.timeout, ssl.SSLError, TimeoutError):
            m = {}
        if m is None:
            break
        t = m.get("t")
        ahora = time.time() - inicio
        if t == "ping":
            ws.enviar({"t": "pong"})
        elif t == "aparecer":
            if m.get("clase") == "entidad":
                tipos[m["id"]] = m.get("tipo")
                if m.get("tipo") == "bala":
                    balas_vistas.add(m["id"])
            pos[m["id"]] = m.get("pos")
        elif t == "desaparecer" and m.get("id") in balas_vistas:
            balas_idas.add(m["id"])
        elif t == "estado":
            for f in m.get("e", []):
                pos[f[0]] = f[1:4]
                if tipos.get(f[0]) == "pelota":
                    ys_pelota.append(f[2])
                if tipos.get(f[0]) == "carro":
                    xs_carro.append(f[1])
        elif t == "cambio" and m.get("id") == yo and "vida" in m:
            vidas.append(m["vida"])
        elif t == "aviso":
            avisos.append(m.get("texto", ""))
        carro = next((k for k, v in tipos.items() if v == "carro"), None)
        if carro and not subio and ahora > 3.5:
            ws.enviar({"t": "usar_entidad", "id": carro})
            subio = True
        if subio and not bajo and 4.0 < ahora < 6.0 and ahora - ultima_entrada > 0.1:
            ws.enviar({"t": "entrada", "dir": [1, 0], "salto": False})
            ultima_entrada = ahora
        if subio and not bajo and ahora > 6.2:
            ws.enviar({"t": "entrada", "dir": [0, 0], "salto": False})
            ws.enviar({"t": "usar_entidad", "id": carro})
            bajo = True
    ws.cerrar() if hasattr(ws, "cerrar") else None

    comprobar(len(ys_pelota) > 5 and max(ys_pelota) > 2.0 and abs(ys_pelota[-1]) < 0.05,
              "la pelota cae desde arriba y queda en el suelo (y final %s)" % (round(ys_pelota[-1], 3) if ys_pelota else None))
    comprobar(any(x == "¡Bote!" for x in avisos), "la pelota rebota con fuerza (código «chocar»)")
    comprobar(any(x.startswith("Te vi, " + a.nombre) for x in avisos), "el sensor de la torreta ve al jugador («entrar»)")
    comprobar(any(x.startswith("¡Te dieron! Fuerza 14") for x in avisos), "el proyectil lanzado lo golpea («chocar» con jugador)")
    comprobar(bool(vidas), "y le baja la vida (%s)" % vidas[:3])
    comprobar(bool(balas_vistas) and balas_vistas == balas_idas, "el proyectil desaparece al chocar")
    comprobar("Subiste al carro" in avisos and "Bajaste del carro" in avisos, "se sube al carro y se baja («subir» y «bajar»)")
    comprobar(len(xs_carro) > 3 and xs_carro[-1] - min(xs_carro) > 8, "el carro avanza manejado (%s m)" % (round(xs_carro[-1] - min(xs_carro), 1) if xs_carro else 0))
    comprobar(yo in pos and pos[yo][0] > 8, "y el jugador va con él (x = %s)" % (round(pos[yo][0], 1) if yo in pos else None))
    comprobar("Te fuiste" in avisos, "al alejarse, el sensor dice «salir»")
    print("[Python] avisos: %s" % avisos, flush=True)
    sys.exit(0 if bien else 1)


if __name__ == "__main__":
    main()

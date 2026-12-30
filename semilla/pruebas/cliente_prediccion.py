#!/usr/bin/env python3
"""Revisa la predicción en el cliente (S23, especificacion/prediccion.md) del lado del servidor, con el
cliente mínimo de Python. Mundo: pruebas/arena_prediccion.seed.

    python3 -I pruebas/cliente_prediccion.py --puerto=8001 --cert=mundo.crt

Manda entradas numeradas hacia +x y revisa que llegan mensajes «yo» solo para él, con el número de la
última entrada aplicada (que sube hasta la última enviada), su posición avanzando y su velocidad.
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
    p.add_argument("--nombre", default="Veloz")
    p.add_argument("--contrasena", default="clave123")
    a = p.parse_args()
    bien = True

    def comprobar(condicion, texto):
        nonlocal bien
        print(("[Python] OK    " if condicion else "[Python] FALLO ") + texto, flush=True)
        bien = bien and condicion

    ws = WebSocket(a.host, a.puerto, a.cert)
    ws.recibir()
    ws.enviar({"t": "hola", "protocolo": 1, "nombre": a.nombre, "contrasena": a.contrasena})
    yos = []
    n = 0
    inicio = time.time()
    ws.s.settimeout(0.02)
    ultima = 0.0
    while time.time() - inicio < 5:
        try:
            m = ws.recibir()
        except (socket.timeout, ssl.SSLError, TimeoutError):
            m = {}
        if m is None:
            break
        if m.get("t") == "ping":
            ws.enviar({"t": "pong"})
        elif m.get("t") == "yo":
            yos.append(m)
        ahora = time.time() - inicio
        if 1.0 < ahora < 3.5 and ahora - ultima > 1 / 30:
            ultima = ahora
            n += 1
            ws.enviar({"t": "entrada", "dir": [1, 0], "salto": False, "n": n})
        elif ahora >= 3.5 and ultima < 3.5:
            ultima = 4.0
            n += 1
            ws.enviar({"t": "entrada", "dir": [0, 0], "salto": False, "n": n})
    comprobar(len(yos) > 60, "llegan mensajes «yo» unas 30 veces por segundo (%d en 5 s)" % len(yos))
    ns = [y["n"] for y in yos]
    comprobar(ns == sorted(ns) and ns and ns[-1] == n, "con el número de la última entrada aplicada (último %s de %d)" % (ns[-1] if ns else None, n))
    mov = [y for y in yos if 1 < y["n"] < n - 1]
    comprobar(len(mov) > 5 and mov[-1]["pos"][0] - mov[0]["pos"][0] > 3, "la posición avanza con las entradas")
    comprobar(any(y["vel"][0] > 2 for y in mov), "y la velocidad es la del movimiento")
    comprobar(abs(yos[-1]["vel"][0]) < 0.5 if yos else False, "al soltar, se para")
    sys.exit(0 if bien else 1)


if __name__ == "__main__":
    main()

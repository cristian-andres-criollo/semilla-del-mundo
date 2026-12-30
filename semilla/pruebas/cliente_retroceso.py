#!/usr/bin/env python3
"""Revisa la compensación del retraso al atacar (especificacion/prediccion.md) con el cliente mínimo de Python.
Mundo: pruebas/arena_retroceso.seed: dos dianas pasan a 16 m/s frente al jugador. Cuando cada una está cerca, el
cliente espera 0,25 s (como si la red tardara) y ataca: a la A diciendo cuándo la vio (`visto`: el tic de ese
estado), a la B sin decirlo. Para entonces las dos ya pasaron: solo la A debe recibir el golpe.

    python3 -I pruebas/cliente_retroceso.py --puerto=8500 --cert=mundo.crt
"""

import argparse
import math
import os
import socket
import ssl
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from cliente_protocolo import WebSocket  # noqa: E402

RETRASO = 0.25


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--host", default="127.0.0.1")
    p.add_argument("--puerto", type=int, default=7777)
    p.add_argument("--cert", default="")
    p.add_argument("--nombre", default="Tiradora")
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
    tipos, pos, avisos, cerca, atacado = {}, {}, [], {}, set()
    inicio = time.time()
    ws.s.settimeout(0.01)
    while time.time() - inicio < 9:
        try:
            m = ws.recibir()
        except (socket.timeout, ssl.SSLError, TimeoutError):
            m = {}
        if m is None:
            break
        t = m.get("t")
        if t == "ping":
            ws.enviar({"t": "pong"})
        elif t == "aviso":
            avisos.append(m.get("texto", ""))
        elif t == "aparecer":
            tipos[m["id"]] = m.get("tipo", m.get("clase"))
            pos[m["id"]] = m.get("pos")
        elif t == "estado":
            for f in m.get("e", []):
                pos[f[0]] = f[1:4]
                tipo = tipos.get(f[0])
                if tipo in ("diana_a", "diana_b") and yo in pos and tipo not in cerca:
                    d = math.dist([f[1], f[3]], [pos[yo][0], pos[yo][2]])
                    if d < 1.2:
                        cerca[tipo] = (time.time(), m.get("tic"))
        for tipo, (cuando, tic) in list(cerca.items()):
            if tipo not in atacado and time.time() - cuando >= RETRASO:
                atacado.add(tipo)
                ws.enviar({"t": "atacar", "visto": tic} if tipo == "diana_a" else {"t": "atacar"})
    ws.cerrar()
    comprobar("diana_a" in atacado and "diana_b" in atacado, "las dos dianas pasan cerca y se las ataca 0,25 s después: %s" % sorted(atacado))
    comprobar("Le diste a la diana A" in avisos, "diciendo cuándo la vio (visto), el servidor mira dónde estaba: le da a la A")
    comprobar("Le diste a la diana B" not in avisos, "sin decirlo, juzga con dónde está ahora: la B ya pasó y no le da")
    sys.exit(0 if bien else 1)


if __name__ == "__main__":
    main()

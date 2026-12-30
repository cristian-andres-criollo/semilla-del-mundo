#!/usr/bin/env python3
"""Juega un mundo de cubos (S22, especificacion/voxeles.md) con el cliente mínimo de Python (sin Godot).
Mundo: pruebas/arena_voxeles.seed (32³ cubos, suelo plano de 8: 2 de tierra y piedra dura debajo; el
cubo (16, 7, 16) es el de tierra bajo los pies de quien aparece).

    python3 -I pruebas/cliente_voxeles.py --puerto=7998 --cert=mundo.crt

Comprueba que el jugador se para sobre los cubos (no cae), que puede romper tierra y poner tierra cerca,
y que el servidor rechaza romper piedra dura, poner donde está él, poner lejos y un material no colocable.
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
    p.add_argument("--nombre", default="Minero")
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
    ys, avisos, cambios = [], [], []
    inicio = time.time()
    ws.s.settimeout(0.05)
    enviado = False
    while time.time() - inicio < 7:
        try:
            m = ws.recibir()
        except (socket.timeout, ssl.SSLError, TimeoutError):
            m = {}
        if m is None:
            break
        t = m.get("t")
        if t == "ping":
            ws.enviar({"t": "pong"})
        elif t == "estado":
            for f in m.get("e", []):
                if f[0] == yo:
                    ys.append(f[2])
        elif t == "aparecer" and m.get("id") == yo:
            ys.append(m["pos"][1])
        elif t == "voxel":
            cambios.append((tuple(int(x) for x in m["pos"]), int(m["m"])))
        elif t == "aviso":
            avisos.append(m.get("texto", ""))
        if not enviado and time.time() - inicio > 2.5:
            enviado = True
            for pedido in [
                {"pos": [18, 7, 16], "m": 0},   # romper tierra cerca: sí
                {"pos": [18, 5, 16], "m": 0},   # romper piedra dura: no
                {"pos": [18, 8, 16], "m": 1},   # poner tierra cerca: sí
                {"pos": [16, 8, 16], "m": 1},   # poner donde está él: no
                {"pos": [30, 8, 30], "m": 1},   # lejos: no
                {"pos": [17, 8, 17], "m": 2},   # piedra no es colocable: no
            ]:
                ws.enviar({"t": "voxel", **pedido})
                time.sleep(0.05)
    comprobar(len(ys) > 3 and abs(ys[-1]) < 0.05, "se para sobre los cubos (y final %s)" % (round(ys[-1], 3) if ys else None))
    comprobar(((13, 8, 13), 1) in cambios, "el código del evento pone un cubo al entrar (poner_voxel)")
    comprobar(((18, 7, 16), 0) in cambios, "rompe un cubo de tierra cerca")
    comprobar(any(x == "Tierra en -0.5" for x in avisos), "el evento «romper_voxel» (filtro de material) sabe dónde")
    comprobar(((18, 8, 16), 1) in cambios, "pone un cubo de tierra cerca")
    comprobar(any(x == "Pusiste un cubo de 1" for x in avisos), "y el evento «poner_voxel»")
    rechazados = [c for c in cambios if c[0] in [(18, 5, 16), (16, 8, 16), (30, 8, 30), (17, 8, 17)]]
    comprobar(not rechazados, "el servidor rechaza la piedra dura, ponerlo donde está él, lejos y un material no colocable")
    print("[Python] cambios: %s avisos: %s" % (cambios, avisos), flush=True)
    sys.exit(0 if bien else 1)


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
"""Un dispositivo externo de mentira para el puente de sentidos (S30, especificacion/sentidos.md): se presenta al
juego por UDP en 127.0.0.1, mueve al jugador hacia +x (dirección «en el mundo»), pide atacar y revisa los estímulos
que le llegan (posición, golpes de la lava, vida, mensajes).

    python3 -I pruebas/dispositivo_falso.py --puerto=47810
"""

import argparse
import json
import socket
import sys
import time


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--puerto", type=int, default=47800)
    p.add_argument("--segundos", type=float, default=9.0)
    a = p.parse_args()
    bien = True

    def comprobar(condicion, texto):
        nonlocal bien
        print(("[Dispositivo] OK    " if condicion else "[Dispositivo] FALLO ") + texto, flush=True)
        bien = bien and condicion

    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind(("127.0.0.1", 0))
    s.settimeout(0.05)
    juego = ("127.0.0.1", a.puerto)

    def enviar(m):
        s.sendto(json.dumps(m).encode(), juego)

    llegados = []
    hola = None
    inicio = time.time()
    ultimo_hola = -10.0
    ultimo_mover = 0.0
    atacado = False
    while time.time() - inicio < a.segundos:
        t = time.time() - inicio
        if hola is None and t - ultimo_hola > 0.5:
            ultimo_hola = t
            enviar({"t": "hola", "dispositivo": "falso", "quiere": ["golpe", "vida", "nivel", "mensaje", "anuncio", "posicion", "inventado"]})
        if hola is not None and t - ultimo_mover > 0.1:
            ultimo_mover = t
            xs_ahora = [m["pos"][0] for m in llegados if m.get("t") == "posicion"]
            if t < hola + 4.0 and (not xs_ahora or xs_ahora[-1] < 5.5):
                enviar({"t": "mover", "x": 1, "y": 0, "mundo": True})   # hasta pararse sobre la lava
            else:
                enviar({"t": "mover", "x": 0, "y": 0})
            if not atacado and t > hola + 0.5:
                atacado = True
                enviar({"t": "accion", "nombre": "atacar"})
                enviar({"t": "accion", "nombre": "borrar_todo"})   # no existe: se ignora
        try:
            datos, _ = s.recvfrom(65536)
        except (socket.timeout, TimeoutError):
            continue
        m = json.loads(datos.decode())
        if m.get("t") == "hola" and hola is None:
            hola = t
            comprobar(m.get("version") == 1 and "inventado" not in m.get("estimulos", []) and "atacar" in m.get("acciones", []),
                      "el juego responde al saludo con los estímulos y acciones que tiene: %s" % m)
        llegados.append(m)
    enviar({"t": "adios"})
    comprobar(hola is not None, "el dispositivo se conecta al puente")
    xs = [m["pos"][0] for m in llegados if m.get("t") == "posicion"]
    comprobar(len(xs) > 10 and 4.5 < max(xs) < 8.5, "mueve al jugador por el puente hasta la lava (x llega a %.1f)" % (max(xs) if xs else -1))
    comprobar(bool(llegados) and llegados[1].get("t") in ("vida", "nivel", "posicion"), "al conectarse recibe cómo está (vida, nivel, posición)")
    golpes = [m for m in llegados if m.get("t") == "golpe"]
    comprobar(len(golpes) > 0 and golpes[0].get("cantidad", 0) > 0 and golpes[0].get("vida_max", 0) > 0,
              "siente los golpes de la lava: %s" % (golpes[:1],))
    comprobar(any(m.get("t") == "vida" for m in llegados), "y cómo cambia su vida")
    comprobar(any(m.get("t") == "mensaje" for m in llegados), "y los mensajes del juego")
    sys.exit(0 if bien else 1)


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
"""Revisa la conversión de personajes entre mundos (S28) con el cliente mínimo de Python.
Mundos: pruebas/conversion_origen.seed y pruebas/conversion_destino.seed, con el mismo Nexus.

    python3 -I pruebas/cliente_conversion.py --origen=8300 --destino=8301 --cert=mundo.crt

En el origen el personaje sube de nivel y recibe la espada solar. En el destino (nivel hasta 3, la espada solar
cuenta como una espada de madera, apariencia del mundo) revisa los avisos al llegar, sus estadísticas, que la
espada solar se equipa y da lo de una espada de madera, y que su nivel universal y su inventario no cambiaron.
"""

import argparse
import os
import socket
import ssl
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from cliente_protocolo import WebSocket  # noqa: E402


def jugar(a, puerto, segundos, al_entrar=None):
    ws = WebSocket(a.host, puerto, a.cert)
    yo = ws.recibir().get("id")
    ws.enviar({"t": "hola", "protocolo": 1, "nombre": a.nombre, "contrasena": a.contrasena})
    avisos, mio = [], {}
    inicio = time.time()
    ws.s.settimeout(0.05)
    hecho = False
    while time.time() - inicio < segundos:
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
        elif t in ("aparecer", "cambio") and m.get("id") == yo:
            mio.update({k: v for k, v in m.items() if k not in ("t", "id")})
        if al_entrar and not hecho and mio and time.time() - inicio > 1.5:
            hecho = True
            al_entrar(ws)
    ws.cerrar()
    return avisos, mio


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--host", default="127.0.0.1")
    p.add_argument("--origen", type=int, required=True)
    p.add_argument("--destino", type=int, required=True)
    p.add_argument("--cert", default="")
    p.add_argument("--nombre", default="Viajera")
    p.add_argument("--contrasena", default="clave123")
    a = p.parse_args()
    bien = True

    def comprobar(condicion, texto):
        nonlocal bien
        print(("[Python] OK    " if condicion else "[Python] FALLO ") + texto, flush=True)
        bien = bien and condicion

    _, origen = jugar(a, a.origen, 4)
    nivel = int(origen.get("nivel", 0))
    comprobar(nivel > 3 and origen.get("inventario", {}).get("espada_solar") == 1,
              "en el origen sube a nivel %d y recibe la espada solar" % nivel)
    time.sleep(1.5)
    avisos, destino = jugar(a, a.destino, 4, lambda ws: ws.enviar({"t": "usar", "objeto": "espada_solar"}))
    comprobar("En este mundo tu nivel %d cuenta como nivel 3." % nivel in avisos, "al llegar le dice con qué nivel cuenta")
    comprobar("Aquí tus objetos de otros mundos funcionan así: espada_solar → Espada de madera." in avisos,
              "y cómo funcionan aquí sus objetos de otros mundos")
    comprobar("Este mundo usa su propia apariencia: tu avatar no se muestra aquí." in avisos, "y que aquí no se usa su avatar")
    stats = destino.get("stats", {})
    comprobar(destino.get("vida_max") == 120, "sus estadísticas son las de nivel 3 (vida máxima %s)" % destino.get("vida_max"))
    comprobar(destino.get("equipo", {}).get("arma") == "espada_solar" and stats.get("ataque") == 17,
              "la espada solar se equipa y da lo de una espada de madera (ataque %s)" % stats.get("ataque"))
    comprobar(int(destino.get("nivel", 0)) == nivel and destino.get("inventario", {}).get("espada_solar") == 1,
              "su nivel universal y su inventario no cambiaron")
    sys.exit(0 if bien else 1)


if __name__ == "__main__":
    main()

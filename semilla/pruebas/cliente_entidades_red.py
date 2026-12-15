#!/usr/bin/env python3
"""Revisa la red general de las entidades (S17, especificacion/entidades.md) mirando los mensajes
tal como llegan, con el cliente mínimo de Python (sin Godot). Mundo: pruebas/arena_red_entidades.seed.

    python3 -I pruebas/cliente_entidades_red.py --puerto=7950 --cert=mundo.crt

Comprueba que:
- una entidad con componentes propios llega con solo lo que difiere de su tipo (`comps`);
- una entidad igual a su tipo llega sin `comps`, y ninguna con el viejo campo `vida`;
- el cambio de un evento (`cambiar_entidad`) llega como `cambio` con solo los campos que cambiaron;
- al golpear, la vida va en `comps.vida.actual`;
- interés por zonas: el faro (componente red, distancia 0) se ve desde lejos, el poste con una
  distancia propia de 2 m no se ve, y el poste lejano aparece al acercarse y desaparece al alejarse.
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
    p.add_argument("--nombre", default="Pythonia")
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
    apariciones, cambios, desapariciones = [], [], []
    vivos = {}       # id -> mensaje aparecer (las que conoce ahora)
    xs = []          # posiciones x propias
    inicio = time.time()
    ws.s.settimeout(0.3)
    fase = ""
    while time.time() - inicio < 16:
        try:
            m = ws.recibir()
        except (socket.timeout, ssl.SSLError, TimeoutError):
            m = {}
        if m is None:
            break
        t = m.get("t")
        if t == "aparecer":
            apariciones.append((time.time() - inicio, m))
            vivos[m["id"]] = m
        elif t == "desaparecer":
            desapariciones.append((time.time() - inicio, vivos.pop(m["id"], {"id": m["id"]})))
        elif t == "cambio":
            cambios.append(m)
        elif t == "estado":
            for fila in m["e"]:
                if fila[0] == yo:
                    xs.append(fila[1])
        elif t == "ping":
            ws.enviar({"t": "pong"})
        s = time.time() - inicio
        if yo in vivos:
            if s < 7:
                if fase != "golpear":
                    fase = "golpear"
                if int(s * 2) % 2 == 0:
                    ws.enviar({"t": "atacar"})
            elif s < 10.5:
                if fase != "ir":
                    fase = "ir"
                    ws.enviar({"t": "entrada", "dir": [1, 0], "salto": False})
            elif fase != "volver":
                fase = "volver"
                ws.enviar({"t": "entrada", "dir": [-1, 0], "salto": False})
    ws.enviar({"t": "entrada", "dir": [0, 0], "salto": False})
    ws.cerrar()

    entidades = [m for _, m in apariciones if m.get("clase") == "entidad"]
    por_id = {}
    for m in entidades:
        por_id.setdefault(m["id"], m)

    def de_tipo(tipo):
        return [m for m in entidades if m.get("tipo") == tipo]

    senal = de_tipo("senal")
    comprobar(bool(senal) and senal[0].get("comps") == {"etiqueta": {"texto": "Propio"}, "modelo": {"color": "#00ff00"}},
              "la señal llega con solo sus componentes propios: %s" % (senal[0].get("comps") if senal else "no llegó"))
    postes_cerca = [m for m in de_tipo("poste") if abs(m["pos"][0] - 2) < 0.01]
    comprobar(bool(postes_cerca) and "comps" not in postes_cerca[0], "un poste igual a su tipo llega sin 'comps'")
    comprobar(all("vida" not in m for m in entidades), "ninguna entidad trae el viejo campo 'vida'")
    id_senal = senal[0]["id"] if senal else -1
    de_senal = [c for c in cambios if c.get("id") == id_senal]
    comprobar(any(c.get("comps") == {"etiqueta": {"texto": "Cambiado"}, "modelo": {"color": "#ff0000"}} and set(c) == {"t", "id", "comps"}
                  for c in de_senal),
              "el evento cambia la señal y llega solo lo que cambió: %s" % [c.get("comps") for c in de_senal])
    dianas = de_tipo("diana")
    id_diana = dianas[0]["id"] if dianas else -1
    golpes = [c["comps"]["vida"]["actual"] for c in cambios if c.get("id") == id_diana and "actual" in c.get("comps", {}).get("vida", {})]
    comprobar(bool(golpes) and min(golpes) < 1000 and all(set(c["comps"]) == {"vida"} for c in cambios if c.get("id") == id_diana),
              "al golpear la diana llega solo comps.vida.actual (%s)" % golpes[-3:])
    faros = de_tipo("faro")
    comprobar(bool(faros) and faros[0]["pos"][0] < -150, "el faro (red, distancia 0) se ve aunque está a 200 m")
    comprobar(not any(abs(m["pos"][2] - 8) < 0.01 for m in de_tipo("poste")), "el poste con distancia propia de 2 m (a 8 m) no se ve")
    lejos = [(s, m) for s, m in apariciones if m.get("tipo") == "poste" and abs(m["pos"][0] - 45) < 0.01]
    comprobar(bool(lejos) and lejos[0][0] > 7, "el poste lejano (a 45 m) aparece al acercarse (a los %.1f s)" % (lejos[0][0] if lejos else -1))
    se_fue = [s for s, m in desapariciones if m.get("tipo") == "poste" and abs(m.get("pos", [0])[0] - 45) < 0.01]
    comprobar(bool(se_fue), "y desaparece al alejarse (x final %.1f)" % (xs[-1] if xs else 0))
    sys.exit(0 if bien else 1)


if __name__ == "__main__":
    main()

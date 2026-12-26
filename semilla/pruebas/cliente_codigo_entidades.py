#!/usr/bin/env python3
"""Revisa el código por entidad (S18, especificacion/codigo.md) mirando los mensajes tal como
llegan, con el cliente mínimo de Python (sin Godot). Mundo: pruebas/arena_codigo_entidades.seed.

    python3 -I pruebas/cliente_codigo_entidades.py --puerto=7960 --cert=mundo.crt

El jugador aparece sobre la placa (código «tocar»), usa el botón (código «usar»), golpea la diana
(código «danio»), pulsa las teclas de acción 2 y 1 (código «tecla») y espera a la luz (código
«cada»). Comprueba que cada código cambia, crea o borra lo que debe, que la memoria de la entidad
se guarda, que un evento con código cambia una entidad con nombre y que el código no puede crear
más de 100 entidades a la vez.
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
    apariciones, cambios, desapariciones, avisos = [], [], [], []
    vivos = {}
    hecho = set()
    inicio = time.time()
    ws.s.settimeout(0.2)
    while time.time() - inicio < 11:
        try:
            m = ws.recibir()
        except (socket.timeout, ssl.SSLError, TimeoutError):
            m = {}
        if m is None:
            break
        t = m.get("t")
        s = time.time() - inicio
        if t == "aparecer":
            apariciones.append((s, m))
            vivos[m["id"]] = m
        elif t == "desaparecer":
            desapariciones.append((s, vivos.pop(m["id"], {"id": m["id"]})))
        elif t == "cambio":
            cambios.append((s, m))
        elif t == "aviso":
            avisos.append(m.get("texto", ""))
        elif t == "ping":
            ws.enviar({"t": "pong"})
        if yo not in vivos:
            continue
        botones = [i for i, x in vivos.items() if x.get("tipo") == "boton"]
        if s > 1.5 and "usar" not in hecho and botones:
            hecho.add("usar")
            ws.enviar({"t": "usar_entidad", "id": botones[0]})
        if 2 < s < 5 and int(s * 2) % 2 == 0:
            ws.enviar({"t": "atacar"})
        if s > 5.5 and "tecla2" not in hecho:
            hecho.add("tecla2")
            ws.enviar({"t": "tecla", "tecla": 2})
        if s > 6.5 and "tecla1" not in hecho:
            hecho.add("tecla1")
            ws.enviar({"t": "tecla", "tecla": 1})
    ws.cerrar()

    def de_tipo(tipo):
        return [m for _, m in apariciones if m.get("tipo") == tipo]

    def id_de(tipo):
        lista = de_tipo(tipo)
        return lista[0]["id"] if lista else -1

    def cambios_de(tipo):
        i = id_de(tipo)
        return [m.get("comps", {}) for _, m in cambios if m.get("id") == i]

    def textos(tipo):
        return [c.get("etiqueta", {}).get("texto") for c in cambios_de(tipo) if "texto" in c.get("etiqueta", {})]

    # usar
    comprobar(textos("boton")[:1] == ["Usado 1 veces por %s" % a.nombre],
              "«usar»: el botón cambia su letrero con su memoria y el jugador: %s" % textos("boton"))
    comprobar("Botón usado" in avisos, "«usar»: y avisa al jugador")
    # tocar (puede llegar ya cambiada si el toque fue antes de conocerla)
    placa = de_tipo("placa")
    verde = (bool(placa) and placa[0].get("comps", {}).get("modelo", {}).get("color") == "#00ff00") or \
        any(c.get("modelo", {}).get("color") == "#00ff00" for c in cambios_de("placa"))
    comprobar(verde, "«tocar»: la placa se pone verde al pisarla")
    monedas = de_tipo("moneda")
    comprobar(bool(monedas) and abs(monedas[0]["pos"][2] - 3) < 0.01 and abs(monedas[0]["pos"][1] - 0.5) < 0.01,
              "«tocar»: y crea una moneda 3 m más allá: %s" % (monedas[0]["pos"] if monedas else "no llegó"))
    # danio
    vidas = [t for t in textos("diana") if t and t.startswith("Vida ")]
    comprobar(bool(vidas) and all(int(t[5:]) < 1000 for t in vidas),
              "«danio»: la diana muestra la vida que le queda al golpearla: %s" % vidas[-3:])
    # tecla
    comprobar(textos("caja_tecla")[:1] == ["Esa no: 2"], "«tecla»: la tecla 2 no la borra: %s" % textos("caja_tecla"))
    borrada = [s for s, m in desapariciones if m.get("tipo") == "caja_tecla"]
    comprobar(bool(borrada) and borrada[0] > 6, "«tecla»: la tecla 1 la borra (a los %.1f s)" % (borrada[0] if borrada else -1))
    # cada
    brillos = [c["modelo"]["brillo"] for c in cambios_de("luz") if "brillo" in c.get("modelo", {})]
    comprobar(len(brillos) >= 3 and brillos[:3] in ([True, False, True], [False, True, False]),
              "«cada»: la luz se enciende y se apaga cada 2 s: %s" % brillos)
    # evento con código y cambiar_entidad
    letrero = de_tipo("senal")
    comprobar(bool(letrero) and letrero[0].get("comps", {}).get("etiqueta", {}).get("texto") == "Desde código",
              "un evento con código cambia la entidad con nombre: %s" % (letrero[0].get("comps") if letrero else "no llegó"))
    # tope
    chispas = de_tipo("chispa")
    comprobar(90 <= len(chispas) <= 100, "el código crea chispas pero no más de 100 a la vez (%d)" % len(chispas))
    sys.exit(0 if bien else 1)


if __name__ == "__main__":
    main()

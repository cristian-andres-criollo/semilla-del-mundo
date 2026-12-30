#!/usr/bin/env python3
"""Revisa el Cardinal autónomo (S27, especificacion/cardinal.md) con el cliente mínimo de Python.
Mundo: pruebas/arena_autonomia.seed, con el servidor en --retos-cada=0.05 (un reto a los 3 s).

    python3 -I pruebas/cliente_autonomia.py --puerto=8200 --cert=mundo.crt

Espera el reto del Cardinal («Consigue 5 puntos»), pulsa el botón (1 punto) hasta cumplirlo, intenta 12 veces
usar algo que no existe (sospecha de trampa) y mueve la palanca, que hace aparecer un bloque encima de él: la
vigilancia lo saca por arriba.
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
    avisos, anuncios, partidas, ys = [], [], [], []
    vivos = {}
    inicio = time.time()
    ws.s.settimeout(0.05)
    reto_en = None
    pulsados = 0
    ultimo = 0.0
    fase = "esperar_reto"
    while time.time() - inicio < 22:
        try:
            m = ws.recibir()
        except (socket.timeout, ssl.SSLError, TimeoutError):
            m = {}
        if m is None:
            break
        t = m.get("t")
        s = time.time() - inicio
        if t == "ping":
            ws.enviar({"t": "pong"})
        elif t == "aviso":
            avisos.append(m.get("texto", ""))
        elif t == "anuncio":
            anuncios.append(m.get("texto", ""))
            if m.get("texto", "").startswith("Reto del Cardinal:") and reto_en is None:
                reto_en = s
        elif t == "partida":
            partidas.append(m)
        elif t == "aparecer":
            vivos[m["id"]] = m
        elif t == "estado":
            for f in m.get("e", []):
                if f[0] == yo:
                    ys.append((s, f[2]))
        ids = {x.get("tipo"): i for i, x in vivos.items()}
        if fase == "esperar_reto" and reto_en is not None and "boton" in ids:
            fase = "pulsar"
        elif fase == "pulsar" and s - ultimo > 0.3:
            ultimo = s
            ws.enviar({"t": "usar_entidad", "id": ids["boton"]})
            pulsados += 1
            if pulsados == 5:
                fase = "trampa"
        elif fase == "trampa" and s - ultimo > 0.5:
            for _ in range(12):
                ws.enviar({"t": "usar_entidad", "id": 987654})
            fase = "palanca"
            ultimo = s
        elif fase == "palanca" and s - ultimo > 0.5 and "palanca" in ids:
            ws.enviar({"t": "usar_entidad", "id": ids["palanca"]})
            fase = "atrapado"
            ultimo = s
        elif fase == "atrapado" and s - ultimo > 6:
            fase = "esperar_fin"
        elif fase == "esperar_fin" and any(x.startswith("Se acabó el reto del Cardinal") for x in avisos):
            break
    ws.cerrar()

    def mis_puntos():
        for m in reversed(partidas):
            for fila in m.get("tabla", []):
                if fila[0] == a.nombre:
                    return fila[2]
        return None

    comprobar(any(x == "Reto del Cardinal: Consigue 5 puntos (9 s, premio: 5 puntos)" for x in anuncios), "el Cardinal propone un reto, con su premio: %s" % anuncios[:1])
    comprobar("Reto: 1/5 · Consigue 5 puntos" in avisos and "Reto: 4/5 · Consigue 5 puntos" in avisos, "y va contando el avance")
    comprobar("¡%s cumplió el reto: Consigue 5 puntos!" % a.nombre in anuncios, "al cumplirlo lo anuncia a todos")
    comprobar(mis_puntos() == 10, "y da el premio: 5 puntos más (puntos %s)" % mis_puntos())
    altos = [y for (s, y) in ys if y > 1.5]
    comprobar(len(altos) > 0, "atrapado en la jaula, la vigilancia lo saca por arriba (y máxima %.2f)" % max([y for _, y in ys] or [0]))
    sys.exit(0 if bien else 1)


if __name__ == "__main__":
    main()

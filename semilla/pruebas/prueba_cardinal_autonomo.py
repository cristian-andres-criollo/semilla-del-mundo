#!/usr/bin/env python3
"""Dos jugadores en Python ponen a prueba la moderación automática del Cardinal.

    python3 prueba_cardinal_autonomo.py --puerto=7985 --cert=mundo.crt

Beto insulta (disfrazando la palabra) y el Cardinal lo tapa para todos y le
avisa; Ana lo bloquea y deja de verlo; Ana lo reporta. Termina con 0 si todo
fue bien. Usa el cliente WebSocket de cliente_protocolo.py.
"""

import argparse
import json
import importlib.util
import os
import socket
import ssl
import sys
import time

sys.dont_write_bytecode = True  # sin carpeta __pycache__ en el proyecto
_ruta = os.path.join(os.path.dirname(os.path.abspath(__file__)), "cliente_protocolo.py")
_spec = importlib.util.spec_from_file_location("cliente_protocolo", _ruta)
cliente = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(cliente)


class Jugador:
    def __init__(self, a, nombre):
        self.nombre = nombre
        self.ws = cliente.WebSocket(a.host, a.puerto, a.cert)
        self.ws.recibir()  # bienvenida
        self.ws.enviar({"t": "hola", "protocolo": 1, "nombre": nombre, "contrasena": "clave123"})
        self.ws.s.settimeout(0.2)
        self.chats = []
        self.avisos = []

    def escuchar(self, segundos):
        if getattr(self, "cerrado", False):
            return
        fin = time.time() + segundos
        while time.time() < fin:
            try:
                m = self.ws.recibir()
            except (socket.timeout, ssl.SSLError, TimeoutError):
                continue
            except (ConnectionError, OSError):
                m = None  # el servidor cerró la conexión (por ejemplo, al vetarlo)
            if m is None:
                self.cerrado = True
                return
            if m.get("t") == "chat":
                self.chats.append(m)
            elif m.get("t") == "aviso":
                self.avisos.append(m.get("texto", ""))
            elif m.get("t") == "ping":
                self.ws.enviar({"t": "pong"})

    def decir(self, texto):
        self.ws.enviar({"t": "chat", "texto": texto})

    def textos(self, canal=None):
        return [c.get("texto", "") for c in self.chats if canal is None or c.get("canal") == canal]


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--host", default="127.0.0.1")
    p.add_argument("--puerto", type=int, default=7777)
    p.add_argument("--cert", default="")
    p.add_argument("--cardinal", default="", help="carpeta del Cardinal (para las órdenes del dueño)")
    p.add_argument("--sin-bloquear", action="store_true", help="sin /bloquear (el servidor de Godot aún no lo tiene)")
    a = p.parse_args()
    bien = True

    def comprobar(condicion, texto):
        nonlocal bien
        print(("[Python] OK    " if condicion else "[Python] FALLO ") + texto, flush=True)
        bien = bien and condicion

    ana, beto = Jugador(a, "Ana"), Jugador(a, "Beto")

    def ambos(segundos):
        fin = time.time() + segundos
        while time.time() < fin:
            ana.escuchar(0.1)
            beto.escuchar(0.1)

    ambos(2)
    beto.decir("eres una m13rd4")
    ambos(1.5)
    general_ana = ana.textos("general")
    comprobar(any("******" in t for t in general_ana) and not any("m13rd4" in t for t in general_ana),
              "el insulto disfrazado llega tapado a los demás")
    comprobar(any("Aviso del Cardinal (1/5)" in t for t in beto.textos("sistema")), "quien insulta recibe un aviso")

    if not a.sin_bloquear:
        ana.decir("/bloquear Beto")
        ambos(1.5)
        comprobar(any("Bloqueaste a Beto" in t for t in ana.textos("sistema")), "Ana bloquea a Beto")
        antes = len(ana.textos("general"))
        beto.decir("hola Ana")
        ambos(1.5)
        comprobar(len(ana.textos("general")) == antes, "Ana ya no ve los mensajes de Beto")
        beto.decir("/p Ana hola")
        ambos(1.5)
        comprobar(any("no acepta tus mensajes" in t for t in beto.textos("sistema")), "Beto no puede escribirle en privado")

    ana.decir("/reportar Beto me insulta")
    ambos(1.5)
    comprobar(any("Tu reporte sobre Beto quedó registrado" in t for t in ana.textos("sistema")),
              "Ana reporta a Beto y el Cardinal lo registra")

    if a.cardinal:
        # El dueño, desde el panel de moderación de la app, veta a Beto: sale del mundo y no puede volver.
        with open(os.path.join(a.cardinal, "ordenes.jsonl"), "a", encoding="utf-8") as f:
            f.write(json.dumps({"orden": "vetar", "jugador": "Beto"}) + "\n")
        ambos(3.5)
        comprobar(any("te vetó" in t for t in beto.avisos), "el dueño veta a Beto desde el panel y sale del mundo")
        otra = cliente.WebSocket(a.host, a.puerto, a.cert)
        otra.recibir()
        otra.enviar({"t": "hola", "protocolo": 1, "nombre": "Beto", "contrasena": "clave123"})
        otra.s.settimeout(0.3)
        vistos = []
        fin = time.time() + 2.5
        while time.time() < fin:
            try:
                m = otra.recibir()
            except (socket.timeout, ssl.SSLError, TimeoutError):
                continue
            if m is None:
                break
            vistos.append(json.dumps(m, ensure_ascii=False))
        comprobar(any("te vetó" in v for v in vistos), "Beto vetado no puede volver a entrar")
        with open(os.path.join(a.cardinal, "moderacion.json"), encoding="utf-8") as f:
            comprobar("beto" in json.load(f).get("vetados", []), "el veto queda guardado en moderacion.json")

    ana.ws.cerrar()
    beto.ws.cerrar()
    sys.exit(0 if bien else 1)


if __name__ == "__main__":
    main()

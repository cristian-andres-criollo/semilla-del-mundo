#!/usr/bin/env python3
"""Juega los mundos de prueba de seis géneros (S26, pruebas/generos/*.seed) con el cliente mínimo de Python y
revisa que cada uno funciona como juego de su género, solo con lo que tiene el creador.

    python3 -I pruebas/cliente_generos.py --genero=cartas --puerto=8100 --cert=mundo.crt [--heroe=si|no]

--heroe: en «plataformas», si el personaje ya es héroe en el mundo de rol (lo lee del pasaporte).
"""

import argparse
import os
import re
import socket
import ssl
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from cliente_protocolo import WebSocket  # noqa: E402

DURACION = {"construccion": 6, "disparos": 7, "carreras": 7, "plataformas": 7, "cartas": 7, "rol": 6}


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--host", default="127.0.0.1")
    p.add_argument("--puerto", type=int, default=7777)
    p.add_argument("--cert", default="")
    p.add_argument("--genero", required=True, choices=sorted(DURACION))
    p.add_argument("--nombre", default="Pythonia")
    p.add_argument("--contrasena", default="clave123")
    p.add_argument("--heroe", default="")
    a = p.parse_args()
    bien = True

    def comprobar(condicion, texto):
        nonlocal bien
        print(("[Python] OK    " if condicion else "[Python] FALLO ") + "%s: %s" % (a.genero, texto), flush=True)
        bien = bien and condicion

    ws = WebSocket(a.host, a.puerto, a.cert)
    yo = ws.recibir().get("id")
    ws.enviar({"t": "hola", "protocolo": 1, "nombre": a.nombre, "contrasena": a.contrasena})
    avisos, anuncios, partidas, voxeles, aparecidos, posiciones = [], [], [], [], [], []
    vivos = {}
    hecho = set()
    inicio = time.time()
    ws.s.settimeout(0.05)

    def una_vez(clave, s, desde):
        if s > desde and clave not in hecho:
            hecho.add(clave)
            return True
        return False

    def entidad(tipo):
        ids = [i for i, x in vivos.items() if x.get("tipo") == tipo]
        return ids[0] if ids else None

    ultima_entrada = 0.0
    while time.time() - inicio < DURACION[a.genero]:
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
        elif t == "anuncio":
            anuncios.append(m.get("texto", ""))
        elif t == "partida":
            partidas.append(m)
        elif t == "voxel":
            voxeles.append((tuple(int(x) for x in m["pos"]), int(m["m"])))
        elif t == "aparecer":
            vivos[m["id"]] = m
            aparecidos.append(m.get("tipo", ""))
        elif t == "estado":
            for f in m.get("e", []):
                if f[0] == yo:
                    posiciones.append(f[1:4])
        s = time.time() - inicio
        if yo not in vivos and s < 1.5:
            continue
        if a.genero == "construccion":
            if una_vez("romper", s, 2):
                ws.enviar({"t": "voxel", "pos": [18, 7, 16], "m": 0})
            if una_vez("poner", s, 3):
                ws.enviar({"t": "voxel", "pos": [18, 8, 16], "m": 3})
        elif a.genero == "disparos":
            if una_vez("tecla", s, 1.5):
                ws.enviar({"t": "tecla", "tecla": 1})
            if 2.5 < s < 5.5 and s - ultima_entrada > 0.5:
                ultima_entrada = s
                ws.enviar({"t": "atacar"})
        elif a.genero == "carreras":
            if entidad("carro") is not None and una_vez("subir", s, 1.5):
                ws.enviar({"t": "usar_entidad", "id": entidad("carro")})
            if 2 < s < 5 and s - ultima_entrada > 0.1:
                ultima_entrada = s
                ws.enviar({"t": "entrada", "dir": [1, 0], "salto": False})
            if una_vez("parar", s, 5):
                ws.enviar({"t": "entrada", "dir": [0, 0], "salto": False})
        elif a.genero == "plataformas":
            if 1.5 < s < 5 and s - ultima_entrada > 0.1:
                ultima_entrada = s
                ws.enviar({"t": "entrada", "dir": [1, 0], "salto": int(s * 10) % 6 == 0})   # corre y salta
            if una_vez("parar", s, 5):
                ws.enviar({"t": "entrada", "dir": [0, 0], "salto": False})
        elif a.genero == "cartas":
            for i, desde in enumerate([1.5, 2.3, 3.1, 3.9]):
                if entidad("mazo") is not None and una_vez("robar%d" % i, s, desde):
                    ws.enviar({"t": "usar_entidad", "id": entidad("mazo")})
            if entidad("plantarse") is not None and una_vez("plantarse", s, 5):
                ws.enviar({"t": "usar_entidad", "id": entidad("plantarse")})
        elif a.genero == "rol":
            if entidad("cofre") is not None and una_vez("abrir", s, 1.5):
                ws.enviar({"t": "usar_entidad", "id": entidad("cofre")})
            if entidad("cofre") is not None and una_vez("otra_vez", s, 3):
                ws.enviar({"t": "usar_entidad", "id": entidad("cofre")})

    ws.cerrar()   # salir del mundo (si no, el Nexus lo cuenta jugando aquí unos segundos más)
    if os.environ.get("DEPURAR"):
        print("posiciones", posiciones[::10], "avisos", avisos, "anuncios", anuncios, file=sys.stderr)

    def mis_puntos():
        for m in reversed(partidas):
            for fila in m.get("tabla", []):
                if fila[0] == a.nombre:
                    return fila[2]
        return None

    comprobar(len(partidas) > 0 or a.genero == "rol", "llega el estado de la partida")
    if a.genero == "construccion":
        comprobar(((18, 7, 16), 0) in voxeles, "picar un cubo de tierra")
        comprobar("Picaste material 1" in avisos and mis_puntos() == 1, "el evento da un punto por cubo picado (puntos %s)" % mis_puntos())
        comprobar(((18, 8, 16), 3) in voxeles and any(x.startswith("Construiste en ") for x in avisos), "construir con madera")
    elif a.genero == "disparos":
        comprobar("bala" in aparecidos and "¡Fuego!" in avisos, "la torreta dispara una bala con física (tecla Z)")
        dianas = [x for x in avisos if x.startswith("¡Diana! Llevas ")]
        comprobar(len(dianas) >= 1 and (mis_puntos() or 0) >= 1, "golpear la diana da puntos (%s, puntos %s)" % (len(dianas), mis_puntos()))
        equipos = partidas[-1].get("equipos", {}) if partidas else {}
        comprobar(set(equipos) == {"rojo", "azul"} and sum(equipos.values()) >= 1, "con dos equipos y sus puntos: %s" % equipos)
    elif a.genero == "carreras":
        comprobar("¡A correr, %s!" % a.nombre in avisos, "subir al carro")
        comprobar("¡Meta, %s!" % a.nombre in anuncios and mis_puntos() == 10, "manejar hasta la meta (puntos %s)" % mis_puntos())
    elif a.genero == "plataformas":
        comprobar("¡Nivel superado, %s!" % a.nombre in anuncios and mis_puntos() == 1, "llegar a la bandera (puntos %s)" % mis_puntos())
        zs = [abs(float(pos[2])) for pos in posiciones if pos]
        comprobar(len(zs) > 3 and max(zs) < 0.05, "en vista lateral no se sale del plano")
        if a.heroe == "si":
            comprobar("Un héroe del mundo de rol llegó a las plataformas." in avisos, "el pasaporte trae al héroe del mundo de rol")
        elif a.heroe == "no":
            comprobar("Aún no eres un héroe en el mundo de rol." in avisos, "sin pasar por el mundo de rol no es héroe")
    elif a.genero == "cartas":
        total, bien_sumado = 0, True
        robos = [x for x in avisos if x.startswith("Sacaste ")]
        for x in robos:
            r = re.match(r"Sacaste (\d+)(?:; llevas (\d+)|: te pasaste con (\d+))$", x)
            if not r:
                bien_sumado = False
                continue
            carta = int(r.group(1))
            bien_sumado = bien_sumado and 1 <= carta <= 10
            total += carta
            if r.group(2) is not None:
                bien_sumado = bien_sumado and int(r.group(2)) == total
            else:
                bien_sumado = bien_sumado and int(r.group(3)) == total and total > 21
                total = 0
        comprobar(len(robos) == 4 and bien_sumado, "robar 4 cartas con el total bien sumado: %s" % robos)
        comprobar("Te plantas con %d" % total in anuncios and mis_puntos() == total, "plantarse suma el total a los puntos (%d)" % total)
        variables = partidas[-1].get("variables", {}) if partidas else {}
        comprobar(float(variables.get("total", -1)) == 0, "y la mesa queda en 0 para el HUD: %s" % variables)
    elif a.genero == "rol":
        comprobar("Abriste el cofre: ¡la espada del héroe es tuya!" in avisos, "abrir el cofre da la espada (marca y logro)")
        comprobar("Ya tienes la espada del héroe." in avisos, "la segunda vez el cofre recuerda (marca del personaje)")
        comprobar(any(x.get("tipo") == "lobo" or x.get("clase") == "enemigo" for x in vivos.values()) or "lobo" in aparecidos
                  or any("enemigo" in str(x.get("clase", "")) for x in vivos.values()), "hay lobos en el bosque")
    sys.exit(0 if bien else 1)


if __name__ == "__main__":
    main()

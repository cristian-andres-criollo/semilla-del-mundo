#!/usr/bin/env python3
"""Cliente de la Semilla escrito en Python, SIN Godot y sin bibliotecas extra.

Demuestra que el protocolo (especificacion/protocolo.md) es abierto: cualquier
programa que hable WebSocket + TLS + JSON puede entrar en un mundo.

    python3 cliente_protocolo.py --puerto=7914 --cert=mundo.crt --nombre=Pythonia --contrasena=clave123

Entra, recibe el mundo, se ve aparecer, escribe en el chat, camina, ataca y
sale. Imprime lo que comprueba ("[Python] ...") y termina con 0 si todo fue bien.
"""

import argparse
import base64
import json
import os
import socket
import ssl
import struct
import sys
import time


class WebSocket:
    """Lo justo de WebSocket (RFC 6455) para hablar con un mundo."""

    def __init__(self, host, puerto, cert, protocolo="semilla.1"):
        crudo = socket.create_connection((host, puerto), timeout=10)
        if cert:
            ctx = ssl.create_default_context(cafile=cert)
            # El certificado propio de la Semilla se llama "semilla" (su CN, sin
            # SAN): se comprueba a mano, igual que hacen los clientes de Godot.
            ctx.check_hostname = False
            self.s = ctx.wrap_socket(crudo)
            sujeto = dict(x[0] for x in self.s.getpeercert()["subject"])
            if sujeto.get("commonName") != "semilla":
                raise ssl.SSLError("el certificado no es de la Semilla")
        else:
            self.s = crudo
        clave = base64.b64encode(os.urandom(16)).decode()
        pedido = (f"GET /semilla HTTP/1.1\r\nHost: {host}:{puerto}\r\nUpgrade: websocket\r\n"
                  f"Connection: Upgrade\r\nSec-WebSocket-Key: {clave}\r\nSec-WebSocket-Version: 13\r\n"
                  f"Sec-WebSocket-Protocol: {protocolo}\r\n\r\n")
        self.s.sendall(pedido.encode())
        respuesta = b""
        while b"\r\n\r\n" not in respuesta:
            trozo = self.s.recv(4096)
            if not trozo:
                raise ConnectionError("el servidor cerró durante el saludo")
            respuesta += trozo
        cabecera, self.resto = respuesta.split(b"\r\n\r\n", 1)
        if b" 101 " not in cabecera.split(b"\r\n")[0]:
            raise ConnectionError("el servidor no aceptó WebSocket: " + cabecera.decode(errors="replace"))
        self.protocolo = ""
        for linea in cabecera.decode().split("\r\n")[1:]:
            k, _, v = linea.partition(":")
            if k.strip().lower() == "sec-websocket-protocol":
                self.protocolo = v.strip()

    def _leer(self, n):
        while len(self.resto) < n:
            trozo = self.s.recv(65536)
            if not trozo:
                raise ConnectionError("conexión cerrada")
            self.resto += trozo
        datos, self.resto = self.resto[:n], self.resto[n:]
        return datos

    def recibir(self):
        """Un mensaje JSON (o None si el servidor cierra)."""
        mensaje = b""
        while True:
            b1, b2 = self._leer(2)
            fin, codigo = b1 & 0x80, b1 & 0x0F
            largo = b2 & 0x7F
            if largo == 126:
                largo = struct.unpack(">H", self._leer(2))[0]
            elif largo == 127:
                largo = struct.unpack(">Q", self._leer(8))[0]
            mascara = self._leer(4) if b2 & 0x80 else None
            datos = self._leer(largo)
            if mascara:
                datos = bytes(b ^ mascara[i % 4] for i, b in enumerate(datos))
            if codigo == 0x8:
                return None
            if codigo == 0x9:  # ping de WebSocket: pong
                self._enviar_marco(0xA, datos)
                continue
            if codigo in (0x1, 0x2, 0x0):
                mensaje += datos
                if fin:
                    return json.loads(mensaje.decode("utf-8"))

    def _enviar_marco(self, codigo, datos):
        mascara = os.urandom(4)
        largo = len(datos)
        if largo < 126:
            cabecera = struct.pack(">BB", 0x80 | codigo, 0x80 | largo)
        elif largo < 65536:
            cabecera = struct.pack(">BBH", 0x80 | codigo, 0x80 | 126, largo)
        else:
            cabecera = struct.pack(">BBQ", 0x80 | codigo, 0x80 | 127, largo)
        self.s.sendall(cabecera + mascara + bytes(b ^ mascara[i % 4] for i, b in enumerate(datos)))

    def enviar(self, mensaje):
        self._enviar_marco(0x1, json.dumps(mensaje).encode("utf-8"))

    def cerrar(self):
        try:
            self._enviar_marco(0x8, struct.pack(">H", 1000))
            self.s.close()
        except OSError:
            pass


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--host", default="127.0.0.1")
    p.add_argument("--puerto", type=int, default=7777)
    p.add_argument("--cert", default="", help="certificado del mundo (sin él: sin cifrar)")
    p.add_argument("--nombre", default="Pythonia")
    p.add_argument("--contrasena", default="clave123")
    p.add_argument("--segundos", type=float, default=8.0)
    a = p.parse_args()

    bien = True

    def comprobar(condicion, texto):
        nonlocal bien
        print(("[Python] OK    " if condicion else "[Python] FALLO ") + texto, flush=True)
        bien = bien and condicion

    ws = WebSocket(a.host, a.puerto, a.cert)
    comprobar(ws.protocolo == "semilla.1", "el servidor acepta el subprotocolo semilla.1")
    bienvenida = ws.recibir()
    comprobar(bienvenida.get("t") == "bienvenida" and bienvenida.get("protocolo") == 1
              and bienvenida.get("motor") == "semilla", "llega la bienvenida (protocolo 1)")
    yo = bienvenida.get("id")
    ws.enviar({"t": "hola", "protocolo": 1, "nombre": a.nombre, "contrasena": a.contrasena})

    vistos = {}
    mundo = None
    posiciones = []
    avisos, chats, efectos = [], [], []
    enviado_chat = atacado = False
    inicio = time.time()
    ws.s.settimeout(0.5)
    while time.time() - inicio < a.segundos:
        try:
            m = ws.recibir()
        except (socket.timeout, ssl.SSLError, TimeoutError):
            m = {}
        if m is None:
            break
        t = m.get("t")
        if t == "mundo":
            mundo = m["datos"]
        elif t == "aparecer":
            vistos[m["id"]] = m
        elif t == "estado":
            for fila in m["e"]:
                if fila[0] == yo:
                    posiciones.append(fila[1:4])
        elif t == "aviso":
            avisos.append(m["texto"])
        elif t == "chat":
            chats.append(m)
        elif t == "efecto":
            efectos.append(m)
        elif t == "ping":
            ws.enviar({"t": "pong"})
        transcurrido = time.time() - inicio
        if yo in vistos and not enviado_chat:
            ws.enviar({"t": "chat", "texto": "Hola desde Python, sin Godot"})
            enviado_chat = True
        if yo in vistos and transcurrido > 2:
            # Camina hacia +x (como dice el protocolo: dir en el mundo, longitud <= 1).
            ws.enviar({"t": "entrada", "dir": [1, 0], "salto": False})
        if transcurrido > 3 and not atacado:
            ws.enviar({"t": "atacar"})
            atacado = True
    ws.enviar({"t": "entrada", "dir": [0, 0], "salto": False})

    comprobar(isinstance(mundo, dict) and mundo.get("formato") == "semilla-mundo", "recibe el mundo (.seed)")
    propio = vistos.get(yo, {})
    comprobar(propio.get("clase") == "jugador" and propio.get("nombre") == a.nombre,
              "se ve aparecer a sí mismo como jugador")
    comprobar(any(v.get("clase") == "enemigo" for v in vistos.values()), "ve a los enemigos del mundo")
    comprobar(any(a.nombre in t for t in avisos), "recibe el aviso de bienvenida")
    comprobar(any(c.get("autor") == a.nombre and "Python" in c.get("texto", "") for c in chats),
              "su mensaje de chat llega al mundo")
    caminado = len(posiciones) >= 2 and posiciones[-1][0] - posiciones[0][0] > 1.0
    comprobar(caminado, "camina: el servidor mueve su personaje (estado)")
    comprobar(any(e.get("tipo") == "ataque" and e.get("id") == yo for e in efectos), "ataca (efecto de ataque)")
    print(f"[Python] {a.nombre} (id {yo}) vio {len(vistos)} entidades y {len(posiciones)} posiciones propias.")
    ws.cerrar()
    sys.exit(0 if bien else 1)


if __name__ == "__main__":
    main()

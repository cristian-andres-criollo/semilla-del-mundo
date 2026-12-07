#!/usr/bin/env python3
"""Prueba de carga: muchos jugadores bot (Python, sin Godot) en un mismo mundo.

Cada bot entra con su nombre y contraseña, camina al azar, ataca de vez en cuando y
mide el tiempo de ida y vuelta (ping → pong) y los bytes que recibe. Al final escribe
un resumen y, con --json, los números en un archivo.

    python3 pruebas/carga.py --puerto=7960 --cert=mundo.crt --bots=100 --segundos=30 [--pid=PID] [--json=salida.json]

--pid: el proceso del servidor, para medir su CPU y su memoria (Linux, /proc).
"""

import argparse
import json
import math
import os
import random
import socket
import ssl
import statistics
import sys
import threading
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from cliente_protocolo import WebSocket  # noqa: E402


class Bot(threading.Thread):
    def __init__(self, n, a, fin):
        super().__init__(daemon=True)
        self.n, self.a, self.fin = n, a, fin
        self.nombre = f"Bot{n:03d}"
        self.bienvenido = False
        self.error = ""
        self.bytes = 0
        self.mensajes = 0
        self.rtts = []
        self.vistos = set()
        self.max_vistos = 0
        self.desde = None   # cuándo empezó a medir (tras la bienvenida)
        self.yo = None
        self.ajenos_privados = 0   # veces que llegó el inventario o las misiones de OTRO jugador

    def run(self):
        try:
            ws = WebSocket(self.a.host, self.a.puerto, self.a.cert)
            leer = ws._leer

            def contar(n):  # bytes que llegan (sin volver a convertir a JSON: es caro)
                if self.desde:
                    self.bytes += n
                return leer(n)
            ws._leer = contar
            self.yo = ws.recibir().get("id")  # bienvenida
            ws.enviar({"t": "hola", "protocolo": 1, "nombre": self.nombre, "contrasena": "clave-carga"})
            ws.s.settimeout(0.05)
            proximo_paso = proximo_ping = proximo_ataque = time.time()
            ping_enviado = None
            direccion = [0.0, 0.0]
            while not self.fin.is_set():
                try:
                    m = ws.recibir()
                except (socket.timeout, ssl.SSLError, TimeoutError):
                    m = {}
                if m is None:
                    self.error = "el servidor cerró la conexión"
                    return
                if m:
                    if self.desde:
                        self.mensajes += 1
                    t = m.get("t")
                    if t in ("aparecer", "cambio") and m.get("id") != self.yo and ("inventario" in m or "misiones" in m):
                        self.ajenos_privados += 1
                    if t == "aparecer":
                        self.vistos.add(m["id"])
                        self.max_vistos = max(self.max_vistos, len(self.vistos))
                    elif t == "desaparecer":
                        self.vistos.discard(m.get("id"))
                    elif t == "aviso" and self.nombre in m.get("texto", "") and not self.bienvenido:
                        self.bienvenido = True
                        self.desde = time.time()
                    elif t == "rechazo":
                        self.error = m.get("motivo", "rechazado")
                        return
                    elif t == "ping":
                        ws.enviar({"t": "pong"})
                    elif t == "pong" and ping_enviado:
                        self.rtts.append((time.time() - ping_enviado) * 1000.0)
                        ping_enviado = None
                ahora = time.time()
                if not self.bienvenido:
                    continue
                if ahora >= proximo_paso:
                    if random.random() < 0.3:
                        ang = random.uniform(0, 6.283)
                        direccion = [round(0.9 * math.cos(ang), 3), round(0.9 * math.sin(ang), 3)]
                    ws.enviar({"t": "entrada", "dir": direccion, "salto": random.random() < 0.05})
                    proximo_paso = ahora + 0.2
                if ahora >= proximo_ping and ping_enviado is None:
                    ws.enviar({"t": "ping"})
                    ping_enviado = ahora
                    proximo_ping = ahora + 1.0
                if ahora >= proximo_ataque:
                    ws.enviar({"t": "atacar"})
                    proximo_ataque = ahora + random.uniform(1.0, 3.0)
            ws.cerrar()
        except Exception as e:  # noqa: BLE001 — se informa en el resumen
            self.error = f"{type(e).__name__}: {e}"


def cpu_del_proceso(pid):
    """(segundos de CPU, memoria en MB) del proceso, leyendo /proc."""
    try:
        with open(f"/proc/{pid}/stat") as f:
            campos = f.read().rsplit(")", 1)[1].split()
        tics = os.sysconf("SC_CLK_TCK")
        cpu = (int(campos[11]) + int(campos[12])) / tics
        with open(f"/proc/{pid}/status") as f:
            mem = next(int(l.split()[1]) for l in f if l.startswith("VmRSS")) / 1024
        return cpu, mem
    except (OSError, StopIteration, IndexError, ValueError):
        return None, None


def percentil(datos, p):
    if not datos:
        return 0.0
    datos = sorted(datos)
    return datos[min(len(datos) - 1, int(len(datos) * p))]


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--host", default="127.0.0.1")
    p.add_argument("--puerto", type=int, default=7777)
    p.add_argument("--cert", default="")
    p.add_argument("--bots", type=int, default=50)
    p.add_argument("--segundos", type=float, default=30.0)
    p.add_argument("--entrada", type=float, default=0.05, help="segundos entre la llegada de un bot y el siguiente")
    p.add_argument("--pid", type=int, default=0)
    p.add_argument("--json", default="")
    a = p.parse_args()

    fin = threading.Event()
    bots = [Bot(i, a, fin) for i in range(a.bots)]
    for b in bots:
        b.start()
        time.sleep(a.entrada)
    # Medir cuando ya entraron todos (o casi).
    hasta = time.time() + 20
    while time.time() < hasta and sum(b.bienvenido for b in bots) < a.bots and not all(b.error or b.bienvenido for b in bots):
        time.sleep(0.2)
    cpu0, _ = cpu_del_proceso(a.pid) if a.pid else (None, None)
    t0 = time.time()
    time.sleep(a.segundos)
    duracion = time.time() - t0
    cpu1, mem = cpu_del_proceso(a.pid) if a.pid else (None, None)
    fin.set()
    for b in bots:
        b.join(timeout=2)

    dentro = [b for b in bots if b.bienvenido]
    rtts = [r for b in dentro for r in b.rtts]
    medido = [b for b in dentro if b.desde]
    kbs = [b.bytes / 1024 / max(0.001, time.time() - b.desde) for b in medido]
    resumen = {
        "bots": a.bots,
        "entraron": len(dentro),
        "errores": sorted({b.error for b in bots if b.error})[:5],
        "ping_ms_mediana": round(statistics.median(rtts), 1) if rtts else None,
        "ping_ms_p95": round(percentil(rtts, 0.95), 1),
        "ping_ms_max": round(max(rtts), 1) if rtts else None,
        "kb_s_por_bot": round(statistics.mean(kbs), 1) if kbs else 0,
        "kb_s_total": round(sum(kbs), 1),
        "entidades_vistas_promedio": round(statistics.mean([b.max_vistos for b in dentro]), 1) if dentro else 0,
        "datos_privados_ajenos": sum(b.ajenos_privados for b in bots),
        "cpu_servidor_pct": round(100.0 * (cpu1 - cpu0) / duracion, 1) if cpu0 is not None and cpu1 is not None else None,
        "memoria_servidor_mb": round(mem, 1) if mem else None,
    }
    for k, v in resumen.items():
        print(f"[Carga] {k}: {v}", flush=True)
    if a.json:
        with open(a.json, "w") as f:
            json.dump(resumen, f, indent=1)


if __name__ == "__main__":
    main()

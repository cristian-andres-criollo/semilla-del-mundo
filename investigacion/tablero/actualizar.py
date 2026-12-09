#!/usr/bin/env python3
"""Actualiza investigacion/tablero/datos.json durante una jornada.

Uso (desde la raíz del repo):
  python3 investigacion/tablero/actualizar.py empezar SEM-53 "Qué estoy haciendo"
  python3 investigacion/tablero/actualizar.py avance SEM-53 60
  python3 investigacion/tablero/actualizar.py pruebas SEM-53
  python3 investigacion/tablero/actualizar.py terminar SEM-53
  python3 investigacion/tablero/actualizar.py commit 1a2b3c4 "Mensaje"
  python3 investigacion/tablero/actualizar.py prueba "Nombre de la prueba" ok
  python3 investigacion/tablero/actualizar.py pausa
  python3 investigacion/tablero/actualizar.py ci 1a2b3c4 pruebas=ok servidor=ok ...
La hora es la de Bogotá.
"""
import json
import sys
from datetime import datetime
from pathlib import Path
from zoneinfo import ZoneInfo

RUTA = Path(__file__).with_name("datos.json")
ZONA = ZoneInfo("America/Bogota")


def ahora():
    return datetime.now(ZONA)


def hora():
    return ahora().strftime("%H:%M")


def tarea(d, id_):
    for t in d["jornada"]["tareas"]:
        if t["id"] == id_:
            return t
    sys.exit(f"No existe la tarea {id_}")


def tarea_proyecto(d, id_):
    return next((t for t in d["semilla"]["tareas"] if t["id"] == id_), None)


def restantes(d):
    return sum(t["puntos"] for t in d["jornada"]["tareas"] if t["estado"] != "hecho")


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    d = json.loads(RUTA.read_text(encoding="utf-8"))
    j = d["jornada"]
    orden, args = sys.argv[1], sys.argv[2:]
    if orden == "empezar":
        t = tarea(d, args[0])
        t["estado"], t["avance"] = "en curso", max(t.get("avance", 0), 5)
        t["real"] = [t["real"][0] if t.get("real") else hora(), None]
        j["ahora"] = args[1] if len(args) > 1 else t["titulo"]
        j["estado"] = "Trabajando"
        if not j["burndown"]:
            j["burndown"].append({"hora": hora(), "restantes": restantes(d)})
    elif orden == "avance":
        tarea(d, args[0])["avance"] = int(args[1])
    elif orden == "pruebas":
        t = tarea(d, args[0])
        t["estado"], t["avance"] = "pruebas", max(t.get("avance", 0), 90)
    elif orden == "terminar":
        t = tarea(d, args[0])
        t["estado"], t["avance"] = "hecho", 100
        t["real"] = [t["real"][0] if t.get("real") else hora(), hora()]
        j["burndown"].append({"hora": hora(), "restantes": restantes(d)})
        p = tarea_proyecto(d, args[0])
        if p:
            p["estado"] = "hecho"
        if all(x["estado"] == "hecho" for x in j["tareas"]):
            j["estado"], j["ahora"] = "Jornada terminada", ""
            d["semilla"]["cifras"]["tareas_hechas"] = sum(1 for x in d["semilla"]["tareas"] if x["estado"] == "hecho")
    elif orden == "commit":
        j["commits"].insert(0, [args[0], args[1], hora()])
        d["semilla"]["commits"].insert(0, [args[0], args[1]])
        del d["semilla"]["commits"][8:]
        d["semilla"]["cifras"]["commits"] += 1
    elif orden == "prueba":
        j["pruebas"] = [p for p in j["pruebas"] if p[0] != args[0]]
        j["pruebas"].insert(0, [args[0], args[1] if len(args) > 1 else "ok", hora()])
    elif orden == "pausa":
        j["estado"] = "Esperando la recarga del plan (sigo solo)"
        j["ahora"] = ""
    elif orden == "ci":
        d["semilla"]["ci"] = {"commit": args[0], "resultado": [a.split("=", 1) for a in args[1:]]}
    else:
        sys.exit(__doc__)
    d["semilla"]["cifras"]["tareas_hechas"] = sum(1 for x in d["semilla"]["tareas"] if x["estado"] == "hecho")
    d["actualizado"] = ahora().isoformat(timespec="seconds")
    RUTA.write_text(json.dumps(d, ensure_ascii=False, indent=1), encoding="utf-8")
    print("tablero:", orden, *args)


if __name__ == "__main__":
    main()

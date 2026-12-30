#!/usr/bin/env python3
"""Actualiza investigacion/tablero/datos.json durante una jornada.

Uso (desde la raíz del repo):
  python3 investigacion/tablero/actualizar.py empezar SEM-53 "Qué estoy haciendo"
  python3 investigacion/tablero/actualizar.py avance SEM-53 60
  python3 investigacion/tablero/actualizar.py pruebas SEM-53
  python3 investigacion/tablero/actualizar.py terminar SEM-53
  python3 investigacion/tablero/actualizar.py agregar SEM-120 "Título de la meta" [puntos] [área]
  python3 investigacion/tablero/actualizar.py commit 1a2b3c4 "Mensaje"
  python3 investigacion/tablero/actualizar.py prueba "Nombre de la prueba" ok
  python3 investigacion/tablero/actualizar.py pausa
  python3 investigacion/tablero/actualizar.py nueva            (fuerza una jornada nueva hoy)
  python3 investigacion/tablero/actualizar.py ci 1a2b3c4 pruebas=ok servidor=ok ...
La hora es la de Bogotá.

Jornadas automáticas (las mismas reglas que sigue tablero.html al mostrarlas):
  - Cada día hay una jornada nueva: si la guardada es de otro día, cualquier orden la archiva en
    «jornadas_anteriores» y abre la de hoy con las próximas metas.
  - Si se cumplen todas las metas antes de que acabe el día, se reemplazan por las metas del día
    siguiente (las cumplidas quedan en «cumplidas»).
  - Las próximas metas salen de «proximas_jornadas» (lista de {titulo, tareas}) si hay; si no, de las
    tareas del plan que faltan («semilla.tareas» por hacer, en orden de sprint).
"""
import json
import sys
from datetime import datetime
from pathlib import Path
from zoneinfo import ZoneInfo

RUTA = Path(__file__).with_name("datos.json")
ZONA = ZoneInfo("America/Bogota")
INICIO, FIN = "07:00", "19:00"
METAS_POR_DIA = 2
PUNTOS_META = 5
MAX_ANTERIORES = 60


def ahora():
    return datetime.now(ZONA)


def hora():
    return ahora().strftime("%H:%M")


def hoy():
    return ahora().strftime("%Y-%m-%d")


def a_min(h):
    a, b = h.split(":")
    return int(a) * 60 + int(b)


def de_min(m):
    m = max(0, min(23 * 60 + 59, int(m)))
    return f"{m // 60:02d}:{m % 60:02d}"


def tarea(d, id_):
    for t in d["jornada"]["tareas"]:
        if t["id"] == id_:
            return t
    # Una tarea del plan que no estaba en la jornada: se agrega (así nunca falla «empezar»).
    p = tarea_proyecto(d, id_)
    if p is None:
        sys.exit(f"No existe la tarea {id_} (ni en la jornada ni en el plan): agrégala con «agregar».")
    return agregar_meta(d, id_, p["titulo"], PUNTOS_META, p.get("epica", "motor"))


def tarea_proyecto(d, id_):
    return next((t for t in d["semilla"]["tareas"] if t["id"] == id_), None)


def restantes(d):
    return sum(t["puntos"] for t in d["jornada"]["tareas"] if t["estado"] != "hecho")


def agregar_meta(d, id_, titulo, puntos, area):
    j = d["jornada"]
    alargar(j, 60)
    desde = max(a_min(j.get("inicio", INICIO)), a_min(hora()))
    t = {"id": id_, "titulo": titulo, "area": area, "puntos": int(puntos), "estado": "por hacer",
         "plan": [de_min(desde), de_min(min(desde + 60, a_min(j.get("fin", FIN))))], "real": None, "avance": 0, "detalle": ""}
    j["tareas"].append(t)
    return t


# --- Jornadas automáticas -------------------------------------------------------------------

def siguientes_metas(d, excluir=()):
    """Las metas del próximo día: {titulo, tareas}. Saca la primera de «proximas_jornadas» o, si no
    hay, arma una con las tareas del plan que faltan."""
    cola = d.get("proximas_jornadas") or []
    while cola:
        siguiente = cola.pop(0)
        tareas = [t for t in siguiente.get("tareas", []) if t.get("id") not in excluir]
        if tareas:
            return {"titulo": siguiente.get("titulo", "Próximas metas"), "tareas": tareas}
    sprints = {s["n"]: s["nombre"] for s in d["semilla"].get("sprints", [])}
    pendientes = sorted(
        (t for t in d["semilla"]["tareas"] if t["estado"] == "por hacer" and t.get("sprint") is not None and t["id"] not in excluir),
        key=lambda t: (t["sprint"], t["id"]),
    )[:METAS_POR_DIA]
    if not pendientes:
        return {"titulo": "Sin metas pendientes en el plan", "tareas": []}
    titulo = " · ".join(f"S{t['sprint']} {sprints.get(t['sprint'], '').lower()}".strip() for t in pendientes)
    tareas = [{"id": t["id"], "titulo": t["titulo"], "area": t.get("epica", "motor"), "puntos": PUNTOS_META,
               "estado": "por hacer", "plan": None, "real": None, "avance": 0, "detalle": f"Del plan: sprint S{t['sprint']}."}
              for t in pendientes]
    return {"titulo": titulo, "tareas": tareas}


def alargar(j, minutos):
    """Si hace falta trabajar después de la hora de cierre, la jornada se alarga (como mucho a las 23:59)."""
    fin = max(a_min(j.get("fin", FIN)), min(23 * 60 + 59, a_min(hora()) + minutos))
    if fin > a_min(j.get("fin", FIN)):
        j["fin"] = de_min(fin)
        trabajo = [b for b in j.get("bloques", []) if b.get("tipo") == "trabajo"]
        if trabajo:
            trabajo[-1]["hasta"] = j["fin"]


def repartir(tareas, desde, hasta):
    """Pone el horario planeado de cada meta, repartiendo el tiempo que queda."""
    a, b = a_min(desde), a_min(hasta)
    paso = max(15, (b - a) // max(1, len(tareas)))
    for i, t in enumerate(tareas):
        if not t.get("plan"):
            t["plan"] = [de_min(a + i * paso), de_min(min(b, a + (i + 1) * paso))]


def archivar(d):
    j = d["jornada"]
    hechas = [t for t in j["tareas"] if t["estado"] == "hecho"] + j.get("cumplidas", [])
    d.setdefault("jornadas_anteriores", []).insert(0, {
        "fecha": j["fecha"], "titulo": j["titulo"], "metas_cumplidas": len(hechas),
        "metas": len(j["tareas"]) + len(j.get("cumplidas", [])),
        "puntos": sum(t["puntos"] for t in hechas), "commits": len(j.get("commits", [])),
    })
    del d["jornadas_anteriores"][MAX_ANTERIORES:]


def nueva_jornada(d, fecha):
    metas = siguientes_metas(d)
    repartir(metas["tareas"], INICIO, FIN)
    d["jornada"] = {
        "titulo": metas["titulo"], "fecha": fecha, "inicio": INICIO, "fin": FIN,
        "estado": "Jornada nueva" if metas["tareas"] else "Sin metas pendientes", "ahora": "",
        "bloques": [{"desde": INICIO, "hasta": FIN, "tipo": "trabajo"}],
        "nota_bloques": "Jornada abierta sola: metas tomadas de las próximas del plan.",
        "tareas": metas["tareas"], "cumplidas": [], "burndown": [], "pruebas": [], "commits": [],
    }


def asegurar_dia(d):
    """Si la jornada guardada es de otro día, la archiva y abre la de hoy."""
    if d["jornada"].get("fecha") != hoy():
        archivar(d)
        nueva_jornada(d, hoy())
        return True
    return False


def adelantar(d):
    """Todas las metas de hoy cumplidas: se reemplazan por las del día siguiente."""
    j = d["jornada"]
    hechas = [t for t in j["tareas"] if t["estado"] == "hecho"]
    j.setdefault("cumplidas", []).extend(hechas)
    excluir = {t["id"] for t in j["cumplidas"]}
    metas = siguientes_metas(d, excluir)
    j["tareas"] = metas["tareas"]
    if not metas["tareas"]:
        j["tareas"] = hechas   # no hay más: se quedan las cumplidas a la vista
        j["cumplidas"] = j["cumplidas"][:-len(hechas)] if hechas else j["cumplidas"]
        j["estado"], j["ahora"] = "Jornada terminada: no quedan metas en el plan", ""
        return
    alargar(j, 60 * len(j["tareas"]))
    repartir(j["tareas"], max(hora(), j.get("inicio", INICIO)), j.get("fin", FIN))
    j["estado"] = f"Metas de hoy cumplidas a las {hora()}: adelantando las del siguiente día"
    j["ahora"] = ""
    j["titulo"] = metas["titulo"] + " (adelantadas)"
    j["burndown"].append({"hora": hora(), "restantes": restantes(d)})


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    d = json.loads(RUTA.read_text(encoding="utf-8"))
    orden, args = sys.argv[1], sys.argv[2:]
    if orden == "nueva":
        archivar(d)
        nueva_jornada(d, hoy())
    else:
        asegurar_dia(d)
    j = d["jornada"]
    if orden == "nueva":
        pass
    elif orden == "empezar":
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
            adelantar(d)
    elif orden == "agregar":
        agregar_meta(d, args[0], args[1], args[2] if len(args) > 2 else PUNTOS_META, args[3] if len(args) > 3 else "motor")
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

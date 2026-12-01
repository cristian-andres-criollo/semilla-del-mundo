#!/usr/bin/env python3
"""Lee los registros de investigacion/fallos.sh y escribe el informe del experimento."""
import datetime
import json
import os
import re
import subprocess
import sys

RAIZ = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
tmp, subsistemas = sys.argv[1], sys.argv[2:]


def leer(ruta):
    try:
        return open(ruta, encoding="utf-8", errors="replace").read()
    except OSError:
        return ""


def medir(modo, sub):
    d = os.path.join(tmp, "%s-%s" % (modo, sub))
    servidor, cliente = leer(os.path.join(d, "servidor.log")), leer(os.path.join(d, "cliente.log"))
    salida = leer(os.path.join(d, "salida")).strip()
    try:
        estado = json.loads(leer(os.path.join(d, "estado.json")) or "{}")
    except ValueError:
        estado = {}
    s = estado.get("subsistemas", {}).get(sub, {})
    reinicio_servidor = "Fallo interno" in servidor
    desconectado = "Se perdió la conexión" in cliente
    # El cliente imprime una línea de diagnóstico por segundo mientras está conectado.
    segundos_jugados = len(re.findall(r"^\[Diag\] Cliente", cliente, re.M))
    return {
        "servidor_en_linea": not reinicio_servidor,
        "codigo_salida": salida,
        "jugador_desconectado": desconectado,
        "segundos_jugados": segundos_jugados,
        "fallos": s.get("fallos", servidor.count("fallo inyectado")) if not reinicio_servidor else 1,
        "reinicios": s.get("reinicios", 0),
        "segundos_detenido": s.get("segundos_detenido", 0),
        "apagado": s.get("apagado", False),
        "duracion": estado.get("segundos", 0),
    }


def commit():
    try:
        return subprocess.check_output(["git", "-C", RAIZ, "rev-parse", "--short", "HEAD"], text=True).strip()
    except Exception:
        return "sin-git"


r = {"fecha": datetime.date.today().isoformat(), "commit": commit(), "resultados": {}}
for modo in ("persistente", "transitorio", "sin"):
    for sub in subsistemas:
        r["resultados"]["%s/%s" % (modo, sub)] = medir(modo, sub)

md = ["# Experimento de aislamiento de fallos — %s (commit %s)" % (r["fecha"], r["commit"]), "",
      "Generado con `bash investigacion/fallos.sh`. Servidor Cardinal en Rust con el mundo `arena_eventos`; un jugador bot",
      "(habla con un NPC y cumple misiones) juega 30 s; el subsistema indicado entra en pánico a propósito.", "",
      "«s detenido» cuenta el tiempo en pausa entre reintentos y, si saltó el cortacircuitos, el tiempo apagado hasta el",
      "final. Los mensajes no se pausan: un mensaje que falla se descarta y el siguiente se atiende.", ""]
si = lambda b: "sí" if b else "no"
for modo, titulo in (("persistente", "Con supervisor, fallo persistente (cada 4 s): debe saltar el cortacircuitos"),
                     ("transitorio", "Con supervisor, fallo transitorio (cada 12 s): debe recuperarse solo")):
    md += ["## " + titulo, "",
           "| Subsistema | Servidor en línea | Jugador desconectado | Segundos jugados | Fallos | Reinicios | s detenido | Apagado (cortacircuitos) |",
           "|---|---|---|---:|---:|---:|---:|---|"]
    for sub in subsistemas:
        m = r["resultados"]["%s/%s" % (modo, sub)]
        md.append("| `%s` | %s | %s | %d | %d | %d | %.1f | %s |" % (sub, si(m["servidor_en_linea"]), si(m["jugador_desconectado"]),
                  m["segundos_jugados"], m["fallos"], m["reinicios"], m["segundos_detenido"], si(m["apagado"])))
    md.append("")
md += ["## Sin supervisor, fallo cada 4 s (comportamiento anterior: todo fallo reinicia el servidor)", "",
       "| Subsistema | Servidor en línea | Jugador desconectado | Segundos jugados | Código de salida |", "|---|---|---|---:|---|"]
for sub in subsistemas:
    m = r["resultados"]["sin/" + sub]
    md.append("| `%s` | %s | %s | %d | %s |" % (sub, si(m["servidor_en_linea"]), si(m["jugador_desconectado"]),
              m["segundos_jugados"], m["codigo_salida"] or "—"))
con = [r["resultados"]["%s/%s" % (m, s)] for m in ("persistente", "transitorio") for s in subsistemas]
sin = [r["resultados"]["sin/" + s] for s in subsistemas]
md += ["", "## Resumen", "",
       "- **Con supervisor**: el servidor siguió en línea en %d de %d casos y el jugador siguió conectado en %d de %d." % (
           sum(m["servidor_en_linea"] for m in con), len(con), sum(not m["jugador_desconectado"] for m in con), len(con)),
       "- **Sin supervisor**: el servidor siguió en línea en %d de %d casos y el jugador siguió conectado en %d de %d." % (
           sum(m["servidor_en_linea"] for m in sin), len(sin), sum(not m["jugador_desconectado"] for m in sin), len(sin)),
       "- Segundos jugados en promedio: %.1f con supervisor, %.1f sin él." % (
           sum(m["segundos_jugados"] for m in con) / len(con), sum(m["segundos_jugados"] for m in sin) / len(sin)),
       "", "## Límites", "",
       "- El fallo es un pánico inyectado al empezar el paso del subsistema: no deja estado a medias. Un fallo real a mitad",
       "  de un cambio puede dejar valores inconsistentes; la vigilancia del Cardinal corrige cada segundo los imposibles,",
       "  pero no todos los inconsistentes. (Si es la vigilancia la que falla, nadie corrige mientras está detenida.)",
       "- El núcleo (mover jugadores y enemigos, combate, portales) no se supervisa: si falla, el servidor guarda a todos y",
       "  se reinicia (en Docker vuelve solo). No se inyecta aquí.",
       "- Sin supervisor, quien vigila el proceso (Docker, systemd) lo arrancaría de nuevo; en este experimento no hay",
       "  vigilante, así que se mide solo la interrupción (el jugador desconectado).",
       "- Un escenario corto y un solo jugador: sirve para mostrar el aislamiento, no para medir carga.", ""]
texto = "\n".join(md)
print(texto)
carpeta = os.path.join(RAIZ, "investigacion", "informes")
os.makedirs(carpeta, exist_ok=True)
base = os.path.join(carpeta, "fallos-%s-%s" % (r["fecha"], r["commit"]))
open(base + ".md", "w", encoding="utf-8").write(texto)
json.dump(r, open(base + ".json", "w", encoding="utf-8"), ensure_ascii=False, indent=1)
print("Guardado: %s.md y .json" % os.path.relpath(base, RAIZ), file=sys.stderr)

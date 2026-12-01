#!/usr/bin/env python3
"""Medidor de acoplamiento de la Semilla (línea de investigación 1 del tratado MVJM).

Aplica las métricas de Martin (2003) al código real, no a diagramas:
  Ca  acoplamiento aferente: cuántos componentes dependen de este
  Ce  acoplamiento eferente: de cuántos componentes depende este
  I   inestabilidad = Ce / (Ca + Ce)
  A   abstracción = tipos abstractos / tipos
  D   distancia a la secuencia principal = |A + I - 1|

Tres vistas del mismo código, para medir el «acoplamiento oculto» que un grafo de
dependencias estático no muestra (tratado, IV.3.3 y IV.4):
  estatica   solo dependencias declaradas: preload/load/extends (GDScript), use/crate:: (Rust)
  oculta     + el objeto global (autoload «Red»: Singleton / Service Locator), los grupos
             de nodos (publicar con add_to_group, buscar con get_nodes_in_group) y las rutas
             absolutas de nodos (get_node("/root/...")), que unen archivos sin declararlo
  dinamica   + las conexiones de señales que de verdad existieron mientras el motor corría
             (las registra semilla/herramientas/sonda_acoplamiento.gd; opción --dinamico)

Uso:
  python3 investigacion/acoplamiento.py                      # informe en la consola
  python3 investigacion/acoplamiento.py --guardar            # y en investigacion/informes/
  python3 investigacion/acoplamiento.py --dinamico sonda.json --guardar
  python3 investigacion/acoplamiento.py --con-pruebas        # incluye el código de pruebas

Componentes: en GDScript, cada carpeta de semilla/ (core, red, editor...); en Rust, cada
módulo (archivo) de cada crate. También se dan las métricas por archivo.
Límites (se dicen en el informe): GDScript no tiene interfaces; A se mide con @abstract,
que la Semilla no usa, así que A = 0 en GDScript. Las llamadas por nombre (call, has_method)
se cuentan pero no se convierten en aristas: no se sabe a quién llaman sin ejecutar.
"""

import argparse
import datetime
import json
import os
import re
import subprocess
import sys
from collections import defaultdict

RAIZ = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SEMILLA = os.path.join(RAIZ, "semilla")
SERVIDOR = os.path.join(RAIZ, "servidor")

RE_CARGA = re.compile(r'(?:pre)?load\(\s*"res://([^"]+\.gd)"\s*\)')
RE_EXTENDS = re.compile(r'^extends\s+"res://([^"]+\.gd)"', re.M)
RE_ABSTRACTO = re.compile(r"^@abstract\b", re.M)
RE_GRUPO_PUBLICA = re.compile(r'add_to_group\(\s*"([^"]+)"')
RE_GRUPO_BUSCA = re.compile(r'(?:get_nodes_in_group|get_first_node_in_group|call_group|is_in_group)\(\s*"([^"]+)"')
RE_RUTA_RAIZ = re.compile(r'get_node(?:_or_null)?\(\s*"/root/([A-Za-z_]\w*)')
RE_POR_NOMBRE = re.compile(r'\.(?:call|call_deferred|callv|has_method|rpc|rpc_id)\(\s*"?')
RE_RUST_NEXUS = re.compile(r"\bsemilla_nexus::(\w+)")
RE_RUST_TIPO = re.compile(r"^\s*(?:pub(?:\([^)]*\))?\s+)?(struct|enum|trait)\s+\w+", re.M)
RE_RUST_GLOBAL = re.compile(r"^\s*(?:pub\s+)?static\s+(?:mut\s+)?\w+", re.M)


def sin_comentarios_gd(texto):
    lineas = []
    for linea in texto.splitlines():
        # Quita comentarios (# fuera de comillas, aproximado: suficiente para este código).
        dentro = False
        corte = len(linea)
        for i, c in enumerate(linea):
            if c == '"':
                dentro = not dentro
            elif c == "#" and not dentro:
                corte = i
                break
        lineas.append(linea[:corte])
    return "\n".join(lineas)


def leer_autoloads():
    autoloads = {}
    ruta = os.path.join(SEMILLA, "project.godot")
    seccion = ""
    for linea in open(ruta, encoding="utf-8"):
        linea = linea.strip()
        if linea.startswith("["):
            seccion = linea
        elif seccion == "[autoload]" and "=" in linea:
            nombre, valor = linea.split("=", 1)
            autoloads[nombre.strip()] = valor.strip().strip('"').lstrip("*").replace("res://", "")
    return autoloads


def archivos_gd(con_pruebas):
    for base, carpetas, archivos in os.walk(SEMILLA):
        carpetas[:] = [c for c in carpetas if not c.startswith(".") and (con_pruebas or c != "pruebas")]
        for a in sorted(archivos):
            if a.endswith(".gd"):
                yield os.path.relpath(os.path.join(base, a), SEMILLA).replace(os.sep, "/")


def componente_gd(archivo):
    return "gd/" + (archivo.split("/")[0] if "/" in archivo else "(raíz)")


def analizar_gd(con_pruebas):
    """Devuelve unidades {archivo: {...}} con sus dependencias por vista."""
    autoloads = leer_autoloads()
    unidades = {}
    publican = defaultdict(set)
    buscan = defaultdict(set)
    for archivo in archivos_gd(con_pruebas):
        texto = sin_comentarios_gd(open(os.path.join(SEMILLA, archivo), encoding="utf-8").read())
        u = {
            "componente": componente_gd(archivo),
            "estatica": set(),
            "oculta": set(),
            "abstracto": bool(RE_ABSTRACTO.search(texto)),
            "tipos": 1,
            "lineas": texto.count("\n") + 1,
            "usos_globales": 0,
            "llamadas_por_nombre": len(RE_POR_NOMBRE.findall(texto)),
        }
        for destino in RE_CARGA.findall(texto) + RE_EXTENDS.findall(texto):
            u["estatica"].add(destino)
        for nombre, destino in autoloads.items():
            usos = len(re.findall(r"(?<![\w.])" + re.escape(nombre) + r"\.", texto))
            usos += sum(1 for r in RE_RUTA_RAIZ.findall(texto) if r == nombre)
            if usos and destino != archivo:
                u["oculta"].add(destino)
                u["usos_globales"] += usos
        for g in RE_GRUPO_PUBLICA.findall(texto):
            publican[g].add(archivo)
        for g in RE_GRUPO_BUSCA.findall(texto):
            buscan[g].add(archivo)
        unidades[archivo] = u
    # Grupos de nodos: quien busca un grupo depende de quien lo publica.
    grupos = {}
    for g in set(publican) | set(buscan):
        grupos[g] = {"publican": sorted(publican[g]), "buscan": sorted(buscan[g])}
        for b in buscan[g]:
            for p in publican[g]:
                if p != b:
                    unidades[b]["oculta"].add(p)
    for u in unidades.values():
        u["estatica"] = {d for d in u["estatica"] if d in unidades}
        u["oculta"] = {d for d in u["oculta"] if d in unidades} - u["estatica"]
    return unidades, grupos, autoloads


def analizar_rust():
    unidades = {}
    for crate in sorted(os.listdir(SERVIDOR)):
        src = os.path.join(SERVIDOR, crate, "src")
        if not os.path.isdir(src):
            continue
        modulos = [a[:-3] for a in os.listdir(src) if a.endswith(".rs") and a[:-3] not in ("main", "lib")]
        # «crate::red::», o «red::» desde main.rs / lib.rs (que declaran los módulos).
        re_mod = re.compile(r"(?<![\w:])(?:crate::)?(%s)::" % "|".join(map(re.escape, modulos))) if modulos else None
        for a in sorted(os.listdir(src)):
            if not a.endswith(".rs"):
                continue
            texto = open(os.path.join(src, a), encoding="utf-8").read()
            # Las pruebas de cada módulo (#[cfg(test)] mod pruebas) no cuentan como dependencias.
            texto = texto.split("#[cfg(test)]")[0]
            modulo = a[:-3]
            clave = "rs/%s::%s" % (crate, modulo)
            tipos = RE_RUST_TIPO.findall(texto)
            u = {
                "componente": clave,
                "estatica": set(),
                "oculta": set(),
                "abstracto_n": tipos.count("trait"),
                "tipos": max(1, len(tipos)),
                "lineas": texto.count("\n") + 1,
                "usos_globales": len(RE_RUST_GLOBAL.findall(texto)),
                "llamadas_por_nombre": 0,
            }
            for m in (re_mod.findall(texto) if re_mod else []):
                if m != modulo:
                    u["estatica"].add("rs/%s::%s" % (crate, m))
            for m in re.findall(r"^\s*(?:pub\s+)?mod\s+(\w+)\s*;", texto, re.M):
                if m != modulo:
                    u["estatica"].add("rs/%s::%s" % (crate, m))
            for m in RE_RUST_NEXUS.findall(texto):
                u["estatica"].add("rs/nexus::%s" % m)
            unidades[clave] = u
    for u in unidades.values():
        u["estatica"] = {d for d in u["estatica"] if d in unidades}
    return unidades


def metricas(aristas, abstractos, tipos, nodos):
    """aristas: {nodo: set(nodos)}. Devuelve {nodo: {Ca, Ce, I, A, D}}."""
    entrantes = defaultdict(set)
    for o, ds in aristas.items():
        for d in ds:
            if d != o:
                entrantes[d].add(o)
    r = {}
    for n in sorted(nodos):
        ce = len({d for d in aristas.get(n, set()) if d != n})
        ca = len(entrantes[n])
        i = ce / (ca + ce) if ca + ce else 0.0
        a = abstractos.get(n, 0) / tipos.get(n, 1) if tipos.get(n) else 0.0
        r[n] = {"Ca": ca, "Ce": ce, "I": round(i, 3), "A": round(a, 3), "D": round(abs(a + i - 1), 3)}
    return r


def agrupar(unidades, vista, dinamicas=None):
    """Aristas entre componentes (carpetas o módulos) para una vista."""
    aristas = defaultdict(set)
    for archivo, u in unidades.items():
        origen = u["componente"]
        destinos = set(u["estatica"])
        if vista in ("oculta", "dinamica"):
            destinos |= u["oculta"]
        if vista == "dinamica" and dinamicas:
            destinos |= dinamicas.get(archivo, set())
        aristas[origen]  # que exista aunque no dependa de nadie
        for d in destinos:
            if unidades[d]["componente"] != origen:
                aristas[origen].add(unidades[d]["componente"])
    return aristas


def leer_dinamico(rutas, unidades):
    """Conexiones de señales registradas por la sonda (uno o varios archivos):
    {archivo suscriptor: {archivos publicadores}}, las aristas nuevas y los datos unidos."""
    datos = {"conexiones": [], "descripcion": []}
    for ruta in rutas:
        d = json.load(open(ruta, encoding="utf-8"))
        datos["conexiones"] += d.get("conexiones", [])
        datos["descripcion"].append("%s: %s" % (os.path.basename(ruta), d.get("descripcion", "")))
    datos["descripcion"] = " · ".join(datos["descripcion"])
    resultado = defaultdict(set)
    nuevas = []
    for c in datos.get("conexiones", []):
        emisor = str(c.get("emisor", "")).replace("res://", "")
        receptor = str(c.get("receptor", "")).replace("res://", "")
        if emisor in unidades and receptor in unidades and emisor != receptor:
            # Quien se suscribe depende de quien publica (le llegan sus avisos).
            resultado[receptor].add(emisor)
            u = unidades[receptor]
            if emisor not in u["estatica"] and emisor not in u["oculta"]:
                nuevas.append((receptor, emisor, c.get("senal", ""), c.get("metodo", "")))
    return resultado, sorted(set(nuevas)), datos


def tabla(titulo, m, nota=""):
    lineas = ["### " + titulo, ""]
    if nota:
        lineas += [nota, ""]
    lineas += ["| Componente | Ca | Ce | I | A | D |", "|---|---:|---:|---:|---:|---:|"]
    for n, v in sorted(m.items(), key=lambda kv: (-kv[1]["Ca"] - kv[1]["Ce"], kv[0])):
        lineas.append("| `%s` | %d | %d | %.2f | %.2f | %.2f |" % (n, v["Ca"], v["Ce"], v["I"], v["A"], v["D"]))
    return "\n".join(lineas) + "\n"


def commit_actual():
    try:
        return subprocess.check_output(["git", "-C", RAIZ, "rev-parse", "--short", "HEAD"], text=True).strip()
    except Exception:
        return "sin-git"


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--dinamico", nargs="+", help="uno o más JSON de la sonda (semilla/herramientas/sonda_acoplamiento.gd)")
    p.add_argument("--con-pruebas", action="store_true", help="incluir semilla/pruebas")
    p.add_argument("--guardar", action="store_true", help="escribir el informe en investigacion/informes/")
    a = p.parse_args()

    gd, grupos, autoloads = analizar_gd(a.con_pruebas)
    rs = analizar_rust()
    dinamicas, nuevas, sonda = ({}, [], None)
    if a.dinamico:
        dinamicas, nuevas, sonda = leer_dinamico(a.dinamico, gd)

    abst_gd = defaultdict(int)
    tipos_gd = defaultdict(int)
    for u in gd.values():
        abst_gd[u["componente"]] += 1 if u["abstracto"] else 0
        tipos_gd[u["componente"]] += 1
    abst_rs = {k: u["abstracto_n"] for k, u in rs.items()}
    tipos_rs = {k: u["tipos"] for k, u in rs.items()}
    comp_gd = {u["componente"] for u in gd.values()}

    vistas = ["estatica", "oculta"] + (["dinamica"] if a.dinamico else [])
    resultado = {"fecha": datetime.date.today().isoformat(), "commit": commit_actual(), "gdscript": {}, "rust": {}}
    for v in vistas:
        resultado["gdscript"][v] = metricas(agrupar(gd, v, dinamicas), abst_gd, tipos_gd, comp_gd)
    archivos_est = {f: set(u["estatica"]) for f, u in gd.items()}
    archivos_oc = {f: set(u["estatica"]) | u["oculta"] for f, u in gd.items()}
    resultado["gdscript"]["archivos_estatica"] = metricas(archivos_est, {}, {}, gd.keys())
    resultado["gdscript"]["archivos_oculta"] = metricas(archivos_oc, {}, {}, gd.keys())
    resultado["rust"]["estatica"] = metricas({k: u["estatica"] for k, u in rs.items()}, abst_rs, tipos_rs, rs.keys())

    aristas_est = sum(len(u["estatica"]) for u in gd.values())
    aristas_oc = sum(len(u["oculta"]) for u in gd.values())
    usos_globales = sum(u["usos_globales"] for u in gd.values())
    por_nombre = sum(u["llamadas_por_nombre"] for u in gd.values())
    resultado["resumen"] = {
        "archivos_gd": len(gd), "lineas_gd": sum(u["lineas"] for u in gd.values()),
        "modulos_rs": len(rs), "lineas_rs": sum(u["lineas"] for u in rs.values()),
        "aristas_estaticas_gd": aristas_est, "aristas_ocultas_gd": aristas_oc,
        "proporcion_oculta": round(aristas_oc / max(1, aristas_est + aristas_oc), 3),
        "usos_de_globales_gd": usos_globales, "llamadas_por_nombre_gd": por_nombre,
        "grupos_de_nodos": grupos, "autoloads": autoloads,
        "aristas_dinamicas_nuevas": [list(n) for n in nuevas],
        "traits_rs": sum(abst_rs.values()), "tipos_rs": sum(tipos_rs.values()),
        "globales_rs": sum(u["usos_globales"] for u in rs.values()),
    }

    r = resultado["resumen"]
    md = ["# Informe de acoplamiento — %s (commit %s)" % (resultado["fecha"], resultado["commit"]), ""]
    md += ["Generado con `python3 investigacion/acoplamiento.py%s`. Métricas de Martin (2003) sobre el código real." % (
        " --dinamico ..." if a.dinamico else ""), ""]
    md += ["## Resumen", "",
           "- GDScript: **%d archivos**, %d líneas (%s). Rust: **%d módulos**, %d líneas." % (
               r["archivos_gd"], r["lineas_gd"], "con pruebas" if a.con_pruebas else "sin las pruebas",
               r["modulos_rs"], r["lineas_rs"]),
           "- Dependencias entre archivos GDScript: **%d declaradas** (preload/load/extends) y **%d ocultas** (objeto global, grupos, rutas absolutas): el **%.0f %%** del acoplamiento entre archivos no aparece en el grafo estático." % (
               r["aristas_estaticas_gd"], r["aristas_ocultas_gd"], 100 * r["proporcion_oculta"]),
           "- El objeto global `%s` (autoload: Singleton / Service Locator) se usa **%d veces**." % (
               ", ".join(autoloads), r["usos_de_globales_gd"]),
           "- Llamadas por nombre (`call`, `has_method`, `rpc`…): **%d** (dependencias que solo se ven al ejecutar)." % r["llamadas_por_nombre_gd"],
           "- Rust: **%d traits** de %d tipos; %d variables globales (`static`)." % (r["traits_rs"], r["tipos_rs"], r["globales_rs"]),
           ""]
    if a.dinamico:
        md += ["- Sonda dinámica: %d conexiones de señales registradas; **%d dependencias** entre archivos que solo aparecen al ejecutar." % (
            len(sonda.get("conexiones", [])), len(nuevas)), "", "  Escenario medido: " + sonda.get("descripcion", ""), ""]
    md += ["## GDScript por componente (carpetas)", ""]
    md.append(tabla("Vista estática (lo declarado)", resultado["gdscript"]["estatica"]))
    md.append(tabla("Vista con acoplamiento oculto", resultado["gdscript"]["oculta"],
                    "Incluye el objeto global, los grupos de nodos y las rutas absolutas."))
    if a.dinamico:
        md.append(tabla("Vista dinámica (con las señales registradas al ejecutar)", resultado["gdscript"]["dinamica"]))
    md += ["## GDScript por archivo: los más acoplados", "",
           "| Archivo | Ca | Ce | I (estática) | Ca | Ce | I (con oculto) |", "|---|---:|---:|---:|---:|---:|---:|"]
    est, oc = resultado["gdscript"]["archivos_estatica"], resultado["gdscript"]["archivos_oculta"]
    for f in sorted(gd, key=lambda f: -(oc[f]["Ca"] + oc[f]["Ce"]))[:15]:
        md.append("| `%s` | %d | %d | %.2f | %d | %d | %.2f |" % (f, est[f]["Ca"], est[f]["Ce"], est[f]["I"], oc[f]["Ca"], oc[f]["Ce"], oc[f]["I"]))
    md += ["", "## Rust por módulo", ""]
    md.append(tabla("Vista estática (use / crate::)", resultado["rust"]["estatica"]))
    if grupos:
        md += ["## Grupos de nodos (publicar/suscribir sin declararlo)", "", "| Grupo | Publican | Buscan |", "|---|---|---|"]
        for g, v in sorted(grupos.items()):
            md.append("| `%s` | %s | %s |" % (g, ", ".join("`%s`" % x for x in v["publican"]) or "—", ", ".join("`%s`" % x for x in v["buscan"]) or "—"))
        md.append("")
    if nuevas:
        md += ["## Dependencias que solo aparecen al ejecutar (señales)", "", "| Suscriptor | Publicador | Señal | Método |", "|---|---|---|---|"]
        for n in nuevas:
            md.append("| `%s` | `%s` | `%s` | `%s` |" % n)
        md.append("")
    md += ["## Límites de esta medición", "",
           "- GDScript no tiene interfaces; A se mide con `@abstract`, que la Semilla no usa: A = 0 en GDScript y D = 1 − I. "
           "Los puntos de extensión de la Semilla son **datos** (el `.seed`: reglas, eventos, recursos), no clases abstractas; "
           "la métrica A de Martin no los ve.",
           "- Las llamadas por nombre se cuentan pero no se convierten en aristas: a quién llaman solo se sabe ejecutando.",
           "- Las referencias sin tipo (`var editor: Node`, `var principal: Node`) tampoco son aristas estáticas: "
           "se ven en la vista dinámica solo si pasan por una señal.",
           "- El motor (Godot) y las bibliotecas de Rust no se miden: solo el código propio de la Semilla.",
           "- La vista dinámica depende de lo que se ejecutó (qué escenas y modos corrieron durante la sonda).", ""]
    texto = "\n".join(md)
    print(texto)
    if a.guardar:
        carpeta = os.path.join(RAIZ, "investigacion", "informes")
        os.makedirs(carpeta, exist_ok=True)
        base = os.path.join(carpeta, "%s-%s" % (resultado["fecha"], resultado["commit"]))
        open(base + ".md", "w", encoding="utf-8").write(texto)
        json.dump(resultado, open(base + ".json", "w", encoding="utf-8"), ensure_ascii=False, indent=1, default=sorted)
        print("Guardado: %s.md y .json" % os.path.relpath(base, RAIZ), file=sys.stderr)


if __name__ == "__main__":
    main()

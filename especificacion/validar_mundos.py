#!/usr/bin/env python3
"""Valida mundos .seed contra el esquema de la especificación (sin Godot).

Uso:
    python3 especificacion/validar_mundos.py                 # todos los mundos del repositorio
    python3 especificacion/validar_mundos.py mi_mundo.seed   # los que se indiquen

Necesita el paquete "jsonschema" (pip install jsonschema). Comprueba la
ESTRUCTURA (esquemas/mundo.schema.json); las reglas que cruzan secciones
están descritas en mundo.md y las comprueba el motor al cargar.
"""
import glob
import json
import os
import sys

import jsonschema

AQUI = os.path.dirname(os.path.abspath(__file__))
RAIZ = os.path.dirname(AQUI)


def main(rutas):
    with open(os.path.join(AQUI, "esquemas", "mundo.schema.json"), encoding="utf-8") as f:
        esquema = json.load(f)
    validador = jsonschema.Draft202012Validator(esquema)
    if not rutas:
        rutas = sorted(
            glob.glob(os.path.join(RAIZ, "semilla", "mundos", "*.seed"))
            + glob.glob(os.path.join(RAIZ, "semilla", "plantillas", "*.seed"))
            + glob.glob(os.path.join(RAIZ, "semilla", "pruebas", "generos", "*.seed"))
            + glob.glob(os.path.join(RAIZ, "semilla", "pruebas", "*.seed"))
        )
    fallos = 0
    for ruta in rutas:
        nombre = os.path.relpath(ruta, RAIZ)
        try:
            with open(ruta, encoding="utf-8") as f:
                mundo = json.load(f)
        except (OSError, json.JSONDecodeError) as e:
            print(f"  FALLO {nombre}: no se puede leer ({e})")
            fallos += 1
            continue
        errores = sorted(validador.iter_errors(mundo), key=lambda e: list(e.absolute_path))
        if errores:
            fallos += 1
            print(f"  FALLO {nombre}:")
            for e in errores[:10]:
                donde = "/".join(str(p) for p in e.absolute_path) or "(raíz)"
                print(f"          {donde}: {e.message}")
        else:
            print(f"  OK    {nombre}")
    print(f"RESULTADO: {'TODO BIEN' if fallos == 0 else 'HAY FALLOS'} ({fallos} fallos, {len(rutas)} mundos)")
    return fallos


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))

#!/usr/bin/env python3
"""Comprueba que el esquema de mundos RECHAZA estructuras mal hechas (sin Godot).

Uso: python3 especificacion/probar_esquema.py   (necesita "jsonschema")
"""
import copy
import json
import os
import sys

import jsonschema

AQUI = os.path.dirname(os.path.abspath(__file__))
BASE = {"formato": "semilla-mundo", "version": 2, "nombre": "Prueba", "bloques": [{"pos": [0, 0, 0], "tam": [1, 1, 1]}]}


def con(**cambios):
    m = copy.deepcopy(BASE)
    m.update(cambios)
    return m


CASOS = [
    # (descripción, mundo, debe_ser_valido)
    ("el mundo mínimo es válido", BASE, True),
    ("falta 'formato'", {k: v for k, v in BASE.items() if k != "formato"}, False),
    ("otro 'formato'", con(formato="otra-cosa"), False),
    ("una versión que no existe", con(version=3), False),
    ("una posición con 2 números", con(bloques=[{"pos": [0, 0], "tam": [1, 1, 1]}]), False),
    ("un color mal escrito", con(bloques=[{"pos": [0, 0, 0], "tam": [1, 1, 1], "color": "rojo"}]), False),
    ("demasiados bloques", con(bloques=[{"pos": [0, 0, 0], "tam": [1, 1, 1]}] * 5001), False),
    ("reglas sin 'vida'", con(reglas={"estadisticas": {"mana": {}}}), False),
    ("una clave desconocida en 'reglas'", con(reglas={"inventada": 1}), False),
    ("una ranura llamada 'consumible'", con(reglas={"ranuras": ["consumible"]}), False),
    ("una habilidad con tecla 1", con(reglas={"habilidades": {"x": {"tecla": 1}}}), False),
    ("un disparador que no existe", con(eventos=[{"cuando": "volar", "hacer": [{"mensaje": "x"}]}]), False),
    ("un evento sin acciones", con(eventos=[{"cuando": "inicio", "hacer": []}]), False),
    ("una acción con dos órdenes", con(eventos=[{"cuando": "inicio", "hacer": [{"mensaje": "a", "esperar": 1}]}]), False),
    ("una acción desconocida", con(eventos=[{"cuando": "inicio", "hacer": [{"volar": 1}]}]), False),
    ("un logro sin nombre", con(eventos=[{"cuando": "entrar_mundo", "hacer": [{"logro": "x"}]}]), False),
    ("una espera demasiado larga", con(eventos=[{"cuando": "inicio", "hacer": [{"esperar": 999}]}]), False),
    ("un recurso fuera de la carpeta", con(recursos={"x": {"tipo": "modelo", "archivo": "../x.glb"}}), False),
    ("un tipo de recurso que no existe", con(recursos={"x": {"tipo": "video", "archivo": "x.mp4"}}), False),
    ("una zona sin radio ni tamaño", con(zonas={"z": {"centro": [0, 0, 0]}}), False),
    ("un evento completo bien escrito", con(variables={"n": 0}, zonas={"z": {"centro": [0, 0, 0], "radio": 2}}, eventos=[
        {"cuando": "entrar_zona", "zona": "z", "si": "mundo.n < 3", "una_vez_por_jugador": True, "hacer": [
            {"variable": "n", "valor": "mundo.n + 1"}, {"mensaje": "Hola {jugador}", "a": "todos"},
            {"mover_bloque": "puerta", "a": [0, 3, 0], "duracion": 2}, {"logro": "l", "nombre": "Logro"}]}]), True),
]


def main():
    with open(os.path.join(AQUI, "esquemas", "mundo.schema.json"), encoding="utf-8") as f:
        validador = jsonschema.Draft202012Validator(json.load(f))
    fallos = 0
    for descripcion, mundo, valido in CASOS:
        es_valido = validador.is_valid(mundo)
        bien = es_valido == valido
        if not bien:
            fallos += 1
        texto = descripcion if valido else "se rechaza: " + descripcion
        print(f"  {'OK   ' if bien else 'FALLO'} {texto}")
    print(f"RESULTADO: {'TODO BIEN' if fallos == 0 else 'HAY FALLOS'} ({fallos} fallos)")
    return fallos


if __name__ == "__main__":
    sys.exit(main())

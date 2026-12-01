#!/usr/bin/env python3
"""Pruebas del medidor de acoplamiento: las fórmulas de Martin y la lectura del código."""
import importlib.util
import json
import os
import sys
import tempfile

AQUI = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("acoplamiento", os.path.join(AQUI, "acoplamiento.py"))
ac = importlib.util.module_from_spec(spec)
spec.loader.exec_module(ac)
fallos = 0


def comprobar(condicion, texto):
    global fallos
    print(("  OK    " if condicion else "  FALLO ") + texto)
    fallos += 0 if condicion else 1


# Un grafo pequeño: A -> B, A -> C, B -> C. C es estable y abstracto; A, inestable y concreto.
m = ac.metricas({"A": {"B", "C"}, "B": {"C"}, "C": set()}, {"C": 1}, {"A": 1, "B": 1, "C": 1}, ["A", "B", "C"])
comprobar(m["A"] == {"Ca": 0, "Ce": 2, "I": 1.0, "A": 0.0, "D": 0.0}, "A: Ce=2, I=1, en la secuencia principal (D=0)")
comprobar(m["B"]["Ca"] == 1 and m["B"]["Ce"] == 1 and m["B"]["I"] == 0.5 and m["B"]["D"] == 0.5, "B: I=0,5, D=0,5")
comprobar(m["C"] == {"Ca": 2, "Ce": 0, "I": 0.0, "A": 1.0, "D": 0.0}, "C: estable y abstracto, D=0")
comprobar(ac.metricas({"X": set()}, {}, {}, ["X"])["X"]["I"] == 0.0, "un componente aislado tiene I=0 (sin dividir por cero)")

# El código real: el analizador encuentra el objeto global y las dependencias declaradas.
gd, grupos, autoloads = ac.analizar_gd(False)
comprobar(autoloads.get("Red") == "red/red.gd", "lee el autoload Red de project.godot")
comprobar("core/mundo.gd" in gd["cliente/main.gd"]["estatica"], "main.gd declara (preload) core/mundo.gd")
comprobar("red/red.gd" in gd["cliente/main.gd"]["oculta"], "main.gd usa el global Red sin declararlo (acoplamiento oculto)")
comprobar("mundo_actual" in grupos, "encuentra el grupo de nodos «mundo_actual»")
comprobar(not any(f.startswith("pruebas/") for f in gd), "sin --con-pruebas no mide el código de pruebas")
rs = ac.analizar_rust()
comprobar("rs/cardinal::fisica" in rs["rs/cardinal::juego"]["estatica"], "juego.rs depende de fisica.rs (use crate::)")
comprobar("rs/cardinal::red" in rs["rs/cardinal::main"]["estatica"], "main.rs depende de sus módulos aunque no escriba «crate::»")

# La vista dinámica: una conexión que no está en el código se cuenta como nueva.
with tempfile.NamedTemporaryFile("w", suffix=".json", delete=False) as f:
    json.dump({"descripcion": "prueba", "conexiones": [
        {"emisor": "res://core/jugador.gd", "senal": "murio", "receptor": "res://red/protocolo.gd", "metodo": "x"},
        {"emisor": "Timer", "senal": "timeout", "receptor": "res://red/protocolo.gd", "metodo": "y"}]}, f)
dinamicas, nuevas, _ = ac.leer_dinamico([f.name], gd)
os.unlink(f.name)
comprobar(dinamicas.get("red/protocolo.gd") == {"core/jugador.gd"}, "el suscriptor depende del publicador; los nodos del motor no cuentan")
comprobar(len(nuevas) == 1, "esa dependencia solo aparece al ejecutar")

print("RESULTADO: %s (%d fallos)" % ("TODO BIEN" if fallos == 0 else "HAY FALLOS", fallos))
sys.exit(1 if fallos else 0)

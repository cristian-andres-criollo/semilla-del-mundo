#!/usr/bin/env python3
"""Genera especificacion/casos_wasm.json: los casos compartidos del intérprete de WebAssembly
(especificacion/wasm.md) que prueban igual semilla/core/wasm.gd (Godot) y servidor/cardinal/src/wasm.rs.

Cada módulo se escribe en WAT y se ensambla con wasmtime; los resultados esperados los da wasmtime (la
implementación de referencia de WebAssembly), salvo los límites propios de la Semilla (pila de 200 llamadas,
pasos), que se anotan a mano. Los «pasos» anotados se cuentan a mano según la regla de wasm.md.

Uso (solo para regenerar; el JSON ya está en el repositorio):
    pip install wasmtime
    python3 especificacion/generar_casos_wasm.py
"""
import json
import math
import os
import random
import struct

import wasmtime

AQUI = os.path.dirname(os.path.abspath(__file__))
MAX_TEXTO = 300


def mostrar(tipo, v, arg=False):
    """Un valor como texto: "i32:-5", "i64:7", "f32:0x3fc00000", "f64:0x3ff8000000000000", "f64:nan".
    Los argumentos llevan siempre los bits (un NaN, los del NaN de siempre)."""
    if tipo == "i32":
        return "i32:%d" % v
    if tipo == "i64":
        return "i64:%d" % v
    if math.isnan(v) and arg:
        return "f32:0x7fc00000" if tipo == "f32" else "f64:0x7ff8000000000000"
    if math.isnan(v):
        return tipo + ":nan"
    if tipo == "f32":
        return "f32:0x%08x" % struct.unpack("<I", struct.pack("<f", v))[0]
    return "f64:0x%016x" % struct.unpack("<Q", struct.pack("<d", v))[0]


def valor(texto):
    tipo, v = texto.split(":")
    if tipo in ("i32", "i64"):
        return int(v)
    if tipo == "f32":
        return struct.unpack("<f", struct.pack("<I", int(v, 16)))[0]
    return struct.unpack("<d", struct.pack("<Q", int(v, 16)))[0]


def nombre_tipo(t):
    return str(t)


class Fuera(Exception):
    pass


FIRMAS = {
    "mensaje": ("ii", ""), "mensaje_todos": ("ii", ""), "anunciar": ("ii", ""), "anunciar_todos": ("ii", ""),
    "leer": ("ii", "F"), "cambiar": ("iiF", ""), "sumar_puntos": ("F", ""), "dar_objeto": ("iii", ""),
    "registrar": ("ii", ""),
}
LETRA = {"i": wasmtime.ValType.i32(), "I": wasmtime.ValType.i64(), "f": wasmtime.ValType.f32(), "F": wasmtime.ValType.f64()}


class Servidor:
    """Las funciones del servidor, como las hace la Semilla."""

    def __init__(self, store):
        self.store = store
        self.memoria = None
        self.variables = {}
        self.pedidos = []

    def texto(self, ptr, largo):
        ptr &= 0xFFFFFFFF
        largo &= 0xFFFFFFFF
        if self.memoria is None or largo > MAX_TEXTO or ptr + largo > self.memoria.data_len(self.caller):
            raise Fuera()
        return bytes(self.memoria.read(self.caller, ptr, ptr + largo)).decode("utf-8", "replace")

    def funcion(self, nombre):
        def f(caller, *a):
            self.caller = caller
            self.memoria = caller.get("memory")
            return g(*a)

        def g(*a):
            if nombre in ("mensaje", "mensaje_todos"):
                self.pedidos.append(["mensaje", self.texto(a[0], a[1]), nombre == "mensaje_todos"])
            elif nombre in ("anunciar", "anunciar_todos"):
                self.pedidos.append(["anunciar", self.texto(a[0], a[1]), nombre == "anunciar_todos"])
            elif nombre == "leer":
                return float(self.variables.get(self.texto(a[0], a[1]), 0.0))
            elif nombre == "cambiar":
                n = self.texto(a[0], a[1])
                self.variables[n] = a[2]
                self.pedidos.append(["cambiar", n, a[2]])
            elif nombre == "sumar_puntos":
                self.pedidos.append(["sumar_puntos", a[0]])
            elif nombre == "dar_objeto":
                c = a[2] if a[2] < 2**31 else a[2] - 2**32
                self.pedidos.append(["dar_objeto", self.texto(a[0], a[1]), max(1, min(99, c))])
            else:
                self.pedidos.append(["registrar", self.texto(a[0], a[1])])
            return None
        return f


TRAMPAS = [
    ("integer divide by zero", "división por cero"),
    ("invalid conversion to integer", "conversión de un número que no es un número"),
    ("out of bounds memory access", "acceso fuera de la memoria"),
    ("unreachable", "se llegó a 'unreachable'"),
    ("uninitialized element", "llamada a un elemento de la tabla que no existe"),
    ("undefined element", "llamada a un elemento de la tabla que no existe"),
    ("indirect call type mismatch", "llamada indirecta con otra firma"),
    ("all fuel consumed", "demasiados pasos"),
    ("call stack exhausted", "se llenó la pila"),
]


def trampa(e, funcion):
    texto = str(e)
    if "Fuera" in texto:
        return "texto fuera de la memoria"
    if "integer overflow" in texto:
        return "el número no cabe en el entero" if "trunc" in funcion else "desbordamiento al dividir"
    for clave, nuestro in TRAMPAS:
        if clave in texto:
            return nuestro
    raise RuntimeError("trampa sin traducir: " + texto)


def ejecutar(b, llamadas, inicio=False):
    """Instancia el módulo `b` con las funciones del servidor y hace las llamadas en orden."""
    config = wasmtime.Config()
    config.consume_fuel = True
    motor = wasmtime.Engine(config)
    store = wasmtime.Store(motor)
    store.set_fuel(10**9)
    modulo = wasmtime.Module(motor, bytes(b))
    srv = Servidor(store)
    importaciones = []
    for imp in modulo.imports:
        p, r = FIRMAS[imp.name]
        tipo = wasmtime.FuncType([LETRA[c] for c in p], [LETRA[c] for c in r])
        importaciones.append(wasmtime.Func(store, tipo, srv.funcion(imp.name), access_caller=True))
    caso = {"wasm": bytes(b).hex()}
    instancia = wasmtime.Instance(store, modulo, importaciones)
    exp = instancia.exports(store)
    if inicio:
        caso["pedidos_inicio"] = srv.pedidos
    hechas = []
    for ll in llamadas:
        nombre, args = ll["funcion"], ll.get("args", [])
        srv.variables = dict(ll.get("variables", {}))
        srv.pedidos = []
        f = exp[nombre]
        r = {"funcion": nombre, "args": args}
        if "variables" in ll:
            r["variables"] = ll["variables"]
        store.set_fuel(10**9)
        try:
            salida = f(store, *[valor(a) for a in args])
            tipos = [nombre_tipo(t) for t in f.type(store).results]
            if salida is None:
                salida = []
            elif not isinstance(salida, (list, tuple)):
                salida = [salida]
            r["resultado"] = [mostrar(t, v) for t, v in zip(tipos, salida)]
        except Fuera:
            r["trampa"] = "texto fuera de la memoria"
        except (wasmtime.Trap, wasmtime.WasmtimeError) as e:
            r["trampa"] = trampa(e, nombre)
        if "trampa" in ll:  # los límites de la Semilla (anotados a mano)
            r.pop("resultado", None)
            r["trampa"] = ll["trampa"]
        if "pasos" in ll:
            r["pasos"] = ll["pasos"]
        if srv.pedidos or "pedidos" in ll:
            r["pedidos"] = srv.pedidos
        hechas.append(r)
    caso["llamadas"] = hechas
    return caso


azar = random.Random(20261216)


def f32(x):
    return struct.unpack("<f", struct.pack("<f", x))[0] if math.isfinite(x) and abs(x) < 3.4e38 else x


I32 = [0, 1, -1, 2, 7, -7, 31, 32, 33, 100, -100, 0x7FFFFFFF, -0x80000000, 0x12345678, -0x12345678, 0xFFFF, 255]
I64 = [0, 1, -1, 2, 7, -7, 63, 64, 65, 1000, -1000, 2**63 - 1, -2**63, 0x123456789ABCDEF0, 0xF23456789ABCDEF0 - 2**64, 2**32, -2**32, 2**31,
       2**53 + 1, -(2**53 + 1), 2**62 + 2**40 + 1]
F64 = [0.0, -0.0, 1.0, -1.0, 0.5, -0.5, 1.5, 2.5, -2.5, 3.7, -3.7, 1e10, -1e10, 2147483647.5, 4294967295.9, -2147483648.9,
       9.3e18, 1.8e19, 1e300, -1e300, 5e-324, math.inf, -math.inf, math.nan, 123456789.123, 0.1, 1e-7, 16777217.0]
F32 = [f32(x) for x in [0.0, -0.0, 1.0, -1.0, 0.5, -0.5, 1.5, 2.5, -2.5, 3.7, -3.7, 1e10, -1e10, 2147483520.0,
                        4294967040.0, -2147483648.0, 9.2e18, 1.8e19, 3e38, math.inf, -math.inf, math.nan, 0.1, 1e-40,
                        16777217.0]]
for _ in range(8):
    I32.append(azar.randint(-2**31, 2**31 - 1))
    I64.append(azar.randint(-2**63, 2**63 - 1))
    F64.append(azar.uniform(-1e6, 1e6))
    F32.append(f32(azar.uniform(-1e4, 1e4)))

VALORES = {"i32": I32, "i64": I64, "f32": F32, "f64": F64}
LETRAS = {"i": "i32", "I": "i64", "f": "f32", "F": "f64"}

OPERACIONES = {}
for o in "eqz:i:i eq ne lt_s lt_u gt_s gt_u le_s le_u ge_s ge_u".split():
    pass
for pre, t in (("i32", "i"), ("i64", "I")):
    OPERACIONES[pre + ".eqz"] = t + ":i"
    for o in "eq ne lt_s lt_u gt_s gt_u le_s le_u ge_s ge_u".split():
        OPERACIONES["%s.%s" % (pre, o)] = t + t + ":i"
for pre, t in (("f32", "f"), ("f64", "F")):
    for o in "eq ne lt gt le ge".split():
        OPERACIONES["%s.%s" % (pre, o)] = t + t + ":i"
for pre, t in (("i32", "i"), ("i64", "I")):
    for o in "clz ctz popcnt".split():
        OPERACIONES["%s.%s" % (pre, o)] = t + ":" + t
    for o in "add sub mul div_s div_u rem_s rem_u and or xor shl shr_s shr_u rotl rotr".split():
        OPERACIONES["%s.%s" % (pre, o)] = t + t + ":" + t
for pre, t in (("f32", "f"), ("f64", "F")):
    for o in "abs neg ceil floor trunc nearest sqrt".split():
        OPERACIONES["%s.%s" % (pre, o)] = t + ":" + t
    for o in "add sub mul div min max copysign".split():
        OPERACIONES["%s.%s" % (pre, o)] = t + t + ":" + t
OPERACIONES.update({
    "i32.wrap_i64": "I:i", "i32.trunc_f32_s": "f:i", "i32.trunc_f32_u": "f:i", "i32.trunc_f64_s": "F:i",
    "i32.trunc_f64_u": "F:i", "i64.extend_i32_s": "i:I", "i64.extend_i32_u": "i:I", "i64.trunc_f32_s": "f:I",
    "i64.trunc_f32_u": "f:I", "i64.trunc_f64_s": "F:I", "i64.trunc_f64_u": "F:I", "f32.convert_i32_s": "i:f",
    "f32.convert_i32_u": "i:f", "f32.convert_i64_s": "I:f", "f32.convert_i64_u": "I:f", "f32.demote_f64": "F:f",
    "f64.convert_i32_s": "i:F", "f64.convert_i32_u": "i:F", "f64.convert_i64_s": "I:F", "f64.convert_i64_u": "I:F",
    "f64.promote_f32": "f:F", "i32.reinterpret_f32": "f:i", "i64.reinterpret_f64": "F:I",
    "f32.reinterpret_i32": "i:f", "f64.reinterpret_i64": "I:F",
    "i32.extend8_s": "i:i", "i32.extend16_s": "i:i", "i64.extend8_s": "I:I", "i64.extend16_s": "I:I",
    "i64.extend32_s": "I:I",
    "i32.trunc_sat_f32_s": "f:i", "i32.trunc_sat_f32_u": "f:i", "i32.trunc_sat_f64_s": "F:i",
    "i32.trunc_sat_f64_u": "F:i", "i64.trunc_sat_f32_s": "f:I", "i64.trunc_sat_f32_u": "f:I",
    "i64.trunc_sat_f64_s": "F:I", "i64.trunc_sat_f64_u": "F:I",
})


def casos_numericos():
    funciones, llamadas = [], []
    for op, firma in OPERACIONES.items():
        p, r = firma.split(":")
        tipos = [LETRAS[c] for c in p]
        cuerpo = " ".join("local.get %d" % i for i in range(len(p)))
        funciones.append('(func (export "%s") (param %s) (result %s) %s %s)' % (op, " ".join(tipos), LETRAS[r], cuerpo, op))
        if len(p) == 1:
            combinaciones = [(a,) for a in VALORES[tipos[0]]]
        else:
            combinaciones = [(a, b) for a in VALORES[tipos[0]] for b in VALORES[tipos[1]]]
            azar.shuffle(combinaciones)
            combinaciones = combinaciones[:40]
        for c in combinaciones:
            if "reinterpret" in op and any(isinstance(x, float) and math.isnan(x) for x in c):
                continue  # los bits de un NaN no son iguales en todas partes
            llamadas.append({"funcion": op, "args": [mostrar(t, x, True) for t, x in zip(tipos, c)]})
    return ejecutar(wasmtime.wat2wasm("(module %s)" % "\n".join(funciones)), llamadas)


MODULOS = []


def agregar(nombre, wat, llamadas, inicio=False):
    MODULOS.append({"nombre": nombre, **ejecutar(wasmtime.wat2wasm(wat), llamadas, inicio)})


def error_de_carga(nombre, wat_o_bytes, error):
    b = wat_o_bytes if isinstance(wat_o_bytes, (bytes, bytearray)) else wasmtime.wat2wasm(wat_o_bytes)
    MODULOS.append({"nombre": nombre, "wasm": bytes(b).hex(), "error": error})


def generar():
    MODULOS.append({"nombre": "instrucciones numéricas", **casos_numericos()})

    agregar("constante y pasos", '(module (func (export "cuatro") (result i32) i32.const 4))',
            [{"funcion": "cuatro", "pasos": 2}])

    agregar("bloques, bucles y saltos", '''(module
      (func (export "suma") (param $n i32) (result i32) (local $s i32)
        block $fuera
          loop $vuelta
            local.get $n
            i32.eqz
            br_if $fuera
            local.get $s
            local.get $n
            i32.add
            local.set $s
            local.get $n
            i32.const 1
            i32.sub
            local.set $n
            br $vuelta
          end
        end
        local.get $s)
      (func (export "signo") (param i32) (result i32)
        local.get 0
        i32.const 0
        i32.lt_s
        if (result i32) i32.const -1 else local.get 0 i32.eqz if (result i32) i32.const 0 else i32.const 1 end end)
      (func (export "si_sin_else") (param i32) (result i32) (local i32)
        i32.const 5 local.set 1
        local.get 0 if i32.const 9 local.set 1 end
        local.get 1)
      (func (export "tabla") (param i32) (result i32)
        block block block block
          local.get 0
          br_table 0 1 2 3
        end i32.const 10 return
        end i32.const 20 return
        end i32.const 30 return
        end i32.const 40)
      (func (export "dos_resultados") (param i32 i32) (result i32 i32)
        local.get 1 local.get 0)
      (func (export "bloque_con_parametros") (param i32) (result i32)
        local.get 0
        block (param i32) (result i32) i32.const 3 i32.mul end)
      (func (export "select") (param i32) (result i64)
        i64.const 7 i64.const 8 local.get 0 select)
      (func (export "inalcanzable") (result i32)
        block (result i32) i32.const 1 br 0 unreachable end))''',
            # suma(3): block y loop (2) + 3 vueltas de 12 + salida (local.get, i32.eqz, br_if) + local.get + end = 43
            # signo(0): 3 + if + else + local.get, i32.eqz + if + else + i32.const + end + end + end = 11
            [{"funcion": "suma", "args": ["i32:3"], "pasos": 43}, {"funcion": "suma", "args": ["i32:1000"]},
             {"funcion": "signo", "args": ["i32:-4"]}, {"funcion": "signo", "args": ["i32:0"], "pasos": 11},
             {"funcion": "signo", "args": ["i32:12"]},
             {"funcion": "si_sin_else", "args": ["i32:0"]}, {"funcion": "si_sin_else", "args": ["i32:1"]},
             *[{"funcion": "tabla", "args": ["i32:%d" % i]} for i in (0, 1, 2, 3, 4, 99, -1)],
             {"funcion": "dos_resultados", "args": ["i32:1", "i32:2"]},
             {"funcion": "bloque_con_parametros", "args": ["i32:14"]},
             {"funcion": "select", "args": ["i32:1"]}, {"funcion": "select", "args": ["i32:0"]},
             {"funcion": "inalcanzable"}])

    agregar("llamadas, recursión y tabla", '''(module
      (type $u (func (param i32) (result i32)))
      (table 4 funcref)
      (elem (i32.const 0) $doble $fact)
      (func $doble (type $u) local.get 0 i32.const 2 i32.mul)
      (func $fact (export "fact") (type $u)
        local.get 0 i32.const 2 i32.lt_s
        if (result i32) i32.const 1 else local.get 0 local.get 0 i32.const 1 i32.sub call $fact i32.mul end)
      (func $fib (export "fib") (param i64) (result i64)
        local.get 0 i64.const 2 i64.lt_s
        if (result i64) local.get 0
        else local.get 0 i64.const 1 i64.sub call $fib local.get 0 i64.const 2 i64.sub call $fib i64.add end)
      (func (export "indirecta") (param i32 i32) (result i32)
        local.get 1 local.get 0 call_indirect (type $u))
      (func (export "otra_firma") (result i32)
        i32.const 0 call_indirect (result i32))
      (func $hondo (export "hondo") (param i32) (result i32)
        local.get 0 i32.eqz if (result i32) i32.const 0 else local.get 0 i32.const 1 i32.sub call $hondo i32.const 1 i32.add end))''',
            [{"funcion": "fact", "args": ["i32:10"]}, {"funcion": "fact", "args": ["i32:13"]},
             {"funcion": "fib", "args": ["i64:15"]},
             {"funcion": "indirecta", "args": ["i32:0", "i32:21"]}, {"funcion": "indirecta", "args": ["i32:1", "i32:5"]},
             {"funcion": "indirecta", "args": ["i32:2", "i32:5"]}, {"funcion": "indirecta", "args": ["i32:9", "i32:5"]},
             {"funcion": "otra_firma"},
             {"funcion": "hondo", "args": ["i32:150"]},
             {"funcion": "hondo", "args": ["i32:250"], "trampa": "se llenó la pila"},
             {"funcion": "fib", "args": ["i64:30"], "trampa": "demasiados pasos"}])

    agregar("memoria", '''(module
      (memory 1 3)
      (data (i32.const 16) "Semilla")
      (global $g (mut i32) (i32.const 40))
      (global $fijo i64 (i64.const -9))
      (func (export "leer8") (param i32) (result i32) local.get 0 i32.load8_u)
      (func (export "leer8s") (param i32) (result i32) local.get 0 i32.load8_s offset=1)
      (func (export "escribir_y_leer") (param i32 i64) (result i64 i32 i32)
        local.get 0 local.get 1 i64.store
        local.get 0 i64.load
        local.get 0 i32.load16_s offset=2
        local.get 0 i32.load16_u offset=6)
      (func (export "f64") (param f64) (result f64)
        i32.const 100 local.get 0 f64.store i32.const 100 f64.load)
      (func (export "f32") (param f32) (result f32 i64)
        i32.const 200 local.get 0 f32.store i32.const 200 f32.load i32.const 200 i64.load32_u)
      (func (export "crecer") (param i32) (result i32 i32) local.get 0 memory.grow memory.size)
      (func (export "copiar_y_llenar") (result i64)
        i32.const 300 i32.const 16 i32.const 7 memory.copy
        i32.const 302 i32.const 33 i32.const 2 memory.fill
        i32.const 300 i64.load)
      (func (export "global") (result i32 i64)
        global.get $g i32.const 2 i32.add global.set $g global.get $g global.get $fijo))''',
            [{"funcion": "leer8", "args": ["i32:16"]}, {"funcion": "leer8s", "args": ["i32:16"]},
             {"funcion": "leer8", "args": ["i32:65535"]}, {"funcion": "leer8", "args": ["i32:65536"]},
             {"funcion": "leer8", "args": ["i32:-1"]},
             {"funcion": "escribir_y_leer", "args": ["i32:8", "i64:-81985529216486896"]},
             {"funcion": "escribir_y_leer", "args": ["i32:65530", "i64:1"]},
             {"funcion": "f64", "args": ["f64:0x400921fb54442d18"]}, {"funcion": "f32", "args": ["f32:0xc0490fdb"]},
             {"funcion": "crecer", "args": ["i32:1"]}, {"funcion": "crecer", "args": ["i32:1"]},
             {"funcion": "crecer", "args": ["i32:1"]}, {"funcion": "crecer", "args": ["i32:0"]},
             {"funcion": "leer8", "args": ["i32:196607"]},
             {"funcion": "copiar_y_llenar"}, {"funcion": "global"}, {"funcion": "global"}])

    agregar("funciones del servidor", '''(module
      (import "semilla" "mensaje" (func $mensaje (param i32 i32)))
      (import "semilla" "mensaje_todos" (func $todos (param i32 i32)))
      (import "semilla" "anunciar" (func $anunciar (param i32 i32)))
      (import "semilla" "leer" (func $leer (param i32 i32) (result f64)))
      (import "semilla" "cambiar" (func $cambiar (param i32 i32 f64)))
      (import "semilla" "sumar_puntos" (func $puntos (param f64)))
      (import "semilla" "dar_objeto" (func $dar (param i32 i32 i32)))
      (import "semilla" "registrar" (func $registrar (param i32 i32)))
      (memory (export "memory") 1)
      (data (i32.const 0) "¡Hola!")
      (data (i32.const 32) "mundo.oro")
      (data (i32.const 48) "pocion")
      (data (i32.const 64) "Ronda nueva")
      (global $veces (mut i32) (i32.const 0))
      (func $start i32.const 64 i32.const 11 call $registrar)
      (start $start)
      (func (export "saludar") i32.const 0 i32.const 7 call $mensaje i32.const 64 i32.const 11 call $todos
        i32.const 64 i32.const 5 call $anunciar)
      (func (export "oro") (result f64)
        i32.const 32 i32.const 9 call $leer drop
        i32.const 32 i32.const 9 i32.const 32 i32.const 9 call $leer f64.const 10 f64.add call $cambiar
        i32.const 32 i32.const 9 call $leer)
      (func (export "premio") (param f64)
        local.get 0 call $puntos i32.const 48 i32.const 6 i32.const 3 call $dar
        i32.const 48 i32.const 6 i32.const 500 call $dar)
      (func (export "contar") (result i32) global.get $veces i32.const 1 i32.add global.set $veces global.get $veces)
      (func (export "texto_fuera") i32.const 65530 i32.const 10 call $mensaje)
      (func (export "texto_largo") i32.const 0 i32.const 301 call $mensaje))''',
            [{"funcion": "saludar"}, {"funcion": "oro", "variables": {"mundo.oro": 5}},
             {"funcion": "oro", "variables": {}}, {"funcion": "premio", "args": ["f64:0x4000000000000000"]},
             {"funcion": "contar"}, {"funcion": "contar"}, {"funcion": "texto_fuera", "pedidos": []},
             {"funcion": "texto_largo", "pedidos": []}], inicio=True)

    agregar("trampas", '''(module
      (memory 1)
      (func (export "inalcanzable") unreachable)
      (func (export "para_siempre") loop br 0 end)
      (func (export "fuera") (result i32) i32.const 65533 i32.load))''',
            [{"funcion": "inalcanzable"}, {"funcion": "para_siempre", "trampa": "demasiados pasos"},
             {"funcion": "fuera"}])

    # Un módulo de verdad, compilado desde Rust (wasm_ejemplo/): ver especificacion/wasm.md.
    with open(os.path.join(AQUI, "wasm_ejemplo", "ejemplo.wasm"), "rb") as f:
        b = f.read()
    MODULOS.append({"nombre": "compilado desde Rust", **ejecutar(b, [
        {"funcion": "fib", "args": ["f64:0x4034000000000000"]},
        {"funcion": "primos", "args": ["i32:1000"]}, {"funcion": "primos", "args": ["i32:100"]},
        {"funcion": "saludo", "variables": {"jugador.nivel": 7, "mundo.saludos": 2}}])})

    error_de_carga("no es WebAssembly", b"\x00asx\x01\x00\x00\x00", "no es un módulo WebAssembly (versión 1)")
    error_de_carga("cortado", wasmtime.wat2wasm('(module (func (export "f") (result i32) i32.const 4))')[:-3],
                   "el módulo está cortado o mal escrito")
    error_de_carga("importa algo ajeno", '(module (import "env" "abrir" (func)))',
                   "importa 'env.abrir', que no es una función del servidor")
    error_de_carga("importa con otra firma", '(module (import "semilla" "leer" (func (param i32 i32) (result i32))))',
                   "importa 'semilla.leer' con otra firma")
    error_de_carga("importa memoria", '(module (import "semilla" "memoria" (memory 1)))',
                   "importa 'semilla.memoria', que no es una función del servidor")
    error_de_carga("demasiada memoria", '(module (memory 33))', "pide más memoria que la permitida (32 páginas, 2 MB)")
    error_de_carga("SIMD", '(module (func (result v128) v128.const i32x4 1 2 3 4))',
                   "usa algo de WebAssembly que no se acepta (tipo 0x7b)")
    error_de_carga("instrucción que no se acepta", '(module (table 1 funcref) (func (result i32) table.size 0))',
                   "la función 0 usa una instrucción que no se acepta (0xfc 10)")
    error_de_carga("start que falla", '(module (func $s unreachable) (start $s))', "al empezar: se llegó a 'unreachable'")
    # Tipos que no cuadran: a mano (wat2wasm no deja escribirlo): devuelve un i64 donde va un i32.
    error_de_carga("tipos que no cuadran", bytes.fromhex("0061736d0100000001050160000" "17f030201000a0601040042010b"),
                   "la función 0 no es válida: la pila no tiene los tipos esperados")

    salida = {
        "_explicacion": "Casos compartidos del intérprete de WebAssembly (especificacion/wasm.md), generados por "
                        "generar_casos_wasm.py con wasmtime como referencia. Los prueban semilla/pruebas/prueba_wasm.gd "
                        "y cargo test (wasm.rs). Cada módulo se carga una vez y sus llamadas se hacen en orden; 'pasos' "
                        "y los límites de la Semilla se anotan a mano.",
        "modulos": MODULOS,
    }
    with open(os.path.join(AQUI, "casos_wasm.json"), "w") as f:
        json.dump(salida, f, ensure_ascii=False, indent=0)
        f.write("\n")
    total = sum(len(m.get("llamadas", [])) for m in MODULOS)
    print("casos_wasm.json: %d módulos, %d llamadas" % (len(MODULOS), total))


if __name__ == "__main__":
    generar()

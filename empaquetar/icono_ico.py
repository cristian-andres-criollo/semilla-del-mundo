#!/usr/bin/env python3
"""Arma un .ico (Windows) con PNG dentro, a partir de PNG de varios tamaños.

    python3 icono_ico.py salida.ico icono-16.png icono-32.png icono-48.png icono-256.png
"""
import struct
import sys


def tamano_png(datos):
    if datos[:8] != b"\x89PNG\r\n\x1a\n":
        raise SystemExit("no es un PNG")
    return struct.unpack(">II", datos[16:24])


def main():
    salida, pngs = sys.argv[1], [open(p, "rb").read() for p in sys.argv[2:]]
    cabecera = struct.pack("<HHH", 0, 1, len(pngs))
    entradas, cuerpo = b"", b""
    desplazamiento = 6 + 16 * len(pngs)
    for datos in pngs:
        ancho, alto = tamano_png(datos)
        entradas += struct.pack("<BBBBHHII", ancho % 256, alto % 256, 0, 0, 1, 32, len(datos), desplazamiento + len(cuerpo))
        cuerpo += datos
    with open(salida, "wb") as f:
        f.write(cabecera + entradas + cuerpo)
    print(f"Icono {salida}: {len(pngs)} tamaños")


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
"""Un Ollama falso para las pruebas, sin Godot ni bibliotecas extra.

    python3 ollama_falso.py --puerto=7986

Responde a /api/generate (calentar el modelo) y a /api/chat: si se pide JSON
(los encargos del Cardinal), devuelve un nombre y una descripción; si no, una
frase de conversación.
"""

import argparse
import json
from http.server import BaseHTTPRequestHandler, HTTPServer


class Ollama(BaseHTTPRequestHandler):
    def do_POST(self):
        largo = int(self.headers.get("Content-Length", "0"))
        pedido = json.loads(self.rfile.read(largo) or b"{}")
        if self.path == "/api/chat" and pedido.get("format") == "json":
            contenido = json.dumps({"nombre": "Limos en mi huerto",
                                    "descripcion": "Échalos de mi huerto, cariño, que se comen las coles."})
            respuesta = {"message": {"role": "assistant", "content": contenido}}
        elif self.path == "/api/chat":
            respuesta = {"message": {"role": "assistant", "content": "¡Hola, viajero!"}}
        else:
            respuesta = {"response": ""}
        cuerpo = json.dumps(respuesta).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(cuerpo)))
        self.end_headers()
        self.wfile.write(cuerpo)
        print(f"[OllamaFalso] {self.path} {'json' if pedido.get('format') == 'json' else ''}", flush=True)

    def log_message(self, *args):
        pass


if __name__ == "__main__":
    p = argparse.ArgumentParser()
    p.add_argument("--puerto", type=int, default=7986)
    HTTPServer(("127.0.0.1", p.parse_args().puerto), Ollama).serve_forever()

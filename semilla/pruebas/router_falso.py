#!/usr/bin/env python3
"""Router falso con UPnP (IGD) para probar red/upnp.gd sin un router de verdad.
Responde al M-SEARCH por UDP (unicast), entrega su descripción y atiende SOAP:
AddPortMapping, GetExternalIPAddress y DeletePortMapping. Escribe lo que pasa.
  python3 pruebas/router_falso.py --ssdp=19000 --http=19001 [--rechazar] [--segundos=30]"""
import socket
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, HTTPServer

args = dict(a[2:].split("=", 1) if "=" in a else (a[2:], "1") for a in sys.argv[1:])
SSDP, HTTP = int(args.get("ssdp", 19000)), int(args.get("http", 19001))
RECHAZAR = "rechazar" in args
SERVICIO = "urn:schemas-upnp-org:service:WANIPConnection:1"
DESC = f"""<?xml version="1.0"?>
<root xmlns="urn:schemas-upnp-org:device-1-0"><device>
<deviceType>urn:schemas-upnp-org:device:InternetGatewayDevice:1</deviceType><friendlyName>Router falso</friendlyName>
<deviceList><device><deviceType>urn:schemas-upnp-org:device:WANDevice:1</deviceType><deviceList><device>
<deviceType>urn:schemas-upnp-org:device:WANConnectionDevice:1</deviceType><serviceList><service>
<serviceType>{SERVICIO}</serviceType><serviceId>urn:upnp-org:serviceId:WANIPConn1</serviceId>
<controlURL>/ctl/IPConn</controlURL><eventSubURL>/evt/IPConn</eventSubURL><SCPDURL>/WANIPCn.xml</SCPDURL>
</service></serviceList></device></deviceList></device></deviceList></device></root>"""


def log(t):
    print(t, flush=True)


def ssdp():
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind(("127.0.0.1", SSDP))
    while True:
        datos, desde = s.recvfrom(2048)
        if b"M-SEARCH" in datos:
            log("[Router] M-SEARCH recibido")
            r = ("HTTP/1.1 200 OK\r\nCACHE-CONTROL: max-age=120\r\nST: upnp:rootdevice\r\n"
                 f"LOCATION: http://127.0.0.1:{HTTP}/desc.xml\r\nSERVER: RouterFalso UPnP/1.0\r\n\r\n")
            s.sendto(r.encode(), desde)


class Manejador(BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def responder(self, codigo, cuerpo):
        b = cuerpo.encode()
        self.send_response(codigo)
        self.send_header("Content-Type", "text/xml")
        self.send_header("Content-Length", str(len(b)))
        self.end_headers()
        self.wfile.write(b)

    def do_GET(self):
        self.responder(200, DESC) if self.path == "/desc.xml" else self.responder(404, "")

    def do_POST(self):
        cuerpo = self.rfile.read(int(self.headers.get("Content-Length", 0))).decode()
        accion = self.headers.get("SOAPAction", "").strip('"').split("#")[-1]
        sobre = '<?xml version="1.0"?><s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/"><s:Body>{}</s:Body></s:Envelope>'
        if accion == "AddPortMapping":
            if RECHAZAR:
                log("[Router] AddPortMapping rechazado")
                return self.responder(500, sobre.format("<s:Fault><detail><UPnPError><errorCode>718</errorCode>"
                                                        "<errorDescription>ConflictInMappingEntry</errorDescription></UPnPError></detail></s:Fault>"))
            log("[Router] AddPortMapping " + " ".join(f"{k}={cuerpo.split(f'<{k}>')[1].split('<')[0]}"
                                                   for k in ["NewExternalPort", "NewProtocol", "NewInternalClient", "NewPortMappingDescription"]))
            return self.responder(200, sobre.format(f'<u:AddPortMappingResponse xmlns:u="{SERVICIO}"/>'))
        if accion == "GetExternalIPAddress":
            return self.responder(200, sobre.format(f'<u:GetExternalIPAddressResponse xmlns:u="{SERVICIO}">'
                                                    "<NewExternalIPAddress>203.0.113.7</NewExternalIPAddress></u:GetExternalIPAddressResponse>"))
        if accion == "DeletePortMapping":
            log("[Router] DeletePortMapping " + cuerpo.split("<NewExternalPort>")[1].split("<")[0])
            return self.responder(200, sobre.format(f'<u:DeletePortMappingResponse xmlns:u="{SERVICIO}"/>'))
        self.responder(500, "")


threading.Thread(target=ssdp, daemon=True).start()
HTTPServer.allow_reuse_address = True
servidor = HTTPServer(("127.0.0.1", HTTP), Manejador)
threading.Thread(target=servidor.serve_forever, daemon=True).start()
log(f"[Router] Router falso: SSDP en {SSDP}, HTTP en {HTTP}")
time.sleep(float(args.get("segundos", 30)))

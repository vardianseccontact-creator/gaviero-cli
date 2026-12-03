#!/usr/bin/env python3
"""API falsa de VardianSec para las pruebas del CLI (HTTPS con certificado propio).
Uso: python3 api_falsa.py <puerto> <cert.pem> <clave.pem> <carpeta>
En <carpeta>/respuestas, una línea por petición con el código a devolver (la última se repite).
Cada petición queda en <carpeta>/peticiones.jsonl (ruta, cabeceras y cuerpo)."""
import json, ssl, sys, os
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

puerto, cert, clave, carpeta = int(sys.argv[1]), sys.argv[2], sys.argv[3], sys.argv[4]

def siguiente():
    f = os.path.join(carpeta, 'respuestas')
    try:
        lineas = [l.strip() for l in open(f) if l.strip()]
    except FileNotFoundError:
        lineas = []
    if not lineas:
        return 200
    code = int(lineas[0])
    if len(lineas) > 1:
        open(f, 'w').write('\n'.join(lineas[1:]) + '\n')
    return code

class H(BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_POST(self):
        n = int(self.headers.get('content-length', 0))
        cuerpo = self.rfile.read(n).decode('utf8', 'replace')
        with open(os.path.join(carpeta, 'peticiones.jsonl'), 'a') as f:
            f.write(json.dumps({'ruta': self.path, 'cabeceras': dict(self.headers), 'cuerpo': cuerpo}) + '\n')
        code = siguiente()
        if self.headers.get('x-api-key') != 'a' * 64:
            code = 401   # como la API real: sin decir si falla la dirección o la clave
        cuerpos = {
            200: {'ok': True, 'action': 'sync', 'message': 'Inventario sincronizado: %d programas.' % (cuerpo.count('\n') - 1), 'total': cuerpo.count('\n') - 1},
            401: {'error': 'unauthorized'},
            409: {'ok': False, 'error': 'busy', 'message': 'List is being modified.'},
            429: {'ok': False, 'error': 'rate_limited', 'message': 'Too many requests.', 'retry_after': 1},
            503: {'ok': False, 'error': 'unavailable', 'message': 'Restarting.'},
            4031: {'ok': False, 'error': 'limit_reached', 'message': 'Your plan allows up to 2 programs. This change would leave 3.'},
            4032: {'ok': False, 'error': 'otro_equipo', 'message': 'Key in use on another computer (test).'},
            4131: {'ok': False, 'error': 'too_large', 'message': 'Inventory too large (test).'},
            4221: {'ok': False, 'error': 'invalid_source', 'message': 'source is not valid (test).'},
            4222: {'ok': False, 'error': 'empty', 'message': 'The inventory is empty (test).'},
            4291: {'ok': False, 'error': 'rate_limited', 'message': 'Too many requests.'},   # solo la cabecera Retry-After
        }
        cuerpo_json = cuerpos.get(code, {'ok': False, 'error': 'x', 'message': 'x'})
        extra = {'Retry-After': '2'} if code == 4291 else {}
        code = {4031: 403, 4032: 403, 4131: 413, 4221: 422, 4222: 422, 4291: 429}.get(code, code)
        b = json.dumps(cuerpo_json).encode()
        self.send_response(code)
        self.send_header('content-type', 'application/json'); self.send_header('content-length', str(len(b)))
        for k, v in extra.items(): self.send_header(k, v)
        self.end_headers(); self.wfile.write(b)

srv = ThreadingHTTPServer(('127.0.0.1', puerto), H)
ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER); ctx.load_cert_chain(cert, clave)
srv.socket = ctx.wrap_socket(srv.socket, server_side=True)
srv.serve_forever()

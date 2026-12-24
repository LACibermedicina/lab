#!/usr/bin/env python3
"""
Servidor estático do lab.m3d.pro.

Serve a pasta public/ em 0.0.0.0:PORTA. Sem dependências: só a biblioteca
padrão do Python 3. Usa ThreadingHTTPServer para aguentar várias abas ao
mesmo tempo.

Variáveis de ambiente:
  LAB_PORT  porta de escuta (padrão 8099)
  LAB_ROOT  pasta a servir (padrão: ./public ao lado deste arquivo)
  LAB_HOST  interface (padrão 0.0.0.0)
"""

import os
import sys
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer

AQUI = os.path.dirname(os.path.abspath(__file__))
RAIZ = os.environ.get("LAB_ROOT") or os.path.join(AQUI, "public")
PORTA = int(os.environ.get("LAB_PORT", "8099"))
HOST = os.environ.get("LAB_HOST", "0.0.0.0")


class Handler(SimpleHTTPRequestHandler):
    server_version = "labm3d/1.0"
    sys_version = ""

    # .html sem extensão também resolve: /plataforma -> /plataforma.html
    def translate_path(self, path):
        caminho = super().translate_path(path)
        if not os.path.exists(caminho) and not caminho.endswith((os.sep, ".html")):
            candidato = caminho + ".html"
            if os.path.isfile(candidato):
                return candidato
        return caminho

    def end_headers(self):
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("X-Frame-Options", "SAMEORIGIN")
        self.send_header("Referrer-Policy", "strict-origin-when-cross-origin")
        # o HTML muda a cada deploy; não deixar cache longo
        if self.path.endswith((".html", "/")) or "." not in self.path.rsplit("/", 1)[-1]:
            self.send_header("Cache-Control", "no-cache, must-revalidate")
        else:
            self.send_header("Cache-Control", "public, max-age=3600")
        super().end_headers()

    # listagem de diretório desligada
    def list_directory(self, path):
        self.send_error(404, "Not found")
        return None

    def log_message(self, formato, *args):
        sys.stderr.write("%s %s\n" % (self.address_string(), formato % args))


def main():
    if not os.path.isdir(RAIZ):
        sys.exit("pasta a servir não existe: %s" % RAIZ)
    handler = partial(Handler, directory=RAIZ)
    httpd = ThreadingHTTPServer((HOST, PORTA), handler)
    httpd.daemon_threads = True
    print("lab.m3d.pro servindo %s em http://%s:%d" % (RAIZ, HOST, PORTA), flush=True)
    try:
        httpd.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        httpd.server_close()


if __name__ == "__main__":
    main()

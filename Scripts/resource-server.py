#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""A local file server for Clients/12-ResourceDelivery: resource-server.py <root> <port-file> <log-file>

Serves /files/<sha256>/<name> from <root>, compressed when the client accepts gzip, and faulty
variants of the same tree under /missing, /long, /redirect and /changed. Listens on this machine only.
"""
import gzip
import http.server
import pathlib
import sys
import urllib.parse

root, port_file, log_file = (pathlib.Path(a).resolve() for a in sys.argv[1:4])


class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        path = urllib.parse.unquote(self.path)
        mode, _, rest = path[1:].partition("/")
        if mode == "files":
            mode, rest = "ok", path[1:]
        with log_file.open("a") as log:
            log.write(f"{mode} {rest} cookie={self.headers.get('Cookie')} gzip={'gzip' in (self.headers.get('Accept-Encoding') or '')}\n")
        file = (root / rest).resolve()
        if mode == "redirect":
            self.send_response(302)
            self.send_header("Location", "/" + self.path.split("/", 2)[2])
            self.send_header("Content-Length", "0")
            self.end_headers()
            return
        if mode not in ("ok", "long", "changed") or root not in file.parents or not file.is_file():
            self.send_error(404)
            return
        data = file.read_bytes()
        if mode == "long":
            data += b"x"
        elif mode == "changed":
            data = data[:-1] + bytes([data[-1] ^ 1])
        self.send_response(200)
        if "gzip" in (self.headers.get("Accept-Encoding") or ""):
            data = gzip.compress(data)
            self.send_header("Content-Encoding", "gzip")
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "public, max-age=31536000, immutable")
        self.send_header("Set-Cookie", "visitor=1")
        self.end_headers()
        try:
            self.wfile.write(data)
        except (BrokenPipeError, ConnectionResetError):
            pass

    def log_message(self, *_):
        pass


server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
port_file.write_text(str(server.server_port))
server.serve_forever()

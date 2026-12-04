#!/usr/bin/env python3
"""Test fixture: a plain HTTP port that redirects to HTTPS, and an HTTPS port with security headers.

Usage: http_fixture.py HTTP_PORT HTTPS_PORT CERTFILE KEYFILE
Serves until killed.
"""

import http.server
import ssl
import sys
import threading

HTTP_PORT, HTTPS_PORT, CERT, KEY = int(sys.argv[1]), int(sys.argv[2]), sys.argv[3], sys.argv[4]


class Redirect(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        self.send_response(301)
        self.send_header("Location", f"https://localhost:{HTTPS_PORT}/")
        self.send_header("Content-Length", "0")
        self.end_headers()

    do_HEAD = do_GET

    def log_message(self, *args):
        pass


class Secure(http.server.BaseHTTPRequestHandler):
    server_version = "fixture"
    sys_version = ""

    def do_GET(self):
        self.send_response(200)
        self.send_header("Strict-Transport-Security", "max-age=31536000; includeSubDomains")
        self.send_header("Content-Security-Policy-Report-Only", "default-src 'self'")
        self.send_header("X-Frame-Options", "DENY")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Alt-Svc", 'h3=":443"; ma=86400')
        self.send_header("Content-Length", "0")
        self.end_headers()

    do_HEAD = do_GET

    def log_message(self, *args):
        pass


def main():
    plain = http.server.ThreadingHTTPServer(("127.0.0.1", HTTP_PORT), Redirect)
    secure = http.server.ThreadingHTTPServer(("127.0.0.1", HTTPS_PORT), Secure)
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    ctx.load_cert_chain(CERT, KEY)
    secure.socket = ctx.wrap_socket(secure.socket, server_side=True)
    threading.Thread(target=plain.serve_forever, daemon=True).start()
    secure.serve_forever()


if __name__ == "__main__":
    main()

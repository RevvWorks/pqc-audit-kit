#!/usr/bin/env python3
"""Test fixture: answers a Postgres SSLRequest with 'S', then completes a TLS handshake.

Usage: fake_postgres.py PORT CERTFILE KEYFILE
Serves until killed. Each connection is closed right after the handshake.
"""

import socket
import ssl
import struct
import sys
import threading

SSL_REQUEST = struct.pack("!ii", 8, 80877103)


def serve(conn, ctx):
    try:
        conn.settimeout(5)
        if conn.recv(8) != SSL_REQUEST:
            return
        conn.sendall(b"S")
        tls = ctx.wrap_socket(conn, server_side=True)
        tls.close()
    except (OSError, ssl.SSLError):
        pass
    finally:
        conn.close()


def main():
    port, certfile, keyfile = int(sys.argv[1]), sys.argv[2], sys.argv[3]
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    ctx.load_cert_chain(certfile, keyfile)
    srv = socket.create_server(("127.0.0.1", port))
    while True:
        conn, _ = srv.accept()
        threading.Thread(target=serve, args=(conn, ctx), daemon=True).start()


if __name__ == "__main__":
    main()

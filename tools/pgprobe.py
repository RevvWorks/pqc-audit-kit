#!/usr/bin/env python3
"""Postgres TLS probe: SSLRequest, then a TLS handshake. Standard library only.

Usage:
  pgprobe.py HOST [PORT] [--cafile FILE] [--timeout N]

Reports protocol, cipher, negotiated group (where Python exposes
SSLSocket.group), whether the certificate verifies against the system store
or --cafile, and the issuer organization. It takes a host and port, never a
URL, so credentials never reach the command line. It sends no startup message
and no query.

The probe itself lives in inprod/runtime_check.py, which must stay a single
file that can be piped into a production container.
"""

import argparse
import pathlib
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent / "inprod"))
from runtime_check import pg_probe  # noqa: E402


def main():
    p = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    p.add_argument("host")
    p.add_argument("port", nargs="?", type=int, default=5432)
    p.add_argument("--cafile", help="verify against this CA bundle instead of the system store")
    p.add_argument("--timeout", type=float, default=10)
    a = p.parse_args()
    if "://" in a.host or "@" in a.host:
        p.error("give a host name, not a URL")
    for key, value in pg_probe(a.host, a.port, a.cafile, a.timeout):
        print(f"{key}: {value}")


if __name__ == "__main__":
    main()

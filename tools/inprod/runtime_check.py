#!/usr/bin/env python3
"""Read-only TLS runtime check, run inside a production machine or container.

Prints the Python and OpenSSL versions, whether SSLContext.set_groups exists,
selected env vars (values only when they are boolean- or mode-like), the
host:port and sslmode of database URL env vars with a Postgres TLS probe of
each, and the kex= and tls= lines of Cloudflare's /cdn-cgi/trace as seen from
this runtime. Standard library only. Writes nothing.

Usage:
  python3 runtime_check.py [--flags NAME ...] [--db-vars NAME ...]
                           [--cafile FILE] [--no-trace] [--no-probe]

Run it without copying a file, by piping the script to python3 on stdin:
  docker exec -i CONTAINER python3 - --flags APP_ENV < runtime_check.py
  kubectl exec -i POD -- python3 - --db-vars DATABASE_URL < runtime_check.py
  base64 < runtime_check.py | fly ssh console -C "sh -c 'base64 -d | python3 - --db-vars DATABASE_URL'"

It never prints a secret: a flag whose value is not boolean- or mode-like
prints as "<set, value not shown>", and a database URL prints as host, port
and sslmode only.
"""

import argparse
import os
import shutil
import socket
import ssl
import struct
import sys
import tempfile
import urllib.parse
import urllib.request

BOOL_WORDS = {"true", "false", "0", "1", "yes", "no", "on", "off"}
MODE_WORDS = {
    "production", "staging", "development", "test", "testing", "disabled", "enabled",
    "dev", "prod", "local", "preview", "debug", "info", "warn", "warning", "error", "none",
}
SSLMODES = {"disable", "allow", "prefer", "require", "verify-ca", "verify-full"}
TRACE_URL = "https://www.cloudflare.com/cdn-cgi/trace"
PG_SSL_REQUEST = struct.pack("!ii", 8, 80877103)


def shown_value(value, extra_words=()):
    """Return the value when it is boolean- or mode-like, else a placeholder."""
    if value is None:
        return "<unset>"
    if value == "":
        return "<set, empty>"
    if value.lower() in BOOL_WORDS:
        return value
    if value in MODE_WORDS or value in extra_words:
        return value
    return "<set, value not shown>"


def db_target(url):
    """Return (host, port, sslmode) from a database URL; never the credentials."""
    parts = urllib.parse.urlsplit(url)
    try:
        port = parts.port or 5432
    except ValueError:
        port = None
    modes = urllib.parse.parse_qs(parts.query).get("sslmode", [])
    sslmode = modes[0] if modes and modes[0] in SSLMODES else ("<not shown>" if modes else "<none>")
    return parts.hostname, port, sslmode


def issuer_org(cert):
    for rdn in cert.get("issuer", ()):
        for key, value in rdn:
            if key == "organizationName":
                return value
    for rdn in cert.get("issuer", ()):
        for key, value in rdn:
            if key == "commonName":
                return "CN=" + value
    return "unknown"


def decode_der(der):
    """Decode a certificate that was not verified, through the ssl module's test helper."""
    if not der:
        return {}
    with tempfile.TemporaryDirectory() as d:
        path = os.path.join(d, "peer.pem")
        with open(path, "w") as f:
            f.write(ssl.DER_cert_to_PEM_cert(der))
        try:
            return ssl._ssl._test_decode_cert(path)
        except Exception:
            return {}


def _pg_handshake(host, port, ctx, timeout):
    sock = socket.create_connection((host, port), timeout=timeout)
    try:
        sock.sendall(PG_SSL_REQUEST)
        answer = sock.recv(1)
        if answer != b"S":
            sock.close()
            raise ConnectionError(f"server declined SSL (answered {answer!r})")
        return ctx.wrap_socket(sock, server_hostname=host)
    except BaseException:
        sock.close()
        raise


def pg_probe(host, port, cafile=None, timeout=10):
    """Postgres SSLRequest then TLS. Returns ordered (key, value) pairs.

    A failed verification is followed by one unverified handshake, so the
    protocol, cipher and issuer are still reported.
    """
    out = [("pg_target", f"{host}:{port}")]
    ctx = ssl.create_default_context(cafile=cafile)
    verify = "ok (" + ("--cafile" if cafile else "system store") + ")"
    try:
        tls = _pg_handshake(host, port, ctx, timeout)
        cert = tls.getpeercert()
    except ssl.SSLCertVerificationError as e:
        verify = f"failed ({e.verify_message or e.reason})"
        ctx = ssl.create_default_context()
        ctx.check_hostname = False
        ctx.verify_mode = ssl.CERT_NONE
        try:
            tls = _pg_handshake(host, port, ctx, timeout)
        except Exception as e2:
            return out + [("pg_verify", verify), ("pg_error", f"{type(e2).__name__}: {str(e2)[:120]}")]
        cert = decode_der(tls.getpeercert(binary_form=True) or b"")
    except Exception as e:
        return out + [("pg_error", f"{type(e).__name__}: {str(e)[:120]}")]
    group_fn = getattr(tls, "group", None)
    group = group_fn() if callable(group_fn) else f"n/a (Python {sys.version.split()[0]} has no SSLSocket.group)"
    out += [
        ("pg_protocol", tls.version()),
        ("pg_cipher", tls.cipher()[0]),
        ("pg_group", group or "unknown"),
        ("pg_verify", verify),
        ("pg_issuer_org", issuer_org(cert)),
    ]
    tls.close()
    return out


def cf_trace(timeout):
    ctx = ssl.create_default_context()
    with urllib.request.urlopen(TRACE_URL, context=ctx, timeout=timeout) as r:
        body = r.read().decode(errors="replace")
    keep = [ln for ln in body.splitlines() if ln.startswith(("kex=", "tls="))]
    return " ".join(keep) or "no kex/tls lines"


def main(argv=None):
    p = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    p.add_argument("--flags", nargs="+", default=[], metavar="NAME", help="env vars whose boolean or mode value to show")
    p.add_argument("--allow-word", nargs="+", default=[], metavar="WORD", help="extra lowercase mode words to show")
    p.add_argument("--db-vars", nargs="+", default=[], metavar="NAME", help="env vars holding Postgres URLs")
    p.add_argument("--cafile", help="CA bundle for the Postgres probe (a provider's private CA)")
    p.add_argument("--timeout", type=float, default=10)
    p.add_argument("--no-probe", action="store_true", help="skip the Postgres TLS probe")
    p.add_argument("--no-trace", action="store_true", help="skip the Cloudflare trace request")
    a = p.parse_args(argv)
    extra = {w for w in a.allow_word if w.isalpha() and w.islower() and len(w) <= 16}

    print("python:", sys.version.split()[0])
    print("openssl_lib:", ssl.OPENSSL_VERSION)
    print("openssl_bin:", shutil.which("openssl") or "none")
    print("has_set_groups:", "yes" if hasattr(ssl.SSLContext, "set_groups") else "no")
    print("has_socket_group:", "yes" if hasattr(ssl.SSLSocket, "group") else "no")
    print("default_min_version:", ssl.create_default_context().minimum_version.name)

    for name in a.flags:
        print(f"flag.{name}:", shown_value(os.environ.get(name), extra))

    for name in a.db_vars:
        url = os.environ.get(name)
        if not url:
            print(f"db.{name}:", "<unset>")
            continue
        host, port, sslmode = db_target(url)
        if not host or not port:
            print(f"db.{name}:", "<set, not a parseable URL>")
            continue
        print(f"db.{name}:", f"host={host} port={port} sslmode={sslmode}")
        if not a.no_probe:
            for key, value in pg_probe(host, port, a.cafile, a.timeout):
                print(f"db.{name}.{key}:", value)

    if not a.no_trace:
        try:
            print("cf_trace:", cf_trace(a.timeout))
        except Exception as e:
            print("cf_trace:", f"error {type(e).__name__}: {str(e)[:120]}")


if __name__ == "__main__":
    main()

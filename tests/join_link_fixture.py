#!/usr/bin/env python3
"""A computer on loopback for JoinLinkUITests: what a desktop's controller.plus link points at.

The game is tests/controller_notice_fixture.py's WebSocket host, served twice: plain on
127.0.0.1:49410 (the link's `local`) and over TLS on 127.0.0.1:49411 (`tlsPort`), with a
throwaway self-signed certificate made at start (`pin` is its SHA-256, `key` its public key's).
The link has no relay fields, so nothing can fall back to controller.plus.

GET /link: the controller.plus link and the local link it stands for. GET /state: hellos, and
over which port each socket came (tls or plain). GET /reset?mode=gamepad|remote clears them.

Run: python3 tests/join_link_fixture.py (JOIN_LINK_CERT_DIR=<folder> keeps the certificate there)
Then run XCTest with TEST_RUNNER_JOIN_LINK_FIXTURE=1. No production service is contacted.
"""
import base64
import hashlib
import json
import os
import ssl
import subprocess
import sys
import tempfile
import threading
from http.server import ThreadingHTTPServer
from pathlib import Path
from urllib.parse import urlencode, urlparse

# The notice fixture may read a port from the command line; this one takes none.
sys.argv = sys.argv[:1]
import controller_notice_fixture as notice  # noqa: E402

PORT, TLS_PORT = 49410, 49411
ROOM, TOKEN, NAME = "QRLINK", "local-qr-link-fixture-token", "Kaan's Mac"

certs = Path(os.environ.get("JOIN_LINK_CERT_DIR") or tempfile.mkdtemp(prefix="join-link-"))
certs.mkdir(parents=True, exist_ok=True)
cert, key, config = certs / "cert.pem", certs / "key.pem", certs / "cert.cnf"
if not cert.exists() or not key.exists():
    # The app checks the pinned certificate's host name and use too, as a desktop's certificate has them.
    config.write_text("[req]\ndistinguished_name=dn\nx509_extensions=v3\nprompt=no\n[dn]\nCN=127.0.0.1\n"
                      "[v3]\nsubjectAltName=IP:127.0.0.1\nextendedKeyUsage=serverAuth\nbasicConstraints=critical,CA:false\n"
                      "keyUsage=critical,digitalSignature,keyEncipherment\n")
    subprocess.run(["openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "2", "-config", str(config),
                    "-keyout", str(key), "-out", str(cert)], check=True, capture_output=True)
PIN = hashlib.sha256(ssl.PEM_cert_to_DER_cert(cert.read_text())).hexdigest()
public = subprocess.run(["openssl", "x509", "-in", str(cert), "-pubkey", "-noout"], check=True, capture_output=True, text=True).stdout
spki = base64.b64decode("".join(line for line in public.splitlines() if not line.startswith("-----")))
KEY = base64.urlsafe_b64encode(hashlib.sha256(spki).digest()).decode().rstrip("=")

# Written the way the desktops' URLSearchParams writes them (":" as %3A, spaces as +).
fields = dict(v=1, room=ROOM, token=TOKEN, tlsPort=TLS_PORT, pin=PIN, key=KEY, name=NAME)
LINK = "https://controller.plus/j#" + urlencode(dict(v=1, local=f"127.0.0.1:{PORT}", **{k: v for k, v in fields.items() if k != "v"}))
LOCAL = f"http://127.0.0.1:{PORT}/join#" + urlencode(fields)
sockets = []


def welcome(client):
    # The same Wi-Fi route a computer reports, and a plain gamepad view.
    notice.frame(client, dict(type="welcome", playerId="p1", resume="local-qr-link-seat", connection=dict(route="local"), features=[]))
    notice.frame(client, notice.room(notice.state["host"]))
    notice.frame(client, dict(type="view", view=dict(kind=notice.state["mode"], title=NAME)))


notice.welcome = welcome


class Handler(notice.Handler):
    def reply(self, status, body):
        data = json.dumps(body).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        path = urlparse(self.path).path
        if self.headers.get("Upgrade", "").lower() == "websocket":
            with notice.lock:
                sockets.append(self.server.kind)
            return super().do_GET()
        if path == "/link":
            return self.reply(200, dict(link=LINK, local=LOCAL, pin=PIN, key=KEY))
        if path == "/state":
            with notice.lock:
                hellos = [f for f in notice.state["frames"] if f.get("type") == "hello"]
                body = dict(joins=notice.state["joins"], sockets=list(sockets), hellos=hellos, active=len(notice.clients))
            return self.reply(200, body)
        if path == "/reset":
            with notice.lock:
                sockets.clear()
        return super().do_GET()


def server(port, kind):
    s = ThreadingHTTPServer(("127.0.0.1", port), Handler)
    s.kind = kind
    return s


if __name__ == "__main__":
    plain, secure = server(PORT, "plain"), server(TLS_PORT, "tls")
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.load_cert_chain(cert, key)
    secure.socket = context.wrap_socket(secure.socket, server_side=True)
    threading.Thread(target=plain.serve_forever, daemon=True).start()
    print(f"Join link fixture: http://127.0.0.1:{PORT} and TLS on {TLS_PORT}; {LINK}", flush=True)
    secure.serve_forever()

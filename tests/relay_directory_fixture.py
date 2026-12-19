#!/usr/bin/env python3
"""A local stand-in for https://controller.plus/api/relays (relay directory contract).

Serves on loopback only. RelayDirectoryTests reads it when TEST_RUNNER_IOS_RELAY_FIXTURE is set
to its address. Paths: /api/relays (the directory), /redirect (302 to the directory, which the
app must not follow) and /error (500).
"""
import json
import os
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

PORT = int(os.environ.get("IOS_RELAY_FIXTURE_PORT", "49401"))
DIRECTORY = {
    "v": 1,
    "relays": [
        {"id": "eu-fsn", "region": "eu", "name": "Europe", "origin": "https://controller.plus"},
        {"id": "us-east", "region": "na", "name": "North America", "origin": "https://us-east.relay.test"},
        {"id": "ap-tokyo", "region": "asia", "name": "Asia", "origin": "https://ap-tokyo.relay.test"},
        {"id": "bad", "region": "asia", "origin": "http://plain.relay.test"},
    ],
    "default": "eu-fsn",
    "maxAgeSeconds": 21600,
    "future": {"ignored": True},
}


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path == "/api/relays":
            body = json.dumps(DIRECTORY).encode()
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Cache-Control", "public, max-age=300")
            self.send_header("Access-Control-Allow-Origin", "*")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
        elif self.path == "/redirect":
            self.send_response(302)
            self.send_header("Location", "/api/relays")
            self.send_header("Content-Length", "0")
            self.end_headers()
        else:
            self.send_response(500 if self.path == "/error" else 404)
            self.send_header("Content-Length", "0")
            self.end_headers()

    def log_message(self, *args):
        pass


if __name__ == "__main__":
    ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()

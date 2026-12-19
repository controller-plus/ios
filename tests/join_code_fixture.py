#!/usr/bin/env python3
"""Loopback stand-in for controller.plus's join-code lookup, with a game behind the found code.

JoinCodeUITests types codes on the phone; this answers GET /api/join-codes/<CODE> like the
contract says (200 {"link"}, 404, 429) and the found link joins the game host from
controller_notice_fixture.py on the same port. GET /codes reports the codes asked for and joins.

Run: python3 tests/join_code_fixture.py
Then run XCTest with TEST_RUNNER_JOIN_CODE_FIXTURE=1. No production service is contacted.
"""
import json
from http.server import ThreadingHTTPServer
from urllib.parse import urlparse

import controller_notice_fixture as notice

PORT = 49620
LINK = f"http://127.0.0.1:{PORT}/#v=1&room=CODEJOIN&token=local-join-code-placeholder"
ANSWERS = {"K7QX4M": (200, {"link": LINK}), "MANY23": (429, {"error": "too_many"}), "BRKN55": (500, {})}
lookups = []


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
        if path.startswith("/api/join-codes/"):
            code = path.rsplit("/", 1)[1]
            with notice.lock:
                lookups.append(code)
            status, body = ANSWERS.get(code, (404, {}))
            return self.reply(status, body)
        if path == "/codes":
            with notice.lock:
                body = dict(lookups=list(lookups), joins=notice.state["joins"])
            return self.reply(200, body)
        if path == "/reset":
            with notice.lock:
                lookups.clear()
        return super().do_GET()


if __name__ == "__main__":
    print(f"Join code fixture: http://127.0.0.1:{PORT}", flush=True)
    ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()

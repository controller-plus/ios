#!/usr/bin/env python3
"""Disposable, dependency-free WebSocket fixture for ControllerNoticeUITests (loopback only).

Run: python3 tests/controller_notice_fixture.py [port]
Then run XCTest with TEST_RUNNER_IOS_NOTICE_FIXTURE=1 (and TEST_RUNNER_IOS_NOTICE_BASE=http://127.0.0.1:<port>/
for a port other than 49035, the one the UI tests use by default). No production service is contacted.
"""
import base64
import hashlib
import json
import socket
import struct
import sys
import threading
from pathlib import Path
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 49035
lock = threading.RLock()
clients = set()
state = dict(mode="remote", scenario="normal", host=True, players=[], frames=[], joins=0, closes=0, stalled=False, title="", modes=[])


def view():
    mode = state["mode"]
    if mode == "desktop":
        return dict(kind="desktop", title="Computer controls", textInput=state["scenario"] != "no-text")
    if mode in ("ink-heist", "signal-vault"):
        demos = json.loads((Path(__file__).resolve().parents[1] / "CaptureResources/demos.json").read_text())
        return demos["guess" if mode == "ink-heist" else "vault"]["view"]
    if state["scenario"] in ("approval", "approval-error"):
        return dict(kind="waiting", title="Computer studio", text="Waiting for the computer to let this phone in. Match the code on this phone with the code on the computer.")
    if mode in ("surface", "keys"):
        if mode == "keys":
            return dict(kind="surface", surface=dict(v=1, id="keys-only", root=dict(type="keys", keys=[dict(id="swing", label="SWING", button=0), dict(id="lob", label="LOB", button=1)])))
        private = state["scenario"] == "private"
        return dict(kind="surface", title="Midnight Table" if private else "Round 3", surface=dict(v=1, id="notice-fixture", root=dict(type="column", children=[
            dict(type="lcd", title="MIDNIGHT TABLE" if private else "ROUND 3", text="POINTED" if private else "SCORE 8", sub="Choose a player" if private else "Game readout stays here", **(dict(timer=dict(left=120,total=120)) if private else {})),
            dict(type="keys", keys=[dict(id="swing", label="POINT", event="point") if private else dict(id="swing", label="SWING", button=0), dict(id="lob", label="PASS", event="pass") if private else dict(id="lob", label="LOB", button=1)])])))
    if mode == "remote":
        return dict(kind="remote", title=state["title"] or "Remote Rally", **(dict(modes=state["modes"]) if state["modes"] else {}), buttons=[dict(id="face.south", label="Swing"), dict(id="face.east", label="Lob")], instruments=dict(lcd=["WWWWWWWWWWWWWWWWWWWW", "LONG GAME NAME 12345", "SCORE 9999 LAP 9999"]))
    return dict(kind="gamepad", title=state["title"] or "Round 3", **(dict(modes=state["modes"]) if state["modes"] else {}), instruments=dict(lcd=["WWWWWWWWWWWWWWWWWWWW", "LONG GAME NAME 12345", "SCORE 9999 LAP 9999"]))


def welcome(client):
    frame(client, dict(type="welcome", playerId="p1", resume="local-notice-fixture-seat", pairingCode="482913" if state["scenario"] == "approval" else "", connection=dict(route="developer"), features=[]))
    frame(client, room(state["host"]))
    if state["scenario"] != "no-view":
        frame(client, dict(type="view", view=view()))


def frame(client, message):
    data = json.dumps(dict(v=1, **message)).encode()
    header = bytes([0x81, len(data)]) if len(data) < 126 else bytes([0x81, 126])+struct.pack("!H", len(data))
    try:
        with client.write_lock:
            client.connection.sendall(header+data)
    except OSError:
        pass


def broadcast(message):
    for client in list(clients):
        frame(client, message)


def room(host=True, omit=False):
    value = dict(players=[dict(id="p1", name="Deniz", connected=True)]+state["players"])
    if not omit:
        value["host"] = host
    return dict(type="state", room=value, game=dict(score=8))


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *_):
        pass

    def exact(self, length):
        data = b""
        while len(data) < length:
            part = self.connection.recv(length-len(data))
            if not part:
                raise ConnectionError()
            data += part
        return data

    def websocket(self):
        key = base64.b64encode(hashlib.sha1((self.headers["Sec-WebSocket-Key"]+"258EAFA5-E914-47DA-95CA-C5AB0DC85B11").encode()).digest()).decode()
        self.send_response(101)
        self.send_header("Upgrade", "websocket")
        self.send_header("Connection", "Upgrade")
        self.send_header("Sec-WebSocket-Accept", key)
        self.end_headers()
        self.write_lock = threading.Lock()
        with lock:
            clients.add(self)
        try:
            while True:
                first, second = self.exact(2)
                length = second & 127
                if length == 126:
                    length = struct.unpack("!H", self.exact(2))[0]
                elif length == 127:
                    length = struct.unpack("!Q", self.exact(8))[0]
                if length > 262144:
                    break
                mask = self.exact(4) if second & 128 else None
                data = self.exact(length)
                if mask:
                    data = bytes(value ^ mask[index % 4] for index, value in enumerate(data))
                opcode = first & 15
                if opcode == 8:
                    with self.write_lock:
                        self.connection.sendall(b"\x88\x02\x03\xe8")
                    break
                if opcode != 1:
                    continue
                message = json.loads(data)
                with lock:
                    state["frames"].append(message)
                    if message.get("type") == "hello":
                        state["joins"] += 1
                        if state["stalled"] or state["scenario"] == "connecting":
                            continue
                        if state["scenario"] == "full":
                            frame(self, dict(type="error", code="room_full"))
                            continue
                        if state["scenario"] == "approval-error":
                            frame(self, dict(type="error",code="waiting_approval",pairingCode="482913"))
                            continue
                        welcome(self)
                    elif message.get("type") == "ping" and not state["stalled"]:
                        frame(self, dict(type="pong", at=message["at"]))
        except (OSError, ValueError, ConnectionError):
            pass
        finally:
            with lock:
                clients.discard(self)
                state["closes"] += 1
            self.close_connection = True

    def do_GET(self):
        if self.headers.get("Upgrade", "").lower() == "websocket":
            return self.websocket()
        url = urlparse(self.path)
        args = {key: values[0] for key, values in parse_qs(url.query).items()}
        with lock:
            if url.path == "/reset":
                state.update(mode=args.get("mode", "remote"), scenario=args.get("scenario", "normal"), host=True, players=[], frames=[], joins=0, closes=0, stalled=False, title="", modes=[])
            elif url.path == "/action":
                name = args.get("name")
                if name in ("host-off", "host-on"):
                    state["host"] = name == "host-on"
                    broadcast(room(state["host"]))
                elif name == "host-omit":
                    broadcast(room(omit=True))
                elif name == "host-invalid":
                    broadcast(room("true"))
                elif name in ("join", "leave"):
                    state["players"] = [dict(id="p2", name="Ada", connected=True)] if name == "join" else []
                    broadcast(room(state["host"]))
                elif name == "view":
                    state.update(mode=args.get("mode",state["mode"]),title=args.get("title",state["title"]),modes=args.get("modes","").split(","))
                    broadcast(dict(type="view",view=view()))
                elif name == "error":
                    broadcast(dict(type="error",code=args.get("code","room_full")))
                elif name == "close":
                    payload = struct.pack("!H",int(args.get("code","4005")))+args.get("reason","").encode()
                    for client in list(clients):
                        with client.write_lock:
                            client.connection.sendall(bytes([0x88,len(payload)])+payload)
                elif name == "recover":
                    state["stalled"] = False
                    for client in list(clients):
                        welcome(client)
                elif name in ("notice", "long-notice", "clear", "approve"):
                    pending = state["scenario"] == "approval-error"
                    state["scenario"] = "normal"
                    if pending:
                        for client in list(clients):
                            welcome(client)
                    value = view()
                    if name == "notice":
                        value["notice"] = dict(code="X42", text="The next round starts when everyone is ready.", level="info")
                    elif name == "long-notice":
                        value["notice"] = dict(code="X42", text=("The game needs every phone to stay open. Match your answer on the LCD, then press the blue key when everyone is ready. "+"Keep the phone connected to this game.")[:160], level="info")
                    broadcast(dict(type="view", view=value))
                elif name == "drop":
                    state["stalled"] = True
                    for client in list(clients):
                        try:
                            client.connection.shutdown(socket.SHUT_RDWR)
                        except OSError:
                            pass
            result = {key: value for key, value in state.items() if key != "frames"}
            result.update(active=len(clients), frames=state["frames"])
        data = json.dumps(result).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)


if __name__ == "__main__":
    print(f"Controller notice fixture: http://127.0.0.1:{PORT}", flush=True)
    ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()

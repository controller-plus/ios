"""Local loopback/TLS integration fixture. Run with IOS_INTEGRATION_CERT_DIR set to a disposable certificate directory."""
from pathlib import Path
import importlib.util, ssl, threading, json, hashlib, base64, os
from http.server import ThreadingHTTPServer
from urllib.parse import urlparse
ROOT=Path(__file__).resolve().parents[1]
CERTS=Path(os.environ['IOS_INTEGRATION_CERT_DIR'])
spec=importlib.util.spec_from_file_location('notice',ROOT/'tests/controller_notice_fixture.py')
f=importlib.util.module_from_spec(spec);spec.loader.exec_module(f)
original_view=f.view

def review_view():
    if f.state['scenario']=='legacy-approval':
        # Exact legacy native desktop shape, from runtime/bridge.mjs view(!p.approved).
        return dict(kind='gamepad',title='Review computer',completeControls=True,labels='standard',hint='Waiting for Review computer to let you in.',desktop=True)
    legacy=json.loads((ROOT/'tests/legacy-private-views.json').read_text())
    if f.state['mode'] in legacy:return legacy[f.state['mode']]
    return original_view()
f.view=review_view

def welcome(client):
    legacy=f.state['scenario']=='legacy-approval'
    f.frame(client,dict(type='welcome',role='player',playerId='p1',resume='local-review-seat',pairingCode='482913' if legacy else '',computer=dict(name='Review computer',version='fixture'),connection=dict(route='local'),features=[]))
    f.frame(client,dict(type='state',room=dict(players=[dict(id='p1',name='Ada',connected=True,approved=False)]),game=None,tier='local') if legacy else f.room(f.state['host']))
    if f.state['scenario']!='no-view':f.frame(client,dict(type='view',view=f.view()))
f.welcome=welcome
cert=CERTS/'review-cert.pem'
der=ssl.PEM_cert_to_DER_cert(cert.read_text());pin=hashlib.sha256(der).hexdigest()
class Handler(f.Handler):
    def do_GET(self):
        u=urlparse(self.path)
        if u.path=='/action' and 'name=approval-error' in u.query:
            with f.lock:
                f.broadcast(dict(type='error',code='waiting_approval',pairingCode='482913'))
            self.send_response(200);self.send_header('Content-Length','2');self.end_headers();self.wfile.write(b'{}');return
        if u.path=='/action' and 'name=admit' in u.query:
            with f.lock:
                f.broadcast(dict(type='state',room=dict(players=[dict(id='p1',name='Ada',connected=True,approved=True)]),game=None,tier='local'))
            self.send_response(200);self.send_header('Content-Length','2');self.end_headers();self.wfile.write(b'{}');return
        if urlparse(self.path).path in ('/recover-without-view','/fresh-private'):
            with f.lock:
                f.state['stalled']=False
                if urlparse(self.path).path=='/recover-without-view':
                    f.state['scenario']='no-view'
                    for client in list(f.clients):f.welcome(client)
                else:
                    f.state['scenario']='private';f.state['mode']='surface'
                    f.broadcast(dict(type='view',view=f.view()))
            self.send_response(200);self.send_header('Content-Length','2');self.end_headers();self.wfile.write(b'{}');return
        if urlparse(self.path).path=='/config':
            data=json.dumps(dict(join='http://127.0.0.1:49645/#v=1&room=REVIEW&token=local-integration-review-token&tlsPort=49646&pin='+pin,pin=pin)).encode()
            self.send_response(200);self.send_header('Content-Length',str(len(data)));self.end_headers();self.wfile.write(data);return
        super().do_GET()
control=ThreadingHTTPServer(('127.0.0.1',49645),Handler)
tls=ThreadingHTTPServer(('127.0.0.1',49646),Handler)
context=ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER);context.load_cert_chain(cert,CERTS/'review-key.pem')
tls.socket=context.wrap_socket(tls.socket,server_side=True)
threading.Thread(target=tls.serve_forever,daemon=True).start()
print('Review fixture control http://127.0.0.1:49645/; pinned WebSocket TLS on 49646',flush=True)

control.serve_forever()

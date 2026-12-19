"""Local pinned desktop and authenticated relay fixture for direct-upgrade UI tests."""
from pathlib import Path
import importlib.util,ssl,threading,json,hashlib,socket,struct,time,hmac,base64,os
from http.server import ThreadingHTTPServer,BaseHTTPRequestHandler
from urllib.parse import urlparse,parse_qs
ROOT=Path(__file__).resolve().parents[1]
CERTS=Path(os.environ['IOS_INTEGRATION_CERT_DIR'])
spec=importlib.util.spec_from_file_location('notice',ROOT/'tests/controller_notice_fixture.py');f=importlib.util.module_from_spec(spec);spec.loader.exec_module(f)
lock=threading.RLock();clients=set();state={};events=[]
cert=CERTS/'review-cert.pem';pin=hashlib.sha256(ssl.PEM_cert_to_DER_cert(cert.read_text())).hexdigest()
SECRET='s'*43;PAIR='review-upgrade-computer';ADDRESS='r'*22

def log(kind,**values):
    row=dict(at=time.monotonic(),kind=kind,**values);events.append(row)
    if directory:=os.environ.get('IOS_INTEGRATION_EVIDENCE'):
        with (Path(directory)/'upgrade-events.jsonl').open('a') as out:out.write(json.dumps(row)+'\n')

def reset():
    state.clear();state.update(blocked=False,allow=False,pending=False,promoted=False,host=True,marker=False,directInput=False,mode='gamepad',autoAck=False,stage='initial')
reset()

def send(client,value):f.frame(client,value)
def room(host=None):
    # Native desktop state intentionally omits host; the relay supplies explicit presence.
    r=dict(players=[dict(id='p1',name='Ada',connected=True,approved=True)],name='Test computer')
    if host is not None:r['host']=host
    return dict(type='state',room=r,game=None,tier='local')
def view():
    return dict(kind='remote' if state['mode']=='remote' else 'gamepad',title='Review computer',completeControls=True,labels='standard',desktop=True,direct=dict(host='127.0.0.1',port=49647),playerId='p1')
def welcome(c,candidate=False):
    c.welcomed=True
    msg=dict(type='welcome',role='player',playerId='p1',resume='upgrade-review-seat',wire=1,features=['relay-drain'],computer=dict(name='Review computer',os='macOS',version='review-fixture',relay=dict(origin='https://127.0.0.1:49648',id=ADDRESS)),connection=dict(route='relay' if c.relay else 'local'),tier='local')
    if not c.relay:
        msg['pairing']=dict(id=PAIR,secret=SECRET)
        if candidate:msg.update(handoff=True,handoffDrain='review-handoff-token')
    send(c,msg)
    send(c,room(state['host'] if c.relay else None));send(c,dict(type='view',view=view()))
    log('welcome',route='relay' if c.relay else 'direct',candidate=candidate)
    if candidate:state['pending']=False;state['promoted']=True

def ack():
    if state['marker'] and state['directInput']:
        for c in list(clients):
            if not c.relay and c.welcomed:send(c,dict(type='handoff'))
        log('handoff-ack')
def promote():
    with lock:
        for c in list(clients):
            if not c.relay and not c.welcomed:welcome(c,True)
def snapshot():
    return dict(**state,clients=[dict(relay=c.relay,welcomed=c.welcomed) for c in clients],events=events,join='http://127.0.0.1:49649/#v=1&room=UPGRADE&token=local-review-upgrade-token&tlsPort=49647&pin='+pin)
class WS(f.Handler):
    def websocket(self):
        key=base64.b64encode(hashlib.sha1((self.headers['Sec-WebSocket-Key']+'258EAFA5-E914-47DA-95CA-C5AB0DC85B11').encode()).digest()).decode()
        self.send_response(101);self.send_header('Upgrade','websocket');self.send_header('Connection','Upgrade');self.send_header('Sec-WebSocket-Accept',key);self.end_headers()
        self.write_lock=threading.Lock();self.relay=self.server.server_port==49648;self.welcomed=False;self.phoneNonce='';self.computerNonce='q'*22
        with lock:clients.add(self)
        try:
            while True:
                first,second=self.exact(2);length=second&127
                if length==126:length=struct.unpack('!H',self.exact(2))[0]
                elif length==127:length=struct.unpack('!Q',self.exact(8))[0]
                if length>262144:break
                mask=self.exact(4) if second&128 else None;data=self.exact(length)
                if mask:data=bytes(value^mask[i%4] for i,value in enumerate(data))
                opcode=first&15
                if opcode==8:break
                with lock:
                    if opcode==2:
                        if data and data[0]==1:
                            log('input',route='relay' if self.relay else 'direct',seq=int.from_bytes(data[1:3],'little'),buttons=int.from_bytes(data[4:6],'little'))
                            if not self.relay:state['directInput']=True
                            if state['autoAck']:ack()
                        continue
                    if opcode!=1:continue
                    msg=json.loads(data);typ=msg.get('type')
                    if typ=='hello':
                        log('hello',route='relay' if self.relay else 'direct',paired='pairing' in msg,computer='computer' in msg)
                        if not self.relay and state['blocked']:break
                        if self.relay:
                            self.phoneNonce=msg.get('computer',{}).get('nonce','')
                            def proof(role):
                                text='\n'.join(['controller.plus computer join v1',role,ADDRESS,PAIR,self.phoneNonce,self.computerNonce])
                                return base64.urlsafe_b64encode(hmac.new(hashlib.sha256(SECRET.encode()).digest(),text.encode(),hashlib.sha256).digest()).decode().rstrip('=')
                            self.expected=proof('phone');send(self,dict(type='challenge',nonce=self.computerNonce,proof=proof('computer')))
                        elif any(c.relay and c.welcomed for c in clients):
                            assert msg.get('pairing',{}).get('secret')==SECRET
                            state['pending']=True;state['directInput']=False;log('candidate-pending')
                            if state['allow']:welcome(self,True)
                        else:welcome(self)
                    elif typ=='answer' and self.relay:
                        assert hmac.compare_digest(msg.get('proof',''),self.expected)
                        welcome(self)
                    elif typ=='ping':send(self,dict(type='pong',at=msg['at']))
                    elif typ=='event':
                        log('event',route='relay' if self.relay else 'direct',event=msg.get('event'),payload=msg.get('payload'))
                        if msg.get('event')=='handoff-end':
                            state['marker']=True
                            if state['autoAck']:ack()
        except (OSError,ValueError,ConnectionError):pass
        finally:
            with lock:clients.discard(self);log('closed',route='relay' if self.relay else 'direct',welcomed=self.welcomed)
            self.close_connection=True
class Control(BaseHTTPRequestHandler):
    def log_message(self,*_):pass
    def do_GET(self):
        u=urlparse(self.path);q={k:v[0] for k,v in parse_qs(u.query).items()}
        with lock:
            if u.path=='/reset':
                for c in list(clients):
                    try:c.connection.shutdown(socket.SHUT_RDWR)
                    except OSError:pass
                events.clear();reset();state['mode']=q.get('mode','gamepad')
            elif u.path=='/block':
                state['blocked']=True
                for c in list(clients):
                    if not c.relay:
                        try:c.connection.shutdown(socket.SHUT_RDWR)
                        except OSError:pass
            elif u.path=='/unblock':state['blocked']=False
            elif u.path=='/stage':state['stage']=q.get('name','review');log('stage',name=state['stage'])
            elif u.path in ['/host-off','/host-on']:
                state['host']=u.path=='/host-on'
                for c in list(clients):
                    if c.relay:send(c,room(state['host']))
                log('presence',host=state['host'])
            elif u.path=='/candidate-close':
                payload=struct.pack('!H',int(q.get('code','4003')))+q.get('reason','Removed').encode()
                for c in list(clients):
                    if not c.relay and not c.welcomed:
                        with c.write_lock:c.connection.sendall(bytes([0x88,len(payload)])+payload)
            elif u.path=='/direct-host-off':
                for c in list(clients):
                    if not c.relay and c.welcomed:send(c,room(False))
            elif u.path=='/promote':
                delay=float(q.get('delay','0'))
                if delay:threading.Timer(delay,promote).start()
                else:promote()
            elif u.path=='/ack':state['autoAck']=True;ack()
            result=snapshot()
        data=json.dumps(result).encode();self.send_response(200);self.send_header('Content-Type','application/json');self.send_header('Content-Length',str(len(data)));self.end_headers();self.wfile.write(data)
ctx=ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER);ctx.load_cert_chain(cert,CERTS/'review-key.pem')
for port in [49647,49648]:
    server=ThreadingHTTPServer(('127.0.0.1',port),WS);server.socket=ctx.wrap_socket(server.socket,server_side=True);threading.Thread(target=server.serve_forever,daemon=True).start()

print('Pinned direct 49647, authenticated loopback relay 49648, controls http://127.0.0.1:49649/',flush=True)
ThreadingHTTPServer(('127.0.0.1',49649),Control).serve_forever()

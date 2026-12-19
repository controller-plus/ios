// Disposable loopback host for RemoteModeUITests. Node only; no dependencies.
// node tests/remote_mode_fixture.cjs (port 49521)
const http = require('node:http');
const crypto = require('node:crypto');
const fs = require('node:fs');
const clients = new Set();
let events = [], joins = 0, preferred = 'remote', mode = 'remote';
let modes = ['remote', 'gamepad', 'wheel', 'flight'];
let feedback = [], title = 'Local mode fixture';
const evidence = process.env.REMOTE_MODE_EVIDENCE;
function state() { return {events, joins, preferred, mode, modes, feedback, active: clients.size}; }
function save() { if (evidence) fs.writeFileSync(evidence, JSON.stringify(state(), null, 2)); }
function frame(socket, value, opcode = 1) {
  const data = Buffer.isBuffer(value) ? value : Buffer.from(JSON.stringify({v: 1, ...value}));
  const header = Buffer.alloc(data.length < 126 ? 2 : 4);
  header[0] = 0x80 | opcode;
  if (data.length < 126) header[1] = data.length;
  else { header[1] = 126; header.writeUInt16BE(data.length, 2); }
  if (!socket.destroyed) socket.write(Buffer.concat([header, data]));
}
function view(socket) {
  frame(socket, {type: 'view', view: {
    kind: mode === 'remote' ? 'remote' : 'gamepad', title, modes, feedback,
    buttons: [{id: 'face.south', label: 'Swing'}, {id: 'face.east', label: 'Feed'}],
    instruments: {lcd: ['RACKET DEMO', 'MOTION ON', 'SWING / FEED']},
  }});
}
function receive(socket, message) {
  if (message.type === 'hello') {
    joins++;
    frame(socket, {type: 'welcome', playerId: 'p1', resume: 'local-mode-fixture-seat', connection: {route: 'developer'}, features: []});
    frame(socket, {type: 'state', room: {host: true, players: [{id: 'p1', name: 'Player', connected: true}]}, game: {}});
    view(socket); save();
  } else if (message.type === 'ping') frame(socket, {type: 'pong', at: message.at});
  else if (message.type === 'event' && message.event === 'controller-mode') {
    events.push({join: joins, ...message});
    if (modes.includes(message.payload?.mode)) mode = message.payload.mode;
    // Echo the matching view, as an SDK game does. It must not cause another event.
    view(socket); save();
  } else if (message.type === 'event' && message.event === 'feedback-result') { events.push(message); save(); }
}
const server = http.createServer((request, response) => {
  const url = new URL(request.url, 'http://127.0.0.1');
  if (url.pathname === '/reset') {
    events = []; joins = 0; preferred = mode = 'remote'; modes = ['remote', 'gamepad', 'wheel', 'flight']; feedback = []; title = 'Local mode fixture';
  } else if (url.pathname === '/view') {
    if (url.searchParams.has('feedback')) feedback = url.searchParams.get('feedback').split(',').filter(Boolean);
    if (url.searchParams.has('title')) title = url.searchParams.get('title');
    if (url.searchParams.has('preferred')) {
      preferred = mode = url.searchParams.get('preferred');
      modes = [preferred, ...['remote', 'gamepad', 'wheel', 'flight'].filter(value => value !== preferred)];
    }
    for (const socket of clients) view(socket);
  } else if (url.pathname === '/feedback') {
    const mode = url.searchParams.get('mode') || 'rumble', id = url.searchParams.get('id') || 'playtest-fire';
    for (const socket of clients) frame(socket, {type:'feedback', mode, id,
      ...(mode === 'rumble' ? {low:.8,high:.6,durationMs:160} : {cue:'game.hit'})});
  } else if (url.pathname === '/drop') {
    for (const socket of clients) socket.destroy();
  }
  save(); response.writeHead(200, {'Content-Type': 'application/json'}); response.end(JSON.stringify(state()));
});
server.on('upgrade', (request, socket, head) => {
  if (request.url !== '/ws' || typeof request.headers['sec-websocket-key'] !== 'string') return socket.destroy();
  const accept = crypto.createHash('sha1').update(request.headers['sec-websocket-key']+'258EAFA5-E914-47DA-95CA-C5AB0DC85B11').digest('base64');
  socket.write('HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: '+accept+'\r\n\r\n');
  clients.add(socket); socket.on('error', () => {}); socket.on('close', () => { clients.delete(socket); save(); });
  let pending = Buffer.alloc(0);
  function consume(chunk) {
    pending = Buffer.concat([pending, chunk]);
    while (pending.length >= 2) {
      const opcode = pending[0] & 15, masked = Boolean(pending[1] & 128);
      let length = pending[1] & 127, offset = 2;
      if (length === 126) { if (pending.length < 4) return; length = pending.readUInt16BE(2); offset = 4; }
      if (length === 127 || !masked || length > 65535) return socket.destroy();
      if (pending.length < offset+4+length) return;
      const mask = pending.subarray(offset, offset+4), data = Buffer.from(pending.subarray(offset+4, offset+4+length));
      for (let index = 0; index < data.length; index++) data[index] ^= mask[index%4];
      pending = pending.subarray(offset+4+length);
      if (opcode === 8) { frame(socket, data, 8); socket.end(); return; }
      if (opcode === 9) frame(socket, data, 10);
      if (opcode === 1) { try { receive(socket, JSON.parse(data)); } catch {} }
    }
  }
  socket.on('data', consume); if (head.length) consume(head);
});
server.listen(49521, '127.0.0.1', () => console.log('Local mode fixture on 49521'));

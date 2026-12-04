#!/usr/bin/env node
// Minimal rex.control.v1 WebSocket client over Unix domain socket for headless
// Rex lifecycle tests (Node used only because Bash cannot speak WebSocket).
// Usage: node app-client.mjs <socket-path> <session-id>
// Prints "ATTACHED <client_id>" on stdout once attached.
// Signals: SIGUSR1 = clean session.detach + close; SIGTERM = WS close; SIGUSR2 = abrupt socket destroy ("lost").
import http from 'node:http';
import crypto from 'node:crypto';

const [socketPath, sessionId] = process.argv.slice(2);
if (!socketPath || !sessionId) {
  console.error('Usage: app-client.mjs <socket-path> <session-id>');
  process.exit(2);
}

function encodeFrame(opcode, payload) {
  const data = Buffer.isBuffer(payload) ? payload : Buffer.from(payload, 'utf8');
  const mask = crypto.randomBytes(4);
  let header;
  if (data.length < 126) {
    header = Buffer.alloc(2);
    header[0] = 0x80 | opcode;
    header[1] = 0x80 | data.length;
  } else if (data.length < 65536) {
    header = Buffer.alloc(4);
    header[0] = 0x80 | opcode;
    header[1] = 0x80 | 126;
    header.writeUInt16BE(data.length, 2);
  } else {
    header = Buffer.alloc(10);
    header[0] = 0x80 | opcode;
    header[1] = 0x80 | 127;
    header.writeBigUInt64BE(BigInt(data.length), 2);
  }
  const masked = Buffer.alloc(data.length);
  for (let i = 0; i < data.length; i++) masked[i] = data[i] ^ mask[i & 3];
  return Buffer.concat([header, mask, masked]);
}

const key = crypto.randomBytes(16).toString('base64');
const req = http.request({
  socketPath,
  path: '/api/control',
  headers: {
    Host: 'localhost',
    Upgrade: 'websocket',
    Connection: 'Upgrade',
    'Sec-WebSocket-Key': key,
    'Sec-WebSocket-Version': '13',
    'Sec-WebSocket-Protocol': 'rex.control.v1',
  },
});

req.on('error', err => {
  console.error(`app-client connect error: ${err.message}`);
  process.exit(1);
});

req.on('response', res => {
  console.error(`app-client unexpected HTTP ${res.statusCode}`);
  process.exit(1);
});

req.on('upgrade', (_res, socket, head) => {
  let buf = head && head.length ? Buffer.from(head) : Buffer.alloc(0);
  let clientId = '';
  let nextId = 1;
  let detaching = false;

  const sendJson = obj => socket.write(encodeFrame(0x1, JSON.stringify(obj)));

  function handleMessage(text) {
    const msg = JSON.parse(text);
    if (msg.type === 'welcome') {
      clientId = msg.client_id ?? msg.client?.client_id ?? 'unknown';
      sendJson({
        type: 'request',
        id: String(nextId++),
        method: 'session.attach',
        payload: { session_id: sessionId },
      });
    } else if (msg.type === 'response') {
      if (msg.error) {
        console.error(`app-client RPC error: ${JSON.stringify(msg.error)}`);
        process.exit(1);
      }
      if (msg.id === '1') {
        process.stdout.write(`ATTACHED ${clientId}\n`);
      } else if (detaching) {
        socket.write(encodeFrame(0x8, Buffer.alloc(0)));
        socket.end(() => process.exit(0));
      }
    }
  }

  function drain() {
    while (buf.length >= 2) {
      const opcode = buf[0] & 0x0f;
      const masked = (buf[1] & 0x80) !== 0;
      let len = buf[1] & 0x7f;
      let offset = 2;
      if (len === 126) {
        if (buf.length < 4) return;
        len = buf.readUInt16BE(2);
        offset = 4;
      } else if (len === 127) {
        if (buf.length < 10) return;
        len = Number(buf.readBigUInt64BE(2));
        offset = 10;
      }
      if (masked) offset += 4;
      if (buf.length < offset + len) return;
      const payload = buf.subarray(offset, offset + len);
      buf = buf.subarray(offset + len);
      if (opcode === 0x1) handleMessage(payload.toString('utf8'));
      else if (opcode === 0x9) socket.write(encodeFrame(0xa, payload));
      else if (opcode === 0x8) {
        socket.write(encodeFrame(0x8, Buffer.alloc(0)));
        socket.end(() => process.exit(0));
      }
    }
  }

  socket.on('data', chunk => {
    buf = Buffer.concat([buf, chunk]);
    drain();
  });
  socket.on('error', () => process.exit(1));
  socket.on('close', () => {
    if (!detaching) process.exit(0);
  });

  process.on('SIGUSR1', () => {
    if (detaching) return;
    detaching = true;
    sendJson({
      type: 'request',
      id: String(nextId++),
      method: 'session.detach',
      payload: { session_id: sessionId },
    });
  });
  process.on('SIGTERM', () => {
    detaching = true;
    try { socket.write(encodeFrame(0x8, Buffer.alloc(0))); } catch {}
    socket.end(() => process.exit(0));
  });
  process.on('SIGUSR2', () => {
    socket.destroy();
    process.exit(0);
  });

  sendJson({
    type: 'hello',
    protocol: 'rex.control.v1',
    client: { kind: 'app', name: 'lab-app' },
  });
  drain();
});

req.end();

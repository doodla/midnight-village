// A socket still opening on a network that never answers is really given up when the
// app closes it: Chromium opens no second one to the address while it is not, so the
// phone would stay without its table for minutes. The app's own channel
// (lib/core/websocket/live_websocket_channel.dart), compiled by hung_socket.dart, in
// Chromium, against a server that answers every socket but the first.
'use strict';
const assert = require('node:assert');
const { execFileSync } = require('node:child_process');
const crypto = require('node:crypto');
const fs = require('node:fs');
const http = require('node:http');
const os = require('node:os');
const path = require('node:path');
const { test } = require('node:test');
const { chromium } = require('playwright');

const GUID = '258EAFA5-E914-47DA-95CA-C5AB0DC85B11';

test('a socket nobody answers, closed while it opens, lets the next one open', async (t) => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'hung-socket-'));
  const code = path.join(dir, 'hung.js');
  execFileSync('dart', ['compile', 'js', '-o', code, path.join(__dirname, 'hung_socket.dart')]);
  let sockets = 0;
  const held = new Set();
  const server = http.createServer((req, res) => {
    const script = req.url === '/hung.js';
    res.writeHead(200, { 'Content-Type': script ? 'text/javascript' : 'text/html' });
    res.end(script ? fs.readFileSync(code) : '<script src="/hung.js"></script>');
  });
  server.on('upgrade', (req, socket) => {
    held.add(socket);
    socket.on('error', () => {});
    if (++sockets === 1) return;
    const accept = crypto.createHash('sha1').update(req.headers['sec-websocket-key'] + GUID).digest('base64');
    socket.write(`HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: ${accept}\r\n\r\n`);
  });
  await new Promise((up) => { server.listen(0, '127.0.0.1', up); });
  const at = `127.0.0.1:${server.address().port}`;
  const browser = await chromium.launch();
  t.after(async () => {
    await browser.close();
    for (const socket of held) socket.destroy();
    server.close();
    fs.rmSync(dir, { recursive: true });
  });
  const opened = async (close) => {
    sockets = 0;
    const page = await browser.newPage();
    await page.goto(`http://${at}/`);
    const ms = await page.evaluate(([url, end]) => window.hung(url, end), [`ws://${at}/ws`, close]);
    await page.close();
    return ms;
  };
  assert.equal(await opened(false), -1, 'Chromium no longer holds the second back: this check proves nothing now');
  const ms = await opened(true);
  assert.ok(ms >= 0, 'the new socket did not open within 5 s: the hung one was not given up');
});

// The local server behind HTTP/2 and TLS, as browsers meet the live one: one shared
// connection for every request, sockets on one of their own.
// usage: node h2_front.mjs <port> <server port> <key.pem> <cert.pem> [http1]
// http1: the same door without HTTP/2, where a browser holds several connections.
import fs from 'node:fs';
import http from 'node:http';
import http2 from 'node:http2';
import https from 'node:https';
import net from 'node:net';

const [port, far, key, cert, only] = process.argv.slice(2);
const tls = { key: fs.readFileSync(key), cert: fs.readFileSync(cert) };
const server =
  only === 'http1'
    ? https.createServer(tls)
    : http2.createSecureServer({ ...tls, allowHTTP1: true });
server.keepAliveTimeout = 0; // the server behind it keeps idle connections open too
const HOP = new Set(['connection', 'keep-alive', 'transfer-encoding', 'upgrade']);
const kept = (headers) =>
  Object.fromEntries(Object.entries(headers).filter(([k]) => !k.startsWith(':') && !HOP.has(k)));

server.on('request', (req, res) => {
  const headers = { ...kept(req.headers), host: `127.0.0.1:${far}` };
  const ask = http.request(
    { host: '127.0.0.1', port: far, method: req.method, path: req.url, headers },
    (answer) => {
      res.writeHead(answer.statusCode, kept(answer.headers));
      answer.pipe(res);
    },
  );
  ask.on('error', () => {
    if (!res.headersSent) res.writeHead(502);
    res.end();
  });
  res.on('close', () => ask.destroy());
  req.pipe(ask);
});

server.on('upgrade', (req, near, head) => {
  const raw = req.rawHeaders.reduce((all, x, i) => all + x + (i % 2 ? '\r\n' : ': '), '');
  const away = net.connect(far, '127.0.0.1', () => {
    away.write(`${req.method} ${req.url} HTTP/1.1\r\n${raw}\r\n`);
    away.write(head);
    near.pipe(away).pipe(near);
  });
  for (const [a, b] of [[near, away], [away, near]]) {
    a.on('error', () => b.destroy());
    a.on('close', () => b.destroy());
  }
});
server.on('sessionError', () => {});
server.on('tlsClientError', () => {});
server.listen(Number(port), '127.0.0.1');

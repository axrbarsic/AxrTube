// Local server for development: node scripts/serve.mjs [port]
// Serves the packed worker (same responses as production). Run "npm run build" first.
import http from 'node:http';
const port = Number(process.argv[2]) || 8080;
const { default: worker } = await import(new URL('../dist/worker.js', import.meta.url) + '?t=' + Date.now());
http.createServer(async (req, res) => {
  const r = await worker.fetch(new Request('http://127.0.0.1:' + port + req.url, { method: req.method }));
  res.writeHead(r.status, Object.fromEntries(r.headers)); res.end(Buffer.from(await r.arrayBuffer()));
}).listen(port, '127.0.0.1', () => console.log('Runner: http://127.0.0.1:' + port + '/'));

// Local preview: node website/serve.mjs, then open http://localhost:4173
import { createServer } from 'node:http';
import { readFile } from 'node:fs/promises';
import { join, normalize, extname } from 'node:path';
const root = import.meta.dirname, types = { '.html': 'text/html', '.css': 'text/css', '.js': 'text/javascript', '.jpg': 'image/jpeg', '.png': 'image/png', '.svg': 'image/svg+xml' };
createServer(async (q, r) => {
  const p = normalize(decodeURIComponent(new URL(q.url, 'http://x').pathname));
  try {
    const f = join(root, p.endsWith('/') ? p + 'index.html' : p); if (!f.startsWith(root)) throw 0;
    const b = await readFile(f); r.writeHead(200, { 'content-type': (types[extname(f)] || 'application/octet-stream') + '; charset=utf-8', 'cache-control': 'no-store' }); r.end(b);
  } catch { r.writeHead(404); r.end('Not found'); }
}).listen(4173, 'localhost', () => console.log('http://localhost:4173'));

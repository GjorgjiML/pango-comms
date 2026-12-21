import http from 'node:http';
import { createReadStream, existsSync, statSync } from 'node:fs';
import { extname, join, normalize, sep } from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = fileURLToPath(new URL('.', import.meta.url));
const DIST = join(__dirname, 'dist');
const PORT = Number(process.env.PORT || 4321);
const HOST = process.env.HOST || '0.0.0.0';

const MIME = {
  '.html': 'text/html; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.mjs': 'text/javascript; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.svg': 'image/svg+xml',
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.jpeg': 'image/jpeg',
  '.webp': 'image/webp',
  '.ico': 'image/x-icon',
  '.woff': 'font/woff',
  '.woff2': 'font/woff2',
  '.txt': 'text/plain; charset=utf-8',
  '.xml': 'application/xml; charset=utf-8',
  '.webmanifest': 'application/manifest+json',
};

function cacheControl(ext, pathname) {
  if (pathname === '/health') return 'no-store';
  if (ext === '.html' || pathname === '/') {
    return 'public, max-age=0, must-revalidate';
  }
  if (['.css', '.js', '.mjs', '.woff', '.woff2', '.png', '.jpg', '.jpeg', '.webp', '.svg', '.ico'].includes(ext)) {
    // Astro fingerprints hashed assets under /_astro/
    if (pathname.startsWith('/_astro/')) {
      return 'public, max-age=31536000, immutable';
    }
    return 'public, max-age=86400';
  }
  return 'public, max-age=3600';
}

function safePath(urlPath) {
  const decoded = decodeURIComponent(urlPath.split('?')[0]);
  const cleaned = normalize(decoded).replace(/^(\.\.[/\\])+/, '');
  const absolute = join(DIST, cleaned);
  if (!absolute.startsWith(DIST + sep) && absolute !== DIST) {
    return null;
  }
  return absolute;
}

function send(res, status, body, headers = {}) {
  res.writeHead(status, headers);
  res.end(body);
}

const server = http.createServer((req, res) => {
  const method = req.method || 'GET';
  if (method !== 'GET' && method !== 'HEAD') {
    send(res, 405, 'Method Not Allowed', { Allow: 'GET, HEAD' });
    return;
  }

  const url = new URL(req.url || '/', `http://${req.headers.host || 'localhost'}`);
  const pathname = url.pathname;

  if (pathname === '/health') {
    send(res, 200, 'OK', {
      'Content-Type': 'text/plain; charset=utf-8',
      'Cache-Control': 'no-store',
    });
    return;
  }

  let filePath = safePath(pathname === '/' ? '/index.html' : pathname);
  if (!filePath) {
    send(res, 400, 'Bad Request');
    return;
  }

  if (existsSync(filePath) && statSync(filePath).isDirectory()) {
    filePath = join(filePath, 'index.html');
  }

  if (!existsSync(filePath) || !statSync(filePath).isFile()) {
    const fallback = join(DIST, '404.html');
    if (existsSync(fallback)) {
      const ext = '.html';
      res.writeHead(404, {
        'Content-Type': MIME[ext],
        'Cache-Control': cacheControl(ext, pathname),
      });
      if (method === 'HEAD') {
        res.end();
        return;
      }
      createReadStream(fallback).pipe(res);
      return;
    }
    send(res, 404, 'Not Found');
    return;
  }

  const ext = extname(filePath).toLowerCase();
  const type = MIME[ext] || 'application/octet-stream';
  const { size } = statSync(filePath);

  res.writeHead(200, {
    'Content-Type': type,
    'Content-Length': size,
    'Cache-Control': cacheControl(ext, pathname),
    'X-Content-Type-Options': 'nosniff',
  });

  if (method === 'HEAD') {
    res.end();
    return;
  }

  createReadStream(filePath).pipe(res);
});

server.listen(PORT, HOST, () => {
  console.log(`Pango Comms site listening on http://${HOST}:${PORT}`);
});

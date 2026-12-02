// Runs the SAME app as the serverless version, in one container:
//   - the web page from frontend/ (on Lambda, S3 + CloudFront serves it)
//   - the API from lambda/api/index.mjs (on Lambda, API Gateway calls it)
// The handler runs here, in this process. Nothing calls AWS Lambda.
import { readFileSync } from 'node:fs';
import http from 'node:http';
import { hostname } from 'node:os';
import { handler } from './api/index.mjs';

const port = Number(process.env.PORT || 8080);
const MAX_BODY = 64 * 1024;
const host = hostname();

// The page and its files, read once at start-up. config.json tells the page to call this same server.
const file = (name, type) => ({ type, body: readFileSync(new URL(`./frontend/${name}`, import.meta.url)) });
const files = {
  '/': file('index.html', 'text/html; charset=utf-8'),
  '/app.js': file('app.js', 'text/javascript; charset=utf-8'),
  '/styles.css': file('styles.css', 'text/css; charset=utf-8'),
  '/config.json': { type: 'application/json', body: JSON.stringify({ apiUrl: '' }) },
};

// The same security headers that CloudFront adds to the serverless version.
const securityHeaders = {
  'content-security-policy': "default-src 'none'; script-src 'self'; style-src 'self'; connect-src 'self'; img-src data:; base-uri 'none'; form-action 'none'; frame-ancestors 'none'",
  'x-content-type-options': 'nosniff',
  'x-frame-options': 'DENY',
  'referrer-policy': 'no-referrer',
};

// The API routes. /admin/health is not here: its smoke-test token is part of the serverless version only.
const routes = new Set(['GET /', 'GET /items', 'POST /items']);

const send = (res, statusCode, headers, body) => {
  res.writeHead(statusCode, { ...securityHeaders, ...headers, 'x-served-by': host });
  res.end(body);
};

const server = http.createServer((req, res) => {
  const path = new URL(req.url, 'http://localhost').pathname;
  if (path === '/health') return send(res, 200, { 'content-type': 'text/plain' }, 'ok');

  // GET / is both the page and the API's "what is deployed" call: a browser asks for HTML,
  // while fetch(), curl and the smoke test ask for JSON.
  const wantsPage = path !== '/' || (req.headers.accept ?? '').includes('text/html');
  if (req.method === 'GET' && files[path] && wantsPage) {
    return send(res, 200, { 'content-type': files[path].type, 'cache-control': 'no-cache', vary: 'Accept' }, files[path].body);
  }

  let body = '';
  req.setEncoding('utf8');
  req.on('data', (chunk) => {
    body += chunk;
    if (body.length > MAX_BODY) req.destroy();
  });
  req.on('end', async () => {
    const routeKey = `${req.method} ${path}`;
    try {
      // The same event shape API Gateway sends to Lambda.
      const result = await handler({
        routeKey: routes.has(routeKey) ? routeKey : '$default',
        rawPath: path,
        headers: req.headers, // Node lowercases header names, like API Gateway
        body: body || undefined,
      });
      send(res, result.statusCode, { ...result.headers, vary: 'Accept' }, result.body);
    } catch (err) {
      console.error(err);
      send(res, 500, { 'content-type': 'application/json' }, JSON.stringify({ error: 'internal error' }));
    }
  });
});

// Inside the container the server listens on every interface, so the load balancer can reach it.
// Run it locally with: docker run -p 127.0.0.1:8080:8080 ...
server.listen(port, () => console.log(`listening on ${port}, version ${process.env.APP_VERSION}`));
process.on('SIGTERM', () => server.close(() => process.exit(0)));

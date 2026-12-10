// Screenshots of generated docs, in light and dark.
// Usage: node test/browser/screenshots.mjs <docs dir> <out dir> <page>...
// A page can be a full URL, to capture a live site the same way. FULL=1
// captures whole pages, and SCHEMES=light picks the color schemes.
import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';
import { chromium } from 'playwright-core';

const [docsArg, outArg, ...pages] = process.argv.slice(2);
const docs = path.resolve(docsArg);
const out = path.resolve(outArg);
fs.mkdirSync(out, { recursive: true });
const types = { '.png': 'image/png', '.jpg': 'image/jpeg', '.json': 'application/json', '.html': 'text/html', '.js': 'text/javascript', '.css': 'text/css', '.svg': 'image/svg+xml', '.woff2': 'font/woff2' };
const server = http.createServer((req, res) => {
  const file = path.join(docs, decodeURIComponent(new URL(req.url, 'http://x').pathname.slice(6)));
  if (!fs.existsSync(file) || fs.statSync(file).isDirectory()) { res.writeHead(404); return res.end(); }
  res.writeHead(200, { 'content-type': types[path.extname(file)] || 'application/octet-stream' });
  fs.createReadStream(file).pipe(res);
});
await new Promise((resolve) => server.listen(0, resolve));
const base = `http://127.0.0.1:${server.address().port}/docs/`;
const browser = await chromium.launch({ executablePath: '/usr/bin/chromium', args: ['--no-sandbox'] });
for (const scheme of (process.env.SCHEMES || 'light,dark').split(',')) {
  const page = await browser.newPage({ viewport: { width: 1440, height: Number(process.env.HEIGHT || 1000) }, colorScheme: scheme });
  for (const target of pages) {
    const [file, scroll] = target.split('@');
    await page.goto(file.startsWith('http') ? file : base + file, { waitUntil: 'networkidle' }).catch(() => {});
    if (scroll) await page.evaluate((id) => document.getElementById(id)?.scrollIntoView(), scroll);
    await page.waitForTimeout(400);
    const name = target.replace(/^https?:\/\/[^/]+\/?/, 'live-').replace(/[^a-z0-9]+/gi, '-').replace(/-html/, '');
    await page.screenshot({ path: path.join(out, `${name}-${scheme}.png`), fullPage: process.env.FULL === '1' });
  }
  await page.close();
}
await browser.close();
server.close();

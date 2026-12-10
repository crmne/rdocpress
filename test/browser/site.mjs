// Loads pages of a built site in headless Chromium and reports script errors
// and failed requests, then follows links between them the way a reader
// would. Usage: node test/browser/site.mjs <site dir> <page> [<page>...]
// A step "a.html>Text" clicks the link named Text on a.html, and checks that
// the page changed in place (sidebar kept) or loaded in full.
import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';
import { chromium } from 'playwright-core';

const [siteArg, ...steps] = process.argv.slice(2);
const site = path.resolve(siteArg);
const types = { '.html': 'text/html', '.js': 'text/javascript', '.css': 'text/css', '.svg': 'image/svg+xml', '.png': 'image/png', '.jpg': 'image/jpeg', '.json': 'application/json', '.woff2': 'font/woff2', '.ico': 'image/x-icon', '.webmanifest': 'application/manifest+json' };
const server = http.createServer((req, res) => {
  const pathname = decodeURIComponent(new URL(req.url, 'http://x').pathname);
  let file = path.join(site, pathname);
  // Like static hosts: a folder serves its index.html, and /chat goes to /chat/.
  if (fs.existsSync(file) && fs.statSync(file).isDirectory()) {
    if (!pathname.endsWith('/')) { res.writeHead(301, { location: `${pathname}/` }); return res.end(); }
    file = path.join(file, 'index.html');
  }
  if (!fs.existsSync(file)) { res.writeHead(404); return res.end(); }
  res.writeHead(200, { 'content-type': types[path.extname(file)] || 'application/octet-stream' });
  fs.createReadStream(file).pipe(res);
});
await new Promise((resolve) => server.listen(0, resolve));
const base = `http://127.0.0.1:${server.address().port}/`;
const browser = await chromium.launch({ executablePath: '/usr/bin/chromium', args: ['--no-sandbox'] });
const page = await browser.newPage({ viewport: { width: 1440, height: 1000 } });
const problems = [];
page.on('pageerror', (error) => problems.push(`script error on ${page.url()}: ${error.message}`));
page.on('console', (message) => { if (message.type() === 'error') problems.push(`console on ${page.url()}: ${message.text()}`); });
page.on('response', (response) => {
  if (response.status() >= 400 && response.url().startsWith(base)) problems.push(`${response.status()} ${response.url().slice(base.length)} (from ${page.url().slice(base.length)})`);
});
let failed = 0;
const check = (ok, label) => { console.log(`${ok ? 'ok  ' : 'FAIL'} ${label}`); if (!ok) failed += 1; };

for (const step of steps) {
  const [file, linkText] = step.split('>');
  await page.goto(base + file, { waitUntil: 'networkidle' });
  if (!linkText) { check(true, `loaded ${file}`); continue; }

  await page.evaluate(() => { window.__rdocpressMarker = true; });
  const link = page.locator('a', { hasText: linkText }).filter({ visible: true }).first();
  const href = await link.getAttribute('href');
  await link.click();
  await page.waitForLoadState('networkidle');
  await page.waitForTimeout(300);
  const kept = await page.evaluate(() => window.__rdocpressMarker === true);
  const url = page.url().slice(base.length);
  const title = await page.title();
  check(!url.endsWith(file) || href === '#', `${file} > "${linkText}" goes to ${url} (${kept ? 'in place' : 'full load'}), title "${title}"`);
  const heading = await page.locator('#VPContent h1').first().textContent().catch(() => '');
  check(heading && heading.trim().length > 0, `  shows its heading "${(heading || '').trim()}"`);
}

problems.forEach((problem) => console.log(`FAIL ${problem}`));
await browser.close();
server.close();
console.log(failed + problems.length === 0 ? '\nall checks passed' : `\n${failed + problems.length} problems`);
process.exit(failed + problems.length === 0 ? 0 : 1);

// Opens generated docs in headless Chromium and checks what a reader relies
// on: Turbo page changes, active sidebar state, search, and code links.
// Usage: node test/browser/smoke.mjs <docs dir> <screenshot dir>
import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';
import { chromium } from 'playwright-core';

const docs = path.resolve(process.argv[2] || 'tmp/sample-docs');
const shots = path.resolve(process.argv[3] || 'tmp/screenshots');
fs.mkdirSync(shots, { recursive: true });

const types = { '.html': 'text/html', '.js': 'text/javascript', '.css': 'text/css', '.svg': 'image/svg+xml', '.woff2': 'font/woff2', '.md': 'text/markdown' };
// Served under /docs/ so links can't lean on the site root.
const server = http.createServer((req, res) => {
  const url = new URL(req.url, 'http://x');
  if (!url.pathname.startsWith('/docs/')) { res.writeHead(404); return res.end(); }
  let file = path.join(docs, decodeURIComponent(url.pathname.slice(6)));
  if (fs.existsSync(file) && fs.statSync(file).isDirectory()) file = path.join(file, 'index.html');
  if (!fs.existsSync(file)) { res.writeHead(404); return res.end('missing'); }
  res.writeHead(200, { 'content-type': types[path.extname(file)] || 'application/octet-stream' });
  fs.createReadStream(file).pipe(res);
});
await new Promise((resolve) => server.listen(0, resolve));
const base = `http://127.0.0.1:${server.address().port}/docs/`;

const executablePath = ['/usr/bin/chromium', '/usr/bin/chromium-browser', '/usr/bin/google-chrome'].find((p) => fs.existsSync(p));
const browser = await chromium.launch({ executablePath, args: ['--no-sandbox'] });
const failures = [];
const settled = (page, pattern) => page.waitForFunction(
  (source) => new RegExp(source).test(document.documentElement.getAttribute('data-rp-page') || ''),
  pattern.source, { timeout: 10000 }
);
const check = (ok, message) => { console.log(`${ok ? 'ok  ' : 'FAIL'} ${message}`); if (!ok) failures.push(message); };

try {
  const page = await browser.newPage({ viewport: { width: 1440, height: 900 } });
  const errors = [];
  page.on('pageerror', (error) => errors.push(error.message));
  page.on('response', (response) => { if (response.status() >= 400) errors.push(`${response.status()} ${response.url()}`); });
  page.on('console', (msg) => { if (msg.type() === 'error' && !msg.text().startsWith('Failed to load resource')) errors.push(msg.text()); });

  await page.goto(base + 'Sample/Chat.html');
  await page.waitForFunction(() => window.Turbo);
  await page.screenshot({ path: path.join(shots, 'class-light.png'), fullPage: false });

  check(await page.locator('.VPDocAsideOutline .outline-link').count() > 0, 'outline lists the page headings');
  check(await page.locator('#vp-sidebar .VPSidebarItem.is-active a[href$="Sample/Chat.html"]').count() === 1, 'sidebar marks the current class');

  // A sidebar click swaps the content frame only: the window keeps its state.
  await page.evaluate(() => { window.__stayed = true; window.__body = document.body; });
  await page.locator('#vp-sidebar a[href$="docs/guide_md.html"]').click();
  await settled(page, /guide_md\.html$/);
  check(await page.evaluate(() => window.__stayed === true && window.__body === document.body), 'sidebar click changes page without a reload');
  check(await page.locator('#vp-sidebar .VPSidebarItem.is-active a[href$="docs/guide_md.html"]').count() === 1, 'sidebar follows the new page');
  check((await page.title()).startsWith('Guide'), 'title follows the new page');

  // Links in the swapped page resolve from that page, one folder down.
  const codeLink = page.locator('#vp-content-frame a.rp-code-link[title="Sample::Chat"]').first();
  check(await codeLink.count() === 1, 'code example links Sample::Chat');
  await codeLink.click();
  await settled(page, /Sample\/Chat\.html$/);
  check(await page.evaluate(() => window.__stayed === true && window.__body === document.body), 'code link opens the class in place');

  // Back to a page at another depth: the nav and sidebar links still work.
  await page.locator('#vp-sidebar a[href$="/docs/index.html"]').click();
  await settled(page, /docs\/index\.html$/);
  check(await page.locator('#vp-content-frame .custom-block.tip').count() === 1, 'sidebar links still resolve after changing folders');
  check(await page.locator('.vp-code-block-title-text[data-title="app/chat.rb"]').count() === 1, 'code block shows its title');
  check(await page.locator('#vp-content-frame .highlighter-rouge button.copy').count() >= 2, 'code blocks have copy buttons');

  // Search finds methods and opens them in place.
  await page.keyboard.press('Control+k');
  await page.locator('#vp-search-input').fill('with_tool');
  await page.waitForSelector('.VPSearchResult', { timeout: 5000 }).catch(async () => {
    console.log('search debug:', JSON.stringify(await page.evaluate(() => ({
      hidden: document.getElementById('vp-search').hidden,
      url: document.getElementById('vp-search').getAttribute('data-search-index-url'),
      index: window.RDOCPRESS_SEARCH_INDEX ? window.RDOCPRESS_SEARCH_INDEX.length : null,
      results: document.getElementById('vp-search-results').innerHTML.slice(0, 300),
      value: document.getElementById('vp-search-input').value,
      sample: (window.RDOCPRESS_SEARCH_INDEX || []).map((i) => i.title)
    }))), JSON.stringify(errors));
  });
  check((await page.locator('.VPSearchResult .title').first().textContent()).includes('with_tool'), 'search finds a method');
  await page.locator('.VPSearchResult').first().click();
  await settled(page, /Sample\/Chat\.html$/);
  check(await page.waitForURL(/Sample\/Chat\.html#method-i-with_tool$/, { timeout: 3000 }).then(() => true, () => false), 'search result keeps its anchor');
  const [methodTop, atBottom] = await page.evaluate(() => [
    document.getElementById('method-i-with_tool').getBoundingClientRect().top,
    window.scrollY > 0 && window.scrollY + window.innerHeight >= document.documentElement.scrollHeight - 2
  ]);
  check((methodTop > 0 && methodTop < 300) || (atBottom && methodTop < 900), `search result scrolls to the method (top ${Math.round(methodTop)})`);
  check(await page.evaluate(() => window.__stayed === true && window.__body === document.body), 'search result opens in place');

  // Dark mode.
  await page.waitForSelector('#vp-search', { state: 'hidden' });
  await page.locator('.VPNavBarAppearance .theme-toggle').click();
  check(await page.waitForFunction(() => document.documentElement.classList.contains('dark'), null, { timeout: 3000 }).then(() => true, () => false), 'appearance switch turns on dark mode');
  await page.evaluate(() => window.scrollTo(0, 0));
  await page.screenshot({ path: path.join(shots, 'class-dark.png') });

  const home = await browser.newPage({ viewport: { width: 1440, height: 900 } });
  await home.goto(base + 'index.html');
  await home.screenshot({ path: path.join(shots, 'index-light.png') });
  const mobile = await browser.newPage({ viewport: { width: 390, height: 844 } });
  await mobile.goto(base + 'Sample/Chat.html');
  await mobile.screenshot({ path: path.join(shots, 'class-mobile.png') });

  // Opened from disk: no Turbo fetches, links load whole pages, search works.
  const disk = await browser.newPage({ viewport: { width: 1440, height: 900 } });
  await disk.goto('file://' + path.join(docs, 'Sample/Chat.html'));
  await disk.locator('#vp-sidebar a[href$="docs/guide_md.html"]').click();
  await disk.waitForURL(/guide_md\.html$/);
  check((await disk.locator('h1').first().textContent()).includes('Guide'), 'from disk, sidebar links load their page');
  await disk.keyboard.press('Control+k');
  await disk.locator('#vp-search-input').fill('Chat');
  check(await disk.waitForSelector('.VPSearchResult', { timeout: 5000 }).then(() => true, () => false), 'from disk, search works');

  check(errors.length === 0, `no script errors${errors.length ? ': ' + errors.join(' | ') : ''}`);
} finally {
  await browser.close();
  server.close();
}

if (failures.length) {
  console.log(`\n${failures.length} check(s) failed`);
  process.exit(1);
}
console.log('\nall checks passed');

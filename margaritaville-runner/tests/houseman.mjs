// Houseman (from Margaritaville PWA build 24) inside the Runner PWA.
// Run: npm run build && node tests/houseman.mjs
import http from 'node:http';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import { join } from 'node:path';
import { mkdir } from 'node:fs/promises';
const { chromium, devices } = createRequire(import.meta.url)('playwright');
const ROOT = new URL('..', import.meta.url).pathname;
const SHOTS = process.env.SHOTS || join(ROOT, 'tests', 'screenshots');
await mkdir(SHOTS, { recursive: true });
const worker = (await import(join(ROOT, 'dist', 'worker.js'))).default;
let online = true;
const server = http.createServer(async (req, res) => {
  if (!online) { req.socket.destroy(); return; }
  const r = await worker.fetch(new Request('http://127.0.0.1' + req.url, { method: req.method }));
  res.writeHead(r.status, Object.fromEntries(r.headers)); res.end(Buffer.from(await r.arrayBuffer()));
}).listen(0, '127.0.0.1');
await new Promise(r => server.once('listening', r));
const BASE = 'http://127.0.0.1:' + server.address().port + '/';
const browser = await chromium.launch();
const sleep = ms => new Promise(r => setTimeout(r, ms));
const step = name => console.log('  ✓', name);
async function newPage(device = devices['iPhone 13']) {
  const context = await browser.newContext({ locale: 'ru-RU', ...device });
  const page = await context.newPage(), errors = [];
  page.on('pageerror', e => errors.push(String(e)));
  page.on('console', m => { if (m.type() === 'error' && !/Failed to load resource/.test(m.text())) errors.push(m.text()); });
  page.on('response', r => { if (r.status() >= 400) errors.push('HTTP ' + r.status() + ' ' + r.url()); });
  return { context, page, errors };
}
const housemanReady = page => page.waitForFunction(() => window.HousemanApp?.store?.loaded === true && document.querySelector('#app .screen'));

try {
  const { context, page, errors } = await newPage();
  // ---------- Runner untouched ----------
  await page.goto(BASE);
  const runner = { list: { entries: [{ id: 'ritza', done: false }, { id: 'denise', done: true }, { id: 'marie', done: false }], manualOrder: true }, createdAt: Date.parse('2026-12-03T20:00:00') };
  await page.evaluate(r => localStorage.setItem('margaritaville.runner.v1', JSON.stringify(r)), runner);
  await page.reload(); await page.waitForSelector('.row');
  assert.equal(await page.evaluate(() => document.body.dataset.mode), 'runner', 'existing install opens Runner');
  const before = await page.evaluate(() => localStorage.getItem('margaritaville.runner.v1'));
  // Switch from Runner settings
  await page.evaluate(() => Runner.setMode('houseman'));
  await page.waitForLoadState('load'); await housemanReady(page);
  assert.equal(await page.evaluate(() => document.body.dataset.mode), 'houseman');
  assert.equal(await page.evaluate(() => getComputedStyle(document.querySelector('.app')).display), 'none', 'Runner hidden');
  assert.equal(await page.evaluate(() => document.getElementById('css-runner').disabled), true, 'Runner styles off in Houseman');
  assert.equal(await page.evaluate(() => localStorage.getItem('margaritaville.runner.v1')), before, 'Houseman never writes the Runner key');
  await page.screenshot({ path: join(SHOTS, 'houseman-setup.png') });
  step('Runner по умолчанию; переход в Houseman; Runner скрыт, его стили выключены, ключ Runner не тронут');

  // ---------- Houseman works ----------
  const roster = await page.evaluate(() => HousemanApp.settings.get('housekeepers').map(h => h.displayName));
  assert(roster.includes('Katana') && roster.includes('Manise'), 'roster includes Katana and Manise');
  const rooms = await page.evaluate(() => HousemanApp.store.catalog.reduce((n, t) => n + t.rooms.length, 0));
  assert(rooms > 100, 'room catalog loaded');
  await page.locator('.hk-chip', { hasText: 'Denise' }).click();
  await page.waitForSelector('.cart-card .pick');
  const picks = page.locator('.cart-card .pick:not(.reserved)');
  for (let i = 0; i < 3; i++) await picks.nth(i).click();
  await page.waitForFunction(() => document.querySelector('.start-button') && !document.querySelector('.start-button').disabled);
  const selected = await page.$$eval('.cart-card .pick.selected .pick-number', e => e.map(x => x.textContent));
  assert.equal(selected.length, 3);
  await page.locator('.start-button').click();
  await page.waitForFunction(() => HousemanApp.store.selection.workdayLocked === true);
  await page.waitForSelector('.summary-scroll');
  await sleep(600);
  await page.screenshot({ path: join(SHOTS, 'houseman-summary.png') });
  step('Houseman: в составе есть Katana и Manise; каталог загружен; уборщица, 3 комнаты, «Начать», сводка');

  // ---------- Persistence, offline ----------
  await page.evaluate(() => HousemanApp.store.flush());
  await page.evaluate(() => navigator.serviceWorker.ready);
  await page.reload(); await page.waitForFunction(() => !!navigator.serviceWorker.controller); await housemanReady(page);
  await context.setOffline(true); online = false;
  await page.reload(); await housemanReady(page);
  assert.equal(await page.evaluate(() => HousemanApp.store.selection.workdayLocked), true, 'shift restored offline');
  await page.waitForSelector('.summary-scroll');
  await context.setOffline(false); online = true;
  step('смена переживает перезапуск; без сети Houseman открывается из кэша вместе со всеми модулями');

  // ---------- Back to Runner from Houseman settings ----------
  await page.evaluate(() => HousemanApp.settings.set('workMode', 'runner'));
  await page.waitForLoadState('load'); await page.waitForSelector('.row');
  assert.equal(await page.evaluate(() => document.body.dataset.mode), 'runner');
  assert.deepEqual(await page.$$eval('.row .name', e => e.map(x => x.textContent)), ['Ritza', 'Denise', 'Marie']);
  assert.deepEqual(await page.$$eval('.row .banner', e => e.map(x => x.getAttribute('aria-pressed'))), ['false', 'true', 'false']);
  const after = JSON.parse(await page.evaluate(() => localStorage.getItem('margaritaville.runner.v1')));
  assert.deepEqual(after.list, runner.list); assert.equal(after.createdAt, runner.createdAt);
  assert.equal(await page.evaluate(() => document.querySelectorAll('link.css-hm:not([disabled])').length + [...document.querySelectorAll('link.css-hm')].filter(l => !l.disabled).length), 0, 'Houseman styles off in Runner');
  assert.deepEqual(errors, []);
  step('переключатель «Runner» в настройках Houseman возвращает наш Runner; лист, отметки и порядок прежние; ошибок нет');
  await context.close();
  console.log('\nPASS houseman');
} finally { await browser.close(); server.close(); }

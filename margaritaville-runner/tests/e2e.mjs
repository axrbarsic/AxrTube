// End-to-end acceptance checks in Chromium with touch emulation.
// Run: npm test   (needs Playwright with Chromium installed)
import http from 'node:http';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import { mkdtemp, cp, readFile, writeFile, mkdir } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { execFileSync } from 'node:child_process';
const { chromium, devices } = createRequire(import.meta.url)('playwright');
const ROOT = new URL('..', import.meta.url).pathname;
const SHOTS = process.env.SHOTS || join(ROOT, 'tests', 'screenshots');
await mkdir(SHOTS, { recursive: true });

// ---- Server that can switch to a newer release (same origin) ----
const work = await mkdtemp(join(tmpdir(), 'runner-'));
await cp(join(ROOT, 'public'), join(work, 'v2'), { recursive: true });
const sw2 = (await readFile(join(work, 'v2', 'sw.js'), 'utf8')).replace(/const VERSION = '[^']+'/, "const VERSION = 'runner-v1.0.1-test'");
await writeFile(join(work, 'v2', 'sw.js'), sw2);
await writeFile(join(work, 'v2', 'app.js'), (await readFile(join(work, 'v2', 'app.js'), 'utf8')).replace("window.__runner = {", "window.__release = 'v2'; window.__runner = {"));
execFileSync('node', [join(ROOT, 'scripts', 'build-worker.mjs'), join(work, 'v2'), join(work, 'worker-v2.js')]);
const v1 = (await import(join(ROOT, 'dist', 'worker.js'))).default;
const v2 = (await import(join(work, 'worker-v2.js'))).default;
let current = v1, online = true;
const server = http.createServer(async (req, res) => {
  if (!online) { req.socket.destroy(); return; }
  const r = await current.fetch(new Request('http://127.0.0.1' + req.url, { method: req.method }));
  res.writeHead(r.status, Object.fromEntries(r.headers)); res.end(Buffer.from(await r.arrayBuffer()));
}).listen(0, '127.0.0.1');
await new Promise(r => server.once('listening', r));
const BASE = 'http://127.0.0.1:' + server.address().port + '/';

const browser = await chromium.launch();
const results = [];
const step = (name) => { results.push(name); console.log('  ✓', name); };

async function newPage(device = devices['iPhone 13'], extra = {}) {
  const context = await browser.newContext({ locale: 'ru-RU', ...device, ...extra });
  const page = await context.newPage();
  const errors = [];
  page.on('pageerror', e => errors.push(String(e)));
  page.on('console', m => { if (m.type() === 'error') errors.push(m.text()); });
  const cdp = await context.newCDPSession(page);
  return { context, page, errors, cdp };
}
const sleep = ms => new Promise(r => setTimeout(r, ms));
async function center(page, selector) {
  const box = await page.locator(selector).first().boundingBox();
  assert(box, 'no element ' + selector);
  return { x: box.x + box.width / 2, y: box.y + box.height / 2 };
}
async function touch(cdp, type, x, y) {
  await cdp.send('Input.dispatchTouchEvent', { type, touchPoints: type === 'touchEnd' || type === 'touchCancel' ? [] : [{ x, y, id: 1, radiusX: 4, radiusY: 4, force: 1 }] });
}
async function hold(cdp, page, selector, ms = 650) { const p = await center(page, selector); await touch(cdp, 'touchStart', p.x, p.y); await sleep(ms); await touch(cdp, 'touchEnd'); await sleep(60); }
async function tap(cdp, page, selector) { await hold(cdp, page, selector, 60); }
async function swipe(cdp, page, selector, dy, steps = 8) {
  const p = await center(page, selector); await touch(cdp, 'touchStart', p.x, p.y);
  for (let i = 1; i <= steps; i++) { await touch(cdp, 'touchMove', p.x, p.y + dy * i / steps); await sleep(16); }
  await touch(cdp, 'touchEnd'); await sleep(80);
}
async function dragHandle(cdp, page, index, rows, cancel = false) {
  const p = await center(page, `.row:nth-child(${index + 1}) .handle`);
  const step = await page.evaluate(() => { const r = document.querySelectorAll('.row'); return r.length > 1 ? r[1].offsetTop - r[0].offsetTop : 62; });
  await touch(cdp, 'touchStart', p.x, p.y);
  const dy = rows * step, n = 12;
  for (let i = 1; i <= n; i++) { await touch(cdp, 'touchMove', p.x, p.y + dy * i / n); await sleep(20); }
  await sleep(120);
  await touch(cdp, cancel ? 'touchCancel' : 'touchEnd'); await sleep(300);
}
const names = page => page.$$eval('.row .name', els => els.map(e => e.textContent));
const nums = page => page.$$eval('.row .num', els => els.map(e => e.textContent));
const done = page => page.$$eval('.row .banner', els => els.map(e => e.getAttribute('aria-pressed') === 'true'));
const counter = page => page.$eval('#counter', el => el.hidden ? null : el.textContent);
const stored = page => page.evaluate(() => JSON.parse(localStorage.getItem('margaritaville.runner.v1')));
async function pick(cdp, page, list) { for (const n of list) await page.locator('.pick-row', { hasText: new RegExp('^' + n + '$') }).click(); }

try {
  // ---------- Scenario 1: clean start and new list ----------
  console.log('Scenario 1');
  let { context, page, errors, cdp } = await newPage();
  await page.goto(BASE);
  await page.waitForSelector('#empty:not([hidden])');
  assert.equal(await counter(page), null);
  assert.equal(await page.textContent('#emptyTitle'), 'Список на завтра пуст');
  const today = await page.evaluate(() => new Intl.DateTimeFormat('ru', { day: 'numeric', month: 'short' }).format(new Date()));
  assert.equal(await page.textContent('#date'), today);
  assert.equal(await page.isVisible('#teamBtn'), false); assert.equal(await page.isVisible('#newBtn'), true);
  await tap(cdp, page, '#newBtn'); assert.equal(await page.isVisible('.panel'), false, 'short tap must not open');
  await hold(cdp, page, '#newBtn');
  await page.waitForSelector('.panel');
  assert.equal(await page.textContent('#pickTitle'), 'Кто работает завтра?');
  assert.equal(await page.$$eval('.pick-row[aria-checked="true"]', e => e.length), 0);
  const confirm = page.locator('.panel .actions .btn.primary');
  assert.equal(await confirm.textContent(), 'Выбери хотя бы одну'); assert.equal(await confirm.isDisabled(), true);
  const pickNames = await page.$$eval('.pick-name', e => e.map(x => x.textContent));
  assert.deepEqual(pickNames, [...pickNames].sort((a, b) => a.localeCompare(b)));
  await pick(cdp, page, ['Ritza', 'Denise', 'Amenda']);
  assert.equal(await confirm.textContent(), 'Готово · 3');
  await confirm.click();
  await page.waitForSelector('.panel', { state: 'detached' });
  assert.deepEqual(await names(page), ['Amenda', 'Denise', 'Ritza']);
  assert.deepEqual(await nums(page), ['1', '2', '3']);
  assert.deepEqual(await done(page), [false, false, false]);
  assert.equal(await counter(page), '0/3');
  let s = await stored(page);
  assert.equal(s.list.manualOrder, false); assert(Math.abs(s.createdAt - Date.now()) < 60000);
  assert.equal(await page.$eval('#sheet', el => el.tagName), 'OL');
  step('чистый запуск, выбор трёх в произвольном порядке, лист по алфавиту 1-2-3, жёлтые, 0/3');

  // ---------- Scenario 2: tap, scroll and hold ----------
  console.log('Scenario 2');
  await tap(cdp, page, '.row:nth-child(2) .banner');
  await swipe(cdp, page, '.row:nth-child(2) .banner', 70);
  await swipe(cdp, page, '.row:nth-child(2) .banner', -70);
  assert.deepEqual(await done(page), [false, false, false]);
  // Move beyond 8 px before the threshold cancels.
  { const p = await center(page, '.row:nth-child(2) .banner'); await touch(cdp, 'touchStart', p.x, p.y); await sleep(150); await touch(cdp, 'touchMove', p.x + 12, p.y); await sleep(500); await touch(cdp, 'touchEnd'); await sleep(60); }
  assert.deepEqual(await done(page), [false, false, false]);
  // Pressed scale feedback.
  { const p = await center(page, '.row:nth-child(2) .banner'); await touch(cdp, 'touchStart', p.x, p.y); await sleep(200);
    assert(await page.$eval('.row:nth-child(2) .banner', el => el.classList.contains('pressing'))); await touch(cdp, 'touchEnd'); await sleep(60); }
  await hold(cdp, page, '.row:nth-child(2) .banner', 1500); // long hold toggles exactly once
  assert.deepEqual(await done(page), [false, true, false]); assert.equal(await counter(page), '1/3');
  assert.equal((await stored(page)).list.entries.find(e => e.id === 'denise').done, true);
  await hold(cdp, page, '.row:nth-child(2) .banner');
  assert.deepEqual(await done(page), [false, false, false]); assert.equal(await counter(page), '0/3');
  await hold(cdp, page, '.row:nth-child(2) .banner');
  // Context menu and selection are suppressed outside inputs.
  assert.equal(await page.$eval('.row .banner', el => !el.dispatchEvent(new MouseEvent('contextmenu', { bubbles: true, cancelable: true }))), true);
  assert.equal(await page.$eval('.row .num', el => getComputedStyle(el).userSelect), 'none');
  step('короткое касание, свайп и сдвиг > 8 px не меняют статус; удержание 1,5 с переключает ровно один раз; второе удержание возвращает; счётчик сразу');

  // ---------- Scenario 3: drag, persistence, alphabetical ----------
  console.log('Scenario 3');
  await dragHandle(cdp, page, 2, -2, true); // cancelled gesture
  assert.deepEqual(await names(page), ['Amenda', 'Denise', 'Ritza']);
  assert.equal((await stored(page)).list.manualOrder, false);
  await dragHandle(cdp, page, 2, -2); // Ritza to the top
  assert.deepEqual(await names(page), ['Ritza', 'Amenda', 'Denise']);
  assert.deepEqual(await nums(page), ['1', '2', '3']);
  assert.equal(await page.isVisible('#alphaBtn'), true);
  await page.reload(); await page.waitForSelector('.row');
  assert.deepEqual(await names(page), ['Ritza', 'Amenda', 'Denise']);
  assert.deepEqual(await done(page), [false, false, true]);
  assert.equal(await counter(page), '1/3');
  await hold(cdp, page, '#alphaBtn');
  assert.deepEqual(await names(page), ['Amenda', 'Denise', 'Ritza']);
  assert.deepEqual(await done(page), [false, true, false]);
  assert.equal(await page.isVisible('#alphaBtn'), false);
  assert.equal((await stored(page)).list.manualOrder, false);
  step('отмена перетаскивания без записи; перетаскивание за ≡; после перезапуска порядок и отметки сохранены; «По алфавиту» сортирует и сохраняет готовность');

  // ---------- Scenario 4: team edit, cancel, new list ----------
  console.log('Scenario 4');
  await dragHandle(cdp, page, 0, 2); // manual: Denise, Ritza, Amenda
  assert.deepEqual(await names(page), ['Denise', 'Ritza', 'Amenda']);
  const createdBefore = (await stored(page)).createdAt;
  await hold(cdp, page, '#teamBtn'); await page.waitForSelector('.panel');
  assert.equal(await page.textContent('#pickTitle'), 'Состав списка');
  assert.deepEqual(await page.$$eval('.pick-row[aria-checked="true"] .pick-name', e => e.map(x => x.textContent)), ['Amenda', 'Denise', 'Ritza']);
  await pick(cdp, page, ['Amenda', 'Luisa']);
  await page.click('.scrim', { position: { x: 20, y: 20 } }); await page.waitForSelector('.panel', { state: 'detached' });
  assert.deepEqual(await names(page), ['Denise', 'Ritza', 'Amenda']);
  await hold(cdp, page, '#teamBtn'); await pick(cdp, page, ['Amenda', 'Luisa']);
  await page.locator('.panel .actions .btn', { hasText: 'Отмена' }).click();
  assert.deepEqual(await names(page), ['Denise', 'Ritza', 'Amenda']);
  await hold(cdp, page, '#teamBtn'); await pick(cdp, page, ['Amenda', 'Luisa']);
  await page.locator('.panel .actions .btn.primary').click();
  assert.deepEqual(await names(page), ['Denise', 'Ritza', 'Luisa']);
  assert.deepEqual(await done(page), [true, false, false]);
  assert.equal((await stored(page)).createdAt, createdBefore);
  // Removed then re-added starts yellow.
  await hold(cdp, page, '#teamBtn'); await pick(cdp, page, ['Denise']); await page.locator('.panel .actions .btn.primary').click();
  await hold(cdp, page, '#teamBtn'); await pick(cdp, page, ['Denise']); await page.locator('.panel .actions .btn.primary').click();
  assert.deepEqual(await names(page), ['Ritza', 'Luisa', 'Denise']); assert.deepEqual(await done(page), [false, false, false]);
  // New list: everything unchecked, resets readiness and manual order.
  await hold(cdp, page, '.row:nth-child(1) .banner');
  await hold(cdp, page, '#newBtn'); await page.waitForSelector('.panel');
  assert.equal(await page.$$eval('.pick-row[aria-checked="true"]', e => e.length), 0);
  await pick(cdp, page, ['Ritza', 'Vida']); await page.locator('.panel .actions .btn.primary').click();
  assert.deepEqual(await names(page), ['Ritza', 'Vida']); assert.deepEqual(await done(page), [false, false]);
  s = await stored(page); assert.equal(s.list.manualOrder, false); assert(s.createdAt >= createdBefore);
  assert.equal(await page.isVisible('#alphaBtn'), false);
  step('«Состав» сохраняет отметки и ручной порядок, новые в конце; затемнённый фон и «Отмена» ничего не меняют; удалённый и добавленный снова жёлтый; новый лист сбрасывает готовность и ручной порядок');

  // ---------- Scenario 5: offline and update ----------
  console.log('Scenario 5');
  await page.evaluate(() => navigator.serviceWorker.ready);
  await page.reload(); await page.waitForFunction(() => !!navigator.serviceWorker.controller);
  online = false; await context.setOffline(true);
  await page.reload(); await page.waitForSelector('.row');
  assert.deepEqual(await names(page), ['Ritza', 'Vida']);
  await hold(cdp, page, '#newBtn'); await pick(cdp, page, ['Kettia', 'Marie', 'Nadia']); await page.locator('.panel .actions .btn.primary').click();
  await hold(cdp, page, '.row:nth-child(2) .banner');
  await dragHandle(cdp, page, 2, -2);
  assert.deepEqual(await names(page), ['Nadia', 'Kettia', 'Marie']);
  await page.reload(); await page.waitForSelector('.row');
  assert.deepEqual(await names(page), ['Nadia', 'Kettia', 'Marie']); assert.deepEqual(await done(page), [false, false, true]);
  step('после первой загрузки без сети: создание, отметка, перестановка и восстановление после перезапуска');
  // New release: old cache replaced, localStorage kept.
  online = true; await context.setOffline(false); current = v2;
  const before = await stored(page);
  await page.evaluate(async () => { const reg = await navigator.serviceWorker.getRegistration(); await reg.update(); });
  await page.waitForFunction(() => window.__release === 'v2', null, { timeout: 15000 });
  await page.waitForSelector('.row');
  assert.deepEqual(await stored(page), before);
  assert.deepEqual(await names(page), ['Nadia', 'Kettia', 'Marie']);
  const keys = await page.evaluate(() => caches.keys());
  assert.deepEqual(keys, ['runner-v1.0.1-test']);
  step('обновление установленной PWA: новый service worker, старый кэш удалён, данные localStorage сохранены, страница перезагружена сама');
  assert.deepEqual(errors, []);
  await context.close(); current = v1;

  // ---------- Storage edge cases ----------
  console.log('Storage');
  ({ context, page, errors, cdp } = await newPage());
  await page.goto(BASE);
  await page.evaluate(() => localStorage.setItem('margaritaville.runner.v1', '{broken json'));
  await page.reload(); await page.waitForSelector('#empty:not([hidden])');
  await page.evaluate(() => localStorage.setItem('margaritaville.runner.v1', JSON.stringify({ list: { entries: [{ id: 'denise', done: true }, { id: 'ghost', done: true }, { id: 'denise', done: false }, { id: 'marie' }], manualOrder: true }, createdAt: 1793926380000 })));
  await page.reload(); await page.waitForSelector('.row');
  assert.deepEqual(await names(page), ['Denise', 'Marie']); assert.equal(await counter(page), '1/2');
  assert(await page.evaluate(() => ['katana', 'manise'].every(id => window.__runner.state.directory.some(e => e.id === id))));
  assert.equal(await page.textContent('#date'), new Intl.DateTimeFormat('ru', { day: 'numeric', month: 'short' }).format(new Date(1793926380000)));
  // Directory revision: an old saved directory receives Katana and Manise once; a deleted id stays deleted.
  await page.evaluate(() => localStorage.setItem('margaritaville.runner.v1', JSON.stringify({ list: { entries: [], manualOrder: false }, createdAt: null,
    directory: [{ id: 'denise', name: 'Denise', color: '#ff614d' }], removed: ['manise'], settings: { lang: 'ru' } })));
  await page.reload(); await page.waitForSelector('#empty:not([hidden])');
  await hold(cdp, page, '#newBtn'); await page.waitForSelector('.panel');
  assert.deepEqual(await page.$$eval('.pick-name', e => e.map(x => x.textContent)), ['Denise', 'Katana']);
  await page.locator('.panel .actions .btn', { hasText: 'Отмена' }).click();
  await page.evaluate(() => localStorage.setItem('margaritaville.runner.v1', JSON.stringify({ list: { entries: [{ id: 'denise', done: true }, { id: 'marie' }], manualOrder: true }, createdAt: 1793926380000 })));
  await page.reload(); await page.waitForSelector('.row');
  // Storage write failure keeps working in memory and warns.
  await page.evaluate(() => { Storage.prototype.setItem = () => { throw new DOMException('QuotaExceededError'); }; });
  await hold(cdp, page, '.row:nth-child(2) .banner');
  assert.equal(await counter(page), '2/2');
  assert.equal(await page.isVisible('#warning'), true);
  assert.equal(await page.$eval('#counter', el => el.classList.contains('all')), true);
  step('повреждённые данные дают пустой лист; дубликаты id отброшены; неизвестный id скрыт и не считается; дата из createdAt; при недоступной записи работа в памяти с предупреждением');
  await context.close();

  // ---------- Settings: directory and language ----------
  console.log('Settings');
  ({ context, page, errors, cdp } = await newPage());
  await page.goto(BASE);
  await hold(cdp, page, '#menu'); await page.waitForSelector('#setTitle');
  await page.locator('.staff', { hasText: 'Kettia' }).locator('.mini', { hasText: 'Изменить' }).click();
  await page.fill('.editor input', 'Kettia Jean-Baptiste Montaigne Dupuis');
  await page.locator('.editor .btn.primary').click();
  await page.locator('.settings-body > .btn').click();
  await page.fill('.editor input', 'Éloïse'); await page.locator('.editor .btn.primary').click();
  await page.locator('.staff', { hasText: 'Wonderline' }).locator('.mini.danger').click();
  await page.locator('.editor .btn.primary', { hasText: 'Удалить' }).click();
  s = await stored(page);
  assert.equal(s.directory.find(e => e.id === 'ketty').name, 'Kettia Jean-Baptiste Montaigne Dupuis');
  assert(s.directory.some(e => e.name === 'Éloïse')); assert(!s.directory.some(e => e.id === 'wonderline'));
  await page.locator('.switch[aria-label="Живые 3D-ячейки"]').click();
  await page.locator('.panel .mini', { hasText: 'Закрыть' }).click();
  await hold(cdp, page, '#emptyPick'); await page.waitForSelector('.panel');
  const order = await page.$$eval('.pick-name', e => e.map(x => x.textContent));
  assert(order.indexOf('Éloïse') > order.indexOf('Denise') && order.indexOf('Éloïse') < order.indexOf('Fabiola'), 'diacritics-insensitive sort');
  await pick(cdp, page, ['Anazine', 'Denise', 'Fabiola', 'Gurlene', 'Kettia Jean-Baptiste Montaigne Dupuis', 'Luisa', 'Marie', 'Miolene', 'Ritza', 'Éloïse']);
  await page.locator('.panel .actions .btn.primary').click();
  const longName = page.locator('.banner', { hasText: 'Kettia' });
  assert(await longName.evaluate(el => { const n = el.querySelector('.name'); return n.scrollWidth > n.clientWidth && getComputedStyle(n).textOverflow === 'ellipsis'; }));
  assert((await longName.getAttribute('aria-label')).startsWith('Kettia Jean-Baptiste Montaigne Dupuis'));
  assert.equal(await page.$eval('body', b => b.classList.contains('depth')), true);
  await hold(cdp, page, '#menu'); await page.selectOption('.setting select', 'en');
  await page.locator('.panel .mini', { hasText: 'Close' }).click();
  assert.equal(await page.textContent('#newBtn span'), 'New list');
  for (const lang of ['uk', 'es', 'ht', 'jam', 'ru']) { await page.evaluate(l => { const s = JSON.parse(localStorage.getItem('margaritaville.runner.v1')); s.settings.lang = l; localStorage.setItem('margaritaville.runner.v1', JSON.stringify(s)); }, lang); await page.reload(); await page.waitForSelector('.row'); assert((await page.textContent('#date')).length > 2); }
  step('справочник: переименование сохраняет id, добавление, удаление с подтверждением; сортировка без учёта диакритики; длинное имя с многоточием и полным именем для доступности; 6 языков');
  assert.deepEqual(errors, []);
  await context.close();

  // ---------- Feedback: iOS haptic path and sound never break actions ----------
  console.log('Feedback');
  ({ context, page, errors, cdp } = await newPage());
  await context.addInitScript(() => { delete Navigator.prototype.vibrate; });
  await page.goto(BASE);
  assert.equal(await page.evaluate(() => typeof navigator.vibrate), 'undefined');
  assert.equal(await page.evaluate(() => Feedback.iosHaptics), true);
  await page.evaluate(() => localStorage.setItem('margaritaville.runner.v1', JSON.stringify({ list: { entries: [{ id: 'denise', done: false }], manualOrder: false }, createdAt: Date.now() })));
  await page.reload(); await page.waitForSelector('.row');
  await page.evaluate(() => { window.__hapticCount = 0; document.addEventListener('change', e => { if (e.target.closest('.haptic-proxy')) window.__hapticCount++; }, true); });
  await hold(cdp, page, '.row .banner');
  assert.deepEqual(await done(page), [true]);
  assert(await page.evaluate(() => window.__hapticCount) >= 2, 'touch and done haptics on iOS path');
  assert.equal(await page.$eval('#counter', el => el.classList.contains('all')), true);
  await hold(cdp, page, '#newBtn'); await page.waitForSelector('.panel');
  await pick(cdp, page, ['Denise']);
  assert.equal(await page.$eval('.pick-row[aria-checked="true"]', el => !!el), true, 'haptic proxy click must not be swallowed or break picking');
  assert.deepEqual(errors, []);
  await context.close();
  step('отклик: на iPhone без vibrate срабатывает системный переключатель-вибро, звуки и вибрация не мешают действиям');

  // ---------- Scenario 6: layout on narrow and regular screens ----------
  console.log('Scenario 6');
  const demo = { list: { entries: ['anazline', 'denise', 'fabiola', 'gurline', 'ketty', 'luisa', 'marie', 'miolene', 'ritza', 'wonderline'].map(id => ({ id, done: id === 'denise' || id === 'miolene' })), manualOrder: false }, createdAt: Date.parse('2026-11-05T19:33:00') };
  for (const [label, device] of [['320', { viewport: { width: 320, height: 568 }, deviceScaleFactor: 2, isMobile: true, hasTouch: true }], ['390', devices['iPhone 13']]]) {
    for (const depth of [false, true]) {
      ({ context, page, errors, cdp } = await newPage(device, { reducedMotion: 'no-preference' }));
      await page.goto(BASE);
      await page.evaluate(([d, depth]) => localStorage.setItem('margaritaville.runner.v1', JSON.stringify({ ...d, settings: { lang: 'ru', depth, rain: true, sound: true } })), [demo, depth]);
      await page.reload(); await page.waitForSelector('.row'); await sleep(700);
      assert.equal(await counter(page), '2/10');
      assert.equal(await page.textContent('#date'), '5 нояб.');
      const layout = await page.evaluate(() => {
        const sc = document.getElementById('scroller'), bar = document.querySelector('.bar'), top = document.querySelector('.top');
        const noHScroll = document.documentElement.scrollWidth <= innerWidth && sc.scrollWidth <= sc.clientWidth;
        sc.scrollTop = sc.scrollHeight;
        const rows = document.querySelectorAll('.row'), last = rows[rows.length - 1].getBoundingClientRect();
        const first = rows[0], banner = first.querySelector('.banner'), num = first.querySelector('.num'), handle = first.querySelector('.handle');
        return { noHScroll, lastAboveBar: last.bottom <= bar.getBoundingClientRect().top, belowHeader: sc.getBoundingClientRect().top >= top.getBoundingClientRect().bottom,
          rowH: first.getBoundingClientRect().height, numW: num.getBoundingClientRect().width, handleW: handle.getBoundingClientRect().width,
          font: getComputedStyle(banner.querySelector('.name')).fontSize, header: top.getBoundingClientRect().height,
          btnH: document.getElementById('newBtn').getBoundingClientRect().height, gap: rows[1].getBoundingClientRect().top - first.getBoundingClientRect().bottom };
      });
      assert(layout.noHScroll, 'horizontal scroll'); assert(layout.lastAboveBar, 'last row hidden under buttons'); assert(layout.belowHeader);
      assert.equal(layout.rowH, 56); assert.equal(layout.numW, 38); assert.equal(layout.handleW, 44); assert.equal(layout.btnH, 48); assert.equal(layout.gap, 6);
      assert(layout.header >= 48); assert.equal(layout.font, label === '320' ? '20px' : '22px');
      await page.evaluate(() => { document.getElementById('scroller').scrollTop = 0; });
      await page.screenshot({ path: join(SHOTS, `runner-${label}-${depth ? '3d' : 'flat'}.png`) });
      await context.close();
    }
  }
  ({ context, page, errors, cdp } = await newPage());
  await page.goto(BASE); await page.waitForSelector('#empty:not([hidden])'); await sleep(500);
  await page.screenshot({ path: join(SHOTS, 'runner-empty.png') });
  await hold(cdp, page, '#newBtn'); await page.waitForSelector('.panel'); await pick(cdp, page, ['Denise', 'Marie']); await sleep(300);
  await page.screenshot({ path: join(SHOTS, 'runner-picker.png') });
  await context.close();
  step('узкий 320 px и обычный 390 px: без горизонтальной прокрутки, последняя строка выше кнопок, размеры 56/38/44/48/6, шрифт 20/22 px, плоский и 3D режимы, демо 2/10');
  console.log('\nPASS:', results.length, 'groups');
} finally {
  await browser.close(); server.close();
}

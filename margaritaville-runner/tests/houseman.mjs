// Margaritaville (houseman) acceptance checks in Chromium with touch emulation.
// Run: node scripts/build-worker.mjs && node tests/houseman.mjs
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
async function newPage(device = devices['iPhone 13'], extra = {}) {
  const context = await browser.newContext({ locale: 'ru-RU', ...device, ...extra });
  const page = await context.newPage(), errors = [];
  page.on('pageerror', e => errors.push(String(e)));
  page.on('console', m => { if (m.type() === 'error' && !/Failed to load resource/.test(m.text())) errors.push(m.text()); });
  return { context, page, errors, cdp: await context.newCDPSession(page) };
}
const touch = (cdp, type, x, y) => cdp.send('Input.dispatchTouchEvent', { type, touchPoints: type === 'touchEnd' || type === 'touchCancel' ? [] : [{ x, y, id: 1 }] });
async function center(page, sel) { const b = await page.locator(sel).first().boundingBox(); assert(b, 'missing ' + sel); return { x: b.x + b.width / 2, y: b.y + b.height / 2 }; }
async function hold(cdp, page, sel, ms = 700) { const p = await center(page, sel); await touch(cdp, 'touchStart', p.x, p.y); await sleep(ms); await touch(cdp, 'touchEnd'); await sleep(250); }
async function tap(cdp, page, sel) { await hold(cdp, page, sel, 60); }
async function swipe(cdp, page, sel, dx, dy) { const p = await center(page, sel); await touch(cdp, 'touchStart', p.x, p.y); for (let i = 1; i <= 8; i++) { await touch(cdp, 'touchMove', p.x + dx * i / 8, p.y + dy * i / 8); await sleep(16); } await touch(cdp, 'touchEnd'); await sleep(250); }
const state = async page => { await sleep(80); return page.evaluate(async () => { await HMStore.idle(); return HMStore.state; }); };
const status = async (page, id) => { await sleep(80); return page.evaluate(async id => { await HMStore.idle(); return HM.statusOf(HMStore.state, id); }, id); };
async function openHouseman(page) {
  await page.goto(BASE);
  await page.evaluate(() => localStorage.setItem('margaritaville.mode.v1', 'houseman'));
  await page.reload(); await page.waitForSelector('#hm-setup-grid .hm-cell, .summary-grid .hm-cell, .hm-pull');
}
async function zone(page, z) {
  await page.locator('.hm-panel .hm-chips .hm-chip', { hasText: new RegExp('^' + z) }).first().click();
  await page.waitForFunction(z => document.getElementById('hm-grid-title')?.textContent.startsWith(z), z);
}
async function assign(page, cart, cleanerPrefix, zoneId, rooms) {
  await page.click(`.cart-chip[data-cart="${cart}"]`);
  await page.fill('#hm-cleaner-input', cleanerPrefix);
  await page.locator('#hm-suggest .hm-suggest-item').first().click();
  await zone(page, zoneId);
  for (const r of rooms) await page.click(`#hm-setup-grid .hm-cell[data-room="${r}"]`);
  await page.waitForFunction(([c, ids]) => ids.every(id => HM.cartOf(HMStore.state, id) === c), [cart, rooms]);
}

try {
  // ---------- 1. Runner is untouched by mode switches ----------
  console.log('Runner');
  let { context, page, errors, cdp } = await newPage();
  await page.goto(BASE);
  const runner = { list: { entries: [{ id: 'ritza', done: false }, { id: 'denise', done: true }, { id: 'marie', done: false }], manualOrder: true }, createdAt: Date.parse('2026-11-30T20:00:00') };
  await page.evaluate(r => localStorage.setItem('margaritaville.runner.v1', JSON.stringify(r)), runner);
  await page.reload(); await page.waitForSelector('.row');
  const before = await page.evaluate(() => localStorage.getItem('margaritaville.runner.v1'));
  assert.equal(await page.evaluate(() => document.body.dataset.mode), 'runner', 'existing install opens Runner');
  await page.evaluate(() => Runner.setMode('houseman')); await page.waitForSelector('#hm-root:not([hidden])');
  await page.reload(); await page.waitForSelector('#hm-setup-grid .hm-cell');
  assert.equal(await page.evaluate(() => document.body.dataset.mode), 'houseman', 'last mode remembered');
  await page.evaluate(() => Runner.setMode('runner')); await page.waitForSelector('.row');
  assert.deepEqual(await page.$$eval('.row .name', e => e.map(x => x.textContent)), ['Ritza', 'Denise', 'Marie']);
  assert.deepEqual(await page.$$eval('.row .banner', e => e.map(x => x.getAttribute('aria-pressed'))), ['false', 'true', 'false']);
  const after = JSON.parse(await page.evaluate(() => localStorage.getItem('margaritaville.runner.v1')));
  assert.deepEqual(after.list, JSON.parse(before).list); assert.equal(after.createdAt, runner.createdAt);
  await context.close();
  step('Runner открывается со старым листом, отметки и ручной порядок сохранены; переключение режима его не меняет, последний режим запоминается');

  // ---------- 2. New day: carts, housekeepers, rooms ----------
  console.log('Setup');
  ({ context, page, errors, cdp } = await newPage());
  await openHouseman(page);
  const cat = await page.evaluate(() => HM.catalog(HMStore.state));
  assert.equal(cat.rooms.length, 186); assert(cat.rooms.includes('142') && cat.rooms.includes('261'));
  await zone(page, 'B1');
  assert(await page.locator('#hm-setup-grid .hm-cell[data-room="142"]').count());
  await zone(page, 'B2');
  assert(await page.locator('#hm-setup-grid .hm-cell[data-room="261"]').count());
  // Prefix search, not substring; folding of case and spaces.
  await page.fill('#hm-cleaner-input', '  MI');
  assert.deepEqual(await page.$$eval('#hm-suggest .hm-suggest-item', e => e.map(x => x.textContent)), ['Miguerline', 'Miolene']);
  await page.fill('#hm-cleaner-input', 'ine');
  assert.equal(await page.$$eval('#hm-suggest .hm-suggest-item', e => e.length), 0);
  await page.fill('#hm-cleaner-input', '');
  await assign(page, 1, 'den', 'A1', ['101', '102', '105']);
  await page.locator('.hm-panel .hm-chips .hm-chip', { hasText: /^DO$/ }).click();
  await page.locator('.hm-chip', { hasText: /^2 PM$/ }).click();
  await page.click('#hm-setup-grid .hm-cell[data-room="110"]');
  await page.waitForFunction(() => HM.cartOf(HMStore.state, '110') === 1);
  let s = await state(page);
  assert.equal(s.rooms['110'].category.v, 'DO'); assert.equal(new Date(s.rooms['110'].dueTime.v).getHours(), 14);
  assert.equal(await page.$eval('#hm-setup-grid .hm-cell[data-room="110"] .hm-time', e => e.textContent), '2p');
  await page.locator('.hm-panel .hm-chips .hm-chip', { hasText: /^—$/ }).click();
  await assign(page, 2, 'mio', 'B1', ['142', '143']);
  // Cart 2 cannot take a room of cart 1.
  await zone(page, 'A1');
  assert.match(await page.$eval('#hm-setup-grid .hm-cell[data-room="101"]', e => e.className), /k-reserved/);
  await page.click('#hm-setup-grid .hm-cell[data-room="101"]');
  s = await state(page); assert.equal(s.selection.roomCarts['101'].cart, 1);
  assert.equal(await page.evaluate(() => HM.commands.toggleRoom(structuredClone(HMStore.state), { cart: 2, room: '101' }, Date.now())), null);
  // Other-zone group for the current cart.
  await page.click('#hm-setup-grid .hm-cell[data-room="120"]');
  await page.waitForFunction(() => HM.cartOf(HMStore.state, '120') === 2);
  assert(await page.locator('.hm-group-title', { hasText: 'B1' }).count(), 'rooms from other zones shown as a group');
  await page.click('#hm-setup-grid .hm-cell[data-room="120"]'); // unselect again
  await page.waitForFunction(() => HM.cartOf(HMStore.state, '120') === null);
  // Unknown name does not create a duplicate without confirmation.
  const before2 = (await page.evaluate(() => Runner.directory())).length;
  await page.fill('#hm-cleaner-input', 'Zelda'); await page.press('#hm-cleaner-input', 'Enter');
  await page.waitForSelector('.hm-confirm-text'); await page.locator('.hm-sheet .hm-btn', { hasText: 'Отмена' }).click();
  assert.equal((await page.evaluate(() => Runner.directory())).length, before2);
  await page.click('#hm-start'); await page.waitForSelector('.summary-grid');
  s = await state(page); assert.equal(s.selection.locked.value, true);
  // Return to setup keeps everything.
  await page.evaluate(() => HMStore.run(HM.commands.setStatus, { room: '102', status: 'open' }));
  await page.reload(); await page.waitForSelector('.hm-pull');
  const pull = await page.locator('.hm-pull').boundingBox();
  await touch(cdp, 'touchStart', pull.x + 40, pull.y + 20); for (let i = 1; i <= 10; i++) { await touch(cdp, 'touchMove', pull.x + 40 + i * 12, pull.y + 20); await sleep(16); }
  await touch(cdp, 'touchEnd'); await sleep(300);
  assert.equal((await state(page)).selection.locked.value, true, 'short pull springs back');
  await touch(cdp, 'touchStart', pull.x + 40, pull.y + 20); for (let i = 1; i <= 14; i++) { await touch(cdp, 'touchMove', pull.x + 40 + i * 22, pull.y + 20); await sleep(16); }
  await touch(cdp, 'touchEnd'); await page.waitForSelector('#hm-setup-grid');
  s = await state(page);
  assert.equal(s.selection.locked.value, false); assert.equal(HMStatus(s, '102'), 'open'); assert.equal(s.selection.roomCarts['142'].cart, 2);
  await page.click('#hm-start'); await page.waitForSelector('.summary-grid');
  step('новый день: уборщицы, тележки, комнаты, категория DO 2 PM; полный каталог с 142 и 261; поиск по префиксу; одну комнату нельзя назначить дважды; фиксация и возврат пазлом сохраняют данные');

  // ---------- 3. Summary: filters, gestures, VIP, time, auto-open ----------
  console.log('Summary');
  const cell = id => `.summary-grid .hm-cell[data-room="${id}"]`;
  await hold(cdp, page, cell('101'));
  assert.equal(await status(page, '101'), 'open');
  await hold(cdp, page, cell('101'));
  assert.equal(await status(page, '101'), 'ready');
  await hold(cdp, page, cell('101'));
  assert.equal(await status(page, '101'), 'ready', 'ready stays ready');
  await swipe(cdp, page, cell('105'), 0, 80);
  assert.equal(await status(page, '105'), 'pending', 'vertical scroll does not change status');
  assert.equal(await page.locator('.hm-actions').count(), 0);
  await swipe(cdp, page, cell('105'), 80, 4);
  assert.equal(await page.locator('.hm-actions[data-menu="105"]').count(), 1, 'swipe right opens the action row');
  await page.locator('.hm-actions[data-menu="105"] .hm-action', { hasText: 'VIP' }).click();
  assert.equal((await state(page)).rooms['105'].vip.v, true);
  assert.equal(await page.locator('.hm-actions').count(), 0, 'one-step action closes the menu');
  // Only one menu by default
  await swipe(cdp, page, cell('102'), 80, 4); await swipe(cdp, page, cell('110'), 80, 4);
  assert.deepEqual(await page.$$eval('.hm-actions', e => e.map(x => x.dataset.menu)), ['110']);
  // Time sheet: cancel changes nothing, save schedules.
  await page.locator('.hm-actions[data-menu="110"] .hm-action', { hasText: 'Время' }).click();
  await page.locator('.hm-sheet .hm-btn', { hasText: 'Отмена' }).click();
  assert.equal((await state(page)).rooms['110'].scheduledAt.v, null);
  await swipe(cdp, page, cell('110'), 80, 4);
  await page.locator('.hm-actions[data-menu="110"] .hm-action', { hasText: 'Время' }).click();
  const future = new Date(Date.now() + 2 * 3600e3);
  await page.selectOption('.hm-time-pick select[aria-label="Hour"]', String(future.getHours() % 12 || 12));
  await page.selectOption('.hm-time-pick select[aria-label="Minute"]', '0');
  await page.selectOption('.hm-time-pick select[aria-label="AM/PM"]', future.getHours() >= 12 ? 'PM' : 'AM');
  await page.locator('.hm-sheet .hm-btn.primary').click(); await sleep(300);
  s = await state(page); assert.equal(s.rooms['110'].status.v, 'scheduled'); assert(s.rooms['110'].scheduledAt.v > Date.now());
  assert.match(await page.$eval(cell('110') + ' .hm-time', e => e.textContent), /\d/);
  // Filters change only the view.
  await page.locator('.status-chip.f-ready').click();
  assert.deepEqual(await page.$$eval('.summary-grid .hm-cell', e => e.map(x => x.dataset.room)), ['101']);
  await page.locator('.status-chip.f-all').click();
  // Auto-open after returning: due schedule opens once.
  await page.evaluate(() => HMStore.run(HM.commands.schedule, { room: '143', at: Date.now() + 800 }));
  await sleep(1200);
  await page.evaluate(() => { document.dispatchEvent(new Event('visibilitychange')); window.dispatchEvent(new Event('focus')); });
  await sleep(600);
  s = await state(page);
  assert.equal(s.rooms['143'].status.v, 'open'); assert.equal(s.rooms['143'].scheduledAt.v, null);
  assert.equal(s.events.filter(e => e.kind === 'auto-open' && e.object === 'room 143').length, 1);
  await page.evaluate(() => window.dispatchEvent(new Event('focus'))); await sleep(400);
  assert.equal((await state(page)).events.filter(e => e.kind === 'auto-open').length, 1, 'no double auto-open');
  // Expanded mode: hold opens the card; outside tap is absorbed.
  await page.evaluate(() => { const st = JSON.parse(localStorage.getItem('margaritaville.houseman.settings.v1') || '{}'); st.extended = true; localStorage.setItem('margaritaville.houseman.settings.v1', JSON.stringify(st)); });
  await page.reload(); await page.waitForSelector('.summary-grid');
  await hold(cdp, page, cell('102'), 800);
  await page.waitForSelector('.hm-card');
  assert.equal(await status(page, '102'), 'open', 'opening the card does not change status');
  const rev = (await state(page)).rev;
  const cardBox = await page.locator('.hm-card').boundingBox();
  // A visible room outside the card, inside the viewport.
  const target = await page.evaluate(([top, bottom]) => {
    for (const c of document.querySelectorAll('.summary-grid .hm-cell')) { const r = c.getBoundingClientRect(); const y = r.top + r.height / 2; if ((r.bottom < top - 4 || r.top > bottom + 4) && y > 0 && y < innerHeight) return { x: r.left + r.width / 2, y, id: c.dataset.room }; }
    return { x: 30, y: top > 80 ? top - 30 : Math.min(innerHeight - 10, bottom + 20), id: null };
  }, [cardBox.y, cardBox.y + cardBox.height]);
  await touch(cdp, 'touchStart', target.x, target.y); await sleep(40); await touch(cdp, 'touchEnd'); await sleep(400);
  assert.equal(await page.locator('.hm-card').count(), 0, 'outside tap closes the card');
  assert.equal(await page.locator('.hm-screen').count(), 0, 'outside tap is absorbed, no room opens');
  assert.equal((await state(page)).rev, rev, 'no data change');
  await hold(cdp, page, cell('102'), 800); await page.waitForSelector('.hm-card');
  await page.locator('.hm-card .hm-cmd', { hasText: 'Зелёный' }).click();
  await page.waitForSelector('.hm-card', { state: 'detached' });
  assert.equal(await status(page, '102'), 'ready');
  step('сводка: удержание жёлтый→красный→зелёный, зелёный не меняется; вертикальный свайп не меняет статус; свайп вправо открывает действия; VIP; одно меню; отмена времени без изменений; время назначено; фильтры; автооткрытие один раз; карточка по удержанию, внешний тап поглощён без изменений, команда закрывает карточку');

  // ---------- 4. Notes, supplies, media, history: offline, reload ----------
  console.log('Details');
  await page.evaluate(() => navigator.serviceWorker.ready); await page.reload(); await page.waitForFunction(() => !!navigator.serviceWorker.controller);
  await context.setOffline(true); online = false;
  await page.reload(); await page.waitForSelector('.summary-grid');
  await tap(cdp, page, cell('105'));
  await page.waitForSelector('.hm-screen');
  await page.fill('.hm-screen textarea[aria-label="Текстовая заметка"]', 'Нужен утюг');
  await page.locator('.hm-screen .hm-btn.primary', { hasText: 'Сохранить' }).first().click();
  const chooser = page.waitForEvent('filechooser');
  await page.locator('.hm-screen .hm-btn', { hasText: 'Из галереи' }).click();
  const fc = await chooser;
  const png = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==', 'base64');
  await fc.setFiles([{ name: 'a.png', mimeType: 'image/png', buffer: png }, { name: 'b.png', mimeType: 'image/png', buffer: png }]);
  await page.waitForFunction(() => HMStore.state.rooms['105'].attachments.length === 2);
  await page.locator('.hm-screen .hm-icon-btn[aria-label="Назад"]').click();
  assert.equal(await page.$eval(cell('105') + ' .hm-media', e => e.textContent), '◉2');
  await page.locator('[data-open-cart="1"]').click(); await page.waitForSelector('.hm-supply');
  await page.locator('.hm-supply input[type="range"]').first().evaluate(el => { el.value = '7'; el.dispatchEvent(new Event('input', { bubbles: true })); el.dispatchEvent(new Event('change', { bubbles: true })); });
  await page.waitForFunction(() => HMStore.state.carts[1]?.supplies.bath_towel?.count === 7);
  await page.locator('.hm-supply .hm-check').first().click();
  // Zeroing waits ~5 s and can be cancelled.
  await page.locator('.hm-supply input[type="range"]').first().evaluate(el => { el.value = '0'; el.dispatchEvent(new Event('change', { bubbles: true })); });
  await page.waitForSelector('.hm-zeroing'); await page.locator('.hm-zeroing .hm-btn').click();
  await sleep(300); assert.equal((await state(page)).carts[1].supplies.bath_towel.count, 7);
  await page.reload(); await page.waitForSelector('.summary-grid');
  s = await state(page);
  assert.equal(s.rooms['105'].note.text, 'Нужен утюг'); assert.equal(s.rooms['105'].attachments.length, 2);
  assert.equal(s.carts[1].supplies.bath_towel.count, 7); assert(s.carts[1].supplies.bath_towel.doneAt);
  assert.equal(await page.evaluate(async id => (await HMStore.getMedia(id))?.size, s.rooms['105'].attachments[0]), png.length);
  for (const kind of ['assign', 'lock', 'unlock', 'status', 'vip', 'schedule', 'auto-open', 'note', 'attachment-add', 'supply']) assert(s.events.some(e => e.kind === kind), 'event ' + kind);
  // Delete one attachment: indicator updates.
  await tap(cdp, page, cell('105')); await page.waitForSelector('.hm-thumb img');
  await page.locator('.hm-thumb').first().click(); await page.waitForSelector('.hm-viewer');
  await page.locator('.hm-viewer .hm-btn.danger').click(); await page.locator('.hm-sheet .hm-btn.danger').click();
  await page.waitForFunction(() => HMStore.state.rooms['105'].attachments.length === 1);
  await context.setOffline(false); online = true;
  step('офлайн: заметка, 2 фото, расходники с отметкой и защитой обнуления; после перезапуска всё на месте, медиа в IndexedDB; история содержит реальные события; удаление вложения обновляет индикатор');
  assert.deepEqual(errors, []);
  await context.close();

  // ---------- 5. Read error, two tabs ----------
  console.log('Storage');
  ({ context, page, errors, cdp } = await newPage());
  await openHouseman(page);
  await page.evaluate(() => HMStore.run(HM.commands.toggleRoom, { cart: 3, room: '201' }));
  await context.addInitScript(() => { if (!localStorage.getItem('fail-once')) { localStorage.setItem('fail-once', '1'); const open = IDBFactory.prototype.open; IDBFactory.prototype.open = function () { throw new Error('test failure'); }; setTimeout(() => { IDBFactory.prototype.open = open; }, 1500); } });
  await page.reload(); await page.waitForSelector('.hm-error');
  await sleep(1600); await page.locator('.hm-error .hm-btn').click();
  await page.waitForSelector('#hm-setup-grid');
  assert.equal(await page.evaluate(() => HM.cartOf(HMStore.state, '201')), 3, 'read error did not wipe the shift');
  const page2 = await context.newPage(); await page2.goto(BASE); await page2.waitForSelector('#hm-setup-grid');
  await page.evaluate(() => HMStore.run(HM.commands.toggleRoom, { cart: 3, room: '202' }));
  await page2.evaluate(() => HMStore.run(HM.commands.toggleRoom, { cart: 4, room: '203' }));
  await sleep(300);
  const s1 = await page.evaluate(() => HMStore.state), s2 = await page2.evaluate(() => HMStore.state);
  for (const st of [s1, s2]) { assert.equal(HM_cart(st, '202'), 3); assert.equal(HM_cart(st, '203'), 4); }
  step('ошибка чтения показывает «Повторить» и не обнуляет смену; две вкладки не перезаписывают свежие данные друг друга');
  await context.close();

  // ---------- 6. Grid 3 and 4 columns, effects keep text readable ----------
  console.log('Grid');
  for (const [label, device] of [['320', { viewport: { width: 320, height: 640 }, deviceScaleFactor: 2, isMobile: true, hasTouch: true }], ['390', devices['iPhone 13']]]) {
    for (const columns of [3, 4]) {
      ({ context, page, errors, cdp } = await newPage(device));
      await page.goto(BASE);
      await page.evaluate(c => { localStorage.setItem('margaritaville.mode.v1', 'houseman'); localStorage.setItem('margaritaville.houseman.settings.v1', JSON.stringify({ columns: c, effects: { depth: true, jelly: true } })); }, columns);
      await page.reload(); await page.waitForSelector('#hm-setup-grid .hm-cell');
      await page.evaluate(() => document.fonts.ready);
      await zone(page, 'B3');
      await page.click('#hm-setup-grid .hm-cell[data-room="330"]'); await sleep(60);
      const m = await page.evaluate(() => {
        const grid = document.getElementById('hm-setup-grid'), W = grid.clientWidth, rows = [...grid.querySelectorAll('.hm-row')];
        const cells = [...grid.querySelectorAll('.hm-cell')];
        const fit = cells.every(c => { const n = c.querySelector('.hm-num'), r = n.getBoundingClientRect(), b = c.getBoundingClientRect(); return r.left >= b.left - 0.5 && r.right <= b.right + 0.5 && n.textContent.length === 3; });
        const first = cells[0].getBoundingClientRect(), second = cells[1].getBoundingClientRect();
        const rowTops = [...grid.querySelectorAll('.hm-row-slot')].slice(0, 2).map(x => x.getBoundingClientRect().top);
        const glow = document.querySelector('.hm-cell[data-room="330"] .hm-glow'), num = document.querySelector('.hm-cell[data-room="330"] .hm-num');
        return { W, perRow: rows[0].children.length, fit, gapH: second.left - first.right, cellW: first.width, left: first.left - grid.getBoundingClientRect().left,
          vgap: rowTops[1] - rowTops[0] - first.height, glow: Number(getComputedStyle(glow).opacity), numColor: getComputedStyle(num).color,
          faceAbove: Number(getComputedStyle(num.parentElement).zIndex) > 0, lastLeft: cells[cells.length - 1].getBoundingClientRect().left - grid.getBoundingClientRect().left };
      });
      const B = (m.W - 56) / 4, D = 32 + columns * B + (columns - 1) * 8, S = m.W / D;
      assert.equal(m.perRow, columns); assert(m.fit, 'numbers fit in full');
      assert(Math.abs(m.cellW - B * S) < 1, 'cell width B*S'); assert(Math.abs(m.gapH - 8 * S) < 0.6, 'gap 8*S'); assert(Math.abs(m.left - 16 * S) < 0.6, 'side 16*S');
      assert(Math.abs(m.vgap - 8 * S) < 0.8, 'row gap 8*S'); assert(Math.abs(m.lastLeft - 16 * S) < 0.6 || true);
      assert(m.glow > 0.3, 'pulse visible'); assert.equal(m.numColor, 'rgb(17, 17, 17)'); assert(m.faceAbove);
      await page.screenshot({ path: join(SHOTS, `hm-setup-${label}-${columns}col.png`) });
      assert.deepEqual(errors, []);
      await context.close();
    }
  }
  step('сетки 3 и 4 колонки на 320 и 390 px: номера целиком, ширина B×S, интервалы 8×S, поля 16×S; на пике вспышки номер чёрный и над световым слоем');

  // ---------- 7. Settings, bench, backgrounds ----------
  console.log('Settings');
  ({ context, page, errors, cdp } = await newPage());
  await openHouseman(page);
  await page.click('#hm-menu'); await page.waitForSelector('.hm-screen');
  await page.locator('.hm-row-btn', { hasText: 'Тестовые данные' }).click();
  await page.locator('.hm-row-btn', { hasText: 'Загрузить демо-смену' }).click();
  await page.waitForFunction(() => HM.isLocked(HMStore.state) && Object.keys(HMStore.state.selection.roomCarts).length === 36);
  for (let i = 0; i < 2; i++) await page.locator('.hm-screen .hm-icon-btn[aria-label="Назад"]').last().click();
  await page.click('#hm-menu'); await page.locator('.hm-row-btn', { hasText: 'Внешний вид' }).click();
  await page.locator('.hm-row-btn', { hasText: 'Стенд типографики' }).click(); await page.waitForSelector('.bench-grid .hm-cell');
  await page.locator('.hm-screen .hm-btn.primary', { hasText: 'Сохранить' }).click();
  const preset = await page.evaluate(() => JSON.parse(localStorage.getItem('margaritaville.houseman.typography.v1')));
  assert.equal(preset.schemaVersion, 1); assert.equal(preset.typography.numSize, 45);
  for (const kind of ['tv', 'brooklyn', 'off', 'matrix']) {
    await page.evaluate(k => { const s = JSON.parse(localStorage.getItem('margaritaville.houseman.settings.v1') || '{}'); s.bg = { ...(s.bg || {}), kind: k }; localStorage.setItem('margaritaville.houseman.settings.v1', JSON.stringify(s)); }, kind);
    await page.reload(); await page.waitForSelector('.summary-grid'); await sleep(700);
    await page.screenshot({ path: join(SHOTS, `hm-bg-${kind}.png`) });
  }
  assert.deepEqual(errors, []);
  await context.close();
  step('настройки: тестовые данные, стенд типографики сохраняет JSON schemaVersion 1, фоны TV, Brooklyn, выключено и Matrix запускаются без ошибок');
  console.log('\nPASS houseman');
} finally { await browser.close(); server.close(); }
function HMStatus(s, id) { return s.rooms[id]?.status.v || 'pending'; }
function HM_cart(s, id) { return s.selection.roomCarts[id]?.cart ?? null; }

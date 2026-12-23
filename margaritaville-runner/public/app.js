// Margaritaville Runner: evening cart preparation sheet. All data stays on the device.
(() => {
  'use strict';
  const STORAGE_KEY = 'margaritaville.runner.v1';
  const HOLD_MS = 460;
  const MOVE_TOLERANCE = 8;
  const PALETTE = ['#c75ceb', '#ff614d', '#b8eb38', '#52db8c', '#94a8c2', '#00c7d1', '#3894ff', '#f02e5c', '#ffad2e', '#806bff'];
  const BUILTIN = [
    ['amenda', 'Amenda', '#c75ceb'], ['anazline', 'Anazine', '#c75ceb'], ['denise', 'Denise', '#ff614d'],
    ['fabiola', 'Fabiola', '#ff614d'], ['francia', 'Francia', '#b8eb38'], ['gurline', 'Gurlene', '#52db8c'],
    ['kerlange', 'Kerlange', '#94a8c2'], ['ketty', 'Kettia', '#00c7d1'], ['luisa', 'Luisa', '#3894ff'],
    ['marie', 'Marie', '#f02e5c'], ['miguerline', 'Miguerline', '#ffad2e'], ['miolene', 'Miolene', '#ffad2e'],
    ['nadia', 'Nadia', '#00c7d1'], ['ritza', 'Ritza', '#3894ff'], ['vida', 'Vida', '#806bff'], ['wonderline', 'Wonderline', '#b8eb38'],
    ['katana', 'Katana', '#52db8c', 2], ['manise', 'Manise', '#806bff', 2]
  ].map(([id, name, color, since = 1]) => ({ id, name, color, since }));
  // Directory revision: staff added to the built-in list later are merged into a
  // saved directory once, so existing installs get them too. Deleted ids stay deleted.
  const DIRECTORY_VERSION = 2;
  const $ = id => document.getElementById(id);
  const ID_RE = /^[a-z0-9][a-z0-9_-]{0,63}$/i, COLOR_RE = /^#[0-9a-f]{6}$/i;

  // ---------- State and storage ----------
  function detectLang() {
    for (const l of navigator.languages || [navigator.language || '']) {
      const base = String(l).toLowerCase().split('-')[0];
      if (LANGS.includes(base)) return base;
    }
    return 'ru';
  }
  const defaultSettings = () => ({ sound: true, haptics: true, rain: true, depth: false, lang: detectLang() });
  const emptyState = () => ({ list: { entries: [], manualOrder: false }, createdAt: null, directory: BUILTIN.map(({ id, name, color }) => ({ id, name, color })), directoryVersion: DIRECTORY_VERSION, removed: [], settings: defaultSettings() });

  function sanitize(raw) {
    if (!raw || typeof raw !== 'object' || Array.isArray(raw)) throw new Error('bad state');
    const out = emptyState();
    if (Array.isArray(raw.directory)) {
      const seen = new Set();
      out.directory = raw.directory.filter(e => e && typeof e.id === 'string' && ID_RE.test(e.id) && typeof e.name === 'string' && e.name.trim() &&
        typeof e.color === 'string' && COLOR_RE.test(e.color) && !seen.has(e.id) && seen.add(e.id))
        .map(e => ({ id: e.id, name: e.name.trim().slice(0, 60), color: e.color.toLowerCase() }));
      out.removed = Array.isArray(raw.removed) ? [...new Set(raw.removed.filter(id => typeof id === 'string' && ID_RE.test(id)))] : [];
      const savedVersion = Number.isInteger(raw.directoryVersion) ? raw.directoryVersion : 1;
      if (savedVersion < DIRECTORY_VERSION) {
        const have = new Set(out.directory.map(e => e.id)), removed = new Set(out.removed);
        for (const e of BUILTIN) if (e.since > savedVersion && !have.has(e.id) && !removed.has(e.id)) out.directory.push({ id: e.id, name: e.name, color: e.color });
      }
    }
    const list = raw.list && typeof raw.list === 'object' ? raw.list : {};
    if (Array.isArray(list.entries)) {
      const seen = new Set();
      out.list.entries = list.entries.filter(e => e && typeof e.id === 'string' && ID_RE.test(e.id) && !seen.has(e.id) && seen.add(e.id))
        .map(e => ({ id: e.id, done: e.done === true }));
    }
    out.list.manualOrder = list.manualOrder === true;
    out.createdAt = Number.isFinite(raw.createdAt) && raw.createdAt > 0 ? raw.createdAt : null;
    const s = raw.settings && typeof raw.settings === 'object' ? raw.settings : {};
    for (const key of ['sound', 'haptics', 'rain', 'depth']) if (typeof s[key] === 'boolean') out.settings[key] = s[key];
    if (LANGS.includes(s.lang)) out.settings.lang = s.lang;
    return out;
  }
  function load() {
    try {
      const text = localStorage.getItem(STORAGE_KEY);
      return text ? sanitize(JSON.parse(text)) : emptyState();
    } catch { return emptyState(); }
  }
  let persistent = true;
  function save() {
    try { localStorage.setItem(STORAGE_KEY, JSON.stringify(state)); persistent = true; }
    catch { persistent = false; }
    showWarning();
  }
  function probeStorage() {
    try { const k = STORAGE_KEY + '.probe'; localStorage.setItem(k, '1'); localStorage.removeItem(k); }
    catch { persistent = false; }
    showWarning();
  }
  let state = load();
  // Shared staff directory helpers (Runner and Margaritaville use the same stable ids).
  function addEmployeeRecord(rawName, color) {
    const name = String(rawName ?? '').trim().replace(/\s+/g, ' ').slice(0, 40);
    if (!name) return null;
    const base = name.toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/[^a-z0-9]+/g, '-').replace(/^-+|-+$/g, '').slice(0, 40) || 'staff';
    const ids = new Set(state.directory.map(e => e.id)); let id = base, n = 2;
    while (ids.has(id)) id = base + '-' + n++;
    state.directory.push({ id, name, color: COLOR_RE.test(color || '') ? color.toLowerCase() : PALETTE[state.directory.length % PALETTE.length] });
    return id;
  }

  // ---------- Full-screen fit for the iPhone home-screen app ----------
  // iOS standalone web apps can report a viewport shorter than the screen, which
  // leaves an empty band above the home indicator. The app is portrait and fills
  // the whole screen there, so size it to the screen. Android keeps 100dvh.
  const iosStandalone = window.navigator.standalone === true;
  function fitScreen() {
    if (!iosStandalone) return;
    const portrait = window.innerHeight >= window.innerWidth;
    const screenH = portrait ? Math.max(screen.width, screen.height) : Math.min(screen.width, screen.height);
    const h = Math.max(window.innerHeight, document.documentElement.clientHeight, screenH);
    document.documentElement.style.setProperty('--app-h', h + 'px');
  }
  fitScreen();
  window.addEventListener('resize', fitScreen);
  window.addEventListener('orientationchange', () => setTimeout(fitScreen, 300));
  function screenDiagnostics() {
    const probe = document.createElement('div');
    probe.style.cssText = 'position:fixed;visibility:hidden;padding-top:env(safe-area-inset-top);padding-bottom:env(safe-area-inset-bottom)';
    document.body.append(probe);
    const cs = getComputedStyle(probe), top = parseFloat(cs.paddingTop) || 0, bottom = parseFloat(cs.paddingBottom) || 0;
    probe.remove();
    return 'viewport ' + window.innerWidth + '×' + window.innerHeight + ' · screen ' + screen.width + '×' + screen.height +
      ' · safe ' + top + '/' + bottom + ' · app ' + Math.round(document.querySelector('.app').getBoundingClientRect().height) + (iosStandalone ? ' · iOS app' : '');
  }

  // ---------- Helpers ----------
  const tr = () => I18N[state.settings.lang] || I18N.ru;
  const t = (key, vars) => String(tr()[key] ?? I18N.ru[key] ?? key).replace(/\{(\w+)\}/g, (_, k) => vars?.[k] ?? '');
  const collator = () => new Intl.Collator(tr().locale, { sensitivity: 'base', numeric: true });
  const directoryMap = () => new Map(state.directory.map(e => [e.id, e]));
  const byName = () => { const c = collator(); return (a, b) => c.compare(a.name, b.name) || (a.id < b.id ? -1 : a.id > b.id ? 1 : 0); };
  function visibleRows() {
    const dir = directoryMap();
    const rows = state.list.entries.filter(e => dir.has(e.id)).map(e => ({ entry: e, emp: dir.get(e.id) }));
    if (!state.list.manualOrder) { const cmp = byName(); rows.sort((a, b) => cmp(a.emp, b.emp)); }
    return rows;
  }
  function formatDate(ts) {
    const d = new Date(ts), months = tr().months;
    if (months) return d.getDate() + ' ' + months[d.getMonth()];
    try { return new Intl.DateTimeFormat(tr().locale, { day: 'numeric', month: 'short' }).format(d); }
    catch { return d.toLocaleDateString(); }
  }
  function h(tag, attrs, ...children) {
    const el = document.createElement(tag);
    for (const [k, v] of Object.entries(attrs || {})) {
      if (v === undefined || v === null || v === false) continue;
      if (k === 'class') el.className = v;
      else if (k === 'text') el.textContent = v;
      else if (k === 'style') el.style.cssText = v;
      else if (k.startsWith('on')) el.addEventListener(k.slice(2), v);
      else el.setAttribute(k, v === true ? '' : v);
    }
    for (const c of children.flat()) if (c !== null && c !== undefined && c !== false) el.append(c);
    return el;
  }
  const svg = path => { const s = document.createElementNS('http://www.w3.org/2000/svg', 'svg'); s.setAttribute('viewBox', '0 0 24 24'); s.setAttribute('aria-hidden', 'true'); s.innerHTML = path; return s; };
  let toastTimer;
  function toast(text) {
    const el = $('toast'); el.textContent = text; el.hidden = false;
    clearTimeout(toastTimer); toastTimer = setTimeout(() => { el.hidden = true; }, 2400);
  }
  function showWarning() { const w = $('warning'); w.hidden = persistent; if (!persistent) w.textContent = t('storageWarning'); }

  // ---------- Feedback: visual always, haptics and sound when available ----------
  const fx = (kind, opts) => { try { Feedback.fire(kind, opts); } catch {} };
  const unlockAudio = () => { try { Feedback.unlock(); } catch {} };
  const applyFeedbackSettings = () => { try { Feedback.configure({ sound: state.settings.sound, haptics: state.settings.haptics }); } catch {} };
  function bump(el, cls = 'bump') { if (!el) return; el.classList.remove(cls); void el.offsetWidth; el.classList.add(cls); }

  // ---------- Render ----------
  let drag = null, renderPending = false;
  function render() {
    if (drag) { renderPending = true; return; }
    renderPending = false;
    document.documentElement.lang = state.settings.lang === 'jam' ? 'en-JM' : state.settings.lang === 'ht' ? 'ht' : state.settings.lang;
    document.body.classList.toggle('depth', state.settings.depth);
    $('menu').setAttribute('aria-label', t('menu'));
    $('date').textContent = formatDate(state.createdAt ?? Date.now());
    $('teamBtn').querySelector('span').textContent = t('team');
    $('alphaBtn').querySelector('span').textContent = t('alphabet');
    $('newBtn').querySelector('span').textContent = t('newList');
    $('emptyPick').querySelector('span').textContent = t('pickCleaners');
    $('emptyTitle').textContent = t('emptyTitle');
    $('emptyHint').textContent = t('emptyHint');
    $('hint').textContent = t('hint');
    showWarning();
    const rows = visibleRows(), sheet = $('sheet');
    sheet.setAttribute('aria-label', t('listLabel'));
    sheet.replaceChildren(...rows.map((r, i) => rowView(r, i)));
    const empty = rows.length === 0;
    $('empty').hidden = !empty; $('hint').hidden = empty; sheet.hidden = empty;
    $('teamBtn').hidden = empty;
    $('alphaBtn').hidden = empty || !state.list.manualOrder;
    updateCounter(rows);
  }
  function rowView({ entry, emp }, index) {
    return h('li', { class: 'row', 'data-id': entry.id },
      h('span', { class: 'num', 'aria-hidden': 'true', text: String(index + 1) }),
      h('button', { type: 'button', class: 'banner' + (entry.done ? ' done' : ''), 'aria-pressed': String(entry.done), 'aria-label': emp.name + ', ' + t(entry.done ? 'rowReady' : 'rowTodo'), draggable: 'false' },
        h('span', { class: 'name', text: emp.name })),
      h('button', { type: 'button', class: 'handle', 'aria-label': t('dragHandle', { name: emp.name }), draggable: 'false', text: '≡' }));
  }
  function updateCounter(rows = visibleRows()) {
    const c = $('counter'), total = rows.length, done = rows.filter(r => r.entry.done).length;
    c.hidden = total === 0;
    c.textContent = done + '/' + total;
    c.setAttribute('aria-label', t('counterLabel', { done, total }));
    c.classList.toggle('all', total > 0 && done === total);
  }

  // ---------- Hold a name to toggle readiness ----------
  let press = null;
  function cancelPress() {
    if (!press) return;
    clearTimeout(press.timer); press.banner.classList.remove('pressing'); press = null;
  }
  function toggleReady(id, banner) {
    const entry = state.list.entries.find(e => e.id === id);
    if (!entry) return;
    entry.done = !entry.done;
    save();
    const emp = directoryMap().get(id);
    if (banner) {
      banner.classList.toggle('done', entry.done);
      banner.setAttribute('aria-pressed', String(entry.done));
      banner.setAttribute('aria-label', emp.name + ', ' + t(entry.done ? 'rowReady' : 'rowTodo'));
      banner.classList.remove('flash'); void banner.offsetWidth; banner.classList.add('flash');
    }
    const before = $('counter').classList.contains('all');
    updateCounter();
    bump($('counter'));
    fx(entry.done ? 'done' : 'undo');
    if (!before && $('counter').classList.contains('all')) setTimeout(() => { fx('celebrate'); bump($('counter'), 'party'); }, 260);
  }
  $('sheet').addEventListener('pointerdown', e => {
    const banner = e.target.closest('.banner');
    if (!banner || drag || (e.pointerType === 'mouse' && e.button !== 0)) return;
    unlockAudio(); cancelPress();
    fx('touch');
    const id = banner.closest('.row').dataset.id;
    press = { banner, id, pointerId: e.pointerId, x: e.clientX, y: e.clientY };
    banner.classList.add('pressing');
    press.timer = setTimeout(() => {
      if (!press || press.banner !== banner) return;
      press.fired = true; armClickSwallow(); toggleReady(id, banner);
    }, HOLD_MS);
  });
  window.addEventListener('pointermove', e => {
    if (press && e.pointerId === press.pointerId && Math.hypot(e.clientX - press.x, e.clientY - press.y) > MOVE_TOLERANCE) cancelPress();
  }, { passive: true });
  for (const type of ['pointerup', 'pointercancel']) window.addEventListener(type, e => { if (press && e.pointerId === press.pointerId) cancelPress(); });
  $('scroller').addEventListener('scroll', () => { if (press && !press.fired) cancelPress(); }, { passive: true });
  $('sheet').addEventListener('keydown', e => {
    const banner = e.target.closest('.banner');
    if (banner && (e.key === 'Enter' || e.key === ' ')) { e.preventDefault(); if (!e.repeat) toggleReady(banner.closest('.row').dataset.id, banner); }
  });

  // ---------- Hold buttons ----------
  // After a hold fires, the finger's release produces a synthetic click at the
  // same point. Swallow it so it cannot hit a control in a panel that just opened.
  let swallowClick = false, swallow = null;
  function armClickSwallow() { swallowClick = true; }
  const releaseSwallow = e => { if (swallowClick) { swallowClick = false; swallow = { x: e.clientX, y: e.clientY, until: performance.now() + 700 }; } };
  window.addEventListener('pointerup', releaseSwallow, true);
  window.addEventListener('pointercancel', releaseSwallow, true);
  document.addEventListener('click', e => {
    if (e.target.closest?.('.haptic-proxy')) return;
    if (swallowClick) { e.preventDefault(); e.stopPropagation(); return; }
    if (swallow && performance.now() < swallow.until && Math.hypot(e.clientX - swallow.x, e.clientY - swallow.y) < 12) { e.preventDefault(); e.stopPropagation(); }
    swallow = null;
  }, true);
  function holdable(el, action) {
    let hold = null;
    const stop = () => { if (!hold) return; clearTimeout(hold.timer); el.classList.remove('holding'); hold = null; };
    el.addEventListener('pointerdown', e => {
      if (el.disabled || (e.pointerType === 'mouse' && e.button !== 0)) return;
      unlockAudio(); stop(); fx('press');
      el.classList.remove('holding'); void el.offsetWidth; el.classList.add('holding');
      hold = { pointerId: e.pointerId, x: e.clientX, y: e.clientY, timer: setTimeout(() => { stop(); armClickSwallow(); fx('action'); action(el); }, HOLD_MS) };
    });
    el.addEventListener('pointermove', e => { if (hold && e.pointerId === hold.pointerId && Math.hypot(e.clientX - hold.x, e.clientY - hold.y) > MOVE_TOLERANCE) stop(); }, { passive: true });
    for (const type of ['pointerup', 'pointercancel', 'pointerleave']) el.addEventListener(type, e => { if (hold && e.pointerId === hold.pointerId) stop(); });
    el.addEventListener('keydown', e => { if ((e.key === 'Enter' || e.key === ' ') && !e.repeat) { e.preventDefault(); stop(); unlockAudio(); fx('action'); action(el); } });
    el.addEventListener('click', e => e.preventDefault());
  }

  // ---------- Drag to reorder by the handle ----------
  function rowStep(rows) {
    if (rows.length > 1) return rows[1].offsetTop - rows[0].offsetTop;
    return rows[0] ? rows[0].offsetHeight + 6 : 62;
  }
  $('sheet').addEventListener('pointerdown', e => {
    const handle = e.target.closest('.handle');
    if (!handle || drag || (e.pointerType === 'mouse' && e.button !== 0)) return;
    e.preventDefault(); cancelPress(); unlockAudio(); fx('lift');
    const li = handle.closest('.row'), rows = [...$('sheet').children], scroller = $('scroller');
    try { handle.setPointerCapture(e.pointerId); } catch {}
    drag = { handle, li, rows, pointerId: e.pointerId, startY: e.clientY, lastY: e.clientY, startScroll: scroller.scrollTop,
      start: rows.indexOf(li), index: rows.indexOf(li), step: rowStep(rows), raf: 0 };
    li.classList.add('dragging');
    rows.forEach(r => { if (r !== li) r.classList.add('shifting'); });
    drag.raf = requestAnimationFrame(autoScroll);
  });
  function positionDrag() {
    const d = drag, scroller = $('scroller'), n = d.rows.length;
    let delta = d.lastY - d.startY + (scroller.scrollTop - d.startScroll);
    delta = Math.max(-d.start * d.step - 8, Math.min((n - 1 - d.start) * d.step + 8, delta));
    d.li.style.transform = 'translateY(' + delta + 'px) scale(1.02)';
    const index = Math.max(0, Math.min(n - 1, Math.round(d.start + delta / d.step)));
    if (index === d.index) return;
    d.index = index;
    d.rows.forEach((r, j) => {
      if (r === d.li) return;
      let shift = 0;
      if (d.start < index && j > d.start && j <= index) shift = -d.step;
      else if (d.start > index && j >= index && j < d.start) shift = d.step;
      r.style.transform = shift ? 'translateY(' + shift + 'px)' : '';
    });
    const order = d.rows.filter(r => r !== d.li); order.splice(index, 0, d.li);
    order.forEach((r, i) => { r.querySelector('.num').textContent = String(i + 1); });
    fx('step');
  }
  function autoScroll() {
    if (!drag) return;
    const scroller = $('scroller'), rect = scroller.getBoundingClientRect(), edge = 64;
    let speed = 0;
    if (drag.lastY < rect.top + edge) speed = -Math.ceil((rect.top + edge - drag.lastY) / 5);
    else if (drag.lastY > rect.bottom - edge) speed = Math.ceil((drag.lastY - (rect.bottom - edge)) / 5);
    if (speed) {
      const before = scroller.scrollTop;
      scroller.scrollTop = before + Math.max(-18, Math.min(18, speed));
      if (scroller.scrollTop !== before) positionDrag();
    }
    drag.raf = requestAnimationFrame(autoScroll);
  }
  function finishDrag(commit) {
    const d = drag; if (!d) return;
    cancelAnimationFrame(d.raf);
    try { d.handle.releasePointerCapture(d.pointerId); } catch {}
    drag = null;
    if (commit && d.index !== d.start) {
      const visible = visibleRows().map(r => r.entry);
      const [moved] = visible.splice(d.start, 1); visible.splice(d.index, 0, moved);
      const shown = new Set(visible.map(e => e.id));
      state.list.entries = visible.concat(state.list.entries.filter(e => !shown.has(e.id)));
      state.list.manualOrder = true;
      save();
      render();
      fx('drop');
      bump(document.querySelector('.row[data-id="' + CSS.escape(moved.id) + '"]'), 'landed');
    } else {
      fx(commit ? 'drop' : 'cancel');
      d.rows.forEach((r, i) => { r.style.transform = ''; r.classList.remove('dragging'); r.querySelector('.num').textContent = String(i + 1); });
      setTimeout(() => { d.rows.forEach(r => r.classList.remove('shifting')); if (renderPending) render(); }, 200);
    }
  }
  window.addEventListener('pointermove', e => { if (drag && e.pointerId === drag.pointerId) { drag.lastY = e.clientY; positionDrag(); } }, { passive: true });
  window.addEventListener('pointerup', e => { if (drag && e.pointerId === drag.pointerId) finishDrag(true); });
  window.addEventListener('pointercancel', e => { if (drag && e.pointerId === drag.pointerId) finishDrag(false); });
  $('sheet').addEventListener('lostpointercapture', e => { if (drag && e.pointerId === drag.pointerId && e.target === drag.handle) setTimeout(() => { if (drag && e.pointerId === drag.pointerId) finishDrag(false); }, 0); });
  $('scroller').addEventListener('touchmove', e => { if (drag) e.preventDefault(); }, { passive: false });
  $('sheet').addEventListener('keydown', e => {
    const handle = e.target.closest('.handle');
    if (!handle || (e.key !== 'ArrowUp' && e.key !== 'ArrowDown')) return;
    e.preventDefault();
    const id = handle.closest('.row').dataset.id, visible = visibleRows().map(r => r.entry);
    const from = visible.findIndex(x => x.id === id), to = from + (e.key === 'ArrowUp' ? -1 : 1);
    if (to < 0 || to >= visible.length) return;
    const [moved] = visible.splice(from, 1); visible.splice(to, 0, moved);
    const shown = new Set(visible.map(x => x.id));
    state.list.entries = visible.concat(state.list.entries.filter(x => !shown.has(x.id)));
    state.list.manualOrder = true; save(); render(); fx('step');
    document.querySelector('.row[data-id="' + CSS.escape(id) + '"] .handle')?.focus();
  });

  // ---------- Sheets (modal panels) ----------
  let opener = null;
  function openLayer(panel, labelId) {
    opener = document.activeElement;
    const layer = $('layer');
    panel.setAttribute('role', 'dialog'); panel.setAttribute('aria-modal', 'true'); panel.setAttribute('aria-labelledby', labelId);
    layer.replaceChildren(h('div', { class: 'scrim', onclick: () => closeLayer() }), panel);
    layer.hidden = false;
    fx('open');
    document.querySelector('.app').inert = true;
    setTimeout(() => panel.querySelector('button, input, select')?.focus({ preventScroll: true }), 30);
  }
  function closeLayer(silent) {
    if (silent !== true) fx('close');
    const layer = $('layer'); layer.hidden = true; layer.replaceChildren();
    document.querySelector('.app').inert = false;
    opener?.focus?.({ preventScroll: true }); opener = null;
  }
  document.addEventListener('keydown', e => { if (e.key === 'Escape' && !$('layer').hidden) closeLayer(); });
  document.addEventListener('pointerdown', unlockAudio, { capture: true, passive: true });

  function openPicker(mode) {
    const selected = new Set(mode === 'team' ? visibleRows().map(r => r.entry.id) : []);
    const confirm = h('button', { type: 'button', class: 'btn primary' });
    const update = () => { confirm.disabled = selected.size === 0; confirm.textContent = selected.size ? t('pickDone', { n: selected.size }) : t('pickNone'); };
    const staff = [...state.directory].sort(byName());
    const list = h('div', { class: 'pick-list' }, staff.map(emp => {
      const row = h('button', { type: 'button', class: 'pick-row', role: 'checkbox', 'aria-checked': String(selected.has(emp.id)), onclick: () => {
        if (selected.has(emp.id)) selected.delete(emp.id); else selected.add(emp.id);
        row.setAttribute('aria-checked', String(selected.has(emp.id))); update();
        fx(selected.has(emp.id) ? 'select' : 'deselect'); bump(row.querySelector('.check'), 'pop');
      } }, h('span', { class: 'dot', style: 'background:' + emp.color }), h('span', { class: 'pick-name', text: emp.name }),
        h('span', { class: 'check' }, svg('<path d="M5 12.5l4.2 4.2L19 7"/>')));
      return row;
    }));
    confirm.addEventListener('click', () => {
      if (!selected.size) return;
      if (mode === 'team') applyTeam(selected); else applyNew(selected);
      closeLayer(true); render(); fx('confirm');
    });
    update();
    const panel = h('div', { class: 'panel' }, h('div', { class: 'grabber' }),
      h('h2', { id: 'pickTitle', text: t(mode === 'team' ? 'pickTitleTeam' : 'pickTitleNew') }),
      h('p', { class: 'note', text: t(mode === 'team' ? 'pickNoteTeam' : 'pickNoteNew') }),
      list,
      h('div', { class: 'actions' }, h('button', { type: 'button', class: 'btn', text: t('cancel'), onclick: () => closeLayer() }), confirm));
    openLayer(panel, 'pickTitle');
  }
  function applyNew(ids) {
    const dir = directoryMap(), cmp = byName();
    state.list.entries = [...ids].filter(id => dir.has(id)).map(id => dir.get(id)).sort(cmp).map(emp => ({ id: emp.id, done: false }));
    state.list.manualOrder = false;
    state.createdAt = Date.now();
    save();
  }
  function applyTeam(ids) {
    const dir = directoryMap(), cmp = byName();
    const kept = state.list.entries.filter(e => ids.has(e.id) && dir.has(e.id));
    const present = new Set(kept.map(e => e.id));
    const added = [...ids].filter(id => !present.has(id) && dir.has(id)).map(id => dir.get(id)).sort(cmp).map(emp => ({ id: emp.id, done: false }));
    state.list.entries = kept.concat(added);
    if (state.createdAt === null) state.createdAt = Date.now();
    save();
  }
  function sortAlphabetically() {
    const visible = visibleRows().map(r => r.entry), cmp = byName(), dir = directoryMap();
    visible.sort((a, b) => cmp(dir.get(a.id), dir.get(b.id)));
    const shown = new Set(visible.map(e => e.id));
    state.list.entries = visible.concat(state.list.entries.filter(e => !shown.has(e.id)));
    state.list.manualOrder = false;
    save(); render();
    $('newBtn').focus({ preventScroll: true });
  }

  // ---------- Settings ----------
  function openSettings() {
    const body = h('div', { class: 'settings-body' });
    const panel = h('div', { class: 'panel' }, h('div', { class: 'grabber' }),
      h('div', { class: 'setting' }, h('h2', { id: 'setTitle', text: t('settings') }), h('button', { type: 'button', class: 'mini', text: t('close'), onclick: closeLayer })),
      body);
    let editing = null, confirmDelete = null, error = '';
    const toggle = (key, label, after) => {
      const sw = h('button', { type: 'button', class: 'switch', role: 'switch', 'aria-checked': String(state.settings[key]), 'aria-label': label, onclick: () => {
        state.settings[key] = !state.settings[key]; sw.setAttribute('aria-checked', String(state.settings[key])); save(); applyFeedbackSettings(); after?.(); render();
        fx(state.settings[key] ? 'select' : 'deselect'); notifyShared();
      } });
      return h('div', { class: 'setting' }, h('span', { text: label }), sw);
    };
    function editor(emp) {
      const isNew = !emp.id;
      let color = emp.color;
      const input = h('input', { type: 'text', value: emp.name, maxlength: '40', placeholder: t('namePlaceholder'), 'aria-label': t('namePlaceholder'), autocomplete: 'off', autocapitalize: 'words', enterkeyhint: 'done' });
      const swatches = h('div', { class: 'swatches', role: 'radiogroup', 'aria-label': t('color') }, PALETTE.map(c => {
        const b = h('button', { type: 'button', class: 'swatch', role: 'radio', 'aria-checked': String(c === color), 'aria-label': c, style: 'background:' + c, onclick: () => {
          color = c; swatches.querySelectorAll('.swatch').forEach(s => s.setAttribute('aria-checked', String(s === b))); fx('select'); bump(b, 'pop');
        } });
        return b;
      }));
      const commit = () => {
        const name = input.value.trim().replace(/\s+/g, ' ');
        if (!name) { error = t('nameRequired'); fx('warning'); paint(); return; }
        if (isNew) {
          addEmployeeRecord(name, color);
        } else {
          const target = state.directory.find(e => e.id === emp.id);
          if (target) { target.name = name; target.color = color; }
        }
        editing = null; error = ''; save(); render(); paint(); fx('confirm'); notifyShared();
      };
      input.addEventListener('keydown', e => { if (e.key === 'Enter') { e.preventDefault(); commit(); } });
      setTimeout(() => input.focus(), 20);
      return h('div', { class: 'editor' }, input, swatches, error ? h('p', { class: 'error-text', text: error }) : null,
        h('div', { class: 'actions' }, h('button', { type: 'button', class: 'btn', text: t('cancel'), onclick: () => { editing = null; error = ''; paint(); } }),
          h('button', { type: 'button', class: 'btn primary', text: isNew ? t('add') : t('save'), onclick: commit })));
    }
    function paint() {
      const scroll = body.scrollTop;
      const lang = h('select', { 'aria-label': t('language'), onchange: e => { state.settings.lang = e.target.value; save(); render(); fx('select'); notifyShared(); panel.querySelector('#setTitle').textContent = t('settings'); panel.querySelector('.mini').textContent = t('close'); paint(); } },
        LANGS.map(l => { const o = h('option', { value: l, text: I18N[l].langName }); if (l === state.settings.lang) o.selected = true; return o; }));
      const staff = [...state.directory].sort(byName());
      const modeSeg = h('div', { class: 'seg', role: 'radiogroup', 'aria-label': t('mode') }, [['runner', 'Runner'], ['houseman', 'Houseman']].map(([v, l]) =>
        h('button', { type: 'button', role: 'radio', 'aria-checked': String(mode === v), class: mode === v ? 'on' : '', onclick: () => { if (mode !== v) { fx('select'); setMode(v); } } }, l)));
      body.replaceChildren(
        h('div', { class: 'setting' }, h('span', { text: t('mode') }), modeSeg),
        h('div', { class: 'setting' }, h('span', { text: t('language') }), lang),
        toggle('sound', t('sound'), unlockAudio),
        (() => { const row = toggle('haptics', t('haptics')); row.insertBefore(h('button', { type: 'button', class: 'mini', text: t('testHaptics'), onclick: () => { try { Feedback.test(); } catch {} fx('confirm', { haptics: false }); } }), row.lastChild); return row; })(),
        toggle('rain', t('rain'), () => rain.set(state.settings.rain)),
        toggle('depth', t('depth')),
        h('div', { class: 'section-title', text: t('directory') }),
        ...staff.map(emp => {
          if (editing === emp.id) return editor(emp);
          if (confirmDelete === emp.id) return h('div', { class: 'editor' }, h('p', { text: t('removeConfirm', { name: emp.name }) }), h('p', { class: 'note', text: t('removeNote') }),
            h('div', { class: 'actions' }, h('button', { type: 'button', class: 'btn', text: t('cancel'), onclick: () => { confirmDelete = null; paint(); } }),
              h('button', { type: 'button', class: 'btn primary', text: t('remove'), onclick: () => {
                state.directory = state.directory.filter(e => e.id !== emp.id); if (!state.removed.includes(emp.id)) state.removed.push(emp.id); confirmDelete = null; save(); render(); paint(); fx('drop'); notifyShared();
              } })));
          return h('div', { class: 'staff' }, h('span', { class: 'dot', style: 'background:' + emp.color }), h('span', { class: 'pick-name', text: emp.name }),
            h('button', { type: 'button', class: 'mini', text: t('edit'), onclick: () => { editing = emp.id; confirmDelete = null; error = ''; fx('open'); paint(); } }),
            h('button', { type: 'button', class: 'mini danger', text: t('remove'), 'aria-label': t('remove') + ' ' + emp.name, onclick: () => { confirmDelete = emp.id; editing = null; fx('warning'); paint(); } }));
        }),
        h('p', { class: 'diag', text: screenDiagnostics() + ' · ' + 'v2.0.0' }),
        editing === '__new' ? editor({ id: '', name: '', color: PALETTE[state.directory.length % PALETTE.length] }) :
          h('button', { type: 'button', class: 'btn', style: 'margin-top:12px;width:100%', onclick: () => { editing = '__new'; confirmDelete = null; error = ''; paint(); } }, svg('<path d="M12 5v14M5 12h14"/>'), h('span', { text: t('addEmployee') })));
      body.scrollTop = scroll;
    }
    paint();
    openLayer(panel, 'setTitle');
  }

  // ---------- Global input hygiene ----------
  const editable = el => el?.closest?.('input, textarea, select, [contenteditable="true"]');
  document.addEventListener('contextmenu', e => { if (!editable(e.target)) e.preventDefault(); });
  document.addEventListener('selectstart', e => { if (!editable(e.target)) e.preventDefault(); });
  document.addEventListener('dragstart', e => { if (!editable(e.target)) e.preventDefault(); });

  // ---------- Wire up ----------
  holdable($('menu'), openSettings);
  holdable($('teamBtn'), () => openPicker('team'));
  holdable($('alphaBtn'), sortAlphabetically);
  holdable($('newBtn'), () => openPicker('new'));
  holdable($('emptyPick'), () => openPicker('new'));
  applyFeedbackSettings();
  const rain = MatrixRain.init($('rain'), state.settings.rain);
  probeStorage();
  render();

  // ---------- Modes: Runner (default) and Margaritaville ----------
  const MODE_KEY = 'margaritaville.mode.v1';
  let mode = (() => { try { return localStorage.getItem(MODE_KEY) === 'houseman' ? 'houseman' : 'runner'; } catch { return 'runner'; } })();
  const sharedListeners = new Set();
  function notifyShared() { sharedListeners.forEach(fn => { try { fn(); } catch (e) { console.error(e); } }); }
  function setMode(next) {
    const target = next === 'houseman' ? 'houseman' : 'runner';
    if (target === mode) return;
    try { localStorage.setItem(MODE_KEY, target); } catch {}
    // A clean page per mode: Houseman is an ES-module app with its own listeners and styles.
    location.reload();
  }
  function applyMode() {
    const hm = mode === 'houseman';
    document.body.dataset.mode = mode;
    $('css-runner').disabled = hm;
    document.querySelectorAll('link.css-hm').forEach(link => { link.disabled = !hm; });
    for (const el of [document.querySelector('.app'), $('rain'), document.querySelector('.vignette'), $('layer'), $('toast')]) el.style.display = hm ? 'none' : '';
    $('app').hidden = !hm; $('background').hidden = !hm;
    if (!hm) return;
    if (!$('layer').hidden) closeLayer(true);
    rain.set(false);
    import('./js/hm-boot.js').catch(error => {
      console.error(error);
      const box = document.createElement('div');
      box.style.cssText = 'position:fixed;inset:0;display:grid;place-items:center;gap:12px;padding:24px;background:#040805;color:#fff;font:600 17px system-ui;text-align:center';
      const back = document.createElement('button');
      back.textContent = 'Runner'; back.style.cssText = 'padding:12px 24px;border-radius:14px;border:0;background:#1eff5a;font:800 17px system-ui';
      back.onclick = () => setMode('runner');
      box.append(Object.assign(document.createElement('p'), { textContent: 'Houseman не открылся на этом устройстве.' }), back);
      document.body.append(box);
    });
  }
  window.Runner = {
    get mode() { return mode; }, setMode, palette: PALETTE,
    directory: () => state.directory.map(e => ({ ...e })),
    addEmployee(name, color) { const id = addEmployeeRecord(name, color); if (id) { save(); render(); notifyShared(); } return id; },
    updateEmployee(id, { name, color } = {}) {
      const target = state.directory.find(e => e.id === id); if (!target) return false;
      const n = String(name ?? target.name).trim().replace(/\s+/g, ' ').slice(0, 40); if (!n) return false;
      target.name = n; if (COLOR_RE.test(color || '')) target.color = color.toLowerCase();
      save(); render(); notifyShared(); return true;
    },
    removeEmployee(id) {
      if (!state.directory.some(e => e.id === id)) return false;
      state.directory = state.directory.filter(e => e.id !== id); if (!state.removed.includes(id)) state.removed.push(id);
      save(); render(); notifyShared(); return true;
    },
    shared: () => ({ lang: state.settings.lang, sound: state.settings.sound, haptics: state.settings.haptics }),
    setShared(key, value) {
      if (!['lang', 'sound', 'haptics'].includes(key)) return;
      state.settings[key] = value; save(); applyFeedbackSettings(); render(); notifyShared();
    },
    onChange(fn) { sharedListeners.add(fn); return () => sharedListeners.delete(fn); }
  };
  applyMode();
  // Another tab or an update changed storage: reload state when idle.
  window.addEventListener('storage', e => { if (e.key === STORAGE_KEY && !drag && !press) { state = load(); render(); } });
  setInterval(() => { if (!drag && $('layer').hidden && state.createdAt === null) $('date').textContent = formatDate(Date.now()); }, 60000);

  // ---------- Service worker and updates ----------
  try { if (sessionStorage.getItem('runner.updated')) { sessionStorage.removeItem('runner.updated'); setTimeout(() => toast(t('updated')), 400); } } catch {}
  if ('serviceWorker' in navigator && /^https?:$/.test(location.protocol)) {
    const hadController = !!navigator.serviceWorker.controller;
    let reloading = false;
    const reloadWhenIdle = () => {
      if (reloading) return;
      if (drag || press || !$('layer').hidden || window.Houseman?.busy) { setTimeout(reloadWhenIdle, 800); return; }
      reloading = true;
      try { sessionStorage.setItem('runner.updated', '1'); } catch {}
      location.reload();
    };
    navigator.serviceWorker.addEventListener('controllerchange', () => { if (hadController) reloadWhenIdle(); });
    navigator.serviceWorker.register('sw.js').then(reg => {
      document.addEventListener('visibilitychange', () => { if (!document.hidden) reg.update().catch(() => {}); });
    }).catch(() => {});
  }
  window.__runner = { get state() { return state; } };
})();

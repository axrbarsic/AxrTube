// Margaritaville screens part 2: gestures, cards, room/cart/history screens,
// time sheet, confirmations and the media gallery.
(() => {
  'use strict';
  if (!Houseman._internals().root) Houseman.build();
  const I = Houseman._internals();
  const { h, icon, ICONS, T, ui, run, toast, fx, cleanerById, STATUS_LABEL, CATEGORY_NAME } = I;
  const settings = () => I.settings();
  const overlays = []; // { el, refresh, onClose, kind }

  // ---------- Overlay stack ----------
  function push(el, { refresh, onClose, kind = 'screen' } = {}) {
    const entry = { el, refresh, onClose, kind };
    overlays.push(entry); I.layer.append(el);
    syncInert(); fx('open');
    return entry;
  }
  function pop(entry, { silent } = {}) {
    const i = overlays.indexOf(entry); if (i < 0) return;
    overlays.splice(i, 1); entry.el.remove(); entry.onClose?.();
    syncInert(); if (!silent) fx('close');
    if (I.renderPending) I.render();
  }
  // Only the top overlay accepts input; everything below is inert.
  function syncInert() {
    const app = I.root.querySelector('.hm-app');
    app.inert = overlays.length > 0;
    overlays.forEach((o, i) => { o.el.inert = i !== overlays.length - 1; });
  }
  function refreshOverlays() { for (const o of overlays) o.refresh?.(); }
  document.addEventListener('keydown', e => { if (e.key === 'Escape' && overlays.length && Houseman.visible) pop(overlays[overlays.length - 1]); });

  function screen(title, buildBody, opts = {}) {
    const body = h('div', { class: 'hm-screen-body' });
    const head = h('header', { class: 'hm-screen-head' },
      h('button', { type: 'button', class: 'hm-icon-btn', 'aria-label': T('Назад'), onclick: () => pop(entry) }, icon(ICONS.back)),
      h('h2', { text: title }), opts.action || h('span', { class: 'hm-spacer' }));
    const el = h('section', { class: 'hm-screen', role: 'dialog', 'aria-modal': 'true', 'aria-label': title }, head, body);
    const paint = () => { const top = body.scrollTop; body.replaceChildren(...[buildBody(() => entry)].flat(Infinity).filter(x => x !== null && x !== undefined && x !== false)); body.scrollTop = top; };
    const entry = push(el, { refresh: opts.live === false ? null : paint, onClose: opts.onClose });
    entry.repaint = paint;
    paint();
    return entry;
  }
  function sheet(buildContent, { onClose, kind = 'sheet' } = {}) {
    const panel = h('div', { class: 'hm-sheet', role: 'dialog', 'aria-modal': 'true' });
    const scrim = h('div', { class: 'hm-scrim' });
    const el = h('div', { class: 'hm-sheet-wrap' }, scrim, panel);
    const entry = push(el, { onClose, kind });
    scrim.addEventListener('pointerdown', e => { e.preventDefault(); e.stopPropagation(); swallowNextClick(); pop(entry); });
    panel.append(h('div', { class: 'hm-grabber' }), ...[buildContent(() => entry)].flat(Infinity).filter(x => x !== null && x !== undefined && x !== false));
    return entry;
  }
  // A tap that closes an overlay is consumed: the click that follows never reaches the content below.
  // Only a click at the same spot as the gesture is swallowed, a real tap elsewhere is not.
  let swallow = null, lastPoint = { x: 0, y: 0 };
  for (const type of ['pointerdown', 'pointerup']) window.addEventListener(type, e => { lastPoint = { x: e.clientX, y: e.clientY }; }, true);
  function swallowNextClick() { swallow = { ...lastPoint, until: performance.now() + 700 }; }
  document.addEventListener('click', e => {
    if (!swallow || !Houseman.visible) return;
    const hit = performance.now() < swallow.until && Math.hypot(e.clientX - swallow.x, e.clientY - swallow.y) < 14;
    swallow = null;
    if (hit) { e.preventDefault(); e.stopPropagation(); }
  }, true);

  function confirmDialog(text, okText = T('Готово'), danger = false) {
    return new Promise(resolve => {
      let answered = false;
      const entry = sheet(close => [h('p', { class: 'hm-confirm-text', text }),
        h('div', { class: 'hm-row-actions' },
          h('button', { type: 'button', class: 'hm-btn', text: T('Отмена'), onclick: () => { answered = true; pop(close()); resolve(false); } }),
          h('button', { type: 'button', class: 'hm-btn ' + (danger ? 'danger' : 'primary'), text: okText, onclick: () => { answered = true; pop(close(), { silent: true }); resolve(true); } }))],
      { onClose: () => { if (!answered) resolve(false); } });
      entry.el.querySelector('.hm-btn.primary, .hm-btn.danger')?.focus();
    });
  }

  // ---------- Cell gestures ----------
  // Setup: a tap toggles the room. Summary: hold changes status (standard mode)
  // or opens the expanded card (extended mode); a deliberate swipe right opens
  // the action row; a short tap opens the room; vertical movement scrolls.
  const main = I.main;
  main.addEventListener('click', e => {
    const cell = e.target.closest('.hm-cell');
    if (!cell || !e.target.closest('#hm-setup-grid, .hm-grid') || e.target.closest('.summary-grid')) return;
    I.toggleSetupRoom(cell.dataset.room);
  });
  let g = null;
  main.addEventListener('pointerdown', e => {
    const cell = e.target.closest('.summary-grid .hm-cell');
    if (!cell || (e.pointerType === 'mouse' && e.button !== 0)) return;
    try { Feedback.unlock(); } catch {}
    const extended = settings().extended;
    g = { cell, id: cell.dataset.room, x: e.clientX, y: e.clientY, pointerId: e.pointerId, mode: 'pending', fired: false };
    I.gesture = g;
    cell.classList.add('pressing');
    fx('touch', { sound: false });
    g.timer = setTimeout(async () => {
      if (!g || g.mode !== 'pending') return;
      g.fired = true; cell.classList.remove('pressing');
      if (extended) openCard(g.id, cell);
      else {
        const id = g.id;
        if (await run('advance', { room: id })) {
          const st = I.settings();
          const status = HMStore.state.rooms[id]?.status.v;
          fx(status === 'ready' ? 'done' : 'action');
          if (st.effects.burst) HMCells.pulse(id, 'burst-' + status);
          HMCells.spring(I.main.querySelector('.hm-cell[data-room="' + CSS.escape(id) + '"]'), st.effects.shake);
        } else fx('cancel', { sound: false });
      }
    }, extended ? 520 : 460);
  });
  window.addEventListener('pointermove', e => {
    if (!g || e.pointerId !== g.pointerId) return;
    const dx = e.clientX - g.x, dy = e.clientY - g.y;
    if (g.mode === 'pending') {
      if (Math.abs(dy) > 10 && Math.abs(dy) > Math.abs(dx)) return endGesture(false);
      if (dx > 12 && dx > Math.abs(dy) * 1.4 && !g.fired) { g.mode = 'swipe'; clearTimeout(g.timer); g.cell.classList.remove('pressing'); }
      else if (Math.hypot(dx, dy) > 10 && !g.fired && !(dx > 0 && dx >= Math.abs(dy) * 1.4)) return endGesture(false);
    }
    if (g.mode === 'swipe') {
      const d = Math.max(0, Math.min(dx, 90));
      g.cell.querySelector('.hm-body').style.transform = g.cell.querySelector('.hm-face').style.transform = 'translateX(' + d + 'px)';
      g.cell.classList.toggle('armed', d >= 48);
      g.dx = d;
    }
  }, { passive: true });
  window.addEventListener('pointerup', e => { if (g && e.pointerId === g.pointerId) endGesture(true); });
  window.addEventListener('pointercancel', e => { if (g && e.pointerId === g.pointerId) endGesture(false); });
  main.addEventListener('contextmenu', e => { if (e.target.closest('.hm-cell')) e.preventDefault(); });
  function endGesture(commit) {
    const cur = g; if (!cur) return; g = null; I.gesture = null;
    clearTimeout(cur.timer); cur.cell.classList.remove('pressing', 'armed');
    const body = cur.cell.querySelector('.hm-body'), face = cur.cell.querySelector('.hm-face');
    if (cur.mode === 'swipe') {
      body.style.transform = face.style.transform = '';
      if (commit && cur.dx >= 48) {
        if (!settings().multiMenu) ui.openMenus.clear();
        ui.openMenus.add(cur.id); fx('open');
      }
      I.render(); return;
    }
    if (cur.fired) { swallowNextClick(); if (I.renderPending) I.render(); return; }
    if (commit && cur.mode === 'pending') { swallowNextClick(); openRoom(cur.id); return; }
    if (I.renderPending) I.render();
  }

  // ---------- Expanded card (extended mode) ----------
  function openCard(id, cellEl) {
    const busy = new Set();
    const scrim = h('div', { class: 'hm-card-scrim' });
    const card = h('div', { class: 'hm-card', role: 'dialog', 'aria-modal': 'true', 'aria-label': T('Комната') + ' ' + id });
    const el = h('div', { class: 'hm-card-wrap' }, scrim, card);
    let entry;
    // Outside tap closes and is absorbed, the room below is never activated.
    scrim.addEventListener('pointerdown', e => { e.preventDefault(); e.stopPropagation(); swallowNextClick(); pop(entry); });
    const one = (key, fn) => async () => {
      if (busy.has(key)) return; busy.add(key); paint();
      try { const ok = await fn(); if (ok) { paint(); setTimeout(() => pop(entry, { silent: true }), 120); } }
      finally { busy.delete(key); if (entry && overlays.includes(entry)) paint(); }
    };
    function paint() {
      const s = HMStore.state, r = s.rooms[id] || HM.blankRoom(), status = r.status.v;
      const preview = h('div', { class: 'hm-card-preview' });
      const pv = HMCells.cell(id, I.summaryView(s, id), { palette: settings().palette });
      pv.classList.add('preview'); preview.append(pv);
      const cmd = (key, label, ic, fn, on) => h('button', { type: 'button', class: 'hm-cmd' + (on ? ' on' : ''), disabled: busy.has(key), 'aria-pressed': on === undefined ? null : String(!!on), onclick: fn }, icon(ic), h('span', { text: label }));
      card.replaceChildren(preview,
        h('div', { class: 'hm-card-status', text: T(STATUS_LABEL[status]) + (r.scheduledAt.v ? ' · ' + I.fmtClock(r.scheduledAt.v) : '') + (r.vip.v ? ' · VIP' : '') }),
        h('div', { class: 'hm-cmds' },
          h('div', { class: 'hm-cmd-group quick' },
            cmd('pending', T('Жёлтый'), ICONS.back, one('pending', async () => { const ok = await run('resetRoom', { room: id }); if (ok) fx('undo'); return ok; }), status === 'pending'),
            cmd('open', T('Красный'), ICONS.chevron, one('open', async () => { const ok = await run('setStatus', { room: id, status: 'open' }); if (ok) { fx('action'); HMCells.pulse(id, 'burst-open'); } return ok; }), status === 'open'),
            cmd('ready', T('Зелёный'), ICONS.check, one('ready', async () => { const ok = await run('setStatus', { room: id, status: 'ready' }); if (ok) { fx('done'); HMCells.pulse(id, 'burst-ready'); } return ok; }), status === 'ready')),
          cmd('vip', 'VIP', ICONS.star, one('vip', async () => { const ok = await run('setVip', { room: id, value: !r.vip.v }); if (ok) fx('select'); return ok; }), r.vip.v),
          cmd('time', r.scheduledAt.v ? T('Изменить время') : T('Назначить время'), ICONS.clock, () => openTimeSheet(id, ok => { if (ok) pop(entry, { silent: true }); })),
          cmd('text', T('Текстовая заметка'), ICONS.note, () => openNoteSheet(id, ok => { if (ok) pop(entry, { silent: true }); })),
          cmd('voice', T('Голос / аудио'), ICONS.mic, () => openVoiceSheet({ type: 'room', id }, ok => { if (ok) pop(entry, { silent: true }); })),
          cmd('photo', T('Снять фото'), ICONS.camera, one('photo', () => addMedia({ type: 'room', id }, { accept: 'image/*', capture: 'environment' }))),
          cmd('video', T('Снять видео'), ICONS.video, one('video', () => addMedia({ type: 'room', id }, { accept: 'video/*', capture: 'environment' }))),
          cmd('gallery', T('Фото, видео, галерея') + (r.attachments.length ? ' · ' + r.attachments.length : ''), ICONS.image, () => openRoom(id, 'media'))));
    }
    entry = push(el, { refresh: paint, kind: 'card' });
    paint();
    // Place the card over the cell when there is room; commands scroll inside.
    const rect = cellEl?.getBoundingClientRect?.();
    if (rect) card.style.setProperty('--anchor', Math.max(12, Math.min(window.innerHeight - 420, rect.top - 40)) + 'px');
  }

  // ---------- Time sheet ----------
  function openTimeSheet(id, after) {
    const r = HMStore.state.rooms[id] || HM.blankRoom();
    const base = r.scheduledAt.v ? new Date(r.scheduledAt.v) : new Date(Math.ceil(Date.now() / 1800000) * 1800000);
    let h24 = base.getHours(), min = base.getMinutes();
    const hour = h('select', { 'aria-label': 'Hour' }, Array.from({ length: 12 }, (_, i) => { const v = i + 1, o = h('option', { value: String(v), text: String(v) }); if (v === (h24 % 12 || 12)) o.selected = true; return o; }));
    const minute = h('select', { 'aria-label': 'Minute' }, Array.from({ length: 60 }, (_, m) => { const o = h('option', { value: String(m), text: String(m).padStart(2, '0') }); if (m === min) o.selected = true; return o; }));
    const ampm = h('select', { 'aria-label': 'AM/PM' }, ['AM', 'PM'].map(p => { const o = h('option', { value: p, text: p }); if ((h24 >= 12) === (p === 'PM')) o.selected = true; return o; }));
    let saving = false, result = false;
    const entry = sheet(close => [h('h3', { text: T('Комната') + ' ' + id + ' · ' + T('Время') }),
      h('div', { class: 'hm-time-pick' }, hour, h('b', { text: ':' }), minute, ampm),
      h('div', { class: 'hm-row-actions' },
        r.scheduledAt.v ? h('button', { type: 'button', class: 'hm-btn', text: T('Снять время'), onclick: async () => { if (saving) return; saving = true; result = await run('schedule', { room: id, at: null }); saving = false; if (result) { fx('undo'); pop(close(), { silent: true }); } } }) : null,
        h('button', { type: 'button', class: 'hm-btn', text: T('Отмена'), onclick: () => pop(close()) }),
        h('button', { type: 'button', class: 'hm-btn primary', text: T('Сохранить'), onclick: async () => {
          if (saving) return; saving = true;
          const d = new Date(); let hh = Number(hour.value) % 12; if (ampm.value === 'PM') hh += 12;
          d.setHours(hh, Number(minute.value), 0, 0);
          result = await run('schedule', { room: id, at: d.getTime() }); saving = false;
          if (result) { fx('confirm'); pop(close(), { silent: true }); I.render(); }
          else pop(close());
        } }))], { onClose: () => after?.(result) });
    return entry;
  }

  // ---------- Notes and voice ----------
  function openNoteSheet(id, after) {
    const r = HMStore.state.rooms[id] || HM.blankRoom();
    const area = h('textarea', { class: 'hm-textarea', rows: '6', 'aria-label': T('Текстовая заметка') }); area.value = r.note.text;
    let result = false;
    sheet(close => [h('h3', { text: T('Комната') + ' ' + id + ' · ' + T('Текстовая заметка') }), area,
      h('div', { class: 'hm-row-actions' }, h('button', { type: 'button', class: 'hm-btn', text: T('Отмена'), onclick: () => pop(close()) }),
        h('button', { type: 'button', class: 'hm-btn primary', text: T('Сохранить'), onclick: async () => { result = await run('setRoomNote', { room: id, text: area.value }); if (result) { fx('confirm'); pop(close(), { silent: true }); } else pop(close()); } }))],
    { onClose: () => after?.(result) });
    setTimeout(() => area.focus(), 60);
  }
  function openVoiceSheet(owner, after) {
    let recorder = null, result = false, transcript = '';
    const live = h('p', { class: 'hm-live', 'aria-live': 'polite' });
    const btn = h('button', { type: 'button', class: 'hm-btn primary big' }, icon(ICONS.mic), h('span', { text: T('Записать') }));
    const note = HMMedia.speech ? null : h('p', { class: 'hm-hint', text: T('Распознавание речи недоступно в этом браузере, аудио сохраняется.') });
    btn.addEventListener('click', async () => {
      if (!recorder) {
        try {
          recorder = await HMMedia.recordAudio({ lang: I.lang() === 'ru' ? 'ru-RU' : I.lang() === 'es' ? 'es-ES' : I.lang() === 'uk' ? 'uk-UA' : 'en-US', onTranscript: t => { transcript = t; live.textContent = t; } });
          btn.classList.add('recording'); btn.querySelector('span').textContent = T('Остановить'); fx('lift');
        } catch (e) { toast(e.code === 'unsupported' ? T('Запись не поддерживается') : T('Нет доступа к микрофону')); fx('warning'); }
        return;
      }
      btn.disabled = true;
      const out = await recorder.stop(); recorder = null;
      if (!out) { btn.disabled = false; toast(T('Ошибка сохранения')); return; }
      result = await saveAttachment(owner, out.blob, 'audio', out.transcript || transcript);
      if (result) { fx('confirm'); pop(entry, { silent: true }); } else { btn.disabled = false; btn.classList.remove('recording'); btn.querySelector('span').textContent = T('Записать'); }
    });
    const entry = sheet(close => [h('h3', { text: T('Голос / аудио') }), btn, live, note,
      h('div', { class: 'hm-row-actions' }, h('button', { type: 'button', class: 'hm-btn', text: T('Отмена'), onclick: () => pop(close()) }))],
    { onClose: () => { recorder?.cancel(); after?.(result); } });
  }

  // ---------- Media ----------
  const newId = () => 'att_' + Date.now().toString(36) + '_' + Math.random().toString(36).slice(2, 10);
  async function saveAttachment(owner, blob, kind, transcript) {
    if (!blob || !blob.size) return false;
    const id = newId();
    return run('addAttachment', { attachment: { id, kind, owner, mime: blob.type, size: blob.size, transcript } }, { put: { [id]: blob } });
  }
  async function addMedia(owner, opts) {
    const picked = await HMMedia.pickFile(opts);
    const files = Array.isArray(picked) ? picked : picked ? [picked] : [];
    if (!files.length) return false; // cancelled: nothing is added
    let ok = true;
    for (const f of files) ok = (await saveAttachment(owner, f, HMMedia.kindOf(f))) && ok;
    if (ok) fx('confirm');
    return ok;
  }
  function mediaBlock(owner) {
    const s = HMStore.state, list = (owner.type === 'room' ? s.rooms[owner.id] : s.carts[owner.id])?.attachments || [];
    const thumbs = h('div', { class: 'hm-thumbs' });
    for (const aid of list) {
      const a = s.attachments[aid]; if (!a || a.kind === 'audio') continue;
      const tile = h('button', { type: 'button', class: 'hm-thumb', 'aria-label': a.kind, onclick: () => openViewer(owner, aid) }, a.kind === 'video' ? h('span', { class: 'hm-thumb-badge', text: '▶' }) : null);
      thumbs.append(tile);
      HMStore.getMedia(aid).then(blob => {
        if (!blob) { tile.classList.add('missing'); tile.textContent = '?'; return; }
        const url = HMMedia.objectURL(aid, blob);
        tile.prepend(a.kind === 'video' ? h('video', { src: url + '#t=0.1', muted: true, playsinline: true, preload: 'metadata' }) : h('img', { src: url, alt: '' }));
      }).catch(() => tile.classList.add('missing'));
    }
    const visual = list.filter(id => s.attachments[id] && s.attachments[id].kind !== 'audio').length;
    return h('div', { class: 'hm-media-block' },
      h('div', { class: 'hm-row-actions wrap' },
        h('button', { type: 'button', class: 'hm-btn', onclick: () => addMedia(owner, { accept: 'image/*', capture: 'environment' }) }, icon(ICONS.camera), h('span', { text: T('Снять фото') })),
        h('button', { type: 'button', class: 'hm-btn', onclick: () => addMedia(owner, { accept: 'video/*', capture: 'environment' }) }, icon(ICONS.video), h('span', { text: T('Снять видео') })),
        h('button', { type: 'button', class: 'hm-btn', onclick: () => addMedia(owner, { accept: 'image/*,video/*', multiple: true }) }, icon(ICONS.image), h('span', { text: T('Из галереи') }))),
      h('div', { class: 'hm-label', text: visual ? '× ' + visual : T('Вложений нет') }), thumbs);
  }
  function audioBlock(owner) {
    const s = HMStore.state, list = (owner.type === 'room' ? s.rooms[owner.id] : s.carts[owner.id])?.attachments || [];
    const items = list.map(id => s.attachments[id]).filter(a => a && a.kind === 'audio');
    return h('div', { class: 'hm-audio-list' }, items.map(a => {
      const player = h('audio', { controls: true, preload: 'none' });
      HMStore.getMedia(a.id).then(blob => { if (blob) player.src = HMMedia.objectURL(a.id, blob); });
      return h('div', { class: 'hm-audio' }, player, a.transcript?.text ? h('p', { class: 'hm-hint', text: a.transcript.text }) : null, h('small', { text: I.fmtDateTime(a.createdAt) }),
        h('button', { type: 'button', class: 'hm-btn small danger', text: T('Удалить'), onclick: () => removeAttachment(a.id) }));
    }));
  }
  async function removeAttachment(id) {
    if (!(await confirmDialog(T('Удалить вложение?'), T('Удалить'), true))) return false;
    const ok = await run('removeAttachment', { id }, { remove: [id] });
    if (ok) { HMMedia.revoke(id); fx('drop'); }
    return ok;
  }
  function openViewer(owner, startId) {
    const ids = () => ((owner.type === 'room' ? HMStore.state.rooms[owner.id] : HMStore.state.carts[owner.id])?.attachments || []).filter(id => HMStore.state.attachments[id] && HMStore.state.attachments[id].kind !== 'audio');
    let current = startId;
    const stage = h('div', { class: 'hm-viewer-stage' });
    const counter = h('span', { class: 'hm-viewer-count' });
    const show = async () => {
      const list = ids(); if (!list.length) { pop(entry); return; }
      if (!list.includes(current)) current = list[0];
      const a = HMStore.state.attachments[current], i = list.indexOf(current);
      counter.textContent = (i + 1) + ' / ' + list.length;
      const blob = await HMStore.getMedia(current).catch(() => null);
      stage.replaceChildren(!blob ? h('p', { text: T('Файл недоступен') }) : a.kind === 'video' ? h('video', { src: HMMedia.objectURL(current, blob), controls: true, playsinline: true, autoplay: true }) : h('img', { src: HMMedia.objectURL(current, blob), alt: '' }));
    };
    const step = d => { const list = ids(); const i = list.indexOf(current); current = list[(i + d + list.length) % list.length]; fx('step'); show(); };
    const el = h('div', { class: 'hm-viewer', role: 'dialog', 'aria-modal': 'true' },
      h('div', { class: 'hm-viewer-bar' }, h('button', { type: 'button', class: 'hm-icon-btn', 'aria-label': T('Закрыть'), onclick: () => pop(entry) }, icon(ICONS.close)), counter,
        h('button', { type: 'button', class: 'hm-btn small danger', text: T('Удалить'), onclick: async () => { if (await removeAttachment(current)) show(); } })),
      stage,
      h('div', { class: 'hm-viewer-nav' }, h('button', { type: 'button', class: 'hm-btn', text: '‹', 'aria-label': 'Previous', onclick: () => step(-1) }), h('button', { type: 'button', class: 'hm-btn', text: '›', 'aria-label': 'Next', onclick: () => step(1) })));
    const entry = push(el, { kind: 'viewer' });
    show();
  }

  // ---------- Room screen ----------
  function openRoom(id, focus) {
    const draftKey = 'room-note-' + id, voiceKey = 'room-voice-' + id;
    return screen(T('Комната') + ' ' + id, () => {
      const s = HMStore.state, r = s.rooms[id] || HM.blankRoom(), status = r.status.v, owner = HM.cartOf(s, id);
      const cl = owner ? cleanerById(s.selection.cartCleaners[owner]?.cleanerId) : null;
      const statusBtn = (st, label) => h('button', { type: 'button', class: 'hm-status-btn s-' + st + (status === st ? ' on' : ''), 'aria-pressed': String(status === st), onclick: async () => {
        const ok = st === 'pending' ? await run('resetRoom', { room: id }) : await run('setStatus', { room: id, status: st });
        if (ok) { fx(st === 'ready' ? 'done' : st === 'pending' ? 'undo' : 'action'); HMCells.pulse(id, 'burst-' + st); }
      } }, h('i'), h('span', { text: label }));
      const area = h('textarea', { class: 'hm-textarea', rows: '4', 'aria-label': T('Текстовая заметка'), oninput: e => { ui.drafts[draftKey] = e.target.value; } });
      area.value = ui.drafts[draftKey] ?? r.note.text;
      const voice = h('textarea', { class: 'hm-textarea', rows: '3', 'aria-label': T('Расшифровка'), oninput: e => { ui.drafts[voiceKey] = e.target.value; } });
      voice.value = ui.drafts[voiceKey] ?? r.voice.text;
      const tl = r.timeline || {};
      const timeline = [['selectedAt', 'Выбрана'], ['openedAt', 'Открыта'], ['strippedAt', 'Снято бельё'], ['linenAt', 'Застелено'], ['balconyAt', 'Балкон'], ['readyAt', 'Готова']].filter(([k]) => tl[k]).map(([k, l]) => h('li', {}, h('b', { text: T(l) }), h('span', { text: I.fmtDateTime(tl[k]) })));
      const blocks = [
        h('div', { class: 'hm-room-hero s-' + status }, h('b', { text: id }), h('span', { text: T(STATUS_LABEL[status]) + (r.scheduledAt.v ? ' · ' + I.fmtClock(r.scheduledAt.v) : '') }), h('small', { text: owner ? T('Тележка') + ' ' + owner + (cl ? ' · ' + cl.name : '') : '' })),
        h('div', { class: 'hm-label', text: T('Статус') }),
        h('div', { class: 'hm-status-row' }, statusBtn('pending', T('Жёлтый')), statusBtn('open', T('Красный')), statusBtn('ready', T('Зелёный')), status === 'inProgress' ? statusBtn('inProgress', T('Синий')) : null),
        h('div', { class: 'hm-row-actions wrap' },
          h('button', { type: 'button', class: 'hm-btn' + (r.vip.v ? ' on' : ''), 'aria-pressed': String(r.vip.v), onclick: async () => { if (await run('setVip', { room: id, value: !r.vip.v })) fx('select'); } }, icon(ICONS.star), h('span', { text: 'VIP' })),
          h('button', { type: 'button', class: 'hm-btn', onclick: () => openTimeSheet(id) }, icon(ICONS.clock), h('span', { text: r.scheduledAt.v ? T('Изменить время') + ' · ' + I.fmtClock(r.scheduledAt.v) : T('Назначить время') }))),
        h('div', { class: 'hm-label', text: T('Категория') }),
        h('div', { class: 'hm-chips' }, [null, ...HM.CATEGORIES].map(c => h('button', { type: 'button', class: 'hm-chip small' + (r.category.v === c ? ' on' : ''), title: c ? CATEGORY_NAME[c] : '', 'aria-pressed': String(r.category.v === c), onclick: async () => { if (await run('setCategory', { room: id, category: c })) fx('select'); } }, h('b', { text: c || '—' })))),
        r.category.v === 'DO' ? h('div', { class: 'hm-chips' }, HM.DUE_TIMES.map(hr => { const on = (r.dueTime.v ? new Date(r.dueTime.v).getHours() : null) === hr; return h('button', { type: 'button', class: 'hm-chip small' + (on ? ' on' : ''), 'aria-pressed': String(on), onclick: async () => { if (await run('setCategory', { room: id, category: 'DO', dueHour: hr })) fx('select'); } }, h('b', { text: hr === null ? T('Без времени') : (hr > 12 ? hr - 12 : hr) + ' PM' })); })) : null,
        h('div', { class: 'hm-label', text: T('Работы') }),
        h('div', { class: 'hm-row-actions wrap' }, HM.TASKS.map(task => h('button', { type: 'button', class: 'hm-btn' + (r.tasks[task].v ? ' on' : ''), 'aria-pressed': String(r.tasks[task].v), onclick: async () => { if (await run('setTask', { room: id, task, value: !r.tasks[task].v })) fx(r.tasks[task].v ? 'deselect' : 'select'); } }, icon(ICONS.check), h('span', { text: T({ stripped: 'Снято бельё', linen: 'Застелено', balcony: 'Балкон' }[task]) })))),
        h('div', { class: 'hm-label', text: T('Текстовая заметка') }), area,
        h('button', { type: 'button', class: 'hm-btn primary', text: T('Сохранить'), onclick: async () => { if (await run('setRoomNote', { room: id, text: area.value })) { delete ui.drafts[draftKey]; fx('confirm'); toast(T('Сохранено')); } } }),
        h('div', { class: 'hm-label', id: 'hm-room-voice', text: T('Голос / аудио') }),
        h('button', { type: 'button', class: 'hm-btn', onclick: () => openVoiceSheet({ type: 'room', id }) }, icon(ICONS.mic), h('span', { text: T('Записать') })),
        audioBlock({ type: 'room', id }),
        h('div', { class: 'hm-label', text: T('Расшифровка') }), voice,
        h('button', { type: 'button', class: 'hm-btn', text: T('Сохранить'), onclick: async () => { if (await run('setRoomVoiceText', { room: id, text: voice.value })) { delete ui.drafts[voiceKey]; fx('confirm'); toast(T('Сохранено')); } } }),
        h('div', { class: 'hm-label', id: 'hm-room-media', text: T('Фото, видео, галерея') }), mediaBlock({ type: 'room', id }),
        timeline.length ? [h('div', { class: 'hm-label', text: T('Хронология') }), h('ul', { class: 'hm-timeline' }, timeline)] : null,
        h('button', { type: 'button', class: 'hm-btn danger wide', text: T('Сброс комнаты'), onclick: async () => { if (await confirmDialog(T('Вернуть комнату в жёлтый? Заметки, вложения и VIP сохранятся.'), T('Сбросить'), true)) { if (await run('resetRoom', { room: id })) fx('undo'); } } })
      ];
      if (focus) { const target = focus; focus = null; setTimeout(() => document.getElementById(target === 'media' ? 'hm-room-media' : 'hm-room-voice')?.scrollIntoView({ block: 'start' }), 60); }
      return blocks;
    });
  }

  // ---------- Cart screen ----------
  const zeroTimers = new Map();
  function openCart(no) {
    const noteKey = 'cart-note-' + no;
    return screen(T('Тележка') + ' ' + no, () => {
      const s = HMStore.state, c = s.carts[no] || { note: { text: '' }, supplies: {}, attachments: [] };
      const cl = cleanerById(s.selection.cartCleaners[no]?.cleanerId);
      const rooms = HM.roomsOfCart(s, no);
      const area = h('textarea', { class: 'hm-textarea', rows: '3', 'aria-label': T('Заметка'), oninput: e => { ui.drafts[noteKey] = e.target.value; } });
      area.value = ui.drafts[noteKey] ?? c.note.text;
      const supplies = s.supplyCatalog.map(item => {
        const v = c.supplies[item.id] || { count: 0, doneAt: null }, pendingZero = zeroTimers.get(no + ':' + item.id);
        const range = h('input', { type: 'range', min: '0', max: String(HM.SUPPLY_MAX), step: '1', class: 'hm-range', 'aria-label': item.name });
        range.value = String(pendingZero ? 0 : v.count);
        const value = h('b', { class: 'hm-supply-value' + (pendingZero ? ' zeroing' : ''), text: String(pendingZero ? 0 : v.count) });
        range.addEventListener('input', () => { value.textContent = range.value; fx('step', { haptics: false }); });
        range.addEventListener('change', async () => {
          const n = Number(range.value), key = no + ':' + item.id;
          clearTimeout(zeroTimers.get(key)?.timer); zeroTimers.delete(key);
          if (n === 0 && v.count > 0) {
            // Guard: clearing to zero waits ~5 s with a clear signal and can be cancelled.
            const timer = setTimeout(async () => { zeroTimers.delete(key); if (await run('setSupply', { cart: no, supply: item.id, count: 0 })) fx('drop'); else I.render(); }, 5000);
            zeroTimers.set(key, { timer, until: Date.now() + 5000 }); fx('warning'); I.render(); return;
          }
          if (await run('setSupply', { cart: no, supply: item.id, count: n })) fx('select');
        });
        const zeroing = pendingZero ? h('div', { class: 'hm-zeroing', role: 'alert' }, h('span', { text: T('Обнуление через') + ' ' + Math.max(1, Math.ceil((pendingZero.until - Date.now()) / 1000)) + ' s' }),
          h('button', { type: 'button', class: 'hm-btn small', text: T('Отмена'), onclick: () => { clearTimeout(pendingZero.timer); zeroTimers.delete(no + ':' + item.id); fx('cancel'); I.render(); refreshOverlays(); } })) : null;
        return h('div', { class: 'hm-supply' },
          h('div', { class: 'hm-supply-head' }, h('span', { text: item.name }), value,
            h('button', { type: 'button', class: 'hm-check' + (v.doneAt ? ' on' : ''), role: 'checkbox', 'aria-checked': String(!!v.doneAt), 'aria-label': item.name + ' ✓', onclick: async () => { if (await run('setSupply', { cart: no, supply: item.id, done: !v.doneAt })) fx(v.doneAt ? 'deselect' : 'done'); } }, icon(ICONS.check))),
          h('div', { class: 'hm-ticks' }, range, h('div', { class: 'hm-tick-marks', 'aria-hidden': 'true' }, Array.from({ length: HM.SUPPLY_MAX + 1 }, (_, i) => h('i', { text: String(i) })))), zeroing);
      });
      return [
        h('div', { class: 'hm-room-hero cart' }, h('b', { text: '#' + no }), h('span', { text: cl?.name || T('Без уборщицы') }), h('small', { text: rooms.length + ' · ' + [...new Set(rooms.map(HM.zoneForRoom))].join(' ') })),
        h('div', { class: 'hm-label', text: T('Комнаты') }),
        h('div', { class: 'hm-chips' }, rooms.map(id => h('button', { type: 'button', class: 'hm-chip room-chip s-' + HM.statusOf(s, id), onclick: () => openRoom(id) }, h('b', { text: id })))),
        h('div', { class: 'hm-label', text: T('Расходники') }), supplies,
        h('div', { class: 'hm-label', text: T('Заметка') }), area,
        h('button', { type: 'button', class: 'hm-btn primary', text: T('Сохранить'), onclick: async () => { if (await run('setCartNote', { cart: no, text: area.value })) { delete ui.drafts[noteKey]; fx('confirm'); toast(T('Сохранено')); } } }),
        h('div', { class: 'hm-label', text: T('Голос / аудио') }),
        h('button', { type: 'button', class: 'hm-btn', onclick: () => openVoiceSheet({ type: 'cart', id: String(no) }) }, icon(ICONS.mic), h('span', { text: T('Записать') })),
        audioBlock({ type: 'cart', id: String(no) }),
        h('div', { class: 'hm-label', text: T('Фото, видео, галерея') }), mediaBlock({ type: 'cart', id: String(no) })
      ];
    });
  }
  setInterval(() => { if (zeroTimers.size) refreshOverlays(); }, 1000);

  // ---------- History ----------
  const EVENT_LABEL = { assign: 'Назначение', unassign: 'Снятие назначения', 'cart-zone': 'Зона тележки', 'cart-cleaner': 'Уборщица тележки', lock: 'Смена зафиксирована', unlock: 'Редактирование смены',
    status: 'Статус', 'reset-room': 'Возврат в жёлтый', vip: 'VIP', schedule: 'Время', 'auto-open': 'Автооткрытие', category: 'Категория', task: 'Работа', note: 'Заметка', 'voice-text': 'Расшифровка',
    'attachment-add': 'Вложение добавлено', 'attachment-remove': 'Вложение удалено', supply: 'Расходник', 'supply-catalog': 'Каталог расходников', catalog: 'Каталог комнат', 'reset-shift': 'Сброс смены' };
  function openHistory() {
    return screen(T('История'), () => {
      const events = [...HMStore.state.events].reverse().slice(0, 600);
      if (!events.length) return h('p', { class: 'hm-empty', text: T('Событий пока нет') });
      return h('ol', { class: 'hm-history' }, events.map(e => h('li', {}, h('time', { text: I.fmtDateTime(e.at) }), h('b', { text: T(EVENT_LABEL[e.kind] || e.kind) }), h('span', { text: e.object + (e.detail !== undefined && e.detail !== null ? ' · ' + (typeof e.detail === 'number' && e.detail > 1e11 ? I.fmtClock(e.detail) : String(e.detail)) : '') }))));
    });
  }

  I.bind({ openRoom, openCart, openHistory, openSettings: (...a) => window.HMSettings.open(...a), openTimeSheet, confirmDialog, refreshOverlays, openCard });
  window.HMUI = { screen, sheet, push, pop, confirmDialog, overlays, swallowNextClick, mediaBlock };
})();

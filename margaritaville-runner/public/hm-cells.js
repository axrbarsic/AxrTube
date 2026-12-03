// Margaritaville room cells and the scaled grid, shared by the work screens
// and the typography bench. Geometry (spec):
//   B = (W - 32 - 3*8) / 4, D = 32 + N*B + (N-1)*8, S = W / D.
// Each row is laid out in base units and scaled once by S (cards, text,
// shadows, paddings and margins together). Layers: body < light < text.
const HMCells = (() => {
  const BASE = { side: 16, gap: 8, ratio: 0.78 };
  const DEFAULT_TYPE = { numSize: 45, numWeight: 900, numOffset: 7, timeSize: 12, timeWeight: 400, timeOffset: 1 };
  const PALETTES = {
    normal: { pending: '#ffd83d', open: '#ff3b30', ready: '#25d366', scheduled: '#ff4db8', inProgress: '#4f8cff', free: '#202924', reserved: '#161c19' },
    vivid: { pending: '#ffe600', open: '#ff1a1a', ready: '#00e35f', scheduled: '#ff2aa6', inProgress: '#2f7bff', free: '#202924', reserved: '#161c19' }
  };
  function geometry(W, columns) {
    const B = (W - BASE.side * 2 - 3 * BASE.gap) / 4;
    const N = columns === 3 ? 3 : 4;
    const D = BASE.side * 2 + N * B + (N - 1) * BASE.gap;
    const S = W / D, H = B * BASE.ratio;
    return { W, B, N, D, S, H, rowHeight: H * S, rowStep: (H + BASE.gap) * S };
  }
  // Real font metrics: three-digit numbers must fit the card without ellipsis
  // or font shrinking. If the face is too wide, tighten tracking only.
  const measureCanvas = document.createElement('canvas').getContext('2d');
  // Narrow heavy system faces keep three digits at 45 units inside the card.
  const FONT = '"HM Card", "Avenir Next Condensed", "Roboto Condensed", "Arial Narrow", system-ui, sans-serif';
  function tracking(B, type, sample) {
    measureCanvas.font = type.numWeight + ' ' + type.numSize + 'px ' + FONT;
    const width = measureCanvas.measureText(sample || '888').width, room = B - 6;
    if (width <= room) return 0;
    return Math.max(-0.12 * type.numSize, (room - width) / Math.max(1, (sample || '888').length - 1));
  }
  const fmtTime = ms => { const d = new Date(ms); let h = d.getHours(); const m = d.getMinutes(), p = h >= 12 ? 'p' : 'a'; h = h % 12 || 12; return h + (m ? ':' + String(m).padStart(2, '0') : '') + p; };

  // ---------- One shared animation frame for every effect ----------
  const pulses = new Map(); // roomId -> { start, kind }
  const live = new Set();    // mounted cell elements with continuous effects
  let raf = 0, fx = { spring: true, amplitude: 1, speed: 1, jelly: true, hdr: false, burst: true, depth: false, reduced: false };
  const reducedQuery = matchMedia('(prefers-reduced-motion: reduce)');
  const PULSE_MS = 1800;
  function pulse(id, kind = 'select') { pulses.set(String(id), { start: performance.now(), kind }); kick(); }
  function kick() { if (!raf) raf = requestAnimationFrame(frame); }
  function frame(now) {
    raf = 0;
    let busy = false;
    const reduced = fx.reduced || reducedQuery.matches;
    for (const el of live) {
      if (!el.isConnected) { live.delete(el); continue; }
      const id = el.dataset.room, body = el.firstChild, glow = body.nextSibling;
      // Light pulse: instant peak, smooth decay over ~1.8 s. Never on the text layer.
      const p = pulses.get(id);
      if (p) {
        const t = (now - p.start) / (reduced ? 600 : PULSE_MS);
        if (t >= 1) { pulses.delete(id); glow.style.opacity = '0'; }
        else { glow.style.opacity = String(Math.pow(1 - t, 2.2)); glow.dataset.kind = p.kind; busy = true; }
      }
      // Spring/shake after a status change.
      const sp = el._spring;
      let tf = '';
      if (sp && !reduced && fx.spring) {
        const t = (now - sp.start) / (520 / fx.speed);
        if (t >= 1) el._spring = null;
        else { const a = fx.amplitude * Math.exp(-5 * t) * Math.sin(t * 22); tf = sp.shake ? 'translateX(' + (a * 4).toFixed(2) + 'px)' : 'scale(' + (1 + a * 0.06).toFixed(4) + ')'; busy = true; }
      }
      // VIP jelly: soft contour oscillation and body squash; text stays put.
      if (el.classList.contains('vip') && fx.jelly && !reduced) {
        const k = now / 1000 * fx.speed, ph = (Number(id.replace(/\D/g, '')) || 0) * 0.7;
        const r = i => (14 + 5 * Math.sin(k * 2.1 + ph + i * 1.7)).toFixed(1);
        body.style.borderRadius = r(0) + 'px ' + r(1) + 'px ' + r(2) + 'px ' + r(3) + 'px / ' + r(4) + 'px ' + r(5) + 'px ' + r(6) + 'px ' + r(7) + 'px';
        tf += ' scale(' + (1 + 0.025 * Math.sin(k * 3 + ph)).toFixed(4) + ',' + (1 - 0.025 * Math.sin(k * 3 + ph)).toFixed(4) + ')';
        busy = true;
      } else if (body.style.borderRadius) body.style.borderRadius = '';
      // Live 3D: rare small turns of the face.
      if (fx.depth && !reduced && el._turn) {
        const t = (now - el._turn.start) / 1400;
        if (t >= 1) { el._turn = null; } else { const a = Math.sin(t * Math.PI) * el._turn.amount; tf += ' perspective(240px) rotateY(' + a.toFixed(2) + 'deg) rotateX(' + (a * 0.4).toFixed(2) + 'deg)'; busy = true; }
      }
      body.style.transform = tf;
      glow.style.transform = tf;
    }
    if (fx.depth && !reduced && live.size && Math.random() < 0.02) {
      const list = [...live].filter(el => el.isConnected && !el.classList.contains('vip'));
      const el = list[(Math.random() * list.length) | 0]; if (el && !el._turn) { el._turn = { start: now, amount: (Math.random() < 0.5 ? -1 : 1) * (6 + Math.random() * 6) }; busy = true; }
    }
    if (busy || (fx.depth && live.size)) kick();
  }
  document.addEventListener('visibilitychange', () => { if (!document.hidden) kick(); });

  function cell(id, view, options = {}) {
    const el = document.createElement('div');
    el.className = 'hm-cell';
    el.dataset.room = id;
    el.append(document.createElement('div'), document.createElement('div'), document.createElement('div'));
    el.children[0].className = 'hm-body'; el.children[1].className = 'hm-glow'; el.children[2].className = 'hm-face';
    update(el, view, options);
    return el;
  }
  function update(el, view, options = {}) {
    const palette = PALETTES[options.palette] || PALETTES.normal;
    const kind = view.kind || 'status'; // status | free | reserved | mine
    const color = kind === 'status' ? palette[view.status] : kind === 'mine' ? palette.pending : kind === 'reserved' ? palette.reserved : palette.free;
    el.className = 'hm-cell k-' + kind + (kind === 'status' ? ' s-' + view.status : '') + (view.vip ? ' vip' : '') + (view.disabled ? ' disabled' : '');
    el.style.setProperty('--c', color);
    const face = el.children[2];
    face.replaceChildren();
    const num = document.createElement('span'); num.className = 'hm-num'; num.textContent = view.label || el.dataset.room;
    const time = document.createElement('span'); time.className = 'hm-time'; time.textContent = view.time || '';
    face.append(time, num);
    if (view.category) { const b = document.createElement('span'); b.className = 'hm-cat'; b.textContent = view.category; face.append(b); }
    if (view.media) { const b = document.createElement('span'); b.className = 'hm-media'; b.textContent = '◉' + view.media; b.setAttribute('aria-label', view.media + ' media'); face.append(b); }
    if (view.vip) { const b = document.createElement('span'); b.className = 'hm-star'; b.textContent = '★'; face.append(b); }
    if (view.owner) { const b = document.createElement('span'); b.className = 'hm-owner'; b.textContent = view.owner; face.append(b); }
    el.setAttribute('role', options.role || 'button');
    el.setAttribute('aria-label', (view.aria || ('Room ' + el.dataset.room)));
    if (view.pressed !== undefined) el.setAttribute('aria-pressed', String(view.pressed));
    live.add(el); kick();
  }
  function spring(el, shake) { if (el) { el._spring = { start: performance.now(), shake }; kick(); } }

  // Render ids into container as scaled rows. extra(id) may return a node to
  // insert as a full-width row after the row that contains that id.
  function grid(container, ids, viewOf, options = {}) {
    const W = container.clientWidth || window.innerWidth;
    const g = geometry(W, options.columns);
    const type = { ...DEFAULT_TYPE, ...(options.type || {}) };
    const ls = tracking(g.B, type, ids.reduce((a, b) => String(b).length > a.length ? String(b) : a, '888'));
    const frag = document.createDocumentFragment();
    for (let i = 0; i < ids.length; i += g.N) {
      const slot = document.createElement('div');
      slot.className = 'hm-row-slot';
      slot.style.height = g.rowHeight + 'px';
      slot.style.marginBottom = (BASE.gap * g.S) + 'px';
      const row = document.createElement('div');
      row.className = 'hm-row';
      row.style.width = g.D + 'px'; row.style.height = g.H + 'px';
      row.style.transform = 'scale(' + g.S + ')';
      row.style.setProperty('--num-size', type.numSize + 'px'); row.style.setProperty('--num-weight', type.numWeight); row.style.setProperty('--num-offset', type.numOffset + 'px');
      row.style.setProperty('--time-size', type.timeSize + 'px'); row.style.setProperty('--time-weight', type.timeWeight); row.style.setProperty('--time-offset', type.timeOffset + 'px');
      row.style.setProperty('--num-track', ls.toFixed(2) + 'px');
      ids.slice(i, i + g.N).forEach((id, j) => {
        const c = cell(id, viewOf(id), options);
        c.style.left = (BASE.side + j * (g.B + BASE.gap)) + 'px';
        c.style.width = g.B + 'px'; c.style.height = g.H + 'px';
        row.append(c);
      });
      slot.append(row); frag.append(slot);
      if (options.extra) for (const id of ids.slice(i, i + g.N)) { const node = options.extra(id); if (node) frag.append(node); }
    }
    container.replaceChildren(frag);
    container.style.setProperty('--hm-s', g.S);
    return g;
  }
  return { geometry, grid, cell, update, pulse, spring, fmtTime, PALETTES, DEFAULT_TYPE, configure(next) { Object.assign(fx, next); kick(); }, get effects() { return { ...fx }; } };
})();

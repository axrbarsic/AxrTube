// Margaritaville (internal name: houseman) domain rules. Pure functions only:
// no DOM, no storage. Every command takes a state copy and returns it changed,
// or null when nothing should change (so no write and no event happens).
const HM = (() => {
  const SCHEMA_VERSION = 1;
  const ZONES = [
    { id: 'A1', floor: 1, building: 'A', from: 101, to: 129, exclude: [113, 121] },
    { id: 'B1', floor: 1, building: 'B', from: 142, to: 170, exclude: [] },
    { id: 'A2', floor: 2, building: 'A', from: 201, to: 232, exclude: [213] },
    { id: 'B2', floor: 2, building: 'B', from: 239, to: 270, exclude: [] },
    { id: 'A3', floor: 3, building: 'A', from: 301, to: 328, exclude: [313] },
    { id: 'B3', floor: 3, building: 'B', from: 330, to: 370, exclude: [350] }
  ];
  const OTHER_ZONE = 'X';
  const PREFERRED_ZONE = { 1: 'A1', 2: 'B1', 3: 'A2', 4: 'B2', 5: 'A3', 6: 'B3' };
  const CART_MIN = 1, CART_MAX = 100;
  const STATUSES = ['pending', 'open', 'ready', 'scheduled', 'inProgress'];
  const CATEGORIES = ['DO', 'ST', 'DP', 'PU', 'OOO'];
  const DUE_TIMES = [null, 12, 14, 17]; // Due Out: no time, 12 PM, 2 PM, 5 PM
  const TASKS = ['stripped', 'linen', 'balcony'];
  const DEFAULT_SUPPLIES = [
    { id: 'bath_towel', name: 'Полотенца банные' }, { id: 'hand_towel', name: 'Полотенца ручные' },
    { id: 'washcloth', name: 'Салфетки' }, { id: 'bath_mat', name: 'Коврики' },
    { id: 'sheet', name: 'Простыни' }, { id: 'pillowcase', name: 'Наволочки' }
  ];
  const SUPPLY_MAX = 10;
  const MAX_EVENTS = 3000;

  // ---------- Room ids and catalog ----------
  function normalizeRoomId(raw) {
    const id = String(raw ?? '').trim().toUpperCase().replace(/\s+/g, '');
    return /^[0-9]{1,5}[A-Z]{0,3}$/.test(id) ? id : null;
  }
  function roomParts(id) { const m = String(id).match(/^(\d+)(.*)$/); return m ? [Number(m[1]), m[2]] : [Infinity, String(id)]; }
  function compareRooms(a, b) {
    const [na, sa] = roomParts(a), [nb, sb] = roomParts(b);
    return na - nb || (sa < sb ? -1 : sa > sb ? 1 : 0);
  }
  function zoneForRoom(id) {
    const [n] = roomParts(id);
    for (const z of ZONES) if (n >= z.from && n <= z.to && !z.exclude.includes(n)) return z.id;
    const floor = Math.floor(n / 100);
    const onFloor = ZONES.filter(z => z.floor === floor);
    if (!onFloor.length) return OTHER_ZONE;
    const b = onFloor.find(z => z.building === 'B');
    return b && n >= b.from ? b.id : (onFloor.find(z => z.building === 'A') || onFloor[0]).id;
  }
  function baseRooms() {
    const out = [];
    for (const z of ZONES) for (let n = z.from; n <= z.to; n++) if (!z.exclude.includes(n)) out.push(String(n));
    return out;
  }
  // Effective catalog: built-in rooms minus local removals plus local additions.
  function catalog(state) {
    const removed = new Set(Object.keys(state.catalog?.removed || {}));
    const set = new Set(baseRooms().filter(id => !removed.has(id)));
    for (const id of Object.keys(state.catalog?.added || {})) if (!removed.has(id)) set.add(id);
    const byZone = {};
    for (const id of [...set].sort(compareRooms)) (byZone[zoneForRoom(id)] ||= []).push(id);
    const zones = ZONES.map(z => ({ ...z, rooms: byZone[z.id] || [] }));
    if (byZone[OTHER_ZONE]) zones.push({ id: OTHER_ZONE, floor: null, building: null, rooms: byZone[OTHER_ZONE] });
    return { zones, rooms: [...set].sort(compareRooms) };
  }

  // ---------- People search ----------
  const fold = s => String(s ?? '').normalize('NFD').replace(/[̀-ͯ]/g, '').toLocaleLowerCase().trim();
  const significant = s => fold(s).replace(/^[^\p{L}\p{N}]+/u, '');
  function personComparator(locale) {
    const collator = new Intl.Collator(locale || 'ru', { sensitivity: 'base', numeric: true });
    return (a, b) => collator.compare(String(a.name).trim(), String(b.name).trim()) || (a.name < b.name ? -1 : a.name > b.name ? 1 : 0) || (a.id < b.id ? -1 : a.id > b.id ? 1 : 0);
  }
  function searchPeople(list, query, locale) {
    const q = significant(query), cmp = personComparator(locale);
    const sorted = [...list].sort(cmp);
    return q ? sorted.filter(p => significant(p.name).startsWith(q)) : sorted;
  }

  // ---------- State ----------
  function emptyState() {
    return {
      schemaVersion: SCHEMA_VERSION, rev: 0, updatedAt: 0,
      selection: { cartZones: {}, cartCleaners: {}, roomCarts: {}, locked: { value: false, at: 0 } },
      catalog: { added: {}, removed: {} },
      carts: {}, rooms: {}, attachments: {},
      supplyCatalog: DEFAULT_SUPPLIES.map(s => ({ ...s, at: 0 })),
      events: []
    };
  }
  function blankRoom() {
    return {
      status: { v: 'pending', at: 0 }, vip: { v: false, at: 0 }, scheduledAt: { v: null, at: 0 },
      category: { v: null, at: 0 }, dueTime: { v: null, at: 0 },
      tasks: { stripped: { v: false, at: 0 }, linen: { v: false, at: 0 }, balcony: { v: false, at: 0 } },
      note: { text: '', at: 0 }, voice: { text: '', at: 0 }, attachments: [], timeline: {}
    };
  }
  function blankCart() { return { note: { text: '', at: 0 }, attachments: [], supplies: {} }; }
  const room = (s, id) => (s.rooms[id] ||= blankRoom());
  const cart = (s, no) => (s.carts[no] ||= blankCart());
  function logEvent(s, now, kind, object, detail) {
    s.events.push({ id: (now.toString(36) + Math.random().toString(36).slice(2, 8)), at: now, kind, object: String(object), ...(detail !== undefined ? { detail } : {}) });
    if (s.events.length > MAX_EVENTS) s.events.splice(0, s.events.length - MAX_EVENTS);
  }
  const cartOf = (s, roomId) => s.selection.roomCarts[roomId]?.cart ?? null;
  const validCart = no => Number.isInteger(no) && no >= CART_MIN && no <= CART_MAX;
  const isLocked = s => !!s.selection.locked.value;
  function roomsOfCart(s, no) { return Object.entries(s.selection.roomCarts).filter(([, v]) => v.cart === no).map(([id]) => id).sort(compareRooms); }
  function activeCarts(s) {
    const set = new Set(Object.values(s.selection.roomCarts).map(v => v.cart));
    for (const k of Object.keys(s.selection.cartCleaners)) set.add(Number(k));
    return [...set].filter(validCart).sort((a, b) => a - b);
  }
  function statusOf(s, id) { return s.rooms[id]?.status.v || 'pending'; }
  function preferredZone(no) { return PREFERRED_ZONE[no] || 'A1'; }
  function zoneOfCart(s, no) { return s.selection.cartZones[no]?.zone || preferredZone(no); }
  function dueTimestamp(hour, now) { if (hour == null) return null; const d = new Date(now); d.setHours(hour, 0, 0, 0); return d.getTime(); }

  // ---------- Commands ----------
  const C = {};
  C.setCartZone = (s, { cart: no, zone }, now) => {
    if (!validCart(no) || !(ZONES.some(z => z.id === zone) || zone === OTHER_ZONE)) return null;
    if (s.selection.cartZones[no]?.zone === zone) return null;
    s.selection.cartZones[no] = { zone, at: now }; logEvent(s, now, 'cart-zone', 'cart ' + no, zone); return s;
  };
  C.setCartCleaner = (s, { cart: no, cleanerId }, now) => {
    if (!validCart(no)) return null;
    const current = s.selection.cartCleaners[no]?.cleanerId ?? null;
    if (current === (cleanerId || null)) return null;
    if (cleanerId) s.selection.cartCleaners[no] = { cleanerId, at: now }; else delete s.selection.cartCleaners[no];
    logEvent(s, now, 'cart-cleaner', 'cart ' + no, cleanerId || null); return s;
  };
  // Toggle a room for a cart. A room belongs to at most one cart.
  C.toggleRoom = (s, { cart: no, room: id, category, dueHour }, now) => {
    if (!validCart(no) || !id) return null;
    const owner = cartOf(s, id);
    if (owner !== null && owner !== no) return null; // reserved by another cart
    if (owner === no) {
      delete s.selection.roomCarts[id];
      logEvent(s, now, 'unassign', 'room ' + id, 'cart ' + no); return s;
    }
    if (!catalog(s).rooms.includes(id)) return null;
    s.selection.roomCarts[id] = { cart: no, at: now };
    const r = room(s, id);
    r.timeline.selectedAt = now;
    if (category !== undefined && CATEGORIES.includes(category) && r.category.v !== category) {
      r.category = { v: category, at: now };
      r.dueTime = { v: category === 'DO' ? dueTimestamp(dueHour ?? null, now) : null, at: now };
    }
    logEvent(s, now, 'assign', 'room ' + id, 'cart ' + no); return s;
  };
  C.lock = (s, _, now) => {
    if (isLocked(s) || !Object.keys(s.selection.roomCarts).length) return null;
    s.selection.locked = { value: true, at: now }; logEvent(s, now, 'lock', 'shift'); return s;
  };
  C.unlock = (s, _, now) => {
    if (!isLocked(s)) return null;
    s.selection.locked = { value: false, at: now }; logEvent(s, now, 'unlock', 'shift'); return s;
  };
  function setStatus(s, id, next, now, kind = 'status') {
    const r = room(s, id), prev = r.status.v;
    if (prev === next) return false;
    r.status = { v: next, at: now };
    if (next === 'open') { r.timeline.openedAt = now; if (r.scheduledAt.v !== null) r.scheduledAt = { v: null, at: now }; }
    if (next === 'ready') r.timeline.readyAt = now;
    if (next !== 'scheduled' && prev === 'scheduled' && r.scheduledAt.v !== null) r.scheduledAt = { v: null, at: now };
    logEvent(s, now, kind, 'room ' + id, prev + '→' + next);
    return true;
  }
  function nextStatus(status) {
    return { pending: 'open', open: 'ready', scheduled: 'open', inProgress: 'ready', ready: 'ready' }[status] || 'open';
  }
  C.advance = (s, { room: id }, now) => {
    const prev = statusOf(s, id), next = nextStatus(prev);
    if (next === prev) return null; // ready stays ready
    return setStatus(s, id, next, now) ? s : null;
  };
  C.setStatus = (s, { room: id, status }, now) => {
    if (!STATUSES.includes(status) || status === 'scheduled') return null;
    return setStatus(s, id, status, now) ? s : null;
  };
  C.resetRoom = (s, { room: id }, now) => {
    const r = room(s, id);
    const dirty = r.status.v !== 'pending' || r.scheduledAt.v !== null || TASKS.some(t => r.tasks[t].v);
    if (!dirty) return null;
    const prev = r.status.v;
    r.status = { v: 'pending', at: now };
    r.scheduledAt = { v: null, at: now };
    for (const t of TASKS) if (r.tasks[t].v) r.tasks[t] = { v: false, at: now };
    logEvent(s, now, 'reset-room', 'room ' + id, prev + '→pending'); return s;
  };
  C.setVip = (s, { room: id, value }, now) => {
    const r = room(s, id); if (r.vip.v === !!value) return null;
    r.vip = { v: !!value, at: now }; logEvent(s, now, 'vip', 'room ' + id, !!value); return s;
  };
  C.schedule = (s, { room: id, at }, now) => {
    const r = room(s, id);
    if (at === null) {
      if (r.scheduledAt.v === null) return null;
      r.scheduledAt = { v: null, at: now };
      if (r.status.v === 'scheduled') r.status = { v: 'pending', at: now };
      logEvent(s, now, 'schedule', 'room ' + id, null); return s;
    }
    if (!Number.isFinite(at)) return null;
    if (r.scheduledAt.v === at && r.status.v === 'scheduled') return null;
    r.scheduledAt = { v: at, at: now };
    if (r.status.v !== 'scheduled') r.status = { v: 'scheduled', at: now };
    logEvent(s, now, 'schedule', 'room ' + id, at); return s;
  };
  // Open every due scheduled room exactly once per schedule.
  C.processDue = (s, _, now) => {
    let changed = false;
    for (const [id, r] of Object.entries(s.rooms)) {
      if (r.status.v === 'scheduled' && r.scheduledAt.v !== null && r.scheduledAt.v <= now) {
        const due = r.scheduledAt.v;
        r.status = { v: 'open', at: now }; r.timeline.openedAt = now; r.scheduledAt = { v: null, at: now };
        logEvent(s, now, 'auto-open', 'room ' + id, due); changed = true;
      }
    }
    return changed ? s : null;
  };
  C.setCategory = (s, { room: id, category, dueHour }, now) => {
    const r = room(s, id), cat = CATEGORIES.includes(category) ? category : null;
    const due = cat === 'DO' ? dueTimestamp(dueHour ?? null, now) : null;
    if (r.category.v === cat && r.dueTime.v === due) return null;
    r.category = { v: cat, at: now }; r.dueTime = { v: due, at: now };
    logEvent(s, now, 'category', 'room ' + id, cat); return s;
  };
  C.setTask = (s, { room: id, task, value }, now) => {
    if (!TASKS.includes(task)) return null;
    const r = room(s, id); if (r.tasks[task].v === !!value) return null;
    r.tasks[task] = { v: !!value, at: now };
    if (value) r.timeline[task + 'At'] = now;
    logEvent(s, now, 'task', 'room ' + id, task + (value ? '+' : '-')); return s;
  };
  C.setRoomNote = (s, { room: id, text }, now) => {
    const r = room(s, id), t = String(text ?? '').slice(0, 20000);
    if (r.note.text === t) return null;
    r.note = { text: t, at: now }; logEvent(s, now, 'note', 'room ' + id); return s;
  };
  C.setRoomVoiceText = (s, { room: id, text }, now) => {
    const r = room(s, id), t = String(text ?? '').slice(0, 20000);
    if (r.voice.text === t) return null;
    r.voice = { text: t, at: now }; logEvent(s, now, 'voice-text', 'room ' + id); return s;
  };
  C.setCartNote = (s, { cart: no, text }, now) => {
    if (!validCart(no)) return null;
    const c = cart(s, no), t = String(text ?? '').slice(0, 20000);
    if (c.note.text === t) return null;
    c.note = { text: t, at: now }; logEvent(s, now, 'note', 'cart ' + no); return s;
  };
  C.addAttachment = (s, { attachment }, now) => {
    const a = attachment;
    if (!a || !a.id || !['photo', 'video', 'audio'].includes(a.kind) || s.attachments[a.id]) return null;
    const owner = a.owner?.type === 'cart' ? cart(s, Number(a.owner.id)) : a.owner?.type === 'room' ? room(s, String(a.owner.id)) : null;
    if (!owner) return null;
    s.attachments[a.id] = { id: a.id, kind: a.kind, owner: { type: a.owner.type, id: String(a.owner.id) }, blobKey: a.id, createdAt: now, mime: a.mime || '', size: a.size || 0, ...(a.transcript ? { transcript: { text: a.transcript, at: now } } : {}) };
    owner.attachments.push(a.id);
    if (a.kind === 'audio' && a.owner.type === 'room' && a.transcript) { const r = room(s, String(a.owner.id)); if (!r.voice.text) r.voice = { text: a.transcript, at: now }; }
    logEvent(s, now, 'attachment-add', a.owner.type + ' ' + a.owner.id, a.kind); return s;
  };
  C.removeAttachment = (s, { id }, now) => {
    const a = s.attachments[id]; if (!a) return null;
    const owner = a.owner.type === 'cart' ? s.carts[a.owner.id] : s.rooms[a.owner.id];
    if (owner) owner.attachments = owner.attachments.filter(x => x !== id);
    delete s.attachments[id];
    logEvent(s, now, 'attachment-remove', a.owner.type + ' ' + a.owner.id, a.kind); return s;
  };
  C.setSupply = (s, { cart: no, supply, count, done }, now) => {
    if (!validCart(no) || !s.supplyCatalog.some(x => x.id === supply)) return null;
    const c = cart(s, no), cur = c.supplies[supply] || { count: 0, at: 0, doneAt: null };
    const next = { ...cur };
    if (count !== undefined) next.count = Math.max(0, Math.min(SUPPLY_MAX, Math.round(Number(count) || 0)));
    if (done !== undefined) next.doneAt = done ? (cur.doneAt || now) : null;
    if (next.count === cur.count && next.doneAt === cur.doneAt) return null;
    next.at = now; c.supplies[supply] = next;
    logEvent(s, now, 'supply', 'cart ' + no, supply + ' ' + next.count + (next.doneAt ? ' ✓' : '')); return s;
  };
  C.renameSupply = (s, { id, name }, now) => {
    const item = s.supplyCatalog.find(x => x.id === id), n = String(name ?? '').trim().slice(0, 60);
    if (!item || !n || item.name === n) return null;
    item.name = n; item.at = now; logEvent(s, now, 'supply-catalog', id, n); return s;
  };
  C.addSupply = (s, { name }, now) => {
    const n = String(name ?? '').trim().slice(0, 60); if (!n) return null;
    let base = fold(n).replace(/[^a-z0-9]+/g, '_').replace(/^_+|_+$/g, '') || 'supply', id = base, i = 2;
    while (s.supplyCatalog.some(x => x.id === id)) id = base + '_' + i++;
    s.supplyCatalog.push({ id, name: n, at: now }); logEvent(s, now, 'supply-catalog', id, n); return s;
  };
  C.removeSupply = (s, { id }, now) => {
    if (!s.supplyCatalog.some(x => x.id === id)) return null;
    s.supplyCatalog = s.supplyCatalog.filter(x => x.id !== id);
    for (const c of Object.values(s.carts)) delete c.supplies[id];
    logEvent(s, now, 'supply-catalog', id, 'removed'); return s;
  };
  C.addCatalogRoom = (s, { room: raw }, now) => {
    const id = normalizeRoomId(raw); if (!id || catalog(s).rooms.includes(id)) return null;
    delete s.catalog.removed[id];
    if (!baseRooms().includes(id)) s.catalog.added[id] = { at: now };
    logEvent(s, now, 'catalog', 'room ' + id, 'added'); return s;
  };
  C.removeCatalogRoom = (s, { room: raw }, now) => {
    const id = normalizeRoomId(raw); if (!id || !catalog(s).rooms.includes(id)) return null;
    if (cartOf(s, id) !== null) return null; // in the current shift
    if (s.catalog.added[id]) delete s.catalog.added[id]; else s.catalog.removed[id] = { at: now };
    logEvent(s, now, 'catalog', 'room ' + id, 'removed'); return s;
  };
  // Reset the shift work area only. Catalog edits and supply catalog stay.
  C.resetShift = (s, _, now) => {
    const next = emptyState();
    next.rev = s.rev; next.catalog = s.catalog; next.supplyCatalog = s.supplyCatalog;
    next.events = s.events; logEvent(next, now, 'reset-shift', 'shift');
    return next;
  };

  // ---------- Views ----------
  function counters(s, roomIds) {
    const out = { total: roomIds.length, pending: 0, open: 0, ready: 0, scheduled: 0, inProgress: 0 };
    for (const id of roomIds) out[statusOf(s, id)]++;
    return out;
  }
  function categoryCounts(s, roomIds) {
    const out = { all: roomIds.length, none: 0 }; for (const c of CATEGORIES) out[c] = 0;
    for (const id of roomIds) { const c = s.rooms[id]?.category.v; out[c || 'none']++; }
    return out;
  }
  function supplyTotals(s) {
    const out = {}; for (const item of s.supplyCatalog) out[item.id] = 0;
    for (const no of activeCarts(s)) for (const [id, v] of Object.entries(s.carts[no]?.supplies || {})) if (id in out) out[id] += v.count;
    return out;
  }
  // Reject snapshots that do not look like ours, so a broken record never replaces data.
  function validSnapshot(x) {
    return !!x && typeof x === 'object' && Number.isInteger(x.schemaVersion) && x.selection && typeof x.selection.roomCarts === 'object' && typeof x.rooms === 'object' && Array.isArray(x.events);
  }
  function migrate(x) {
    const base = emptyState();
    const s = { ...base, ...x, selection: { ...base.selection, ...x.selection }, catalog: { ...base.catalog, ...(x.catalog || {}) } };
    if (!Array.isArray(s.supplyCatalog) || !s.supplyCatalog.length) s.supplyCatalog = base.supplyCatalog;
    s.attachments ||= {}; s.carts ||= {};
    for (const r of Object.values(s.rooms)) { const b = blankRoom(); for (const k of Object.keys(b)) if (r[k] === undefined) r[k] = b[k]; for (const t of TASKS) r.tasks[t] ||= { v: false, at: 0 }; }
    s.schemaVersion = SCHEMA_VERSION;
    return s;
  }

  return {
    SCHEMA_VERSION, ZONES, OTHER_ZONE, PREFERRED_ZONE, CART_MIN, CART_MAX, STATUSES, CATEGORIES, DUE_TIMES, TASKS, DEFAULT_SUPPLIES, SUPPLY_MAX,
    normalizeRoomId, compareRooms, zoneForRoom, baseRooms, catalog, fold, significant, personComparator, searchPeople,
    emptyState, blankRoom, cartOf, roomsOfCart, activeCarts, statusOf, nextStatus, preferredZone, zoneOfCart, isLocked, dueTimestamp,
    counters, categoryCounts, supplyTotals, validSnapshot, migrate, commands: C
  };
})();
if (typeof module !== 'undefined') module.exports = HM;

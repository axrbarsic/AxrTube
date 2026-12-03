// Margaritaville shift storage in IndexedDB. One record holds the whole shift
// snapshot with a revision number; every command is a single readwrite
// transaction that checks the stored revision first, so a stale tab or a
// retried request can never overwrite fresher data. Media blobs live in a
// separate store under the attachment id and are written in the same
// transaction as their metadata.
const HMStore = (() => {
  const DB_NAME = 'margaritaville.houseman', DB_VERSION = 1, KEY = 'shift';
  let db = null, state = null, status = 'idle', error = null, queue = Promise.resolve();
  const listeners = new Set();
  const channel = 'BroadcastChannel' in self ? new BroadcastChannel('margaritaville.houseman') : null;
  const notify = (why) => listeners.forEach(fn => { try { fn(state, why); } catch (e) { console.error(e); } });
  const req = r => new Promise((resolve, reject) => { r.onsuccess = () => resolve(r.result); r.onerror = () => reject(r.error); });
  const done = tx => new Promise((resolve, reject) => { tx.oncomplete = () => resolve(); tx.onerror = () => reject(tx.error); tx.onabort = () => reject(tx.error || new Error('aborted')); });

  function openDB() {
    if (db) return Promise.resolve(db);
    return new Promise((resolve, reject) => {
      let r;
      try { r = indexedDB.open(DB_NAME, DB_VERSION); } catch (e) { reject(e); return; }
      r.onupgradeneeded = () => {
        const d = r.result;
        if (!d.objectStoreNames.contains('kv')) d.createObjectStore('kv');
        if (!d.objectStoreNames.contains('media')) d.createObjectStore('media');
      };
      r.onsuccess = () => { db = r.result; db.onversionchange = () => { db.close(); db = null; }; resolve(db); };
      r.onerror = () => reject(r.error);
      r.onblocked = () => reject(new Error('blocked'));
    });
  }
  async function readSnapshot() {
    const d = await openDB();
    const raw = await req(d.transaction('kv').objectStore('kv').get(KEY));
    if (raw === undefined) return HM.emptyState();
    if (!HM.validSnapshot(raw)) throw new Error('Snapshot is damaged');
    return HM.migrate(raw);
  }
  async function load() {
    status = 'loading'; error = null; notify('status');
    try { state = await readSnapshot(); status = 'ready'; }
    catch (e) { error = e; status = 'error'; }
    notify('load');
    return status === 'ready';
  }
  // Apply a pure command and persist it atomically. Returns true when written.
  function run(command, args, media) {
    const job = queue.then(async () => {
      if (status !== 'ready') return false; // never write while loading or after a failed read
      for (let attempt = 0; attempt < 4; attempt++) {
        const base = state, now = Date.now();
        const draft = command(structuredClone(base), args, now);
        if (!draft) return false;
        draft.rev = base.rev + 1; draft.updatedAt = now;
        const d = await openDB();
        // Read-check-write inside one request callback: no await between them,
        // so the transaction stays active in every browser, Safari included.
        const outcome = await new Promise((resolve, reject) => {
          const tx = d.transaction(['kv', 'media'], 'readwrite');
          const kv = tx.objectStore('kv'), store = tx.objectStore('media');
          let conflict = false;
          const get = kv.get(KEY);
          get.onsuccess = () => {
            if ((get.result?.rev || 0) !== base.rev) { conflict = true; tx.abort(); return; }
            for (const [key, value] of Object.entries(media?.put || {})) store.put(value, key);
            for (const key of media?.remove || []) store.delete(key);
            kv.put(draft, KEY);
          };
          tx.oncomplete = () => resolve('ok');
          tx.onabort = () => conflict ? resolve('conflict') : reject(tx.error || new Error('aborted'));
        });
        const conflict = outcome === 'conflict';
        if (!conflict) {
          state = draft; notify('commit');
          channel?.postMessage({ rev: draft.rev });
          return true;
        }
        state = await readSnapshot(); notify('reload'); // fresher data from another tab
      }
      throw new Error('Too many write conflicts');
    });
    queue = job.catch(() => {});
    return job;
  }
  async function getMedia(key) {
    const d = await openDB();
    return req(d.transaction('media').objectStore('media').get(key));
  }
  async function putMedia(key, value) {
    const d = await openDB(); const tx = d.transaction('media', 'readwrite'); tx.objectStore('media').put(value, key); await done(tx);
  }
  async function deleteMedia(key) {
    const d = await openDB(); const tx = d.transaction('media', 'readwrite'); tx.objectStore('media').delete(key); await done(tx);
  }
  channel?.addEventListener('message', async e => {
    if (status !== 'ready' || !(e.data?.rev > state.rev)) return;
    queue = queue.then(async () => { try { const fresh = await readSnapshot(); if (fresh.rev > state.rev) { state = fresh; notify('reload'); } } catch {} });
  });
  return {
    load, run, getMedia, putMedia, deleteMedia,
    idle: () => queue, // resolves when queued writes are done
    get state() { return state; }, get status() { return status; }, get error() { return error; },
    subscribe(fn) { listeners.add(fn); return () => listeners.delete(fn); },
    // Test helper: replace the stored shift (used by explicit "test data" with confirmation).
    replace(next) { return run(() => next, null); }
  };
})();

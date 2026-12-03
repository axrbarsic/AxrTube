// Versioned offline cache for the Runner shell. Bump VERSION on every release.
// Cache replacement never touches localStorage, so the working sheet survives updates.
const VERSION = 'runner-v2.0.0';
const ASSETS = ['./', 'index.html', 'styles.css', 'app.js', 'i18n.js', 'rain.js', 'feedback.js', 'manifest.webmanifest',
  'fonts/roboto-condensed-latin-400-normal.woff2', 'fonts/roboto-condensed-latin-800-normal.woff2', 'fonts/roboto-condensed-latin-900-normal.woff2',
  'hm.css', 'hm-domain.js', 'hm-store.js', 'hm-cells.js', 'hm-media.js', 'hm-bg.js', 'hm-app.js', 'hm-ui.js', 'hm-settings.js',
  'icons/icon.svg', 'icons/icon-192.png', 'icons/icon-512.png', 'icons/icon-maskable-512.png', 'icons/apple-touch-icon.png'];

self.addEventListener('install', event => {
  event.waitUntil(caches.open(VERSION)
    .then(cache => cache.addAll(ASSETS.map(url => new Request(url, { cache: 'reload' }))))
    .then(() => self.skipWaiting()));
});
self.addEventListener('activate', event => {
  event.waitUntil(caches.keys()
    .then(keys => Promise.all(keys.filter(k => k.startsWith('runner-') && k !== VERSION).map(k => caches.delete(k))))
    .then(() => self.clients.claim()));
});
self.addEventListener('fetch', event => {
  const request = event.request, url = new URL(request.url);
  if (request.method !== 'GET' || url.origin !== self.location.origin) return;
  if (request.mode === 'navigate') {
    event.respondWith(caches.match('index.html', { cacheName: VERSION }).then(hit => hit || fetch(request)));
    return;
  }
  event.respondWith(caches.match(request, { cacheName: VERSION, ignoreSearch: true }).then(hit => hit || fetch(request).then(response => {
    if (response.ok && response.type === 'basic') { const copy = response.clone(); caches.open(VERSION).then(c => c.put(request, copy)); }
    return response;
  })));
});

// Service worker de Paw Mart (solo controla /paw-mart/).
// Siempre pide primero a la red; la copia guardada se usa solo sin conexión.
// No toca pedidos a otros dominios (Supabase, fuentes), ni nada que no sea GET.
const CACHE_PREFIX = 'pawmart-';
const CACHE_NAME = CACHE_PREFIX + 'v1';
const PRECACHE = ['./', './offline.html', './manifest.webmanifest', './icons/icon-192.png', './icons/icon-512.png'];

self.addEventListener('install', event => {
  event.waitUntil((async () => {
    const cache = await caches.open(CACHE_NAME);
    for (const url of PRECACHE) { try { await cache.add(new Request(url, {cache: 'reload'})); } catch (e) {} }
    await self.skipWaiting();
  })());
});

self.addEventListener('activate', event => {
  event.waitUntil((async () => {
    const keys = await caches.keys();
    await Promise.all(keys.filter(k => k.startsWith(CACHE_PREFIX) && k !== CACHE_NAME).map(k => caches.delete(k)));
    await self.clients.claim();
  })());
});

self.addEventListener('fetch', event => {
  const req = event.request;
  if (req.method !== 'GET') return;
  const url = new URL(req.url);
  if (url.origin !== self.location.origin) return;
  const scopePath = new URL(self.registration.scope).pathname;
  if (!url.pathname.startsWith(scopePath)) return;
  event.respondWith((async () => {
    try {
      const res = await fetch(req, {cache: 'no-store'});
      if (res && res.ok) {
        const copy = res.clone();
        caches.open(CACHE_NAME).then(c => c.put(req, copy)).catch(() => {});
      }
      return res;
    } catch (err) {
      const cached = await caches.match(req, {ignoreSearch: req.mode === 'navigate'});
      if (cached) return cached;
      if (req.mode === 'navigate') {
        const offline = await caches.match('./offline.html', {ignoreSearch: true}) ||
          await caches.match(new URL('offline.html', self.registration.scope).href);
        if (offline) return offline;
      }
      return Response.error();
    }
  })());
});

/* Twimali Enterprise service worker: opens the app without signal.
   It only keeps the page shell. Your books are never stored here and always come live from the database. */
const V = 'tw-ent-v6';
const SHELL = ['./', 'index.html', 'manifest.webmanifest', 'icon-192.png', 'icon-512.png', 'apple-touch-icon.png'];
const LIB = 'https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2';
self.addEventListener('install', e => {
  e.waitUntil(caches.open(V).then(c => Promise.all([
    c.addAll(SHELL),
    c.add(new Request(LIB, { mode: 'no-cors' })).catch(() => {})
  ])).then(() => self.skipWaiting()));
});
self.addEventListener('activate', e => {
  e.waitUntil(caches.keys().then(ks => Promise.all(ks.filter(k => k !== V).map(k => caches.delete(k)))).then(() => self.clients.claim()));
});
self.addEventListener('fetch', e => {
  const r = e.request;
  if (r.method !== 'GET') return;
  const u = new URL(r.url);
  if (u.origin === location.origin) {
    /* a shared message arrives in the address; never keep that in the cache */
    const shared = u.searchParams.has('text') || u.searchParams.has('title') || u.searchParams.has('url') || u.searchParams.has('n');
    e.respondWith(fetch(r).then(res => {
      if (res.ok && !shared) { const cp = res.clone(); caches.open(V).then(c => c.put(r, cp)); }
      return res;
    }).catch(() => caches.match(r, { ignoreSearch: true }).then(m => m || caches.match('index.html'))));
    return;
  }
  if (u.hostname === 'cdn.jsdelivr.net' && /supabase-js/.test(u.pathname)) {
    e.respondWith(caches.match(r).then(m => {
      const net = fetch(r).then(res => { const cp = res.clone(); caches.open(V).then(c => c.put(r, cp)); return res; }).catch(() => m);
      return m || net;
    }));
  }
});

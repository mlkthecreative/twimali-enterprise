/* Twimali Enterprise service worker: opens the app without signal.
   It only keeps the page shell. Your books are never stored here and always come live from the database. */
const V = 'tw-ent-v7';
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
    const shared = u.searchParams.has('text') || u.searchParams.has('title') || u.searchParams.has('url') || u.searchParams.has('n') || u.searchParams.has('go');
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

/* Alerts (round 32). The alert text comes from the server and is only ever shown as plain text. */
self.addEventListener('push', e => {
  let d = {};
  try { d = e.data ? e.data.json() : {}; } catch (x) { d = {}; }
  const title = typeof d.title === 'string' && d.title ? d.title.slice(0, 80) : 'Twimali Enterprise';
  const body = typeof d.body === 'string' ? d.body.slice(0, 240) : '';
  const url = typeof d.url === 'string' && /^(bill|home|costs\|[0-9a-f-]{36})$/.test(d.url) ? d.url : 'home';
  const tag = typeof d.tag === 'string' ? d.tag.slice(0, 120) : undefined;
  e.waitUntil(self.registration.showNotification(title, { body, tag, icon: 'icon-192.png', badge: 'favicon-32.png', data: { go: url } }));
});
self.addEventListener('notificationclick', e => {
  e.notification.close();
  const go = (e.notification.data && e.notification.data.go) || 'home';
  e.waitUntil(self.clients.matchAll({ type: 'window', includeUncontrolled: true }).then(list => {
    const w = list.find(c => c.url.indexOf(self.registration.scope) === 0);
    if (w) { try { w.postMessage({ go }); } catch (x) {} return w.focus(); }
    return self.clients.openWindow('./?go=' + encodeURIComponent(go));
  }));
});

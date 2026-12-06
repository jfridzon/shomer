// Keeps the phone app's own files for offline starts. Never caches anything from the computer or GitHub.
const CACHE = 'shomer-phone-v1';
const SHELL = ['./', './index.html', './phone.css', './phone.js', './manifest.webmanifest', '../shared/base.css', '../shared/ui.js', '../shared/logo.js',
  '../shared/site.js', '../core/domains.js', '../core/crypto.js', '../core/remote.js', '../core/relay.js', '../core/commands.js', '../core/model.js', '../core/clock.js'];
self.addEventListener('install', e => e.waitUntil(caches.open(CACHE).then(c => c.addAll(SHELL)).then(() => self.skipWaiting())));
self.addEventListener('activate', e => e.waitUntil(caches.keys().then(ks => Promise.all(ks.filter(k => k !== CACHE).map(k => caches.delete(k)))).then(() => self.clients.claim())));
self.addEventListener('fetch', e => {
  const u = new URL(e.request.url);
  if (e.request.method !== 'GET' || u.origin !== location.origin || u.pathname.includes('/api/')) return;
  // network first, so an update shows up right away; the cache is for when there is no network
  e.respondWith(fetch(e.request).then(r => { const copy = r.clone(); if (r.ok) caches.open(CACHE).then(c => c.put(e.request, copy)); return r; }).catch(() => caches.match(e.request)));
});

self.addEventListener('install', () => self.skipWaiting())
self.addEventListener('activate', event => event.waitUntil(self.clients.claim()))
// Keep journal data and authenticated responses out of service-worker caches.
self.addEventListener('fetch', event => event.respondWith(fetch(event.request)))

// Service Worker BIK Resto — mise en cache des ressources PWA.
// Ce fichier est enregistré APRÈS le Service Worker Flutter (flutter_service_worker.js)
// pour prendre en charge la mise en cache des assets supplémentaires.

const CACHE = 'bik-resto-v1';
const ASSETS_CRITIQUES = [
  '/',
  '/index.html',
  '/manifest.json',
  '/icons/Icon-192.png',
  '/icons/Icon-512.png',
];

self.addEventListener('install', (event) => {
  event.waitUntil(
    caches.open(CACHE).then((cache) => cache.addAll(ASSETS_CRITIQUES))
  );
  self.skipWaiting();
});

self.addEventListener('activate', (event) => {
  event.waitUntil(
    caches.keys().then((keys) =>
      Promise.all(keys.filter((k) => k !== CACHE).map((k) => caches.delete(k)))
    )
  );
  self.clients.claim();
});

// Stratégie : réseau d'abord, cache en secours.
self.addEventListener('fetch', (event) => {
  if (event.request.method !== 'GET') return;
  event.respondWith(
    fetch(event.request).catch(() => caches.match(event.request))
  );
});

// Notifications push (si un serveur les envoie à l'avenir).
self.addEventListener('push', (event) => {
  const data = event.data ? event.data.json() : {};
  event.waitUntil(
    self.registration.showNotification(data.titre || 'BIK Resto', {
      body: data.corps || '',
      icon: '/icons/Icon-192.png',
      badge: '/icons/Icon-192.png',
      tag: 'bik-resto',
      renotify: true,
    })
  );
});

// Clic sur la notification : amène l'onglet au premier plan.
self.addEventListener('notificationclick', (event) => {
  event.notification.close();
  event.waitUntil(
    clients.matchAll({ type: 'window', includeUncontrolled: true }).then((list) => {
      for (const client of list) {
        if ('focus' in client) return client.focus();
      }
      if (clients.openWindow) return clients.openWindow('/');
    })
  );
});
